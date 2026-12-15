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

-- Standalone init for the structured-shape runs (mix_shapes.yy + the VectorRecallDrift reporter).
-- Use with --skip-gendata --post-gendata-sql=conf/vector_index_hnsw/init_shapes.sql; it does not need
-- init_vectors_hnsw.sql and touches none of its tables.
--
-- The vector data in the other families is uniform noise (or, in init_stream.sql, 20 tight clusters and
-- 50 duplicated points), which is the shape the unreachable-node bugs do NOT need.  PS-11828 needs a
-- regular pattern (the ticket's RAND(n+i) table); PS-11888 needs points on a line inserted in blocks by
-- several threads at once.  Two tables, same layout as init_stream.sql so the reporter works unchanged:
--   vx_shape_ticket  8-d  component i of row n is RAND(n + i)  (exactly the PS-11828 table), M = 16, 2000 seed rows
--   vx_shape_line    4-d  row n is base + n * 0.0007 * direction  (evenly spaced points on one line), M = 16, 2000 seed rows
-- plus vx_shape_ctr, a counter per table: every statement of the workload takes a block of 32 consecutive
-- positions from it (UPDATE ... SET n = LAST_INSERT_ID(n + 32)) and inserts those positions, so concurrent
-- threads fill neighbouring blocks of the same line at the same time.
-- Seed rows are label 'seed' and are never touched; the workload only INSERTS label 's' rows (no update, no
-- delete), so BOTH labels are stable sets and the reporter's reach probe may use either one:
--   VECTOR_DRIFT_TABLES=vx_shape_ticket,vx_shape_line VECTOR_DRIFT_REACH_LABEL=seed   rows that later inserts may disconnect (PS-11828)
--   VECTOR_DRIFT_TABLES=vx_shape_ticket,vx_shape_line VECTOR_DRIFT_REACH_LABEL=s      rows that were themselves inserted concurrently (PS-11888)
-- Every vector is distinct (no exact ties), so recall and reachability are compared by DISTANCE exactly as in init_stream.sql.
SET SESSION cte_max_recursion_depth = 5000;

DROP TABLE IF EXISTS test.vx_shape_ctr;
CREATE TABLE test.vx_shape_ctr (name VARCHAR(16) PRIMARY KEY, n BIGINT NOT NULL);
INSERT INTO test.vx_shape_ctr VALUES ('ticket', 2000), ('line', 2000);

DROP TABLE IF EXISTS test.vx_shape_ticket;
CREATE TABLE test.vx_shape_ticket (
    id     BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT,
    label  VARCHAR(8) NOT NULL,
    v      VECTOR(8) NOT NULL,
    VECTOR KEY vk (v) TYPE hnsw (M = 16)
);
INSERT INTO test.vx_shape_ticket (label, v)
WITH RECURSIVE seq(n) AS (SELECT 1 UNION ALL SELECT n + 1 FROM seq WHERE n < 2000)
SELECT 'seed', STRING_TO_VECTOR(CONCAT('[', RAND(n), ',', RAND(n + 1), ',', RAND(n + 2), ',', RAND(n + 3), ',',
                                             RAND(n + 4), ',', RAND(n + 5), ',', RAND(n + 6), ',', RAND(n + 7), ']'))
FROM seq;

DROP TABLE IF EXISTS test.vx_shape_line;
CREATE TABLE test.vx_shape_line (
    id     BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT,
    label  VARCHAR(8) NOT NULL,
    v      VECTOR(4) NOT NULL,
    VECTOR KEY vk (v) TYPE hnsw (M = 16)
);
INSERT INTO test.vx_shape_line (label, v)
WITH RECURSIVE seq(n) AS (SELECT 1 UNION ALL SELECT n + 1 FROM seq WHERE n < 2000)
SELECT 'seed', STRING_TO_VECTOR(CONCAT('[', ROUND(0.31 + n * 0.0007 * 0.7, 6), ',', ROUND(0.62 + n * 0.0007 * -0.4, 6), ',',
                                             ROUND(0.17 + n * 0.0007 * 0.9, 6), ',', ROUND(0.83 + n * 0.0007 * 0.2, 6), ']'))
FROM seq;

ANALYZE TABLE test.vx_shape_ticket, test.vx_shape_line;
