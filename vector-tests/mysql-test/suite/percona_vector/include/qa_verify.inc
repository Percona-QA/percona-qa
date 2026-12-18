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

# Aux integrity for $vq_tn ('schema/table'). Debug builds only.
# Healthy: nodes=N distinct_ids=N distinct_base_pks=N dup_ids=0 dup_base_pks=0 ...
--disable_query_log
eval SET SESSION innodb_interpreter = 'vec_aux_verify $vq_tn';
--enable_query_log
SELECT @@session.innodb_interpreter_output AS vec_aux_verify;
