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

# Probe about 10 rows of $vq_table (ids 1..$vq_rows, filled by
# qa_fill.inc): each row's own vector must return that row as top-1
# through the index. Ids that were deleted are skipped. Prints the miss
# count; expected 0.
# $vq_find_metric: the DISTANCE() metric of the probe (default EUCLIDEAN;
# set COSINE for a cosine index).
if (!$vq_find_metric)
{
  --let $vq_find_metric = EUCLIDEAN
}
--let $vq_i = 1
--let $vq_miss = 0
--let $vq_step = `SELECT GREATEST(1, FLOOR($vq_rows / 10))`
--disable_query_log
while ($vq_i <= $vq_rows)
{
  --let $vq_has = `SELECT COUNT(*) FROM $vq_table WHERE id = $vq_i`
  if ($vq_has)
  {
    eval SELECT v INTO @vq_q FROM $vq_table WHERE id = $vq_i;
    --let $vq_got = `SELECT id FROM $vq_table ORDER BY DISTANCE(v, @vq_q, '$vq_find_metric') LIMIT 1`
    if ($vq_got != $vq_i)
    {
      --inc $vq_miss
    }
  }
  --let $vq_i = `SELECT $vq_i + $vq_step`
}
--enable_query_log
# See qa_all_findable.inc (PS-11828): tolerated unless $vq_strict_findable.
if ($vq_strict_findable)
{
  --echo self_top1_misses: $vq_miss
}
if (!$vq_strict_findable)
{
  --let $vq_st_ok = `SELECT $vq_miss <= 2`
  --echo self_top1_within_tolerance: $vq_st_ok
  if (!$vq_st_ok)
  {
    --echo self_top1_misses: $vq_miss
  }
  --exec echo "self_top1 table=$vq_table misses=$vq_miss" >> $MYSQLTEST_VARDIR/log/qa_findability.log
}
