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

# Scope-aware check that an index hint on an ANN query is honoured.
#
# Unlike GenTest::Validator::VectorAnnExplain (opt-in, one hand-written
# expectation per query), this validator needs no marker: for every
#   SELECT ... FROM t [index hints] [WHERE ..] ORDER BY DISTANCE(..) LIMIT n
# it derives the expected "does the plan use the vector index?" from the
# query's own hint clauses (GenTest::VectorQuery::expected_vector_use) and
# compares that with EXPLAIN. That covers every hint kind x scope
# combination the grammar can generate, including the ones nobody thought to
# tag by hand -- which is exactly where the FOR ORDER BY scope bug hid
# (see conf/vector_index_hnsw/README.md, "Hint scope").
#
# Known bugs are registered below with the region of hint space they affect.
# A mismatch inside a registered region is an XFAIL (logged, counted, run
# continues); the same query behaving correctly is an XPASS ("appears fixed").
# See GenTest::VectorQuery::known_bug_outcome for the strict switches.
#
# Cases deliberately NOT asserted: FORCE INDEX ... FOR ORDER BY (no agreed
# plan), queries that error out, tables without a vector index at the moment
# of the check (ddl_churn drops/re-adds them).

package GenTest::Validator::VectorHintHonoured;

require Exporter;
@ISA = qw(GenTest::Validator GenTest);

use strict;

use GenTest;
use GenTest::Constants;
use GenTest::Result;
use GenTest::Validator;
use GenTest::VectorQuery;

my $index_used_text = 'Vector index search';

# Per-process verdict counters. RQG workers do not run END blocks, so they are
# reported periodically (1st decision, then every 50th), never only at exit.
my %count;
my $decided = 0;
my $last_progress = 0;
sub tally {
	my $what = shift;
	$count{$what}++;
	my $is_decision = ($what =~ /^(pass|xfail|xpass|fail)$/) ? 1 : 0;
	$decided++ if $is_decision;
	# count-based alone cannot tell 1 from 49, so also at most once a minute
	if (($is_decision && ($decided == 1 || $decided % 50 == 0)) || time - $last_progress >= 60) {
		$last_progress = time;
		say("VectorHintHonoured progress (pid $$): ".join(', ', map { "$_=$count{$_}" } sort keys %count));
	}
}

# id => predicate over the hint-scope detail that characterises the bug.
# The ORDER BY scope hint removes the vector index, the JOIN scope keeps it,
# yet the ANN search is still used (keys_in_use_for_order_by is never
# consulted by the vector eligibility test). Filed as PS-11626.
my %KNOWN_BUGS = (
	'PS-11626' => sub {
		my $d = shift;
		return $d->{join} && !$d->{order_by};
	},
);

# Pure decision function (unit-tested without a server).
#   $sql   the query text, $vk the vector index name, $used 1/0 from EXPLAIN
# Returns (verdict, text[, bug_id]); verdict is one of
#   WONT_HANDLE  not an ANN query / nothing to assert
#   PASS         plan matches what the hints require
#   FAIL         plan contradicts the hints, no known bug covers it
#   XFAIL        plan contradicts the hints inside a known-bug region
#   XPASS        a known-bug region behaved correctly
sub evaluate {
	my ($sql, $vk, $used) = @_;

	my $ann = GenTest::VectorQuery::parse_ann($sql);
	return ('WONT_HANDLE', 'not an ANN query') unless $ann;
	return ('WONT_HANDLE', 'no index hints') unless @{$ann->{hints}};

	my ($expected, $detail) = GenTest::VectorQuery::expected_vector_use($ann->{hints}, $vk);
	return ('WONT_HANDLE', 'expectation not defined for this hint combination') unless defined $expected;

	my $what = "hints require vector search to be ".($expected ? "USED" : "NOT USED")
		." (JOIN scope ".($detail->{join} ? "keeps" : "drops")." $vk, ORDER BY scope "
		.($detail->{order_by} ? "keeps" : "drops")." $vk) but EXPLAIN shows it "
		.($used ? "USED" : "NOT USED");

	my $bug;
	foreach my $id (sort keys %KNOWN_BUGS) {
		if ($KNOWN_BUGS{$id}->($detail)) { $bug = $id; last; }
	}

	if ($used == $expected) {
		return ('XPASS', $what, $bug) if defined $bug;
		return ('PASS', $what);
	}
	return ('XFAIL', $what, $bug) if defined $bug;
	return ('FAIL', $what);
}

# The optimizer skips the vector index when LIMIT (+ OFFSET) is not below its ESTIMATED row count
# (the "LIMIT < table_records" gate of the PS-11212 optimizer), and that estimate can be far below the real
# row count after heavy DML (seen: "Table scan ... rows=1" on a table that always holds 5+ rows).  A plan
# that scans a table the optimizer believes holds no more rows than the LIMIT is therefore legitimate, not a
# dishonoured hint.  Returns the estimate from the first "Table scan" line of an EXPLAIN text, or undef.
sub estimated_scan_rows {
	my ($explain_text) = @_;
	return $1 if defined $explain_text && $explain_text =~ m{Table scan on [^\n]*?\(cost=[^ )]+ rows=(\d+)\)};
	return undef;
}

# A table scan of a table estimated to be no bigger than LIMIT (+ OFFSET) was the only sensible plan, whatever the hints
# say: it is evidence neither for nor against them.
sub scan_proves_nothing {
	my ($used, $explain_text, $limit, $offset) = @_;
	return 0 if $used;
	my $est = estimated_scan_rows($explain_text);
	return (defined $est && $est <= $limit + ($offset || 0)) ? 1 : 0;
}

sub validate {
	my ($validator, $executors, $results) = @_;

	my $executor = $executors->[0];
	my $result = $results->[0];
	my $query = $result->query();

	return STATUS_WONT_HANDLE if $result->status() != STATUS_OK;
	return STATUS_WONT_HANDLE unless $query =~ m{\b(IGNORE|USE|FORCE)\s+(INDEX|KEY)\b}io;

	my $ann = GenTest::VectorQuery::parse_ann($query);
	unless ($ann && @{$ann->{hints}}) {
		tally('skip_not_single_table_ann');	# aliases/joins/GROUP BY etc. are not validated
		return STATUS_WONT_HANDLE;
	}

	my $dbh = $executor->dbh();
	my $schema = $ann->{schema};
	my @vk = GenTest::VectorQuery::vector_index_names($dbh, $schema, $ann->{table}, $ann->{column});
	unless (@vk == 1) { tally('skip_no_unique_vector_index'); return STATUS_WONT_HANDLE; }

	my $explain_rows = GenTest::VectorQuery::probe_rows($dbh, "EXPLAIN $query");
	unless ($explain_rows) { tally('skip_explain_error'); return STATUS_WONT_HANDLE; }	# e.g. dropped table, deadlock
	my $explain_text = join("\n", map { join(' ', map { $_ // '' } @$_) } @$explain_rows);
	my $used = ($explain_text =~ m{\Q$index_used_text\E}io) ? 1 : 0;

	my ($verdict, $text, $bug) = evaluate($query, $vk[0], $used);
	if ($verdict ne 'WONT_HANDLE' && scan_proves_nothing($used, $explain_text, $ann->{limit}, $ann->{offset})) {
		tally('skip_estimated_rows_le_limit');	# also for PASS / XPASS: "not used" was forced by the size
		return STATUS_WONT_HANDLE;
	}
	if ($verdict eq 'PASS') { tally('pass'); return STATUS_OK; }
	if ($verdict eq 'WONT_HANDLE') { tally('skip_not_asserted'); return STATUS_WONT_HANDLE; }

	if ($verdict eq 'FAIL' || $verdict eq 'XFAIL') {
		# The index may have been dropped/re-added by a concurrent ddl_churn
		# between our lookup and the EXPLAIN; only a stable index counts.
		my @again = GenTest::VectorQuery::vector_index_names($dbh, $schema, $ann->{table}, $ann->{column});
		unless (@again == 1 && $again[0] eq $vk[0]) { tally('skip_index_changed'); return STATUS_WONT_HANDLE; }
	}
	tally(lc($verdict));

	if ($verdict eq 'XFAIL' || $verdict eq 'XPASS') {
		my $ok = GenTest::VectorQuery::known_bug_outcome($bug, $verdict eq 'XPASS', "$text. Query: $ann->{sql}");
		return STATUS_OK if $ok;
		say("VectorHintHonoured: ".($verdict eq 'XFAIL' ? "known bug $bug reproduced" : "known bug $bug no longer reproduces")
			." and the strict switch is set. $text. Query: $ann->{sql}");
		return STATUS_ENVIRONMENT_FAILURE;
	}

	say("VectorHintHonoured: $text. Query: $ann->{sql}");
	say("EXPLAIN output:\n$explain_text");
	return STATUS_ENVIRONMENT_FAILURE;
}

1;
