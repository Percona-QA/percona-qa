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

# Latency-outlier check for vector index queries. Every other oracle in this
# kit checks WHAT a query returns; none checks HOW LONG it took. A plan
# regression that stays correct (the stale-statistics FORCE INDEX drain, a
# filter that matches fewer rows than the LIMIT, dead-node accumulation) is
# invisible to them. This validator times each query carrying the
# /* ExpectVectorAnn */ marker, groups timings by query shape, and reports a
# query that is much slower than what the same shape normally costs.
#
# Default is LOG ONLY: an outlier is printed and counted, the run continues
# (concurrent DDL, buffer-pool misses and the machine's own load make single
# slow queries normal). VECTOR_LATENCY_STRICT=1 turns an outlier into
# STATUS_ENVIRONMENT_FAILURE, for dedicated single-thread runs on a quiet
# machine. History is per worker thread (validators are forked per thread).
#
# Usage: --validators=VectorAnnLatency  (works alongside VectorAnnExplain).

package GenTest::Validator::VectorAnnLatency;

require Exporter;
@ISA = qw(GenTest::Validator GenTest);

use strict;

use GenTest;
use GenTest::Constants;
use GenTest::Result;
use GenTest::Validator;

my $MIN_SAMPLES = 20;     # timings needed for a shape before it is judged
my $MAX_HISTORY = 500;    # most recent timings kept per shape
my $FLOOR = 0.050;        # seconds; nothing faster than this is ever reported
my $FACTOR = 20;          # times the median of the shape
my %outliers_seen;        # shape => count, for the periodic summary
my %latency_history;      # shape => recent timings (the validator object is an array, so it cannot hold them)

# Collapse literals so queries that differ only in constants share a history.
sub query_shape {
	my ($query) = @_;
	$query =~ s{/\*.*?\*/}{}gs;
	$query =~ s{'[^']*'}{?}g;
	$query =~ s{-?\d+(?:\.\d+)?(?:[eE][-+]?\d+)?}{?}g;
	$query =~ s{\s+}{ }g;
	return substr($query, 0, 200);
}

# Decide whether $elapsed (seconds) is an outlier given $history (array ref of
# earlier timings for the same shape, at least $MIN_SAMPLES long).  Return 1 to
# report it, 0 to accept it.  It has to be BOTH slow in absolute terms (ANN
# queries normally take about a millisecond, so a ratio alone flags harmless
# jitter) and far above what this shape normally costs.  The median is used so
# that one earlier outlier does not raise the bar for the next one.
sub is_latency_outlier {
	my ($elapsed, $history) = @_;
	return 0 unless $elapsed > $FLOOR;
	my @sorted = sort { $a <=> $b } @$history;
	return $elapsed > $FACTOR * $sorted[$#sorted / 2] ? 1 : 0;
}

sub validate {
	my ($validator, $executors, $results) = @_;

	my $result = $results->[0];
	my $query = $result->query();
	return STATUS_WONT_HANDLE unless $query =~ m{/\*\s*ExpectVectorAnn\s*\*/}sio;
	return STATUS_WONT_HANDLE unless $result->status() == STATUS_OK;

	my $elapsed = $result->duration();
	my $shape = query_shape($query);
	my $history = ($latency_history{$shape} //= []);

	my $verdict = STATUS_OK;
	if (@$history >= $MIN_SAMPLES && is_latency_outlier($elapsed, $history)) {
		$outliers_seen{$shape}++;
		my @sorted = sort { $a <=> $b } @$history;
		say(sprintf("VectorAnnLatency: outlier %.1f ms, median for this shape %.2f ms over %d runs (outlier #%d). Query: %s",
			$elapsed * 1000, $sorted[$#sorted / 2] * 1000, scalar(@$history), $outliers_seen{$shape}, $query));
		$verdict = STATUS_ENVIRONMENT_FAILURE if $ENV{VECTOR_LATENCY_STRICT};
	}

	push @$history, $elapsed;
	shift @$history while @$history > $MAX_HISTORY;
	return $verdict;
}

1;
