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

# Label -> base_pk pairs of $vq_tn ('schema/table'). Debug builds only.
# Levels, neighbour lists and the entry point are random (design section 40),
# so they are masked; the id=<label> base_pk=<pk> pairs are what is compared.
--disable_query_log
eval SET SESSION innodb_interpreter = 'vec_aux_dump $vq_tn';
--enable_query_log
--replace_regex /level=[0-9]+ // /nb=[0-9,]*/nb=<NB>/ /id=0 base_pk=[0-9]+/id=0 base_pk=<ENTRY>/
SELECT @@session.innodb_interpreter_output AS vec_aux_dump;
