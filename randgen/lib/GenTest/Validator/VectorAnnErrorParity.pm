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

# Error parity between the vector-index access path and a plain scan.
#
# The same statement must give the same OUTCOME whichever access path answers it:
# if the scan raises an error, the ANN search must raise the same one, and a
# query the index answers must not be one the scan refuses. The bug class this
# targets is an error that only one path notices -- PS-11580: the HNSW access
# path swallowed a dimension mismatch that DISTANCE() raised correctly
# everywhere else, so ORDER BY DISTANCE(...) LIMIT n returned an EMPTY set where
# the scan raised ER_WRONG_ARGUMENTS. Result-comparing validators cannot see it
# (an empty set is a plausible answer for an approximate search) and an error
# mapping validator never sees the query that did NOT error.
#
# For every single-table ANN query (GenTest::VectorQuery::parse_ann) the query's
# scan twin (the same statement with the vector index ignored) is run on the
# WORKER's own connection, so session variables (sql_mode, optimizer_switch,
# ef_search) are the ones the original ran under, and its outcome is compared
# with the original's:
#   BOTH_OK   nothing to say (VectorAnnEquivalence compares the rows)
#   MATCH     both raised the same error
#   SKIP      a transient, DDL-churn or data-dependent error on either side
#             (see GenTest::VectorQuery::parity_skip_codes)
#   MISMATCH  one path succeeds where the other fails, or they fail differently
#             -> STATUS_CONTENT_MISMATCH
# The twin is a plain consistent read: it takes no locks, so it cannot deadlock
# with or roll back the worker's transaction.
#
# Cost control: a query that raised an error is ALWAYS checked (rare, cheap, the
# interesting case); a successful one only every VECTOR_PARITY_EVERY-th time
# (default 5). Skip a query with /* NoVectorParity */. Extra error numbers to
# ignore: VECTOR_PARITY_SKIP (comma separated).
#
# Progress is logged per worker (RQG workers do not run END blocks).

package GenTest::Validator::VectorAnnErrorParity;

require Exporter;
@ISA = qw(GenTest::Validator GenTest);

use strict;

use GenTest;
use GenTest::Constants;
use GenTest::Result;
use GenTest::Validator;
use GenTest::VectorQuery;

my ($seen_ok, $checked, $mismatches) = (0, 0, 0);
my (%outcome, %skipped);
my $last_progress = 0;
my %extra_skip = map { $_ => 1 } grep { /^\d+$/ } split(/\s*,\s*/, $ENV{VECTOR_PARITY_SKIP} || '');

sub progress {
	$last_progress = time;
	say("VectorAnnErrorParity progress (pid $$): checked=$checked mismatches=$mismatches"
		." outcomes{".join(', ', map { "$_=$outcome{$_}" } sort keys %outcome)."}"
		." skipped{".join(', ', map { "$_=$skipped{$_}" } sort keys %skipped)."}");
}
sub maybe_progress { progress() if time - $last_progress >= 60; }
sub skip { my $why = shift; $skipped{$why}++; return STATUS_WONT_HANDLE; }

# The two outcomes compared above come from separate reads, so concurrent DML can change what each one sees (a DELETE
# empties the filter and the scan stops raising a dimension error).  Run both again inside ONE snapshot, on a private
# connection carrying the worker's settings that affect the outcome.  Returns (query errno, twin errno), or () when
# that could not be set up.
sub confirm_in_snapshot {
	my ($executor, $query, $twin) = @_;
	my @vars = qw(sql_mode optimizer_switch innodb_hnsw_ef_search);
	my ($db, @values) = $executor->dbh()->selectrow_array("SELECT DATABASE(), " . join(', ', map { "\@\@SESSION.$_" } @vars));
	my $dbh = GenTest::VectorQuery::helper_dbh($executor->dsn(), 'parity');
	return () unless $dbh && defined $db;
	local $dbh->{PrintError} = 0;
	return () unless $dbh->do("USE `$db`");
	foreach my $i (0 .. $#vars) {
		my $v = $values[$i] =~ /^\d+$/ ? $values[$i] : $dbh->quote($values[$i]);
		return () unless $dbh->do("SET SESSION $vars[$i] = $v");
	}
	$dbh->do("SET SESSION lock_wait_timeout = 3");
	$dbh->do("SET SESSION TRANSACTION ISOLATION LEVEL REPEATABLE READ");
	return () unless $dbh->do("START TRANSACTION WITH CONSISTENT SNAPSHOT");
	my @err = map { my $rows = $dbh->selectall_arrayref($_); $dbh->err || ($rows ? 0 : -1) } ($query, $twin);
	$dbh->do("ROLLBACK");
	return @err;
}

sub validate {
	my ($validator, $executors, $results) = @_;

	my $executor = $executors->[0];
	my $result = $results->[0];
	my $query = $result->query();

	return STATUS_WONT_HANDLE if $query =~ m{/\*\s*NoVectorParity\s*\*/}io;
	my $ann = GenTest::VectorQuery::parse_ann($query);
	return STATUS_WONT_HANDLE unless $ann;
	return STATUS_WONT_HANDLE if @{$ann->{hints}};
	return skip('nondeterministic') if $ann->{sql} =~ /\@|\b(RAND|NOW|UUID|SYSDATE|CONNECTION_ID|LAST_INSERT_ID)\b/i;

	my $orig_err = $result->err() || 0;
	maybe_progress();
	if (!$orig_err) {
		$seen_ok++;
		my $every = $ENV{VECTOR_PARITY_EVERY} || 5;
		return skip('throttled') if $seen_ok % $every != 0;
	}

	my $dbh = $executor->dbh();
	return skip('no connection') unless $dbh;
	my @vk = GenTest::VectorQuery::vector_index_names($dbh, $ann->{schema}, $ann->{table}, $ann->{column});
	return skip('no unique vector index') unless @vk == 1;

	my $twin = GenTest::VectorQuery::twin_sql($ann, $vk[0]);
	my $twin_err;
	{
		local $dbh->{PrintError} = 0;
		local $dbh->{RaiseError} = 0;
		my $rows = $dbh->selectall_arrayref($twin);
		$twin_err = $dbh->err || ($rows ? 0 : -1);     # a fetch can fail and still hand back an (empty) array
	}

	my $class = GenTest::VectorQuery::classify_parity($orig_err, $twin_err, \%extra_skip);
	$checked++;
	$outcome{$class}++;
	progress() if $checked == 1 || $checked % 100 == 0;

	return STATUS_OK if $class eq 'BOTH_OK' || $class eq 'MATCH';
	return skip('transient/data-dependent error') if $class eq 'SKIP';

	# MISMATCH: re-check that the vector index is the same one (ddl_churn may have swapped it
	# between the original statement and the twin).
	my @again = GenTest::VectorQuery::vector_index_names($dbh, $ann->{schema}, $ann->{table}, $ann->{column});
	return skip('vector index changed') unless @again == 1 && $again[0] eq $vk[0];

	my ($again_err, $again_twin_err) = confirm_in_snapshot($executor, $query, $twin);
	return skip('could not confirm in a snapshot') unless defined $again_err;
	return skip('not reproduced in one snapshot')
		unless GenTest::VectorQuery::classify_parity($again_err, $again_twin_err, \%extra_skip) eq 'MISMATCH';

	$mismatches++;
	say("VectorAnnErrorParity: the ANN access path and its scan twin disagree on the outcome:");
	say("  ANN query: $ann->{sql}");
	say("    result: ".($orig_err ? "ERROR $orig_err (".($result->errstr() // '').")" : "OK (".scalar(@{$result->data() || []})." rows)"));
	say("  scan twin: $twin");
	say("    result: ".($twin_err ? "ERROR $twin_err" : "OK"));
	say("  both again in one snapshot: ANN ".($again_err ? "ERROR $again_err" : "OK").", scan ".($again_twin_err ? "ERROR $again_twin_err" : "OK"));
	return STATUS_CONTENT_MISMATCH;
}

1;
