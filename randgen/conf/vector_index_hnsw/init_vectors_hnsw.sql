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

-- SCALE_ROWS: keep this modest for a first/CI-friendly run. Raise it (and
-- --duration accordingly) for a real "Scale" pass -- see README.md.
CALL test.seed_vector_table('vidx_small', 300, 4);
CALL test.seed_vector_table('vidx_scale', 3000, 384);

-- (seed_vector_table is dropped at the very end of this file: the probe tables
-- added for the gap-closing families below reuse it.)

-- ---------------------------------------------------------------------------
-- test.v8_ddl_probe -- coverage for branch vector-persistence-v8's rewrite of
-- how ALTER interacts with a vector index (confirmed live and stress-tested
-- clean under heavy concurrent DML this session, via ad hoc scratch grammars
-- -- this is that work ported into the permanent kit):
--
--   1. The first-ever ADD VECTOR INDEX no longer forces ALGORITHM=COPY --
--      ALGORITHM=INPLACE is now accepted too (v7 forced COPY always).
--   2. DROP of a table's last vector index now REMOVES the hidden
--      percona_vec_aux_id column outright (v7 retained it indefinitely).
--   3. Consequently a later, SEPARATE ADD VECTOR INDEX is now a genuine
--      fresh build every time -- UNLESS DROP and ADD are combined into ONE
--      ALTER statement, which retains the column and existing labels (a
--      distinct, lighter code path, exercised separately below).
--   4. Because dropping the last index now removes the column, DROP can now
--      run ALGORITHM=INPLACE, LOCK=NONE -- genuinely online, never allowed
--      on v7 (the row log had no safe way to keep a graph in sync during a
--      lock-free rebuild; now there is no graph left to keep in sync).
--   5. ALGORITHM=INSTANT ADD/DROP COLUMN is usable again once the last
--      vector index (and hidden column) is gone -- v7 kept refusing INSTANT
--      even after the index itself was dropped, because the column lingered.
--
-- Own dedicated table, deliberately started with NO vector index (so the
-- first-ever ADD gets exercised, not just later re-adds) -- these rules
-- cycle its schema back and forth (index present/absent, extra column
-- present/absent), which would break every other rule's assumptions about
-- vidx_small/vidx_scale's fixed shape if run against those instead.
--
-- Each procedure is guarded (checks INFORMATION_SCHEMA before acting) and
-- idempotent, so whichever state the table happens to be in when a thread
-- calls it, at most one concurrent caller does real work and the rest are
-- clean no-ops -- this is what lets every rule stay in the main query mix
-- at full weight for a whole run instead of firing once and then just
-- erroring for the rest of it. A guard is a plain check-then-act race
-- across concurrently firing threads, so an occasional benign error (e.g.
-- ER_TABLE_EXISTS_ERROR-style "multiple vector indexes"/"duplicate column"
-- races, or ALGORITHM=INSTANT losing a race against a concurrent re-add)
-- is expected and not a bug -- confirmed live this session by direct
-- reproduction that these are exactly the feature's own documented
-- refusals firing on a race, not new behavior.
--
-- These rules are v8-specific coverage: run against the older
-- vector-persistence-v7, ensure_no_vk_lockNone's LOCK=NONE and
-- ensure_col_instant_add/drop's ALGORITHM=INSTANT would simply be refused
-- every time (v7 forced LOCK=SHARED-or-stricter for any DROP, and never
-- allowed INSTANT while the hidden column lingered) -- harmless, just
-- inert on that branch.
DROP TABLE IF EXISTS test.v8_ddl_probe;
CREATE TABLE test.v8_ddl_probe (
    id  BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT,
    v   VECTOR(8) NOT NULL
);

DELIMITER $$
CREATE PROCEDURE test.seed_v8_ddl_probe(IN p_rows INT)
BEGIN
    DECLARE i INT DEFAULT 0;
    DECLARE j INT DEFAULT 0;
    DECLARE vecstr TEXT;
    WHILE i < p_rows DO
        SET vecstr = '[';
        SET j = 0;
        WHILE j < 8 DO
            SET vecstr = CONCAT(vecstr, IF(j = 0, '', ','), ROUND(RAND() * 2 - 1, 6));
            SET j = j + 1;
        END WHILE;
        SET vecstr = CONCAT(vecstr, ']');
        SET @s = CONCAT('INSERT INTO test.v8_ddl_probe (v) VALUES (STRING_TO_VECTOR(''', vecstr, '''))');
        PREPARE seed_ins FROM @s;
        EXECUTE seed_ins;
        DEALLOCATE PREPARE seed_ins;
        SET i = i + 1;
    END WHILE;
END$$
DELIMITER ;
CALL test.seed_v8_ddl_probe(300);
DROP PROCEDURE test.seed_v8_ddl_probe;

DELIMITER $$
CREATE PROCEDURE test.v8_ensure_has_vk()
BEGIN
    IF NOT EXISTS (SELECT 1 FROM information_schema.statistics
                   WHERE table_schema = 'test' AND table_name = 'v8_ddl_probe' AND index_name = 'vk') THEN
        ALTER TABLE test.v8_ddl_probe ADD VECTOR KEY vk (v) TYPE hnsw (M = 8), ALGORITHM=INPLACE;
    END IF;
END$$
CREATE PROCEDURE test.v8_ensure_no_vk_lockNone()
BEGIN
    IF EXISTS (SELECT 1 FROM information_schema.statistics
               WHERE table_schema = 'test' AND table_name = 'v8_ddl_probe' AND index_name = 'vk') THEN
        ALTER TABLE test.v8_ddl_probe DROP INDEX vk, ALGORITHM=INPLACE, LOCK=NONE;
    END IF;
END$$
CREATE PROCEDURE test.v8_ensure_combined_drop_add()
BEGIN
    IF EXISTS (SELECT 1 FROM information_schema.statistics
               WHERE table_schema = 'test' AND table_name = 'v8_ddl_probe' AND index_name = 'vk') THEN
        ALTER TABLE test.v8_ddl_probe DROP KEY vk, ADD VECTOR KEY vk (v) TYPE hnsw (M = 8), ALGORITHM=INPLACE, LOCK=SHARED;
    END IF;
END$$
-- PS-11615 pair: same combined DROP+ADD INPLACE shape as
-- v8_ensure_combined_drop_add above, but RENAMING the index (vk <-> vk2)
-- instead of reusing the same name. That one difference matters a great
-- deal: the renamed form crashes the server (storage/innobase/vec/
-- vec0aux.cc:211's "exactly one vector index" debug assertion fires,
-- because the old and new index briefly coexist in the table's in-memory
-- dict between the ALTER's lock-downgrade and its later re-upgrade to
-- exclusive before commit -- see the grammar rule's own comment for the
-- full root-cause writeup), while the same-name form above does not
-- (incidentally protected by PS-11617's has_index_def_changed() bug
-- short-circuiting the whole rebuild before the race window ever opens).
-- Confirmed live: trivially reachable under plain concurrent load, no
-- DEBUG_SYNC needed at all -- crashed on the 2nd of 200 plain iterations
-- racing this exact shape against an ordinary ANN SELECT loop.
CREATE PROCEDURE test.v8_ensure_renamed_replace_to_vk2()
BEGIN
    IF EXISTS (SELECT 1 FROM information_schema.statistics
               WHERE table_schema = 'test' AND table_name = 'v8_ddl_probe' AND index_name = 'vk') THEN
        ALTER TABLE test.v8_ddl_probe DROP KEY vk, ADD VECTOR KEY vk2 (v) TYPE hnsw (M = 16), ALGORITHM=INPLACE, LOCK=SHARED;
    END IF;
END$$
CREATE PROCEDURE test.v8_ensure_renamed_replace_to_vk()
BEGIN
    IF EXISTS (SELECT 1 FROM information_schema.statistics
               WHERE table_schema = 'test' AND table_name = 'v8_ddl_probe' AND index_name = 'vk2') THEN
        ALTER TABLE test.v8_ddl_probe DROP KEY vk2, ADD VECTOR KEY vk (v) TYPE hnsw (M = 8), ALGORITHM=INPLACE, LOCK=SHARED;
    END IF;
END$$
CREATE PROCEDURE test.v8_ensure_col_instant_add()
BEGIN
    IF NOT EXISTS (SELECT 1 FROM information_schema.statistics
                   WHERE table_schema = 'test' AND table_name = 'v8_ddl_probe' AND index_name = 'vk')
       AND NOT EXISTS (SELECT 1 FROM information_schema.columns
                        WHERE table_schema = 'test' AND table_name = 'v8_ddl_probe' AND column_name = 'extra') THEN
        ALTER TABLE test.v8_ddl_probe ADD COLUMN extra INT DEFAULT 0, ALGORITHM=INSTANT;
    END IF;
END$$
CREATE PROCEDURE test.v8_ensure_col_instant_drop()
BEGIN
    IF NOT EXISTS (SELECT 1 FROM information_schema.statistics
                   WHERE table_schema = 'test' AND table_name = 'v8_ddl_probe' AND index_name = 'vk')
       AND EXISTS (SELECT 1 FROM information_schema.columns
                    WHERE table_schema = 'test' AND table_name = 'v8_ddl_probe' AND column_name = 'extra') THEN
        ALTER TABLE test.v8_ddl_probe DROP COLUMN extra, ALGORITHM=INSTANT;
    END IF;
END$$
DELIMITER ;

-- ===========================================================================
-- Gap-closing families (cross-schema RENAME, REPLACE, regular-index DDL,
-- column DDL, generated columns, FULLTEXT + VECTOR in one ALTER, misc shapes).
-- Each family has its OWN dedicated probe table(s), so no rule below can break
-- the fixed shape vidx_small / vidx_scale / v8_ddl_probe are assumed to have by
-- the older rules.  Rules that move a probe table through several schema states
-- do so only via the guarded, idempotent procedures defined here (same idiom as
-- the v8_ensure_* procedures above): check INFORMATION_SCHEMA, act only if the
-- precondition holds, so a race with another thread is a clean no-op or one of
-- the documented benign errors (README "expected errors" table).
-- ===========================================================================

CREATE DATABASE IF NOT EXISTS vx2;

-- Dynamic-SQL helper: lets a guarded procedure vary ALGORITHM / LOCK / names.
DELIMITER $$
CREATE PROCEDURE test.v9_exec(IN p_sql TEXT)
BEGIN
    SET @v9_exec_sql = p_sql;
    PREPARE v9_exec_stmt FROM @v9_exec_sql;
    EXECUTE v9_exec_stmt;
    DEALLOCATE PREPARE v9_exec_stmt;
END$$
DELIMITER ;

-- ---------------------------------------------------------------------------
-- Family 1: cross-schema RENAME TABLE.  test.xs_probe <-> vx2.xs_probe.
-- Row id 1 is a far-away anchor ([1000,0,0,0]) that no DML rule ever touches
-- (they all use id > 1), so "nearest to the anchor is id 1" is a stable oracle
-- in either schema.  The aux (graph) table's name embeds the schema-qualified
-- base table, so it is the aux rename code (vec_aux_rename_tables) that makes
-- this differ from the same-schema rename rules.
-- ---------------------------------------------------------------------------
DROP TABLE IF EXISTS test.xs_probe;
DROP TABLE IF EXISTS vx2.xs_probe;
CREATE TABLE test.xs_probe (
    id     BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT,
    label  VARCHAR(32),
    v      VECTOR(4) NOT NULL,
    VECTOR KEY vk (v) TYPE hnsw (M = 8)
);
INSERT INTO test.xs_probe (label, v) VALUES ('xs_anchor', STRING_TO_VECTOR('[1000,0,0,0]'));
CALL test.seed_vector_table('xs_probe', 30, 4);

DELIMITER $$
-- One thread at a time does the move-and-back dance (GET_LOCK, 0 s wait; the
-- others no-op), but other threads' xs DML/reads are NOT blocked, which is the
-- point: they race the rename.  p_form 0 = RENAME TABLE, 1 = ALTER TABLE ...
-- RENAME TO.  Ends with the table back in `test`; if an earlier dance died
-- half-way and left it in vx2, this call just moves it home.
CREATE PROCEDURE test.v9_xs_roundtrip(IN p_form INT)
BEGIN
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        DO RELEASE_LOCK('v9_xs_roundtrip');
        RESIGNAL;
    END;
    SET @v9_xs_ok = 1;
    SET SESSION innodb_hnsw_ef_search = 500;
    IF GET_LOCK('v9_xs_roundtrip', 0) = 1 THEN
        IF EXISTS (SELECT 1 FROM information_schema.tables
                   WHERE table_schema = 'test' AND table_name = 'xs_probe') THEN
            IF p_form = 0 THEN
                RENAME TABLE test.xs_probe TO vx2.xs_probe;
            ELSE
                ALTER TABLE test.xs_probe RENAME TO vx2.xs_probe;
            END IF;
            SELECT COUNT(*) INTO @v9_xs_cnt FROM vx2.xs_probe;
            SET @v9_xs_id = NULL;  -- SELECT INTO leaves the old value when no row comes back
            SELECT id INTO @v9_xs_id FROM vx2.xs_probe
             ORDER BY DISTANCE(v, STRING_TO_VECTOR('[1000,0,0,0]'), 'EUCLIDEAN') LIMIT 1;
            SET @v9_xs_ok = (@v9_xs_id = 1 AND @v9_xs_cnt >= 1);
            IF p_form = 0 THEN
                ALTER TABLE vx2.xs_probe RENAME TO test.xs_probe;
            ELSE
                RENAME TABLE vx2.xs_probe TO test.xs_probe;
            END IF;
            SELECT COUNT(*) INTO @v9_xs_cnt FROM test.xs_probe;
            SET @v9_xs_id = NULL;  -- SELECT INTO leaves the old value when no row comes back
            SELECT id INTO @v9_xs_id FROM test.xs_probe
             ORDER BY DISTANCE(v, STRING_TO_VECTOR('[1000,0,0,0]'), 'EUCLIDEAN') LIMIT 1;
            SET @v9_xs_ok = (@v9_xs_ok AND @v9_xs_id = 1 AND @v9_xs_cnt >= 1);
        ELSEIF EXISTS (SELECT 1 FROM information_schema.tables
                       WHERE table_schema = 'vx2' AND table_name = 'xs_probe') THEN
            RENAME TABLE vx2.xs_probe TO test.xs_probe;
        END IF;
        DO RELEASE_LOCK('v9_xs_roundtrip');
    END IF;
END$$

-- DML / reads on xs_probe wherever it currently lives (test or vx2).  p_op:
-- 0 insert, 1 update a random non-anchor row, 2 delete a random non-anchor
-- row, else ANN read + count.  Loses races against the rename dance with
-- ER_NO_SUCH_TABLE (1146), which is expected.
CREATE PROCEDURE test.v9_xs_dml(IN p_op INT, IN p_vec VARCHAR(100))
BEGIN
    DECLARE v_schema VARCHAR(16) DEFAULT NULL;
    SELECT table_schema INTO v_schema FROM information_schema.tables
     WHERE table_name = 'xs_probe' AND table_schema IN ('test', 'vx2') LIMIT 1;
    SET @v9_xs_vec = p_vec;
    IF v_schema IS NOT NULL THEN
        IF p_op = 0 THEN
            CALL test.v9_exec(CONCAT('INSERT INTO ', v_schema, '.xs_probe (label, v) VALUES (''xs_row'', STRING_TO_VECTOR(@v9_xs_vec))'));
        ELSEIF p_op = 1 THEN
            CALL test.v9_exec(CONCAT('UPDATE ', v_schema, '.xs_probe SET v = STRING_TO_VECTOR(@v9_xs_vec) WHERE id = (SELECT id FROM (SELECT id FROM ', v_schema, '.xs_probe WHERE id > 1 ORDER BY RAND() LIMIT 1) t)'));
        ELSEIF p_op = 2 THEN
            CALL test.v9_exec(CONCAT('DELETE FROM ', v_schema, '.xs_probe WHERE id = (SELECT id FROM (SELECT id FROM ', v_schema, '.xs_probe WHERE id > 1 ORDER BY RAND() LIMIT 1) t)'));
        ELSE
            CALL test.v9_exec(CONCAT('SELECT COUNT(*) INTO @v9_xs_cnt FROM (SELECT id FROM ', v_schema, '.xs_probe ORDER BY DISTANCE(v, STRING_TO_VECTOR(@v9_xs_vec), ''EUCLIDEAN'') LIMIT 3) t'));
        END IF;
    END IF;
END$$
DELIMITER ;

-- ---------------------------------------------------------------------------
-- Family 3: regular secondary index + lightweight index DDL on a vector table.
-- vx_idx_probe: PK, label (regular secondary index added/renamed/hidden/
-- dropped), v (VECTOR, index vk, also renamed vk <-> vk_r).
-- ---------------------------------------------------------------------------
DROP TABLE IF EXISTS test.vx_idx_probe;
CREATE TABLE test.vx_idx_probe (
    id     BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT,
    label  VARCHAR(32),
    v      VECTOR(4) NOT NULL,
    VECTOR KEY vk (v) TYPE hnsw (M = 8)
);
CALL test.seed_vector_table('vx_idx_probe', 100, 4);

DELIMITER $$
-- p_lock: SHARED | NONE | DEFAULT.  LOCK=NONE is always refused on a vector
-- table (ER_ALTER_OPERATION_NOT_SUPPORTED_REASON 1846) -- that refusal is the
-- point of the NONE variant.
CREATE PROCEDURE test.v9_ix_add(IN p_lock VARCHAR(8))
BEGIN
    IF NOT EXISTS (SELECT 1 FROM information_schema.statistics
                   WHERE table_schema = 'test' AND table_name = 'vx_idx_probe'
                     AND index_name IN ('ix_label', 'ix_label2')) THEN
        CALL test.v9_exec(CONCAT('ALTER TABLE test.vx_idx_probe ADD INDEX ix_label (label), ALGORITHM=INPLACE, LOCK=', p_lock));
    END IF;
END$$
CREATE PROCEDURE test.v9_ix_drop(IN p_lock VARCHAR(8))
BEGIN
    DECLARE v_ix VARCHAR(64) DEFAULT NULL;
    SELECT index_name INTO v_ix FROM information_schema.statistics
     WHERE table_schema = 'test' AND table_name = 'vx_idx_probe'
       AND index_name IN ('ix_label', 'ix_label2') LIMIT 1;
    IF v_ix IS NOT NULL THEN
        CALL test.v9_exec(CONCAT('ALTER TABLE test.vx_idx_probe DROP INDEX ', v_ix, ', ALGORITHM=INPLACE, LOCK=', p_lock));
    END IF;
END$$
CREATE PROCEDURE test.v9_ix_rename()
BEGIN
    DECLARE v_ix VARCHAR(64) DEFAULT NULL;
    SELECT index_name INTO v_ix FROM information_schema.statistics
     WHERE table_schema = 'test' AND table_name = 'vx_idx_probe'
       AND index_name IN ('ix_label', 'ix_label2') LIMIT 1;
    IF v_ix = 'ix_label' THEN
        ALTER TABLE test.vx_idx_probe RENAME INDEX ix_label TO ix_label2, ALGORITHM=INPLACE;
    ELSEIF v_ix = 'ix_label2' THEN
        ALTER TABLE test.vx_idx_probe RENAME INDEX ix_label2 TO ix_label, ALGORITHM=INPLACE;
    END IF;
END$$
-- p_vis: INVISIBLE | VISIBLE, applied to whichever regular index exists.
CREATE PROCEDURE test.v9_ix_visibility(IN p_vis VARCHAR(10))
BEGIN
    DECLARE v_ix VARCHAR(64) DEFAULT NULL;
    SELECT index_name INTO v_ix FROM information_schema.statistics
     WHERE table_schema = 'test' AND table_name = 'vx_idx_probe'
       AND index_name IN ('ix_label', 'ix_label2') LIMIT 1;
    IF v_ix IS NOT NULL THEN
        CALL test.v9_exec(CONCAT('ALTER TABLE test.vx_idx_probe ALTER INDEX ', v_ix, ' ', p_vis, ', ALGORITHM=INPLACE'));
    END IF;
END$$
-- Rename the VECTOR index itself (vk <-> vk_r): metadata-only, so INPLACE.
CREATE PROCEDURE test.v9_vk_rename()
BEGIN
    DECLARE v_ix VARCHAR(64) DEFAULT NULL;
    SELECT index_name INTO v_ix FROM information_schema.statistics
     WHERE table_schema = 'test' AND table_name = 'vx_idx_probe'
       AND index_name IN ('vk', 'vk_r') LIMIT 1;
    IF v_ix = 'vk' THEN
        ALTER TABLE test.vx_idx_probe RENAME INDEX vk TO vk_r, ALGORITHM=INPLACE;
    ELSEIF v_ix = 'vk_r' THEN
        ALTER TABLE test.vx_idx_probe RENAME INDEX vk_r TO vk, ALGORITHM=INPLACE;
    END IF;
END$$
DELIMITER ;

-- ---------------------------------------------------------------------------
-- Family 4: column DDL.  vx_col_probe columns: id, label (renamed
-- label <-> label2), v (renamed v <-> v2, vector index follows it), extra_a
-- (added/dropped).  The DML procedure discovers the current vector column name
-- from INFORMATION_SCHEMA so the DML threads keep working across renames; the
-- one rule that deliberately names `label` literally gets ER_BAD_FIELD_ERROR
-- while it is renamed (expected).
-- ---------------------------------------------------------------------------
DROP TABLE IF EXISTS test.vx_col_probe;
CREATE TABLE test.vx_col_probe (
    id     BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT,
    label  VARCHAR(32),
    v      VECTOR(4) NOT NULL,
    VECTOR KEY vk (v) TYPE hnsw (M = 8)
);
CALL test.seed_vector_table('vx_col_probe', 100, 4);

DELIMITER $$
-- p_alg: INPLACE | COPY | DEFAULT
CREATE PROCEDURE test.v9_col_rename_label(IN p_alg VARCHAR(8))
BEGIN
    DECLARE v_c VARCHAR(64) DEFAULT NULL;
    SELECT column_name INTO v_c FROM information_schema.columns
     WHERE table_schema = 'test' AND table_name = 'vx_col_probe'
       AND column_name IN ('label', 'label2') LIMIT 1;
    IF v_c = 'label' THEN
        CALL test.v9_exec(CONCAT('ALTER TABLE test.vx_col_probe RENAME COLUMN label TO label2, ALGORITHM=', p_alg));
    ELSEIF v_c = 'label2' THEN
        CALL test.v9_exec(CONCAT('ALTER TABLE test.vx_col_probe RENAME COLUMN label2 TO label, ALGORITHM=', p_alg));
    END IF;
END$$
CREATE PROCEDURE test.v9_col_rename_vec(IN p_alg VARCHAR(8))
BEGIN
    DECLARE v_c VARCHAR(64) DEFAULT NULL;
    SELECT column_name INTO v_c FROM information_schema.columns
     WHERE table_schema = 'test' AND table_name = 'vx_col_probe'
       AND column_name IN ('v', 'v2') LIMIT 1;
    IF v_c = 'v' THEN
        CALL test.v9_exec(CONCAT('ALTER TABLE test.vx_col_probe RENAME COLUMN v TO v2, ALGORITHM=', p_alg));
    ELSEIF v_c = 'v2' THEN
        CALL test.v9_exec(CONCAT('ALTER TABLE test.vx_col_probe RENAME COLUMN v2 TO v, ALGORITHM=', p_alg));
    END IF;
END$$
CREATE PROCEDURE test.v9_col_add(IN p_alg VARCHAR(8))
BEGIN
    IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                   WHERE table_schema = 'test' AND table_name = 'vx_col_probe'
                     AND column_name = 'extra_a') THEN
        CALL test.v9_exec(CONCAT('ALTER TABLE test.vx_col_probe ADD COLUMN extra_a INT DEFAULT 0, ALGORITHM=', p_alg));
    END IF;
END$$
CREATE PROCEDURE test.v9_col_drop(IN p_alg VARCHAR(8))
BEGIN
    IF EXISTS (SELECT 1 FROM information_schema.columns
               WHERE table_schema = 'test' AND table_name = 'vx_col_probe'
                 AND column_name = 'extra_a') THEN
        CALL test.v9_exec(CONCAT('ALTER TABLE test.vx_col_probe DROP COLUMN extra_a, ALGORITHM=', p_alg));
    END IF;
END$$
-- p_op: 0 insert, 1 update vector of a random row, 2 delete a random row,
-- else ANN read.  Uses whichever of v / v2 exists right now.
CREATE PROCEDURE test.v9_col_dml(IN p_op INT, IN p_vec VARCHAR(100))
BEGIN
    DECLARE v_c VARCHAR(64) DEFAULT NULL;
    SELECT column_name INTO v_c FROM information_schema.columns
     WHERE table_schema = 'test' AND table_name = 'vx_col_probe'
       AND column_name IN ('v', 'v2') LIMIT 1;
    SET @v9_col_vec = p_vec;
    IF v_c IS NOT NULL THEN
        IF p_op = 0 THEN
            CALL test.v9_exec(CONCAT('INSERT INTO test.vx_col_probe (', v_c, ') VALUES (STRING_TO_VECTOR(@v9_col_vec))'));
        ELSEIF p_op = 1 THEN
            CALL test.v9_exec(CONCAT('UPDATE test.vx_col_probe SET ', v_c, ' = STRING_TO_VECTOR(@v9_col_vec) WHERE id = (SELECT id FROM (SELECT id FROM test.vx_col_probe ORDER BY RAND() LIMIT 1) t)'));
        ELSEIF p_op = 2 THEN
            CALL test.v9_exec('DELETE FROM test.vx_col_probe WHERE id = (SELECT id FROM (SELECT id FROM test.vx_col_probe ORDER BY RAND() LIMIT 1) t)');
        ELSE
            CALL test.v9_exec(CONCAT('SELECT COUNT(*) INTO @v9_col_cnt FROM (SELECT id FROM test.vx_col_probe ORDER BY DISTANCE(', v_c, ', STRING_TO_VECTOR(@v9_col_vec), ''EUCLIDEAN'') LIMIT 3) t'));
        END IF;
    END IF;
END$$
DELIMITER ;

-- ---------------------------------------------------------------------------
-- Family 5: generated columns on the NON-vector columns of a vector table.
-- vx_gen_probe: id, label, n (base column for the generated ones), v + vk.
-- The cycle adds a VIRTUAL and a STORED generated column (+ an index on each),
-- writes through them, asserts they computed right, and drops them again.
-- ---------------------------------------------------------------------------
DROP TABLE IF EXISTS test.vx_gen_probe;
CREATE TABLE test.vx_gen_probe (
    id     BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT,
    label  VARCHAR(32),
    n      INT NOT NULL DEFAULT 0,
    v      VECTOR(4) NOT NULL,
    VECTOR KEY vk (v) TYPE hnsw (M = 8)
);
CALL test.seed_vector_table('vx_gen_probe', 100, 4);
UPDATE test.vx_gen_probe SET n = id MOD 17;

DELIMITER $$
CREATE PROCEDURE test.v9_gcol_reset()
BEGIN
    IF EXISTS (SELECT 1 FROM information_schema.statistics
               WHERE table_schema = 'test' AND table_name = 'vx_gen_probe' AND index_name = 'gi') THEN
        ALTER TABLE test.vx_gen_probe DROP INDEX gi;
    END IF;
    IF EXISTS (SELECT 1 FROM information_schema.statistics
               WHERE table_schema = 'test' AND table_name = 'vx_gen_probe' AND index_name = 'gsi') THEN
        ALTER TABLE test.vx_gen_probe DROP INDEX gsi;
    END IF;
    IF EXISTS (SELECT 1 FROM information_schema.columns
               WHERE table_schema = 'test' AND table_name = 'vx_gen_probe' AND column_name = 'gv') THEN
        ALTER TABLE test.vx_gen_probe DROP COLUMN gv;
    END IF;
    IF EXISTS (SELECT 1 FROM information_schema.columns
               WHERE table_schema = 'test' AND table_name = 'vx_gen_probe' AND column_name = 'gs') THEN
        ALTER TABLE test.vx_gen_probe DROP COLUMN gs;
    END IF;
END$$
-- p_alg for the VIRTUAL column add: INPLACE | COPY | DEFAULT (a STORED column
-- cannot be added INPLACE -- ER_ALTER_OPERATION_NOT_SUPPORTED 1845 -- so that
-- one uses COPY or DEFAULT; the refusal itself has its own rule).
-- One cycle at a time (GET_LOCK); other threads' plain DML on the table runs
-- concurrently with every step.  Leaves two counters, both of which must be 0:
--   @v9_gcol_bad      rows of the WHOLE TABLE (plain scan) whose generated
--                     values disagree with their base column;
--   @v9_gcol_ann_bad  rows RETURNED BY THE ANN QUERY (HNSW read path: vector
--                     index -> clustered record -> generated value) whose
--                     VIRTUAL generated value disagrees with its base column
--                     (PS-11751, fixed in c0f76a5ecf7: now a hard assertion);
--   @v9_gcol_ann_stored_bad  the same for the STORED column (a hard assertion);
--   @v9_gcol_filt_diff  size of the symmetric difference of the id sets of
--                     (ANN WHERE gv > 20) and (ANN WHERE n + n > 20): the same
--                     predicate on the base column must select the same rows
--                     (PS-11751 returned an EMPTY set for the gv form before the fix);
--   @v9_gcol_filt_truth  rows the base-expression form returned (the witness: 0 means
--                     the comparison was vacuous);
--   @v9_gcol_idx_diff  COUNT(*) WHERE gv >= 0 (secondary index gi) minus COUNT(*)
--                     (clustered scan); n >= 0 so every row qualifies.
-- The two are different read paths: the scan never touches the vector index,
-- so a generated value that is only wrong when the row is fetched through the
-- HNSW index (PS-11751: VIRTUAL column returning a stale value) is invisible to
-- @v9_gcol_bad.  @v9_gcol_ann_cnt = number of rows the ANN query returned
-- (the check is vacuous when it is 0).  The comparisons are NULL-safe (<=>): a
-- generated value that reads back as NULL must count as a mismatch, and a plain
-- <> would silently treat it as "not different".
CREATE PROCEDURE test.v9_gcol_cycle(IN p_alg VARCHAR(8), IN p_vec VARCHAR(100))
BEGIN
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        DO RELEASE_LOCK('v9_gcol_cycle');
        RESIGNAL;
    END;
    SET @v9_gcol_bad = 0;
    SET @v9_gcol_ann_bad = 0;
    SET @v9_gcol_ann_stored_bad = 0;
    SET @v9_gcol_filt_diff = 0;
    SET @v9_gcol_filt_truth = 0;
    SET @v9_gcol_idx_diff = 0;
    SET @v9_gcol_ann_cnt = 0;
    IF GET_LOCK('v9_gcol_cycle', 0) = 1 THEN
        CALL test.v9_gcol_reset();
        CALL test.v9_exec(CONCAT('ALTER TABLE test.vx_gen_probe ADD COLUMN gv INT GENERATED ALWAYS AS (n * 2) VIRTUAL, ALGORITHM=', p_alg));
        ALTER TABLE test.vx_gen_probe ADD COLUMN gs INT GENERATED ALWAYS AS (n + 1) STORED, ALGORITHM=COPY;
        ALTER TABLE test.vx_gen_probe ADD INDEX gi (gv), ADD INDEX gsi (gs), ALGORITHM=INPLACE, LOCK=SHARED;
        SET @v9_gcol_vec = p_vec;
        INSERT INTO test.vx_gen_probe (label, n, v) VALUES ('gcol_row', 7, STRING_TO_VECTOR(@v9_gcol_vec)), ('gcol_row', 11, STRING_TO_VECTOR(@v9_gcol_vec));
        UPDATE test.vx_gen_probe SET n = n + 3 WHERE label = 'gcol_row';
        UPDATE test.vx_gen_probe SET v = STRING_TO_VECTOR(@v9_gcol_vec) WHERE id = (SELECT id FROM (SELECT id FROM test.vx_gen_probe ORDER BY RAND() LIMIT 1) t);
        -- Read the generated columns THROUGH the ANN path and compare each value
        -- with its base column (NULL-safe: a stale NULL must count too).  The
        -- LIMIT forces the derived table to materialise, so gv/gs are taken from
        -- the rows the vector index returned.
        SELECT COUNT(*), COALESCE(SUM(NOT (gv <=> n * 2)), 0), COALESCE(SUM(NOT (gs <=> n + 1)), 0)
          INTO @v9_gcol_ann_cnt, @v9_gcol_ann_bad, @v9_gcol_ann_stored_bad
          FROM (SELECT id, n, gv, gs FROM test.vx_gen_probe WHERE gs > 0 ORDER BY DISTANCE(v, STRING_TO_VECTOR(@v9_gcol_vec), 'EUCLIDEAN') LIMIT 30) t;
        -- The table holds at least the two rows inserted above, so no rows from
        -- the ANN search is a wrong answer, not "nothing differed".
        IF @v9_gcol_ann_cnt = 0 THEN
            SET @v9_gcol_ann_bad = 1, @v9_gcol_ann_stored_bad = 1;
        END IF;
        -- The same predicate on the generated column and on its base expression
        -- (written n + n, NOT n * 2: when gv is indexed the optimizer rewrites a
        -- predicate matching the generated expression into gv itself, which would
        -- make both sides read the same wrong value)
        -- must select the same rows from the ANN search (one statement, so both
        -- subqueries read one snapshot).
        WITH a AS (SELECT id FROM test.vx_gen_probe WHERE gv > 20 ORDER BY DISTANCE(v, STRING_TO_VECTOR(@v9_gcol_vec), 'EUCLIDEAN') LIMIT 30),
             b AS (SELECT id FROM test.vx_gen_probe WHERE n + n > 20 ORDER BY DISTANCE(v, STRING_TO_VECTOR(@v9_gcol_vec), 'EUCLIDEAN') LIMIT 30)
        SELECT (SELECT COUNT(*) FROM a WHERE id NOT IN (SELECT id FROM b)) + (SELECT COUNT(*) FROM b WHERE id NOT IN (SELECT id FROM a)),
               (SELECT COUNT(*) FROM b)
          INTO @v9_gcol_filt_diff, @v9_gcol_filt_truth;
        -- Secondary index on the virtual column vs the clustered scan.
        SELECT (SELECT COUNT(*) FROM test.vx_gen_probe WHERE gv >= 0) - (SELECT COUNT(*) FROM test.vx_gen_probe) INTO @v9_gcol_idx_diff;
        SELECT COUNT(*) INTO @v9_gcol_bad FROM test.vx_gen_probe WHERE NOT (gv <=> n * 2) OR NOT (gs <=> n + 1);
        CALL test.v9_gcol_reset();
        DO RELEASE_LOCK('v9_gcol_cycle');
    END IF;
END$$
DELIMITER ;

-- ---------------------------------------------------------------------------
-- Family 5b: generated columns that are part of the table from the start, in the
-- three shapes the cycle above never builds (it always ADDs an indexed virtual
-- column to a table that already has its vector index).  Probed on 2026-10-06:
-- PS-11751 (a VIRTUAL generated column reads back wrong through the HNSW index)
-- reproduced for every VIRTUAL variant (2026-10-06); the fix c0f76a5ecf7 was checked in all of them on 2026-10-21.
--   vx_gcd_idx    gv VIRTUAL indexed (gi), gl VIRTUAL over a string, gs STORED
--   vx_gcd_noidx  the same, no index on gv
--   vx_gcd_late   the same, vector key ADDed AFTER the generated columns exist
-- Nothing here is dropped or re-added, so reads never hit "unknown column".
-- ---------------------------------------------------------------------------
DROP TABLE IF EXISTS test.vx_gcd_idx;
CREATE TABLE test.vx_gcd_idx (
    id     BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT,
    label  VARCHAR(32),
    n      INT NOT NULL DEFAULT 0,
    v      VECTOR(4) NOT NULL,
    gv     INT GENERATED ALWAYS AS (n * 2) VIRTUAL,
    gl     VARCHAR(40) GENERATED ALWAYS AS (UPPER(label)) VIRTUAL,
    gs     INT GENERATED ALWAYS AS (n + 1) STORED,
    KEY gi (gv),
    VECTOR KEY vk (v) TYPE hnsw (M = 8)
);
DROP TABLE IF EXISTS test.vx_gcd_noidx;
CREATE TABLE test.vx_gcd_noidx (
    id     BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT,
    label  VARCHAR(32),
    n      INT NOT NULL DEFAULT 0,
    v      VECTOR(4) NOT NULL,
    gv     INT GENERATED ALWAYS AS (n * 2) VIRTUAL,
    gl     VARCHAR(40) GENERATED ALWAYS AS (UPPER(label)) VIRTUAL,
    gs     INT GENERATED ALWAYS AS (n + 1) STORED,
    VECTOR KEY vk (v) TYPE hnsw (M = 8)
);
DROP TABLE IF EXISTS test.vx_gcd_late;
CREATE TABLE test.vx_gcd_late (
    id     BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT,
    label  VARCHAR(32),
    n      INT NOT NULL DEFAULT 0,
    v      VECTOR(4) NOT NULL,
    gv     INT GENERATED ALWAYS AS (n * 2) VIRTUAL,
    gl     VARCHAR(40) GENERATED ALWAYS AS (UPPER(label)) VIRTUAL,
    gs     INT GENERATED ALWAYS AS (n + 1) STORED
);
CALL test.seed_vector_table('vx_gcd_idx', 100, 4);
CALL test.seed_vector_table('vx_gcd_noidx', 100, 4);
CALL test.seed_vector_table('vx_gcd_late', 100, 4);
UPDATE test.vx_gcd_idx SET n = id MOD 17;
UPDATE test.vx_gcd_noidx SET n = id MOD 17;
UPDATE test.vx_gcd_late SET n = id MOD 17;
ALTER TABLE test.vx_gcd_late ADD VECTOR KEY vk (v) TYPE hnsw (M = 8);

-- ---------------------------------------------------------------------------
-- Family 9: optimizer shapes on the PS-11212 optimizer (vx_opt_a / vx_opt_b).
-- ~40 rows each, so LIMIT values around 20..60 straddle the table size, which is
-- where the optimizer's "LIMIT < table_records" heuristic flips between the
-- vector index and a scan + sort; each has secondary indexes (kk, cc) so range,
-- ref and index-merge candidates exist next to the vector key.
-- ---------------------------------------------------------------------------
DROP TABLE IF EXISTS test.vx_opt_a;
CREATE TABLE test.vx_opt_a (
    id     BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT,
    k      INT NOT NULL DEFAULT 0,
    c      INT NOT NULL DEFAULT 0,
    label  VARCHAR(16),
    v      VECTOR(4) NOT NULL,
    KEY kk (k), KEY cc (c),
    VECTOR KEY vk (v) TYPE hnsw (M = 8)
);
DROP TABLE IF EXISTS test.vx_opt_b;
CREATE TABLE test.vx_opt_b LIKE test.vx_opt_a;
CALL test.seed_vector_table('vx_opt_a', 40, 4);
CALL test.seed_vector_table('vx_opt_b', 40, 4);
UPDATE test.vx_opt_a SET k = id MOD 7, c = id MOD 11;
UPDATE test.vx_opt_b SET k = id MOD 5, c = id MOD 13;
ANALYZE TABLE test.vx_opt_a, test.vx_opt_b;

-- ---------------------------------------------------------------------------
-- Family 10: LARGER tables (vx_big_a / vx_big_b, 4000 rows each, 4 dims uniform in
-- [-100,100], the same distribution the grammar's query vectors use), so LIMIT is
-- well below the table size and the vector index -- not a scan -- answers almost
-- every ANN query; plus test.v10_churn: DROP + re-ADD of the vector key with a
-- varied M and algorithm, one churn per table at a time (GET_LOCK), self-healing
-- (drops only if present, always re-adds, so a failed ADD is repaired by the next call).
-- ---------------------------------------------------------------------------
SET SESSION cte_max_recursion_depth = 5000;
DROP TABLE IF EXISTS test.vx_big_a;
CREATE TABLE test.vx_big_a (
    id     BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT,
    k      INT NOT NULL DEFAULT 0,
    c      INT NOT NULL DEFAULT 0,
    label  VARCHAR(16),
    v      VECTOR(4) NOT NULL,
    KEY kk (k), KEY cc (c),
    VECTOR KEY vk (v) TYPE hnsw (M = 16)
);
DROP TABLE IF EXISTS test.vx_big_b;
CREATE TABLE test.vx_big_b LIKE test.vx_big_a;
INSERT INTO test.vx_big_a (k, c, label, v)
WITH RECURSIVE seq(n) AS (SELECT 1 UNION ALL SELECT n + 1 FROM seq WHERE n < 4000)
SELECT n MOD 23, n MOD 31, CONCAT('b', n),
       STRING_TO_VECTOR(CONCAT('[', ROUND(RAND() * 200 - 100, 4), ',', ROUND(RAND() * 200 - 100, 4), ',',
                                    ROUND(RAND() * 200 - 100, 4), ',', ROUND(RAND() * 200 - 100, 4), ']'))
FROM seq;
INSERT INTO test.vx_big_b (k, c, label, v)
WITH RECURSIVE seq(n) AS (SELECT 1 UNION ALL SELECT n + 1 FROM seq WHERE n < 4000)
SELECT n MOD 17, n MOD 29, CONCAT('b', n),
       STRING_TO_VECTOR(CONCAT('[', ROUND(RAND() * 200 - 100, 4), ',', ROUND(RAND() * 200 - 100, 4), ',',
                                    ROUND(RAND() * 200 - 100, 4), ',', ROUND(RAND() * 200 - 100, 4), ']'))
FROM seq;
ANALYZE TABLE test.vx_big_a, test.vx_big_b;

DELIMITER $$
CREATE PROCEDURE test.v10_churn(IN p_tbl VARCHAR(64), IN p_m INT, IN p_alg VARCHAR(8))
BEGIN
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        DO RELEASE_LOCK(CONCAT('v10_churn_', p_tbl));
        RESIGNAL;
    END;
    IF GET_LOCK(CONCAT('v10_churn_', p_tbl), 0) = 1 THEN
        IF EXISTS (SELECT 1 FROM information_schema.statistics
                   WHERE table_schema = 'test' AND table_name = p_tbl AND index_name = 'vk') THEN
            CALL test.v9_exec(CONCAT('ALTER TABLE test.', p_tbl, ' DROP KEY vk'));
        END IF;
        CALL test.v9_exec(CONCAT('ALTER TABLE test.', p_tbl, ' ADD VECTOR KEY vk (v) TYPE hnsw (M = ', p_m,
                                 '), ALGORITHM=', p_alg));
        DO RELEASE_LOCK(CONCAT('v10_churn_', p_tbl));
    END IF;
END$$
DELIMITER ;

-- ---------------------------------------------------------------------------
-- Family 11: DATA-SHAPE fuzzing -- vx_dup_a / vx_dup_b start with 6 distinct vectors x 7 exact
-- copies (42 rows), plus the grammar's duplicate / identical / zero / near-duplicate inserts,
-- copies of existing vectors, mass UPDATE to one vector, DELETE all / TRUNCATE and re-insert.
-- Every other table in this kit holds random floats (collision probability ~0), so a graph
-- built from clusters of IDENTICAL vectors (PS-11780: the graph disconnects and the index
-- returns one cluster's worth of rows) was never reachable by the fuzzer.
-- ---------------------------------------------------------------------------
DROP TABLE IF EXISTS test.vx_dup_a;
CREATE TABLE test.vx_dup_a (
    id     BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT,
    k      INT NOT NULL DEFAULT 0,
    label  VARCHAR(16),
    v      VECTOR(4) NOT NULL,
    KEY kk (k),
    VECTOR KEY vk (v) TYPE hnsw (M = 8)
);
DROP TABLE IF EXISTS test.vx_dup_b;
CREATE TABLE test.vx_dup_b LIKE test.vx_dup_a;
INSERT INTO test.vx_dup_a (k, label, v)
WITH RECURSIVE seq(n) AS (SELECT 0 UNION ALL SELECT n + 1 FROM seq WHERE n < 41)
SELECT n MOD 6, CONCAT('d', n MOD 6),
       STRING_TO_VECTOR(ELT(1 + n MOD 6, '[1,0,0,0]', '[0,1,0,0]', '[0,0,1,0]', '[0,0,0,1]', '[1,1,0,0]', '[0,0,0,0]'))
FROM seq;
INSERT INTO test.vx_dup_b (k, label, v)
WITH RECURSIVE seq(n) AS (SELECT 0 UNION ALL SELECT n + 1 FROM seq WHERE n < 41)
SELECT n MOD 4, CONCAT('e', n MOD 6),
       STRING_TO_VECTOR(ELT(1 + n MOD 6, '[5,5,5,5]', '[5,5,5,5]', '[-5,0,0,0]', '[0,-5,0,0]', '[5,5,5,5]', '[100,0,0,0]'))
FROM seq;
ANALYZE TABLE test.vx_dup_a, test.vx_dup_b;

-- ---------------------------------------------------------------------------
-- Family 6: FULLTEXT + VECTOR on one table.  vx_fts_probe starts with NEITHER
-- index (state S0); id, label, body (text for MATCH), v.  Shape of the open
-- ddl0loader.cc "stage != nullptr" crash: both indexes added in ONE ALTER.
-- The _BUG rules (run standalone via --redefine, see
-- vector_index_hnsw_ftvec_bug.yy) use the combined procedures; the default mix
-- only uses the separate-statements cycle.
-- ---------------------------------------------------------------------------
DROP TABLE IF EXISTS test.vx_fts_probe;
CREATE TABLE test.vx_fts_probe (
    id     BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT,
    label  VARCHAR(32),
    body   VARCHAR(200),
    v      VECTOR(4) NOT NULL
);
CALL test.seed_vector_table('vx_fts_probe', 100, 4);
UPDATE test.vx_fts_probe SET body = CONCAT('alpha beta word', id MOD 7, ' gamma', id MOD 3);

DELIMITER $$
-- Back to S0 from any state (drops whichever of ft / vk exist, one ALTER).
CREATE PROCEDURE test.v9_ftvec_normalize()
BEGIN
    DECLARE v_ft INT DEFAULT 0;
    DECLARE v_vk INT DEFAULT 0;
    SELECT COUNT(*) INTO v_ft FROM information_schema.statistics WHERE table_schema = 'test' AND table_name = 'vx_fts_probe' AND index_name = 'ft';
    SELECT COUNT(*) INTO v_vk FROM information_schema.statistics WHERE table_schema = 'test' AND table_name = 'vx_fts_probe' AND index_name = 'vk';
    IF v_ft > 0 AND v_vk > 0 THEN
        ALTER TABLE test.vx_fts_probe DROP INDEX ft, DROP INDEX vk;
    ELSEIF v_ft > 0 THEN
        ALTER TABLE test.vx_fts_probe DROP INDEX ft;
    ELSEIF v_vk > 0 THEN
        ALTER TABLE test.vx_fts_probe DROP INDEX vk;
    END IF;
END$$
-- Combined add: ADD FULLTEXT + ADD VECTOR KEY in ONE ALTER.  p_order 0 =
-- FULLTEXT first, 1 = VECTOR first.  Only acts from S0 (so concurrent callers
-- are clean no-ops / duplicate-key refusals).
CREATE PROCEDURE test.v9_ftvec_combined_add(IN p_order INT)
BEGIN
    IF NOT EXISTS (SELECT 1 FROM information_schema.statistics
                   WHERE table_schema = 'test' AND table_name = 'vx_fts_probe'
                     AND index_name IN ('ft', 'vk')) THEN
        IF p_order = 0 THEN
            ALTER TABLE test.vx_fts_probe ADD FULLTEXT KEY ft (body), ADD VECTOR KEY vk (v) TYPE hnsw (M = 8);
        ELSE
            ALTER TABLE test.vx_fts_probe ADD VECTOR KEY vk (v) TYPE hnsw (M = 8), ADD FULLTEXT KEY ft (body);
        END IF;
    END IF;
END$$
-- Combined drop: both indexes in ONE ALTER (only if both exist).
CREATE PROCEDURE test.v9_ftvec_combined_drop()
BEGIN
    IF EXISTS (SELECT 1 FROM information_schema.statistics
               WHERE table_schema = 'test' AND table_name = 'vx_fts_probe' AND index_name = 'ft')
       AND EXISTS (SELECT 1 FROM information_schema.statistics
               WHERE table_schema = 'test' AND table_name = 'vx_fts_probe' AND index_name = 'vk') THEN
        ALTER TABLE test.vx_fts_probe DROP INDEX ft, DROP INDEX vk;
    END IF;
END$$
-- Safe variant: SEPARATE statements.  S0 -> ft -> ft+vk -> ft -> S0 ... (the last call does both drops, one statement each)
-- Each step is guarded by what exists AND single-instance (GET_LOCK, 0 s wait;
-- a second caller is a clean no-op), because two threads racing the same step
-- only produce duplicate-key / multiple-vector-index refusals (measured: ~2/3
-- of unguarded calls at 4 threads).  The MATCH / ANN readers and the DML on the
-- table are not blocked by the lock.
CREATE PROCEDURE test.v9_ftvec_separate_step()
BEGIN
    DECLARE v_ft INT DEFAULT 0;
    DECLARE v_vk INT DEFAULT 0;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        DO RELEASE_LOCK('v9_ftvec_separate_step');
        RESIGNAL;
    END;
    IF GET_LOCK('v9_ftvec_separate_step', 0) = 1 THEN
        SELECT COUNT(*) INTO v_ft FROM information_schema.statistics WHERE table_schema = 'test' AND table_name = 'vx_fts_probe' AND index_name = 'ft';
        SELECT COUNT(*) INTO v_vk FROM information_schema.statistics WHERE table_schema = 'test' AND table_name = 'vx_fts_probe' AND index_name = 'vk';
        IF v_ft = 0 AND v_vk = 0 THEN
            ALTER TABLE test.vx_fts_probe ADD FULLTEXT KEY ft (body);
        ELSEIF v_ft > 0 AND v_vk = 0 THEN
            ALTER TABLE test.vx_fts_probe ADD VECTOR KEY vk (v) TYPE hnsw (M = 8);
        ELSEIF v_ft > 0 AND v_vk > 0 THEN
            ALTER TABLE test.vx_fts_probe DROP INDEX vk;
            ALTER TABLE test.vx_fts_probe DROP INDEX ft;
        ELSE
            ALTER TABLE test.vx_fts_probe DROP INDEX vk;
        END IF;
        DO RELEASE_LOCK('v9_ftvec_separate_step');
    END IF;
END$$
DELIMITER ;

-- ---------------------------------------------------------------------------
-- Family 7 (ddl::Builder option dimensions): off-page storage probes.
--   vx_offpage_probe: long TEXT-ish body (off-page BLOB columns) next to a
--     small vector -- exercises Builder::copy_blobs on every table rebuild.
--   vx_offpage_vec: VECTOR(3000) = 12000 bytes per value, stored off-page
--     itself (mtr vector_offpage) -- the rebuild reads vectors back from records.
-- ---------------------------------------------------------------------------
DROP TABLE IF EXISTS test.vx_offpage_probe;
CREATE TABLE test.vx_offpage_probe (
    id     BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT,
    label  VARCHAR(32),
    body   LONGTEXT,
    v      VECTOR(4) NOT NULL,
    VECTOR KEY vk (v) TYPE hnsw (M = 8)
);
CALL test.seed_vector_table('vx_offpage_probe', 30, 4);
UPDATE test.vx_offpage_probe SET body = REPEAT('X', 5000 + id * 700);

DROP TABLE IF EXISTS test.vx_offpage_vec;
CREATE TABLE test.vx_offpage_vec (
    id     BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT,
    label  VARCHAR(32),
    v      VECTOR(3000) NOT NULL,
    VECTOR KEY vk (v) TYPE hnsw (M = 8)
);
INSERT INTO test.vx_offpage_vec (label, v) VALUES
  ('row', STRING_TO_VECTOR(CONCAT('[', REPEAT('1,', 2999), '1]'))),
  ('row', STRING_TO_VECTOR(CONCAT('[', REPEAT('2,', 2999), '2]'))),
  ('row', STRING_TO_VECTOR(CONCAT('[', REPEAT('3,', 2999), '3]'))),
  ('row', STRING_TO_VECTOR(CONCAT('[', REPEAT('4,', 2999), '4]'))),
  ('row', STRING_TO_VECTOR(CONCAT('[', REPEAT('5,', 2999), '5]'))),
  ('row', STRING_TO_VECTOR(CONCAT('[', REPEAT('6,', 2999), '6]')));

-- vx_scale_probe: a 384-dim table small enough to be REBUILT (INPLACE, COPY,
-- OPTIMIZE) from the grammar -- a COPY rebuild goes through the graph row by
-- row (~3 s per 120 rows on this debug build, measured), so rebuilding the
-- 3000-row vidx_scale would blow QueryTimeout and stall every other thread.
DROP TABLE IF EXISTS test.vx_scale_probe;
CREATE TABLE test.vx_scale_probe (
    id     BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT,
    label  VARCHAR(32),
    v      VECTOR(384) NOT NULL,
    VECTOR KEY vk (v) TYPE hnsw (M = 16)
);
CALL test.seed_vector_table('vx_scale_probe', 80, 384);

-- Family 13: vx_hd -- a 128-dimensional table (1500 rows, uniform in [-1,1]) for the high-dimension recall
-- oracle.  HNSW is trivially accurate on the 4-d tables used everywhere else, so recall and the ef_search
-- trade-off only become visible here (measured on 3000 rows: recall@10 about 0.85 at the default ef_search,
-- 0.998 at ef_search=200).  Only ever touched by dml_hd_dml and ann_hd_recall_oracle; never rebuilt (a
-- 128-d rebuild is slow on a debug build).
DROP TABLE IF EXISTS test.vx_hd;
CREATE TABLE test.vx_hd (
    id     BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT,
    label  VARCHAR(32),
    v      VECTOR(128) NOT NULL,
    VECTOR KEY vk (v) TYPE hnsw (M = 16)
);
CALL test.seed_vector_table('vx_hd', 1500, 128);

DROP PROCEDURE test.seed_vector_table;
