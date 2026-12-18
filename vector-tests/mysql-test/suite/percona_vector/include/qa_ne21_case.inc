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

# One NE-21 case. $vq_kind_n picks the table: 0 = plain (no aux, the
# control), 1 = FULLTEXT index ix, 2 = vector index ix; $vq_kind names it.
# Schema $vq_db. The drop fault: $vq_is_dd = 1 -> debug point
# fail_while_dropping_dd_object; $vq_is_dd = 0 -> the schema directory is
# read-only, so .ibd files cannot be unlinked. Runs $vq_stmt, then records
# what is left: SHOW CREATE TABLE, InnoDB's dictionary, the files, DROP
# DATABASE, and an INNODB_TABLES listing after a restart. A crash at any
# step is recorded and the server restarted. Lock waits are capped at a few
# seconds so a self-wait shows as ER_LOCK_WAIT_TIMEOUT quickly.
--echo
--echo # ---- $vq_kind table, fault $vq_fault, statement: $vq_stmt ----
eval CREATE DATABASE $vq_db;
eval USE $vq_db;
if ($vq_kind_n == 0)
{
  CREATE TABLE t1 (id INT PRIMARY KEY, c INT);
  INSERT INTO t1 VALUES (1, 1), (2, 2);
}
if ($vq_kind_n == 1)
{
  CREATE TABLE t1 (id INT PRIMARY KEY, d TEXT, FULLTEXT KEY ix (d));
  INSERT INTO t1 VALUES (1, 'alpha beta'), (2, 'gamma delta');
}
if ($vq_kind_n == 2)
{
  CREATE TABLE t1 (id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL,
                   VECTOR KEY ix (v) TYPE hnsw (M = 8));
  INSERT INTO t1 VALUES (1, STRING_TO_VECTOR('[1,0,0,0]')), (2, STRING_TO_VECTOR('[2,0,0,0]'));
}
--echo # Aux tables before the fault.
--let $vq_ne21_mask = /percona_vec_hnsw_[0-9a-f]+_[0-9a-f]+/percona_vec_hnsw_<AUX>/ /fts_[0-9a-f]+_[0-9a-f]+_index/fts_<TID>_<IID>_index/ /fts_[0-9a-f]+_/fts_<TID>_/ /#sql-ib[0-9]+-[0-9]+/#sql-ib<N>/ /#sql-[0-9a-f_]+/#sql-<N>/
--replace_regex $vq_ne21_mask
--sorted_result
eval SELECT name FROM information_schema.innodb_tables WHERE name LIKE '$vq_db/%';

if ($vq_is_dd)
{
  SET SESSION debug = '+d,fail_while_dropping_dd_object';
}
if (!$vq_is_dd)
{
  --exec chmod a-w $vq_datadir/$vq_db
}
SET SESSION innodb_lock_wait_timeout = 5;
SET SESSION lock_wait_timeout = 5;
--exec echo "wait" > $MYSQLTEST_VARDIR/tmp/mysqld.1.expect
--replace_regex $vq_ne21_mask
--error 0,ER_LOCK_WAIT_TIMEOUT,ER_LOCK_DEADLOCK,ER_INTERNAL_ERROR,ER_GET_ERRNO,ER_ERROR_ON_WRITE,ER_ERROR_ON_RENAME,ER_CANT_CREATE_TABLE,ER_CANT_CREATE_FILE,ER_TABLESPACE_EXISTS,ER_INDEX_CORRUPT,ER_BAD_TABLE_ERROR,CR_SERVER_LOST
eval $vq_stmt;
--let $vq_ne21_errno = $mysql_errno
--let $vq_ne21_errname = $mysql_errname
if ($vq_ne21_errno == 2013)
{
  --echo # outcome: SERVER CRASHED (see the error log); restarting
  --exec echo "restart" > $MYSQLTEST_VARDIR/tmp/mysqld.1.expect
  --source include/wait_until_connected_again.inc
}
if ($vq_ne21_errno != 2013)
{
  --echo # outcome: $vq_ne21_errname ($vq_ne21_errno)
  --remove_file $MYSQLTEST_VARDIR/tmp/mysqld.1.expect
  --replace_regex $vq_ne21_mask
  SHOW WARNINGS;
  if ($vq_is_dd)
  {
    SET SESSION debug = '-d,fail_while_dropping_dd_object';
  }
}
if (!$vq_is_dd)
{
  --exec chmod u+w $vq_datadir/$vq_db
}

--echo # What is left.
eval USE $vq_db;
--error 0,ER_NO_SUCH_TABLE,ER_LOCK_WAIT_TIMEOUT
SHOW CREATE TABLE t1;
--echo # got: $mysql_errname ($mysql_errno)
--replace_regex $vq_ne21_mask
--sorted_result
--error 0,ER_LOCK_WAIT_TIMEOUT
eval SELECT name FROM information_schema.innodb_tables WHERE name LIKE '$vq_db/%';
--replace_regex $vq_ne21_mask
--list_files $vq_datadir/$vq_db
--error 0,ER_NO_SUCH_TABLE,ER_LOCK_WAIT_TIMEOUT
SELECT COUNT(*) FROM t1;
--echo # got: $mysql_errname ($mysql_errno)
--echo # Listings (results hidden; an error here means a lock was left behind).
--disable_result_log
--error 0,ER_LOCK_WAIT_TIMEOUT
SELECT * FROM information_schema.innodb_tables;
--let $vq_ne21_l1 = $mysql_errname
--error 0,ER_LOCK_WAIT_TIMEOUT
SELECT * FROM information_schema.innodb_tablespaces;
--let $vq_ne21_l2 = $mysql_errname
--error 0,ER_LOCK_WAIT_TIMEOUT
eval SHOW TABLE STATUS FROM $vq_db;
--let $vq_ne21_l3 = $mysql_errname
--enable_result_log
--echo # INNODB_TABLES: [$vq_ne21_l1] INNODB_TABLESPACES: [$vq_ne21_l2] SHOW TABLE STATUS: [$vq_ne21_l3]

--echo # DROP DATABASE.
USE test;
--replace_regex $vq_ne21_mask
--error 0,ER_SCHEMA_DIR_UNKNOWN,ER_DB_DROP_RMDIR,ER_LOCK_WAIT_TIMEOUT,ER_INTERNAL_ERROR
eval DROP DATABASE $vq_db;
--echo # got: $mysql_errname ($mysql_errno)
--replace_regex $vq_ne21_mask
--sorted_result
--error 0,ER_LOCK_WAIT_TIMEOUT
eval SELECT name FROM information_schema.innodb_tables WHERE name LIKE '$vq_db/%';
--replace_regex $vq_ne21_mask
--error 0,1
--list_files $vq_datadir/$vq_db

--echo # Restart, then list INNODB_TABLES (NE-19 crashed here for vector).
--source include/restart_mysqld.inc
--exec echo "wait" > $MYSQLTEST_VARDIR/tmp/mysqld.1.expect
--replace_regex $vq_ne21_mask
--sorted_result
--error 0,CR_SERVER_LOST
eval SELECT name FROM information_schema.innodb_tables WHERE name LIKE '$vq_db/%';
--let $vq_ne21_errno = $mysql_errno
if ($vq_ne21_errno == 2013)
{
  --echo # outcome after restart: SERVER CRASHED listing INNODB_TABLES; restarting
  --exec echo "restart" > $MYSQLTEST_VARDIR/tmp/mysqld.1.expect
  --source include/wait_until_connected_again.inc
}
if ($vq_ne21_errno != 2013)
{
  --echo # outcome after restart: listing works
  --remove_file $MYSQLTEST_VARDIR/tmp/mysqld.1.expect
}
--disable_result_log
--error 0,CR_SERVER_LOST
SELECT * FROM information_schema.innodb_tables;
--enable_result_log
--echo # Files still on disk after the restart.
--replace_regex $vq_ne21_mask
--error 0,1
--list_files $vq_datadir/$vq_db
--echo # Clean up by hand so the next case starts fresh.
--error 0,1
--force-rmdir $vq_datadir/$vq_db
