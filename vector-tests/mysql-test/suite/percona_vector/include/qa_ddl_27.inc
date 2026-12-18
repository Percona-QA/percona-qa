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

# Body of DDL-27, shared by qa_ddl_27 (default page size),
# qa_ddl_27_4k and qa_ddl_27_64k.
# Row formats of a table with a vector index: the aux takes the base
# table's row format and follows it through ALTER ... ROW_FORMAT.
SELECT @@innodb_page_size;
--let $vq_compressible = `SELECT @@innodb_page_size <= 16384`
--let $vq_tn = test/t1
--let $vq_table = t1

--let $vq_fmt_n = 3
while ($vq_fmt_n)
{
  if ($vq_fmt_n == 3)
  {
    --let $vq_fmt = DYNAMIC
  }
  if ($vq_fmt_n == 2)
  {
    --let $vq_fmt = COMPACT
  }
  if ($vq_fmt_n == 1)
  {
    --let $vq_fmt = REDUNDANT
  }
  --echo # ---- ROW_FORMAT=$vq_fmt ----
  eval CREATE TABLE t1 (id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL,
                        VECTOR KEY vk (v) TYPE hnsw (M = 8)) ROW_FORMAT=$vq_fmt;
  --let $vq_rows = 300
  --source ../include/qa_fill.inc
  --source ../include/qa_aux.inc
  --source ../include/qa_verify.inc
  --source ../include/qa_self_top1.inc
  DROP TABLE t1;
  --dec $vq_fmt_n
}

--echo # Wide vectors: each row larger than a small page can hold inline.
CREATE TABLE t1 (id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(1024) NOT NULL,
                 VECTOR KEY vk (v) TYPE hnsw (M = 8)) ROW_FORMAT=DYNAMIC;
--let $vq_rows = 50
--let $vq_dim = 1024
--source ../include/qa_fill.inc
--let $vq_dim = 4
--source ../include/qa_verify.inc
--source ../include/qa_self_top1.inc
DROP TABLE t1;

if ($vq_compressible)
{
  --let $vq_kbs_n = 2
  while ($vq_kbs_n)
  {
    if ($vq_kbs_n == 2)
    {
      --let $vq_kbs = 8
    }
    if ($vq_kbs_n == 1)
    {
      --let $vq_kbs = 4
    }
    --let $vq_kbs_ok = `SELECT $vq_kbs * 1024 <= @@innodb_page_size`
    if ($vq_kbs_ok)
    {
      --echo # ---- ROW_FORMAT=COMPRESSED KEY_BLOCK_SIZE=$vq_kbs ----
      eval CREATE TABLE t1 (id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL,
                            VECTOR KEY vk (v) TYPE hnsw (M = 8))
           ROW_FORMAT=COMPRESSED KEY_BLOCK_SIZE=$vq_kbs;
      --let $vq_rows = 300
      --source ../include/qa_fill.inc
      --source ../include/qa_aux.inc
      --source ../include/qa_verify.inc
      --source ../include/qa_self_top1.inc
      --source include/restart_mysqld.inc
      --source ../include/qa_verify.inc
      --source ../include/qa_self_top1.inc
      DROP TABLE t1;
    }
    --dec $vq_kbs_n
  }
  --echo # KEY_BLOCK_SIZE on the vector key itself is refused.
  --error ER_NOT_SUPPORTED_YET
  CREATE TABLE t1 (id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL,
                   VECTOR KEY vk (v) TYPE hnsw (M = 8) KEY_BLOCK_SIZE=8)
       ROW_FORMAT=COMPRESSED;
}

if (!$vq_compressible)
{
  --echo # Above 16k InnoDB has no compressed format, vector index or not.
  --error ER_ILLEGAL_HA
  CREATE TABLE t1 (id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL,
                   VECTOR KEY vk (v) TYPE hnsw (M = 8)) ROW_FORMAT=COMPRESSED;
}

--echo # ---- the aux follows ALTER ... ROW_FORMAT ----
CREATE TABLE t1 (id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL,
                 VECTOR KEY vk (v) TYPE hnsw (M = 8)) ROW_FORMAT=DYNAMIC;
--let $vq_rows = 200
--source ../include/qa_fill.inc
--let $vq_dump_prev =
--source ../include/qa_dump_same.inc
ALTER TABLE t1 ROW_FORMAT=COMPACT;
--source ../include/qa_aux.inc
ALTER TABLE t1 ROW_FORMAT=REDUNDANT, ALGORITHM=COPY;
--source ../include/qa_aux.inc
if ($vq_compressible)
{
  ALTER TABLE t1 ROW_FORMAT=COMPRESSED KEY_BLOCK_SIZE=4;
  --source ../include/qa_aux.inc
  --echo # BUG (v8): a table-level KEY_BLOCK_SIZE is copied into the vector
  --echo # key's own block_size (prepare_key, sql_table.cc ~7843). Every later
  --echo # ALTER re-creates the key from that value (mysql_prepare_alter_table
  --echo # ~16435) and hits the "no KEY_BLOCK_SIZE on a vector index" check
  --echo # (~7728), so the table can no longer be altered at all - not even
  --echo # back to DYNAMIC with KEY_BLOCK_SIZE=0. When fixed, every statement
  --echo # below succeeds.
  SHOW CREATE TABLE t1;
  --error ER_NOT_SUPPORTED_YET
  ALTER TABLE t1 ROW_FORMAT=DYNAMIC KEY_BLOCK_SIZE=0;
  --error 0,ER_NOT_SUPPORTED_YET
  ALTER TABLE t1 ADD COLUMN c INT;
  --echo # got: $mysql_errname ($mysql_errno)
  --error 0,ER_NOT_SUPPORTED_YET
  ALTER TABLE t1 RENAME INDEX vk TO vk_r;
  --echo # got: $mysql_errname ($mysql_errno)
  OPTIMIZE TABLE t1;
  --error 0,ER_NOT_SUPPORTED_YET
  CREATE TABLE t1_like LIKE t1;
  --echo # got: $mysql_errname ($mysql_errno)
  DROP TABLE IF EXISTS t1_like;
  --echo # Labels unchanged up to here.
  --source ../include/qa_dump_same.inc
  --echo # Dropping the index in the same ALTER is the way out. The re-ADD
  --echo # relabels in parallel-scan order (sometimes the same pairs, sometimes
  --echo # not), so the comparison restarts after it.
  ALTER TABLE t1 DROP KEY vk, ROW_FORMAT=DYNAMIC KEY_BLOCK_SIZE=0;
  ALTER TABLE t1 ADD VECTOR KEY vk (v) TYPE hnsw (M = 8);
  --let $vq_dump_prev =
}
if (!$vq_compressible)
{
  ALTER TABLE t1 ROW_FORMAT=DYNAMIC KEY_BLOCK_SIZE=0;
}
--source ../include/qa_aux.inc
--echo # Labels unchanged through the ROW_FORMAT changes (no comparison
--echo # after the re-ADD on compressible page sizes).
--source ../include/qa_dump_same.inc
--source ../include/qa_verify.inc
--source ../include/qa_self_top1.inc
--echo # innodb_default_row_format applies to the aux too.
DROP TABLE t1;
SET GLOBAL innodb_default_row_format = COMPACT;
CREATE TABLE t1 (id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL,
                 VECTOR KEY vk (v) TYPE hnsw (M = 8));
--source ../include/qa_aux.inc
SET GLOBAL innodb_default_row_format = DEFAULT;
DROP TABLE t1;
