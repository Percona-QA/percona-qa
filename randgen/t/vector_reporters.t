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

# Server-less unit tests for the pure helpers of GenTest::Reporter::VectorRecallDrift.
# Run: perl t/vector_reporters.t   (from the randgen root)

use strict;
use lib 'lib';
use lib '../lib';

use Test::More;

use GenTest::Reporter::VectorRecallDrift;

my $R = 'GenTest::Reporter::VectorRecallDrift';
# call a helper of the reporter by name (code ref lookup, so strict refs stays on)
sub call { my $name = shift; my $c = $R->can($name) or die "no such helper $name"; return $c->(@_); }

# --- parse_table_list ------------------------------------------------------------
{
	is_deeply([ call('parse_table_list', undef) ], [ 'vx_stream', 'vx_stream_hd' ], 'default table list');
	is_deeply([ call('parse_table_list', '') ], [ 'vx_stream', 'vx_stream_hd' ], 'empty string means default');
	is_deeply([ call('parse_table_list', ' a_1 , b2 ') ], [ 'a_1', 'b2' ], 'whitespace trimmed');
	is_deeply([ call('parse_table_list', 'ok,bad name,x;drop table t,1abc,fine') ], [ 'ok', 'fine' ],
		'anything that is not a plain identifier is dropped (these names go into SQL)');
}

# --- percentile ------------------------------------------------------------------
{
	my @s = (1 .. 10);
	is(call('percentile', \@s, 50), 6, 'p50 of 1..10 (nearest rank, upper)');
	is(call('percentile', \@s, 95), 10, 'p95 of 1..10');
	is(call('percentile', \@s, 100), 10, 'p100 does not run off the end');
	is(call('percentile', [ 7 ], 95), 7, 'single value');
	is(call('percentile', [], 50), undef, 'empty list gives undef');
	is(call('percentile', undef, 50), undef, 'undef list gives undef');
}

# --- random_vector_string / default_range ------------------------------------------
{
	my $v = call('random_vector_string', 4, 100);
	like($v, qr/^\[(-?\d+\.\d{4},){3}-?\d+\.\d{4}\]$/, 'four components, four decimals, bracketed');
	my @c = split /,/, substr(call('random_vector_string', 128, 1), 1, -1);
	is(scalar @c, 128, '128 components');
	my $out = grep { abs($_) > 1 } @c;
	is($out, 0, 'every component within the requested range');
	my $big = grep { abs($_) > 100 } split /,/, substr(call('random_vector_string', 500, 100), 1, -1);
	is($big, 0, 'range 100 respected');
	is(call('default_range', 4), 100, 'low dimension: +-100');
	is(call('default_range', 8), 100, 'dimension 8 is still low');
	is(call('default_range', 128), 1, 'high dimension: +-1');
}

# --- recall_of ---------------------------------------------------------------------
{
	is(call('recall_of', 10, 10), 1, 'all within the exact K-th distance');
	is(call('recall_of', 8, 10), 0.8, 'two beyond it');
	is(call('recall_of', 0, 10), 0, 'none within');
	is(call('recall_of', 0, 0), undef, 'empty exact answer: no recall');
	is(call('recall_of', 5, undef), undef, 'undef exact count: no recall');
}

# --- enforced ----------------------------------------------------------------------
{
	local $ENV{VECTOR_DRIFT_ENFORCE};
	delete $ENV{VECTOR_DRIFT_ENFORCE};
	ok(call('enforced', 'reach'), 'reach enforced by default');
	ok(call('enforced', 'complete'), 'complete enforced by default');
	ok(!call('enforced', 'recall'), 'recall NOT enforced by default');
	$ENV{VECTOR_DRIFT_ENFORCE} = 'recall, reach';
	ok(call('enforced', 'recall'), 'recall can be switched on');
	ok(!call('enforced', 'complete'), 'and complete is then off');
	$ENV{VECTOR_DRIFT_ENFORCE} = '';
	ok(!call('enforced', 'reach'), 'an empty setting means log only');
}

# --- format_sample -----------------------------------------------------------------
{
	my %base = (t => 30, table => 'vx_stream', rows => 2000, recall10 => 1.0, recall100 => 0.999,
	            reach_ok => 40, reach_n => 40, reach_transient => 0, complete_ok => 40, complete_n => 40,
	            p50 => 1.5, p95 => 2.5, scan_p50 => 9.0);
	my $l1 = call('format_sample', \%base, \%base);
	like($l1, qr/^VectorRecallDrift t=30s table=vx_stream rows=2000 recall\@10=1\.000 recall\@100=0\.999 reach=40\/40 \(transient 0\) complete=40\/40 ann_p50=1\.50ms ann_p95=2\.50ms scan_p50=9\.00ms$/,
		'first sample: no comparison suffix');
	my $l1b = call('format_sample', { %base, ins => 100, upd => 3000, del => 1000 }, undef);
	like($l1b, qr/ dml=100\/3000\/1000 turnover=2\.0x$/, 'cumulative dml counts and turnover (updates + deletes per row)');
	my %later = (%base, t => 150, rows => 3000, recall10 => 0.95, p95 => 5.0, reach_transient => 2);
	my $l2 = call('format_sample', \%later, \%base);
	like($l2, qr/reach=40\/40 \(transient 2\)/, 'transient misses are shown');
	like($l2, qr/\| vs first sample: recall\@10 -0\.050, rows x1\.50, ann_p95 x2\.00$/, 'drift against the first sample');
	my $l3 = call('format_sample', { %base, recall10 => undef, recall100 => undef, p50 => undef, p95 => undef, scan_p50 => undef }, \%base);
	like($l3, qr/recall\@10=n\/a recall\@100=n\/a/, 'missing measurements print n/a instead of dying');
}

# --- expected_fail -----------------------------------------------------------------
{
	local $ENV{VECTOR_DRIFT_EXPECT_FAIL};
	delete $ENV{VECTOR_DRIFT_EXPECT_FAIL};
	ok(call('expected_fail', 'reach', 'vx_stream_hd'), 'the 128-d reachability loss is expected by default');
	ok(!call('expected_fail', 'reach', 'vx_stream'), 'but not on the 4-d table');
	ok(!call('expected_fail', 'complete', 'vx_stream_hd'), 'nor an incomplete answer');
	$ENV{VECTOR_DRIFT_EXPECT_FAIL} = 'none';
	ok(!call('expected_fail', 'reach', 'vx_stream_hd'), '"none" makes everything fatal again');
	$ENV{VECTOR_DRIFT_EXPECT_FAIL} = 'reach:a, complete:b';
	ok(call('expected_fail', 'complete', 'b') && call('expected_fail', 'reach', 'a'), 'a list with spaces');
}

done_testing();
