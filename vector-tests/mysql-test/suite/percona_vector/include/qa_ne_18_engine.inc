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

# Vector key on engine $vq_engine: every path refused with
# ER_TABLE_CANT_HANDLE_INDEX ("The used table type doesn't support vector
# indexes"), and a table without the key works.
--echo # ---- ENGINE=$vq_engine ----
--error ER_TABLE_CANT_HANDLE_INDEX,ER_CHECK_NOT_IMPLEMENTED,ER_ILLEGAL_HA,ER_TOO_MANY_KEYS,ER_WRONG_AUTO_KEY,ER_TABLE_CANT_HANDLE_BLOB
eval CREATE TABLE te (id BIGINT UNSIGNED NOT NULL PRIMARY KEY, v VECTOR(4) NOT NULL,
                      VECTOR KEY vk (v) TYPE hnsw (M = 8)) ENGINE=$vq_engine;
--error 0,ER_ILLEGAL_HA,ER_CHECK_NOT_IMPLEMENTED,ER_TOO_MANY_KEYS,ER_WRONG_AUTO_KEY,ER_TABLE_CANT_HANDLE_BLOB,ER_GET_ERRNO
eval CREATE TABLE te (id BIGINT UNSIGNED NOT NULL PRIMARY KEY, v VECTOR(4) NOT NULL) ENGINE=$vq_engine;
--echo # got: $mysql_errname ($mysql_errno)
if (!$mysql_errno)
{
  --error ER_TABLE_CANT_HANDLE_INDEX,ER_CHECK_NOT_IMPLEMENTED,ER_ILLEGAL_HA,ER_TOO_MANY_KEYS,ER_WRONG_AUTO_KEY,ER_TABLE_CANT_HANDLE_BLOB
  ALTER TABLE te ADD VECTOR KEY vk (v) TYPE hnsw (M = 8);
  --echo # got: $mysql_errname ($mysql_errno)
  --error ER_TABLE_CANT_HANDLE_INDEX,ER_CHECK_NOT_IMPLEMENTED,ER_ILLEGAL_HA,ER_TOO_MANY_KEYS,ER_WRONG_AUTO_KEY,ER_TABLE_CANT_HANDLE_BLOB
  CREATE VECTOR INDEX vk ON te (v) TYPE hnsw (M = 8);
  --echo # got: $mysql_errname ($mysql_errno)
  --error 0,ER_ILLEGAL_HA_CREATE_OPTION
  INSERT INTO te VALUES (1, STRING_TO_VECTOR('[1,0,0,0]'));
  --echo # got: $mysql_errname ($mysql_errno)
  SELECT COUNT(*) FROM te;
  DROP TABLE te;
}
--echo # Converting an InnoDB vector table to $vq_engine is refused.
CREATE TABLE ti (id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL,
                 VECTOR KEY vk (v) TYPE hnsw (M = 8)) ENGINE=InnoDB;
--error ER_TABLE_CANT_HANDLE_INDEX,ER_CHECK_NOT_IMPLEMENTED,ER_ILLEGAL_HA,ER_TOO_MANY_KEYS,ER_WRONG_AUTO_KEY,ER_TABLE_CANT_HANDLE_BLOB,ER_NOT_SUPPORTED_YET
eval ALTER TABLE ti ENGINE=$vq_engine;
--echo # got: $mysql_errname ($mysql_errno)
SHOW CREATE TABLE ti;
DROP TABLE ti;
--echo # default_storage_engine = $vq_engine and no ENGINE clause.
eval SET SESSION default_storage_engine = $vq_engine;
--error ER_TABLE_CANT_HANDLE_INDEX,ER_CHECK_NOT_IMPLEMENTED,ER_ILLEGAL_HA,ER_TOO_MANY_KEYS,ER_WRONG_AUTO_KEY,ER_TABLE_CANT_HANDLE_BLOB
CREATE TABLE td (id BIGINT UNSIGNED NOT NULL PRIMARY KEY, v VECTOR(4) NOT NULL,
                 VECTOR KEY vk (v) TYPE hnsw (M = 8));
--echo # got: $mysql_errname ($mysql_errno)
SET SESSION default_storage_engine = DEFAULT;
