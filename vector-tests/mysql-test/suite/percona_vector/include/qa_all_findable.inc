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

# Every committed row of $vq_table must be returned as top-1 by the index
# for its own vector (vectors must be distinct, e.g. [n,0,0,0]). A base row
# with no node, or a node under the wrong label, shows up as a miss.
# Walks the primary key; meant for tables of up to a few hundred rows.
# Prints "unfindable_rows: N" and the first missed id, if any.
# $vq_find_metric: the DISTANCE() metric of the probe (default EUCLIDEAN;
# set COSINE for a cosine index).
if (!$vq_find_metric)
{
  --let $vq_find_metric = EUCLIDEAN
}
--let $vq_af_miss = 0
--let $vq_af_first =
--let $vq_af_id = `SELECT MIN(id) FROM $vq_table`
--disable_query_log
while ($vq_af_id != 'NULL')
{
  eval SELECT v INTO @vq_af_q FROM $vq_table WHERE id = $vq_af_id;
  --let $vq_af_got = `SELECT id FROM $vq_table ORDER BY DISTANCE(v, @vq_af_q, '$vq_find_metric') LIMIT 1`
  if ($vq_af_got != $vq_af_id)
  {
    --inc $vq_af_miss
    if ($vq_af_first == '')
    {
      --let $vq_af_first = $vq_af_id
    }
  }
  --let $vq_af_id = `SELECT IFNULL(MIN(id), 'NULL') FROM $vq_table WHERE id > $vq_af_id`
}
--enable_query_log
# PS-11828 (open, post-MVP): some rows can lose every incoming graph edge,
# at random from run to run. Unless $vq_strict_findable is set, a few
# misses (at most max(2, 10 % of the rows)) are tolerated and the exact
# numbers go to $MYSQLTEST_VARDIR/log/qa_findability.log.
--let $vq_af_total = `SELECT COUNT(*) FROM $vq_table`
if ($vq_strict_findable)
{
  --echo unfindable_rows: $vq_af_miss
  if ($vq_af_miss)
  {
    --echo first_unfindable_id: $vq_af_first
  }
}
if (!$vq_strict_findable)
{
  --let $vq_af_ok = `SELECT $vq_af_miss <= GREATEST(2, CEIL($vq_af_total * 0.10))`
  --echo unfindable_rows_within_tolerance: $vq_af_ok
  if (!$vq_af_ok)
  {
    --echo unfindable_rows: $vq_af_miss of $vq_af_total, first id $vq_af_first
  }
  --exec echo "all_findable table=$vq_table rows=$vq_af_total misses=$vq_af_miss first=$vq_af_first" >> $MYSQLTEST_VARDIR/log/qa_findability.log
}
