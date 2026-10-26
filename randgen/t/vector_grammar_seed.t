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

# Server-less test: the vector index grammars are reproducible from RQG's --seed.
#
# RQG seeds its own generator ($prng, GenTest::Random) from --seed and never calls srand(), so Perl's builtin rand() inside a grammar { } block is NOT tied to the seed
# (measured 2026-10-26: two runs with the same seed differed on 35-60% of the generated lines).  The grammars therefore draw from $prng, and this test keeps it that way:
#   1. static: no rand( outside a comment, no srand, and no literal $prng->uint16(0, N) with N above 65535 (one draw has only 16 bits and could never reach past it);
#   2. dynamic: the generator is driven directly (no server), 150 statements, the same seed in TWO SEPARATE PROCESSES gives the identical stream, a different seed does not.
# Two processes are needed on purpose: the grammars keep per-process state (pools, closures that capture $prng), so two runs in one process would test stale state.
# Table names carry the process id (vxm_<pid>, par_vxp_<pid>_p, stats_fresh_probe_<pid> ...): any 5-7 digit run after an underscore is normalised away; SQL-side RAND() and server timing are outside this test.
# Run: perl t/vector_grammar_seed.t   (from the randgen root)

use strict;
use lib 'lib';
use lib '../lib';

use Test::More;

my $dir = defined $ENV{VECTOR_GRAMMAR_DIR} ? $ENV{VECTOR_GRAMMAR_DIR} : 'conf/vector_index_hnsw';   # override only to run the test against old grammars as a control
my @grammars = qw(vector_index_hnsw.yy mix_params.yy mix_cosine.yy mix_stream.yy mix_memory.yy mix_sift.yy mix_minilm.yy mix_shapes.yy vector_index_hnsw_hypergraph_compare.yy);
my $pools = defined $ENV{VECTOR_POOL_DIR} ? $ENV{VECTOR_POOL_DIR} : '/home/saikumar/WORKDIR/rqg_data/pools';
my %needs_pools = (map { $_ => 1 } qw(mix_sift.yy mix_minilm.yy mix_cosine.yy));

# --- 1. static ------------------------------------------------------------------------
foreach my $g (@grammars) {
	my $file = "$dir/$g";
	if (!-e $file) { SKIP: { skip("$g is not in this checkout", 3); } next; }
	open(my $h, '<', $file) or die "$file: $!";
	my (@rand, @srand, @wide);
	my $n = 0;
	while (my $l = <$h>) {
		$n++;
		next if $l =~ /^\s*#/;
		push @rand, $n if $l =~ /(?<![\w>\$])rand\(/;
		push @srand, $n if $l =~ /\bsrand\b/;
		while ($l =~ /uint16\(0,\s*(\d+)\)/g) { push @wide, "$n:$1" if $1 > 65535; }
	}
	close($h);
	is_deeply(\@rand, [], "$g: no rand( outside comments (Perl's rand is not tied to --seed; use \$prng)");
	is_deeply(\@srand, [], "$g: no srand");
	is_deeply(\@wide, [], "$g: no \$prng->uint16(0, N) with N > 65535");
}

# --- 2. dynamic -----------------------------------------------------------------------
my $driver = <<'PERL';
use strict; use lib 'lib';
use GenTest::Generator::FromGrammar;
my ($gf, $seed, $n) = @ARGV;
my $g = GenTest::Generator::FromGrammar->new(grammar_file => $gf, seed => $seed) or die "no generator for $gf";
$g->setSeed($seed + 1); $g->setThreadId(1);       # what GenTest.pm does for worker 1
for (1 .. $n) {
	my $q = $g->next([]); last unless defined $q;
	my $t = join(" ;\n", @$q); $t =~ s/(?<=_)\d{5,7}(?!\d)/PID/g; print "$t\n---\n";
}
PERL

sub stream {
	my ($grammar, $seed, $n) = @_;
	my $script = "/tmp/vector_grammar_seed_$$.pl";
	open(my $o, '>', $script) or die $!; print $o $driver; close($o);
	my $out = `"$^X" $script $dir/$grammar $seed $n 2>&1`;
	unlink $script;
	return $out;
}

foreach my $g (@grammars) {
	if (!-e "$dir/$g") { SKIP: { skip("$g is not in this checkout", 3); } next; }
	if ($needs_pools{$g} && !-d $pools) { SKIP: { skip("$g needs the vector pools in $pools (set VECTOR_POOL_DIR)", 3); } next; }
	my $a = stream($g, 4242, 150); my $b = stream($g, 4242, 150); my $c = stream($g, 4243, 150);
	cmp_ok(length($a), '>', 500, "$g: generated a real stream");
	ok($a eq $b, "$g: the same seed in two separate processes gives the identical stream");
	ok($a ne $c, "$g: a different seed gives a different stream");
}

done_testing();
