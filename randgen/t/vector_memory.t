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

# Server-less unit tests for the pure helpers of GenTest::Reporter::VectorMemoryAccounting (PS-11750, Innodb_hnsw_memory_used).
# Run: perl t/vector_memory.t   (from the randgen root)

use strict;
use lib 'lib';
use lib '../lib';

use Test::More;

use GenTest::Reporter::VectorMemoryAccounting;

my $R = 'GenTest::Reporter::VectorMemoryAccounting';
sub call { my $name = shift; my $c = $R->can($name) or die "no such helper $name"; return $c->(@_); }

# every test starts from the documented defaults
sub defaults { delete @ENV{qw(VECTOR_MEM_REQUIRE VECTOR_MEM_CAP_SLACK_PCT VECTOR_MEM_CAP_SLACK_BYTES VECTOR_MEM_KEEP_TABLES)}; }
defaults();

my $MB = 1048576;

# --- sample_line / analyze_samples round trip -------------------------------------
{
	is(call('sample_line', 5, 1234, 24 * $MB), "S 5 1234 " . 24 * $MB, 'sample line format');
	is(call('sample_line', 5, 1234, undef), 'S 5 1234 0', 'an undefined cap is written as 0 (unlimited)');

	my ($p, $n, $max, $caps) = call('analyze_samples', map { call('sample_line', $_ * 5, $_ * $MB, 0) . "\n" } 0 .. 4);
	is_deeply($p, [], 'a growing counter with no cap is clean');
	is($n, 5, 'five samples counted');
	is($max, 4 * $MB, 'peak is the largest sample');
	is_deeply($caps, [0], 'one cap value seen (0 = unlimited)');

	($p, $n, $max, $caps) = call('analyze_samples');
	is_deeply([ scalar @$p, $n, $max ], [ 0, 0, 0 ], 'no samples is not a failure (other reporters own a dead server)');

	($p) = call('analyze_samples', "garbage\n", "S 1 2\n", "\n");
	is_deeply($p, [], 'unparsable lines are ignored');
}

# --- wrap detection ---------------------------------------------------------------
{
	my $wrapped = '18446744073709547520';      # unsigned 0 - 4096; digit strings, as the server returns them (a Perl float would print as 1.8e+19)
	my ($p) = call('analyze_samples', call('sample_line', 5, 100, 0), call('sample_line', 10, $wrapped, 0));
	is(scalar @$p, 1, 'one wrap problem');
	like($p->[0], qr/t=10s .*wrapped/, 'names the sample and says wrapped');

	($p) = call('analyze_samples', call('sample_line', 5, '1125899906842623', 0));
	is_deeply($p, [], 'just under 2^50 is a legal (huge) value');
	($p) = call('analyze_samples', call('sample_line', 5, '1125899906842624', 0));
	is(scalar @$p, 1, 'exactly 2^50 counts as wrapped');
}

# --- cap check --------------------------------------------------------------------
{
	my $cap = 100 * $MB;
	my $slack = $cap * 1.05 + 4194304;
	my ($p) = call('analyze_samples', map { call('sample_line', $_, $cap + 1 * $MB, $cap) } 1 .. 3);
	is_deeply($p, [], 'a 1% overshoot is a normal slab overshoot');

	($p) = call('analyze_samples', call('sample_line', 1, int($slack), $cap));
	is_deeply($p, [], 'exactly at cap + 5% + 4 MB is allowed');

	($p) = call('analyze_samples', call('sample_line', 1, int($slack) + 1, $cap), call('sample_line', 2, int($slack) + 9, $cap));
	is(scalar @$p, 1, 'above the limit is one problem (reported once, not per sample)');
	like($p->[0], qr/above the cap \d+/, 'names the cap');

	# the cap changed during the run: no bound can be asserted from samples
	($p) = call('analyze_samples', call('sample_line', 1, 10 * $MB, $cap), call('sample_line', 2, 500 * $MB, 24 * $MB));
	is_deeply($p, [], 'a run that changed innodb_hnsw_max_memory is not cap-checked');

	# cap 0 means unlimited
	($p) = call('analyze_samples', call('sample_line', 1, 999 * $MB, 0));
	is_deeply($p, [], 'no cap, no bound');

	# a wrapped value is reported as a wrap, not also as a cap overshoot
	($p) = call('analyze_samples', call('sample_line', 1, '9223372036854775808', $cap));
	is(scalar @$p, 1, 'a wrapped value under a cap gives the wrap problem only');
	like($p->[0], qr/wrapped/, 'it is the wrap one');

	$ENV{VECTOR_MEM_CAP_SLACK_PCT} = 0; $ENV{VECTOR_MEM_CAP_SLACK_BYTES} = 0;
	($p) = call('analyze_samples', call('sample_line', 1, $cap + 1, $cap));
	is(scalar @$p, 1, 'slack switches are honoured (zero slack: one byte over fails)');
	defaults();
}

# --- MISSING (server without the variable) ----------------------------------------
{
	my ($p) = call('analyze_samples', "MISSING\n");
	is_deeply($p, [], 'a pre-PS-11750 server is skipped by default');
	$ENV{VECTOR_MEM_REQUIRE} = 1;
	($p) = call('analyze_samples', "MISSING\n");
	is(scalar @$p, 1, 'but fails when VECTOR_MEM_REQUIRE=1');
	like($p->[0], qr/no Innodb_hnsw_memory_used/, 'and says why');
	defaults();
}

# --- leak_problem (the end-of-run oracle) -----------------------------------------
{
	is(call('leak_problem', 0, 12, 0), undef, '0 after the final drop: the books close');
	is(call('leak_problem', '0', 0, 0), undef, 'also when nothing was dropped (a run with no vector table)');
	like(call('leak_problem', 65536, 7, 0), qr/LEAK: 65536 bytes .* after dropping 7 vector table/, 'a remainder is a LEAK with the count');
	like(call('leak_problem', 65536, 7, 2), qr/2 kept by VECTOR_MEM_KEEP_TABLES/, 'kept tables are named so the failure is explainable');
	like(call('leak_problem', undef, 3, 0), qr/could not be read/, 'an unreadable counter is a problem, not a pass');
}

# --- keep_table / vector_tables_sql -----------------------------------------------
{
	is(call('keep_table', 'test', 'vx_a'), 0, 'nothing is kept by default');
	$ENV{VECTOR_MEM_KEEP_TABLES} = '^test\.vx_keep';
	is(call('keep_table', 'test', 'vx_keep1'), 1, 'regex matches schema.table');
	is(call('keep_table', 'test', 'vx_a'), 0, 'and only those');
	is(call('keep_table', 'other', 'vx_keep1'), 0, 'the schema is part of the match');
	$ENV{VECTOR_MEM_KEEP_TABLES} = '';
	is(call('keep_table', 'test', 'vx_keep1'), 0, 'an empty regex keeps nothing');
	defaults();

	my $sql = call('vector_tables_sql');
	like($sql, qr/index_type = 'VECTOR'/, 'selects by index type');
	foreach my $s (qw(mysql sys information_schema performance_schema)) {
		like($sql, qr/'$s'/, "never touches $s");
	}
}


# --- checked nothing is not OK ------------------------------------------------------
{
	my %full = (final => 1, final_done => 1, samples => 3, peak => 100, dropped => 2);
	is(call('no_verdict_reason', %full), undef, 'samples, a graph and the final drop: a verdict');
	like(call('no_verdict_reason', %full, final_done => 0), qr/final drop did not run/, 'the leak check never ran');
	like(call('no_verdict_reason', %full, peak => 0, dropped => 0), qr/no graph was ever counted/, 'nothing was ever counted');
	is(call('no_verdict_reason', %full, peak => 0), undef, 'a table was dropped: its graph is accounted for');
	like(call('no_verdict_reason', %full, final => 0, final_done => 0, samples => 0), qr/no sample/, 'no drop and no sample');

	no warnings 'redefine';
	local *DBI::connect = sub { undef };
	local $ENV{TMPDIR} = '/nonexistent';
	is(GenTest::Reporter::VectorMemoryAccounting::report(bless([ 'dsn' ], 'FakeReporter')), GenTest::Constants::STATUS_TEST_FAILURE(),
	   'an unreachable server does not close the books');
}

# A failed status query must not switch the reporter off; an answer with no row means the server has no such variable.
{
	package FakeMemDbh;
	sub new { my ($c, $err) = @_; return bless { err => $err }, $c }
	sub selectrow_array { return () }
	sub err { return $_[0]{err} }
	sub disconnect { }
	package main;
	require File::Temp;
	local $ENV{TMPDIR} = File::Temp::tempdir(CLEANUP => 1);
	local $ENV{VECTOR_MEM_INTERVAL} = -1;
	no warnings 'redefine';
	my $err = 2013;
	local *GenTest::Reporter::VectorMemoryAccounting::connect_to = sub { FakeMemDbh->new($err) };
	my $rep = bless([ 'dsn' ], 'FakeReporter');
	my $missing = sub { open(my $h, '<', "$ENV{TMPDIR}/vector_memory_accounting.state") or return 0; return scalar grep { /^MISSING/ } <$h> };
	GenTest::Reporter::VectorMemoryAccounting::monitor($rep);
	is($missing->(), 0, 'a lost connection during a sample records nothing');
	$err = undef;
	GenTest::Reporter::VectorMemoryAccounting::monitor($rep);
	is($missing->(), 1, 'a query that succeeds with no row records MISSING');
}
package FakeReporter { sub dsn { $_[0][0] } sub properties { die } }
done_testing();
