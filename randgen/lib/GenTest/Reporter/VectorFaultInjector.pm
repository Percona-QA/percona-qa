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

# Arms one of the HNSW vector index's DBUG_EXECUTE_IF fault keywords on a
# private connection while the grammar's worker threads keep running, then
# checks that the server and the table recovered. Needs a debug server.
#
# Why a reporter and not a grammar rule: the faulted statement fails with
# 1114 / 1041 / 1712 / 1030-style errors, which RQG's executor maps to failing
# run statuses (ER_RECORD_FILE_FULL and ER_OUT_OF_RESOURCES are environment
# failures). Here the fault is armed with SET SESSION debug on the reporter's
# own connection: only that connection's statements fail, workers never see
# the fault, and it disappears when the connection closes, so a dead reporter
# cannot leave a fault armed.
#
# Faults run against a private table in schema `vfi`, re-created from scratch
# for every injection. Schema `vfi` keeps its aux tables out of the
# 'test/percona_vec_hnsw_%' counts some grammar checks rely on. A fresh table
# also has an unopened graph runtime, which the load-time keywords
# (vec_runtime_open_fail, vec_graph_alloc_fail) need; the tests get that state
# by restarting mysqld.
#
# Left out on purpose:
#   - vec_aux_node_missing*, vec_aux_corrupt_level_len, vec_aux_entry_point_zero
#     only fire while an existing graph is loaded from disk. Without a restart
#     or dictionary eviction they are unreachable mid-run.
#   - vec_aux_drop_force_error / vec_aux_dd_drop_force_error leave an orphaned
#     aux table "that may require manual cleanup", which would skew later aux
#     counts for the rest of the run.
#   - builder_add_row_trigger_error and builder_insert_direct_trigger_error are
#     not reached by any ALTER on a small table with a primary key (tried ADD
#     INDEX, ADD COLUMN, FORCE on ~200 rows). Their test uses a key-less table
#     of ~11000 rows, which a vector table cannot be (it needs a BIGINT PK).
#
# One injection per periodic tick, round-robin from a random start. Every
# injection logs one line, so a run shows what fired and what happened. A hook
# that was not reached says so; ddl_read_failure is the one that sometimes is
# (about 1 in 6), because which read path the ALTER takes varies.

package GenTest::Reporter::VectorFaultInjector;

require Exporter;
@ISA = qw(GenTest::Reporter);

use strict;
use DBI;
use GenTest;
use GenTest::Constants;
use GenTest::Reporter;

my $INSERT  = "INSERT INTO vfi.victim (k, v) VALUES (7, STRING_TO_VECTOR('[0.25,0.5,0.75,1.0]'))";
my $ADD_VEC = "ALTER TABLE vfi.victim ADD VECTOR KEY vk (v) TYPE hnsw (M = 4)";
my $REBUILD = "ALTER TABLE vfi.victim ADD COLUMN c2 INT DEFAULT 20, ALGORITHM=INPLACE";
my $SHARED  = "INSERT INTO test.vidx_small (id, label, v) VALUES (%d, 'vfi_probe', STRING_TO_VECTOR('[0.1,0.2,0.3,0.4]'))";

# setup: idx0 = indexed and empty (graph runtime unopened), idx = indexed with
# 200 rows (fewer and ddl_read_failure's read path is sometimes skipped),
# noidx = a VECTOR column with 200 rows and no index yet.
my @FAULTS = (
	{ kw => 'vec_aux_insert_transient_fail',    setup => 'idx',   op => $INSERT  },
	{ kw => 'vec_aux_open_fail',                setup => 'idx',   op => $INSERT  },
	{ kw => 'vec_runtime_open_fail',            setup => 'idx0',    op => $INSERT  },
	{ kw => 'vec_graph_alloc_fail',             setup => 'idx0',    op => $INSERT  },
	{ kw => 'vec_prepare_fail_after_aux_create',setup => 'noidx', op => $ADD_VEC },
	{ kw => 'vec_build_start_key_not_found',    setup => 'noidx', op => $ADD_VEC },
	{ kw => 'ddl_read_failure',                 setup => 'idx',   op => $REBUILD },
	{ kw => 'vec_aux_insert_transient_fail',    shared => 1,        op => $SHARED  },
);

my $tick;

sub monitor {
	my $reporter = shift;
	my $dsn = $reporter->dsn();
	$tick = int(rand(scalar @FAULTS)) if not defined $tick;
	my $fault = $FAULTS[ $tick++ % scalar @FAULTS ];

	my $status = eval { inject($dsn, $fault) };
	if ($@) {
		# A bug in this reporter must not fail the run being tested.
		say("VectorFaultInjector: internal error, skipping: $@");
		return STATUS_OK;
	}
	return $status;
}

sub inject {
	my ($dsn, $f) = @_;
	my $kw = $f->{kw};
	my $label = $kw . ($f->{shared} ? '@shared' : '');
	my %o;

	my $admin = connect_to($dsn) or return STATUS_OK;
	if ($f->{shared}) {
		my ($n) = $admin->selectrow_array("SELECT COUNT(*) FROM information_schema.tables WHERE table_schema = 'test' AND table_name = 'vidx_small'");
		return STATUS_OK if not $n;
	} else {
		setup_victim($admin, $f->{setup}) or return STATUS_OK;
	}
	$admin->disconnect();

	my $op = $f->{op};
	$op = sprintf($op, 2_000_000_000 + int(rand(1_000_000))) if $f->{shared};

	my $faulted = connect_to($dsn) or return STATUS_OK;
	$faulted->do("SET SESSION debug = '+d,$kw'");
	$o{fault_errno} = run($faulted, $op);
	$faulted->do("SET SESSION debug = '-d,$kw'");
	$faulted->disconnect();

	if ($o{fault_errno} == 2006 || $o{fault_errno} == 2013) {
		say("VectorFaultInjector: $label lost the connection during the faulted statement -- server appears to have crashed.");
		return STATUS_SERVER_CRASHED;
	}

	my $check = connect_to($dsn);
	if (not defined $check) {
		say("VectorFaultInjector: $label left the server unreachable.");
		return STATUS_SERVER_CRASHED;
	}

	$o{needed} = 0;
	$o{shared} = $f->{shared} ? 1 : 0;
	if ($f->{shared}) {
		$check->do("DELETE FROM test.vidx_small WHERE label = 'vfi_probe'") if $o{fault_errno} == 0;
		$o{ann_errno} = run($check, "SELECT id FROM test.vidx_small ORDER BY DISTANCE(v, STRING_TO_VECTOR('[1,0,0,0]'), 'EUCLIDEAN') LIMIT 1");
		verify_graph($check, \%o, 'test/vidx_small');
	} else {
		retry_ladder($check, \%o, $f) if $o{fault_errno} != 0;
		observe_victim($check, \%o);
	}
	$check->disconnect();

	my $why = verdict($kw, \%o);
	my $line = sprintf("VectorFaultInjector: %s -> %s, retry level %s, check=%s, nodes=%s rows=%s dup_ids=%s dup_base_pks=%s aux_delta=%s",
		$label,
		($o{fault_errno} ? "errno $o{fault_errno}" : "fault NOT reached (statement succeeded)"),
		$o{needed}, $o{check} // '-', $o{nodes} // '-', $o{rows} // '-', $o{dup_ids} // '-', $o{dup_base_pks} // '-', $o{aux_delta} // '-');
	$line .= ", ann_errno=$o{ann_errno}" if $f->{shared};
	if (defined $why) {
		say("$line -- FAILED: $why");
		return STATUS_DATABASE_CORRUPTION;
	}
	say($line);
	return STATUS_OK;
}

# What counts as a failure. The default is strict: after the fault is disarmed
# the table must be fully usable again with no repair, and the graph must agree
# with the rows. $o carries:
#   fault_errno  errno of the faulted statement (0 = the hook was not reached)
#   needed       0 plain retry worked, 1 needed FLUSH TABLES, 2 needed an index
#                rebuild, 3 nothing recovered it
#   check        last line of CHECK TABLE
#   nodes, rows  graph nodes per vec_aux_verify, and COUNT(*) of the table
#   dup_ids      graph nodes sharing an id; ids are never reused, so always a bug
#   dup_base_pks nodes pointing at the same base row; UPDATE legitimately leaves
#                stale ones, so this only means something on the private table
#   shared       1 when the fault ran against test.vidx_small with workers active
#   aux_delta    aux tables of the victim minus its vector indexes (0 = no leak)
#   ann_errno    shared mode only: errno of an ANN query after the fault
# TODO(human): decide the verdict for each keyword. Which outcomes are
# acceptable per fault (a "transient" fault that needs a rebuild is a bug; a
# load-time fault that needs FLUSH TABLES may be by design), and whether node
# counts must match exactly after a failed insert. Return a reason string to
# fail the run, or undef to pass.
sub verdict {
	my ($kw, $o) = @_;
	return "needed recovery level $o->{needed} to use the table again" if $o->{needed};
	return "CHECK TABLE reported: $o->{check}" if defined $o->{check} && $o->{check} ne 'OK';
	return "graph has $o->{nodes} nodes for $o->{rows} rows" if defined $o->{nodes} && defined $o->{rows} && $o->{nodes} != $o->{rows};
	return "graph has $o->{dup_ids} duplicate node ids" if $o->{dup_ids};
	return "graph has $o->{dup_base_pks} nodes sharing a base row" if $o->{dup_base_pks} && !$o->{shared};
	return "$o->{aux_delta} aux table(s) leaked or missing" if $o->{aux_delta};
	return "ANN query failed afterwards with errno $o->{ann_errno}" if $o->{ann_errno};
	return undef;
}

sub connect_to {
	my $dsn = shift;
	my $dbh = DBI->connect($dsn, undef, undef, { PrintError => 0, RaiseError => 0, mysql_auto_reconnect => 0 });
	return $dbh;
}

# errno of the statement, 0 on success.
sub run {
	my ($dbh, $sql) = @_;
	my $rc = $dbh->do($sql);
	return defined $rc ? 0 : ($dbh->err || -1);
}

sub setup_victim {
	my ($dbh, $kind) = @_;
	my $key = ($kind eq 'noidx') ? '' : ', VECTOR KEY vk (v) TYPE hnsw (M = 4)';
	$dbh->do("CREATE DATABASE IF NOT EXISTS vfi");
	$dbh->do("DROP TABLE IF EXISTS vfi.victim");
	$dbh->do("CREATE TABLE vfi.victim (id BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT, k INT NOT NULL DEFAULT 0, v VECTOR(4) NOT NULL$key) ENGINE=InnoDB");
	return 0 if $dbh->err;
	return 1 if $kind eq 'idx0';
	my @rows = map { "(" . ($_ % 9) . ", STRING_TO_VECTOR('[" . join(',', map { sprintf("%.3f", rand()) } 1..4) . "]'))" } 1..200;
	$dbh->do("INSERT INTO vfi.victim (k, v) VALUES " . join(',', @rows));
	return $dbh->err ? 0 : 1;
}

# Escalating repair, so the line tells us how much it took to get the table
# usable again: retry, then FLUSH TABLES, then rebuild the vector index.
sub retry_ladder {
	my ($dbh, $o, $f) = @_;
	return if run($dbh, $f->{op}) == 0;
	$o->{needed} = 1;
	$dbh->do("FLUSH TABLES vfi.victim");
	return if run($dbh, $f->{op}) == 0;
	$o->{needed} = 2;
	if ($f->{setup} ne 'noidx') {
		$dbh->do("ALTER TABLE vfi.victim DROP KEY vk");
		$dbh->do("ALTER TABLE vfi.victim ADD VECTOR KEY vk (v) TYPE hnsw (M = 4)");
		return if run($dbh, $f->{op}) == 0 && $o->{needed} == 2;
	}
	$o->{needed} = 3;
}

sub observe_victim {
	my ($dbh, $o) = @_;
	($o->{rows}) = $dbh->selectrow_array("SELECT COUNT(*) FROM vfi.victim");
	my $c = $dbh->selectall_arrayref("CHECK TABLE vfi.victim");
	$o->{check} = $c && @$c ? $c->[-1][3] : 'no result';
	verify_graph($dbh, $o, 'vfi/victim');
	($o->{aux_delta}) = $dbh->selectrow_array(
		"SELECT (SELECT COUNT(*) FROM information_schema.innodb_tables a, information_schema.innodb_tables t " .
		"         WHERE t.name = 'vfi/victim' AND LOCATE(CONCAT('vfi/percona_vec_hnsw_', LPAD(LOWER(HEX(t.table_id)), 16, '0'), '_'), a.name) = 1) " .
		"     - (SELECT COUNT(*) FROM information_schema.statistics WHERE table_schema = 'vfi' AND table_name = 'victim' AND index_type = 'VECTOR')");
}

# vec_aux_verify is a debug-build InnoDB interpreter command; it reports the
# graph's node count and duplicate ids/base PKs for one table.
sub verify_graph {
	my ($dbh, $o, $table) = @_;
	$dbh->do("SET SESSION innodb_interpreter = 'vec_aux_verify $table'");
	return if $dbh->err;
	my ($out) = $dbh->selectrow_array("SELECT \@\@session.innodb_interpreter_output");
	if (defined $out && $out =~ /nodes=(\d+)\s+distinct_ids=\d+\s+distinct_base_pks=\d+\s+dup_ids=(\d+)\s+dup_base_pks=(\d+)/) {
		$o->{nodes}        = $1;
		$o->{dup_ids}      = $2;
		$o->{dup_base_pks} = $3;
	}
}

sub type {
	return REPORTER_TYPE_PERIODIC;
}

1;
