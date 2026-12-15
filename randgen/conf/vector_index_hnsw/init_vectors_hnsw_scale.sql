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

-- init_vectors_hnsw.sql
-- Creates and populates the HNSW vector-indexed schema for
-- vector_index_hnsw.yy, applied via --post-gendata-sql.
--
-- RQG's built-in data generator cannot declare VECTOR(n) columns or
-- VECTOR KEY ... TYPE hnsw indexes, so this schema is created directly here,
-- same convention as conf/vector_distance/init_vectors.sql.
--
-- Two tables, deliberately different in shape:
--
--   test.vidx_small  -- a handful of hundred rows, 4 dimensions, M = 8.
--                        Small and low-dimension enough that ANN and exact
--                        KNN agree on every query -- useful for DML/crash
--                        fuzzing where you want cheap, frequent, exact-
--                        answer assertions rather than a recall threshold.
--
--   test.vidx_scale   -- a few thousand rows, 384 dimensions (a realistic
--                        embedding width), M = 16. This is what the shipped
--                        mtr suite does not cover at all: every mtr vector_*
--                        test uses a handful of rows. Raise SCALE_ROWS below
--                        for a heavier run; the seeding loop is what makes
--                        that just a parameter change.
--
-- Both tables satisfy the HNSW MVP's mandatory shape: a single BIGINT
-- UNSIGNED AUTO_INCREMENT primary key, and a VECTOR NOT NULL column with an
-- explicit TYPE hnsw index (see the design doc, section 7 / section 14).

DROP TABLE IF EXISTS test.vidx_small;
DROP TABLE IF EXISTS test.vidx_scale;

CREATE TABLE test.vidx_small (
    id     BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT,
    label  VARCHAR(32),
    v      VECTOR(4) NOT NULL,
    VECTOR KEY vk_small (v) TYPE hnsw (M = 8)
);

CREATE TABLE test.vidx_scale (
    id     BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT,
    label  VARCHAR(32),
    v      VECTOR(384) NOT NULL,
    VECTOR KEY vk_scale (v) TYPE hnsw (M = 16)
);

-- A handful of well-separated anchor rows in vidx_small, inserted first so
-- their ids are low and stable-ish across a run. On a small, well-separated
-- dataset the doc notes (section 17) ANN and exact KNN agree every time --
-- these rows make that a usable assertion, not just a probabilistic one.
INSERT INTO test.vidx_small (label, v) VALUES
    ('anchor_1', STRING_TO_VECTOR('[100,0,0,0]')),
    ('anchor_2', STRING_TO_VECTOR('[0,100,0,0]')),
    ('anchor_3', STRING_TO_VECTOR('[0,0,100,0]')),
    ('anchor_4', STRING_TO_VECTOR('[0,0,0,100]')),
    ('anchor_5', STRING_TO_VECTOR('[-100,0,0,0]'));

-- Seeding loop: builds each row's vector as a STRING_TO_VECTOR('[...]')
-- literal from N random floats, since there is no built-in SQL function that
-- returns an array. Kept as a procedure (rather than one giant recursive
-- CTE) so it is easy to re-run with different row counts / dimensions
-- ad hoc, e.g.:  CALL test.seed_vector_table('vidx_scale', 50000, 384);
DELIMITER $$
CREATE PROCEDURE test.seed_vector_table(
    IN p_table VARCHAR(64), IN p_rows INT, IN p_dims INT
)
BEGIN
    DECLARE i INT DEFAULT 0;
    DECLARE j INT DEFAULT 0;
    DECLARE vecstr TEXT;
    DECLARE stmt TEXT;
    WHILE i < p_rows DO
        SET vecstr = '[';
        SET j = 0;
        WHILE j < p_dims DO
            SET vecstr = CONCAT(vecstr, IF(j = 0, '', ','), ROUND(RAND() * 2 - 1, 6));
            SET j = j + 1;
        END WHILE;
        SET vecstr = CONCAT(vecstr, ']');
        SET stmt = CONCAT(
            'INSERT INTO test.', p_table, ' (label, v) VALUES (''row_', i,
            ''', STRING_TO_VECTOR(''', vecstr, '''))'
        );
        SET @seed_stmt = stmt;
        PREPARE seed_ins FROM @seed_stmt;
        EXECUTE seed_ins;
        DEALLOCATE PREPARE seed_ins;
        SET i = i + 1;
    END WHILE;
END$$
DELIMITER ;

-- Real "Scale" pass variant (Scope 3 item, never run at this size before
-- 2026-09-23): 50000 rows at 384 dims for vidx_scale instead of the
-- CI-friendly 3000 -- same schema/dims as the base init_vectors_hnsw.sql
-- (deliberately NOT touching VECTOR(384) or the grammar's _vec384 literal
-- generator, which are already calibrated to match), purely a row-count
-- parameter change, run via its own --post-gendata-sql so the base file
-- used by every other run stays untouched.
CALL test.seed_vector_table('vidx_small', 300, 4);
CALL test.seed_vector_table('vidx_scale', 50000, 384);

DROP PROCEDURE test.seed_vector_table;
