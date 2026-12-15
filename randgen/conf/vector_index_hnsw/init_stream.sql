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

-- Standalone init for the streaming / drift runs (mix_stream.yy + the VectorRecallDrift reporter).
-- Use with --skip-gendata --post-gendata-sql=conf/vector_index_hnsw/init_stream.sql; it does not need
-- init_vectors_hnsw.sql and touches none of its tables.
--
-- Five tables, each seeded with 50% of its final size under the label 'seed'.  The workload only ever
-- inserts, updates and deletes rows labelled 's', so the 'seed' rows are a STABLE set: the reporter's
-- reachability probe queries them at their own vector and must always get the row itself back.
--   vx_stream     4-d  uniform [-100,100], M = 16, 2000 seed rows, cap 4000
--   vx_stream_hd  128-d uniform [-1,1],    M = 16, 1000 seed rows, cap 2000
--   vx_stream_m4  4-d  uniform [-100,100], M = 4,  2000 seed rows, cap 4000   (small M degrades first)
--   vx_stream_cl  4-d  20 tight clusters (centre ((j*53+d*29) MOD 161)-80, noise +-2), M = 16, 2000 seed rows, cap 4000
--   vx_stream_dup 4-d  only 50 DISTINCT points (((i*37+d*91) MOD 201)-100), ~40 identical copies each, M = 16,
--                      2000 seed rows, cap 4000  (the PS-11780 shape: a short ANN answer is expected here)
-- The first four tables have distinct (random) vectors, so recall and reachability are tie-free.  vx_stream_cl and
-- vx_stream_dup have clusters / exact duplicates, so everything is compared by DISTANCE, never by id.
SET SESSION cte_max_recursion_depth = 5000;

DROP TABLE IF EXISTS test.vx_stream;
CREATE TABLE test.vx_stream (
    id     BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT,
    label  VARCHAR(8) NOT NULL,
    v      VECTOR(4) NOT NULL,
    VECTOR KEY vk (v) TYPE hnsw (M = 16)
);
INSERT INTO test.vx_stream (label, v)
WITH RECURSIVE seq(n) AS (SELECT 1 UNION ALL SELECT n + 1 FROM seq WHERE n < 2000)
SELECT 'seed', STRING_TO_VECTOR(CONCAT('[', ROUND(RAND() * 200 - 100, 4), ',', ROUND(RAND() * 200 - 100, 4), ',',
                                             ROUND(RAND() * 200 - 100, 4), ',', ROUND(RAND() * 200 - 100, 4), ']'))
FROM seq;

DROP TABLE IF EXISTS test.vx_stream_m4;
CREATE TABLE test.vx_stream_m4 (
    id     BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT,
    label  VARCHAR(8) NOT NULL,
    v      VECTOR(4) NOT NULL,
    VECTOR KEY vk (v) TYPE hnsw (M = 4)
);
INSERT INTO test.vx_stream_m4 (label, v)
WITH RECURSIVE seq(n) AS (SELECT 1 UNION ALL SELECT n + 1 FROM seq WHERE n < 2000)
SELECT 'seed', STRING_TO_VECTOR(CONCAT('[', ROUND(RAND() * 200 - 100, 4), ',', ROUND(RAND() * 200 - 100, 4), ',',
                                             ROUND(RAND() * 200 - 100, 4), ',', ROUND(RAND() * 200 - 100, 4), ']'))
FROM seq;

DROP TABLE IF EXISTS test.vx_stream_cl;
CREATE TABLE test.vx_stream_cl (
    id     BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT,
    label  VARCHAR(8) NOT NULL,
    v      VECTOR(4) NOT NULL,
    VECTOR KEY vk (v) TYPE hnsw (M = 16)
);
INSERT INTO test.vx_stream_cl (label, v)
WITH RECURSIVE seq(n) AS (SELECT 1 UNION ALL SELECT n + 1 FROM seq WHERE n < 2000)
SELECT 'seed', STRING_TO_VECTOR(CONCAT('[',
         ROUND(((n MOD 20) * 53 + 0 * 29) MOD 161 - 80 + RAND() * 4 - 2, 4), ',',
         ROUND(((n MOD 20) * 53 + 1 * 29) MOD 161 - 80 + RAND() * 4 - 2, 4), ',',
         ROUND(((n MOD 20) * 53 + 2 * 29) MOD 161 - 80 + RAND() * 4 - 2, 4), ',',
         ROUND(((n MOD 20) * 53 + 3 * 29) MOD 161 - 80 + RAND() * 4 - 2, 4), ']'))
FROM seq;

DROP TABLE IF EXISTS test.vx_stream_dup;
CREATE TABLE test.vx_stream_dup (
    id     BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT,
    label  VARCHAR(8) NOT NULL,
    v      VECTOR(4) NOT NULL,
    VECTOR KEY vk (v) TYPE hnsw (M = 16)
);
INSERT INTO test.vx_stream_dup (label, v)
WITH RECURSIVE seq(n) AS (SELECT 1 UNION ALL SELECT n + 1 FROM seq WHERE n < 2000)
SELECT 'seed', STRING_TO_VECTOR(CONCAT('[',
         ((n MOD 50) * 37 + 0 * 91) MOD 201 - 100, ',',
         ((n MOD 50) * 37 + 1 * 91) MOD 201 - 100, ',',
         ((n MOD 50) * 37 + 2 * 91) MOD 201 - 100, ',',
         ((n MOD 50) * 37 + 3 * 91) MOD 201 - 100, ']'))
FROM seq;

DROP TABLE IF EXISTS test.vx_stream_hd;
CREATE TABLE test.vx_stream_hd (
    id     BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT,
    label  VARCHAR(8) NOT NULL,
    v      VECTOR(128) NOT NULL,
    VECTOR KEY vk (v) TYPE hnsw (M = 16)
);

DELIMITER $$
CREATE PROCEDURE test.seed_stream_hd(IN p_rows INT)
BEGIN
    DECLARE i INT DEFAULT 0;
    DECLARE j INT DEFAULT 0;
    DECLARE vecstr TEXT;
    WHILE i < p_rows DO
        SET vecstr = '[';
        SET j = 0;
        WHILE j < 128 DO
            SET vecstr = CONCAT(vecstr, IF(j = 0, '', ','), ROUND(RAND() * 2 - 1, 4));
            SET j = j + 1;
        END WHILE;
        SET vecstr = CONCAT(vecstr, ']');
        SET @seed_stmt = CONCAT('INSERT INTO test.vx_stream_hd (label, v) VALUES (''seed'', STRING_TO_VECTOR(''', vecstr, '''))');
        PREPARE seed_ins FROM @seed_stmt;
        EXECUTE seed_ins;
        DEALLOCATE PREPARE seed_ins;
        SET i = i + 1;
    END WHILE;
END$$
DELIMITER ;

CALL test.seed_stream_hd(1000);
DROP PROCEDURE test.seed_stream_hd;
ANALYZE TABLE test.vx_stream, test.vx_stream_m4, test.vx_stream_cl, test.vx_stream_dup, test.vx_stream_hd;
