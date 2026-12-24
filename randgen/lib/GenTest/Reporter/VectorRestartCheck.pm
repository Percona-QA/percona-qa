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

# Does the HNSW graph SURVIVE a restart?  Run after CrashRecovery (which SIGKILLs the server at the end of the run and starts
# it again), on the recovered server, for every table with a vector index.
#
# Why: the graph a running server searches is the one in memory; the copy in the aux tables is only read back after a restart.
# A bug in what is WRITTEN to the aux tables (a neighbour list never persisted, a node stored one layer too low, the base
# primary key replaced by the node label, a stale entry point, a label counter that restarts at an old value) is invisible to
# every check that runs while the server stays up.  CrashRecovery's own consistency walk skips vector keys (it only knows
# int / char / date / time columns), so on the recovered server nothing looked at the index at all.  The glue-mutation
# measurement (2026-11-02) showed what that costs: combinations.pl missed 4 of the 5 persistence mutants and both
# restart-dependent label mutants, while the older restart-based detectors caught them.
#
# Per table (T, pk, vector column v, metric m of the index):
#   A  restarted graph   every sampled row must find itself:
#                          SELECT DISTANCE(v, @q, m) FROM T ORDER BY DISTANCE(v, @q, m) LIMIT 1       -- @q = the row's own vector
#                        (nearest distance 0; a duplicate vector is as good as the row itself).  The EXPLAIN of that probe must show
#                        "Vector index search" first (after ANALYZE TABLE, because persisted stale statistics can turn the plan
#                        into a table scan, which would pass vacuously); a table whose probe cannot be made to use the index
#                        gets NO verdict.  A miss is retried with innodb_hnsw_ef_search = 100000: found then = "narrow" (the default
#                        search width was too small), not found = "unreachable" (the graph cannot get to the node).
#   B  new rows          VECTOR_RESTART_NEW_ROWS (default 100) rows with fresh random vectors are inserted, one statement each.  This is the
#                        only way to see a label counter / watermark that did not persist: the labels are handed out AGAIN and the
#                        new nodes overwrite old ones.
#   C  after the inserts every new row must find itself, and every old row that passed in A must still do so ("regressed").
#   D  ONE clean restart (SHUTDOWN, start on the same datadir) for the whole server, then the new rows and the old rows are swept again.  This is
#                        the phase that reads back what the incremental INSERT path persisted: init data and DDL churn are written by the build path, and
#                        a graph that CrashRecovery's restart shows intact can still have lost every back-link of the rows inserted since (measured:
#                        neighbors_not_persisted passed A-C on all 8 models).
#
# Output: one line per table,
#   VectorRestartCheck OK test.vidx_small metric=EUCLIDEAN rows=412 plan=index | restarted: checked=412 unreachable=0 narrow=0 | new rows: 100 inserted, 0 unreachable | old rows regressed 0 [1.4s]
#
# Status: STATUS_DATABASE_CORRUPTION when a table shows unreachable rows (A, B or C) or too many narrow ones (see judge()).
#   VECTOR_RESTART_MAX_ROWS=n      rows checked per table in A (default 1500; a deterministic stride sample when the table is larger)
#   VECTOR_RESTART_NEW_ROWS=n      rows inserted in B (default 100; 0 = skip B and C)
#   VECTOR_RESTART_TABLES=a,b      only these tables, schema `test` or schema.table (default: every table with a vector index)
#   VECTOR_RESTART_BUDGET=s        stop starting new tables after s seconds (default 120)
#   VECTOR_RESTART_NARROW_PCT=p    narrow misses tolerated, percent of the rows checked (default 2)
#   VECTOR_RESTART_CLEAN_RESTART=0 no clean restart after phases A-C (default 1: SHUTDOWN, start, sweep again = phase D)
#   VECTOR_RESTART_ENFORCE=0       only log, never fail
#
# Usage: --reporter=...,CrashRecovery,VectorRestartCheck     (it must come AFTER CrashRecovery in the list)
# With this reporter loaded, CrashRecovery does not rebuild tables that have a vector index (OPTIMIZE / REPAIR / ALTER
# ... ENGINE would build a fresh graph, and this check would never see the one that survived the crash).

package GenTest::Reporter::VectorRestartCheck;

require Exporter;
@ISA = qw(GenTest::Reporter);

use strict;
use DBI;
use Time::HiRes qw(time);
use GenTest;
use GenTest::Constants;
use GenTest::Reporter;
use GenTest::VectorQuery;
use DBServer::DBServer;
use DBServer::MySQL::MySQLd;
use File::Copy;

# Own vectors compare equal at this distance (cosine distance of a float32 vector with itself is not exactly 0).
my $EPS = 1e-6;
my $index_used_text = 'Vector index search';

# ---- pure helpers (unit-tested without a server) --------------------------------

# Comma separated "schema.table" / "table" list -> list of [schema, table] (schema defaults to `test`);
# anything that is not a plain identifier is dropped (these names go into SQL).
sub parse_table_list {
	my ($s) = @_;
	return () unless defined $s && $s ne '';
	my @out;
	foreach my $x (map { my $y = $_; $y =~ s/^\s+|\s+$//g; $y } split /,/, $s) {
		next unless $x =~ /^(?:([A-Za-z_][A-Za-z0-9_]*)\.)?([A-Za-z_][A-Za-z0-9_]*)$/;
		push @out, [ defined $1 ? $1 : 'test', $2 ];
	}
	return @out;
}

# See GenTest::VectorQuery::parse_metric.
sub parse_metric { return GenTest::VectorQuery::parse_metric(@_) }

# The N of "vector(N)" (an information_schema COLUMN_TYPE), or undef.
sub parse_dim {
	my ($type) = @_;
	return $1 + 0 if defined $type && $type =~ /^vector\((\d+)\)$/i;
	return undef;
}

# At most $max of @$ids, evenly spread (first and last included), in the original order.
sub sample_ids {
	my ($ids, $max) = @_;
	my $n = scalar @$ids;
	return @$ids if $n <= $max || $max < 1;
	return ($ids->[0]) if $max == 1;
	my @out;
	for my $k (0 .. $max - 1) {
		push @out, $ids->[ int($k * ($n - 1) / ($max - 1) + 0.5) ];
	}
	my %seen;
	return grep { !$seen{$_}++ } @out;
}

# A tiny deterministic generator (no Perl rand(): RQG runs must be reproducible, see the 2026-10-26 seed work).
# State is a hashref {s}; returns a float in [0,1).
sub lcg {
	my ($st) = @_;
	$st->{s} = ($st->{s} * 1103515245 + 12345) % 2147483648;
	return $st->{s} / 2147483648;
}

# "[a,b,...]" with $dim components, never the zero vector (cosine is undefined there, the server refuses it).
sub random_vector_text {
	my ($dim, $st) = @_;
	my @c = map { sprintf('%.5f', lcg($st) * 200 - 100) } 1 .. $dim;
	$c[0] = '1.00000' if !grep { $_ != 0 } @c;
	return '[' . join(',', @c) . ']';
}

# Tolerated misses.  A clean server leaves a few nodes unreachable in two situations this check cannot tell from restart damage
# (both reproduce WITHOUT any restart, measured 2026-11-02 on the clean release binary): very high dimension, where random vectors
# are nearly equidistant and a new node can end up with no inbound edge (vx_offpage_vec, 3000-d: 1-7 of 100 new rows, plus old rows
# orphaned by the inserts), and the occasional row lost around OPTIMIZE (~1 in 150-700, see the 2026-10-13 sweep).  Persistence damage
# is not subtle: a neighbour list that is never written, a node stored on the wrong layer or a label reissued hits a large share of
# the nodes.  So ordinary tables get a small tolerance and high-dimension ones a loose one.
sub tolerance {
	my ($n, $dim) = @_;
	my $pct = (defined $dim && $dim > 1000) ? 10 : 1;
	my $t = int($n * $pct / 100 + 0.999999);
	return $t < 1 ? 1 : $t;
}

# For the in-memory phases B and C: a fifth of the rows, at least 3.
sub tolerance_mem {
	my ($n) = @_;
	my $t = int($n * 0.2 + 0.999999);
	return $t < 3 ? 3 : $t;
}

# Phase E allowance: rows lost by inserting after the restart.  A multiple of what the same inserts lost before it (phase C) plus a floor of 1% of
# the pool (at least 3).
sub e_allowed {
	my ($before_lost, $pool) = @_;
	my $floor = int(($pool || 0) * 0.01 + 0.999999);
	$floor = 3 if $floor < 3;
	return 3 * ($before_lost || 0) + $floor;
}

# Decision for one table.  $c has: checked, unreachable, narrow (phase A); new_inserted, new_unreachable (B/C); regressed, old_checked (C).
# Narrow misses (found only with a very wide search) are tolerated up to $narrow_pct percent of the rows checked, at least 3.
# Returns ('ok'|'fail', reason text).
sub judge {
	my ($c, $narrow_pct, $dim) = @_;
	$narrow_pct = 2 unless defined $narrow_pct;
	my @why;
	# A probe that fails is not evidence of a healthy graph: without this a table where every probe errors is reported OK.
	my $tp = tolerance($c->{asked} || 0, undef);
	push @why, "$c->{errored} of $c->{asked} probes failed with a statement error after the crash recovery (allowed $tp)" if ($c->{errored} || 0) > $tp;
	# No tolerance: every id asked about was listed or inserted earlier and nothing deletes during the check, so a
	# row that is no longer there is lost data (the sweeps count it as skipped, not as unreachable).
	push @why, "$c->{gone} row(s) that the check had listed or inserted are no longer in the table" if $c->{gone};
	my $ta = tolerance($c->{checked}, $dim);
	push @why, "$c->{unreachable} of $c->{checked} restarted row(s) unreachable (allowed $ta)" if $c->{unreachable} > $ta;
	# B / C are IN-MEMORY results (no restart between the inserts and the sweep): rows a clean server leaves unreachable on clustered or very
	# high-dimension data (the PS-11780 / PS-11828 class, measured on the clean binary: vx_stream_cl 6 of 100 new rows, 10 of 1500 old rows).  They
	# only fail when the loss is catastrophic (a label reissued over a live node would hit far more than a fifth of the rows).
	my $tb = tolerance_mem($c->{new_inserted});
	push @why, "$c->{new_unreachable} of $c->{new_inserted} new row(s) unreachable in memory (allowed $tb)" if $c->{new_unreachable} > $tb;
	my $tc = tolerance_mem($c->{old_checked} || $c->{checked});
	push @why, "$c->{regressed} old row(s) lost after the inserts (allowed $tc)" if $c->{regressed} > $tc;
	if ($c->{restarted_again}) {
		# D is DIFFERENTIAL: only rows that were found in memory just before the restart are asked about, so whatever is lost was lost BY the
		# restart, and the quality of the graph (dimension, clusters) does not matter.  Strict tolerance for every table.
		my $te = tolerance($c->{rs_new_checked}, undef);
		push @why, "$c->{rs_new_unreachable} of $c->{rs_new_checked} rows inserted by the check cannot be found after a clean restart (allowed $te)" if $c->{rs_new_unreachable} > $te;
		my $tf = tolerance($c->{rs_old_checked}, undef);
		push @why, "$c->{rs_old_unreachable} of $c->{rs_old_checked} rows that were found before cannot be found after a clean restart (allowed $tf)" if $c->{rs_old_unreachable} > $tf;
		# A probe that ERRORS after the restart is a row that answered just before it and now does not: not "no evidence".
		my $ts = tolerance($c->{rs_asked} || 0, undef);
		push @why, "$c->{rs_errored} of $c->{rs_asked} probes failed with a statement error after a clean restart (allowed $ts)" if ($c->{rs_errored} || 0) > $ts;
	}
	if ($c->{e_ran}) {
		my $te = e_allowed($c->{regressed}, $c->{e_pool});
		push @why, "$c->{e_lost} of $c->{e_pool} rows lost by inserting after the clean restart (the same inserts before it lost $c->{regressed}; allowed $te): a label counter that did not survive the restart reissues labels of live nodes"
			if $c->{e_lost} > $te;
		my $tn = tolerance_mem($c->{e_inserted});
		push @why, "$c->{e_new_unreachable} of $c->{e_inserted} rows inserted after the clean restart unreachable in memory (allowed $tn)" if $c->{e_new_unreachable} > $tn;
	}
	# An INSERT refused with a duplicate-key or corruption error on the vector index: a graph label handed out twice (a counter or watermark that did
	# not survive the recovery).  B runs after CrashRecovery's SIGKILL restart, E after the clean one.
	push @why, "an INSERT after the crash recovery failed with a vector-index error: $c->{b_insert_damage}" if $c->{b_insert_damage};
	push @why, "an INSERT after the clean restart failed with a vector-index error: $c->{e_insert_damage}" if $c->{e_insert_damage};
	my $allowed = $c->{checked} * $narrow_pct / 100;
	$allowed = 3 if $allowed < 3;
	push @why, "$c->{narrow} narrow misses of $c->{checked} (allowed " . int($allowed) . ")" if $c->{narrow} > $allowed;
	return @why ? ('fail', join('; ', @why)) : ('ok', '');
}

# A table that "passed" without a single row of phase A being probed was not checked.
sub nothing_probed {
	my ($verdict, $c) = @_;
	return ($verdict eq 'ok' && !$c->{checked}) ? 1 : 0;
}

# No table with a verdict is a failed run, unless enforcement is off.  A worse status (restart failed) is kept, and
# STATUS_TEST_FAILURE is below the crash and corruption statuses, so this never hides them.
sub final_status {
	my ($status, $checked, $enforce) = @_;
	return STATUS_TEST_FAILURE if !$checked && $enforce && $status < STATUS_TEST_FAILURE;
	return $status;
}

# Which columns an INSERT needs besides the vector, from information_schema.columns rows
# [name, data_type, is_nullable, column_default, extra].  Returns a hashref name => SQL expression, with the markers 'VEC' (the vector
# column) and 'PK' (a non-auto-increment primary key: the caller supplies max+n), or undef when a required column cannot be filled.
# Columns that are nullable, have a default, auto-increment or are generated are left out.
sub insert_plan {
	my ($cols, $vcol, $pk) = @_;
	my %plan;
	foreach my $c (@$cols) {
		my ($name, $type, $nullable, $default, $extra) = map { defined $_ ? $_ : '' } @$c;
		if ($name eq $vcol) { $plan{$name} = 'VEC'; next; }
		next if $extra =~ /auto_increment|GENERATED/i;
		if ($name eq $pk) { $plan{$name} = 'PK'; next; }
		next if uc($nullable) eq 'YES' || $default ne '';
		my $v = fill_value($type);
		return undef unless defined $v;
		$plan{$name} = $v;
	}
	return \%plan;
}

# A harmless value for a NOT NULL column without a default, or undef for a type this does not know.
sub fill_value {
	my ($type) = @_;
	$type = lc($type // '');
	return '0' if $type =~ /^(tinyint|smallint|mediumint|int|integer|bigint|decimal|numeric|float|double|bit)$/;
	return "'2000'" if $type eq 'year';
	return "'rst'" if $type =~ /^(char|varchar|tinytext|text|mediumtext|longtext)$/;
	return "''" if $type =~ /^(binary|varbinary|tinyblob|blob|mediumblob|longblob)$/;
	return "'2000-01-01'" if $type eq 'date';
	return "'2000-01-01 00:00:00'" if $type =~ /^(datetime|timestamp)$/;
	return "'00:00:00'" if $type eq 'time';
	return "CAST('{}' AS JSON)" if $type eq 'json';
	return undef;
}

sub summary_line {
	my ($v, $label, $metric, $rows, $plan, $c, $secs, $why) = @_;
	my $again = $c->{restarted_again}
		? sprintf(" | after a clean restart: new rows %d/%d unreachable, old rows %d/%d unreachable", $c->{rs_new_unreachable}, $c->{rs_new_checked}, $c->{rs_old_unreachable}, $c->{rs_old_checked})
		: '';
	$again .= sprintf(" | inserting again after it: %d inserted, %d of %d earlier rows lost (before the restart: %d)", $c->{e_inserted}, $c->{e_lost}, $c->{e_pool}, $c->{regressed})
		if $c->{e_ran};
	return sprintf("VectorRestartCheck %s %s metric=%s rows=%d plan=%s | restarted: checked=%d unreachable=%d narrow=%d | new rows: %d inserted, %d unreachable | old rows regressed %d%s [%.1fs]%s",
		uc($v), $label, $metric, $rows, $plan, $c->{checked}, $c->{unreachable}, $c->{narrow}, $c->{new_inserted}, $c->{new_unreachable},
		$c->{regressed}, $again, $secs, ($why ? " -- $why" : ''));
}

# ---- the check (needs a server) ---------------------------------------------------

# The probe used by A and C: ('skip') no evidence (the vector is NULL), ('error', text) a statement failed, ('none') no row, else ('ok', distance).
# An error is NOT the same as no evidence: after the clean restart (phase D) it is a row that answered before and no longer does.
sub probe_own_vector {
	my ($dbh, $T, $pk, $col, $metric, $id) = @_;
	$dbh->do("SET \@vrc_q = NULL");
	$dbh->do("SELECT `$col` INTO \@vrc_q FROM $T WHERE `$pk` = $id");
	return ('error', $dbh->errstr) if $dbh->err;
	my ($isnull) = $dbh->selectrow_array("SELECT \@vrc_q IS NULL");
	return ('error', $dbh->errstr) if $dbh->err;
	return ('skip') if $isnull;
	my $x = $dbh->selectall_arrayref("SELECT DISTANCE(`$col`, \@vrc_q, '$metric') FROM $T ORDER BY DISTANCE(`$col`, \@vrc_q, '$metric') LIMIT 1");
	return ('error', $dbh->errstr) if $dbh->err;
	return ('none') unless $x && @$x;
	return ('ok', $x->[0][0]);
}

# Sweep @ids: returns { checked, skipped, errored, first_error, found => [ids that found themselves], unreachable => [ids], narrow => [ids] }.
# 'skipped' = no evidence (NULL vector), 'errored' = a statement failed (counted in neither checked nor skipped).
sub sweep_ids {
	my ($dbh, $T, $pk, $col, $metric, $ids) = @_;
	my %r = (checked => 0, skipped => 0, errored => 0, first_error => undef, found => [], unreachable => [], narrow => []);
	my @missed;
	foreach my $id (@$ids) {
		my ($st, $d) = probe_own_vector($dbh, $T, $pk, $col, $metric, $id);
		if ($st eq 'error') { $r{errored}++; $r{first_error} //= $d; next; }
		if ($st eq 'skip') { $r{skipped}++; next; }
		$r{checked}++;
		if ($st eq 'ok' && GenTest::VectorQuery::self_match($d, $EPS)) { push @{$r{found}}, $id; next; }
		push @missed, $id;
	}
	if (@missed) {
		$dbh->do("SET SESSION innodb_hnsw_ef_search = 100000");
		foreach my $id (@missed) {
			my ($st, $d) = probe_own_vector($dbh, $T, $pk, $col, $metric, $id);
			if ($st eq 'error') { $r{checked}--; $r{errored}++; $r{first_error} //= $d; next; }
			if ($st eq 'skip') { $r{checked}--; $r{skipped}++; next; }
			if ($st eq 'ok' && GenTest::VectorQuery::self_match($d, $EPS)) { push @{$r{narrow}}, $id; } else { push @{$r{unreachable}}, $id; }
		}
		$dbh->do("SET SESSION innodb_hnsw_ef_search = DEFAULT");
	}
	return \%r;
}

# Does the own-vector probe of the first row go through the vector index?  ANALYZE first: persisted statistics from before the
# kill may make the optimizer scan.  Returns 1/0.
sub probe_uses_index {
	my ($dbh, $T, $pk, $col, $metric, $id) = @_;
	my $try = sub {
		$dbh->do("SET \@vrc_q = NULL");
		$dbh->do("SELECT `$col` INTO \@vrc_q FROM $T WHERE `$pk` = $id");
		my $rows = GenTest::VectorQuery::probe_rows($dbh,
			"EXPLAIN SELECT DISTANCE(`$col`, \@vrc_q, '$metric') FROM $T ORDER BY DISTANCE(`$col`, \@vrc_q, '$metric') LIMIT 1");
		return 0 unless $rows;
		my $text = join("\n", map { join(' ', map { $_ // '' } @$_) } @$rows);
		return $text =~ /\Q$index_used_text\E/i ? 1 : 0;
	};
	return 1 if $try->();
	$dbh->do("ANALYZE TABLE $T");
	return $try->();
}

# Insert $count random rows through the incremental INSERT path (the vectors come from the LCG seeded with $seed: phases B and E use different
# seeds, so the rows of one phase are never exact duplicates of the other's).  Returns (\@new_ids, undef, damage), or (undef, note, damage) when
# nothing could be inserted; damage is the first INSERT error that says the index is damaged, undef if none did.
sub insert_new_rows {
	my ($dbh, $schema, $table, $pk, $col, $dim, $count, $seed, $last_id) = @_;
	my $T = "`$schema`.`$table`";
	my $cols = $dbh->selectall_arrayref("SELECT column_name, data_type, is_nullable, column_default, extra FROM information_schema.columns " .
		"WHERE table_schema = ? AND table_name = ? ORDER BY ordinal_position", undef, $schema, $table);
	my $plan = insert_plan($cols || [], $col, $pk);
	return (undef, "an INSERT needs a column this check cannot fill, the insert phases are skipped") if !$plan;
	my @names = sort keys %$plan;
	my $col_list = join(',', map { "`$_`" } @names);
	my ($max_pk) = $dbh->selectrow_array("SELECT MAX(`$pk`) FROM $T");
	my $next_pk = (defined $max_pk ? $max_pk : $last_id) + 1;
	my $st = { s => $seed };
	my (@new_ids, $failed, $damage);
	$failed = 0;
	for my $i (1 .. $count) {
		my $vec = random_vector_text($dim, $st);
		my $pk_val = $next_pk;
		my $vals = join(',', map { my $e = $plan->{$_};
			$e eq 'VEC' ? "STRING_TO_VECTOR('$vec')" : $e eq 'PK' ? $pk_val : $e } @names);
		$dbh->do("INSERT INTO $T ($col_list) VALUES ($vals)");
		if ($dbh->err) { $damage //= insert_damage($dbh->err, $dbh->errstr); $failed++; $next_pk++ if $plan->{$pk} && $plan->{$pk} eq 'PK'; last if $i == 1 || $failed > $count / 2; next; }
		my $new_id = ($plan->{$pk} && $plan->{$pk} eq 'PK') ? $pk_val : $dbh->{mysql_insertid};
		$next_pk = $new_id + 1;
		push @new_ids, $new_id;
	}
	return (undef, "no new row could be inserted (" . ($dbh->errstr || 'unknown') . "), the insert phases are skipped", $damage) unless @new_ids;
	return (\@new_ids, undef, $damage);
}

# An INSERT error that says the vector index itself is damaged, as opposed to the table refusing a row (memory cap, lock timeout, a user unique
# key).  ER_DUP_KEY (1022, "Can't write; duplicate key in table") is what a reissued graph label looks like: the aux table already holds that
# label.  A clean server never answered either error to these inserts (16 clean trials, none).  Returns the text or undef.
sub insert_damage {
	my ($errno, $errstr) = @_;
	return undef unless defined $errno && $errno;
	return $errstr if $errno == 1022 || $errno == 1712 || (defined $errstr && $errstr =~ /is corrupted/i);
	return undef;
}

sub check_table {
	my ($dbh, $schema, $table, $max_rows, $new_rows) = @_;
	my %c = (checked => 0, unreachable => 0, narrow => 0, new_inserted => 0, new_unreachable => 0, regressed => 0, old_checked => 0, restarted_again => 0, rs_new_checked => 0, rs_new_unreachable => 0, rs_old_checked => 0, rs_old_unreachable => 0, rs_asked => 0, rs_errored => 0, e_ran => 0, e_inserted => 0, e_new_unreachable => 0, e_pool => 0, e_lost => 0);
	my $T = "`$schema`.`$table`";
	my $label = "$schema.$table";
	my %r = (label => $label, counts => \%c, plan => 'index', rows => 0, metric => 'EUCLIDEAN');

	my ($name, $ddl) = $dbh->selectrow_array("SHOW CREATE TABLE $T");
	return { skip => "could not read the table definition (" . ($dbh->errstr || 'unknown') . ")" } if $dbh->err || !defined $ddl;
	my $metric = parse_metric($ddl);
	return { skip => "index metric not supported by this check" } unless defined $metric;
	$r{metric} = $metric;

	my $vcols = $dbh->selectall_arrayref("SELECT DISTINCT s.column_name, c.column_type FROM information_schema.statistics s " .
		"JOIN information_schema.columns c ON c.table_schema = s.table_schema AND c.table_name = s.table_name AND c.column_name = s.column_name " .
		"WHERE s.table_schema = ? AND s.table_name = ? AND s.index_type = 'VECTOR'", undef, $schema, $table);
	return { skip => "no single vector index column" } unless $vcols && @$vcols == 1;
	my ($col, $ctype) = @{$vcols->[0]};
	my $dim = parse_dim($ctype);
	my $pk = GenTest::VectorQuery::primary_key($dbh, $schema, $table);
	return { skip => "no single-column primary key" } unless defined $pk;

	my $ids = $dbh->selectcol_arrayref("SELECT `$pk` FROM $T ORDER BY `$pk`");
	return { skip => "could not list the rows (" . ($dbh->errstr || 'unknown') . ")" } if $dbh->err || !$ids;
	$r{rows} = scalar @$ids;
	return { skip => "fewer than 2 rows" } if @$ids < 2;
	return { skip => "primary key is not numeric" } if grep { !/^\d+$/ } @$ids[0, -1];

	# Exact duplicate vectors are the PS-11780 class: a clean server cannot find every such row by its own vector, before a restart
	# as well as after (all of vx_dup_a / vx_dup_b / vx_stream_dup failed on the clean binary, 2026-11-02).  Rows whose vector occurs more
	# than once are left out of the sweeps; a table where more than 20% of the rows are duplicates gets no verdict (the unique rows of such a graph are unreliable too, measured: vx_dup_b).  Only the first 5000 rows are looked at
	# (SHA2 of the vector, so a 3000-d table does not ship 24 KB per row; this build has no MD5()).
	my $sums = $dbh->selectall_arrayref("SELECT `$pk`, SHA2(`$col`, 256) FROM $T ORDER BY `$pk` LIMIT 5000");
	return { skip => "could not tell whether the table holds duplicate vectors (" . ($dbh->errstr || 'unknown') . "), no verdict" } if $dbh->err || !$sums;
	my %dup_id;
	{
		my %count;
		$count{$_->[1]}++ foreach @$sums;
		%dup_id = map { $_->[0] => 1 } grep { $count{$_->[1]} > 1 } @$sums;
		my $n_dup = scalar keys %dup_id;
		if ($n_dup > @$sums * 0.2) {
			return { skip => sprintf("%d of %d rows share their vector with another row (PS-11780 class, no verdict)", $n_dup, scalar @$sums) };
		}
		$r{dup_rows} = $n_dup;
		$ids = [ grep { !$dup_id{$_} } @$ids ];
		return { skip => "fewer than 2 rows with a unique vector" } if @$ids < 2;
	}

	unless (probe_uses_index($dbh, $T, $pk, $col, $metric, $ids->[0])) {
		return { skip => "the own-vector probe does not use the vector index even after ANALYZE (no verdict)" };
	}

	# A
	my @sample = sample_ids($ids, $max_rows);
	my $a = sweep_ids($dbh, $T, $pk, $col, $metric, \@sample);
	$c{checked} = $a->{checked};
	$c{errored} = $a->{errored};
	$c{gone} += $a->{skipped};
	$c{asked} = scalar @sample;
	$r{first_error} = $a->{first_error};
	$c{unreachable} = scalar @{$a->{unreachable}};
	$c{narrow} = scalar @{$a->{narrow}};
	$r{state} = { T => $T, pk => $pk, col => $col, metric => $metric, old_found => $a->{found}, new_ids => [] };
	$r{first_unreachable} = [ @{$a->{unreachable}}[0 .. ($#{$a->{unreachable}} < 5 ? $#{$a->{unreachable}} : 5)] ];

	# B + C
	$r{dim} = $dim;
	$r{state}{schema} = $schema; $r{state}{table} = $table; $r{state}{dim} = $dim; $r{state}{last_id} = $ids->[-1];
	if ($new_rows > 0 && defined $dim) {
		my ($new_ids, $note, $damage) = insert_new_rows($dbh, $schema, $table, $pk, $col, $dim, $new_rows, 20260102, $ids->[-1]);
		$c{b_insert_damage} = $damage if $damage;
		if ($note) {
			$r{insert_note} = $note;
		} else {
			$c{new_inserted} = scalar @$new_ids;
			my $n = sweep_ids($dbh, $T, $pk, $col, $metric, $new_ids);
			$r{state}{new_ids} = $n->{found};      # phase D asks about the rows that WERE reachable in memory, so a weak graph cannot look like restart damage
			$c{new_unreachable} = scalar @{$n->{unreachable}};
			$c{gone} += $n->{skipped};
			$r{first_new_unreachable} = [ @{$n->{unreachable}}[0 .. ($#{$n->{unreachable}} < 5 ? $#{$n->{unreachable}} : 5)] ];
			my $o = sweep_ids($dbh, $T, $pk, $col, $metric, $a->{found});
			$c{errored} += $n->{errored} + $o->{errored};
			$c{asked} += @$new_ids + @{$a->{found}};
			$r{first_error} //= $n->{first_error} // $o->{first_error};
			$c{old_checked} = $o->{checked};
			$r{state}{old_found} = $o->{found};
			$c{regressed} = scalar @{$o->{unreachable}};
			$c{gone} += $o->{skipped};
			$r{first_regressed} = [ @{$o->{unreachable}}[0 .. ($#{$o->{unreachable}} < 5 ? $#{$o->{unreachable}} : 5)] ];
		}
	}
	return \%r;
}

# Phase D, after the clean restart: the rows this check inserted (their graph links were written by the incremental INSERT path) and the
# rows that were fine in A must still find themselves.  Fills the rs_* counters.
sub recheck_table {
	my ($dbh, $r) = @_;
	my $s = $r->{state} or return;
	my $c = $r->{counts};
	$c->{restarted_again} = 1;
	$c->{rs_asked} = scalar(@{$s->{new_ids}}) + scalar(@{$s->{old_found}});
	my @pool;
	if (@{$s->{new_ids}}) {
		my $n = sweep_ids($dbh, $s->{T}, $s->{pk}, $s->{col}, $s->{metric}, $s->{new_ids});
		$c->{rs_new_checked} = $n->{checked};
		$c->{gone} += $n->{skipped};
		$c->{rs_new_unreachable} = scalar @{$n->{unreachable}};
		$c->{rs_errored} += $n->{errored};
		$r->{rs_first_error} //= $n->{first_error};
		push @pool, @{$n->{found}};
		$r->{first_rs_new} = [ @{$n->{unreachable}}[0 .. ($#{$n->{unreachable}} < 5 ? $#{$n->{unreachable}} : 5)] ];
	}
	my $o = sweep_ids($dbh, $s->{T}, $s->{pk}, $s->{col}, $s->{metric}, $s->{old_found});
	$c->{rs_old_checked} = $o->{checked};
	$c->{gone} += $o->{skipped};
	$c->{rs_old_unreachable} = scalar @{$o->{unreachable}};
	$c->{rs_errored} += $o->{errored};
	$r->{rs_first_error} //= $o->{first_error};
	push @pool, @{$o->{found}};
	$s->{pool} = \@pool;
	$r->{first_rs_old} = [ @{$o->{unreachable}}[0 .. ($#{$o->{unreachable}} < 5 ? $#{$o->{unreachable}} : 5)] ];
}

# Phase E, still on the restarted server: insert again and see whether rows that were fine a moment ago get lost.  A label counter that did not
# survive the restart (label_counter_not_persisted, watermark_never_raised) hands out labels that already belong to live nodes, and each reissued
# label overwrites a node.  Phases B/C cannot see that (the loss is a few percent of the rows, inside their in-memory tolerance, and the counter
# went stale at the SIGKILL before them); here the pool is every row found after the restart and the allowance is relative to what the same
# number of inserts lost BEFORE the restart (phase C, `regressed`), so a lossy graph does not look like a stale counter.
sub churn_after_restart {
	my ($dbh, $r, $new_rows) = @_;
	my $s = $r->{state} or return;
	my $c = $r->{counts};
	return unless $new_rows > 0 && defined $s->{dim} && $s->{pool} && @{$s->{pool}};
	my ($new_ids, $note, $damage) = insert_new_rows($dbh, $s->{schema}, $s->{table}, $s->{pk}, $s->{col}, $s->{dim}, $new_rows, 20260103, $s->{last_id});
	$c->{e_insert_damage} = $damage if $damage;
	if ($note) { $r->{e_note} = $note; return; }
	$c->{e_ran} = 1;
	$c->{e_inserted} = scalar @$new_ids;
	my $n = sweep_ids($dbh, $s->{T}, $s->{pk}, $s->{col}, $s->{metric}, $new_ids);
	$c->{e_new_unreachable} = scalar @{$n->{unreachable}};
	my $p = sweep_ids($dbh, $s->{T}, $s->{pk}, $s->{col}, $s->{metric}, $s->{pool});
	$c->{errored} += $n->{errored} + $p->{errored};
	$c->{asked} += @$new_ids + @{$s->{pool}};
	$r->{first_error} //= $n->{first_error} // $p->{first_error};
	$c->{e_pool} = $p->{checked};
	$c->{gone} += $n->{skipped} + $p->{skipped};
	$c->{e_lost} = scalar @{$p->{unreachable}};
	$r->{first_e_lost} = [ @{$p->{unreachable}}[0 .. ($#{$p->{unreachable}} < 5 ? $#{$p->{unreachable}} : 5)] ];
}

# SHUTDOWN and start again on the same datadir (CrashRecovery's restart was after a SIGKILL).  Returns (1) or (0, reason).
sub restart_server {
	my ($reporter) = @_;
	my $server = $reporter->properties->servers->[0];
	return (0, "no server object") unless $server;
	my $log = $server->errorlog;
	say("VectorRestartCheck: clean restart (SHUTDOWN, then start on the same datadir): the in-memory graph is gone, it is read back from the aux tables");
	$server->stopServer();
	move($log, $log . '_before_clean_restart') if defined $log && -f $log;
	$server->setStartDirty(1);
	my $st = $server->startServer();
	return (0, "the server did not come back (startServer status " . (defined $st ? $st : 'undef') . ")") if !defined $st || $st != DBSTATUS_OK;
	return (1);
}

sub report {
	my $reporter = shift;
	my $dbh = DBI->connect($reporter->dsn(), undef, undef, { PrintError => 0, RaiseError => 0, mysql_auto_reconnect => 0 });
	my $enforce = defined $ENV{VECTOR_RESTART_ENFORCE} ? $ENV{VECTOR_RESTART_ENFORCE} : 1;
	unless ($dbh) {
		say("VectorRestartCheck: NO VERDICT, the server could not be reached ($DBI::errstr)");
		return $enforce ? STATUS_TEST_FAILURE : STATUS_OK;
	}

	my $max_rows = $ENV{VECTOR_RESTART_MAX_ROWS} || 1500;
	my $new_rows = defined $ENV{VECTOR_RESTART_NEW_ROWS} ? $ENV{VECTOR_RESTART_NEW_ROWS} : 100;
	my $budget = $ENV{VECTOR_RESTART_BUDGET} || 120;
	my $narrow_pct = defined $ENV{VECTOR_RESTART_NARROW_PCT} ? $ENV{VECTOR_RESTART_NARROW_PCT} : 2;

	my ($uptime) = (map { $_->[1] } grep { $_->[0] eq 'Uptime' } @{ $dbh->selectall_arrayref("SHOW GLOBAL STATUS LIKE 'Uptime'") || [] });
	say("VectorRestartCheck: server uptime " . (defined $uptime ? $uptime : '?') . "s (it should be the RECOVERED server, i.e. this reporter must come after CrashRecovery)");

	my @tables = parse_table_list($ENV{VECTOR_RESTART_TABLES});
	unless (@tables) {
		my $rows = $dbh->selectall_arrayref("SELECT DISTINCT table_schema, table_name FROM information_schema.statistics " .
			"WHERE index_type = 'VECTOR' AND table_schema NOT IN ('mysql','sys','information_schema','performance_schema') ORDER BY 1, 2");
		@tables = map { [ $_->[0], $_->[1] ] } @{ $rows || [] };
	}

	my ($status, $failed, $checked, $skipped) = (STATUS_OK, 0, 0, 0);
	my $t_start = time;
	my @done;    # [result, seconds] of every table that got a verdict so far
	foreach my $t (@tables) {
		if (time - $t_start > $budget) { say("VectorRestartCheck: time budget of ${budget}s used up, remaining tables not checked"); last; }
		my ($schema, $table) = @$t;
		my $t0 = time;
		my $r = check_table($dbh, $schema, $table, $max_rows, $new_rows);
		if ($r->{skip}) { say("VectorRestartCheck SKIP $schema.$table: $r->{skip}"); $skipped++; next; }
		push @done, [ $r, time - $t0 ];
	}

	# One clean restart for all tables: what the graph looks like after being READ BACK from the aux tables.  The kill-and-recover that came
	# before (CrashRecovery) checks the old data; the rows inserted above went in through the incremental INSERT path, whose persistence is
	# what a mutant like neighbors_not_persisted breaks (the build path, used by init and by the DDL churn, writes the graph another way).
	my $restart = defined $ENV{VECTOR_RESTART_CLEAN_RESTART} ? $ENV{VECTOR_RESTART_CLEAN_RESTART} : 1;
	my $restart_failed;
	if ($restart && grep { $_->[0]{state} } @done) {
		my ($ok, $why) = restart_server($reporter);
		if ($ok) {
			$dbh = DBI->connect($reporter->dsn(), undef, undef, { PrintError => 0, RaiseError => 0, mysql_auto_reconnect => 0 });
			if ($dbh) {
				recheck_table($dbh, $_->[0]) foreach @done;
				my $e_start = time;
				foreach my $d (@done) {
					if (time - $e_start > $budget) { say("VectorRestartCheck: time budget of ${budget}s used up for the insert-after-restart phase, remaining tables not churned"); last; }
					churn_after_restart($dbh, $d->[0], $new_rows);
				}
			}
			else { $restart_failed = "connect after the clean restart failed"; }
		} else {
			$restart_failed = $why;
		}
		if (defined $restart_failed) {
			say("VectorRestartCheck: the clean restart FAILED: $restart_failed");
			$status = STATUS_DATABASE_CORRUPTION if $enforce;
		}
	}

	foreach my $d (@done) {
		my ($r, $secs) = @$d;
		my ($v, $why) = judge($r->{counts}, $narrow_pct, $r->{dim});
		if (nothing_probed($v, $r->{counts})) {
			say("VectorRestartCheck SKIP $r->{label}: no row could be probed (no verdict)");
			$skipped++;
			next;
		}
		say(summary_line($v, $r->{label}, $r->{metric}, $r->{rows}, $r->{plan}, $r->{counts}, $secs, $why));
		say("VectorRestartCheck $r->{label}: $r->{dup_rows} row(s) with a duplicated vector left out of the sweeps (PS-11780 class)") if $r->{dup_rows};
		say("VectorRestartCheck $r->{label}: $r->{insert_note}") if $r->{insert_note};
		say("VectorRestartCheck $r->{label}: after the restart: $r->{e_note}") if $r->{e_note};
		say("VectorRestartCheck $r->{label}: first statement error after the crash recovery: $r->{first_error}") if $r->{first_error};
		say("VectorRestartCheck $r->{label}: first statement error after the clean restart: $r->{rs_first_error}") if $r->{rs_first_error};
		foreach my $k (qw(first_unreachable first_new_unreachable first_regressed first_rs_new first_rs_old first_e_lost)) {
			(my $nice = $k) =~ s/_/ /g;
			say("VectorRestartCheck $r->{label}: $nice ids: " . join(',', @{$r->{$k}})) if $r->{$k} && @{$r->{$k}};
		}
		$checked++;
		if ($v eq 'fail') { $failed++; $status = STATUS_DATABASE_CORRUPTION if $enforce; }
	}
	say("VectorRestartCheck TOTAL: " . scalar(@tables) . " table(s) listed, $checked checked, $skipped skipped, $failed failed");
	say('VectorRestartCheck: nothing was checked: no table got a verdict') unless $checked;
	return final_status($status, $checked, $enforce);
}

sub type {
	return REPORTER_TYPE_ALWAYS;
}

1;
