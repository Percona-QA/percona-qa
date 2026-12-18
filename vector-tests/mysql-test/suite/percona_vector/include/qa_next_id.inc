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

# Label probe for $vq_tn ('schema/table'). Debug builds only.
# NOTE: vec_next_id ASSIGNS a label (Vec_label_counter::assign, persisted):
# it prints the label the next write would have got and consumes it. Every
# call therefore advances the counter by 1. When comparing two probes, the
# second is expected to be first + 1 + (labels consumed in between).
--disable_query_log
eval SET SESSION innodb_interpreter = 'vec_next_id $vq_tn';
--enable_query_log
SELECT @@session.innodb_interpreter_output AS next_label;
