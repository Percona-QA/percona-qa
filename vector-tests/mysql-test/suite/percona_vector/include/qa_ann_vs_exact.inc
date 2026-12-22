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

# Compare the index path with the exact path for one query vector.
# Parameters: $vq_table, $vq_qv (a vector literal such as [3,0,0,0]),
#             $vq_k (LIMIT, default 1), $vq_key (vector key name, default vk).
# Prints the id sets of both paths (sorted by id) and whether top-1 agrees.
# With $vq_ave_by_distance = 1 (data with duplicate vectors, where ties make
# the ids arbitrary) the distances are compared and printed instead of ids.
if (!$vq_k)
{
  --let $vq_k = 1
}
if (!$vq_key)
{
  --let $vq_key = vk
}
--let $vq_ann_top1 = `SELECT id FROM $vq_table ORDER BY DISTANCE(v, STRING_TO_VECTOR('$vq_qv'), 'EUCLIDEAN') LIMIT 1`
--let $vq_exa_top1 = `SELECT id FROM $vq_table IGNORE INDEX ($vq_key) ORDER BY DISTANCE(v, STRING_TO_VECTOR('$vq_qv'), 'EUCLIDEAN') LIMIT 1`
--let $vq_ann_set = `SELECT GROUP_CONCAT(id ORDER BY id) FROM (SELECT id FROM $vq_table ORDER BY DISTANCE(v, STRING_TO_VECTOR('$vq_qv'), 'EUCLIDEAN') LIMIT $vq_k) d`
--let $vq_exa_set = `SELECT GROUP_CONCAT(id ORDER BY id) FROM (SELECT id FROM $vq_table IGNORE INDEX ($vq_key) ORDER BY DISTANCE(v, STRING_TO_VECTOR('$vq_qv'), 'EUCLIDEAN') LIMIT $vq_k) d`
--let $vq_top1_ok = 0
if ($vq_ann_top1 == $vq_exa_top1)
{
  --let $vq_top1_ok = 1
}
if ($vq_ave_by_distance)
{
  --let $vq_ann_set = `SELECT GROUP_CONCAT(ROUND(d, 4) ORDER BY d) FROM (SELECT DISTANCE(v, STRING_TO_VECTOR('$vq_qv'), 'EUCLIDEAN') AS d FROM $vq_table ORDER BY DISTANCE(v, STRING_TO_VECTOR('$vq_qv'), 'EUCLIDEAN') LIMIT $vq_k) x`
  --let $vq_exa_set = `SELECT GROUP_CONCAT(ROUND(d, 4) ORDER BY d) FROM (SELECT DISTANCE(v, STRING_TO_VECTOR('$vq_qv'), 'EUCLIDEAN') AS d FROM $vq_table IGNORE INDEX ($vq_key) ORDER BY DISTANCE(v, STRING_TO_VECTOR('$vq_qv'), 'EUCLIDEAN') LIMIT $vq_k) x`
  --let $vq_top1_ok = `SELECT SUBSTRING_INDEX('$vq_ann_set', ',', 1) = SUBSTRING_INDEX('$vq_exa_set', ',', 1)`
}
--echo ann_vs_exact q=$vq_qv k=$vq_k top1_match=$vq_top1_ok ann=[$vq_ann_set] exact=[$vq_exa_set]
--let $vq_k =
--let $vq_key =
