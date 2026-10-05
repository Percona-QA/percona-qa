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

# Live pass/fail check for whether a query used an HNSW vector index (F11,
# design doc section 8/9), modeled on GenTest::Validator::ExplainMatch's
# structure (EXPLAIN the query, inspect the text) but with two differences
# that matter for this specific check:
#
# - Opt-in via a marker comment, not applied to every SELECT. ExplainMatch
#   runs unconditionally on any query starting with SELECT; that is wrong
#   here, because some of this kit's own queries (ann_query_must_fallback,
#   the exact subquery inside recall_check_small, mvcc_orphan_check) are
#   deliberately expected NOT to use the index. A query that wants this
#   validator's opinion says so with a trailing comment:
#     /* ExpectVectorAnn */    -- must show the index was used
#     /* ExpectNoVectorAnn */  -- must show a full scan instead
#   Same convention this repo already uses for
#   GenTest::Validator::CheckFieldValue's "Validate ... for row ..." marker.
#   A second marker, /* KnownBug=<id> */, says "this expectation is the
#   CORRECT behaviour and the server is known to get it wrong": a mismatch is
#   then an expected failure (logged and counted, run continues) and a match
#   is reported as an unexpected pass ("appears fixed, remove the marker").
#   Switches: VECTOR_KNOWN_BUGS_STRICT=1 / VECTOR_XPASS_FAIL=1, see
#   GenTest::VectorQuery::known_bug_outcome. For hint-scope expectations
#   derived automatically, see GenTest::Validator::VectorHintHonoured.
#
# - Bare EXPLAIN (tree format), never EXPLAIN FORMAT=TRADITIONAL. Confirmed
#   live against this feature: FORMAT=TRADITIONAL is outright rejected under
#   the hypergraph optimizer, and something not yet root-caused (see
#   conf/vector_index_hnsw/vector_index_hnsw.yy's comment on
#   hypergraph_explain_check) can leave it failing on a connection for the
#   rest of a run afterward. Tree format works in every state tested,
#   including under the hypergraph optimizer, so it's the safer signal to
#   depend on in something that runs on every matching query. The text to
#   look for is confirmed live: "Vector index search on <table> using
#   <index>" when the index is used; a fallback to a full scan shows
#   "Table scan on <table>" with a "Sort:" step instead, never that phrase.

package GenTest::Validator::VectorAnnExplain;

require Exporter;
@ISA = qw(GenTest::Validator GenTest);

use strict;

use GenTest;
use GenTest::Constants;
use GenTest::Result;
use GenTest::Validator;
use GenTest::VectorQuery;

my $index_used_text = 'Vector index search';

sub validate {
	my ($validator, $executors, $results) = @_;

	my $executor = $executors->[0];
	my $query = $results->[0]->query();

	my $expect_used;
	if ($query =~ m{/\*\s*ExpectVectorAnn\s*\*/}sio) {
		$expect_used = 1;
	} elsif ($query =~ m{/\*\s*ExpectNoVectorAnn\s*\*/}sio) {
		$expect_used = 0;
	} else {
		return STATUS_WONT_HANDLE;
	}

	my $known_bug = ($query =~ m{/\*\s*KnownBug=([\w.-]+)\s*\*/}sio) ? $1 : undef;

	my $explain_rows = $executor->dbh()->selectall_arrayref("EXPLAIN $query");
	my $explain_text = join("\n", map { join(' ', map { $_ // '' } @$_) } @$explain_rows);

	my $used = ($explain_text =~ m{\Q$index_used_text\E}sio) ? 1 : 0;

	if (defined $known_bug) {
		my $ok = GenTest::VectorQuery::known_bug_outcome($known_bug, $used == $expect_used,
			"expected vector index usage ".($expect_used ? "YES" : "NO").", EXPLAIN shows ".($used ? "YES" : "NO").". Query: $query");
		return STATUS_OK if $ok;
		say("VectorAnnExplain: known bug $known_bug strict switch set; expected usage ".($expect_used ? "YES" : "NO")
			." EXPLAIN shows ".($used ? "YES" : "NO").". Query: $query");
		return STATUS_ENVIRONMENT_FAILURE;
	}

	if ($used == $expect_used) {
		return STATUS_OK;
	} else {
		say(
			"VectorAnnExplain: expected vector index usage to be "
			.($expect_used ? "YES" : "NO")." but EXPLAIN shows "
			.($used ? "YES" : "NO").". Query: $query"
		);
		say("EXPLAIN output:\n$explain_text");
		return STATUS_ENVIRONMENT_FAILURE;
	}
}

1;
