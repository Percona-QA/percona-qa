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

# One ALTER of qa_ps11617 on test/t1 (query log off).
# In: $vq_label, $vq_alter (statement), $vq_err (expected errors, default 0),
#     $vq_euclid (1: also run the self top-1 check).
# Prints one line: whether the index was rebuilt (INNODB_INDEXES.INDEX_ID
# changed), the parameters SHOW CREATE TABLE shows, and the runtime's M and
# ef_construction; then the graph invariant.
if (!$vq_err)
{
  --let $vq_err = 0
}
--let $vq_iid = SELECT i.INDEX_ID FROM information_schema.INNODB_INDEXES i JOIN information_schema.INNODB_TABLES t USING (TABLE_ID) WHERE t.NAME = 'test/t1' AND i.NAME = 'vk'
--let $vq_before = `$vq_iid`
--error $vq_err
eval $vq_alter;
--let $vq_got = $mysql_errname
--let $vq_after = `$vq_iid`
--let $vq_rebuilt = `SELECT '$vq_before' <> '$vq_after'`
--let $vq_ddl = query_get_value(SHOW CREATE TABLE t1, Create Table, 1)
--let $vq_params = `SELECT SUBSTRING_INDEX(SUBSTRING_INDEX('$vq_ddl', 'USING ', -1), ')', 1)`
SET SESSION innodb_interpreter = 'vec_runtime_info test/t1';
--let $vq_rt = `SELECT REGEXP_REPLACE(@@session.innodb_interpreter_output, ' loaded=[01]', '')`
if ($vq_got)
{
  --echo $vq_label: error=$vq_got rebuilt=$vq_rebuilt params=$vq_params) runtime: $vq_rt
}
if (!$vq_got)
{
  --echo $vq_label: rebuilt=$vq_rebuilt params=$vq_params) runtime: $vq_rt
}
--let $vq_allow_orphans = 1
--source ../include/qa_invariant.inc
if ($vq_euclid)
{
  --source ../include/qa_self_top1.inc
}
--let $vq_err =
--let $vq_euclid =
# qa_invariant.inc and qa_self_top1.inc turn the query log back on.
--disable_query_log
