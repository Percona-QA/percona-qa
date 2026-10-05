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
my $REL_EPS = 1e-4;
my $ABS_EPS = 1e-6;

my ($seen, $checked, $recall_sum, $recall_n) = (0, 0, 0, 0);
my %skipped;

sub close_enough {
	my ($a, $b) = @_;
	my $m = abs($a) > abs($b) ? abs($a) : abs($b);
	return abs($a - $b) <= $ABS_EPS + $REL_EPS * $m;
}

# Pure property check (unit-tested without a server).
#   $ann    arrayref of [id, distance] as returned by the index query
#   $exact  arrayref of [id, distance] for ALL rows of the exact query
#   $limit  the query's LIMIT
# Returns a list of human-readable violations (empty list = consistent).
sub check_resultsets {
	my ($ann, $exact, $limit) = @_;
	my @v;

	push @v, "more rows than LIMIT (".scalar(@$ann)." > $limit)" if @$ann > $limit;

	my %exact_dist = map { $_->[0] => $_->[1] } @$exact;
	my %seen_id;
	my $prev;
	foreach my $row (@$ann) {
		my ($id, $d) = @$row;
		push @v, "duplicate id $id in the result" if $seen_id{$id}++;
		if (!exists $exact_dist{$id}) {
			push @v, "id $id (distance $d) is not in the exact result of the same snapshot";
		} elsif (!close_enough($d, $exact_dist{$id})) {
			push @v, "distance of id $id is $d but the exact distance is $exact_dist{$id} (differs)";
		}
		if (defined $prev && $d < $prev && !close_enough($d, $prev)) {
			push @v, "distances are not non-decreasing ($prev followed by $d at id $id)";
		}
		$prev = $d;
	}
	return @v;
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

	my $where = $ann->{where} ne '' ? "WHERE $ann->{where}" : '';
	my $expr = $ann->{order_expr};
	my $ann_sql   = "SELECT `$pk`, $expr FROM $tbl $where ORDER BY $expr LIMIT $ann->{limit}";
	my $exact_sql = "SELECT `$pk`, $expr FROM $tbl IGNORE INDEX (`$vk[0]`) $where ORDER BY $expr";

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
	my @violations = check_resultsets($ann_rows, $exact_rows, $ann->{limit});
	if (@violations) {
		# A concurrent ddl_churn could have swapped the index under the
		# snapshot-protected statements; only a stable index counts.
		my @again = GenTest::VectorQuery::vector_index_names($dbh, $schema, $ann->{table}, $ann->{column});
		return skip('vector index changed during check') unless @again == 1 && $again[0] eq $vk[0];

		say("VectorAnnEquivalence: the vector-index answer contradicts the exact scan of the same snapshot:");
		say("  - $_") foreach @violations;
		say("  ANN query:   $ann_sql");
		say("  exact query: $exact_sql");
		say("  index rows (id, distance): ".join(' ', map { "($_->[0],$_->[1])" } @$ann_rows));
		say("  exact top ".$ann->{limit}.": ".join(' ', map { "($_->[0],$_->[1])" } @{$exact_rows}[0 .. ($ann->{limit} <= @$exact_rows ? $ann->{limit} : scalar(@$exact_rows)) - 1]));
		return STATUS_CONTENT_MISMATCH;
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
