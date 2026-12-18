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

# Invariant 1 (spec section 17): every committed base row has exactly one
# node, no label is duplicated. Compares the committed row count of
# $vq_table with vec_aux_verify of $vq_tn and dies with both if they differ.
# Orphan nodes (rolled back rows) are allowed, so nodes >= rows is accepted
# when $vq_allow_orphans is set; otherwise nodes must equal rows.
# $vq_inv_hide_rows = 1 prints no row count (kill tests, where how many
# rows committed before the kill depends on timing).
--let $vq_inv_rows = `SELECT COUNT(*) FROM $vq_table FORCE INDEX (PRIMARY)`
--disable_query_log
eval SET SESSION innodb_interpreter = 'vec_aux_verify $vq_tn';
--enable_query_log
--let $vq_inv_out = `SELECT @@session.innodb_interpreter_output`
--let $vq_inv_nodes = `SELECT CAST(SUBSTRING_INDEX(SUBSTRING_INDEX('$vq_inv_out', 'nodes=', -1), ' ', 1) AS UNSIGNED)`
--let $vq_inv_dups = `SELECT '$vq_inv_out' NOT LIKE '%dup_ids=0 %'`
--let $vq_inv_ok = `SELECT IF($vq_allow_orphans + 0, $vq_inv_nodes >= $vq_inv_rows, $vq_inv_nodes = $vq_inv_rows) AND NOT $vq_inv_dups`
if (!$vq_inv_ok)
{
  --echo committed rows: $vq_inv_rows
  --echo aux verify:     $vq_inv_out
  --die invariant broken: graph and table disagree
}
if ($vq_inv_hide_rows)
{
  --echo invariant_ok
}
if (!$vq_inv_hide_rows)
{
  --echo invariant_ok rows=$vq_inv_rows
}
