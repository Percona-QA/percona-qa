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

# qa_ps11618: recall@10 of the cosine index on t1 (20 query vectors, index
# with FORCE INDEX vs exact), and the order of 50 rows read through the
# index for 5 of them (procedure vq_cos_ascending). Exact numbers go to
# var/log/qa_findability.log.
--disable_query_log
--let $vq_j = 1
--let $vq_ov = 0
--let $vq_bad = 0
--let $vq_rows_ok = 1
while ($vq_j <= 20)
{
  eval SET @q = STRING_TO_VECTOR(CONCAT('[', SIN($vq_j * 3.7), ',', COS($vq_j * 1.9), ',', SIN($vq_j * 0.6 + 1), ',', COS($vq_j * 2.3), ',', SIN($vq_j * 1.4 + 2), ',', COS($vq_j * 0.8 + 3), ',', SIN($vq_j * 2.9), ',', COS($vq_j * 1.2 + 1), ']'));
  --let $vq_o = `SELECT COUNT(*) FROM (SELECT id FROM t1 FORCE INDEX (vk) ORDER BY DISTANCE(v, @q, 'COSINE') LIMIT 10) a JOIN (SELECT id FROM t1 IGNORE INDEX (vk) ORDER BY DISTANCE(v, @q, 'COSINE') LIMIT 10) e USING (id)`
  --let $vq_ov = `SELECT $vq_ov + $vq_o`
  if ($vq_j <= 5)
  {
    CALL vq_cos_ascending(50, @n, @bad);
    --let $vq_bad = `SELECT $vq_bad + @bad`
    --let $vq_rows_ok = `SELECT $vq_rows_ok AND @n = 50`
  }
  --inc $vq_j
}
--let $vq_ok = `SELECT $vq_ov >= 190`
--echo recall@10 over 20 queries >= 95%: $vq_ok
--echo 50 rows through the index, 5 queries: all returned $vq_rows_ok, order violations $vq_bad
--exec echo "qa_ps11618 recall overlap=$vq_ov/200" >> $MYSQLTEST_VARDIR/log/qa_findability.log
