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

# Label -> base_pk pairs of $vq_tn, compared with the previous call instead
# of printed. Use it where labels come from a parallel build (the first ADD
# VECTOR INDEX scans on several threads, so which row gets which label
# differs from run to run): the pairs cannot be recorded, but whether a
# later rebuild kept them can. Prints the count line and, from the second
# call on, "label_pk_pairs_unchanged: 1|0". Reset with
#   --let $vq_dump_prev =
# before the first call. Debug builds only.
--disable_query_log
eval SET SESSION innodb_interpreter = 'vec_aux_dump $vq_tn';
--let $vq_dump_sum = `SELECT SHA2(REGEXP_REPLACE(REGEXP_REPLACE(@@session.innodb_interpreter_output, 'level=[0-9]+ |nb=[0-9,]*', ''), 'id=0 base_pk=[0-9]+', ''), 256)`
--let $vq_dump_head = `SELECT SUBSTRING_INDEX(@@session.innodb_interpreter_output, '\\n', 1)`
--enable_query_log
--echo vec_aux_dump: $vq_dump_head
if ($vq_dump_prev != '')
{
  --let $vq_dump_same = `SELECT '$vq_dump_sum' = '$vq_dump_prev'`
  --echo label_pk_pairs_unchanged: $vq_dump_same
}
--let $vq_dump_prev = $vq_dump_sum
