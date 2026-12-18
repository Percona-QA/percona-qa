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

# Fill $vq_table (columns id, v) with $vq_rows rows of $vq_dim-dimension
# vectors [n, 0, ..., 0], ids from $vq_start (default 1). Points on a line
# keep exact-row probes free of ties, so top-1 results are deterministic.
if (!$vq_start)
{
  --let $vq_start = 1
}
if (!$vq_dim)
{
  --let $vq_dim = 4
}
--disable_query_log
SET SESSION cte_max_recursion_depth = 1000000;
eval INSERT INTO $vq_table (id, v)
  WITH RECURSIVE seq(n) AS
    (SELECT $vq_start UNION ALL SELECT n + 1 FROM seq WHERE n < $vq_start + $vq_rows - 1)
  SELECT n, STRING_TO_VECTOR(CONCAT('[', n, REPEAT(',0', $vq_dim - 1), ']')) FROM seq;
SET SESSION cte_max_recursion_depth = DEFAULT;
--enable_query_log
--let $vq_start =
