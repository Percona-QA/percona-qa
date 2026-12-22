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

# Skip the transaction the replica's applier stopped on, then restart
# replication. Run on the replica connection, after the applier error.
# With GTIDs the failed transaction is the first one received but not
# executed; an empty transaction with its GTID is committed so that the
# receiver (auto-position) does not fetch it again. Without GTIDs
# sql_replica_skip_counter is used.
--source include/rpl/stop_receiver.inc
--disable_query_log
--let $vq_use_gtid = `SELECT @@global.gtid_mode IN ('ON', 'ON_PERMISSIVE')`
if ($vq_use_gtid)
{
  --let $vq_rs = query_get_value(SHOW REPLICA STATUS, Retrieved_Gtid_Set, 1)
  --let $vq_skip = `SELECT REPLACE(GTID_SUBTRACT('$vq_rs', @@global.gtid_executed), '\n', '')`
  --let $vq_first = `SELECT CONCAT(SUBSTRING_INDEX('$vq_skip', ':', 1), ':', SUBSTRING_INDEX(SUBSTRING_INDEX(SUBSTRING_INDEX('$vq_skip', ':', -1), '-', 1), ',', 1))`
  eval SET GTID_NEXT = '$vq_first';
  BEGIN;
  COMMIT;
  SET GTID_NEXT = 'AUTOMATIC';
}
if (!$vq_use_gtid)
{
  SET GLOBAL sql_replica_skip_counter = 1;
}
--enable_query_log
--echo # The failed transaction is skipped.
--source include/rpl/start_replica.inc
--let $vq_failed_gtid =
