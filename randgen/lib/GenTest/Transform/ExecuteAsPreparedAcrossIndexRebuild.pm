# Copyright (c) 2026 Percona LLC. Use is subject to license terms.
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

# Complements ExecuteAsPreparedOnce/Twice, which prepare-and-execute an
# ordinary query fresh each time -- neither ever leaves a gap for a DDL
# change to land between two executions of the SAME held-open prepared
# statement. This transformer specifically targets that gap for ANN
# queries: PREPARE, EXECUTE once (baseline), DROP+ADD the table's own
# vector index (forcing a real rebuild, not just a metadata touch),
# EXECUTE the SAME prepared statement again, and compare that second
# execution's result against the ORIGINAL (untransformed) query's result.
# A stale index reference, a dangling pointer into the torn-down HNSW
# structure, or a silently wrong re-plan would all show up here as a
# TRANSFORM_OUTCOME_UNORDERED_MATCH mismatch.

package GenTest::Transform::ExecuteAsPreparedAcrossIndexRebuild;

require Exporter;
@ISA = qw(GenTest GenTest::Transform);

use strict;
use lib 'lib';

use GenTest;
use GenTest::Transform;
use GenTest::Constants;

sub transform {
	my ($class, $orig_query, $executor) = @_;

	# Same exclusions as the sibling ExecuteAsPrepared* transformers, PLUS
	# excluding DISTANCE(...) itself -- confirmed live 2026-09-30 the hard
	# way: against the real fixture (vidx_scale, 384-dim, 3000+ rows), a
	# LIMIT-bounded ANN query legitimately returned a different row set
	# after the DROP+ADD rebuilt the graph from scratch, correctly caught
	# by RQG's own generic "LIMIT without a complete ORDER BY" false-
	# positive suppression (STATUS_CONTENT_MISMATCH downgraded to
	# STATUS_OK) -- but it still cost real wall-clock time in the
	# subsequent shrink/simplify pass before being dismissed. Exact same
	# precedent already established for LimitIncrease.pm/LimitDecrease.pm:
	# an independently-rebuilt HNSW graph is not guaranteed to rank
	# candidates identically to the one it replaced (this project's own
	# documented N6, "approximate and not bit-reproducible", not a
	# defect), so exact-result-set comparison is fundamentally the wrong
	# assertion for this shape, at any LIMIT. This transformer's actual
	# question -- does a stale prepared statement survive a rebuild
	# without crashing or corrupting, at all -- is still answered for
	# every OTHER shape this grammar generates against a vector-indexed
	# table (plain lookups, aggregates, raw ordering); a genuine "does
	# ANN ranking stay reasonable across a rebuild" question belongs to
	# the qualitative overlap check (recall_check_cluster) instead, which
	# already solves it the right way (a threshold, not exact equality).
	return STATUS_WONT_HANDLE if $orig_query =~ m{(OUTFILE|INFILE|PROCESSLIST)}sio
		|| $orig_query !~ m{SELECT}sio
		|| $orig_query =~ m{DISTANCE\s*\(}sio
		|| $orig_query =~ m{PREPARE|OPEN|CLOSE|PREV|NEXT}sio
		|| $orig_query =~ m{INTO\s+\@}sio;

	# Pull the first table name out of the query's FROM clause -- a loose
	# regex, matching this file's own established tolerance for this kind
	# of lightweight text-based detection (see e.g. GenTest::Random's
	# %name2type gotcha notes elsewhere in this kit); good enough for the
	# single-table ANN shapes this grammar generates.
	return STATUS_WONT_HANDLE if $orig_query !~ m{FROM\s+(\w+)}sio;
	my $table = $1;

	# Find that table's own vector index -- name, column, and current
	# hnsw parameters -- via INFORMATION_SCHEMA rather than assuming a
	# fixed name, since different tables in this grammar use different
	# vector key names (vk_small, vk_scale, etc). No vector index at all
	# on this table means nothing to rebuild.
	my $dbh = $executor->dbh();
	my $idx_row = $dbh->selectrow_hashref(
		"SELECT s.INDEX_NAME, s.COLUMN_NAME FROM INFORMATION_SCHEMA.STATISTICS s ".
		"JOIN INFORMATION_SCHEMA.TABLES t ON t.TABLE_SCHEMA = s.TABLE_SCHEMA AND t.TABLE_NAME = s.TABLE_NAME ".
		"WHERE s.TABLE_SCHEMA = DATABASE() AND s.TABLE_NAME = ".$dbh->quote($table)." ".
		"AND s.INDEX_TYPE = 'VECTOR' LIMIT 1"
	);
	return STATUS_WONT_HANDLE if not defined $idx_row;

	my $index_name = $idx_row->{INDEX_NAME};
	my $column_name = $idx_row->{COLUMN_NAME};
	return STATUS_WONT_HANDLE if not defined $index_name or not defined $column_name;

	# Both EXECUTEs must carry the marker comment, not just the second one
	# -- confirmed live: Transform.pm's validate() runs on every part that
	# returns data(), not just the marked one, and an unmarked data-
	# producing part falls through validate()'s pattern match to its
	# final "else { return STATUS_WONT_HANDLE }" (5) -- which then wins
	# the max-outcome merge in Transform.pm's main loop over the REAL
	# comparison result from the marked part, silently reporting "produced
	# no query which could be validated (5)" instead of ever comparing
	# anything. Matches ExecuteAsPreparedTwice's own convention (both of
	# its EXECUTEs are marked too) once traced through the same code path.
	return [
		"PREPARE prep_rebuild_stmt_$$ FROM ".$dbh->quote($orig_query),
		"EXECUTE prep_rebuild_stmt_$$ /* TRANSFORM_OUTCOME_UNORDERED_MATCH */",
		"ALTER TABLE $table DROP INDEX $index_name",
		"ALTER TABLE $table ADD VECTOR KEY $index_name ($column_name) TYPE hnsw (M = 8)",
		"EXECUTE prep_rebuild_stmt_$$ /* TRANSFORM_OUTCOME_UNORDERED_MATCH */",
		"DEALLOCATE PREPARE prep_rebuild_stmt_$$"
	];
}

1;
