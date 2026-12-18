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

# For qa_cr_22 and qa_repro_rename_crash: the aux state after a recovery,
# read with SQL only (LOAD_FILE; secure_file_priv is the vardir in MTR).
# Sets:
#   $vq_keys          vector keys in the dictionary (index names vk, vk2)
#   $vq_auxdd         aux tablespaces in the dictionary
#   $vq_auxpath       aux tablespaces whose file exists at the dictionary path
#   $vq_auxfiles      percona_vec_hnsw_*.ibd files in test/, db2/, db3/
#   $vq_missing_total "is missing!" + "not in a sub-directory named for the
#                     schema" lines in the error log so far
--let $vq_dd = `SELECT @@datadir`
--let $vq_keys = `SELECT COUNT(*) FROM information_schema.statistics WHERE table_schema IN ('test', 'db2', 'db3') AND index_name IN ('vk', 'vk2')`
--let $vq_auxdd = `SELECT COUNT(*) FROM information_schema.innodb_tables WHERE name LIKE '%/percona\_vec\_hnsw\_%'`
--let $vq_auxpath = `SELECT COUNT(*) FROM information_schema.innodb_tablespaces s JOIN information_schema.innodb_datafiles f ON f.space = s.space WHERE s.name LIKE '%/percona\_vec\_hnsw\_%' AND LOAD_FILE(CONCAT(@@datadir, SUBSTRING(f.path, 3))) IS NOT NULL`
--remove_files_wildcard $MYSQLTEST_VARDIR/tmp qa_cr22_files_*
--list_files_write_file $MYSQLTEST_VARDIR/tmp/qa_cr22_files_test.txt $vq_dd/test percona_vec_hnsw_*
--list_files_write_file $MYSQLTEST_VARDIR/tmp/qa_cr22_files_db2.txt $vq_dd/db2 percona_vec_hnsw_*
--let $vq_has_db3 = `SELECT COUNT(*) FROM information_schema.schemata WHERE schema_name = 'db3'`
if ($vq_has_db3)
{
  --list_files_write_file $MYSQLTEST_VARDIR/tmp/qa_cr22_files_db3.txt $vq_dd/db3 percona_vec_hnsw_*
}
--let $vq_auxfiles = `SELECT SUM(IFNULL((LENGTH(f) - LENGTH(REPLACE(f, '.ibd', ''))) DIV 4, 0)) FROM (SELECT LOAD_FILE('$MYSQLTEST_VARDIR/tmp/qa_cr22_files_test.txt') f UNION ALL SELECT LOAD_FILE('$MYSQLTEST_VARDIR/tmp/qa_cr22_files_db2.txt') UNION ALL SELECT LOAD_FILE('$MYSQLTEST_VARDIR/tmp/qa_cr22_files_db3.txt')) x`
--let $vq_missing_total = `SELECT IFNULL((LENGTH(f) - LENGTH(REPLACE(f, 'is missing!', ''))) DIV 11 + (LENGTH(f) - LENGTH(REPLACE(f, 'not in a sub-directory named for the schema', ''))) DIV 43, -1) FROM (SELECT LOAD_FILE('$MYSQLTEST_VARDIR/log/mysqld.1.err') f) x`
--remove_files_wildcard $MYSQLTEST_VARDIR/tmp qa_cr22_files_*
