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

# --- query_mode ---------------------------------------------------------------------
{
	local $ENV{VECTOR_DRIFT_QUERY_MODE};
	delete $ENV{VECTOR_DRIFT_QUERY_MODE};
	is(call('query_mode', 'vx_stream'), 'uniform', 'uniform queries by default');
	is(call('query_mode', 'vx_stream_cl'), 'data', 'clustered table: queries are taken from the data');
	is(call('query_mode', 'vx_stream_dup'), 'data', 'duplicate-heavy table: queries are taken from the data');
	$ENV{VECTOR_DRIFT_QUERY_MODE} = 'data';
	is(call('query_mode', 'vx_stream'), 'data', 'the environment forces data mode');
	$ENV{VECTOR_DRIFT_QUERY_MODE} = 'auto';
	is(call('query_mode', 'vx_stream_cl'), 'data', '"auto" falls back to the table name rule');
}

# --- perturb_vector_string ------------------------------------------------------------
{
	is(call('perturb_vector_string', '[1,2,3]', 0), '[1.0000,2.0000,3.0000]', 'zero noise only reformats');
	my $p = call('perturb_vector_string', '[10,-20,30.5,0]', 0.5);
	my @c = $p =~ /(-?\d+\.\d+)/g;
	is(scalar(@c), 4, 'dimension is kept');
	my @orig = (10, -20, 30.5, 0);
	my $ok = 1; $ok &&= abs($c[$_] - $orig[$_]) <= 0.5001 for 0 .. 3;
	ok($ok, 'every component stays within the noise bound');
	is(call('perturb_vector_string', undef, 1), undef, 'undef in, undef out');
	is(call('perturb_vector_string', 'not a vector', 1), undef, 'garbage is rejected');
	is(call('perturb_vector_string', '[1,x,3]', 1), undef, 'a non-numeric component is rejected');
	like(call('perturb_vector_string', '[1e-3,2E2]', 0), qr/^\[0\.0010,200\.0000\]$/, 'exponent notation parses');
}

# --- parse_vector_key -------------------------------------------------------------------
{
	my $create = "CREATE TABLE `t` (\n  `id` bigint unsigned NOT NULL AUTO_INCREMENT,\n  `v` vector(4) NOT NULL,\n  PRIMARY KEY (`id`),\n  VECTOR KEY `vk` (`v`) USING `hnsw` (`M`=16)\n) ENGINE=InnoDB";
	my ($name, $col, $clause) = call('parse_vector_key', $create);
	is($name, 'vk', 'key name'); is($col, 'v', 'key column');
	like($clause, qr/^VECTOR KEY `vk` \(`v`\)/i, 'clause starts with the key definition');
	is($clause, 'VECTOR KEY `vk` (`v`) USING `hnsw` (`M`=16)', 'the whole clause, with its closing parenthesis, as the server prints it');
	unlike($clause, qr/ENGINE|,/, 'clause stops at the end of the key definition');
	my $cos = "  VECTOR KEY `ck` (`v`) USING `hnsw` (`M`=12, `ef_construction`=200, `metric`=`cosine`) COMMENT 'a, (b)',\n  KEY `k` (`id`)\n";
	is((call('parse_vector_key', $cos))[2], "VECTOR KEY `ck` (`v`) USING `hnsw` (`M`=12, `ef_construction`=200, `metric`=`cosine`) COMMENT 'a, (b)'",
		'every option and the comment survive, the list comma does not');
	my @none = call('parse_vector_key', "CREATE TABLE t (id int, KEY k (id))");
	is(scalar(@none), 0, 'a table without a vector key gives an empty list');
	@none = call('parse_vector_key', undef);
	is(scalar(@none), 0, 'undef gives an empty list');
}

# --- rebuild_delta ---------------------------------------------------------------------
{
	ok(abs(call('rebuild_delta', 0.95, 0.70) - 0.25) < 1e-9, 'delta is rebuilt minus live');
	ok(call('rebuild_delta', 0.60, 0.70) < 0, 'a live index better than a rebuilt one gives a negative delta');
	is(call('rebuild_delta', undef, 0.7), undef, 'unknown rebuilt recall');
	is(call('rebuild_delta', 0.7, undef), undef, 'unknown live recall');
}

# --- latency_regression ----------------------------------------------------------------
{
	my %ok = (rows => 4000, p95 => 2.0, scan_p50 => 30.0);
	is(call('latency_regression', \%ok), undef, 'an index faster than the scan is fine');
	like(call('latency_regression', { %ok, p95 => 40.0 }), qr/^latency: ANN p95 40\.00 ms is above the exact scan p50 30\.00 ms/, 'slower than the scan is reported');
	is(call('latency_regression', { %ok, p95 => 4.0, scan_p50 => 1.0 }), undef, 'below the absolute floor it is ignored');
	is(call('latency_regression', { %ok, p95 => 40.0, rows => 500 }), undef, 'small tables are exempt');
	is(call('latency_regression', { rows => 4000, p95 => undef, scan_p50 => 1 }), undef, 'missing measurement');
	like(call('latency_regression', { %ok, p95 => 8.0, scan_p50 => 1.0 }, 10) // 'none', qr/^none$/, 'a custom floor applies');
}

# --- format_sample with a rebuild --------------------------------------------------------
{
	my %b = (t => 60, table => 'x', rows => 2000, recall10 => 0.70, recall100 => 0.8, reach_ok => 40, reach_n => 40, reach_transient => 0,
	         complete_ok => 40, complete_n => 40, p50 => 1, p95 => 2, scan_p50 => 9, rebuilt10 => 0.95, delta => 0.25);
	like(call('format_sample', \%b, undef), qr/ rebuilt\@10=0\.950 delta=\+0\.250/, 'rebuild fields are logged when measured');
	delete @b{qw(rebuilt10 delta)};
	unlike(call('format_sample', \%b, undef), qr/rebuilt/, 'and absent otherwise');
}

# --- defaults for the new data shapes ------------------------------------------------------
{
	local $ENV{VECTOR_DRIFT_EXPECT_FAIL};
	delete $ENV{VECTOR_DRIFT_EXPECT_FAIL};
	ok(call('expected_fail', 'complete', 'vx_stream_dup'), 'a short answer on the duplicate-heavy table is a known failure (PS-11780)');
	ok(call('expected_fail', 'rebuild', 'vx_stream_cl'), 'a rebuild gap on the clustered table is known');
	ok(!call('expected_fail', 'rebuild', 'vx_stream'), 'a rebuild gap on the uniform 4-d table is not');
	ok(!call('expected_fail', 'latency', 'vx_stream_dup'), 'latency is never expected to fail');
}

# --- state_line / summarize_state (the end-of-run verdict) --------------------------------------------------------
{
	is(call('state_line', 'FAIL', 213, 'reach', 'vx_sift', "1 of 40\nseed rows missed"), 'FAIL 213 reach vx_sift 1 of 40 seed rows missed',
	   'one line per event, newlines flattened');
	my @lines = (
		call('state_line', 'XFAIL', 20, 'complete', 'vx_stream_dup', 'short answer'),
		call('state_line', 'XFAIL', 40, 'complete', 'vx_stream_dup', 'short answer'),
		call('state_line', 'FAIL', 213, 'reach', 'vx_sift', 'first miss'),
		call('state_line', 'FAIL', 233, 'reach', 'vx_sift', 'second miss'),
		call('state_line', 'FAIL', 250, 'rebuild', 'vx_sift', 'delta 0.2'),
		"garbage line\n",
	);
	my ($fails, $x, $first, $byk) = call('summarize_state', map { "$_\n" } @lines[0 .. 4], $lines[5]);
	is($fails, 3, 'unexpected failures are counted');
	is_deeply($x, { 'complete:vx_stream_dup' => 2 }, 'expected failures are tallied by kind:table');
	is($first, 'FAIL 213 reach vx_sift first miss', 'the first unexpected failure is kept');
	is_deeply($byk, { 'reach:vx_sift' => 2, 'rebuild:vx_sift' => 1 }, 'unexpected failures are tallied by kind:table');
	my ($f0, $x0, $first0) = call('summarize_state');
	is($f0, 0, 'an empty state file means no failures'); is_deeply($x0, {}, 'and no expected ones'); is($first0, undef, 'and no first failure');
	my ($f1) = call('summarize_state', call('state_line', 'XFAIL', 5, 'reach', 'vx_stream_hd', 'x'));
	is($f1, 0, 'expected failures alone do not fail the run');
}

# --- reporter type: the end-of-run report() must be called -------------------------------------------------------------
{
	use GenTest::Reporter;
	ok(call('type') & REPORTER_TYPE_PERIODIC, 'still a periodic reporter');
	ok(call('type') & REPORTER_TYPE_ALWAYS, 'and invoked at the end of every run, where it delivers the verdict');
}

# --- VectorOwnVectorSweep: pure helpers ---------------------------------------------
{
	use GenTest::Reporter::VectorOwnVectorSweep;
	my $S = 'GenTest::Reporter::VectorOwnVectorSweep';
	my $sc = sub { my $name = shift; my $c = $S->can($name) or die "no such helper $name"; return $c->(@_); };

	is_deeply([ $sc->('parse_table_list', undef, 'a,b') ], [ 'a', 'b' ], 'default list is used when the variable is unset');
	is_deeply([ $sc->('parse_table_list', '', 'a,b') ], [ 'a', 'b' ], 'and when it is empty');
	is_deeply([ $sc->('parse_table_list', 'x, y ,z;DROP', 'a') ], [ 'x', 'y' ], 'whitespace is trimmed and unsafe identifiers are dropped');
	is_deeply([ $sc->('parse_table_list', undef, undef) ], [], 'no list and no default: nothing to sweep');

	is($sc->('verdict', 0, 0, 0, 500), 'ok', 'no misses, not expected: ok');
	is($sc->('verdict', 3, 0), 'fail', 'misses, not expected: fail');
	is($sc->('verdict', 3, 1), 'xfail', 'misses, expected (known bug): xfail');
	is($sc->('verdict', 0, 1, 0, 500), 'xpass', 'no misses on a table listed as expected to miss: xpass (the bug looks fixed)');

	is($sc->('by_label_text', {}), '-', 'no misses: a dash');
	is($sc->('by_label_text', { s => 23 }), 's=23', 'one label');
	is($sc->('by_label_text', { seed => 5, s => 61, other => 5 }), 's=61 other=5 seed=5', 'largest first, ties by name');
	ok($sc->('type') & REPORTER_TYPE_ALWAYS, 'runs at the end of the run');
	ok(!($sc->('type') & REPORTER_TYPE_PERIODIC), 'and is not periodic');
}

# --- VectorOwnVectorSweep: a probe that errors is not a probe that passed ------------
{
	my $S = 'GenTest::Reporter::VectorOwnVectorSweep';
	my $verdict = $S->can('verdict');
	my $sweep = $S->can('sweep_table');

	my $r = $sweep->(FakeSweepDbh->new(ann_err => { 1 => 1, 2 => 1, 3 => 1, 4 => 1 }), 'test.t', 100);
	is($r->{errored}, 4, 'every probe errored: all four are counted');
	is($r->{checked}, 0, 'and none counts as checked');
	is($verdict->($r->{misses}, 0, $r->{errored}, $r->{checked}), 'error', 'all probes errored is not ok');
	is($verdict->($r->{misses}, 1, $r->{errored}, $r->{checked}), 'error', 'nor an xpass on a table expected to miss');

	$r = $sweep->(FakeSweepDbh->new(miss => { 2 => 1 }, retry_err => { 2 => 1 }), 'test.t', 100);
	is($r->{misses}, 1, 'a miss stays a miss when the wide retry errors');
	is($r->{errored}, 1, 'and the retry error is counted');

	is($verdict->(0, 0, 1, 499), 'ok', 'one error in 500 probes is within the 1% tolerance');
	is($verdict->(0, 0, 6, 494), 'error', 'six are not');
	is($verdict->(3, 0, 6, 494), 'fail', 'observed misses still fail');

	$r = $sweep->(FakeSweepDbh->new(), 'test.t', 100);
	is($verdict->($r->{misses}, 0, $r->{errored}, $r->{checked}), 'ok', 'a healthy table is still ok');

	$r = $sweep->(FakeSweepDbh->new(null => { 3 => 1 }), 'test.t', 100);
	is($r->{misses}, 1, 'a NULL distance is a miss, not a distance of zero');
	is($r->{unreachable}, 1, 'and stays one at the widest search');
}
# A stand-in DBI handle for sweep_table: rows 1..$rows; a probe of an id in {ann_err} errors, one in {miss} is not found at distance 0.
package FakeSweepDbh {
	sub new { my ($c, %a) = @_; return bless { rows => 4, ann_err => {}, miss => {}, retry_err => {}, err => 0, ef_wide => 0, %a }, $c }
	sub err { $_[0]{err} }
	sub errstr { $_[0]{err} ? 'injected probe error' : undef }
	sub do {
		my ($s, $q) = @_; $s->{err} = 0;
		$s->{id} = $1 if $q =~ /WHERE id = (\d+)/;
		$s->{ef_wide} = ($q =~ /= 100000/ ? 1 : 0) if $q =~ /innodb_hnsw_ef_search/;
		return 1;
	}
	sub selectrow_array { my ($s, $q) = @_; $s->{err} = 0; return $q =~ /COUNT/ ? ($s->{rows}) : (0) }
	sub selectall_arrayref {
		my ($s, $q) = @_; $s->{err} = 0;
		return [ map { [ $_, 's' ] } 1 .. $s->{rows} ] if $q =~ /^SELECT id,/;
		return [ [ '-> Vector index search' ] ] if $q =~ /^EXPLAIN/;
		my $id = $s->{id};
		if ($s->{ef_wide} ? $s->{retry_err}{$id} : $s->{ann_err}{$id}) { $s->{err} = 3170; return undef }
		return [ [ $s->{null}{$id} ? undef : $s->{miss}{$id} ? 0.5 : 0 ] ];
	}
}


# --- checked nothing is not OK ------------------------------------------------------
use File::Temp qw(tempdir);
{
	my $S = 'GenTest::Reporter::VectorOwnVectorSweep';
	my $verdict = $S->can('verdict');
	is($verdict->(0, 0, 0, 0), 'none', 'no row probed: no verdict');
	is($verdict->(0, 1, 0, 0), 'none', 'and never an xpass on a table expected to miss');

	my $run = sub {
		my ($dbh, %env) = @_;
		local %ENV = (%ENV, VECTOR_OWN_TABLES => 't', %env);
		no warnings 'redefine';
		local *DBI::connect = sub { $dbh };
		return $S->can('report')->(bless([ 'dsn' ], 'FakeReporter'));
	};
	is($run->(FakeSweepDbh->new(rows => 0)), GenTest::Constants::STATUS_TEST_FAILURE(), 'only an empty table: the run fails');
	is($run->(FakeSweepDbh->new(rows => 0), VECTOR_OWN_EXPECT_MISS => 't'), GenTest::Constants::STATUS_TEST_FAILURE(), 'also when a miss was expected');
	is($run->(FakeSweepDbh->new(rows => 0), VECTOR_OWN_ENFORCE => 0), GenTest::Constants::STATUS_OK(), 'but not when only logging');
	is($run->(undef), GenTest::Constants::STATUS_TEST_FAILURE(), 'an unreachable server is not a pass');
	is($run->(FakeSweepDbh->new()), GenTest::Constants::STATUS_OK(), 'a probed healthy table passes');
}

{
	my $report = sub {
		my ($lines, %env) = @_;
		my $dir = tempdir(CLEANUP => 1);
		local %ENV = (%ENV, TMPDIR => $dir, %env);
		if (@$lines) { open(my $h, '>', "$dir/vector_recall_drift.state") or die; print $h "$_\n" for @$lines; close($h); }
		return GenTest::Reporter::VectorRecallDrift::report(bless({}, 'FakeReporter'));
	};
	is($report->([]), GenTest::Constants::STATUS_TEST_FAILURE(), 'drift: no sample judged anything, the run fails');
	is($report->([], VECTOR_DRIFT_ENFORCE => ''), GenTest::Constants::STATUS_OK(), 'but not when only logging');
	is($report->([ 'CHECKED 0 sample vx_stream 60', 'CHECKED 0 reach vx_stream 40' ]), GenTest::Constants::STATUS_OK(), 'one judged table is a verdict');
	is($report->([ 'CHECKED 0 sample vx_stream 20' ]), GenTest::Constants::STATUS_TEST_FAILURE(), 'recall judged but no seed row ever probed: the run fails');
	is($report->([ 'CHECKED 0 sample vx_stream 20' ], VECTOR_DRIFT_ENFORCE => 'complete'), GenTest::Constants::STATUS_OK(), 'unless reachability is not enforced');
	is($report->([ 'CHECKED 0 sample vx_stream 60', 'FAIL 9 reach vx_stream x' ]), GenTest::Constants::STATUS_ENVIRONMENT_FAILURE(), 'a failure still wins');
}

{
	my $measure = GenTest::Reporter::VectorRecallDrift->can('measure_table');
	my $dbh = FakeDriftDbh->new(metric => 'cosine', broken => 1);
	my $s = $measure->($dbh, 't', 0);
	is($s->{checks}, 0, 'every ANN query fails: nothing was judged');
	like($s->{error}, qr/injected/, 'the first error is kept for the log');
	is($s->{p50}, undef, 'a failed query is not timed as a fast one');

	$dbh = FakeDriftDbh->new(metric => 'cosine');
	$s = $measure->($dbh, 't', 0);
	ok($s->{checks} > 0, 'a working cosine table is judged');
	ok((grep { /COUNT\(DISTINCT id\) FROM a\)/ } @{$dbh->{sql}}), 'recall and completeness count distinct rows, not returned rows');
	ok((grep { /'COSINE'/ } @{$dbh->{sql}}) && !(grep { /'EUCLIDEAN'/ } @{$dbh->{sql}}), 'and every query uses the metric of its index');

	$s = $measure->(FakeDriftDbh->new(null => 1), 't', 0);
	ok($s->{reach_n} > 0 && !$s->{reach_ok}, 'a NULL distance reaches no seed row');
	ok((grep { /nearest distance NULL/ } @{$s->{failures}}), 'and the failure says NULL');
}
done_testing();

package FakeReporter { sub dsn { $_[0][0] } }
# A stand-in DBI handle for measure_table: 20 rows of 4 dimensions; {broken} makes every ANN statement fail.
package FakeDriftDbh {
	sub new { my ($c, %a) = @_; return bless { metric => 'euclidean', broken => 0, sql => [], err => 0, %a }, $c }
	sub err { $_[0]{err} }
	sub errstr { $_[0]{err} ? 'injected ANN error' : undef }
	sub quote { "'$_[1]'" }
	sub _run {
		my ($s, $q) = @_;
		push @{$s->{sql}}, $q;
		$s->{err} = ($s->{broken} && $q =~ /ORDER BY (?:DISTANCE\(|d )|DISTANCE\(.*LIMIT/ && $q !~ /^EXPLAIN/) ? 3170 : 0;
		return !$s->{err};
	}
	sub do { my ($s, $q) = @_; $s->_run($q); return 1 }
	sub selectrow_array { my ($s, $q) = @_; $s->_run($q); return $q =~ /COUNT\(\*\)/ ? (20) : $q =~ /VECTOR_DIM/ ? (4) : (0) }
	sub selectrow_arrayref {
		my ($s, $q) = @_;
		return undef unless $s->_run($q);
		return [ 't', "CREATE TABLE `t` (\n  VECTOR KEY `vk` (`v`) USING `hnsw` (`metric`=`$s->{metric}`)\n)" ] if $q =~ /^SHOW CREATE/;
		return [ 10, 10, 10 ] if $q =~ /^WITH/;
		return undef;
	}
	sub selectcol_arrayref { my ($s, $q) = @_; return undef unless $s->_run($q); return [ 1, 2, 3 ] }
	sub selectall_arrayref {
		my ($s, $q) = @_;
		return undef unless $s->_run($q);
		return [ [ '-> Vector index search' ] ] if $q =~ /^EXPLAIN/;
		return [ [ $s->{null} ? undef : 0 ] ];
	}
}
