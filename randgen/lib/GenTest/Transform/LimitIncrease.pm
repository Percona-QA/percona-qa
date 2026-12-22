# Copyright (c) 2008, 2012 Oracle and/or its affiliates. All rights reserved.
# Use is subject to license terms.
# Copyright (c) 2026 Percona LLC
# Modified by Percona LLC, 2026: see the git history for the changes.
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

package GenTest::Transform::LimitIncrease;

require Exporter;
@ISA = qw(GenTest GenTest::Transform);

use strict;
use lib 'lib';

use GenTest;
use GenTest::Transform;
use GenTest::Constants;

sub transform {
	my ($class, $orig_query) = @_;

	# We skip: - [OUTFILE | INFILE] queries because these are not data producing and fail (STATUS_ENVIRONMENT_FAILURE)
	#          - SELECT ... INTO @variable, same reason as the other
	#            "wrap/rewrite the SELECT" transformers: no client-visible
	#            result set to compare, surfaces as "produced no query
	#            which could be validated" rather than a clean skip
	#          - a query already carrying its own /* Validate ... */
	#            marker: that marker asserts a specific, fixed expected
	#            value for THIS exact query shape (see
	#            GenTest::Validator::CheckFieldValue). A blind LIMIT
	#            rewrite can land on a LIMIT nested inside a subquery that
	#            feeds a scalar/aggregate comparison at the outer level --
	#            "the result becomes a superset" does not hold for a query
	#            whose own result is a single asserted boolean/aggregate,
	#            only for one whose result is a plain row listing. Confirmed
	#            live: rewriting the inner LIMIT of a snapshot_isolation_check
	#            comparison flips its own hand-asserted result (0 -> 1) for
	#            a reason with nothing to do with the query's real semantics.
	#          - approximate-nearest-neighbor DISTANCE() queries: a
	#            superset relationship between LIMIT n and a much larger
	#            LIMIT does not hold for an approximate index the way it
	#            does for an exact sort -- confirmed live (Percona Server's
	#            HNSW vector index): raising LIMIT can change which
	#            candidates the search explores, not just how many of a
	#            fixed ordering it returns. This is the feature's own
	#            documented behavior (approximate, "not bit-reproducible"),
	#            not a defect this transformer should be flagging.
	return STATUS_WONT_HANDLE if $orig_query =~ m{(OUTFILE|INFILE|PROCESSLIST)}sio
		|| $orig_query =~ m{OFFSET}sio
		|| $orig_query =~ m{INTO\s+\@}sio
		|| $orig_query =~ m{/\*\s*Validate\s}sio
		|| $orig_query =~ m{(?<![A-Za-z0-9_])(?:VECTOR_)?DISTANCE\s*\(}sio;

	if ($orig_query =~ s{LIMIT\s+\d+}{LIMIT 4294836225}sio) {
		return $orig_query." /* TRANSFORM_OUTCOME_SUPERSET */";
	} else {
		return $orig_query." LIMIT 4294836225 /* TRANSFORM_OUTCOME_UNORDERED_MATCH */";
	}
}

1;
