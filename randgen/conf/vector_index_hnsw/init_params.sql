-- Copyright (c) 2026 Percona LLC
--
-- This program is free software; you can redistribute it and/or modify
-- it under the terms of the GNU General Public License as published by
-- the Free Software Foundation; version 2 of the License.
--
-- This program is distributed in the hope that it will be useful, but
-- WITHOUT ANY WARRANTY; without even the implied warranty of
-- MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the GNU
-- General Public License for more details.
--
-- You should have received a copy of the GNU General Public License
-- along with this program; if not, write to the Free Software
-- Foundation, Inc., 51 Franklin St, Fifth Floor, Boston, MA 02110-1301
-- USA

-- Standalone init for the index-parameter family (mix_params.yy); PS-11612 "Store resolved HNSW parameters in the data dictionary".
-- Use with --skip-gendata --post-gendata-sql=conf/vector_index_hnsw/init_params.sql ; it touches none of the other kit tables.
--
--   vx_par_keep   4-d, VECTOR KEY vk (v) TYPE hnsw (M = 8, ef_construction = 48, metric = cosine), 200 non-zero rows.
--                 Deliberately NOT the defaults, so a parameter that falls back on a default is visible.  The family asserts, again and
--                 again and from every thread, that SHOW CREATE TABLE still shows exactly M=8 ef_construction=48 metric=cosine, whatever
--                 DML, OPTIMIZE or rebuilding ALTER ran in between.  Run the family in two phases around a server restart
--                 (second phase with --start-dirty, see the README) and the same assertion covers "stored in the data dictionary".
SET SESSION cte_max_recursion_depth = 5000;

DROP TABLE IF EXISTS test.vx_par_keep;
CREATE TABLE test.vx_par_keep (
    id  BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT,
    k   INT NOT NULL DEFAULT 0,
    v   VECTOR(4) NOT NULL,
    VECTOR KEY vk (v) TYPE hnsw (M = 8, ef_construction = 48, metric = cosine)
);
INSERT INTO test.vx_par_keep (k, v)
WITH RECURSIVE seq(n) AS (SELECT 1 UNION ALL SELECT n + 1 FROM seq WHERE n < 200)
SELECT n, STRING_TO_VECTOR(CONCAT('[', ROUND(RAND() * 200 - 100, 4) + 0.01, ',', ROUND(RAND() * 200 - 100, 4), ',',
                                       ROUND(RAND() * 200 - 100, 4), ',', ROUND(RAND() * 200 - 100, 4), ']'))
FROM seq;

ANALYZE TABLE test.vx_par_keep;
