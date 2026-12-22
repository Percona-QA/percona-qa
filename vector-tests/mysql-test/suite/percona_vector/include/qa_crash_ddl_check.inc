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

# After a crash during DDL on $vq_table ($vq_tn): the table is intact (same
# checksum as $vq_checksum when that is set), no #sql or aux leftovers on disk
# or in the dictionary beyond what SHOW CREATE TABLE implies, and the
# DDL log is empty.
SHOW CREATE TABLE t1;
if ($vq_checksum)
{
  --let $vq_now_checksum = query_get_value(CHECKSUM TABLE t1, Checksum, 1)
  if ($vq_now_checksum != $vq_checksum)
  {
    --echo ERROR: table contents changed across the crash
  }
}
CHECK TABLE t1;
--source ../include/qa_aux.inc
--source ../include/qa_files.inc
--let $vq_db = `SELECT SUBSTRING_INDEX('$vq_tn', '/', 1)`
--let $vq_datadir = `SELECT @@datadir`
--replace_regex /#sql-[0-9a-z_-]+/#sql-<TMP>/
--list_files $vq_datadir/$vq_db #sql*
SELECT COUNT(*) AS sql_temp_tables FROM information_schema.innodb_tables WHERE name LIKE '%#sql%';
--disable_query_log
SET SESSION debug = '+d,skip_dd_table_access_check';
--enable_query_log
SELECT COUNT(*) AS innodb_ddl_log_entries FROM mysql.innodb_ddl_log;
--disable_query_log
SET SESSION debug = '-d,skip_dd_table_access_check';
--enable_query_log
