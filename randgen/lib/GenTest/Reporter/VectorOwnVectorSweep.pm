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

# A row must find itself.  At the END of the run, for every row of each table in VECTOR_OWN_TABLES (comma
# separated, schema `test`; default "vx_shape_ticket,vx_shape_line"; at most VECTOR_OWN_MAX_ROWS rows per table,
# default 20000) this runs
#
#     SELECT DISTANCE(v, @q, 'EUCLIDEAN') FROM t ORDER BY DISTANCE(v, @q, 'EUCLIDEAN') LIMIT 1     -- @q = the row's own vector
#
# through the vector index; the nearest row must be at distance 0 (a row with the same vector is as good as the
# row itself, so duplicates are fine).  It is the one exact oracle an HNSW index has: no recall threshold, no
# exact scan to compare with, and it finds nodes the graph can no longer reach, which is what PS-11828 (the
# regular RAND(n + i) table), PS-11780 (clusters, duplicates) and PS-11888 (a line filled by several threads at
# once) all are.  VectorRecallDrift probes only 40 rows of one label per sample, which cannot see a loss of 0.2%;
# this sweeps every row once, when the workload has stopped.
#
# Each miss is retried with innodb_hnsw_ef_search = 100000 for the session:
#     found then          the default search width was too narrow (a recall problem)
#     not found even then the graph cannot reach the node (a connectivity problem)
# and is counted per label (column `label`, when the table has one), so a row lost to LATER inserts (label 'seed')
# can be told from a row that was lost as it was inserted (label 's').
#
# Output: one line per table,
#   VectorOwnVectorSweep table=vx_shape_line rows=7984 checked=7984 misses=61 (found at ef_search 100000: 0,
#       unreachable: 61) by label: s=61 first ids: 5120,5121,...
#
# Status: STATUS_ENVIRONMENT_FAILURE when a table has misses and is not listed in VECTOR_OWN_EXPECT_MISS (the
# known-bug list, comma separated; PS-11828 / PS-11888 tables belong there until they are fixed).  A table in that
# list with NO misses is reported as XPASS (the bug looks fixed).  VECTOR_OWN_ENFORCE=0 only logs.
#
# Checked nothing is not OK: a table that is missing, empty or not served by the index says NO VERDICT (never XPASS), and
# if no listed table gets a verdict, or the server cannot be reached, the run fails with STATUS_TEST_FAILURE.
#
# Usage: --reporter=VectorOwnVectorSweep   (alongside VectorRecallDrift, which keeps sampling during the run)

package GenTest::Reporter::VectorOwnVectorSweep;

require Exporter;
@ISA = qw(GenTest::Reporter);

use strict;
use DBI;
use Time::HiRes qw(time);
use GenTest;
use GenTest::Constants;
use GenTest::Reporter;
use GenTest::VectorQuery;

# ---- pure helpers (unit-tested without a server) --------------------------------

# Comma separated list -> list of safe identifiers (letters, digits, underscore).
sub parse_table_list {
	my ($s, $default) = @_;
	$s = $default unless defined $s && $s ne '';
	return () unless defined $s;
	return grep { /^[A-Za-z_][A-Za-z0-9_]*$/ } map { my $x = $_; $x =~ s/^\s+|\s+$//g; $x } split /,/, $s;
}

# Verdict for one table: 'ok', 'fail' (misses, not expected), 'xfail' (misses, expected), 'xpass' (expected misses, none) or 'error'
# (no miss seen, but probes failed with a statement error: more than 1% of them, or every one, so there is nothing to pass on) or
# 'none' (no row was probed and nothing failed: an empty table, or every row gone or NULL).
sub verdict {
	my ($misses, $expected, $errored, $checked) = @_;
	return $expected ? 'xfail' : 'fail' if $misses > 0;
	if ($errored) {
		my $allowed = int(($errored + $checked) / 100 + 0.999999);
		return 'error' if !$checked || $errored > $allowed;
	}
	return 'none' unless $checked;
	return $expected ? 'xpass' : 'ok';
}

# "s=61 seed=3" from a label => count hash, largest first; '-' when empty.
sub by_label_text {
	my ($h) = @_;
	my @k = sort { $h->{$b} <=> $h->{$a} || $a cmp $b } keys %$h;
	return @k ? join(' ', map { "$_=$h->{$_}" } @k) : '-';
}

# ---- the sweep ------------------------------------------------------------------

sub sweep_table {
	my ($dbh, $T, $max) = @_;
	my %r = (rows => 0, checked => 0, misses => 0, wide => 0, unreachable => 0, by_label => {}, first => [], skipped => 0, errored => 0, first_error => undef);

	my ($rows) = $dbh->selectrow_array("SELECT COUNT(*) FROM $T");
	return undef if $dbh->err || !defined $rows;
	$r{rows} = $rows;
	return \%r unless $rows;

	my $has_label = 1;
	my $list = $dbh->selectall_arrayref("SELECT id, label FROM $T ORDER BY id LIMIT $max");
	if ($dbh->err) {
		$has_label = 0;
		$list = $dbh->selectall_arrayref("SELECT id, '-' FROM $T ORDER BY id LIMIT $max");
		return undef if $dbh->err;
	}

	# nearest distance of the row's own vector: ('error') a statement failed, ('skip') the row is gone, ('none') no rows, else ('ok', distance)
	my $failed = sub { $r{first_error} //= $dbh->errstr; return ('error') };
	my $probe = sub {
		my ($id) = @_;
		$dbh->do("SET \@vos_q = NULL");
		$dbh->do("SELECT v INTO \@vos_q FROM $T WHERE id = $id");
		return $failed->() if $dbh->err;
		my ($isnull) = $dbh->selectrow_array("SELECT \@vos_q IS NULL");
		return $failed->() if $dbh->err;
		return ('skip') if $isnull;
		my $x = $dbh->selectall_arrayref("SELECT DISTANCE(v, \@vos_q, 'EUCLIDEAN') FROM $T ORDER BY DISTANCE(v, \@vos_q, 'EUCLIDEAN') LIMIT 1");
		return $failed->() if $dbh->err;
		return ('none') unless $x && @$x;
		return ('ok', $x->[0][0]);
	};

	# A table scan finds every row by its own vector, so it would pass whatever state the graph is in.
	my $indexed = sub {
		$dbh->do("SET \@vos_q = NULL");
		$dbh->do("SELECT v INTO \@vos_q FROM $T ORDER BY id LIMIT 1");
		return GenTest::VectorQuery::uses_vector_index($dbh,
			"SELECT DISTANCE(v, \@vos_q, 'EUCLIDEAN') FROM $T ORDER BY DISTANCE(v, \@vos_q, 'EUCLIDEAN') LIMIT 1");
	};
	unless ($indexed->()) {
		$dbh->do("ANALYZE TABLE $T");     # persisted stale statistics can turn the plan into a scan
		unless ($indexed->()) { $r{no_index} = 1; return \%r; }
	}

	my @missed;   # [id, label]
	foreach my $row (@$list) {
		my ($id, $label) = @$row;
		my ($st, $d) = $probe->($id);
		if ($st eq 'skip') { $r{skipped}++; next; }
		if ($st eq 'error') { $r{errored}++; next; }
		$r{checked}++;
		next if $st eq 'ok' && GenTest::VectorQuery::self_match($d, 1e-9);
		push @missed, [$id, $label];
	}

	# retry every miss with the widest search: a recall problem or a node the graph cannot reach?
	if (@missed) {
		$dbh->do("SET SESSION innodb_hnsw_ef_search = 100000");
		foreach my $m (@missed) {
			my ($st, $d) = $probe->($m->[0]);
			next if $st eq 'skip';
			$r{misses}++;
			$r{by_label}{$m->[1]}++;
			if ($st eq 'error') { $r{errored}++; }      # the miss was observed; only its classification is unknown
			elsif ($st eq 'ok' && GenTest::VectorQuery::self_match($d, 1e-9)) { $r{wide}++; } else { $r{unreachable}++; }
			push @{$r{first}}, $m->[0] if @{$r{first}} < 8;
		}
		$dbh->do("SET SESSION innodb_hnsw_ef_search = DEFAULT");
	}
	return \%r;
}

sub report {
	my $reporter = shift;
	my $dbh = DBI->connect($reporter->dsn(), undef, undef, { PrintError => 0, RaiseError => 0, mysql_auto_reconnect => 0 });
	my $enforce = defined $ENV{VECTOR_OWN_ENFORCE} ? $ENV{VECTOR_OWN_ENFORCE} : 1;
	# STATUS_TEST_FAILURE is below the crash and corruption statuses, so "nothing checked" never hides them
	my $nothing = $enforce ? STATUS_TEST_FAILURE : STATUS_OK;
	unless ($dbh) { say("VectorOwnVectorSweep: NO VERDICT, the server could not be reached ($DBI::errstr)"); return $nothing; }

	my $max = $ENV{VECTOR_OWN_MAX_ROWS} || 20000;
	my %expected = map { $_ => 1 } parse_table_list($ENV{VECTOR_OWN_EXPECT_MISS});
	my ($status, $judged) = (STATUS_OK, 0);

	foreach my $T (parse_table_list($ENV{VECTOR_OWN_TABLES}, 'vx_shape_ticket,vx_shape_line')) {
		my $t0 = time;
		my $r = sweep_table($dbh, $T, $max);
		if (!$r) { say("VectorOwnVectorSweep table=$T: could not be read (" . ($dbh->errstr || 'unknown') . "), skipped (NO VERDICT)"); next; }
		if ($r->{no_index}) { say("VectorOwnVectorSweep table=$T: SKIP, the probe does not use the vector index even after ANALYZE (no verdict)"); next; }
		my $v = verdict($r->{misses}, $expected{$T}, $r->{errored}, $r->{checked});
		$judged++ if $v ne 'none';
		say(sprintf("VectorOwnVectorSweep table=%s rows=%d checked=%d misses=%d (found at ef_search 100000: %d, unreachable: %d) by label: %s%s%s [%s, %.1fs]",
			$T, $r->{rows}, $r->{checked}, $r->{misses}, $r->{wide}, $r->{unreachable}, by_label_text($r->{by_label}),
			(@{$r->{first}} ? ' first ids: ' . join(',', @{$r->{first}}) : ''),
			($r->{skipped} ? " skipped=$r->{skipped}" : '') . ($r->{errored} ? " errored=$r->{errored}" : ''), ($v eq 'none' ? 'NO VERDICT' : uc($v)), time - $t0));
		say("VectorOwnVectorSweep table=$T: first statement error: $r->{first_error}") if $r->{first_error};
		say("VectorOwnVectorSweep table=$T: XPASS - the table is listed in VECTOR_OWN_EXPECT_MISS but every row found itself (the bug looks fixed)") if $v eq 'xpass';
		$status = STATUS_ENVIRONMENT_FAILURE if ($v eq 'fail' || $v eq 'error') && $enforce;
	}
	if (!$judged) {
		say('VectorOwnVectorSweep: nothing was checked: no listed table got a verdict');
		return $nothing;
	}
	return $status;
}

sub type {
	return REPORTER_TYPE_ALWAYS;
}

1;
