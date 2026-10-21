# Copyright (C) 2026 Percona LLC and/or its affiliates.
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

# Index-vs-scan equivalence check for ANN queries.
#
# HNSW search is approximate, so the exact-comparison machinery of
# GenTest::Validator::Transformer (and ResultsetComparator) cannot be used:
# the index may legitimately miss a true neighbour. What an index answer may
# NOT do is contradict the data. For
#   SELECT ... FROM t [WHERE w] ORDER BY DISTANCE(v, q, m) LIMIT n
# this validator re-runs the query twice on a private helper connection inside
# ONE consistent snapshot -- once as written (served by the vector index) and
# once with every vector index ignored (exact scan + sort, no LIMIT) -- and
# requires of the index answer:
#   * at most n rows and no duplicate ids,
#   * every id is present in the exact result (so no phantom / stale-deleted /
#     filtered-out row can leak through the index),
#   * the distance reported for an id equals its exact distance (relative
#     tolerance), and distances are non-decreasing,
#   * EVERY non-vector column of a returned row equals the value the exact scan
#     reads for the same primary key (so a column that is only wrong when the row
#     is fetched through the vector index -- a VIRTUAL generated column, PS-11751
#     -- is caught on every ANN query, whatever columns the query selected),
#   * COMPLETENESS (query without a WHERE only): at least min(n, #rows) rows. An
#     approximate search may return the wrong neighbours, but it may not return
#     FEWER rows than were asked for while the table has them -- the exact scan of
#     the same snapshot lists every row, so the shortfall is unambiguous. (A WHERE
#     is applied after the search, so a short answer there is legitimate.) Found
#     with PS-11780: clusters of identical vectors make the graph disconnected and
#     the index returns one cluster's worth. A shortfall on a table that holds exact
#     duplicate vectors is that known bug (XFAIL); anywhere else it is a hard fail.
# plus a soft recall statistic (logged, never fails the run).
# These are the properties a result-affecting HNSW bug (dangling graph nodes
# after DML/rollback/online DDL, wrong visibility, stale candidates) violates
# while every plan-shape check still passes.
#
# Safety rails: runs on its own connection so the worker's session variables
# and open transaction are untouched; skips queries with hints, user
# variables, non-deterministic functions or an unusable primary key; throttled
# (VECTOR_EQUIV_EVERY, default 3: check every 3rd ANN query per worker); skips
# big tables (VECTOR_EQUIV_MAX_ROWS, default 5000); any helper-side SQL error
# (concurrent DDL, deadlock, timeout) is a skip, never a verdict.
# Opt a single query out with a /* NoVectorAnnEquivalence */ comment.

package GenTest::Validator::VectorAnnEquivalence;

require Exporter;
@ISA = qw(GenTest::Validator GenTest);

use strict;

use GenTest;
use GenTest::Constants;
use GenTest::Result;
use GenTest::Validator;
use GenTest::VectorQuery;

my $index_used_text = 'Vector index search';

# Known bug: a VIRTUAL generated column read through the vector index returns
# NULL/0 instead of its computed value. A violation whose ONLY mismatching
# columns are virtual generated columns is an expected failure (XFAIL); the
# same table behaving correctly is an unexpected pass (XPASS).
my $VIRTUAL_GCOL_BUG = 'PS-11751';
# Known bug: ANN returns fewer rows than LIMIT when the table holds clusters of
# identical vectors (neighbour selection fills every link with copies).
my $DUPLICATE_CLUSTER_BUG = 'PS-11780';
my $xfail_incomplete = 0;

# Tables built to exercise the duplicate-vector family (RQG's vx_dup_a, vx_dup_b ...).
# A completeness shortfall on them counts as PS-11780 even when no exact duplicate is
# live at that moment: after DELETE of a group of identical vectors the dead copies stay
# in the graph (DELETE never removes a node) and keep cutting the answers for rows
# inserted afterwards (measured: 8 of 8 short, once empty, with no duplicates left).
# This is scoped by table NAME on purpose, so a shortfall on any other table stays a hard
# failure; the complete results on these tables still feed the XPASS streak, so a fix of
# PS-11780 is noticed instead of being tolerated forever. VECTOR_DUP_TABLES_RE overrides
# the pattern.
sub duplicate_family_table {
	my $table = shift;
	my $re = $ENV{VECTOR_DUP_TABLES_RE} || '^vx_dup_';
	return (defined $table && $table =~ /$re/) ? 1 : 0;
}
# Known bug PS-11823: DELETE never removes a node and UPDATE adds one, so under churn the dead nodes keep crowding the candidate list and the index returns
# fewer rows than LIMIT (measured on SIFT-128 / MiniLM-384: recall 0.02-0.37 after 12-38x turnover; the first combinations.pl sweep, 2026-10-13, hit a
# 1-of-10 answer on vx_minilm after only 4x).  The real-data and stream tables, and the high-dimension table, are the kit's DEMONSTRATION of that decay (the
# VectorRecallDrift reporter measures it), so a shortfall on them is an expected failure (XFAIL PS-11823), not a new finding.  Scoped by table NAME on purpose,
# exactly like the duplicate family: a shortfall on any other table stays a hard failure.  VECTOR_CHURN_TABLES_RE overrides the pattern.
my $CHURN_DECAY_BUG = 'PS-11823';
my $xfail_churn = 0;
sub churn_family_table {
	my $table = shift;
	my $re = $ENV{VECTOR_CHURN_TABLES_RE} || '^vx_(?:sift|minilm|stream|hd)';
	return (defined $table && $table =~ /$re/) ? 1 : 0;
}
my $REL_EPS = 1e-4;
my $ABS_EPS = 1e-6;

my ($seen, $checked, $recall_sum, $recall_n) = (0, 0, 0, 0);
my %skipped;
my $xfail_gcol = 0;
sub tally_xfail { $xfail_gcol++ }

sub close_enough {
	my ($a, $b) = @_;
	my $m = abs($a) > abs($b) ? abs($a) : abs($b);
	return abs($a - $b) <= $ABS_EPS + $REL_EPS * $m;
}

# Pure property check (unit-tested without a server).
#   $ann    arrayref of [id, distance, col...] as returned by the index query
#   $exact  arrayref of [id, distance, col...] for ALL rows of the exact query
#   $limit  the query's LIMIT
#   $cols   optional arrayref of the names of the col... positions
#   $opts   optional hashref; { complete => 1 } also requires at least
#           min($limit, #$exact) rows (use it only for a query without a WHERE: a
#           filter applied after the search may legitimately leave fewer)
# Returns a list of violations { text => ..., col => <column name or undef> };
# an empty list means consistent. `col` is set for per-column value mismatches;
# `incomplete` is set on the shortfall violation.
sub check_resultsets_ex {
	my ($ann, $exact, $limit, $cols, $opts) = @_;
	$cols ||= [];
	my @v;

	push @v, { text => "more rows than LIMIT (".scalar(@$ann)." > $limit)" } if @$ann > $limit;

	if ($opts && $opts->{complete}) {
		my $want = @$exact < $limit ? scalar(@$exact) : $limit;
		push @v, { incomplete => 1, text => "incomplete answer: ".scalar(@$ann)." rows returned but "
			."min(LIMIT $limit, ".scalar(@$exact)." rows in the table) = $want are expected" }
			if @$ann < $want;
	}

	my %exact_row = map { $_->[0] => $_ } @$exact;
	my %seen_id;
	my $prev;
	my %col_reported;
	foreach my $row (@$ann) {
		my ($id, $d) = @$row;
		push @v, { text => "duplicate id $id in the result" } if $seen_id{$id}++;
		my $e = $exact_row{$id};
		if (!$e) {
			push @v, { text => "id $id (distance $d) is not in the exact result of the same snapshot" };
		} else {
			if (!close_enough($d, $e->[1])) {
				push @v, { text => "distance of id $id is $d but the exact distance is $e->[1] (differs)" };
			}
			for (my $i = 0; $i < @$cols; $i++) {
				my ($a, $b) = ($row->[2 + $i], $e->[2 + $i]);
				next if !defined $a && !defined $b;
				next if defined $a && defined $b && $a eq $b;
				$col_reported{$cols->[$i]}++;
				# list the first few per column; the count is in the summary below
				push @v, { col => $cols->[$i], text => "column `$cols->[$i]` of id $id is "
					.(defined $a ? "'$a'" : 'NULL')." via the vector index but "
					.(defined $b ? "'$b'" : 'NULL')." in the exact scan" }
					if $col_reported{$cols->[$i]} <= 3;
			}
		}
		if (defined $prev && $d < $prev && !close_enough($d, $prev)) {
			push @v, { text => "distances are not non-decreasing ($prev followed by $d at id $id)" };
		}
		$prev = $d;
	}
	foreach my $c (sort keys %col_reported) {
		push @v, { col => $c, text => "column `$c`: $col_reported{$c} of ".scalar(@$ann)." returned rows differ from the exact scan" };
	}
	return @v;
}

# Same, as plain strings (the original interface).
sub check_resultsets {
	return map { $_->{text} } check_resultsets_ex(@_);
}

# |index answer ∩ true top-k| / min(k, #rows); undef if there is nothing to find.
sub recall {
	my ($ann, $exact, $limit) = @_;
	my $k = @$exact < $limit ? scalar(@$exact) : $limit;
	return undef if $k == 0;
	my %top = map { $_->[0] => 1 } @{$exact}[0 .. $k - 1];
	my $hit = grep { $top{$_->[0]} } @$ann;
	return $hit / $k;
}

# RQG worker processes do not run END blocks, so progress is reported
# periodically instead of in a final summary.
my $last_progress = 0;
# Count-based lines alone cannot tell "1 check" from "49 checks" (the last line
# is all you get), so also report at most once a minute from any ANN query seen.
sub maybe_progress {
	return if time - $last_progress < 60;
	progress();
}

sub progress {
	$last_progress = time;
	say("VectorAnnEquivalence progress (pid $$): checked=$checked"
		.($xfail_gcol ? " xfail_$VIRTUAL_GCOL_BUG=$xfail_gcol" : '')
		.($xfail_incomplete ? " xfail_$DUPLICATE_CLUSTER_BUG=$xfail_incomplete" : '')
		.($xfail_churn ? " xfail_$CHURN_DECAY_BUG=$xfail_churn" : '')
		.($recall_n ? sprintf(" mean_recall=%.3f", $recall_sum / $recall_n) : '')
		." skipped{".join(', ', map { "$_=$skipped{$_}" } sort keys %skipped)."}");
}

sub skip {
	my $why = shift;
	$skipped{$why}++;
	return STATUS_WONT_HANDLE;
}

sub validate {
	my ($validator, $executors, $results) = @_;

	my $executor = $executors->[0];
	my $result = $results->[0];
	my $query = $result->query();

	return STATUS_WONT_HANDLE if $result->status() != STATUS_OK;
	return STATUS_WONT_HANDLE if $query =~ m{/\*\s*NoVectorAnnEquivalence\s*\*/}io;

	my $ann = GenTest::VectorQuery::parse_ann($query);
	return STATUS_WONT_HANDLE unless $ann;
	return STATUS_WONT_HANDLE if @{$ann->{hints}};		# VectorHintHonoured's territory
	return skip('offset') if $ann->{offset};		# an offset window of an approximate search is not comparable
	return skip('nondeterministic') if $ann->{sql} =~ /\@|\b(RAND|NOW|UUID|SYSDATE|CONNECTION_ID|LAST_INSERT_ID)\b/i;

	$seen++;
	maybe_progress();
	my $every = $ENV{VECTOR_EQUIV_EVERY} || 3;
	return skip('throttled') if $seen % $every != 0;

	my $dsn = $executor->dsn();
	my $dbh = GenTest::VectorQuery::helper_dbh($dsn);
	return skip('no helper connection') unless $dbh;

	my $schema = $ann->{schema};
	unless (defined $schema) {
		($schema) = $executor->dbh()->selectrow_array("SELECT DATABASE()");
		return skip('no current schema') unless defined $schema;
	}
	my $tbl = "`$schema`.`$ann->{table}`";

	my $max_rows = $ENV{VECTOR_EQUIV_MAX_ROWS} || 5000;
	my ($est) = $dbh->selectrow_array(
		"SELECT table_rows FROM information_schema.tables WHERE table_schema = ? AND table_name = ?",
		undef, $schema, $ann->{table});
	return skip('table missing') unless defined $est;
	return skip('table too big') if $est > $max_rows;

	my @vk = GenTest::VectorQuery::vector_index_names($dbh, $schema, $ann->{table}, $ann->{column});
	return skip('no unique vector index') unless @vk == 1;
	my $pk = GenTest::VectorQuery::primary_key($dbh, $schema, $ann->{table});
	return skip('no single-column pk') unless defined $pk;

	# Every non-vector, non-pk column is read by BOTH queries and compared per id.
	my $max_cols = $ENV{VECTOR_EQUIV_MAX_COLS} || 24;
	my @cols = grep { lc($_->{name}) ne lc($pk) } GenTest::VectorQuery::comparable_columns($dbh, $schema, $ann->{table});
	@cols = @cols[0 .. $max_cols - 1] if @cols > $max_cols;
	my @col_names = map { $_->{name} } @cols;
	my %virtual = map { $_->{name} => 1 } grep { $_->{virtual} } @cols;
	my $col_sql = join('', map { ", `$_`" } @col_names);

	my $where = $ann->{where} ne '' ? "WHERE $ann->{where}" : '';
	my $expr = $ann->{order_expr};
	my $ann_sql   = "SELECT `$pk`, $expr$col_sql FROM $tbl $where ORDER BY $expr LIMIT $ann->{limit}";
	my $exact_sql = "SELECT `$pk`, $expr$col_sql FROM $tbl IGNORE INDEX (`$vk[0]`) $where ORDER BY $expr";

	my ($ann_rows, $exact_rows);
	{
		local $dbh->{PrintError} = 0;
		$dbh->do("SET SESSION lock_wait_timeout = 3");
		$dbh->do("SET SESSION TRANSACTION ISOLATION LEVEL REPEATABLE READ");
		return skip('cannot start snapshot') unless $dbh->do("START TRANSACTION WITH CONSISTENT SNAPSHOT");

		my $plan = $dbh->selectall_arrayref("EXPLAIN $ann_sql");
		if (!$plan) { $dbh->do("ROLLBACK"); return skip('explain failed'); }
		if (join("\n", map { join(' ', map { $_ // '' } @$_) } @$plan) !~ m{\Q$index_used_text\E}io) {
			$dbh->do("ROLLBACK");
			return skip('plan did not use the vector index');
		}
		$ann_rows = $dbh->selectall_arrayref($ann_sql);
		$exact_rows = $ann_rows ? $dbh->selectall_arrayref($exact_sql) : undef;
		$dbh->do("ROLLBACK");
	}
	return skip('helper query error') unless $ann_rows && $exact_rows;

	$checked++;
	# Completeness is asserted only for a query without a WHERE (see the header).
	my $want_complete = ($where eq '' && !$ENV{VECTOR_COMPLETENESS_OFF}) ? 1 : 0;
	my @violations = check_resultsets_ex($ann_rows, $exact_rows, $ann->{limit}, \@col_names, { complete => $want_complete });
	if (@violations) {
		# A concurrent ddl_churn could have swapped the index under the
		# snapshot-protected statements; only a stable index counts.
		my @again = GenTest::VectorQuery::vector_index_names($dbh, $schema, $ann->{table}, $ann->{column});
		return skip('vector index changed during check') unless @again == 1 && $again[0] eq $vk[0];

		# Mismatches confined to VIRTUAL generated columns are the known
		# PS-11751 bug; anything else is a hard failure.
		my @hard = grep { !(defined $_->{col} && $virtual{$_->{col}}) } @violations;
		if (!@hard) {
			my $ok = GenTest::VectorQuery::known_bug_outcome($VIRTUAL_GCOL_BUG, 0,
				"virtual generated column(s) ".join(', ', sort keys %{{ map { $_->{col} => 1 } @violations }})
				." read through the vector index differ from the exact scan. Query: $ann->{sql}; "
				.$violations[0]->{text});
			if ($ok) { tally_xfail(); return STATUS_OK; }
		}

		# A shortfall as the ONLY problem, on a table that holds exact duplicate
		# vectors, is the known PS-11780 bug; a shortfall on a table without
		# duplicates is a new finding and stays a hard failure.
		my @not_incomplete = grep { !$_->{incomplete} } @hard;
		if (@hard && !@not_incomplete) {
			my $dups;
			{
				local $dbh->{PrintError} = 0;
				($dups) = $dbh->selectrow_array("SELECT COUNT(*) - COUNT(DISTINCT `$ann->{column}`) FROM $tbl");
			}
			my $family = duplicate_family_table($ann->{table});
			if ($family || (defined $dups && $dups > 0)) {
				my $ok = GenTest::VectorQuery::known_bug_outcome($DUPLICATE_CLUSTER_BUG, 0,
					"the vector index returned fewer rows than LIMIT on a table "
					.(defined $dups && $dups > 0 ? "in which $dups row(s) repeat another row's vector" : "of the duplicate-vector family (dead duplicates can remain after a DELETE)")
					.". Query: $ann->{sql}; ".$hard[0]->{text});
				if ($ok) { $xfail_incomplete++; return STATUS_OK; }
			}
			if (churn_family_table($ann->{table})) {
				my $ok = GenTest::VectorQuery::known_bug_outcome($CHURN_DECAY_BUG, 0,
					"the vector index returned fewer rows than LIMIT on a table the workload deletes from and updates (dead nodes stay in the graph). Query: $ann->{sql}; ".$hard[0]->{text});
				if ($ok) { $xfail_churn++; return STATUS_OK; }
			}
		}

		say("VectorAnnEquivalence: the vector-index answer contradicts the exact scan of the same snapshot:");
		say("  - $_->{text}") foreach @violations;
		say("  ANN query:   $ann_sql");
		say("  exact query: $exact_sql");
		say("  index rows (id, distance, columns...): ".join(' ', map { "(".join(',', map { $_ // 'NULL' } @$_).")" } @$ann_rows));
		return STATUS_CONTENT_MISMATCH;
	}

	# A table with virtual generated columns that compared clean (>= 3 rows, so a
	# coincidental 0 == 0 cannot pass for it) is an unexpected pass for PS-11751.
	if (%virtual && @$ann_rows >= 3) {
		my $ok = GenTest::VectorQuery::known_bug_outcome($VIRTUAL_GCOL_BUG, 1,
			"virtual generated column(s) ".join(', ', sort keys %virtual)." matched the exact scan on ".scalar(@$ann_rows)." rows. Query: $ann->{sql}");
		unless ($ok) {
			say("VectorAnnEquivalence: known bug $VIRTUAL_GCOL_BUG no longer reproduces and VECTOR_XPASS_FAIL is set.");
			return STATUS_ENVIRONMENT_FAILURE;
		}
	}

	# A complete answer on a table of the duplicate-vector family, with enough rows
	# that it cannot be a trivial pass, is an unexpected pass for PS-11780.
	if ($want_complete && duplicate_family_table($ann->{table}) && @$exact_rows >= $ann->{limit} && $ann->{limit} >= 3) {
		my $ok = GenTest::VectorQuery::known_bug_outcome($DUPLICATE_CLUSTER_BUG, 1,
			"complete answer ($ann->{limit} rows) on duplicate-family table $ann->{table}. Query: $ann->{sql}");
		unless ($ok) {
			say("VectorAnnEquivalence: known bug $DUPLICATE_CLUSTER_BUG no longer reproduces and VECTOR_XPASS_FAIL is set.");
			return STATUS_ENVIRONMENT_FAILURE;
		}
	}

	my $r = recall($ann_rows, $exact_rows, $ann->{limit});
	if (defined $r) {
		$recall_sum += $r;
		$recall_n++;
	}
	progress() if $checked == 1 || $checked % 50 == 0;
	return STATUS_OK;
}

1;
