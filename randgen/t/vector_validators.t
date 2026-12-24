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

# Server-less unit tests for the pure logic behind VectorHintHonoured and
# VectorAnnEquivalence: ANN query parsing, hint-scope semantics, the
# known-bug (XFAIL/XPASS) verdicts and the result-set checker.
# Run: perl t/vector_validators.t   (from the randgen root)

use strict;
use lib 'lib';
use lib '../lib';

use Test::More;

use GenTest::Constants;
use GenTest::VectorQuery;
use GenTest::Result;
use GenTest::Validator::VectorHintHonoured;
use GenTest::Validator::VectorAnnEquivalence;
use GenTest::Validator::VectorIndexParams;
use GenTest::Validator::CheckFieldValue;

my $V = "ORDER BY DISTANCE(v, STRING_TO_VECTOR('[1,2,3,4]'), 'EUCLIDEAN') LIMIT 3";
sub hq { "SELECT id, label FROM vidx_small @_ $V" }

# --- parse_ann: accepted shapes -------------------------------------------
{
	my $a = GenTest::VectorQuery::parse_ann("SELECT id FROM vidx_small $V /* ExpectVectorAnn */;");
	ok($a, 'plain ANN query parses');
	is($a->{table}, 'vidx_small', 'table');
	is($a->{column}, 'v', 'column');
	is($a->{limit}, 3, 'limit');
	is($a->{metric}, 'EUCLIDEAN', 'metric');
	is(scalar @{$a->{hints}}, 0, 'no hints');

	$a = GenTest::VectorQuery::parse_ann(hq("IGNORE INDEX FOR ORDER BY (vk_small)"));
	is_deeply($a->{hints}, [{ kind => 'IGNORE', scope => 'ORDER BY', names => ['vk_small'] }], 'scoped IGNORE hint');

	$a = GenTest::VectorQuery::parse_ann(hq("USE INDEX (PRIMARY, `k1`) IGNORE INDEX FOR JOIN (vk_small)"));
	is_deeply([map { "$_->{kind}/$_->{scope}/@{$_->{names}}" } @{$a->{hints}}],
		['USE/ALL/PRIMARY k1', 'IGNORE/JOIN/vk_small'], 'two hint clauses, backticks stripped');

	$a = GenTest::VectorQuery::parse_ann("SELECT id FROM `test`.`t1` WHERE label <> 'a(b' $V");
	is($a->{schema}, 'test', 'schema qualifier');
	is($a->{where}, "label <> 'a(b'", 'WHERE kept verbatim, paren inside string tolerated');
}

# --- parse_ann: rejected shapes (must not be validated) ---------------------
for my $bad (
	"SELECT id FROM a JOIN b ON a.id=b.id $V",
	"SELECT id FROM a x $V",
	"SELECT id FROM vidx_small GROUP BY id $V",
	"SELECT id FROM vidx_small ORDER BY id LIMIT 3",
	"SELECT id FROM vidx_small ORDER BY DISTANCE(v, STRING_TO_VECTOR('[1,2,3,4]'), 'EUCLIDEAN') DESC LIMIT 3",
	"SELECT id FROM vidx_small ORDER BY DISTANCE(v, STRING_TO_VECTOR('[1,2,3,4]'), 'EUCLIDEAN')",
	"SELECT id FROM vidx_small WHERE id IN (SELECT id FROM x) $V",
	"UPDATE vidx_small SET label='x' $V",
) {
	is(GenTest::VectorQuery::parse_ann($bad), undef, "rejected: $bad");
}

# --- expected_vector_use: hint x scope matrix ------------------------------
sub expect {
	my ($hint_sql, $vk) = @_;
	my $a = GenTest::VectorQuery::parse_ann(hq($hint_sql));
	return GenTest::VectorQuery::expected_vector_use($a->{hints}, $vk // 'vk_small');
}
my @matrix = (
	# hint clause                                  expected   (JOIN keeps, ORDER BY keeps)
	['',                                                 1, 1, 1],
	['IGNORE INDEX (vk_small)',                          0, 0, 0],
	['IGNORE INDEX FOR JOIN (vk_small)',                 0, 0, 1],
	['IGNORE INDEX FOR ORDER BY (vk_small)',             0, 1, 0],
	['IGNORE INDEX FOR GROUP BY (vk_small)',             1, 1, 1],
	['IGNORE INDEX (PRIMARY)',                           1, 1, 1],
	['USE INDEX (vk_small)',                             1, 1, 1],
	['USE INDEX (PRIMARY)',                              0, 0, 0],
	['USE INDEX FOR ORDER BY (PRIMARY)',                 0, 1, 0],
	['USE INDEX FOR JOIN (PRIMARY)',                     0, 0, 1],
	['USE INDEX FOR GROUP BY (PRIMARY)',                 1, 1, 1],
	['FORCE INDEX (vk_small)',                           1, 1, 1],
	['FORCE INDEX (PRIMARY)',                            0, 0, 0],
	['USE INDEX (PRIMARY) USE INDEX (vk_small)',         1, 1, 1],   # lists are unioned
	['USE INDEX (vk_small) IGNORE INDEX (vk_small)',     0, 0, 0],   # IGNORE wins
	['IGNORE INDEX FOR ORDER BY (vk_small) USE INDEX FOR ORDER BY (vk_small)', 0, 1, 0],
);
foreach my $m (@matrix) {
	my ($hint, $exp, $join, $ob) = @$m;
	my ($got, $d) = expect($hint);
	is($got, $exp, "expected use for [$hint]");
	is("$d->{join}$d->{order_by}", "$join$ob", "  scope detail for [$hint]");
}
my ($undef_exp) = expect('FORCE INDEX FOR ORDER BY (vk_small)');
is($undef_exp, undef, 'FORCE INDEX FOR ORDER BY is not asserted');

# --- VectorHintHonoured::evaluate: verdicts incl. known-bug region ----------
sub verdict { return (GenTest::Validator::VectorHintHonoured::evaluate(@_))[0] }
is(verdict(hq('IGNORE INDEX (vk_small)'), 'vk_small', 0), 'PASS',  'honoured IGNORE passes');
is(verdict(hq('IGNORE INDEX (vk_small)'), 'vk_small', 1), 'FAIL',  'ignored IGNORE INDEX (unscoped) is a hard FAIL (not a known bug)');
is(verdict(hq('IGNORE INDEX FOR JOIN (vk_small)'), 'vk_small', 1), 'FAIL', 'FOR JOIN not honoured is a hard FAIL');
is(verdict(hq('USE INDEX (PRIMARY)'), 'vk_small', 1), 'FAIL', 'USE INDEX (PRIMARY) not honoured is a hard FAIL');
is(verdict(hq('FORCE INDEX (vk_small)'), 'vk_small', 0), 'FAIL', 'FORCE INDEX (vk) but vector search not used is a FAIL');
is(verdict(hq('FORCE INDEX (vk_small)'), 'vk_small', 1), 'PASS', 'FORCE INDEX (vk) used passes');
is(verdict(hq('IGNORE INDEX FOR GROUP BY (vk_small)'), 'vk_small', 0), 'FAIL', 'GROUP BY scope has no effect: not using vector search is a FAIL');
my @r = GenTest::Validator::VectorHintHonoured::evaluate(hq('IGNORE INDEX FOR ORDER BY (vk_small)'), 'vk_small', 1);
is($r[0], 'XFAIL', 'FOR ORDER BY not honoured is the known bug');
is($r[2], 'PS-11626', '  with its bug id');
@r = GenTest::Validator::VectorHintHonoured::evaluate(hq('USE INDEX FOR ORDER BY (PRIMARY)'), 'vk_small', 1);
is($r[0], 'XFAIL', 'USE INDEX FOR ORDER BY (PRIMARY) not honoured is the known bug');
is(verdict(hq('IGNORE INDEX FOR ORDER BY (vk_small)'), 'vk_small', 0), 'XPASS', 'FOR ORDER BY honoured => XPASS (fixed)');
is(verdict(hq('FORCE INDEX FOR ORDER BY (vk_small)'), 'vk_small', 1), 'WONT_HANDLE', 'FORCE ... FOR ORDER BY not asserted');
is(verdict("SELECT id FROM vidx_small $V", 'vk_small', 1), 'WONT_HANDLE', 'no hint: left to VectorAnnExplain');
is(verdict('SELECT 1', 'vk_small', 1), 'WONT_HANDLE', 'non-ANN query');

# --- known_bug_outcome: strict switches and the XPASS streak ----------------
{
	local $ENV{VECTOR_KNOWN_BUGS_STRICT};
	local $ENV{VECTOR_XPASS_FAIL};
	local $ENV{VECTOR_XPASS_STREAK} = 3;
	is(GenTest::VectorQuery::known_bug_outcome('T-1', 0, 'x'), 1, 'XFAIL does not fail by default');
	is(GenTest::VectorQuery::known_bug_outcome('T-1', 1, 'x'), 1, 'XPASS does not fail by default');
	$ENV{VECTOR_KNOWN_BUGS_STRICT} = 1;
	is(GenTest::VectorQuery::known_bug_outcome('T-1', 0, 'x'), 0, 'XFAIL fails under VECTOR_KNOWN_BUGS_STRICT');
	is(GenTest::VectorQuery::known_bug_outcome('T-1', 1, 'x'), 1, '  but XPASS still does not');
	delete $ENV{VECTOR_KNOWN_BUGS_STRICT};

	# streak: VECTOR_XPASS_FAIL fails only after VECTOR_XPASS_STREAK consecutive passes
	$ENV{VECTOR_XPASS_FAIL} = 1;
	GenTest::VectorQuery::known_bug_outcome('T-2', 0, 'x');	# an expected failure resets the streak
	is(GenTest::VectorQuery::known_bug_outcome('T-2', 1, 'x'), 1, 'XPASS #1 of a streak of 3 does not fail even with VECTOR_XPASS_FAIL');
	is(GenTest::VectorQuery::known_bug_outcome('T-2', 1, 'x'), 1, 'XPASS #2 does not fail');
	is(GenTest::VectorQuery::known_bug_outcome('T-2', 1, 'x'), 0, 'XPASS #3 (streak reached) fails under VECTOR_XPASS_FAIL');
	GenTest::VectorQuery::known_bug_outcome('T-2', 0, 'x');	# bug reproduces again: streak resets
	is(GenTest::VectorQuery::known_bug_outcome('T-2', 1, 'x'), 1, 'an expected failure in between resets the streak');
	is(GenTest::VectorQuery::known_bug_outcome('T-3', 1, 'x'), 1, 'streaks are per bug id: another id starts from zero');
}

# --- NULL distances ---------------------------------------------------------
ok( GenTest::VectorQuery::self_match(0, 1e-9), 'distance 0 is a self match');
ok(!GenTest::VectorQuery::self_match(undef, 1e-9), 'a NULL distance is not');
ok(!GenTest::VectorQuery::self_match(-1, 1e-9), 'a distance of -1 is not');
ok( GenTest::VectorQuery::self_match(-1.1e-16, 1e-9), 'cosine rounding just below 0 still is');
{
	my $chk = \&GenTest::Validator::VectorAnnEquivalence::check_resultsets;
	is_deeply([ $chk->([ [ 1, undef ], [ 2, undef ] ], [ [ 1, undef ], [ 2, undef ] ], 2) ], [], 'NULL on both sides matches');
	like(join('; ', $chk->([ [ 1, undef ] ], [ [ 1, 0 ] ], 1)), qr/distance of id 1 is NULL but the exact distance is 0/, 'NULL against 0 is a mismatch');
	like(join('; ', $chk->([ [ 1, 0 ] ], [ [ 1, undef ] ], 1)), qr/distance of id 1 is 0 but the exact distance is NULL/, 'and 0 against NULL');
	like(join('; ', $chk->([ [ 1, 1 ], [ 2, undef ] ], [ [ 1, 1 ], [ 2, undef ] ], 2)), qr/not non-decreasing \(1 followed by NULL/, 'NULL after a number is out of order');
}

# --- VectorAnnEquivalence::check_resultsets --------------------------------
# rows are [id, distance]; $ann = rows from the index query, $exact = ALL rows
# of the scan query ordered by distance.
my @exact = map { [$_, $_ * 1.0] } 1 .. 10;      # id i is at distance i
sub chk { return GenTest::Validator::VectorAnnEquivalence::check_resultsets(@_) }

is_deeply([chk([[1,1],[2,2],[3,3]], \@exact, 3)], [], 'exact answer: no violations');
is_deeply([chk([[1,1],[2,2],[4,4]], \@exact, 3)], [], 'approximate answer (misses 3, still valid rows): tolerated');
is_deeply([chk([], \@exact, 3)], [], 'empty answer (WHERE/graph filtered everything): tolerated');
is_deeply([chk([[1,1],[2,2],[3,3],[4,4]], \@exact, 3)], ['more rows than LIMIT (4 > 3)'], 'too many rows');
like((chk([[1,1],[1,1],[3,3]], \@exact, 3))[0], qr/duplicate id 1/, 'duplicate id');
like((chk([[1,1],[99,2],[3,3]], \@exact, 3))[0], qr/id 99 .*not in the exact result/, 'row that does not exist in the scan result');
like((chk([[2,2],[1,1],[3,3]], \@exact, 3))[0], qr/not non-decreasing/, 'distances out of order');
like((chk([[1,1],[2,2.5],[3,3]], \@exact, 3))[0], qr/distance of id 2 is 2\.5 but the exact distance is 2 /s, 'distance disagrees with the exact distance for that id');
is_deeply([chk([[1,1.00001],[2,2],[3,3]], \@exact, 3)], [], 'tiny relative distance error tolerated');
is_deeply([chk([[1,0],[2,0]], [[1,0],[2,0],[3,0]], 3)], [], 'ties at distance 0 are fine');

# --- recall --------------------------------------------------------------
is(GenTest::Validator::VectorAnnEquivalence::recall([[1,1],[2,2],[4,4]], \@exact, 3), 2/3, 'recall 2/3');
is(GenTest::Validator::VectorAnnEquivalence::recall([], [], 3), undef, 'recall undefined with nothing to find');

# --- per-column comparison (PS-11751 class) ----------------------------------
# rows are [id, distance, gv, label]; the exact scan reads the correct values
my @exact_c = map { [$_, $_ * 1.0, $_ * 2, "L$_"] } 1 .. 10;
sub chkx { return GenTest::Validator::VectorAnnEquivalence::check_resultsets_ex(@_) }
my @names = ('gv', 'label');

is_deeply([chkx([[1,1,2,'L1'],[2,2,4,'L2']], \@exact_c, 3, \@names)], [], 'identical columns: no violations');
{
	my @v = chkx([[1,1,undef,'L1'],[2,2,undef,'L2'],[3,3,undef,'L3']], \@exact_c, 3, \@names);
	is(scalar(grep { defined $_->{col} && $_->{col} eq 'gv' } @v), 4, 'NULL gv via the index vs value in the scan: 3 examples + 1 summary, all attributed to gv');
	is(scalar(grep { defined $_->{col} && $_->{col} eq 'label' } @v), 0, '  and none to the correct column');
	like($v[0]{text}, qr/column `gv` of id 1 is NULL via the vector index but '2' in the exact scan/, '  NULL-vs-value wording');
	like($v[-1]{text}, qr/column `gv`: 3 of 3 returned rows differ/, '  summary line counts all rows');
}
{
	my @v = chkx([[1,1,0,'L1'],[2,2,0,'L2']], \@exact_c, 3, \@names);
	is(scalar(grep { ($_->{col} // '') eq 'gv' } @v), 3, 'zero (uninitialised) instead of the computed value is caught too: 2 examples + summary, all on gv');
}
{
	my @v = chkx([[1,1,2,'WRONG']], \@exact_c, 3, \@names);
	is_deeply([map { $_->{col} } grep { defined $_->{col} } @v], ['label', 'label'], 'a non-generated column mismatch is attributed to that column');
}
is_deeply([chkx([[1,1,undef,'L1']], [[1,1,undef,'L1']], 3, \@names)], [], 'NULL on both sides is equal');
{
	my @v = chkx([[1,1,2,'L1'],[2,2,4,'L2'],[3,3,6,'L3'],[4,4,8,'L4'],[5,5,0,'L5'],[6,6,0,'L6']], \@exact_c, 9, \@names);
	is(scalar(@v), 3, 'two differing rows give two examples plus the summary (no padding)');
}
{
	my @many = map { [$_, $_ * 1.0, 0, "L$_"] } 1 .. 8;
	my @v = chkx(\@many, \@exact_c, 9, \@names);
	is(scalar(@v), 4, 'example output is capped at 3 per column, plus the summary');
}
is_deeply([GenTest::Validator::VectorAnnEquivalence::check_resultsets([[1,1,2,'L1']], \@exact_c, 3)], [], 'two-element interface still works when no column names are given');

# --- LIMIT / OFFSET parsing and the scan twin --------------------------------
{
	my $pre = "SELECT id FROM vidx_small ORDER BY DISTANCE(v, STRING_TO_VECTOR('[1,2,3,4]'), 'EUCLIDEAN')";
	my $a = GenTest::VectorQuery::parse_ann("$pre LIMIT 5");
	is_deeply([$a->{limit}, $a->{offset}], [5, 0], 'LIMIT n: offset 0');
	$a = GenTest::VectorQuery::parse_ann("$pre LIMIT 5 OFFSET 7");
	is_deeply([$a->{limit}, $a->{offset}], [5, 7], 'LIMIT n OFFSET m');
	$a = GenTest::VectorQuery::parse_ann("$pre LIMIT 7, 5");
	is_deeply([$a->{limit}, $a->{offset}], [5, 7], 'LIMIT m, n means offset m, count n');
	is(GenTest::VectorQuery::parse_ann("$pre LIMIT 5 OFFSET"), undef, 'dangling OFFSET rejected');
	is(GenTest::VectorQuery::parse_ann("$pre LIMIT 0"), undef, 'LIMIT 0 rejected');

	$a = GenTest::VectorQuery::parse_ann("SELECT id, label FROM vidx_small WHERE id > 3 ORDER BY DISTANCE(v, STRING_TO_VECTOR('[1,2,3,4]'), 'EUCLIDEAN') LIMIT 5 OFFSET 2");
	is(GenTest::VectorQuery::twin_sql($a, 'vk_small'),
		"SELECT id, label FROM `vidx_small` IGNORE INDEX (`vk_small`) WHERE id > 3 ORDER BY DISTANCE(v, STRING_TO_VECTOR('[1,2,3,4]'), 'EUCLIDEAN') LIMIT 5 OFFSET 2",
		'scan twin keeps select list, WHERE, ORDER BY, LIMIT and OFFSET, and ignores the vector index');
	my $plain = GenTest::VectorQuery::parse_ann($pre." LIMIT 3");
	unlike(GenTest::VectorQuery::twin_sql($plain, 'vk_small'), qr/OFFSET/, 'no OFFSET clause when the offset is 0');
}

# --- error parity classifier -------------------------------------------------
sub cp { return GenTest::VectorQuery::classify_parity(@_) }
is(cp(0, 0),        'BOTH_OK',  'both succeed');
is(cp(1210, 1210),  'MATCH',    'same error on both paths (the PS-11580 fixed behaviour)');
is(cp(0, 1210),     'MISMATCH', 'ANN succeeds where the scan raises 1210 (PS-11580: silent empty result)');
is(cp(1210, 0),     'MISMATCH', 'ANN raises an error the scan does not');
is(cp(1210, 1064),  'MISMATCH', 'different errors');
is(cp(undef, undef),'BOTH_OK',  'undef means success');
is(cp(1213, 0),     'SKIP',     'deadlock on one side proves nothing');
is(cp(0, 2013),     'SKIP',     'connection lost on the twin proves nothing');
is(cp(0, 1146),     'SKIP',     'table gone mid-check (ddl_churn) is not a parity issue');
is(cp(0, 1690),     'SKIP',     'DOUBLE overflow raised for a row only the scan visits is data dependent');
is(cp(1690, 1690),  'SKIP',     'a data-dependent error is skipped even when both sides have it');
is(cp(0, 9999, { 9999 => 1 }), 'SKIP', 'caller-supplied skip codes are honoured');
is(cp(0, 9999),     'MISMATCH', '  and an unlisted code is a mismatch');

# --- completeness (the PS-11780 class) ----------------------------------------
# With { complete => 1 } the index answer must hold at least min(LIMIT, #rows) rows.
# The caller sets it only for a query without a WHERE: a filter applied after the
# search may legitimately leave fewer rows, so without the option a short answer
# stays tolerated (see the 'empty answer' test above).
sub chkc { return GenTest::Validator::VectorAnnEquivalence::check_resultsets_ex($_[0], $_[1], $_[2], [], { complete => 1 }) }
is_deeply([chkc([[1,1],[2,2],[3,3]], \@exact, 3)], [], 'complete: LIMIT rows returned');
is_deeply([chkc([[1,1],[2,2],[4,4]], \@exact, 3)], [], 'complete: a wrong neighbour with LIMIT rows is still complete (recall is a separate, soft statistic)');
my @short = chkc([[1,1],[2,2]], \@exact, 3);
is(scalar(@short), 1, 'one row short is one violation');
like($short[0]{text}, qr/incomplete answer: 2 rows returned but min\(LIMIT 3, 10 rows in the table\) = 3 are expected/, '  and it names the numbers');
ok($short[0]{incomplete}, '  and is flagged as incompleteness');
is(scalar(chkc([], \@exact, 3)), 1, 'an empty answer from a table with rows is a violation when completeness is asserted');
is_deeply([chkc([], [], 3)], [], 'an empty table gives an empty answer: complete');
is_deeply([chkc([[1,1],[2,2]], [[1,1],[2,2]], 5)], [], 'LIMIT larger than the table: returning every row is complete');
is(scalar(chkc([[1,1]], [[1,1],[2,2]], 5)), 1, 'LIMIT larger than the table: one row of two is a violation');
is_deeply([chk([[1,1]], \@exact, 3)], [], 'without the option a short answer is still tolerated');
# PS-11780: two clusters of 40 identical vectors, LIMIT 50, the index returns only the nearest cluster
my @clusters = ((map { [$_, 0.1] } 1 .. 40), (map { [$_, 0.8] } 41 .. 80));
my @pv = chkc([@clusters[0 .. 39]], \@clusters, 50);
is(scalar(@pv), 1, 'the PS-11780 shape (40 of 50 rows) is caught');
like($pv[0]{text}, qr/40 rows returned but min\(LIMIT 50, 80 rows in the table\) = 50/, '  with the numbers from the report');

# --- the duplicate-vector table family (scoped by NAME, so other tables stay hard failures) ---
sub fam { return GenTest::Validator::VectorAnnEquivalence::duplicate_family_table(@_) }
is(fam('vx_dup_a'), 1, 'vx_dup_a belongs to the duplicate-vector family');
is(fam('vx_dup_b'), 1, 'vx_dup_b too');
is(fam('vidx_small'), 0, 'an ordinary vector table does not');
is(fam('t_vx_dup_a'), 0, 'the pattern is anchored: a name that merely contains it does not');
is(fam('vx_dup'), 0, 'neither does the bare prefix without the underscore suffix');
is(fam(undef), 0, 'no table name: not in the family');
{ local $ENV{VECTOR_DUP_TABLES_RE} = '^dupes_';
  is(fam('dupes_1'), 1, 'VECTOR_DUP_TABLES_RE replaces the pattern');
  is(fam('vx_dup_a'), 0, '  and the default no longer applies'); }

# --- VectorHintHonoured: a scan of a table the optimizer believes is no bigger than the LIMIT is legitimate
{
	my $e1 = "-> Limit: 1 row(s)  (cost=0.35 rows=1)\n    -> Sort: distance(vidx_small.v,to_vector('[1,2]'),'EUCLIDEAN'), limit input to 1 row(s) per chunk  (cost=0.35 rows=1)\n        -> Table scan on vidx_small  (cost=0.35 rows=1)\n";
	is(GenTest::Validator::VectorHintHonoured::estimated_scan_rows($e1), 1, 'estimated rows read from the Table scan line, not the Limit line');
	my $e2 = "-> Limit: 5 row(s)  (cost=9 rows=5)\n    -> Table scan on t  (cost=42.5 rows=400)\n";
	is(GenTest::Validator::VectorHintHonoured::estimated_scan_rows($e2), 400, 'a scan of a table estimated at 400 rows');
	is(GenTest::Validator::VectorHintHonoured::estimated_scan_rows("-> Limit: 1 row(s)  (cost=0.35 rows=1)\n    -> Vector index search on t using vk (v = to_vector('[1]'))  (cost=1 rows=1)\n"), undef, 'no Table scan line, no estimate');
	is(GenTest::Validator::VectorHintHonoured::estimated_scan_rows(undef), undef, 'undef input is safe');
}

# --- LimitIncrease / LimitDecrease leave ANN queries alone, not spatial ones -----------------------------
{
	use GenTest::Transform::LimitIncrease;
	use GenTest::Transform::LimitDecrease;
	foreach my $m ('GenTest::Transform::LimitIncrease', 'GenTest::Transform::LimitDecrease') {
		my $t = sub { $m->transform("SELECT id FROM t ORDER BY $_[0](a, b) LIMIT 30") };
		is($t->('DISTANCE'), STATUS_WONT_HANDLE, "$m: an ANN query is skipped");
		is($t->('VECTOR_DISTANCE'), STATUS_WONT_HANDLE, "$m: so is VECTOR_DISTANCE");
		isnt($t->('ST_Distance'), STATUS_WONT_HANDLE, "$m: a spatial ST_Distance query is still transformed");
	}
}

# --- VectorAnnLatency ------------------------------------------------------------------------------------
{
	use GenTest::Validator::VectorAnnLatency;
	my $out = \&GenTest::Validator::VectorAnnLatency::is_latency_outlier;
	my @fast = (0.001) x 20;
	is($out->(0.200, \@fast), 1, 'latency: 200 ms for a 1 ms shape is an outlier');
	is($out->(0.040, \@fast), 0, 'latency: 40 times the median but under the 50 ms floor is jitter');
	is($out->(0.200, [ (0.015) x 20 ]), 0, 'latency: over the floor but only 13 times the median');
	is($out->(0.200, [ (0.001) x 19, 5 ]), 1, 'latency: one earlier outlier does not move the median');

	my $v = GenTest::Validator::VectorAnnLatency->new();
	my $run = sub {
		my ($secs) = @_;
		return $v->validate([], [ GenTest::Result->new(query => 'SELECT /* ExpectVectorAnn */ 1', status => STATUS_OK, start_time => 100, end_time => 100 + $secs) ]);
	};
	local $ENV{VECTOR_LATENCY_STRICT} = 1;
	is(scalar(grep { $run->(0.001) != STATUS_OK } 1 .. 25), 0, 'latency: marked queries validate without dying');
	is($run->(0.500), STATUS_ENVIRONMENT_FAILURE, 'latency: a slow one fails the run in strict mode');
}

# --- VectorAnnExplain::small_table_skip ----------------------------------------------------------------
{
	use GenTest::Validator::VectorAnnExplain;
	my $skip = \&GenTest::Validator::VectorAnnExplain::small_table_skip;
	my $scan1 = "-> Limit: 5 row(s)  (cost=0.35 rows=1)\n    -> Sort: distance(v)  (cost=0.35 rows=1)\n        -> Table scan on vidx_scale  (cost=0.35 rows=1)";
	my $scan800 = "-> Limit: 10 row(s)  (cost=80 rows=10)\n    -> Sort: d  (cost=80 rows=800)\n        -> Table scan on vx_cos  (cost=80 rows=800)";
	is($skip->($scan1, "SELECT id FROM t ORDER BY DISTANCE(v, x) LIMIT 5"), 1, 'table scan estimated at 1 row, LIMIT 5: skip');
	is($skip->($scan800, "SELECT id FROM t ORDER BY DISTANCE(v, x) LIMIT 10"), 0, 'table scan estimated at 800 rows, LIMIT 10: still asserted');
	is($skip->("-> Table scan on t  (cost=1 rows=10)", "SELECT 1 LIMIT 10"), 1, 'estimate equal to the LIMIT: skip (heuristic is strictly less than)');
	is($skip->("-> Table scan on t  (cost=1 rows=10)", "SELECT 1 LIMIT 5, 5"), 1, 'LIMIT offset,count: needs offset + count rows');
	is($skip->("-> Table scan on t  (cost=1 rows=10)", "SELECT 1 LIMIT 5 OFFSET 5"), 1, 'LIMIT count OFFSET n');
	is($skip->("-> Table scan on t  (cost=1 rows=11)", "SELECT 1 LIMIT 5 OFFSET 5"), 0, 'one row above offset + count: asserted');
	is($skip->("-> Vector index search on t using vk  (cost=1 rows=3)", "SELECT 1 LIMIT 5"), 0, 'a plan without a table scan is never skipped');
	is($skip->(undef, "SELECT 1 LIMIT 5"), 0, 'no EXPLAIN text: not skipped');
	is($skip->($scan1, "SELECT id FROM t"), 0, 'no LIMIT: not skipped');
}

# --- probe_rows + VectorAnnExplain on a dead connection (2026-11-02) ------------------------------------------------------------
# CrashRecovery SIGKILLs the server at the end of every run while workers are mid-query.  A probe that dies with its connection can return [] (error
# raised while fetching), which is true in Perl; VectorAnnExplain read the empty plan as "index not used" and failed 5 of 16 clean-build trials.
{
	package FakeDbh;
	sub new { my ($c, %a) = @_; return bless { rows => $a{rows}, err => $a{err}, die => $a{die} }, $c }
	sub selectall_arrayref { my $s = shift; die "boom\n" if $s->{die}; return $s->{rows} }
	sub quote { return "'$_[1]'" }
	sub err { return $_[0]->{err} }
	package FakeResult;
	sub new { my ($c, $q) = @_; return bless { q => $q }, $c }
	sub query { return $_[0]->{q} }
	package FakeExecutor;
	sub new { my ($c, $d) = @_; return bless { dbh => $d }, $c }
	sub dbh { return $_[0]->{dbh} }
	package main;

	my $pr = \&GenTest::VectorQuery::probe_rows;
	my $plan = [['-> Limit: 3 row(s)  (cost=1 rows=3)'], ['    -> Vector index search on t using vk  (cost=1 rows=3)']];
	is_deeply($pr->(FakeDbh->new(rows => $plan), 'EXPLAIN x'), $plan, 'a normal plan comes back unchanged');
	is($pr->(FakeDbh->new(rows => undef), 'EXPLAIN x'), undef, 'undef result: probe failed');
	is($pr->(FakeDbh->new(rows => []), 'EXPLAIN x'), undef, 'empty result for EXPLAIN: probe failed, [] is not a plan');
	is_deeply($pr->(FakeDbh->new(rows => []), 'SELECT 1', 1), [], 'empty result is legitimate when the caller says so (ANN SELECT on an empty table)');
	is($pr->(FakeDbh->new(rows => $plan, err => 2013), 'EXPLAIN x'), undef, 'rows plus a DBI error: probe failed');
	is($pr->(FakeDbh->new(rows => [], err => 2013), 'SELECT 1', 1), undef, 'a DBI error is a failure even when empty is allowed');
	is($pr->(FakeDbh->new(die => 1), 'EXPLAIN x'), undef, 'an exception inside the probe is contained');

	my $q = "SELECT id FROM vidx_small $V /* ExpectVectorAnn */";
	my $v = sub { my $d = shift; return GenTest::Validator::VectorAnnExplain->validate([FakeExecutor->new($d)], [FakeResult->new($q)]) };
	is($v->(FakeDbh->new(rows => [])), STATUS_WONT_HANDLE, 'VectorAnnExplain: EXPLAIN returned nothing (server killed under the worker): no verdict');
	is($v->(FakeDbh->new(rows => undef, err => 2013)), STATUS_WONT_HANDLE, 'VectorAnnExplain: EXPLAIN failed with a lost connection: no verdict');
	is($v->(FakeDbh->new(rows => $plan)), STATUS_OK, 'VectorAnnExplain: index used as expected: still OK');
	is($v->(FakeDbh->new(rows => [['-> Limit: 3 row(s)  (cost=900 rows=3)'], ['    -> Table scan on vidx_small  (cost=900 rows=800)']])),
		STATUS_ENVIRONMENT_FAILURE, 'VectorAnnExplain: a real missed index (800-row scan) is still a failure');
}


# --- VectorAnnExplain: the key is being rebuilt by another connection (ddl_churn_small, 2026-12-01) ---------------------------------
{
	package SeqDbh;   # answers by SQL text; EXPLAIN replies come from a queue so a second EXPLAIN can differ from the first
	sub new { my ($c, %a) = @_; return bless { explains => [@{$a{explains}}], key => $a{key}, n_key => 0 }, $c }
	sub quote { my ($s, $v) = @_; return "'$v'" }
	sub err { return undef }
	sub selectall_arrayref {
		my ($s, $sql) = @_;
		if ($sql =~ /^EXPLAIN/) { return @{$s->{explains}} > 1 ? shift @{$s->{explains}} : $s->{explains}->[0] }
		if ($sql =~ /information_schema\.statistics/) { $s->{n_key}++; return $s->{key} eq 'die' ? undef : [[$s->{key}]] }
		return undef;
	}
	package main;
	my $scan = [['-> Limit: 3 row(s)  (cost=900 rows=3)'], ['    -> Table scan on vidx_small  (cost=900 rows=800)']];
	my $hit  = [['-> Limit: 3 row(s)  (cost=1 rows=3)'], ['    -> Vector index search on vidx_small using vk_small  (cost=1 rows=3)']];
	my $q = "SELECT id FROM vidx_small $V /* ExpectVectorAnn */";
	my $run = sub { my ($d, $query) = @_; return GenTest::Validator::VectorAnnExplain->validate([FakeExecutor->new($d)], [FakeResult->new($query // $q)]) };

	is($run->(SeqDbh->new(explains => [$scan], key => 0)), STATUS_OK, 'guard: miss while the table has no vector index = no verdict');
	is($run->(SeqDbh->new(explains => [$scan], key => 1)), STATUS_ENVIRONMENT_FAILURE, 'guard: miss with the index present and a stable plan is still a failure');
	is($run->(SeqDbh->new(explains => [$scan, $hit], key => 1)), STATUS_OK, 'guard: index re-added between EXPLAIN and key check, 2nd EXPLAIN uses it = no verdict');
	is($run->(SeqDbh->new(explains => [$scan], key => 'die')), STATUS_ENVIRONMENT_FAILURE, 'guard: key probe failed (unknown) = fall back to asserting');
	is($run->(SeqDbh->new(explains => [$scan, undef], key => 1)), STATUS_WONT_HANDLE, 'guard: the confirming EXPLAIN did not run = no verdict');
	is($run->(SeqDbh->new(explains => [$scan, undef], key => 'die')), STATUS_WONT_HANDLE, 'guard: nor when the key lookup failed too');
	is($run->(SeqDbh->new(explains => [$scan, $hit], key => 'die')), STATUS_OK, 'guard: key lookup failed, 2nd EXPLAIN uses the index = OK');
	my $d = SeqDbh->new(explains => [$hit], key => 0);
	is($run->($d), STATUS_OK, 'guard: a hit is OK');
	is($d->{n_key}, 0, 'guard: a hit costs no extra probe');
	is($run->(SeqDbh->new(explains => [$scan], key => 0), "SELECT id FROM vidx_small WHERE id IN (SELECT 1) /* ExpectVectorAnn */"),
		STATUS_ENVIRONMENT_FAILURE, 'guard: unparseable query shape is not excused');
	is($run->(SeqDbh->new(explains => [$scan], key => 0), "SELECT id FROM vidx_small $V /* ExpectNoVectorAnn */"),
		STATUS_OK, 'ExpectNoVectorAnn is unaffected by the guard');
}


# --- VectorIndexParams::validate: a marked statement that fails ------------------------------------------------------------
{
	package ParamResult;
	sub new { my ($c, %a) = @_; return bless {%a}, $c }
	sub query { return 'SHOW CREATE TABLE t /* ExpectVectorParams M=8 */' }
	sub status { return $_[0]->{status} }
	sub data { return $_[0]->{data} }
	sub err { return $_[0]->{err} }
	package main;
	my $run = sub { return GenTest::Validator::VectorIndexParams->validate([], [ParamResult->new(@_)]) };
	my $ddl = 'CREATE TABLE `t` (\n  VECTOR KEY `vk` (`v`) USING `hnsw` (`M`=8)\n)';
	is($run->(status => STATUS_OK, data => [['t', $ddl]]), STATUS_OK, 'VectorIndexParams: the expected parameters pass');
	is($run->(status => STATUS_SEMANTIC_ERROR, err => 1146), STATUS_ENVIRONMENT_FAILURE, 'VectorIndexParams: the table is not there: a failure');
	is($run->(status => STATUS_OK, data => []), STATUS_ENVIRONMENT_FAILURE, 'VectorIndexParams: no definition row: a failure');
	is($run->(status => STATUS_SERVER_CRASHED, err => 2013), STATUS_OK, 'VectorIndexParams: lost connection: excused');
	is($run->(status => STATUS_SKIP, err => 1317), STATUS_OK, 'VectorIndexParams: query killed: excused');
}


# --- VectorIndexParams (PS-11612): the parameters shown for the vector key ---------------------------------------------------
{
	my $pe = \&GenTest::Validator::VectorIndexParams::parse_expectation;
	my $pd = \&GenTest::Validator::VectorIndexParams::parse_definition;
	my $cp = \&GenTest::Validator::VectorIndexParams::compare_params;
	sub show_create { my ($opts) = @_; return "CREATE TABLE `t1` (\n  `id` bigint unsigned NOT NULL,\n  `v` vector(4) NOT NULL,\n  PRIMARY KEY (`id`),\n"
		. "  VECTOR KEY `vk` (`v`) USING `hnsw`" . (defined $opts ? " ($opts)" : "") . "\n) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci" }

	is($pe->("SHOW CREATE TABLE t1"), undef, 'no marker: not handled');
	is_deeply($pe->("SHOW CREATE TABLE t1 /* ExpectVectorParams M=25 ef_construction=200 metric=euclidean */"),
		{ m => 25, ef_construction => 200, metric => 'euclidean' }, 'marker parsed, keys lower-cased');
	is_deeply($pe->("SHOW CREATE TABLE t1 /*ExpectVectorParams  M=8   Metric=COSINE */ /* KnownBug=PS-1 */"),
		{ m => 8, metric => 'cosine' }, 'extra spaces, case, a second marker beside it');

	my $full = $pd->(show_create('`M`=25, `ef_construction`=200, `metric`=`euclidean`'));
	is_deeply($full, { m => 25, ef_construction => 200, metric => 'euclidean' }, 'the format the fixed server prints');
	is_deeply($pd->(show_create(undef)), {}, 'an index with no list (pre-PS-11612, created without options) gives an empty set');
	is_deeply($pd->(show_create('`M`=8')), { m => 8 }, 'pre-PS-11612 index created with M only');
	is($pd->("CREATE TABLE `t1` (`id` int) ENGINE=InnoDB"), undef, 'no vector key');
	is_deeply($pd->("CREATE TABLE `t` (`v` vector(4), KEY `k` (`v`), VECTOR KEY `vk2` (`v`) USING `hnsw` (`metric`=`cosine`, `M`=4, `ef_construction`=64))"),
		{ metric => 'cosine', m => 4, ef_construction => 64 }, 'order does not matter, other keys ignored');

	my $want = { m => 25, ef_construction => 200, metric => 'euclidean' };
	is_deeply([$cp->($want, $full)], [], 'full match');
	is_deeply([$cp->($want, $pd->(show_create(undef)))],
		['ef_construction is not shown (expected ef_construction=200)', 'm is not shown (expected m=25)', 'metric is not shown (expected metric=euclidean)'],
		'pre-fix index with no list: every parameter missing');
	is_deeply([$cp->($want, $pd->(show_create('`M`=25')))], ['ef_construction is not shown (expected ef_construction=200)', 'metric is not shown (expected metric=euclidean)'],
		'only the typed option shown (the PS-11612 symptom)');
	is_deeply([$cp->($want, $pd->(show_create('`M`=16, `ef_construction`=200, `metric`=`euclidean`')))], ['m=16 (expected 25)'], 'wrong value');
	is_deeply([$cp->({ m => 8 }, $pd->(show_create('`M`=8, `ef_construction`=200')))], ['unexpected parameter ef_construction=200'],
		'a stored parameter the expectation does not list is a mismatch');
}


# --- VectorAnnEquivalence::churn_family_table (PS-11823 scope) ---------------------------------------------------------------
{
	my $cf = \&GenTest::Validator::VectorAnnEquivalence::churn_family_table;
	ok($cf->($_), "churn family: $_") for qw(vx_sift vx_minilm vx_stream vx_stream_dup vx_stream_cl vx_stream_m4 vx_hd);
	ok(!$cf->($_), "not churn family: $_") for qw(vidx_small vx_dup_a vx_cos vx_par_keep vxc_123 vx_offpage_vec);
	ok(!$cf->(undef), 'undef table');
	local $ENV{VECTOR_CHURN_TABLES_RE} = '^vidx_';
	ok($cf->('vidx_small') && !$cf->('vx_sift'), 'VECTOR_CHURN_TABLES_RE overrides the pattern');
}


# --- a scan forced by the table's size says nothing about the hints -------------------
{
	my $f = GenTest::Validator::VectorHintHonoured->can('scan_proves_nothing');
	my $scan = "-> Limit: 5 row(s)\n    -> Table scan on t  (cost=0.45 rows=2)\n";
	my $big = "-> Limit: 5 row(s)\n    -> Table scan on t  (cost=42.5 rows=400)\n";
	ok($f->(0, $scan, 5), '2 rows, LIMIT 5, not used: proves nothing, whatever the verdict');
	ok(!$f->(0, $big, 5), '400 rows, LIMIT 5: the scan is a real choice');
	ok($f->(0, $big, 5, 395), 'OFFSET counts towards the reach');
	ok(!$f->(1, $scan, 5), 'the index was used: that is evidence');
}
# --- CheckFieldValue: a NULL or a missing row is not a value ----------------
{
	my $run = sub {
		my ($check, $data, $extra) = @_;
		my $r = GenTest::Result->new(query => "SELECT /* validate 1 $check */ " . ($extra || '') . ' x', status => GenTest::Constants::STATUS_OK(), data => $data);
		my $out = '';
		local *STDOUT; open(STDOUT, '>', \$out);
		return GenTest::Validator::CheckFieldValue::validate(undef, [], [$r]);
	};
	my ($ok, $bad) = (GenTest::Constants::STATUS_OK(), GenTest::Constants::STATUS_ENVIRONMENT_FAILURE());
	is($run->('= 0 for row 1', [[0]]), $ok, 'a real 0 still passes');
	is($run->('<= 6 for row 1', [[2]]), $ok, 'and a value under the bound');
	is($run->('= 0 for row 1', [[undef]]), $bad, 'NULL does not satisfy = 0');
	is($run->('<= 6 for row 1', [[undef]]), $bad, 'nor <= 6');
	is($run->('= 0 for row 1', []), $bad, 'an empty result does not satisfy = 0');
	is($run->('= 0 for row 3', [[0]]), $bad, 'nor does a row that is not there');
	is($run->('= 0 for row all', []), $bad, "'all' rows of an empty result checks nothing, so it fails");
	is($run->('= 0 for row all', [[0], [0]]), $ok, "'all' rows that hold still pass");
	is($run->('= 0 for row 1', [[undef]], '/* KnownBug=PS-0 */'), $ok, 'a NULL on a known-bug check is counted as the expected failure');
}


# --- CheckFieldValue: a check is excused only when this session was refused by the memory cap since the rule's baseline -----------
{
	package CapDbh;
	sub new { my ($c, @n) = @_; return bless { n => [@n] }, $c }
	sub selectrow_array { my $s = shift; return @{$s->{n}} > 1 ? shift @{$s->{n}} : $s->{n}[0] }
	package CapResult;
	sub new { my ($c, $q, $v, $e) = @_; return bless { q => $q, v => $v, e => $e }, $c }
	sub err { return $_[0]{e} }
	sub query { return $_[0]{q} }
	sub status { return $_[0]{e} ? GenTest::Constants::STATUS_SEMANTIC_ERROR() : GenTest::Constants::STATUS_OK() }
	sub data { return [[ $_[0]{v} ]] }
	package main;
	my $plain = 'SELECT 1 /* Validate 1 = 1 for row 1 */';
	my $marked = "$plain /* ExcuseIfCapped */";
	my $run = sub {
		my ($dbh, $q, $v) = @_;
		return GenTest::Validator::CheckFieldValue->validate([FakeExecutor->new($dbh)], [CapResult->new($q, $v)]);
	};
	is($run->(CapDbh->new(5), $marked, 0), STATUS_ENVIRONMENT_FAILURE, 'CheckStart not seen yet: nothing is excused');
	my $d = CapDbh->new(2, 3);
	$run->($d, 'DO 0 /* CheckStart */', 0);
	is($run->($d, $marked, 0), STATUS_OK, 'refused after the baseline: excused');
	is($run->($d, $marked, undef), STATUS_OK, 'a NULL from a refused read is excused too');
	is($run->($d, $plain, 0), STATUS_ENVIRONMENT_FAILURE, 'an unmarked check is never excused');
	$d = CapDbh->new(3);
	$run->($d, 'DO 0 /* CheckStart */', 0);
	is($run->($d, $marked, 0), STATUS_ENVIRONMENT_FAILURE, 'no refusal since the baseline: still a failure');
	$d = CapDbh->new(1, undef);
	$run->($d, 'DO 0 /* CheckStart */', 0);
	is($run->($d, $marked, 0), STATUS_ENVIRONMENT_FAILURE, 'the count cannot be read: still a failure');

	my $skip = "$plain /* SkipAfterError */";
	my $step = sub {
		my ($dbh, $q, $e) = @_;
		GenTest::Validator::CheckFieldValue->validate([FakeExecutor->new($dbh)], [CapResult->new($q, 0, $e)]);
	};
	$d = CapDbh->new(0);
	$step->($d, 'DO 0 /* CheckStart */');
	is($run->($d, $skip, 0), STATUS_ENVIRONMENT_FAILURE, 'SkipAfterError: no failed step, so the check counts');
	$step->($d, 'CALL p()', 1205);
	is($run->($d, $skip, 0), STATUS_OK, 'SkipAfterError: a step failed, so the check is not judged');
	is($run->($d, $plain, 0), STATUS_ENVIRONMENT_FAILURE, 'an untagged check is judged whatever failed before');
	$step->($d, 'DO 0 /* CheckStart */');
	is($run->($d, $skip, 0), STATUS_ENVIRONMENT_FAILURE, 'SkipAfterError: the next CheckStart forgets the old error');
}

done_testing();

