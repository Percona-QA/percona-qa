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
my $skipped = 0;
my $probe_failed = 0;
my $key_absent = 0;
my $key_recovered = 0;

# The optimizer only chooses the vector index when its row estimate for the table exceeds the LIMIT (select_limit < table_records),
# and for a table that was just created, truncated or is tiny that estimate is volatile (rows=1 right after a TRUNCATE).  A plain table
# scan whose estimated row count is not above the LIMIT(+OFFSET) is therefore a legitimate plan, not a missed index: the
# /* ExpectVectorAnn */ assertion says nothing there.  Returns 1 to skip, 0 to assert.  (Same rule as VectorHintHonoured's
# skip_estimated_rows_le_limit; found 2026-10-13 when this validator was first run on the default mix: vidx_scale, rows=1, LIMIT 5.)
sub small_table_skip {
	my ($explain_text, $query) = @_;
	return 0 unless defined $explain_text && defined $query;
	return 0 unless $explain_text =~ m{Table scan on [^\n]*?\(cost=[^ )]+ rows=(\d+)\)};
	my $rows = $1;
	return 0 unless $query =~ m{\bLIMIT\s+(?:(\d+)\s*,\s*)?(\d+)(?:\s+OFFSET\s+(\d+))?}io;
	my $need = $2 + (defined $1 ? $1 : (defined $3 ? $3 : 0));
	return $rows <= $need ? 1 : 0;
}

# 1 if the table the query reads has a vector index right now, 0 if it has none, undef if that cannot be told (query not parseable, probe failed).
# A grammar that drops and re-adds the key (ddl_churn_small: ALTER TABLE vidx_small DROP INDEX vk_small ... ADD VECTOR KEY) leaves a window in which
# "EXPLAIN shows no vector index" is the TRUTH, so /* ExpectVectorAnn */ on that table says nothing then.  Found 2026-12-01: default_safe +
# VectorAnnExplain failed 6 of 9 trials with ddl_churn_small in the mix and 0 of 9 without it.
sub vector_key_present {
	my ($dbh, $query) = @_;
	my $a = GenTest::VectorQuery::parse_ann($query) or return undef;
	my $rows = eval { GenTest::VectorQuery::probe_rows($dbh,
		"SELECT COUNT(*) FROM information_schema.statistics WHERE table_schema = IFNULL("
		. (defined $a->{schema} ? $dbh->quote($a->{schema}) : "NULL") . ", DATABASE()) AND table_name = " . $dbh->quote($a->{table})
		. " AND index_type = 'VECTOR'", 1) };
	return undef unless $rows && @$rows;
	return $rows->[0]->[0] ? 1 : 0;
}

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

	# The probe itself failed (dropped table, deadlock, or the server was killed under the worker: CrashRecovery does that at the end of every
	# run): there is no plan to judge, so no verdict.  A real crash is the Crash reporter's finding, not this validator's.
	my $explain_rows = GenTest::VectorQuery::probe_rows($executor->dbh(), "EXPLAIN $query");
	unless ($explain_rows) {
		$probe_failed++;
		say("VectorAnnExplain: no verdict, the EXPLAIN did not run ($probe_failed so far)") if $probe_failed == 1 || $probe_failed % 500 == 0;
		return STATUS_WONT_HANDLE;
	}
	my $explain_text = join("\n", map { join(' ', map { $_ // '' } @$_) } @$explain_rows);

	my $used = ($explain_text =~ m{\Q$index_used_text\E}sio) ? 1 : 0;

	if ($expect_used && !$used && small_table_skip($explain_text, $query)) {
		$skipped++;
		say("VectorAnnExplain: skipped $skipped ExpectVectorAnn check(s): the table scan's row estimate is not above the LIMIT") if $skipped == 1 || $skipped % 500 == 0;
		return STATUS_OK;
	}

	# The index may be mid-rebuild by another connection.  A miss is only a finding if the key exists now AND the plan misses it again on a second look
	# (DROP INDEX then ADD VECTOR KEY completing between the EXPLAIN and the key check would otherwise slip through as a false positive).
	if ($expect_used && !$used) {
		my $present = vector_key_present($executor->dbh(), $query);
		if (defined $present && !$present) {
			$key_absent++;
			say("VectorAnnExplain: skipped $key_absent ExpectVectorAnn check(s): the table has no vector index at the moment (concurrent DDL)") if $key_absent == 1 || $key_absent % 100 == 0;
			return STATUS_OK;
		}
		# The second look is needed even when the key lookup failed, and if it cannot run there is nothing to judge.
		my $again = GenTest::VectorQuery::probe_rows($executor->dbh(), "EXPLAIN $query");
		unless ($again) {
			$probe_failed++;
			say("VectorAnnExplain: no verdict, the confirming EXPLAIN did not run ($probe_failed so far)") if $probe_failed == 1 || $probe_failed % 500 == 0;
			return STATUS_WONT_HANDLE;
		}
		if (join("\n", map { join(' ', map { $_ // '' } @$_) } @$again) =~ m{\Q$index_used_text\E}sio) {
			$key_recovered++;
			say("VectorAnnExplain: $key_recovered ExpectVectorAnn miss(es) vanished on a second EXPLAIN (index was being rebuilt)") if $key_recovered == 1 || $key_recovered % 100 == 0;
			return STATUS_OK;
		}
	}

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
