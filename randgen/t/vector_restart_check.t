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

# Server-less unit tests for the pure helpers of GenTest::Reporter::VectorRestartCheck (does the HNSW graph survive a restart).
# Run: perl t/vector_restart_check.t   (from the randgen root)

use strict;
use lib 'lib';
use lib '../lib';

use Test::More;

use GenTest::Reporter::VectorRestartCheck;

my $R = 'GenTest::Reporter::VectorRestartCheck';
sub call { my $name = shift; my $c = $R->can($name) or die "no such helper $name"; return $c->(@_); }

# --- parse_table_list ------------------------------------------------------------
{
	is_deeply([ call('parse_table_list', undef) ], [], 'no list');
	is_deeply([ call('parse_table_list', 'a,db2.b') ], [ [ 'test', 'a' ], [ 'db2', 'b' ] ], 'schema defaults to test');
	is_deeply([ call('parse_table_list', 'ok,bad name,x;drop table t,1abc,a.b.c') ], [ [ 'test', 'ok' ] ],
		'anything that is not [schema.]identifier is dropped (these names go into SQL)');
}

# --- parse_metric ------------------------------------------------------------------
{
	is(call('parse_metric', 'KEY `vk` (`v`) /*!80000 TYPE hnsw (M = 8) */'), 'EUCLIDEAN', 'no metric given: euclidean');
	is(call('parse_metric', 'VECTOR KEY `vk` (`v`) TYPE hnsw (M = 8, metric = cosine)'), 'COSINE', 'cosine');
	is(call('parse_metric', "VECTOR KEY vk (v) TYPE hnsw (M=8, METRIC = 'COSINE')"), 'COSINE', 'case and quotes');
	is(call('parse_metric', 'VECTOR KEY vk (v) TYPE hnsw (metric = euclidean)'), 'EUCLIDEAN', 'explicit euclidean');
	is(call('parse_metric', 'VECTOR KEY `vk` (`v`) USING `hnsw` (`M`=8, `ef_construction`=200, `metric`=`cosine`)'), 'COSINE',
		'the form SHOW CREATE TABLE really prints: both names backticked (the first version missed this and probed every cosine index as euclidean)');
	is(call('parse_metric', 'VECTOR KEY `vk` (`v`) USING `hnsw` (`M`=8, `metric`=`euclidean`)'), 'EUCLIDEAN', 'backticked euclidean');
	is(call('parse_metric', 'VECTOR KEY vk (v) TYPE hnsw (metric = dot)'), undef, 'a metric with no probe query: undef');
	is(call('parse_metric', undef), undef, 'undef in, undef out');
}

# --- parse_dim ---------------------------------------------------------------------
{
	is(call('parse_dim', 'vector(4)'), 4, 'vector(4)');
	is(call('parse_dim', 'VECTOR(2500)'), 2500, 'case');
	is(call('parse_dim', 'varchar(32)'), undef, 'not a vector');
	is(call('parse_dim', undef), undef, 'undef');
}

# --- sample_ids ------------------------------------------------------------------
{
	my @ids = (1 .. 10);
	is_deeply([ call('sample_ids', \@ids, 20) ], \@ids, 'fewer rows than the cap: all of them');
	is_deeply([ call('sample_ids', \@ids, 10) ], \@ids, 'exactly the cap: all of them');
	my @s = call('sample_ids', [ 1 .. 1000 ], 5);
	is(scalar @s, 5, 'capped');
	is($s[0], 1, 'first row always included');
	is($s[-1], 1000, 'last row always included (the newest rows are where a lost counter shows)');
	is_deeply([ sort { $a <=> $b } @s ], \@s, 'original order kept');
	is_deeply([ call('sample_ids', [ 7, 8, 9 ], 1) ], [ 7 ], 'cap 1: the first');
	my %seen; my @t = call('sample_ids', [ 1 .. 12 ], 11);
	is(scalar(grep { $seen{$_}++ } @t), 0, 'no duplicates when the stride is close to 1');
}

# --- lcg / random_vector_text --------------------------------------------------------
{
	my ($a, $b) = ({ s => 7 }, { s => 7 });
	is_deeply([ map { call('lcg', $a) } 1 .. 5 ], [ map { call('lcg', $b) } 1 .. 5 ], 'same seed, same sequence (RQG runs must reproduce)');
	my $x = { s => 1 };
	my @v = map { call('lcg', $x) } 1 .. 200;
	is(scalar(grep { $_ < 0 || $_ >= 1 } @v), 0, 'always in [0,1)');
	my ($st1, $st2) = ({ s => 5 }, { s => 5 });
	is(call('random_vector_text', 4, $st1), call('random_vector_text', 4, $st2), 'same seed, same vector');
	like(call('random_vector_text', 4, { s => 9 }), qr/^\[(-?\d+\.\d{5},){3}-?\d+\.\d{5}\]$/, '4 components, bracketed');
	is(scalar(split /,/, call('random_vector_text', 384, { s => 3 })), 384, '384 components');
	my %distinct = map { call('random_vector_text', 4, { s => $_ }) => 1 } 1 .. 50;
	ok(keys %distinct > 45, 'different seeds give different vectors');
}

# --- tolerance -------------------------------------------------------------------
{
	is(call('tolerance', 100, 4), 1, 'ordinary table, 100 rows: 1% = 1');
	is(call('tolerance', 1500, 384), 15, 'ordinary table, 1500 rows: 15');
	is(call('tolerance', 3, 4), 1, 'never below 1');
	is(call('tolerance', 0, 4), 1, 'zero rows: still 1');
	is(call('tolerance', 100, 3000), 10, 'dimension above 1000: 10% (random high-dimension vectors leave orphans without any restart)');
	is(call('tolerance', 100, 1000), 1, 'exactly 1000 is still ordinary');
	is(call('tolerance', 100, undef), 1, 'unknown dimension: ordinary');
}

# --- tolerance_mem ---------------------------------------------------------------
{
	is(call('tolerance_mem', 100), 20, 'a fifth of 100');
	is(call('tolerance_mem', 5), 3, 'floor of 3');
	is(call('tolerance_mem', 0), 3, 'zero rows: 3');
	is(call('tolerance_mem', 1500), 300, 'a fifth of 1500');
}

# --- judge -----------------------------------------------------------------------
{
	my %ok = (checked => 1000, unreachable => 0, narrow => 0, new_inserted => 100, new_unreachable => 0, regressed => 0, old_checked => 1000);
	is_deeply([ call('judge', { %ok }, 2, 4) ], [ 'ok', '' ], 'clean');
	my ($gv, $gwhy) = call('judge', { %ok, gone => 1 }, 2, 4);
	is($gv, 'fail', 'one listed row gone from the table fails, there is no tolerance');
	like($gwhy, qr/1 row\(s\) that the check had listed or inserted are no longer in the table/, 'and says so');
	my ($pv, $pwhy) = call('judge', { %ok, checked => 0, old_checked => 0, new_inserted => 0, errored => 1000, asked => 1000 }, 2, 4);
	is($pv, 'fail', 'every probe failing is not a healthy graph');
	like($pwhy, qr/1000 of 1000 probes failed with a statement error after the crash recovery/, 'and the reason names the errors');
	is((call('judge', { %ok, errored => 10, asked => 1000 }, 2, 4))[0], 'ok', '10 of 1000 failed probes: within the 1% tolerance');
	is((call('judge', { %ok, unreachable => 10 }, 2, 4))[0], 'ok', 'ordinary: 10 of 1000 restarted rows is within the 1% tolerance');
	my ($v, $why) = call('judge', { %ok, unreachable => 11 }, 2, 4);
	is($v, 'fail', '11 of 1000 > 1%');
	like($why, qr/11 of 1000 restarted row\(s\) unreachable \(allowed 10\)/, 'and says how many were allowed');
	is((call('judge', { %ok, new_unreachable => 1 }, 2, 4))[0], 'ok', 'one new row of 100 is tolerated (floor 1)');
	is((call('judge', { %ok, new_unreachable => 20 }, 2, 4))[0], 'ok', 'in memory (phase B): up to a fifth of the new rows may be unreachable on a clean server (clustered data, measured 6 of 100)');
	is((call('judge', { %ok, new_unreachable => 21 }, 2, 4))[0], 'fail', 'more than a fifth is catastrophic (a label reissued over a live node)');
	is((call('judge', { %ok, regressed => 2 }, 2, 4))[0], 'ok', '2 old rows lost of 1000: tolerated (1% = 10)');
	is((call('judge', { %ok, regressed => 200 }, 2, 4))[0], 'ok', 'in memory (phase C): 200 of 1000 old rows is still within a fifth');
	is((call('judge', { %ok, regressed => 201 }, 2, 4))[0], 'fail', '201 of 1000 old rows lost after the inserts: fail');
	is((call('judge', { %ok, new_unreachable => 7, regressed => 6, old_checked => 106, unreachable => 1, checked => 106 }, 2, 3000))[0], 'ok',
		'the measured clean-binary noise of vx_offpage_vec (3000-d: 7 of 100 new rows, 6 of 106 old rows, 1 restarted) passes');
	is((call('judge', { %ok, new_unreachable => 21 }, 2, 3000))[0], 'fail', 'but 21 of 100 new rows fails even there');
	is((call('judge', { %ok, narrow => 3 }, 2, 4))[0], 'ok', '3 narrow misses: tolerated (floor of 3)');
	is((call('judge', { %ok, narrow => 20 }, 2, 4))[0], 'ok', '20 of 1000 = 2%: tolerated');
	is((call('judge', { %ok, narrow => 21 }, 2, 4))[0], 'fail', '21 of 1000 > 2%: fail');
	is((call('judge', { %ok, checked => 10, narrow => 4, old_checked => 10 }, 2, 4))[0], 'fail', 'small table: 4 narrow misses exceed the floor of 3');
	is((call('judge', { %ok, checked => 1000, narrow => 50 }, 10, 4))[0], 'ok', 'the narrow percentage is a parameter');
	($v, $why) = call('judge', { %ok, unreachable => 500, new_unreachable => 60, regressed => 400 }, 2, 4);
	like($why, qr/500 of 1000 restarted.*60 of 100 new.*400 old/, 'all reasons are listed (persistence damage looks like this)');
}

# --- judge: phase D (after the clean restart) ------------------------------------
{
	my %ok = (checked => 1000, unreachable => 0, narrow => 0, new_inserted => 100, new_unreachable => 0, regressed => 0, old_checked => 1000,
		restarted_again => 1, rs_new_checked => 100, rs_new_unreachable => 0, rs_old_checked => 1000, rs_old_unreachable => 0);
	is((call('judge', { %ok }, 2, 4))[0], 'ok', 'clean after the restart too');
	is((call('judge', { %ok, rs_new_unreachable => 1 }, 2, 4))[0], 'ok', 'one inserted row lost by the restart: within the floor of 1');
	my ($v, $why) = call('judge', { %ok, rs_new_unreachable => 98 }, 2, 4);
	is($v, 'fail', 'neighbors_not_persisted / persist_label_as_base_pk look like this: nearly every inserted row lost');
	like($why, qr/98 of 100 rows inserted by the check cannot be found after a clean restart \(allowed 1\)/, 'and the reason names the phase');
	($v, $why) = call('judge', { %ok, rs_old_unreachable => 400 }, 2, 4);
	is($v, 'fail', 'old rows lost by the restart fail');
	like($why, qr/400 of 1000 rows that were found before cannot be found after a clean restart/, 'reason');
	is((call('judge', { %ok, rs_new_unreachable => 7, rs_old_unreachable => 6, rs_old_checked => 106 }, 2, 3000))[0], 'fail',
		'phase D is differential (only rows found in memory before the restart are asked about): high dimension is no excuse, 7 of 100 lost by the restart fail');
	is((call('judge', { %ok, rs_new_unreachable => 1 }, 2, 3000))[0], 'ok', 'but the floor of 1 still applies');
	# persist_level_minus_one: after the clean restart every probe errors, so nothing is "checked" -- that used to pass vacuously (0/0 checked).
	($v, $why) = call('judge', { %ok, rs_asked => 1100, rs_errored => 1100, rs_new_checked => 0, rs_old_checked => 0 }, 2, 4);
	is($v, 'fail', 'every probe erroring after the restart is a failure, not "nothing checked"');
	like($why, qr/1100 of 1100 probes failed with a statement error after a clean restart \(allowed 11\)/, 'reason names the errors');
	is((call('judge', { %ok, rs_asked => 1100, rs_errored => 11 }, 2, 4))[0], 'ok', 'a few errors within the 1% floor are tolerated');
	is((call('judge', { %ok, rs_asked => 1100, rs_errored => 12 }, 2, 4))[0], 'fail', 'one more than allowed fails');
	is((call('judge', { %ok, rs_asked => 1100, rs_errored => 1100, restarted_again => 0 }, 2, 4))[0], 'ok', 'ignored when no clean restart happened');
	my %no = (%ok, restarted_again => 0, rs_new_checked => 0, rs_old_checked => 0, rs_new_unreachable => 50);
	is((call('judge', { %no }, 2, 4))[0], 'ok', 'counters are ignored when no clean restart happened (VECTOR_RESTART_CLEAN_RESTART=0)');
}

# --- judge: phase E (insert again after the clean restart) ------------------------
{
	my %ok = (checked => 1000, unreachable => 0, narrow => 0, new_inserted => 100, new_unreachable => 0, regressed => 0, old_checked => 1000,
		restarted_again => 1, rs_new_checked => 100, rs_new_unreachable => 0, rs_old_checked => 1000, rs_old_unreachable => 0, rs_asked => 1100, rs_errored => 0,
		e_ran => 1, e_inserted => 100, e_new_unreachable => 0, e_pool => 1100, e_lost => 0);
	is(call('e_allowed', 0, 1100), 11, 'allowance with no loss before the restart: 1% of the pool');
	is(call('e_allowed', 0, 50), 3, 'floor of 3 on a small pool');
	is(call('e_allowed', 4, 1100), 23, '3 x what the same inserts lost before the restart, plus the floor');
	is((call('judge', { %ok }, 2, 4))[0], 'ok', 'nothing lost: ok');
	is((call('judge', { %ok, e_lost => 11 }, 2, 4))[0], 'ok', 'within the floor');
	my ($v, $why) = call('judge', { %ok, e_lost => 100 }, 2, 4);
	is($v, 'fail', 'a stale label counter reissues labels: ~100 live nodes overwritten by 100 inserts');
	like($why, qr/100 of 1100 rows lost by inserting after the clean restart \(the same inserts before it lost 0; allowed 11\)/, 'reason names both numbers');
	is((call('judge', { %ok, regressed => 8, e_lost => 30 }, 2, 4))[0], 'ok', 'a lossy graph (8 lost before) is allowed 3x as many after');
	is((call('judge', { %ok, regressed => 8, e_lost => 36 }, 2, 4))[0], 'fail', 'but not more');
	is((call('judge', { %ok, e_new_unreachable => 21 }, 2, 4))[0], 'fail', 'catastrophic in-memory loss of the rows inserted after the restart');
	is((call('judge', { %ok, e_ran => 0, e_lost => 500 }, 2, 4))[0], 'ok', 'ignored when phase E did not run');
	my $c = { checked => 10, unreachable => 0, narrow => 0, new_inserted => 10, new_unreachable => 0, regressed => 1, restarted_again => 1,
		rs_new_checked => 10, rs_new_unreachable => 0, rs_old_checked => 10, rs_old_unreachable => 0, e_ran => 1, e_inserted => 10, e_pool => 20, e_lost => 2 };
	like(call('summary_line', 'ok', 'test.t', 'EUCLIDEAN', 10, 'index', $c, 0.2, ''), qr/\| inserting again after it: 10 inserted, 2 of 20 earlier rows lost \(before the restart: 1\)/, 'summary shows phase E');
}

# --- summary_line with phase D ---------------------------------------------------
{
	my $c = { checked => 10, unreachable => 0, narrow => 0, new_inserted => 100, new_unreachable => 0, regressed => 0, old_checked => 10,
		restarted_again => 1, rs_new_checked => 100, rs_new_unreachable => 3, rs_old_checked => 10, rs_old_unreachable => 0 };
	like(call('summary_line', 'fail', 't.x', 'EUCLIDEAN', 10, 'index', $c, 0.5, 'why'),
		qr/old rows regressed 0 \| after a clean restart: new rows 3\/100 unreachable, old rows 0\/10 unreachable \[0\.5s\] -- why$/, 'phase D counters shown');
}

# --- fill_value / insert_plan ----------------------------------------------------
{
	is(call('fill_value', 'int'), '0', 'int');
	is(call('fill_value', 'VARCHAR'), "'rst'", 'varchar, case-insensitive');
	is(call('fill_value', 'datetime'), "'2000-01-01 00:00:00'", 'datetime');
	is(call('fill_value', 'json'), "CAST('{}' AS JSON)", 'json');
	is(call('fill_value', 'enum'), undef, 'enum: unknown, undef');
	is(call('fill_value', 'geometry'), undef, 'geometry: unknown, undef');

	# [name, data_type, is_nullable, column_default, extra]
	my $plain = [ [ 'id', 'bigint', 'NO', undef, 'auto_increment' ], [ 'label', 'varchar', 'YES', undef, '' ], [ 'v', 'vector', 'NO', undef, '' ] ];
	is_deeply(call('insert_plan', $plain, 'v', 'id'), { v => 'VEC' }, 'auto-increment pk and a nullable column are left out');

	my $label_not_null = [ [ 'id', 'bigint', 'NO', undef, 'auto_increment' ], [ 'label', 'varchar', 'NO', undef, '' ], [ 'v', 'vector', 'NO', undef, '' ] ];
	is_deeply(call('insert_plan', $label_not_null, 'v', 'id'), { v => 'VEC', label => "'rst'" }, 'NOT NULL without default is filled (this was the vx_sift / vx_stream skip)');

	my $manual_pk = [ [ 'id', 'bigint', 'NO', undef, '' ], [ 'v', 'vector', 'NO', undef, '' ] ];
	is_deeply(call('insert_plan', $manual_pk, 'v', 'id'), { v => 'VEC', id => 'PK' }, 'a pk that does not auto-increment is marked PK (the vx_cos_l2 / vxs_ skip)');

	my $has_default = [ [ 'id', 'bigint', 'NO', undef, 'auto_increment' ], [ 'k', 'int', 'NO', '0', '' ], [ 'v', 'vector', 'NO', undef, '' ] ];
	is_deeply(call('insert_plan', $has_default, 'v', 'id'), { v => 'VEC' }, 'a column with a default is left out');

	my $generated = [ [ 'id', 'bigint', 'NO', undef, 'auto_increment' ], [ 'g', 'int', 'NO', undef, 'VIRTUAL GENERATED' ], [ 'v', 'vector', 'NO', undef, '' ] ];
	is_deeply(call('insert_plan', $generated, 'v', 'id'), { v => 'VEC' }, 'a generated column is left out');

	my $odd = [ [ 'id', 'bigint', 'NO', undef, 'auto_increment' ], [ 'e', 'enum', 'NO', undef, '' ], [ 'v', 'vector', 'NO', undef, '' ] ];
	is(call('insert_plan', $odd, 'v', 'id'), undef, 'a required column of an unknown type: no plan');
}

# --- summary_line ----------------------------------------------------------------
{
	my $c = { checked => 412, unreachable => 0, narrow => 1, new_inserted => 100, new_unreachable => 0, regressed => 0 };
	my $line = call('summary_line', 'ok', 'test.vidx_small', 'EUCLIDEAN', 412, 'index', $c, 1.44, '');
	like($line, qr/^VectorRestartCheck OK test\.vidx_small metric=EUCLIDEAN rows=412 plan=index \| restarted: checked=412 unreachable=0 narrow=1 \| new rows: 100 inserted, 0 unreachable \| old rows regressed 0 \[1\.4s\]$/,
		'one line with the counters');
	$c->{unreachable} = 3;
	like(call('summary_line', 'fail', 'test.t', 'COSINE', 10, 'index', $c, 0.2, '3 restarted row(s) unreachable'), qr/^VectorRestartCheck FAIL .* -- 3 restarted row\(s\) unreachable$/, 'failure reason appended');
}

# --- insert_damage / the verdict on a refused INSERT -------------------------------
{
	like(call('insert_damage', 1022, "Can't write; duplicate key in table 'vidx_small'"), qr/duplicate key/, 'ER_DUP_KEY on the vector table is index damage');
	like(call('insert_damage', 1712, 'Index vidx_small is corrupted'), qr/corrupted/, 'ER_INDEX_CORRUPT is index damage');
	like(call('insert_damage', 9999, 'Index t is corrupted'), qr/corrupted/, 'the message alone is enough');
	is(call('insert_damage', 1062, "Duplicate entry '5' for key 'PRIMARY'"), undef, 'a user unique-key violation is not index damage');
	is(call('insert_damage', 1114, "The table 't' is full"), undef, 'a full table (memory cap) is not index damage');
	is(call('insert_damage', 0, ''), undef, 'no error: nothing');
	is(call('insert_damage', undef, undef), undef, 'undef error: nothing');
	my $base = { checked => 100, unreachable => 0, narrow => 0, new_inserted => 0, new_unreachable => 0, regressed => 0 };
	is((call('judge', { %$base }, 2, 8))[0], 'ok', 'a skipped insert phase with no error code is no failure');
	my ($v, $why) = call('judge', { %$base, b_insert_damage => "Can't write; duplicate key in table 't'" }, 2, 8);
	is($v, 'fail', 'a duplicate-key INSERT after the crash recovery fails the table');
	like($why, qr/after the crash recovery failed with a vector-index error/, 'and says when');
	($v, $why) = call('judge', { %$base, e_insert_damage => 'Index t is corrupted' }, 2, 8);
	is($v, 'fail', 'a corruption error on the INSERT after the clean restart fails the table');
	like($why, qr/after the clean restart failed with a vector-index error: Index t is corrupted/, 'and says when');
}

# --- insert_new_rows: a damage error after some inserts succeeded must not be lost ----
{
	package FakeInsertDbh {
		sub new { my ($c, %fail) = @_; return bless { fail => \%fail, n => 0, err => 0 }, $c }
		sub err { $_[0]{err} }
		sub errstr { $_[0]{err} ? "injected error $_[0]{err}" : undef }
		sub do { my $s = shift; $s->{err} = $s->{fail}{ ++$s->{n} } || 0; return $s->{err} ? undef : 1 }
		sub selectall_arrayref { return [ [ 'id', 'bigint', 'NO', undef, '' ], [ 'v', 'vector', 'NO', undef, '' ] ] }
		sub selectrow_array { return (10) }
	}
	my @args = ('test', 't', 'id', 'v', 4, 6, 1, 10);

	my ($ids, $note, $damage) = call('insert_new_rows', FakeInsertDbh->new(3 => 1712), @args);
	is(scalar @$ids, 5, 'the other five inserts succeeded');
	like($damage, qr/1712/, 'and the damage error is still reported');

	($ids, $note, $damage) = call('insert_new_rows', FakeInsertDbh->new(2 => 1022, 4 => 1114), @args);
	like($damage, qr/1022/, 'a later harmless error does not hide it');

	($ids, $note, $damage) = call('insert_new_rows', FakeInsertDbh->new(3 => 1114), @args);
	is($damage, undef, 'a full table is not damage');

	($ids, $note, $damage) = call('insert_new_rows', FakeInsertDbh->new(1 => 1712), @args);
	is($ids, undef, 'first insert refused: no ids');
	like($damage, qr/1712/, 'and the damage is reported');
}


# --- checked nothing is not OK ------------------------------------------------------
{
	my $fail = GenTest::Constants::STATUS_TEST_FAILURE();
	is(call('final_status', 0, 0, 1), $fail, 'no table with a verdict: the run fails');
	is(call('final_status', 0, 0, 0), 0, 'not when only logging');
	is(call('final_status', 0, 2, 1), 0, 'checked tables that passed stay OK');
	is(call('final_status', GenTest::Constants::STATUS_DATABASE_CORRUPTION(), 0, 1), GenTest::Constants::STATUS_DATABASE_CORRUPTION(), 'a worse status is kept');
	ok(call('nothing_probed', 'ok', { checked => 0 }), 'ok with no row probed is not ok');
	ok(!call('nothing_probed', 'fail', { checked => 0 }), 'a failure is never turned into a skip');
	ok(!call('nothing_probed', 'ok', { checked => 3 }), 'probed rows are a verdict');
}
# rows that are gone are reported as skipped by the sweep, and every phase adds them to {gone}
{
	my $r = GenTest::Reporter::VectorRestartCheck::sweep_ids(FakeGoneDbh->new(), 'test.t', 'id', 'v', 'EUCLIDEAN', [ 1, 2, 3 ]);
	is($r->{skipped}, 3, 'three vanished rows are three skips');
	my %c = (gone => 0);
	GenTest::Reporter::VectorRestartCheck::recheck_table(FakeGoneDbh->new(), { counts => \%c,
		state => { T => 'test.t', pk => 'id', col => 'v', metric => 'EUCLIDEAN', new_ids => [ 4 ], old_found => [ 1, 2 ] } });
	is($c{gone}, 3, 'rows lost across the clean restart are counted');
}

# a NULL distance from the own-vector probe is not a match
{
	my $r = GenTest::Reporter::VectorRestartCheck::sweep_ids(FakeNullDbh->new(), 'test.t', 'id', 'v', 'EUCLIDEAN', [ 1, 2 ]);
	is_deeply($r->{found}, [], 'no row is found by a NULL distance');
	is_deeply($r->{unreachable}, [ 1, 2 ], 'both count as unreachable');
}

done_testing();

package FakeGoneDbh {
	sub new { return bless {}, $_[0] }
	sub err { 0 }
	sub errstr { undef }
	sub do { 1 }
	sub selectrow_array { 1 }      # \@vrc_q IS NULL: the row was not found
}

package FakeNullDbh {
	sub new { return bless {}, $_[0] }
	sub err { 0 }
	sub errstr { undef }
	sub do { 1 }
	sub selectrow_array { 0 }
	sub selectall_arrayref { return [ [ undef ] ] }
}
