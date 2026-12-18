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

# One case of qa_repro_replace_ann (PS-11615).
# In:  $vq_case_name  label
#      $vq_create     CREATE TABLE t1 statement
#      $vq_stmt       the ALTER parked at alter_table_inplace_after_lock_downgrade
#      $vq_idx_after  1 if t1 has a vector index after the ALTER
# The ANN reader runs while the ALTER is parked between its lock downgrade
# and its commit. It must see the table as it was before the ALTER (old
# index, or exact scan when there was none) and return id 3.
--echo # ---- $vq_case_name ----
eval $vq_create;
--let $vq_table = t1
--let $vq_tn = test/t1
--let $vq_rows = 200
--source ../include/qa_fill.inc
UPDATE t1 SET v = STRING_TO_VECTOR('[1000,0,0,0]') WHERE id = 3;
ANALYZE TABLE t1;
--connect (con1, localhost, root,,)
SET DEBUG_SYNC = 'alter_table_inplace_after_lock_downgrade SIGNAL downgraded WAIT_FOR go';
--send_eval $vq_stmt
--connection default
SET DEBUG_SYNC = 'now WAIT_FOR downgraded TIMEOUT 60';
--echo # Mid-ALTER: the plan names the pre-ALTER index (or none). A capped
--echo # lock wait keeps the test from hanging if the reader blocks instead.
SET SESSION lock_wait_timeout = 10;
--error 0,ER_LOCK_WAIT_TIMEOUT
--replace_column 10 # 11 #
EXPLAIN SELECT id FROM t1 ORDER BY DISTANCE(v, STRING_TO_VECTOR('[1000,0,0,0]'), 'EUCLIDEAN') LIMIT 1;
--error 0,ER_LOCK_WAIT_TIMEOUT
SELECT id FROM t1 ORDER BY DISTANCE(v, STRING_TO_VECTOR('[1000,0,0,0]'), 'EUCLIDEAN') LIMIT 1;
--error 0,ER_LOCK_WAIT_TIMEOUT
SELECT id FROM t1 ORDER BY DISTANCE(v, STRING_TO_VECTOR('[100.2,0,0,0]'), 'EUCLIDEAN') LIMIT 3;
SET SESSION lock_wait_timeout = DEFAULT;
SET DEBUG_SYNC = 'now SIGNAL go';
--connection con1
--reap
SET DEBUG_SYNC = 'RESET';
--disconnect con1
--connection default
--echo # After the ALTER: the new definition, a clean graph.
SELECT index_name AS idx FROM information_schema.statistics
 WHERE table_schema = 'test' AND table_name = 't1' AND index_name <> 'PRIMARY';
SELECT id FROM t1 ORDER BY DISTANCE(v, STRING_TO_VECTOR('[1000,0,0,0]'), 'EUCLIDEAN') LIMIT 1;
if ($vq_idx_after)
{
  --source ../include/qa_invariant.inc
  --source ../include/qa_self_top1.inc
}
DROP TABLE t1;
