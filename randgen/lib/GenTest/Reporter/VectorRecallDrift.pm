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
# What fails the run (STATUS_ENVIRONMENT_FAILURE, decided at the END of the run):
# monitor() never returns a failure status itself, because RQG ends the periodic reporting process for good when a
# periodic reporter returns one above STATUS_CRITICAL_FAILURE (GenTest.pm), which stopped the time series at the first
# failure (SIFT run 3 and MiniLM run 2, 2026-10-12: no sample after t=319 s / t=223 s, just when the decay got
# interesting).  Instead every failure and expected failure is appended to <vardir>/vector_recall_drift.state and
# report() (this reporter is also REPORTER_TYPE_ALWAYS) reads it at the end, prints the tallies and returns the status.
# VECTOR_DRIFT_FAIL_FAST=1 restores the old behaviour (fail, and stop sampling, at the first unexpected failure).
#   reach     a persistent miss               VECTOR_DRIFT_ENFORCE (default
#   complete  a short ANN answer              "reach,complete"; add "recall" or
#   recall    mean recall@10 below a floor    set VECTOR_DRIFT_ENFORCE="" to only
#                                             log); the recall floor is
#                                             VECTOR_DRIFT_RECALL_FLOOR (default
#                                             0.90, used only when "recall" is
#                                             enforced).
# Two further failure kinds are OFF by default (add them to VECTOR_DRIFT_ENFORCE):
#   rebuild   every VECTOR_DRIFT_REBUILD_EVERY samples (default 0 = never) the table is copied (at most
#             VECTOR_DRIFT_REBUILD_MAX_ROWS rows, default 6000), a FRESH vector index is built over the copy and
#             recall@10 is measured on both with the SAME queries.  The difference (rebuilt - live, logged as
#             rebuilt@10= and delta=) is the loss the live index has accumulated, independent of how hard the data
#             is.  Fails when it exceeds VECTOR_DRIFT_REBUILD_MAX_DELTA (default 0.15).
#   latency   the ANN p95 stayed above both the exact-scan p50 (the index is then no better than a brute-force
#             scan) and an absolute floor of 5 ms, for VECTOR_DRIFT_LATENCY_SAMPLES consecutive samples (default 3),
#             on a table of at least 1000 rows.  Latency is otherwise only logged: it is noisy on a shared machine.
#
# Data shapes.  Query vectors are uniform over the table's range for the default tables.  For tables whose name
# ends in _cl (clustered) or _dup (duplicate-heavy) they are taken from the stored data plus a little noise, because a
# uniform query is far from every cluster and says little.  VECTOR_DRIFT_QUERY_MODE=uniform|data|auto overrides.
# Everything is compared by DISTANCE (never by id) and reachability asks for distance 0, so duplicate vectors are
# fine; a duplicate-heavy table is the PS-11780 shape, where a short ANN answer is a known failure (see expected_fail).
#
# The index metric (EUCLIDEAN or COSINE) is read from SHOW CREATE TABLE, per table and sample.
#
# Checked nothing is not OK.  A sample in which no ANN answer could be judged (every query failed, the plan scans, the
# table has too few rows or an unsupported metric) says "no verdict".  If no listed table got a verdict in the whole run
# the run fails with STATUS_TEST_FAILURE (not with VECTOR_DRIFT_ENFORCE="", which only logs).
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
use GenTest::VectorQuery;

my %first;          # table => { t, rows, recall10, p95 }
my %xfail;          # "kind:table" => number of expected failures seen
my %nsamples;       # table => samples taken so far (drives the rebuild cadence)
my %lat_streak;     # table => consecutive samples with a latency regression
my $state_started;  # the state file has been reset by this process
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

# The distance below which a row's own vector counts as found: identical vectors give exactly 0 under EUCLIDEAN, but
# COSINE leaves a rounding remainder.
sub self_distance_limit {
	my ($metric) = @_;
	return $metric eq 'COSINE' ? 1e-6 : 1e-9;
}

# False only for VECTOR_DRIFT_ENFORCE="" (log only).
sub enforcing {
	return (!defined $ENV{VECTOR_DRIFT_ENFORCE} || $ENV{VECTOR_DRIFT_ENFORCE} =~ /\S/) ? 1 : 0;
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
	# defaults: the 128-d table's loss of reachability and rebuild gap (PS-11823), and a short ANN answer or a rebuild
	# gap on the duplicate-heavy table (PS-11780)
	my $e = defined $ENV{VECTOR_DRIFT_EXPECT_FAIL} ? $ENV{VECTOR_DRIFT_EXPECT_FAIL}
	      : 'reach:vx_stream_hd,rebuild:vx_stream_hd,reach:vx_stream_dup,complete:vx_stream_dup,rebuild:vx_stream_dup,rebuild:vx_stream_cl';
	return scalar grep { $_ eq "$kind:$table" } map { my $x = $_; $x =~ s/^\s+|\s+$//g; $x } split /,/, $e;
}

# How query vectors are made for a table: 'uniform' (random over the range) or 'data' (a stored row's vector plus noise).
sub query_mode {
	my ($table) = @_;
	my $m = $ENV{VECTOR_DRIFT_QUERY_MODE};
	return $m if defined $m && $m =~ /^(uniform|data)$/;
	return $table =~ /_(cl|dup)$/ ? 'data' : 'uniform';
}

# Add uniform noise of +-$noise to every component of a "[a,b,...]" string (4 decimals); undef when unparseable.
sub perturb_vector_string {
	my ($str, $noise) = @_;
	return undef unless defined $str && $str =~ /^\s*\[(.*)\]\s*$/;
	my @c = split /,/, $1;
	return undef unless @c && !grep { !/^\s*-?\d+(?:\.\d+)?(?:[eE][-+]?\d+)?\s*$/ } @c;
	return '[' . join(',', map { sprintf('%.4f', $_ + (rand() * 2 - 1) * $noise) } @c) . ']';
}

# (key name, column, key clause) of the table's vector index, see GenTest::VectorQuery::vector_key.
sub parse_vector_key {
	return GenTest::VectorQuery::vector_key(@_);
}

# What a fresh index would gain over the live one (rebuilt - live); undef if either is unknown.
sub rebuild_delta {
	my ($rebuilt, $live) = @_;
	return undef unless defined $rebuilt && defined $live;
	return $rebuilt - $live;
}

# A latency regression message, or undef.  The index must stay faster than a brute-force scan: its p95 above both the
# scan's p50 and an absolute floor (ms) means it is no better than not having the index.  Small tables are exempt (a scan
# of a few hundred rows is as fast as anything).
sub latency_regression {
	my ($s, $floor_ms) = @_;
	$floor_ms = 5 unless defined $floor_ms;
	return undef unless $s && defined $s->{p95} && defined $s->{scan_p50} && ($s->{rows} || 0) >= 1000;
	return undef unless $s->{p95} > $s->{scan_p50} && $s->{p95} > $floor_ms;
	return sprintf('latency: ANN p95 %.2f ms is above the exact scan p50 %.2f ms (floor %g ms)', $s->{p95}, $s->{scan_p50}, $floor_ms);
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
	$line .= sprintf(' rebuilt@10=%.3f delta=%+.3f', $s->{rebuilt10}, $s->{delta}) if defined $s->{rebuilt10} && defined $s->{delta};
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

# One query vector (a "[...]" string) for a table: uniform over the range, or a stored row's vector plus a little noise.
sub make_query_vector {
	my ($dbh, $T, $dim, $range, $mode) = @_;
	if ($mode eq 'data') {
		my ($v) = $dbh->selectrow_array("SELECT VECTOR_TO_STRING(v) FROM $T WHERE id >= (SELECT FLOOR(1 + RAND() * MAX(id)) FROM $T) ORDER BY id LIMIT 1");
		my $p = perturb_vector_string($v, 0.01 * $range);
		return $p if defined $p;
	}
	return random_vector_string($dim, $range);
}

# Mean tie-proof recall@K of the ANN answer over a list of query vectors (ANN and exact scan in one statement), and how
# many answers had min(K, rows) rows.  Returns (mean or undef, complete_ok, complete_n, \@failure_messages).
sub recall_over {
	my ($dbh, $T, $k, $queries, $metric) = @_;
	my ($sum, $n, $cok, $cn, @f) = (0, 0, 0, 0);
	my $error;
	foreach my $qs (@$queries) {
		my $q = "STRING_TO_VECTOR('$qs')";
		my $dist = "DISTANCE(v, $q, '$metric')";
		my $r = $dbh->selectrow_arrayref(
			"WITH e AS (SELECT $dist AS d FROM $T USE INDEX () ORDER BY $dist LIMIT $k), "
			. "a AS (SELECT id, $dist AS d FROM $T ORDER BY $dist LIMIT $k) "
			# distinct ids: the same row returned k times is one row, not k neighbours
			. "SELECT (SELECT COUNT(DISTINCT id) FROM a), (SELECT COUNT(*) FROM e), "
			. "(SELECT COUNT(DISTINCT id) FROM a WHERE d <= (SELECT MAX(d) FROM e) * 1.000001 + 0.000001)");
		if (!$r) { $error //= $dbh->errstr; next; }
		my $rec = recall_of($r->[2], $r->[1]);
		next unless defined $rec;
		$sum += $rec; $n++;
		$cn++; $cok++ if $r->[0] == $r->[1];
		push @f, "complete: K=$k ANN returned $r->[0] distinct rows, the exact scan $r->[1]" if $r->[0] != $r->[1] && @f < 3;
	}
	return ($n ? $sum / $n : undef, $cok, $cn, \@f, $error);
}

# Does ORDER BY distance ... LIMIT $k on $T go through the vector index?  A scan would score perfect recall and hide decay.
sub ann_indexed {
	my ($dbh, $T, $qs, $k, $metric) = @_;
	my $dist = "DISTANCE(v, STRING_TO_VECTOR('$qs'), '$metric')";
	return GenTest::VectorQuery::uses_vector_index($dbh, "SELECT $dist AS d FROM $T ORDER BY $dist LIMIT $k");
}

# recall@10 of a FRESH vector index built over a copy of the table's current rows, on the same queries; undef if the
# table is too big, has no parsable vector key, or any step fails.  The copy lives only for the duration of the call.
sub measure_rebuilt {
	my ($dbh, $table, $queries, $max_rows) = @_;
	my $T = "test.$table";
	my ($rows) = $dbh->selectrow_array("SELECT COUNT(*) FROM $T");
	return undef if !$rows || $rows > $max_rows;
	my $row = $dbh->selectrow_arrayref("SHOW CREATE TABLE $T");
	my ($kname, $col, $clause) = $row ? parse_vector_key($row->[1]) : ();
	return undef unless defined $kname;
	my $metric = GenTest::VectorQuery::parse_metric($row->[1]);
	return undef unless defined $metric;
	my $T2 = "test.${table}_rb$$";
	my ($ok, $r10) = (1, undef);
	$dbh->do("DROP TABLE IF EXISTS $T2");
	foreach my $sql ("CREATE TABLE $T2 LIKE $T", "ALTER TABLE $T2 DROP INDEX `$kname`", "INSERT INTO $T2 SELECT * FROM $T", "ALTER TABLE $T2 ADD $clause") {
		$dbh->do($sql);
		if ($dbh->err) { $ok = 0; last; }
	}
	$dbh->do("ANALYZE TABLE $T2") if $ok;     # a private copy: give the optimizer real row counts
	($r10) = recall_over($dbh, $T2, 10, $queries, $metric) if $ok && ann_indexed($dbh, $T2, $queries->[0], 10, $metric);
	$dbh->do("DROP TABLE IF EXISTS $T2");
	return $r10;
}

sub measure_table {
	my ($dbh, $table, $t, $opts) = @_;
	$opts ||= {};
	my $T = "test.$table";

	my ($rows) = $dbh->selectrow_array("SELECT COUNT(*) FROM $T");
	return undef unless defined $rows;          # table missing (not created yet) or error
	return { table => $table, t => $t, rows => $rows, skipped => 'too few rows to measure' } if $rows < 12;

	my $create = $dbh->selectrow_arrayref("SHOW CREATE TABLE $T");
	my $metric = GenTest::VectorQuery::parse_metric($create ? $create->[1] : undef);
	return { table => $table, t => $t, rows => $rows, skipped => 'the index metric could not be read or is not supported' }
		unless defined $metric;

	my ($dim) = $dbh->selectrow_array("SELECT VECTOR_DIM(v) FROM $T LIMIT 1");
	return undef unless $dim;
	my $range = $ENV{VECTOR_DRIFT_RANGE} || default_range($dim);

	my %s = (table => $table, t => $t, rows => $rows, reach_ok => 0, reach_n => 0, reach_transient => 0,
	         complete_ok => 0, complete_n => 0);
	# cumulative row operations on this table since the server started (performance_schema); undef when it is off
	my $io = $dbh->selectrow_arrayref("SELECT COUNT_INSERT, COUNT_UPDATE, COUNT_DELETE FROM performance_schema.table_io_waits_summary_by_table WHERE OBJECT_SCHEMA = 'test' AND OBJECT_NAME = " . $dbh->quote($table));
	@s{qw(ins upd del)} = @$io if $io;
	my @failures;

	# one set of 20 query vectors per sample, shared by recall@10, recall@100, latency and the rebuild comparison
	my $mode = query_mode($table);
	my @qs = map { make_query_vector($dbh, $T, $dim, $range, $mode) } (1 .. 20);

	# recall and completeness
	foreach my $k (10, 100) {
		next if $rows < $k;
		if (!ann_indexed($dbh, $T, $qs[0], $k, $metric)) { push @{$s{no_index}}, $k; next; }
		my ($rec, $cok, $cn, $f, $err) = recall_over($dbh, $T, $k, \@qs, $metric);
		$s{error} //= $err;
		$s{"recall$k"} = $rec;
		$s{complete_ok} += $cok; $s{complete_n} += $cn;
		push @failures, @$f if @failures < 3;
	}

	# reachability: each sampled seed row must be the nearest neighbour of its own vector
	my $label = $ENV{VECTOR_DRIFT_REACH_LABEL} || 'seed';
	my $ids = [];
	if (ann_indexed($dbh, $T, $qs[0], 1, $metric)) {
		$ids = $dbh->selectcol_arrayref("SELECT id FROM $T WHERE label = " . $dbh->quote($label) . " ORDER BY RAND() LIMIT 40");
	} else {
		push @{$s{no_index}}, 1;
	}
	my @miss;
	foreach my $id (@{$ids || []}) {
		# returns ('skip') when there is no evidence (SQL error, row vanished), ('none') when the ANN answered
		# with NO rows (a miss), else ('ok', nearest distance)
		my $probe = sub {
			$dbh->do("SET \@vrd_q = NULL");
			$dbh->do("SELECT v INTO \@vrd_q FROM $T WHERE id = $id");
			return ('skip', $dbh->errstr) if $dbh->err;
			my ($isnull) = $dbh->selectrow_array("SELECT \@vrd_q IS NULL");
			return ('skip', $dbh->errstr) if $dbh->err;
			return ('skip') if $isnull;
			my $r = $dbh->selectall_arrayref("SELECT DISTANCE(v, \@vrd_q, '$metric') FROM $T ORDER BY DISTANCE(v, \@vrd_q, '$metric') LIMIT 1");
			return ('skip', $dbh->errstr) if $dbh->err;
			return ('none') unless $r && @$r;
			return ('ok', $r->[0][0]);
		};
		my ($st, $d) = $probe->();
		if ($st eq 'skip') { $s{error} //= $d; next; }
		$s{reach_n}++;
		my $found = self_distance_limit($metric);
		if ($st eq 'ok' && GenTest::VectorQuery::self_match($d, $found)) { $s{reach_ok}++; next; }
		my ($st2, $d2) = $probe->();             # one immediate retry: a transient miss is reported, not failed
		if ($st2 eq 'ok' && GenTest::VectorQuery::self_match($d2, $found)) { $s{reach_ok}++; $s{reach_transient}++; next; }
		push @miss, sprintf('id %d (%s, retry %s)', $id, $st eq 'none' ? 'ANN answered with no rows' : 'nearest distance ' . (defined $d ? $d : 'NULL'),
			$st2 eq 'none' ? 'no rows' : $st2 eq 'skip' ? 'n/a' : 'distance ' . (defined $d2 ? $d2 : 'NULL'));
	}
	push @failures, sprintf('reach: %d of %d stored seed rows are NOT returned as the nearest neighbour of their own vector (%s%s)',
		scalar(@miss), $s{reach_n}, join('; ', @miss[0 .. ($#miss > 2 ? 2 : $#miss)]), @miss > 3 ? '; ...' : '') if @miss;

	# latency: ANN LIMIT 10 against the exact scan, same queries
	my (@ann, @scan);
	foreach my $i (ann_indexed($dbh, $T, $qs[0], 10, $metric) ? (0 .. 9) : ()) {
		my $dist = "DISTANCE(v, STRING_TO_VECTOR('$qs[$i]'), '$metric')";
		# a failed statement returns at once: its time is not a latency
		my $t0 = time; $dbh->selectcol_arrayref("SELECT id FROM $T ORDER BY $dist LIMIT 10"); push @ann, 1000 * (time - $t0) unless $dbh->err;
		if ($i < 4) { $t0 = time; $dbh->selectcol_arrayref("SELECT id FROM $T USE INDEX () ORDER BY $dist LIMIT 10"); push @scan, 1000 * (time - $t0) unless $dbh->err; }
	}
	@ann = sort { $a <=> $b } @ann; @scan = sort { $a <=> $b } @scan;
	$s{p50} = percentile(\@ann, 50); $s{p95} = percentile(\@ann, 95); $s{scan_p50} = percentile(\@scan, 50);

	# rebuild delta: what a fresh index over the same rows would gain (only on the sample cadence)
	if ($opts->{rebuild}) {
		my $max_rows = $ENV{VECTOR_DRIFT_REBUILD_MAX_ROWS} || 6000;
		my $r10 = measure_rebuilt($dbh, $table, \@qs, $max_rows);
		if (defined $r10) {
			$s{rebuilt10} = $r10; $s{delta} = rebuild_delta($r10, $s{recall10});
			my $max_delta = defined $ENV{VECTOR_DRIFT_REBUILD_MAX_DELTA} ? $ENV{VECTOR_DRIFT_REBUILD_MAX_DELTA} : 0.15;
			push @failures, sprintf('rebuild: a fresh index over the same rows has recall@10 %.3f, %.3f above the live index (%.3f); allowed %.2f',
				$r10, $s{delta}, $s{recall10}, $max_delta) if defined $s{delta} && $s{delta} > $max_delta;
		}
	}

	$s{checks} = $s{complete_n} + $s{reach_n};     # ANN answers actually judged: 0 means this sample has no verdict
	$s{failures} = \@failures;
	return \%s;
}

sub monitor {
	my $reporter = shift;
	$started ||= time;
	if (!$state_started) { $state_started = 1; unlink state_file($reporter); }   # a reused vardir must not leak the last run's verdict
	my $interval = $ENV{VECTOR_DRIFT_INTERVAL} || 30;
	return STATUS_OK if $last_sample && time - $last_sample < $interval;
	$last_sample = time;

	my $dbh = connect_to($reporter->dsn()) or return STATUS_OK;   # a dead server is other reporters' business
	my $t = int(time - $started);
	my $status = STATUS_OK;

	foreach my $table (parse_table_list($ENV{VECTOR_DRIFT_TABLES})) {
		$nsamples{$table}++;
		my $every = $ENV{VECTOR_DRIFT_REBUILD_EVERY} || 0;
		my $s = eval { measure_table($dbh, $table, $t, { rebuild => ($every && $nsamples{$table} % $every == 0) ? 1 : 0 }) };
		next unless $s;                              # not created yet / transient error
		if ($s->{skipped}) { say("VectorRecallDrift t=${t}s table=$table rows=$s->{rows} (no verdict: $s->{skipped})"); next; }
		$first{$table} ||= { t => $t, rows => $s->{rows}, recall10 => $s->{recall10}, p95 => $s->{p95} } if $s->{checks};
		say(format_sample($s, $first{$table}));
		if ($s->{checks}) {
			record_state($reporter, state_line('CHECKED', $t, 'sample', $table, $s->{checks}));
			record_state($reporter, state_line('CHECKED', $t, 'reach', $table, $s->{reach_n})) if $s->{reach_n};
		} else {
			say("VectorRecallDrift t=${t}s table=$table: no verdict, no ANN answer could be judged"
				. ($s->{error} ? " (first error: $s->{error})" : ''));
		}
		say("VectorRecallDrift t=${t}s table=$table: no verdict for LIMIT " . join(',', @{$s->{no_index}}) . ", the plan does not use the vector index")
			if $s->{no_index};

		# latency: only a regression that persists for several samples in a row counts
		my $lat = latency_regression($s);
		$lat_streak{$table} = defined $lat ? ($lat_streak{$table} || 0) + 1 : 0;
		my $need = $ENV{VECTOR_DRIFT_LATENCY_SAMPLES} || 3;
		push @{$s->{failures}}, "$lat; $lat_streak{$table} samples in a row" if defined $lat && $lat_streak{$table} >= $need;

		my $floor = defined $ENV{VECTOR_DRIFT_RECALL_FLOOR} ? $ENV{VECTOR_DRIFT_RECALL_FLOOR} : 0.90;
		push @{$s->{failures}}, sprintf('recall: mean recall@10 %.3f is below the floor %.2f', $s->{recall10}, $floor)
			if enforced('recall') && defined $s->{recall10} && $s->{recall10} < $floor;
		foreach my $f (@{$s->{failures}}) {
			my ($kind) = $f =~ /^(\w+):/;
			next unless enforced($kind);
			if (expected_fail($kind, $table)) {
				$xfail{"$kind:$table"}++;
				say("VectorRecallDrift: XFAIL (expected, count $xfail{\"$kind:$table\"}) table=$table t=${t}s rows=$s->{rows} -- $f");
				record_state($reporter, state_line('XFAIL', $t, $kind, $table, $f));
				next;
			}
			say("VectorRecallDrift: FAIL table=$table t=${t}s rows=$s->{rows} -- $f");
			record_state($reporter, state_line('FAIL', $t, $kind, $table, $f));
			$status = STATUS_ENVIRONMENT_FAILURE if $ENV{VECTOR_DRIFT_FAIL_FAST};
		}
		say("VectorRecallDrift: note table=$table t=${t}s LOW recall@10 " . sprintf('%.3f', $s->{recall10}) . " (logged, not enforced)")
			if defined $s->{recall10} && $s->{recall10} < 0.90 && !enforced('recall');
	}
	$dbh->disconnect();
	return $status;
}

# --- failure state shared between the periodic process and the end-of-run report() -------------------------------
# One line per event:  <FAIL|XFAIL> <t seconds> <kind> <table> <message>
sub state_line {
	my ($tag, $t, $kind, $table, $msg) = @_;
	$msg = '' unless defined $msg;
	$msg =~ s/[\r\n]+/ /g;
	return join(' ', $tag, $t, $kind, $table, $msg);
}

# Lines of the state file -> (number of unexpected failures, { "kind:table" => expected count }, first unexpected line or undef,
# { "kind:table" => unexpected count }).
sub summarize_state {
	my @lines = @_;
	my ($fails, %x, %f, $first) = (0);
	foreach my $l (@lines) {
		chomp $l;
		next unless $l =~ /^(FAIL|XFAIL) (\d+) (\w+) (\S+)/;
		my ($tag, $t, $kind, $table) = ($1, $2, $3, $4);
		if ($tag eq 'FAIL') { $fails++; $f{"$kind:$table"}++; $first = $l unless defined $first; }
		else { $x{"$kind:$table"}++; }
	}
	return ($fails, \%x, $first, \%f);
}

# Lines of the state file -> { table => samples that judged at least one ANN answer }.
sub checked_tables {
	my @lines = @_;
	my $kind = @lines && $lines[0] =~ /^(sample|reach)$/ ? shift @lines : 'sample';
	my %c;
	foreach my $l (@lines) { $c{$1}++ if $l =~ /^CHECKED \d+ $kind (\S+)/; }
	return \%c;
}

sub state_file {
	my $reporter = shift;
	my $dir = eval { $reporter->properties->servers->[0]->vardir() };
	$dir = $ENV{TMPDIR} || '/tmp' unless defined $dir && -d $dir;
	return "$dir/vector_recall_drift.state";
}

sub record_state {
	my ($reporter, $line) = @_;
	if (open(my $h, '>>', state_file($reporter))) { print $h "$line\n"; close($h); }
}

sub report {
	my $reporter = shift;
	my $f = state_file($reporter);
	my @lines;
	if (-e $f && open(my $h, '<', $f)) { @lines = <$h>; close($h); }
	my $checked = checked_tables(@lines);
	my @never = grep { !$checked->{$_} } parse_table_list($ENV{VECTOR_DRIFT_TABLES});
	say('VectorRecallDrift: no verdict over the whole run for table(s) ' . join(', ', @never)) if @never;
	my $reached = checked_tables('reach', @lines);
	my @unreached = grep { $checked->{$_} && !$reached->{$_} } parse_table_list($ENV{VECTOR_DRIFT_TABLES});
	say('VectorRecallDrift: no reachability probe over the whole run for table(s) ' . join(', ', @unreached)
		. " (no row with the label of VECTOR_DRIFT_REACH_LABEL, or every probe failed)") if @unreached && enforced('reach');
	my ($fails, $x, $first, $byk) = summarize_state(@lines);
	if (%$x) {
		say('VectorRecallDrift: expected failures (XFAIL) over the run: ' . join(', ', map { "$_ x$x->{$_}" } sort keys %$x));
	}
	if ($fails) {
		say("VectorRecallDrift: $fails unexpected failure(s) over the run (" . join(', ', map { "$_ x$byk->{$_}" } sort keys %$byk) . "); first: $first");
		return STATUS_ENVIRONMENT_FAILURE;
	}
	if (!%$checked && enforcing()) {
		say('VectorRecallDrift: FAIL -- nothing was checked: no sample of any listed table judged a single ANN answer');
		return STATUS_TEST_FAILURE;     # below the crash and corruption statuses, so it never hides them
	}
	if (!%$reached && enforcing() && enforced('reach')) {
		say('VectorRecallDrift: FAIL -- reachability is enforced but no seed row of any listed table was probed');
		return STATUS_TEST_FAILURE;
	}
	say('VectorRecallDrift: no unexpected failures over the run');
	return STATUS_OK;
}

sub type {
	return REPORTER_TYPE_PERIODIC | REPORTER_TYPE_ALWAYS;
}

1;
