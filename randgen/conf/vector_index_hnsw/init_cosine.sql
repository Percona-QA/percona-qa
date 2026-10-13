-- Standalone init for the COSINE family (mix_cosine.yy); PS-11618 "Support COSINE distance for Vector Indexes".
-- Use with --skip-gendata --post-gendata-sql=conf/vector_index_hnsw/init_cosine.sql ; it touches none of the other kit tables.
--
--   vx_cos     4-d, VECTOR KEY ... TYPE hnsw (M = 8, metric = cosine), 800 non-zero random rows (label 'seed'), cap 2000
--   vx_cos_l2  the SAME 800 vectors with the default (euclidean) index, for the "a metric the index does not serve" checks
--
-- Cosine is undefined on a zero vector, so every vector here is non-zero (the server refuses a zero vector: error 7043).
-- Refusals are asserted from the per-thread error counter (performance_schema.events_errors_summary_by_thread_by_error,
-- error 7043 raised for MY statement) plus a row count: a stored-procedure handler cannot catch 7043, so errno capture
-- through a procedure does not work.
SET SESSION cte_max_recursion_depth = 5000;

DROP TABLE IF EXISTS test.vx_cos;
CREATE TABLE test.vx_cos (
    id     BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT,
    label  VARCHAR(8) NOT NULL,
    v      VECTOR(4) NOT NULL,
    VECTOR KEY vk (v) TYPE hnsw (M = 8, metric = cosine)
);
DROP TABLE IF EXISTS test.vx_cos_l2;
CREATE TABLE test.vx_cos_l2 (
    id     BIGINT UNSIGNED PRIMARY KEY,
    label  VARCHAR(8) NOT NULL,
    v      VECTOR(4) NOT NULL,
    VECTOR KEY vk (v) TYPE hnsw (M = 8)
);
INSERT INTO test.vx_cos (label, v)
WITH RECURSIVE seq(n) AS (SELECT 1 UNION ALL SELECT n + 1 FROM seq WHERE n < 800)
SELECT 'seed', STRING_TO_VECTOR(CONCAT('[', ROUND(RAND() * 200 - 100, 4) + 0.01, ',', ROUND(RAND() * 200 - 100, 4), ',',
                                             ROUND(RAND() * 200 - 100, 4), ',', ROUND(RAND() * 200 - 100, 4), ']'))
FROM seq;
INSERT INTO test.vx_cos_l2 (id, label, v) SELECT id, label, v FROM test.vx_cos;

ANALYZE TABLE test.vx_cos, test.vx_cos_l2;
