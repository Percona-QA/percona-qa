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

# Aux tables in the schema of $vq_tn, ids masked, with their row format.
--let $vq_db = `SELECT SUBSTRING_INDEX('$vq_tn', '/', 1)`
--replace_regex /percona_vec_hnsw_[0-9a-f]+_[0-9a-f]+/percona_vec_hnsw_<TID>_<IID>/
eval SELECT name, row_format FROM information_schema.innodb_tables
      WHERE name LIKE '$vq_db/percona\\_vec\\_hnsw\\_%' ORDER BY name;
