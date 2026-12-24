# Copyright (c) 2026 Percona LLC
#
# This program is free software; you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation; version 2 of the License.
#
# This program is distributed in the hope that it will be useful, but
# WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the GNU
# General Public License for more details.
#
# You should have received a copy of the GNU General Public License
# along with this program; if not, write to the Free Software
# Foundation, Inc., 51 Franklin St, Fifth Floor, Boston, MA 02110-1301
# USA

# Accounting oracle for the global status variable Innodb_hnsw_memory_used (PS-11750): the bytes held by every HNSW graph's arena in the server, the number
# innodb_hnsw_max_memory is compared with.  It is charged when a graph grows and discharged when the graph is freed, so the one thing a random workload can
# prove about it, whatever the mix and the number of threads, is that the books close:
#
#   * LEAK (at the end of the run, from report()): with the workers stopped, every table that has a vector index is dropped; the counter must then be EXACTLY 0.
#     A graph that is not freed on some path (a failed INSERT, a killed ALTER, a refused rebuild, a rolled-back statement, a refused CREATE) leaves a non-zero
#     remainder.  Measured clean on release, debug and ASan (30 create/load/drop cycles, 6,000 failing INSERTs, killed ALTER, truncate, rename, DROP DATABASE).
#     VECTOR_MEM_FINAL_DROP=0 skips this (the tables are then kept for a post-mortem); list this reporter LAST, it drops the vector tables.
#   * WRAP (every sample): a value >= 2^50 is an unsigned subtraction that went below zero (a graph discharged twice).
#   * CAP (every sample, only when innodb_hnsw_max_memory never changed during the run): the value must stay within the cap plus 5% plus 4 MB.  The limit is a
#     "is the budget already spent" check, not a prediction, so a few slabs of overshoot are normal (measured +0.2%).  A run whose mix lowers the cap (the memory
#     ceiling rules) is not checked here: after SET GLOBAL to a value below what is in use the counter legitimately stays above the new cap until graphs are freed.
#
# Checked nothing is not OK: if the final drop was due and could not run, or no graph was ever counted, the run fails with
# STATUS_TEST_FAILURE.  The exception is a server without the variable, which stays opt-in to fail (VECTOR_MEM_REQUIRE).
#
# The sampler runs in the periodic process and writes one line per sample to a state file; report() reads it at the end (a periodic reporter that returns a failure
# status ends the periodic process, so the verdict is delivered from report(), as VectorRecallDrift does).
#
# Switches:  VECTOR_MEM_INTERVAL=5 (s between samples), VECTOR_MEM_FINAL_DROP=1, VECTOR_MEM_REQUIRE=0 (1 = fail on a server without the variable),
#            VECTOR_MEM_CAP_SLACK_PCT=5, VECTOR_MEM_CAP_SLACK_BYTES=4194304,
#            VECTOR_MEM_KEEP_TABLES=<regex>  (tables the final drop leaves alone: only to prove the oracle fails when a graph stays counted).
# Exact arithmetic (growth per row, "drop gives back exactly what the table held") is NOT checked here: the counter is server-global, so it needs a single-thread
# workload; see conf/vector_index_hnsw/mix_memory.yy.

package GenTest::Reporter::VectorMemoryAccounting;

require Exporter;
@ISA = qw(GenTest::Reporter);

use strict;
use DBI;
use Time::HiRes qw(time sleep);
use GenTest;
use GenTest::Constants;
use GenTest::Reporter;

use constant WRAP_LIMIT => 2 ** 50;

my $started = 0;
my $last_sample = 0;
my $state_started;
my $missing_noted;

# ---- pure helpers (unit-tested without a server) --------------------------------

# One sample line: "S <t> <value> <cap>"  (cap = innodb_hnsw_max_memory, 0 = unlimited)
sub sample_line {
	my ($t, $value, $cap) = @_;
	return join(' ', 'S', $t, $value, defined $cap ? $cap : 0);
}

# SQL listing every table that has a vector index outside the system schemas.
sub vector_tables_sql {
	return "SELECT DISTINCT table_schema, table_name FROM information_schema.statistics "
	     . "WHERE index_type = 'VECTOR' AND table_schema NOT IN ('mysql', 'sys', 'information_schema', 'performance_schema')";
}

sub keep_table {
	my ($schema, $table) = @_;
	my $re = $ENV{VECTOR_MEM_KEEP_TABLES};
	return (defined $re && $re ne '' && "$schema.$table" =~ /$re/) ? 1 : 0;
}

# Reads the state file lines: returns ( \@problems, $nsamples, $max_value, \@caps_seen ).
sub analyze_samples {
	my @lines = @_;
	my (@problems, $n, $max, %caps);
	$n = 0; $max = 0;
	my @s;
	foreach my $l (@lines) {
		chomp $l;
		if ($l =~ /^S (\d+) (\d+) (\d+)$/) { push @s, [$1, $2, $3]; }
		elsif ($l =~ /^MISSING\b/) { push @problems, 'the server has no Innodb_hnsw_memory_used (built before PS-11750)' if $ENV{VECTOR_MEM_REQUIRE}; }
	}
	foreach my $x (@s) {
		my ($t, $v, $cap) = @$x;
		$n++; $max = $v if $v > $max; $caps{$cap} = 1;
		push @problems, "t=${t}s the counter is $v: it wrapped (a graph was discharged twice)" if $v >= WRAP_LIMIT && !grep { /^t=${t}s the counter is \d+: it wrapped/ } @problems;
	}
	my @caps = sort { $a <=> $b } keys %caps;
	if (@caps == 1 && $caps[0] > 0) {
		my $cap = $caps[0];
		my $slack_pct = defined $ENV{VECTOR_MEM_CAP_SLACK_PCT} ? $ENV{VECTOR_MEM_CAP_SLACK_PCT} : 5;
		my $slack_b = defined $ENV{VECTOR_MEM_CAP_SLACK_BYTES} ? $ENV{VECTOR_MEM_CAP_SLACK_BYTES} : 4194304;
		my $limit = $cap * (1 + $slack_pct / 100) + $slack_b;
		foreach my $x (@s) {
			next if $x->[1] >= WRAP_LIMIT;
			if ($x->[1] > $limit) {
				push @problems, sprintf('t=%ds the counter is %d, above the cap %d by more than %d%% + %d bytes (overshoot %+.1f%%)', $x->[0], $x->[1], $cap, $slack_pct, $slack_b, 100 * ($x->[1] - $cap) / $cap);
				last;
			}
		}
	}
	return (\@problems, $n, $max, \@caps);
}

# The books must close: after every vector table is dropped the counter is 0.
sub leak_problem {
	my ($value, $dropped, $kept) = @_;
	return undef if defined $value && $value == 0;
	return 'the counter could not be read after dropping the vector tables' unless defined $value;
	return sprintf('LEAK: %d bytes are still counted after dropping %d vector table(s)%s -- a graph was not freed', $value, $dropped, $kept ? " ($kept kept by VECTOR_MEM_KEEP_TABLES)" : '');
}

# Why this run proves nothing about the accounting, or undef when it does.  Keys: final (the final drop is enabled),
# final_done (it ran), samples, peak (largest value seen), dropped (vector tables dropped at the end).
sub no_verdict_reason {
	my (%a) = @_;
	return 'the final drop did not run (the counter could not be read at the end), so the leak check was never made' if $a{final} && !$a{final_done};
	return 'no sample was taken and the final drop is off' if !$a{final} && !$a{samples};
	return 'no graph was ever counted (the counter never left 0 and there was no vector table to drop)' if !$a{peak} && !$a{dropped};
	return undef;
}

# ---- server access ---------------------------------------------------------------

sub connect_to {
	my $dsn = shift;
	return DBI->connect($dsn, undef, undef, { PrintError => 0, RaiseError => 0, mysql_auto_reconnect => 0 });
}

sub read_counter {
	my $dbh = shift;
	my ($v) = $dbh->selectrow_array("SELECT variable_value FROM performance_schema.global_status WHERE variable_name = 'Innodb_hnsw_memory_used'");
	return $v;
}

sub state_file {
	my $reporter = shift;
	my $dir = eval { $reporter->properties->servers->[0]->vardir() };
	$dir = $ENV{TMPDIR} || '/tmp' unless defined $dir && -d $dir;
	return "$dir/vector_memory_accounting.state";
}

sub record_state {
	my ($reporter, $line) = @_;
	if (open(my $h, '>>', state_file($reporter))) { print $h "$line\n"; close($h); }
}

# ---- the reporter ----------------------------------------------------------------

sub monitor {
	my $reporter = shift;
	$started ||= time;
	if (!$state_started) { $state_started = 1; unlink state_file($reporter); }
	my $interval = $ENV{VECTOR_MEM_INTERVAL} || 5;
	return STATUS_OK if $last_sample && time - $last_sample < $interval;
	$last_sample = time;

	my $dbh = connect_to($reporter->dsn()) or return STATUS_OK;      # a dead server is other reporters' business
	my $v = eval { read_counter($dbh) };
	if ($@ || $dbh->err) { $dbh->disconnect(); return STATUS_OK; }   # the query failed, which says nothing about the variable: try again
	if (!defined $v) {
		if (!$missing_noted) { $missing_noted = 1; say('VectorMemoryAccounting: the server has no Innodb_hnsw_memory_used; sampling is inactive'); record_state($reporter, 'MISSING'); }
		$dbh->disconnect(); return STATUS_OK;
	}
	my ($cap) = $dbh->selectrow_array('SELECT @@global.innodb_hnsw_max_memory');
	$dbh->disconnect();
	record_state($reporter, sample_line(int(time - $started), $v, $cap));
	return STATUS_OK;
}

sub report {
	my $reporter = shift;
	my @problems;
	my ($n, $max, $caps) = (0, 0, []);
	my ($no_variable, $final_done, $peak, $dropped_total) = (0, 0, 0, 0);
	my $f = state_file($reporter);
	if (-e $f && open(my $h, '<', $f)) {
		my @lines = <$h>; close($h);
		$no_variable = grep { /^MISSING\b/ } @lines;
		my ($p, $nn, $mx, $cs) = analyze_samples(@lines);
		push @problems, @$p; ($n, $max, $caps) = ($nn, $mx, $cs);
	}
	say(sprintf('VectorMemoryAccounting: %d samples, peak %.2f MB, innodb_hnsw_max_memory seen: %s', $n, $max / 1048576, @$caps ? join(', ', @$caps) : 'none'));

	$peak = $max;
	my $final = defined $ENV{VECTOR_MEM_FINAL_DROP} ? $ENV{VECTOR_MEM_FINAL_DROP} : 1;
	if ($final && !$no_variable) {
		my $dbh = connect_to($reporter->dsn());
		if ($dbh && defined(my $before = eval { read_counter($dbh) })) {
			$dbh->do('SET SESSION lock_wait_timeout = 5');
			$dbh->do('SET SESSION foreign_key_checks = 0');   # a referenced parent would otherwise survive and be reported as a leak
			my $tables = $dbh->selectall_arrayref(vector_tables_sql()) || [];
			my ($dropped, $kept) = (0, 0);
			foreach my $t (@$tables) {
				my ($s, $tb) = @$t;
				if (keep_table($s, $tb)) { $kept++; next; }
				$dbh->do("DROP TABLE IF EXISTS `$s`.`$tb`") ? $dropped++ : say("VectorMemoryAccounting: could not drop $s.$tb: " . $dbh->errstr());
			}
			my $after;
			for (1 .. 20) { $after = eval { read_counter($dbh) }; last if defined $after && $after == 0; sleep(0.5); }
			($final_done, $dropped_total) = (1, $dropped);
			$peak = $before if $before > $peak;
			say("VectorMemoryAccounting: counter $before before the final drop, " . (defined $after ? $after : 'unreadable') . " after dropping $dropped vector table(s)");
			my $lp = leak_problem($after, $dropped, $kept);
			push @problems, $lp if defined $lp;
			$dbh->disconnect();
		} elsif ($ENV{VECTOR_MEM_REQUIRE}) {
			push @problems, 'cannot read Innodb_hnsw_memory_used at the end of the run';
		}
	}
	if (@problems) {
		say("VectorMemoryAccounting: FAIL -- $_") foreach @problems;
		return STATUS_ENVIRONMENT_FAILURE;
	}
	if ($no_variable) {
		say('VectorMemoryAccounting: NO VERDICT, the server has no Innodb_hnsw_memory_used (set VECTOR_MEM_REQUIRE=1 to fail on this)');
		return STATUS_OK;
	}
	my $why = no_verdict_reason(final => $final, final_done => $final_done, samples => $n, peak => $peak, dropped => $dropped_total);
	if (defined $why) {
		say("VectorMemoryAccounting: NO VERDICT -- $why");
		return STATUS_TEST_FAILURE;     # below the crash and corruption statuses, so it never hides them
	}
	say('VectorMemoryAccounting: the books close (no wrap, within the cap'
		. ($final ? ', 0 after dropping every vector table)' : '; the final drop is off, so no leak check)'));
	return STATUS_OK;
}

sub type {
	return REPORTER_TYPE_PERIODIC | REPORTER_TYPE_ALWAYS;
}

1;
