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

# qa_repro_cosine_plan: print the plan of an ANN query on t1 with LIMIT 3
# ($vq_metric). If it is not vector_ann, also print the persisted and the
# EXPLAIN row counts (the optimizer takes the ordered vector path only if
# LIMIT < its table row count, see PS-11839).
# In: $vq_tag, $vq_metric.
--disable_query_log
--let $vq_p = query_get_value("EXPLAIN SELECT id FROM t1 ORDER BY DISTANCE(v, STRING_TO_VECTOR('[5,1,1,1]'), '$vq_metric') LIMIT 3", type, 1)
--let $vq_ok = `SELECT '$vq_p' = 'vector_ann'`
if ($vq_ok)
{
  --echo $vq_tag: $vq_metric LIMIT 3 plan=$vq_p
}
if (!$vq_ok)
{
  --let $vq_tr = `SELECT COALESCE((SELECT n_rows FROM mysql.innodb_table_stats WHERE database_name = 'test' AND table_name = 't1'), 'none')`
  --let $vq_r = query_get_value("EXPLAIN SELECT id FROM t1 IGNORE INDEX (vk) WHERE id > 0", rows, 1)
  --let $vq_p1 = query_get_value("EXPLAIN SELECT id FROM t1 ORDER BY DISTANCE(v, STRING_TO_VECTOR('[5,1,1,1]'), '$vq_metric') LIMIT 1", type, 1)
  --echo $vq_tag: $vq_metric LIMIT 3 plan=$vq_p (LIMIT 1 plan=$vq_p1, persisted n_rows=$vq_tr, optimizer row estimate=$vq_r)
}
