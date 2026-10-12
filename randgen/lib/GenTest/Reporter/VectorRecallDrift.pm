# Copyright (c) 2026 Percona LLC. Use is subject to license terms.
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

# Watches an HNSW vector index while other threads stream inserts, updates and
# deletes into the same table, and writes a TIME SERIES to the RQG log so index
# drift (loss of recall, loss of graph connectivity, latency growth) becomes
# visible and plottable instead of being averaged away in a cumulative counter.
#
# Every VECTOR_DRIFT_INTERVAL seconds (default 30), for each table in
# VECTOR_DRIFT_TABLES (default "vx_stream,vx_stream_hd"; comma separated, in
# schema `test`) it measures, on its own connection:
#
#   rows        COUNT(*)
#   recall@10   and recall@100: the share of the ANN answer that lies within the
#               exact K-th distance (an exact scan, USE INDEX (), in the SAME
#               statement, so both read one snapshot).  Compared by DISTANCE,
#               never by id: identical vectors make any id comparison arbitrary.
#   complete    the ANN answer has min(K, rows) rows
#   reach       up to 40 rows of the label VECTOR_DRIFT_REACH_LABEL (default
#               "seed": rows the workload never updates or deletes) are each
#               queried at their OWN vector with LIMIT 1; the nearest must be at
#               distance 0.  A miss is retried once; only a miss that persists
#               counts.  This is a direct graph-connectivity / fragmentation
#               signal (the wrong-answer form of PS-11780 shows up here first).
#   latency     p50 / p95 of ANN LIMIT 10 and p50 of the exact scan, in ms
#   dml         cumulative inserts/updates/deletes on the table (performance_schema) and the
#               turnover = (updates + deletes) / rows: how many times the table has been replaced,
#               the x axis a recall curve should be read against
#
# and prints one line per table, with the change against the first sample, e.g.
#   VectorRecallDrift t=120s table=vx_stream rows=2600 recall@10=1.000 ...
#
# What fails the run (STATUS_ENVIRONMENT_FAILURE):
#   reach     a persistent miss               VECTOR_DRIFT_ENFORCE (default
#   complete  a short ANN answer              "reach,complete"; add "recall" or
#   recall    mean recall@10 below a floor    set VECTOR_DRIFT_ENFORCE="" to only
#                                             log); the recall floor is
#                                             VECTOR_DRIFT_RECALL_FLOOR (default
#                                             0.90, used only when "recall" is
#                                             enforced).
# Latency is never asserted: it is a relative trend on a shared machine.
#
# The reporter assumes the table holds DISTINCT vectors (the stream rules in
# conf/vector_index_hnsw/mix_stream.yy generate them); duplicate-vector tables
# are the PS-11780 shape and belong to the dup-family rules, not here.
#
# Note: RQG runs monitor() in ONE forked process every 10 s, so package-level
# state (the first-sample baseline) lives as long as the run.

package GenTest::Reporter::VectorRecallDrift;

require Exporter;
@ISA = qw(GenTest::Reporter);

use strict;
use DBI;
use Time::HiRes qw(time);
use GenTest;
use GenTest::Constants;
use GenTest::Reporter;

my %first;          # table => { t, rows, recall10, p95 }
my %xfail;          # "kind:table" => number of expected failures seen
my $started = 0;
my $last_sample = 0;

# ---- pure helpers (unit-tested without a server) --------------------------------

# Comma separated list -> list of safe identifiers (letters, digits, underscore).
sub parse_table_list {
	my ($s) = @_;
	$s = 'vx_stream,vx_stream_hd' unless defined $s && $s ne '';
	return grep { /^[A-Za-z_][A-Za-z0-9_]*$/ } map { my $x = $_; $x =~ s/^\s+|\s+$//g; $x } split /,/, $s;
}

# Nearest-rank percentile of an ASCENDING sorted list; undef for an empty list.
sub percentile {
	my ($sorted, $p) = @_;
	return undef unless $sorted && @$sorted;
	my $i = int(($p / 100) * @$sorted);
	$i = $#$sorted if $i > $#$sorted;
	return $sorted->[$i];
}

# "[x,y,...]" with $dim components uniform in [-$range, $range], 4 decimals.
sub random_vector_string {
	my ($dim, $range) = @_;
	return '[' . join(',', map { sprintf('%.4f', (rand() * 2 - 1) * $range) } (1 .. $dim)) . ']';
}

# Query-vector scale from the dimension: the low-dimensional stream tables use +-100,
# the high-dimensional ones +-1 (the distributions the grammar seeds them with).
sub default_range {
	my ($dim) = @_;
	return $dim <= 8 ? 100 : 1;
}

# Tie-proof recall of one query: how many ANN rows lie within the exact K-th distance,
# out of the exact row count.  Returns undef when the exact answer is empty.
sub recall_of {
	my ($within, $exact_rows) = @_;
	return undef unless defined $exact_rows && $exact_rows > 0;
	return $within / $exact_rows;
}

sub enforced {
	my ($what) = @_;
	my $e = defined $ENV{VECTOR_DRIFT_ENFORCE} ? $ENV{VECTOR_DRIFT_ENFORCE} : 'reach,complete';
	return scalar grep { $_ eq $what } map { my $x = $_; $x =~ s/^\s+|\s+$//g; $x } split /,/, $e;
}

# Failures listed in VECTOR_DRIFT_EXPECT_FAIL ("kind:table,kind:table"; default "reach:vx_stream_hd") are KNOWN: they
# are logged as XFAIL and counted, but do not fail the run.  The default is the 128-d table's loss of reachability
# under update/delete churn (measured 2026-10-12: recall@10 0.95 -> 0.47 and unreachable rows after about 7
# table turnovers, 4 threads for 7 minutes; a rebuild restores 0.90; MariaDB 11.8.5 does not degrade).  Set the variable to "none" to make
# every enforced failure fatal again, e.g. to check a fix.
sub expected_fail {
	my ($kind, $table) = @_;
	my $e = defined $ENV{VECTOR_DRIFT_EXPECT_FAIL} ? $ENV{VECTOR_DRIFT_EXPECT_FAIL} : 'reach:vx_stream_hd';
	return scalar grep { $_ eq "$kind:$table" } map { my $x = $_; $x =~ s/^\s+|\s+$//g; $x } split /,/, $e;
}

# One log line for a sample; $first is the baseline sample of the same table (or undef).
sub format_sample {
	my ($s, $first) = @_;
	my $line = sprintf(
		'VectorRecallDrift t=%ds table=%s rows=%d recall@10=%s recall@100=%s reach=%d/%d (transient %d) complete=%d/%d ann_p50=%sms ann_p95=%sms scan_p50=%sms',
		$s->{t}, $s->{table}, $s->{rows},
		defined $s->{recall10}  ? sprintf('%.3f', $s->{recall10})  : 'n/a',
		defined $s->{recall100} ? sprintf('%.3f', $s->{recall100}) : 'n/a',
		$s->{reach_ok}, $s->{reach_n}, $s->{reach_transient},
		$s->{complete_ok}, $s->{complete_n},
		defined $s->{p50} ? sprintf('%.2f', $s->{p50}) : 'n/a',
		defined $s->{p95} ? sprintf('%.2f', $s->{p95}) : 'n/a',
		defined $s->{scan_p50} ? sprintf('%.2f', $s->{scan_p50}) : 'n/a');
	if (defined $s->{upd} && $s->{rows}) {
		$line .= sprintf(' dml=%d/%d/%d turnover=%.1fx', $s->{ins}, $s->{upd}, $s->{del}, ($s->{upd} + $s->{del}) / $s->{rows});
	}
	if ($first && $first->{t} != $s->{t}) {
		my @d;
		push @d, sprintf('recall@10 %+.3f', $s->{recall10} - $first->{recall10}) if defined $s->{recall10} && defined $first->{recall10};
		push @d, sprintf('rows x%.2f', $s->{rows} / $first->{rows}) if $first->{rows};
		push @d, sprintf('ann_p95 x%.2f', $s->{p95} / $first->{p95}) if defined $s->{p95} && $first->{p95};
		$line .= ' | vs first sample: ' . join(', ', @d) if @d;
	}
	return $line;
}

# ---- measurement -----------------------------------------------------------------

sub connect_to {
	my $dsn = shift;
	my $dbh = DBI->connect($dsn, undef, undef, { PrintError => 0, RaiseError => 0, mysql_auto_reconnect => 0 });
	return $dbh;
}

sub measure_table {
	my ($dbh, $table, $t) = @_;
	my $T = "test.$table";

	my ($rows) = $dbh->selectrow_array("SELECT COUNT(*) FROM $T");
	return undef unless defined $rows;          # table missing (not created yet) or error
	return { table => $table, t => $t, rows => $rows, skipped => 1 } if $rows < 12;

	my ($dim) = $dbh->selectrow_array("SELECT VECTOR_DIM(v) FROM $T LIMIT 1");
	return undef unless $dim;
	my $range = $ENV{VECTOR_DRIFT_RANGE} || default_range($dim);

	my %s = (table => $table, t => $t, rows => $rows, reach_ok => 0, reach_n => 0, reach_transient => 0,
	         complete_ok => 0, complete_n => 0);
	# cumulative row operations on this table since the server started (performance_schema); undef when it is off
	my $io = $dbh->selectrow_arrayref("SELECT COUNT_INSERT, COUNT_UPDATE, COUNT_DELETE FROM performance_schema.table_io_waits_summary_by_table WHERE OBJECT_SCHEMA = 'test' AND OBJECT_NAME = " . $dbh->quote($table));
	@s{qw(ins upd del)} = @$io if $io;
	my @failures;

	# recall and completeness: 20 queries per K, ANN and exact scan in one statement
	foreach my $k (10, 100) {
		next if $rows < $k;
		my ($sum, $n) = (0, 0);
		foreach (1 .. 20) {
			my $q = "STRING_TO_VECTOR('" . random_vector_string($dim, $range) . "')";
			my $dist = "DISTANCE(v, $q, 'EUCLIDEAN')";
			my $r = $dbh->selectrow_arrayref(
				"WITH e AS (SELECT $dist AS d FROM $T USE INDEX () ORDER BY $dist LIMIT $k), "
				. "a AS (SELECT $dist AS d FROM $T ORDER BY $dist LIMIT $k) "
				. "SELECT (SELECT COUNT(*) FROM a), (SELECT COUNT(*) FROM e), "
				. "(SELECT COUNT(*) FROM a WHERE d <= (SELECT MAX(d) FROM e) * 1.000001 + 0.000001)");
			next unless $r;
			my $rec = recall_of($r->[2], $r->[1]);
			next unless defined $rec;
			$sum += $rec; $n++;
			$s{complete_n}++; $s{complete_ok}++ if $r->[0] == $r->[1];
			push @failures, "complete: K=$k ANN returned $r->[0] rows, the exact scan $r->[1]" if $r->[0] != $r->[1] && @failures < 3;
		}
		$s{"recall$k"} = $n ? $sum / $n : undef;
	}

	# reachability: each sampled seed row must be the nearest neighbour of its own vector
	my $label = $ENV{VECTOR_DRIFT_REACH_LABEL} || 'seed';
	my $ids = $dbh->selectcol_arrayref("SELECT id FROM $T WHERE label = " . $dbh->quote($label) . " ORDER BY RAND() LIMIT 40");
	my @miss;
	foreach my $id (@{$ids || []}) {
		# returns ('skip') when there is no evidence (SQL error, row vanished), ('none') when the ANN answered
		# with NO rows (a miss), else ('ok', nearest distance)
		my $probe = sub {
			$dbh->do("SET \@vrd_q = NULL");
			$dbh->do("SELECT v INTO \@vrd_q FROM $T WHERE id = $id");
			return ('skip') if $dbh->err;
			my ($isnull) = $dbh->selectrow_array("SELECT \@vrd_q IS NULL");
			return ('skip') if $dbh->err || $isnull;
			my $r = $dbh->selectall_arrayref("SELECT DISTANCE(v, \@vrd_q, 'EUCLIDEAN') FROM $T ORDER BY DISTANCE(v, \@vrd_q, 'EUCLIDEAN') LIMIT 1");
			return ('skip') if $dbh->err;
			return ('none') unless $r && @$r;
			return ('ok', $r->[0][0]);
		};
		my ($st, $d) = $probe->();
		next if $st eq 'skip';
		$s{reach_n}++;
		if ($st eq 'ok' && $d < 1e-9) { $s{reach_ok}++; next; }
		my ($st2, $d2) = $probe->();             # one immediate retry: a transient miss is reported, not failed
		if ($st2 eq 'ok' && $d2 < 1e-9) { $s{reach_ok}++; $s{reach_transient}++; next; }
		push @miss, sprintf('id %d (%s, retry %s)', $id, $st eq 'none' ? 'ANN answered with no rows' : "nearest distance $d",
			$st2 eq 'none' ? 'no rows' : $st2 eq 'skip' ? 'n/a' : "distance $d2");
	}
	push @failures, sprintf('reach: %d of %d stored seed rows are NOT returned as the nearest neighbour of their own vector (%s%s)',
		scalar(@miss), $s{reach_n}, join('; ', @miss[0 .. ($#miss > 2 ? 2 : $#miss)]), @miss > 3 ? '; ...' : '') if @miss;

	# latency: ANN LIMIT 10 against the exact scan, same queries
	my (@ann, @scan);
	foreach (1 .. 10) {
		my $q = "STRING_TO_VECTOR('" . random_vector_string($dim, $range) . "')";
		my $dist = "DISTANCE(v, $q, 'EUCLIDEAN')";
		my $t0 = time; $dbh->selectcol_arrayref("SELECT id FROM $T ORDER BY $dist LIMIT 10"); push @ann, 1000 * (time - $t0);
		if ($_ <= 4) { $t0 = time; $dbh->selectcol_arrayref("SELECT id FROM $T USE INDEX () ORDER BY $dist LIMIT 10"); push @scan, 1000 * (time - $t0); }
	}
	@ann = sort { $a <=> $b } @ann; @scan = sort { $a <=> $b } @scan;
	$s{p50} = percentile(\@ann, 50); $s{p95} = percentile(\@ann, 95); $s{scan_p50} = percentile(\@scan, 50);

	$s{failures} = \@failures;
	return \%s;
}

sub monitor {
	my $reporter = shift;
	$started ||= time;
	my $interval = $ENV{VECTOR_DRIFT_INTERVAL} || 30;
	return STATUS_OK if $last_sample && time - $last_sample < $interval;
	$last_sample = time;

	my $dbh = connect_to($reporter->dsn()) or return STATUS_OK;   # a dead server is other reporters' business
	my $t = int(time - $started);
	my $status = STATUS_OK;

	foreach my $table (parse_table_list($ENV{VECTOR_DRIFT_TABLES})) {
		my $s = eval { measure_table($dbh, $table, $t) };
		next unless $s;                              # not created yet / transient error
		if ($s->{skipped}) { say("VectorRecallDrift t=${t}s table=$table rows=$s->{rows} (too few rows to measure)"); next; }
		$first{$table} ||= { t => $t, rows => $s->{rows}, recall10 => $s->{recall10}, p95 => $s->{p95} };
		say(format_sample($s, $first{$table}));

		my $floor = defined $ENV{VECTOR_DRIFT_RECALL_FLOOR} ? $ENV{VECTOR_DRIFT_RECALL_FLOOR} : 0.90;
		push @{$s->{failures}}, sprintf('recall: mean recall@10 %.3f is below the floor %.2f', $s->{recall10}, $floor)
			if enforced('recall') && defined $s->{recall10} && $s->{recall10} < $floor;
		foreach my $f (@{$s->{failures}}) {
			my ($kind) = $f =~ /^(\w+):/;
			next unless enforced($kind);
			if (expected_fail($kind, $table)) {
				$xfail{"$kind:$table"}++;
				say("VectorRecallDrift: XFAIL (expected, count $xfail{\"$kind:$table\"}) table=$table t=${t}s rows=$s->{rows} -- $f");
				next;
			}
			say("VectorRecallDrift: FAIL table=$table t=${t}s rows=$s->{rows} -- $f");
			$status = STATUS_ENVIRONMENT_FAILURE;
		}
		say("VectorRecallDrift: note table=$table t=${t}s LOW recall@10 " . sprintf('%.3f', $s->{recall10}) . " (logged, not enforced)")
			if defined $s->{recall10} && $s->{recall10} < 0.90 && !enforced('recall');
	}
	$dbh->disconnect();
	return $status;
}

sub type {
	return REPORTER_TYPE_PERIODIC;
}

1;
