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

# Is percona_vec_aux_id (and FTS_DOC_ID) in the data dictionary for table
# $vq_table of schema test? Debug builds only.
--disable_query_log
SET SESSION debug = '+d,skip_dd_table_access_check';
--enable_query_log
eval SELECT c.name, c.ordinal_position FROM mysql.columns c
       JOIN mysql.tables t ON c.table_id = t.id
       JOIN mysql.schemata s ON t.schema_id = s.id
      WHERE s.name = 'test' AND t.name = '$vq_table'
        AND c.name IN ('percona_vec_aux_id', 'FTS_DOC_ID')
      ORDER BY c.ordinal_position;
--disable_query_log
SET SESSION debug = '-d,skip_dd_table_access_check';
--enable_query_log
