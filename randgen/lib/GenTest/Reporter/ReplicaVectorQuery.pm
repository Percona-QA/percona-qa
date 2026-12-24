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

# Closes a real gap in the existing --rpl_mode replication-testing recipe
# (see conf/vector_index_hnsw/README.md's "Running it -- replication
# testing" section): runall-new.pl only ever sends generated queries to
# the SOURCE server -- the replica is purely a target for the end-of-run
# mysqldump comparison. That means an ANN query racing a concurrent DDL
# statement on the replica -- exactly the shape that crashes the server
# via PS-11615 (storage/innobase/vec/vec0aux.cc:211's "exactly one vector
# index per table" debug assertion) -- can never be exercised by that
# recipe at all, no matter how long or how many threads a run uses. Found
# and confirmed this gap, then both bugs (PS-11615's crash and PS-11614's
# over-locking-stalls-the-applier consequence), entirely by hand-built
# two-server setups outside RQG. This reporter is that manual technique
# folded into the harness itself, so a run using --rpl_mode now actually
# covers the scenario that originally found both issues.
#
# Base dimension/column discovery is dynamic (INFORMATION_SCHEMA.STATISTICS
# INDEX_TYPE = 'VECTOR'), not hardcoded to this grammar's own table names,
# so this works for any grammar/table shape that happens to run under
# --rpl_mode, not just vector_index_hnsw.yy.

package GenTest::Reporter::ReplicaVectorQuery;

require Exporter;
@ISA = qw(GenTest::Reporter);

use strict;
use DBI;
use GenTest;
use GenTest::Constants;
use GenTest::Reporter;
use GenTest::VectorQuery;

my %not_indexed_reported;    # "schema.table" already reported as answered by a scan

sub monitor {
	my $reporter = shift;

	my $replica_host = $reporter->serverInfo('replica_host');
	my $replica_port = $reporter->serverInfo('replica_port');
	# No replica (not an --rpl_mode run, or SHOW REPLICAS/SHOW SLAVE HOSTS
	# returned nothing -- e.g. this reporter instance is attached to the
	# replica itself, which has no replica of its own) -- nothing to do.
	return STATUS_OK if not defined $replica_host or not defined $replica_port
		or $replica_host eq '' or $replica_port eq '';

	my $replica_dsn = "dbi:mysql:host=$replica_host:port=$replica_port:user=root";
	my $replica_dbh = DBI->connect($replica_dsn, undef, undef, { PrintError => 0, RaiseError => 0 });
	if (not defined $replica_dbh) {
		# The one case this reporter exists to catch: the replica died
		# (e.g. PS-11615's assertion) and a fresh connection attempt can't
		# even reach it. An ordinary "still starting up"/transient failure
		# would self-resolve on the next periodic tick, so a single failed
		# connect here is reported but not fatal on its own -- only treated
		# as a genuine crash once ErrorLog/Backtrace's own crash detection
		# (watching the server process itself) corroborates it.
		say("ReplicaVectorQuery: cannot connect to replica at $replica_dsn (".($DBI::errstr || 'unknown error').").");
		return STATUS_OK;
	}

	my $vec_columns = $replica_dbh->selectall_arrayref("
		SELECT DISTINCT s.TABLE_SCHEMA, s.TABLE_NAME, s.COLUMN_NAME
		FROM INFORMATION_SCHEMA.STATISTICS s
		WHERE s.INDEX_TYPE = 'VECTOR'
	");

	if (not defined $vec_columns) {
		# Query itself failed -- if the connection is still alive this is
		# just "no permission"/transient, not a crash signal.
		return STATUS_OK if $replica_dbh->ping;
		say("ReplicaVectorQuery: lost the replica connection querying INFORMATION_SCHEMA.STATISTICS (".($DBI::errstr || 'unknown error').").");
		return STATUS_SERVER_CRASHED;
	}

	foreach my $row (@$vec_columns) {
		my ($schema, $table, $column) = @$row;
		my $qschema = $replica_dbh->quote_identifier($schema);
		my $qtable = $replica_dbh->quote_identifier($table);
		my $qcolumn = $replica_dbh->quote_identifier($column);

		# Read one real row's value into a session variable rather than
		# comparing the column to itself: add_vector_keys() (the ANN
		# routing gate) requires one CONSTANT side, and a column compared
		# to itself has neither -- it would just silently fall back to a
		# full scan and never exercise the code path this reporter is
		# here to probe. A session variable, like an ordinary literal, is
		# resolved once and counts as constant.
		$replica_dbh->do("SELECT $qcolumn INTO \@replica_vector_probe FROM $qschema.$qtable LIMIT 1");
		next if $replica_dbh->err; # e.g. empty table -- nothing to probe yet

		# A query in another metric than the index's own is answered by a scan.
		my (undef, $create) = $replica_dbh->selectrow_array("SHOW CREATE TABLE $qschema.$qtable");
		my $metric = GenTest::VectorQuery::parse_metric($create);
		next unless defined $metric;
		my $probe = "SELECT 1 FROM $qschema.$qtable ORDER BY DISTANCE($qcolumn, \@replica_vector_probe, '$metric') LIMIT 1";
		my $indexed = GenTest::VectorQuery::uses_vector_index($replica_dbh, $probe);
		if (defined $indexed && !$indexed && !$not_indexed_reported{"$schema.$table"}++) {
			say("ReplicaVectorQuery: the probe on $schema.$table does not use the vector index (too few rows, or stale statistics), so it is not ANN traffic.");
		}

		$replica_dbh->do($probe);
		if ($replica_dbh->err) {
			my $err = $replica_dbh->errstr;
			if (not $replica_dbh->ping) {
				say("ReplicaVectorQuery: ANN query against replica's $schema.$table lost the connection ($err) -- replica appears to have crashed.");
				return STATUS_SERVER_CRASHED;
			}
			# Connection is still alive -- an ordinary SQL error (e.g. the
			# index was mid-DDL at that exact instant) is not itself a bug
			# and is expected background noise under concurrent DDL churn.
		}
	}

	$replica_dbh->disconnect();
	return STATUS_OK;
}

sub type {
	return REPORTER_TYPE_PERIODIC;
}

1;
