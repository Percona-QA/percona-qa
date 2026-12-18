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

# No aux table in InnoDB's dictionary or on disk for schema test, no #sql
# files, and the DDL log is empty. Use when no vector table should exist.
SELECT COUNT(*) AS aux_in_dictionary FROM information_schema.innodb_tables
 WHERE name LIKE 'test/percona\\_vec\\_hnsw\\_%';
--let $vq_datadir = `SELECT @@datadir`
--list_files $vq_datadir/test percona_vec_*
--replace_regex /#sql-[0-9a-z_-]+/#sql-<TMP>/
--list_files $vq_datadir/test #sql*
--disable_query_log
SET SESSION debug = '+d,skip_dd_table_access_check';
--enable_query_log
SELECT COUNT(*) AS innodb_ddl_log_entries FROM mysql.innodb_ddl_log;
--disable_query_log
SET SESSION debug = '-d,skip_dd_table_access_check';
--enable_query_log
