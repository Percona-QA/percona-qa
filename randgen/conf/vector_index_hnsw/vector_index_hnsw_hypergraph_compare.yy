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

# ---------------------------------------------------------------------------
# Percona vs Percona: hypergraph_optimizer=off vs =on, same binary, same
# schema/data (conf/vector_index_hnsw/init_vectors_hnsw_compare.sql -- a
# deterministic, literal-value fixture, NOT init_vectors_hnsw.sql: that one
# seeds via SQL-side RAND(), which is per-connection non-deterministic --
# confirmed live RAND(same_seed) reproduces its own value but later unseeded
# RAND() calls in the same session still diverge across connections, so the
# two server instances would silently hold different vector data and every
# comparison below would be noise, not signal), diffed with RQG's native
# two-server ResultsetComparator.
#
# Purpose: conf/vector_index_hnsw/vector_index_hnsw.yy's hypergraph_explain_check
# and the manual EXPLAIN spot-checks earlier in this session only confirmed
# hypergraph *falls back* to a table scan for vector_ann queries (a
# performance characterization, not a correctness one) -- they never diffed
# actual result sets across many random queries. This grammar does that.
#
# Both servers are the identical Percona binary/branch; the ONLY difference
# is optimizer_switch, set at startup via --mysqld2='--optimizer_switch=
# hypergraph_optimizer=on' (server 1 keeps the default, off). No
# /*executorN ... */ dialect tags are needed -- same SQL text, same server
# product, so the plain GenTest::Validator::ResultsetComparator applies (not
# the CrossDB fork, which exists for genuinely different dialects/products).
#
# Deliberately restricted to shapes whose ANSWER is not allowed to depend on
# which access path computed it -- i.e., nothing that is inherently
# approximate:
#
#   - Equality lookup on the indexed column (WHERE v = const) -- since
#     PS-11212, both sides table-scan this; before that fix this was
#     PS-11581 (broken ref lookup) and, per this session's later ASan work,
#     the SAME root cause as a genuine heap-buffer-overflow crash. A mismatch
#     here on the current branch would be a serious regression.
#   - DISTANCE() as a plain projected/computed value, all four metrics, both
#     dimension tiers (vidx_small=4d SSE tier, vidx_scale=384d AVX2 tier).
#   - Aggregates over the raw vector column (COUNT(v), COUNT(DISTINCT v)).
#   - Raw ORDER BY/GROUP BY/DISTINCT on the column itself (byte-order, not
#     vector-space distance -- no approximation involved either way).
#   - LEFT JOIN / nested-join shapes with a WHERE filter but no
#     distance-based ORDER BY/LIMIT.
#   - The "must fallback" shapes from vector_index_hnsw.yy (DESC, no LIMIT,
#     unindexable metric, WHERE DISTANCE(...) <= X) -- both servers already
#     take an exact scan for these regardless of hypergraph, so they're a
#     built-in sanity check that the harness itself isn't the source of any
#     divergence found elsewhere in this file.
#
# Deliberately EXCLUDED: ann_query_small/_scale/_filtered/_reversed_args
# (ORDER BY DISTANCE(...) LIMIT n against the index). Server 1
# (hypergraph=off) answers these approximately via the HNSW graph; server 2
# (hypergraph=on) always takes an exact full scan for them. A mismatch there
# is expected (that's what "recall < 100%" means, already characterized by
# recall_check_small on a single server) and would drown out real findings
# under ResultsetComparator's strict raw-equality model. If a two-server
# recall cross-check is wanted later, it needs a qualitative/overlap
# validator, not ResultsetComparator -- not built here, flagged for later.
#
# Read-only against the static seed from init_vectors_hnsw.sql -- no DML/DDL
# in this grammar, on purpose: mutating rows independently on two servers
# reintroduces exactly the kind of run-to-run divergence (HNSW graphs are
# non-reproducible per the design doc's N6) this grammar exists to rule out
# as a confound. --threads=1 is required for the same reason
# vector_distance_compare.yy recommends it: timing-based false positives on
# a multi-threaded diff are not worth the noise for a correctness check.
# ---------------------------------------------------------------------------

query:
	dml_vector_eq_lookup_check |
	dml_vector_eq_lookup_existing_value_check |
	dml_vector_distance_projected_check |
	dml_vector_aggregate_check |
	dml_vector_raw_ordering_check |
	dml_vector_join_check |
	dml_vector_must_fallback_check |
	dml_vector_multikey_orderby_check |
	dml_vector_filtered_exact_check |
	dml_vector_join_distance_filter_check |
	dml_vector_hint_noindex_check |
	dml_vector_secondary_index_check |
	dml_vector_eqref_join_check |
	dml_vector_stats_boundary_check |
	dml_vector_null_query_count_check ;

dml_vector_eq_lookup_check:
	SELECT id FROM vidx_small WHERE v = STRING_TO_VECTOR(_vec4) |
	SELECT id FROM vidx_small IGNORE INDEX (vk_small) WHERE v = STRING_TO_VECTOR(_vec4) |
	SELECT id FROM vidx_scale WHERE v = STRING_TO_VECTOR(_vec384) |
	SELECT id FROM vidx_scale IGNORE INDEX (vk_scale) WHERE v = STRING_TO_VECTOR(_vec384) ;

# Positive control: dml_vector_eq_lookup_check above uses fully random query
# vectors, which (at float precision) essentially never exactly equal any
# stored row -- both sides return empty regardless of whether ref/eq_ref
# lookup against the vector index is broken (PS-11581's mechanism), so that
# rule alone has ~zero power to detect it.
#
# A first attempt at fixing this used a user variable (SELECT @v_probe := v
# ... ; SELECT ... WHERE v = @v_probe) to carry an EXISTING row's exact
# stored bytes without a lossy STRING_TO_VECTOR/VECTOR_TO_STRING text round
# trip. That failed differently than expected: a plain user variable does
# not carry the VECTOR type, so `v = @v_probe` raises ER_WRONG_ARGUMENTS
# (1210, "Incorrect arguments to =") on BOTH servers identically -- and
# since that error code is mapped to STATUS_SEMANTIC_ERROR (this session's
# earlier %err2type fix in GenTest::Executor::MySQL), ResultsetComparator's
# own STATUS_WONT_HANDLE guard for STATUS_SEMANTIC_ERROR silently skips the
# comparison entirely. It never actually validated anything -- confirmed
# live by hand on this exact branch/data before trusting it.
#
# Fixed by comparing VECTOR to VECTOR directly via a self-join instead of a
# variable -- both sides of `=` stay properly typed, so no user-variable
# type gap. Confirmed live on this pre-PS-11212 branch: `a.v = b.v WHERE
# b.id = 1` picks "Index lookup on a using vk_small" and returns EMPTY;
# `a IGNORE INDEX (vk_small)` on the identical query correctly returns
# id=1. That live confirmation is the actual positive control -- it proves
# this harness/data/rule combination CAN detect a known real bug before
# trusting a "zero mismatches" result on any of this file's other rules.
# The probed id is a fixed literal (id=1, present in both tables from the
# deterministic seed), not ORDER BY RAND() LIMIT 1 -- RAND() is evaluated
# independently per connection, so a random pick could land on a genuinely
# different row on each server even though the underlying data is
# identical, which would be a false-positive mismatch of this rule's own
# making, not a real one.
dml_vector_eq_lookup_existing_value_check:
	SELECT a.id FROM vidx_small a, vidx_small b WHERE b.id = 1 AND a.v = b.v |
	SELECT a.id FROM vidx_scale a, vidx_scale b WHERE b.id = 1 AND a.v = b.v ;

dml_vector_distance_projected_check:
	SELECT id, DISTANCE(v, STRING_TO_VECTOR(_vec4), 'euclidean') FROM vidx_small ORDER BY id LIMIT 20 |
	SELECT id, DISTANCE(v, STRING_TO_VECTOR(_vec4), 'cosine') FROM vidx_small ORDER BY id LIMIT 20 |
	SELECT id, DISTANCE(v, STRING_TO_VECTOR(_vec4), 'manhattan') FROM vidx_small ORDER BY id LIMIT 20 |
	SELECT id, DISTANCE(v, STRING_TO_VECTOR(_vec4), 'dot') FROM vidx_small ORDER BY id LIMIT 20 |
	SELECT id, DISTANCE(v, STRING_TO_VECTOR(_vec384), 'euclidean') FROM vidx_scale ORDER BY id LIMIT 20 |
	SELECT id, DISTANCE(v, STRING_TO_VECTOR(_vec384), 'cosine') FROM vidx_scale ORDER BY id LIMIT 20 |
	SELECT id, DISTANCE(v, STRING_TO_VECTOR(_vec384), 'manhattan') FROM vidx_scale ORDER BY id LIMIT 20 |
	SELECT id, DISTANCE(v, STRING_TO_VECTOR(_vec384), 'dot') FROM vidx_scale ORDER BY id LIMIT 20 ;

dml_vector_aggregate_check:
	SELECT COUNT(v) FROM vidx_small |
	SELECT COUNT(DISTINCT v) FROM vidx_small |
	SELECT COUNT(v) FROM vidx_scale |
	SELECT COUNT(DISTINCT v) FROM vidx_scale ;

dml_vector_raw_ordering_check:
	SELECT id FROM vidx_small ORDER BY v LIMIT 20 |
	SELECT v, COUNT(*) FROM vidx_small GROUP BY v ORDER BY v LIMIT 20 |
	SELECT DISTINCT v FROM vidx_small ORDER BY v LIMIT 20 ;

dml_vector_join_check:
	SELECT s.id, s.label FROM vidx_small s JOIN vidx_small t ON s.id = t.id WHERE s.label LIKE 'row%' ORDER BY s.id LIMIT 20 |
	SELECT s.id FROM vidx_small s LEFT JOIN vidx_scale x ON s.id = x.id WHERE s.label LIKE 'row%' ORDER BY s.id LIMIT 20 ;

dml_vector_must_fallback_check:
	SELECT id, label FROM vidx_small ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') DESC LIMIT 20 |
	SELECT id, label FROM vidx_small ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') |
	SELECT id, label FROM vidx_small ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'COSINE') LIMIT 20 |
	SELECT id, label FROM vidx_small WHERE DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') <= 50 ORDER BY id ;

_vec4:
	{ "'[" . join(',', map { sprintf('%.4f', ((($prng->uint16(0, 65535) * 65536 + $prng->uint16(0, 65535)) / 4294967296)*200)-100) } (1..4)) . "]'" } ;

_vec384:
	{ "'[" . join(',', map { sprintf('%.6f', ((($prng->uint16(0, 65535) * 65536 + $prng->uint16(0, 65535)) / 4294967296)*2)-1) } (1..384)) . "]'" } ;

# ---------------------------------------------------------------------------
# Added 2026-09-30, after reading PS-11212's actual source diff (see
# project_hnsw_optimizer_decision_points memory) rather than just the
# shipped mtr test -- translations of the same 8 gaps added to the main
# vector_index_hnsw.yy grammar, into this file's two-server comparison
# style (plain SELECT, no /* Validate */ self-assertion -- the comparator
# diffs the raw result set between the two servers directly). DDL-only
# gaps from that list (PK-requirement refusals, standalone CREATE VECTOR
# INDEX) are deliberately NOT duplicated here -- they have no hypergraph
# interaction at all (same refusal regardless of optimizer_switch), so a
# two-server diff adds nothing a single-server rule doesn't already cover.
#
# Every rule below uses its own small, well-separated (anchor-style)
# dataset rather than the dense random cloud in vidx_small/vidx_scale --
# recall must be 100% for both sides to agree, which only holds reliably
# on well-separated data (section 17), matching this file's own existing
# convention (dml_vector_eq_lookup_existing_value_check's id=1 anchor row).
# ---------------------------------------------------------------------------

# Gate 1 disqualifies a compound ORDER BY (DISTANCE(...) is only one of
# several sort keys) from ANN routing entirely -- confirmed live this falls
# back to a table scan under the traditional optimizer too, not just under
# hypergraph, so both sides take the exact path here regardless of the
# switch. A genuinely new cross-check versus dml_vector_must_fallback_check
# above (different disqualifying condition, not DESC/no-LIMIT/wrong-metric).
dml_vector_multikey_orderby_check:
	SELECT id, label FROM vidx_small ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN'), id LIMIT 20 ;

# Filtered ANN where the matching set is smaller than LIMIT -- both sides
# must return exactly the 1 available anchor_1 row, not error, not return
# fewer/more. Deterministic because the filter itself (label = 'anchor_1')
# already narrows to one specific, well-separated point.
dml_vector_filtered_exact_check:
	SELECT id FROM vidx_small WHERE label = 'anchor_1' ORDER BY DISTANCE(v, STRING_TO_VECTOR('[100,0,0,0]'), 'EUCLIDEAN') LIMIT 5 ;

# Join with a per-side DISTANCE(...) <= X filter on each side -- own tiny
# well-separated dataset (not vidx_small's dense cloud) so the filter's
# selectivity is deterministic and identical on both servers.
dml_vector_join_distance_filter_check:
	DROP TABLE IF EXISTS jdf_cmp ; CREATE TABLE jdf_cmp ( id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL, VECTOR KEY vk (v) TYPE hnsw (M = 8) ) ; INSERT INTO jdf_cmp VALUES (1,STRING_TO_VECTOR('[100,0,0,0]')),(2,STRING_TO_VECTOR('[0,100,0,0]')),(3,STRING_TO_VECTOR('[0,0,100,0]')),(4,STRING_TO_VECTOR('[0,0,0,100]')),(5,STRING_TO_VECTOR('[-100,0,0,0]')) ; SELECT a.id FROM jdf_cmp a JOIN jdf_cmp b ON a.id = b.id WHERE DISTANCE(a.v, STRING_TO_VECTOR('[100,0,0,0]'), 'EUCLIDEAN') <= 200 AND DISTANCE(b.v, STRING_TO_VECTOR('[0,100,0,0]'), 'EUCLIDEAN') <= 200 ;

# NO_INDEX hint forcing a scan on an otherwise-ANN-qualifying shape.
# Neutralizes the usual reason ann_query_small/_scale are excluded from
# this file (server 1's approximate answer): with the hint, server 1 is
# ALSO forced onto the exact path, so both sides are now exact scans --
# safe to compare strictly despite the LIMIT-based ORDER BY shape.
dml_vector_hint_noindex_check:
	SELECT /*+ NO_INDEX(vidx_small) */ id FROM vidx_small ORDER BY DISTANCE(v, STRING_TO_VECTOR('[100,0,0,0]'), 'EUCLIDEAN') LIMIT 5 ;

# A competing non-vector secondary index combined with an ANN filter -- own
# dataset with STRICTLY distinct distances from the query point (0, 10, 30,
# 100, 200), not the symmetric equidistant anchors used elsewhere in this
# file. First attempt reused the usual 5-anchor pattern (opposite-sign,
# same-magnitude points) with a c>0 filter that didn't actually exclude
# anything -- confirmed live 2026-09-30 this produced a real, reproducible
# "mismatch" (240/8000 queries), root-caused to three of those anchors
# (ids 2,3,4) being EXACTLY equidistant from the query vector: LIMIT 3
# split that 3-way tie arbitrarily, and a table scan (server 2, hypergraph)
# has no reason to break the tie the same way an HNSW graph traversal
# (server 1) does. Not a hypergraph bug -- a test-design flaw (insufficient
# determinism), same class of false positive this session has repeatedly
# had to rule out elsewhere. Fixed by using strictly-ordered distances (no
# tie is possible within any LIMIT) and a filter (c > 0) that actually
# excludes one row (id=4, c=0), rather than one that was silently a no-op.
dml_vector_secondary_index_check:
	DROP TABLE IF EXISTS secidx_cmp ; CREATE TABLE secidx_cmp ( id BIGINT UNSIGNED PRIMARY KEY, c INT, v VECTOR(4) NOT NULL, KEY c_idx (c), VECTOR KEY vk (v) TYPE hnsw (M = 8) ) ; INSERT INTO secidx_cmp VALUES (1,1,STRING_TO_VECTOR('[100,0,0,0]')),(2,1,STRING_TO_VECTOR('[90,0,0,0]')),(3,2,STRING_TO_VECTOR('[70,0,0,0]')),(4,0,STRING_TO_VECTOR('[0,0,0,0]')),(5,3,STRING_TO_VECTOR('[-100,0,0,0]')) ; SELECT id FROM secidx_cmp WHERE c > 0 ORDER BY DISTANCE(v, STRING_TO_VECTOR('[100,0,0,0]'), 'EUCLIDEAN') LIMIT 3 ;

# heuristic_eqref_already_found: joining the vector-indexed table via its
# own UNIQUE KEY. Both sides should fall back regardless of hypergraph --
# server 1 via find_best_ref()'s eqref-skip (or a hash join bypassing that
# costing entirely, per the open hash_join puzzle noted in
# project_optimizer_switch_comparison_backlog), server 2 via hypergraph's
# unconditional fallback. A "both fall back, for whatever internal reason,
# must still agree" cross-check, not a claim about which mechanism fired.
# LIMIT 1 (not 3): this dataset's ids 2/3/4 are exactly equidistant from
# the query vector (same tie that broke dml_vector_secondary_index_check
# above, see its comment) -- LIMIT 1 only ever needs the unambiguous exact
# match (id=1, distance 0), so the tied group is never split.
dml_vector_eqref_join_check:
	DROP TABLE IF EXISTS eqref_cmp ; DROP TABLE IF EXISTS eqref_side_cmp ; CREATE TABLE eqref_cmp ( id BIGINT UNSIGNED PRIMARY KEY, u INT NOT NULL, v VECTOR(4) NOT NULL, UNIQUE KEY (u), VECTOR KEY vk (v) TYPE hnsw (M = 8) ) ; CREATE TABLE eqref_side_cmp ( a INT ) ; INSERT INTO eqref_cmp VALUES (1,1,STRING_TO_VECTOR('[100,0,0,0]')),(2,2,STRING_TO_VECTOR('[0,100,0,0]')),(3,3,STRING_TO_VECTOR('[0,0,100,0]')),(4,4,STRING_TO_VECTOR('[0,0,0,100]')),(5,5,STRING_TO_VECTOR('[-100,0,0,0]')) ; INSERT INTO eqref_side_cmp VALUES (1),(2),(3),(4),(5) ; SELECT p.id FROM eqref_side_cmp s JOIN eqref_cmp p ON p.u = s.a ORDER BY DISTANCE(p.v, STRING_TO_VECTOR('[100,0,0,0]'), 'EUCLIDEAN') LIMIT 1 ;

# The stats-freshness heuristic boundary (see ddl_stats_freshness_check in
# the main grammar, and project_hnsw_optimizer_decision_points): a FRESH
# (never-ANALYZEd) 10-row table's estimated row count reproduces as 11
# across every trial so far this session, so LIMIT 10 satisfies "10 < 11"
# on server 1 (index used) while server 2 always scans regardless. Table
# is dropped and recreated on every firing, so it's always in the
# un-ANALYZEd state this specifically targets.
dml_vector_stats_boundary_check:
	DROP TABLE IF EXISTS stats_cmp ; CREATE TABLE stats_cmp ( id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL, VECTOR KEY vk (v) TYPE hnsw (M = 8) ) ; INSERT INTO stats_cmp VALUES (1,STRING_TO_VECTOR('[100,0,0,0]')),(2,STRING_TO_VECTOR('[0,100,0,0]')),(3,STRING_TO_VECTOR('[0,0,100,0]')),(4,STRING_TO_VECTOR('[0,0,0,100]')),(5,STRING_TO_VECTOR('[-100,0,0,0]')),(6,STRING_TO_VECTOR('[0,-100,0,0]')),(7,STRING_TO_VECTOR('[0,0,-100,0]')),(8,STRING_TO_VECTOR('[0,0,0,-100]')),(9,STRING_TO_VECTOR('[50,50,0,0]')),(10,STRING_TO_VECTOR('[0,50,50,0]')) ; SELECT id FROM stats_cmp ORDER BY DISTANCE(v, STRING_TO_VECTOR('[100,0,0,0]'), 'EUCLIDEAN') LIMIT 10 ;

# A NULL query vector: DISTANCE(v, NULL, ...) is NULL for every row, so
# ORDER BY it imposes no real order and LIMIT n asks for "any n rows" --
# per mysql-test/suite/percona/t/vector_ann_null_query_vector.test's own
# comment, "which rows come back is not specified, so only the count is
# compared". Not a strict row-set check like this file's other rules
# (that test's own design intent explicitly allows the two paths to
# return DIFFERENT rows, only the same COUNT). Confirmed live 2026-09-30,
# matching that shipped test's recorded EXPLAIN (type: ALL): on this
# branch, add_vector_keys()'s optimize-time NULL detection already
# excludes this shape from ANN routing even via a user variable or a
# prepared-statement parameter ("known only at execution" in that test's
# own comment) -- both still show a plain table scan, same as a literal
# NULL. So server 1 (hypergraph=off) and server 2 (hypergraph=on) both
# fall back here for the same underlying (non-hypergraph) reason -- a
# "both fall back, must still agree in COUNT" cross-check, same spirit as
# dml_vector_must_fallback_check above, using COUNT specifically because
# strict row equality is not the actual invariant this shape guarantees.
dml_vector_null_query_count_check:
	SET @nullq_probe = NULL ; SELECT COUNT(*) FROM ( SELECT id FROM vidx_small ORDER BY DISTANCE(v, @nullq_probe, 'EUCLIDEAN') LIMIT 5 ) d ;
