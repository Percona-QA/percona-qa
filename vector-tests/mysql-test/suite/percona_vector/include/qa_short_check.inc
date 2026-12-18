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

# qa_repro_short_uncommitted: ANN on t1 for [500.5,0,0,0] with LIMIT
# $vq_lim (FORCE INDEX), compared with the exact path in the same
# connection by distances (the cluster rows are identical floats). Prints "$vq_label: rows returned N, same as exact 0|1".
--disable_query_log
--let $vq_ann = (SELECT DISTANCE(v, STRING_TO_VECTOR('[500.5,0,0,0]'), 'EUCLIDEAN') AS dd FROM t1 FORCE INDEX (vk) ORDER BY DISTANCE(v, STRING_TO_VECTOR('[500.5,0,0,0]'), 'EUCLIDEAN') LIMIT $vq_lim) d
--let $vq_n = `SELECT COUNT(*) FROM $vq_ann`
--let $vq_a = `SELECT GROUP_CONCAT(ROUND(dd, 5) ORDER BY dd) FROM $vq_ann`
--let $vq_e = `SELECT GROUP_CONCAT(ROUND(dd, 5) ORDER BY dd) FROM (SELECT DISTANCE(v, STRING_TO_VECTOR('[500.5,0,0,0]'), 'EUCLIDEAN') AS dd FROM t1 IGNORE INDEX (vk) ORDER BY DISTANCE(v, STRING_TO_VECTOR('[500.5,0,0,0]'), 'EUCLIDEAN') LIMIT $vq_lim) d`
--let $vq_same = `SELECT '$vq_a' = '$vq_e'`
--echo $vq_label: rows returned $vq_n, same as exact $vq_same
--exec echo "qa_repro_short_uncommitted [$vq_label] ann=$vq_a exact=$vq_e" >> $MYSQLTEST_VARDIR/log/qa_findability.log
