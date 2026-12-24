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
# Percona vs MariaDB: does the HNSW vector INDEX feature give the same
# answer on both products for the deterministic (non-approximate) query
# shapes already validated in vector_index_hnsw_hypergraph_compare.yy?
# Phase 2 of this session's comparison work -- Phase 1 (hypergraph on/off,
# same product) is that sibling file. Uses RQG's native two-server
# comparison with /*executorN ... */ dialect tags, following
# conf/vector_distance/vector_distance_compare.yy's established template
# (that one compares the DISTANCE() function only; this one compares the
# INDEX itself -- equality lookup, ANN routing/fallback, joins, secondary
# indexes -- genuinely new ground, not a duplicate).
#
# Validator: GenTest::Validator::ResultsetComparatorCrossDBSimplify, NOT
# the plain ResultsetComparator vector_index_hnsw_hypergraph_compare.yy
# uses -- that one's shrinking oracle re-sends executor 0's resolved SQL
# text to every executor, which fails outright the moment the two
# executors are genuinely different dialects (see vector_distance's own
# README_compare.md for why).
#
# Design constraint that shaped every rule below, confirmed by reading
# ResultsetComparatorCrossDBSimplify's own source: it compares raw
# executor err() codes directly ("if ($results->[0]->err() !=
# $results->[1]->err())"). Two different products essentially never share
# numeric error codes for a conceptually-equivalent refusal, so ANY rule
# where both sides are expected to ERROR (DDL refusals, dimension-mismatch
# checks -- the bread and butter of vector_index_hnsw.yy's single-engine
# rules) would false-positive as an "error mismatch" here even when both
# engines are behaving correctly. This grammar is therefore restricted
# strictly to the happy path -- every rule's expected outcome on BOTH
# sides is a real result set, never an error -- matching
# vector_distance_compare.yy's own established scope ("shared happy-path
# coverage").
#
# Every shape below was verified live against both bld_v8optimizer and the
# local MariaDB 11.8.5 binary before being added:
#   - Self-join equality lookup: MariaDB correctly excludes its own vector
#     index from this access ("a: ALL", full scan), same as Percona post-
#     PS-11212 -- neither product has the PS-11581-class defect.
#   - Metrics: EUCLIDEAN and COSINE only (DISTANCE(...,'euclidean'/'cosine')
#     vs VEC_DISTANCE_EUCLIDEAN()/VEC_DISTANCE_COSINE()) -- MANHATTAN/DOT
#     are Percona-only, same exclusion vector_distance_compare.yy already
#     made and documented.
#   - Raw byte-order ORDER BY v: confirmed identical row order on both
#     engines for the same data (memcmp-equivalent float32 layout).
#   - Secondary index + ANN filter, and joining the vector-indexed table
#     via its own UNIQUE KEY: both return the correct final answer on
#     MariaDB too, even though the internal access method differs
#     (MariaDB actually uses `eq_ref` via the unique key where Percona's
#     mechanism is murkier -- see project_optimizer_switch_comparison_
#     backlog's hash_join note -- but this grammar only compares final
#     results, never plans, so that's not a confound).
#   - NULL query vector via a user variable: succeeds with a real (if
#     unspecified-which-rows) result on both -- COUNT, not row-identity,
#     matching vector_index_hnsw_hypergraph_compare.yy's own reasoning.
#
# Deliberately excluded from this first pass (see grammar comments below
# and project_optimizer_switch_comparison_backlog for why): the MySQL-8-
# specific /*+ NO_INDEX(...) */ hint (MariaDB parses it as an inert
# comment, not a real cross-engine test); ann_query_small/_scale-style
# approximate ANN LIMIT queries (two independent HNSW implementations
# won't return bit-identical approximate answers, same exclusion as
# Phase 1); every DDL-refusal / dimension-mismatch rule (the err()-code
# design constraint above).
#
# --threads=1, read-only against a small static deterministic fixture
# (conf/vector_index_hnsw/init_vectors_hnsw_crossdb.sql) -- same
# non-determinism concerns as Phase 1 apply doubly here (two independent
# products, not just two independent server instances of one product).
# vidx_small is 50 rows as of 2026-09-30 (25 original anchor/random rows,
# ids 1-25, + 25 realistic clustered rows, ids 26-50, synced from
# init_vectors_hnsw_compare.sql's own cluster data -- see that fixture
# file's header comment); rules that scan the whole table use LIMIT 50,
# not 25, accordingly.
# ---------------------------------------------------------------------------

query:
	dml_vector_eq_lookup_existing_value_check |
	dml_vector_distance_projected_check |
	dml_vector_aggregate_check |
	dml_vector_raw_ordering_check |
	dml_vector_join_check |
	dml_vector_must_fallback_check |
	dml_vector_multikey_orderby_check |
	dml_vector_filtered_exact_check |
	dml_vector_join_distance_filter_check |
	dml_vector_secondary_index_check |
	dml_vector_eqref_join_check |
	dml_vector_null_query_count_check |
	dml_vector_stats_analyze_check |
	dml_vector_distance_projected_scale_check ;

# Positive-control-in-spirit: on the vector-persistence-v8 (pre-PS-11212)
# branch this would show Percona alone returning empty while MariaDB
# returns the real row -- confirmed on the fixed branch (v8-optimizer)
# both correctly return id=1, matching Phase 1's own equivalent rule.
dml_vector_eq_lookup_existing_value_check:
	SELECT a.id FROM vidx_small a, vidx_small b WHERE b.id = 1 AND a.v = b.v ;

dml_vector_distance_projected_check:
	SELECT id, FLOOR(GREATEST(0, /*executor1 DISTANCE(v, STRING_TO_VECTOR('[100,0,0,0]'), 'euclidean') */ /*executor2 VEC_DISTANCE_EUCLIDEAN(v, VEC_FromText('[100,0,0,0]')) */ ) * 10) / 10 AS d FROM vidx_small ORDER BY id LIMIT 50 |
	SELECT id, FLOOR(GREATEST(0, /*executor1 DISTANCE(v, STRING_TO_VECTOR('[0,100,0,0]'), 'cosine') */ /*executor2 VEC_DISTANCE_COSINE(v, VEC_FromText('[0,100,0,0]')) */ ) * 10) / 10 AS d FROM vidx_small ORDER BY id LIMIT 50 ;

dml_vector_aggregate_check:
	SELECT COUNT(v) FROM vidx_small |
	SELECT COUNT(DISTINCT v) FROM vidx_small ;

# Confirmed live: identical row order on both engines (memcmp-equivalent
# float32 storage layout) -- not a given cross-product, verified before
# trusting it.
dml_vector_raw_ordering_check:
	SELECT id FROM vidx_small ORDER BY v LIMIT 50 ;

dml_vector_join_check:
	SELECT s.id, s.label FROM vidx_small s JOIN vidx_small t ON s.id = t.id WHERE s.label LIKE 'row%' ORDER BY s.id LIMIT 25 ;

# DESC and no-LIMIT both disqualify ANN routing on both products (neither
# is an approximation concern -- both engines fall back to an exact scan);
# the 'cosine' metric case is Percona-specific (only euclidean is index-
# servable there) but MariaDB's own VEC_DISTANCE_COSINE is never index-
# backed for ORDER BY either way (confirmed live: MariaDB's `type: index`
# access only ever appeared for a plain ascending VEC_DISTANCE_EUCLIDEAN
# ORDER BY LIMIT in this session's testing) -- both sides still take the
# exact path, so the answer must still agree.
dml_vector_must_fallback_check:
	SELECT id, label FROM vidx_small ORDER BY /*executor1 DISTANCE(v, STRING_TO_VECTOR('[100,0,0,0]'), 'euclidean') */ /*executor2 VEC_DISTANCE_EUCLIDEAN(v, VEC_FromText('[100,0,0,0]')) */ DESC LIMIT 5 |
	SELECT id, label FROM vidx_small ORDER BY /*executor1 DISTANCE(v, STRING_TO_VECTOR('[100,0,0,0]'), 'euclidean') */ /*executor2 VEC_DISTANCE_EUCLIDEAN(v, VEC_FromText('[100,0,0,0]')) */ |
	SELECT id, label FROM vidx_small ORDER BY /*executor1 DISTANCE(v, STRING_TO_VECTOR('[100,0,0,0]'), 'cosine') */ /*executor2 VEC_DISTANCE_COSINE(v, VEC_FromText('[100,0,0,0]')) */ LIMIT 5 ;

# Compound ORDER BY (DISTANCE is only one of two sort keys): confirmed
# live this disqualifies ANN routing on BOTH engines (Percona: Gate 1's
# order->next != nullptr check; MariaDB: confirmed live via EXPLAIN,
# "type: ALL" + "Using filesort", same as Percona) -- both take the exact
# path here, so this is a genuine "both fall back, must agree" check, not
# a duplicate of dml_vector_must_fallback_check's different trigger.
dml_vector_multikey_orderby_check:
	SELECT id, label FROM vidx_small ORDER BY /*executor1 DISTANCE(v, STRING_TO_VECTOR('[100,0,0,0]'), 'euclidean') */ /*executor2 VEC_DISTANCE_EUCLIDEAN(v, VEC_FromText('[100,0,0,0]')) */ , id LIMIT 50 ;

# Filtered ANN where the matching set (label = 'anchor_1', exactly one
# row) is smaller than LIMIT -- both engines must return exactly that one
# row, not error, not return zero.
dml_vector_filtered_exact_check:
	SELECT id FROM vidx_small WHERE label = 'anchor_1' ORDER BY /*executor1 DISTANCE(v, STRING_TO_VECTOR('[100,0,0,0]'), 'euclidean') */ /*executor2 VEC_DISTANCE_EUCLIDEAN(v, VEC_FromText('[100,0,0,0]')) */ LIMIT 5 ;

# Own tiny well-separated dataset (strictly distinct distances, not
# vidx_small's random cloud) so the join+filter's selectivity is
# deterministic and identical on both engines.
dml_vector_join_distance_filter_check:
	DROP TABLE IF EXISTS jdf_xdb ; CREATE TABLE jdf_xdb ( id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL, /*executor1 VECTOR KEY vk (v) TYPE hnsw (M = 8) */ /*executor2 VECTOR INDEX (v) */ ) ; INSERT INTO jdf_xdb VALUES (1, /*executor1 STRING_TO_VECTOR */ /*executor2 VEC_FromText */ ('[100,0,0,0]')),(2, /*executor1 STRING_TO_VECTOR */ /*executor2 VEC_FromText */ ('[0,100,0,0]')),(3, /*executor1 STRING_TO_VECTOR */ /*executor2 VEC_FromText */ ('[0,0,100,0]')),(4, /*executor1 STRING_TO_VECTOR */ /*executor2 VEC_FromText */ ('[0,0,0,100]')),(5, /*executor1 STRING_TO_VECTOR */ /*executor2 VEC_FromText */ ('[-100,0,0,0]')) ; SELECT a.id FROM jdf_xdb a JOIN jdf_xdb b ON a.id = b.id WHERE /*executor1 DISTANCE(a.v, STRING_TO_VECTOR('[100,0,0,0]'), 'euclidean') */ /*executor2 VEC_DISTANCE_EUCLIDEAN(a.v, VEC_FromText('[100,0,0,0]')) */ <= 200 AND /*executor1 DISTANCE(b.v, STRING_TO_VECTOR('[0,100,0,0]'), 'euclidean') */ /*executor2 VEC_DISTANCE_EUCLIDEAN(b.v, VEC_FromText('[0,100,0,0]')) */ <= 200 ;

# Secondary (non-vector) index combined with an ANN filter -- strictly
# distinct distances (0, 10, 30, 100, 200 from the query point), same
# dataset already confirmed live to work correctly on both engines
# (returns ids 1,2,3 -- id=4 excluded by c>0, id=5 excluded by LIMIT).
dml_vector_secondary_index_check:
	DROP TABLE IF EXISTS secidx_xdb ; CREATE TABLE secidx_xdb ( id BIGINT UNSIGNED PRIMARY KEY, c INT, v VECTOR(4) NOT NULL, KEY c_idx (c), /*executor1 VECTOR KEY vk (v) TYPE hnsw (M = 8) */ /*executor2 VECTOR INDEX (v) */ ) ; INSERT INTO secidx_xdb VALUES (1,1, /*executor1 STRING_TO_VECTOR */ /*executor2 VEC_FromText */ ('[100,0,0,0]')),(2,1, /*executor1 STRING_TO_VECTOR */ /*executor2 VEC_FromText */ ('[90,0,0,0]')),(3,2, /*executor1 STRING_TO_VECTOR */ /*executor2 VEC_FromText */ ('[70,0,0,0]')),(4,0, /*executor1 STRING_TO_VECTOR */ /*executor2 VEC_FromText */ ('[0,0,0,0]')),(5,3, /*executor1 STRING_TO_VECTOR */ /*executor2 VEC_FromText */ ('[-100,0,0,0]')) ; SELECT id FROM secidx_xdb WHERE c > 0 ORDER BY /*executor1 DISTANCE(v, STRING_TO_VECTOR('[100,0,0,0]'), 'euclidean') */ /*executor2 VEC_DISTANCE_EUCLIDEAN(v, VEC_FromText('[100,0,0,0]')) */ LIMIT 3 ;

# Joining the vector-indexed table via its own UNIQUE KEY -- LIMIT 1 only
# (not 3): ids 2/3/4 are exactly equidistant from the query vector, same
# tie that first broke dml_vector_secondary_index_check's own first draft
# in the Phase 1 file (see that file's comment) -- LIMIT 1 only ever needs
# the unambiguous exact match (id=1, distance 0), so the tie is never
# split. Confirmed live: MariaDB actually uses eq_ref via the unique key
# here (Percona's mechanism differs, per the hash_join puzzle noted in
# project_optimizer_switch_comparison_backlog) -- different internal
# access method on each product, same final answer, which is exactly what
# this grammar checks and nothing more.
dml_vector_eqref_join_check:
	DROP TABLE IF EXISTS eqref_xdb ; DROP TABLE IF EXISTS eqref_side_xdb ; CREATE TABLE eqref_xdb ( id BIGINT UNSIGNED PRIMARY KEY, u INT NOT NULL, v VECTOR(4) NOT NULL, UNIQUE KEY (u), /*executor1 VECTOR KEY vk (v) TYPE hnsw (M = 8) */ /*executor2 VECTOR INDEX (v) */ ) ; CREATE TABLE eqref_side_xdb ( a INT ) ; INSERT INTO eqref_xdb VALUES (1,1, /*executor1 STRING_TO_VECTOR */ /*executor2 VEC_FromText */ ('[100,0,0,0]')),(2,2, /*executor1 STRING_TO_VECTOR */ /*executor2 VEC_FromText */ ('[0,100,0,0]')),(3,3, /*executor1 STRING_TO_VECTOR */ /*executor2 VEC_FromText */ ('[0,0,100,0]')),(4,4, /*executor1 STRING_TO_VECTOR */ /*executor2 VEC_FromText */ ('[0,0,0,100]')),(5,5, /*executor1 STRING_TO_VECTOR */ /*executor2 VEC_FromText */ ('[-100,0,0,0]')) ; INSERT INTO eqref_side_xdb VALUES (1),(2),(3),(4),(5) ; SELECT p.id FROM eqref_side_xdb s JOIN eqref_xdb p ON p.u = s.a ORDER BY /*executor1 DISTANCE(p.v, STRING_TO_VECTOR('[100,0,0,0]'), 'euclidean') */ /*executor2 VEC_DISTANCE_EUCLIDEAN(p.v, VEC_FromText('[100,0,0,0]')) */ LIMIT 1 ;

# NULL query vector via a user variable: confirmed live, succeeds (no
# error) with a real result on both engines -- per Phase 1's own rule and
# the shipped vector_ann_null_query_vector.test's own design intent,
# "which rows come back is not specified, so only the count is compared."
dml_vector_null_query_count_check:
	SET @nullq_xdb = NULL ; SELECT COUNT(*) FROM ( SELECT id FROM vidx_small ORDER BY /*executor1 DISTANCE(v, @nullq_xdb, 'euclidean') */ /*executor2 VEC_DISTANCE_EUCLIDEAN(v, @nullq_xdb) */ LIMIT 5 ) d ;

# The stats-freshness heuristic (Phase 1's dml_vector_stats_boundary_check
# and ddl_stats_freshness_check in the main grammar) is Percona-specific
# (test_if_cheaper_ordering()'s "select_limit < table_records" heuristic
# has no MariaDB equivalent confirmed) -- ANALYZE TABLE itself is portable
# (confirmed live, no error on either engine) and the underlying
# invariant ("the answer must not depend on whether ANALYZE has run") is
# still worth checking cross-product, just without expecting a plan flip
# on MariaDB's side the way Phase 1 gets on Percona's.
dml_vector_stats_analyze_check:
	ANALYZE TABLE vidx_small ; SELECT id FROM vidx_small WHERE label = 'anchor_1' ORDER BY /*executor1 DISTANCE(v, STRING_TO_VECTOR('[100,0,0,0]'), 'euclidean') */ /*executor2 VEC_DISTANCE_EUCLIDEAN(v, VEC_FromText('[100,0,0,0]')) */ LIMIT 5 ;

# 384-dim SIMD tier, added 2026-09-30 while hunting for genuine content
# (not error) divergences between the two products -- this file previously
# only ever exercised 4-dim vectors, never crossing into AVX2/SIMD kernel
# territory the way vidx_scale does in the single-engine grammars. Two
# independent vectorized implementations computing the same sum-of-squares
# over 384 components IS measurably different at the raw-value level --
# confirmed live: one pair of random 384-dim vectors gave euclidean
# 15.702814051647717 (Percona) vs 15.702814380231946 (MariaDB), a real,
# reproducible difference around the 7th significant digit, consistent
# with float32 SIMD accumulation-order noise between unrelated codebases,
# not a bug. Confirmed safe across 15 random trials: zero genuine mismatches
# after the same FLOOR(GREATEST(0,dist)*10)/10 coarsening
# dml_vector_distance_projected_check above already uses (verified with a
# real numeric comparison, not a naive text-equality check -- a first,
# WRONG attempt at this same verification flagged all 15 trials as
# "mismatches" that were actually just "16.1" vs "16.1000", MariaDB
# printing more trailing zeros than Percona for the identical value).
dml_vector_distance_projected_scale_check:
	SELECT id, FLOOR(GREATEST(0, /*executor1 DISTANCE(v, STRING_TO_VECTOR('[0.562694,-0.839869,0.744985,0.14751,-0.018888,-0.735858,0.597328,-0.363765,0.589019,0.69028,-0.805174,0.988753,-0.623994,-0.470832,0.141878,0.404204,-0.49259,0.761007,0.971059,-0.546527,0.262595,-0.850275,-0.952988,-0.599655,0.939939,0.000493,-0.627394,0.350078,-0.670168,0.77005,0.103539,0.847358,-0.067519,0.392605,0.488925,-0.740588,0.307012,-0.070099,0.497631,-0.514116,-0.777234,0.685347,-0.53782,0.590289,-0.451833,0.003008,-0.915465,0.546132,-0.092759,-0.781871,0.827294,0.106533,-0.656802,-0.544602,0.591218,-0.584816,0.035963,-0.436406,-0.508423,0.180858,0.718773,0.786082,0.988976,-0.926865,0.047359,0.539507,0.136682,0.714068,0.9646,-0.885324,-0.240158,-0.379861,0.539493,-0.897801,0.23691,0.843686,-0.909913,-0.082095,0.574741,0.846253,0.311498,-0.497253,-0.84304,0.631326,-0.800308,-0.019952,-0.715902,0.614831,-0.190872,-0.095184,-0.920972,0.950247,0.230431,-0.786967,-0.387089,-0.095658,0.985312,0.713929,0.161085,0.934982,0.203373,-0.549574,-0.932708,-0.02198,0.717261,-0.219287,-0.094566,-0.30815,0.226307,-0.301351,0.579694,-0.109073,-0.292084,-0.984342,0.443439,0.845732,0.59941,-0.01447,0.476509,-0.440663,-0.200645,0.438318,-0.327343,-0.918472,-0.249185,-0.46833,0.500751,-0.354938,0.679498,0.352631,0.357743,-0.945145,0.540299,0.459843,0.20042,0.142409,-0.413591,0.020121,0.939677,0.458787,-0.661387,0.445481,0.921143,0.730915,0.517184,-0.782182,-0.46366,-0.358646,-0.226615,0.242353,0.750123,-0.733098,0.751274,-0.062457,0.530327,-0.635577,0.546841,-0.474372,-0.733867,0.508425,-0.153896,0.510307,-0.68245,0.827673,-0.208242,0.605996,-0.133742,0.2385,-0.858005,-0.705829,0.227332,-0.234136,0.809344,0.138652,-0.47325,-0.585437,0.723533,0.405046,0.714589,-0.280739,-0.734134,-0.212696,-0.672639,0.803222,-0.701707,0.026205,0.298728,-0.883001,0.070062,-0.144138,0.907801,-0.277384,-0.157928,0.591361,0.797782,-0.528743,-0.561701,-0.222818,0.864441,0.422288,-0.036978,0.989115,0.325434,-0.671699,-0.986313,-0.437268,0.359604,-0.967513,0.118626,-0.001317,-0.379418,0.2413,0.421363,-0.389735,-0.183504,0.982534,0.281669,-0.398713,-0.787538,-0.431502,-0.417881,0.897397,0.292726,-0.077416,0.704513,-0.855049,0.464445,0.680025,-0.506531,-0.658252,-0.654853,0.239808,-0.580662,0.901438,-0.110935,-0.844982,-0.505495,-0.821755,-0.513299,-0.980001,0.858842,0.655504,-0.55596,-0.43049,-0.122618,0.314596,0.215937,0.030176,-0.258564,0.56533,0.03012,0.18086,0.499634,-0.440034,-0.288516,0.790599,0.491466,-0.794804,-0.691931,0.826037,0.24554,-0.191999,-0.84736,0.886851,-0.128311,0.769539,0.939378,0.533192,-0.383535,-0.110718,0.030528,-0.557231,0.770895,0.418353,0.022296,0.210435,-0.775638,0.907768,-0.003473,0.502534,-0.601243,-0.791297,-0.48825,0.192744,-0.068079,-0.620667,-0.38011,-0.577155,-0.546211,-0.409528,-0.823396,0.071369,0.787145,0.13976,0.178696,0.132969,-0.926747,0.083953,-0.584387,-0.596928,-0.626733,0.621485,-0.67368,0.826,0.558477,-0.121449,-0.520041,0.796091,-0.259721,0.528914,-0.974116,0.049807,-0.794191,-0.178906,-0.052289,-0.909383,-0.643637,-0.085242,0.73919,0.188282,0.677876,-0.812189,0.038705,0.151349,-0.224263,-0.217882,-0.288392,0.421511,-0.674906,0.986478,0.056163,0.346164,-0.316407,-0.535852,0.422853,0.682708,-0.811559,-0.928113,0.340584,0.119676,-0.866701,-0.106972,-0.48859,0.136301,0.795564,-0.338922,0.358598,-0.525761,-0.876385,0.493538,-0.649917,0.604367,0.536192,-0.032022,0.747957,0.330777,-0.023956,0.038807,0.93254,-0.382434,0.221805,-0.240109,-0.815361,-0.143576,-0.989779,-0.576978,-0.970474,0.691871,0.620438,0.185843,0.420753,0.382341,0.440212,-0.855343,-0.58924,-0.782324,0.133861,-0.554059,-0.733706,-0.379862,0.357596,-0.988777,0.370792,-0.189282]'), 'euclidean') */ /*executor2 VEC_DISTANCE_EUCLIDEAN(v, VEC_FromText('[0.562694,-0.839869,0.744985,0.14751,-0.018888,-0.735858,0.597328,-0.363765,0.589019,0.69028,-0.805174,0.988753,-0.623994,-0.470832,0.141878,0.404204,-0.49259,0.761007,0.971059,-0.546527,0.262595,-0.850275,-0.952988,-0.599655,0.939939,0.000493,-0.627394,0.350078,-0.670168,0.77005,0.103539,0.847358,-0.067519,0.392605,0.488925,-0.740588,0.307012,-0.070099,0.497631,-0.514116,-0.777234,0.685347,-0.53782,0.590289,-0.451833,0.003008,-0.915465,0.546132,-0.092759,-0.781871,0.827294,0.106533,-0.656802,-0.544602,0.591218,-0.584816,0.035963,-0.436406,-0.508423,0.180858,0.718773,0.786082,0.988976,-0.926865,0.047359,0.539507,0.136682,0.714068,0.9646,-0.885324,-0.240158,-0.379861,0.539493,-0.897801,0.23691,0.843686,-0.909913,-0.082095,0.574741,0.846253,0.311498,-0.497253,-0.84304,0.631326,-0.800308,-0.019952,-0.715902,0.614831,-0.190872,-0.095184,-0.920972,0.950247,0.230431,-0.786967,-0.387089,-0.095658,0.985312,0.713929,0.161085,0.934982,0.203373,-0.549574,-0.932708,-0.02198,0.717261,-0.219287,-0.094566,-0.30815,0.226307,-0.301351,0.579694,-0.109073,-0.292084,-0.984342,0.443439,0.845732,0.59941,-0.01447,0.476509,-0.440663,-0.200645,0.438318,-0.327343,-0.918472,-0.249185,-0.46833,0.500751,-0.354938,0.679498,0.352631,0.357743,-0.945145,0.540299,0.459843,0.20042,0.142409,-0.413591,0.020121,0.939677,0.458787,-0.661387,0.445481,0.921143,0.730915,0.517184,-0.782182,-0.46366,-0.358646,-0.226615,0.242353,0.750123,-0.733098,0.751274,-0.062457,0.530327,-0.635577,0.546841,-0.474372,-0.733867,0.508425,-0.153896,0.510307,-0.68245,0.827673,-0.208242,0.605996,-0.133742,0.2385,-0.858005,-0.705829,0.227332,-0.234136,0.809344,0.138652,-0.47325,-0.585437,0.723533,0.405046,0.714589,-0.280739,-0.734134,-0.212696,-0.672639,0.803222,-0.701707,0.026205,0.298728,-0.883001,0.070062,-0.144138,0.907801,-0.277384,-0.157928,0.591361,0.797782,-0.528743,-0.561701,-0.222818,0.864441,0.422288,-0.036978,0.989115,0.325434,-0.671699,-0.986313,-0.437268,0.359604,-0.967513,0.118626,-0.001317,-0.379418,0.2413,0.421363,-0.389735,-0.183504,0.982534,0.281669,-0.398713,-0.787538,-0.431502,-0.417881,0.897397,0.292726,-0.077416,0.704513,-0.855049,0.464445,0.680025,-0.506531,-0.658252,-0.654853,0.239808,-0.580662,0.901438,-0.110935,-0.844982,-0.505495,-0.821755,-0.513299,-0.980001,0.858842,0.655504,-0.55596,-0.43049,-0.122618,0.314596,0.215937,0.030176,-0.258564,0.56533,0.03012,0.18086,0.499634,-0.440034,-0.288516,0.790599,0.491466,-0.794804,-0.691931,0.826037,0.24554,-0.191999,-0.84736,0.886851,-0.128311,0.769539,0.939378,0.533192,-0.383535,-0.110718,0.030528,-0.557231,0.770895,0.418353,0.022296,0.210435,-0.775638,0.907768,-0.003473,0.502534,-0.601243,-0.791297,-0.48825,0.192744,-0.068079,-0.620667,-0.38011,-0.577155,-0.546211,-0.409528,-0.823396,0.071369,0.787145,0.13976,0.178696,0.132969,-0.926747,0.083953,-0.584387,-0.596928,-0.626733,0.621485,-0.67368,0.826,0.558477,-0.121449,-0.520041,0.796091,-0.259721,0.528914,-0.974116,0.049807,-0.794191,-0.178906,-0.052289,-0.909383,-0.643637,-0.085242,0.73919,0.188282,0.677876,-0.812189,0.038705,0.151349,-0.224263,-0.217882,-0.288392,0.421511,-0.674906,0.986478,0.056163,0.346164,-0.316407,-0.535852,0.422853,0.682708,-0.811559,-0.928113,0.340584,0.119676,-0.866701,-0.106972,-0.48859,0.136301,0.795564,-0.338922,0.358598,-0.525761,-0.876385,0.493538,-0.649917,0.604367,0.536192,-0.032022,0.747957,0.330777,-0.023956,0.038807,0.93254,-0.382434,0.221805,-0.240109,-0.815361,-0.143576,-0.989779,-0.576978,-0.970474,0.691871,0.620438,0.185843,0.420753,0.382341,0.440212,-0.855343,-0.58924,-0.782324,0.133861,-0.554059,-0.733706,-0.379862,0.357596,-0.988777,0.370792,-0.189282]')) */ ) * 10) / 10 AS d FROM vidx_scale_xdb ORDER BY id LIMIT 10 ;

# ---------------------------------------------------------------------------
# CONFIRMED CONTENT DIVERGENCE (not an error asymmetry -- both sides
# succeed, with genuinely different VALUES), found 2026-09-30 while
# hunting specifically for this harder class after the error-asymmetry
# batch above. Kept standalone/out of the main query: mix, same reasoning
# as the asymmetry batch: this is an EXPECTED, known divergence, not
# something that should silently blend into a continuous "must agree" run.
#
# COSINE distance against a zero-magnitude vector (cosine similarity is
# mathematically undefined here -- division by zero in the normalization
# step, since cosine = dot(a,b) / (||a|| * ||b||) and ||zero_vector|| = 0):
#   - Percona returns NULL, in every argument order tested (zero as either
#     argument, or both), and only for cosine -- euclidean/dot/manhattan on
#     the same zero-vector inputs all return real, defined values (0, -0,
#     and the vector's own magnitude-derived sum respectively).
#   - MariaDB returns 0 in every one of the same cases.
#
# RESOLVED 2026-09-30, via source (not just behavior): this is NOT an
# open arbitration between two equally-valid choices -- Percona's NULL is
# confirmed deliberate, documented design, not an accident or a defect.
#   - vector-common/vector_distance.cc:102-104 (file-level doc comment):
#     "Cosine distance returns +Inf as a sentinel when either vector has
#     zero norm (undefined cosine); the SQL layer (Item_func_vector_
#     distance::val_real) detects it via std::isinf and maps it to NULL."
#   - sql/item_strfunc.cc:4391-4397 (Item_func_vector_distance::val_real,
#     Metric::kCosine case): explicitly checks std::isinf(dist) and sets
#     null_value = true, with an inline comment "zero-vector(s) -> undefined
#     cosine -> NULL".
# So Percona's behavior is the intended, correct SQL-idiomatic answer for
# an actually-undefined arithmetic result (NULL for "unknown", the same
# reasoning SQL already applies to 1/0) -- not a coin-flip alternative to
# MariaDB's 0. MariaDB's 0 is the one making an arbitrary choice to define
# an undefined operation. NOT JIRA material as a Percona bug; kept here as
# a documented, known, non-bug cross-engine behavioral difference (a real
# migration/portability gotcha, not a defect) -- see also README.md's
# "Cross-DB comparison (Phase 2)" section. Not related to the earlier
# SIMD-noise finding above (that one is sub-decimal float noise on an
# ordinary vector pair; this one is a categorical NULL-vs-0 difference on
# a genuinely undefined input, at any precision).
dml_vector_cosine_zero_vector_divergence_check:
	SELECT /*executor1 DISTANCE(STRING_TO_VECTOR('[0,0,0,0]'), STRING_TO_VECTOR('[1,2,3,4]'), 'cosine') */ /*executor2 VEC_DISTANCE_COSINE(VEC_FromText('[0,0,0,0]'), VEC_FromText('[1,2,3,4]')) */ AS d |
	SELECT /*executor1 DISTANCE(STRING_TO_VECTOR('[1,2,3,4]'), STRING_TO_VECTOR('[0,0,0,0]'), 'cosine') */ /*executor2 VEC_DISTANCE_COSINE(VEC_FromText('[1,2,3,4]'), VEC_FromText('[0,0,0,0]')) */ AS d |
	SELECT /*executor1 DISTANCE(STRING_TO_VECTOR('[0,0,0,0]'), STRING_TO_VECTOR('[0,0,0,0]'), 'cosine') */ /*executor2 VEC_DISTANCE_COSINE(VEC_FromText('[0,0,0,0]'), VEC_FromText('[0,0,0,0]')) */ AS d ;

# ---------------------------------------------------------------------------
# Refusal-shape rules, added 2026-09-30, deliberately kept OUT of the query:
# mix above -- matching this project's established _BUG-rule convention
# (see vector_index_hnsw.yy's dml_insert_dim_short_BUG and siblings).
#
# Why these are separate: ResultsetComparatorCrossDBSimplify's own
# STATUS_ERROR_MISMATCH is NOT severity-reduced for non-SELECT statements
# (same reduction list as plain ResultsetComparator -- SELECT/EXPLAIN/ALTER/
# LOAD INDEX/CACHE INDEX only), so a genuine asymmetry on a CREATE TABLE or
# INSERT halts the whole run immediately. That is exactly the intended,
# correct behavior for a real finding -- but it means these can't be mixed
# into a long continuous comparison run the way the happy-path rules above
# are; they're meant to be run deliberately (via --redefine restricting
# query: to just these, or a small standalone grammar), not as part of the
# general mix.
#
# This batch exists specifically to answer a fair question raised after the
# first clean 3000-query run of the rules above: "are we just not looking
# in the right place?" Every one of this session's ~10 confirmed Percona
# bugs (PS-11578, PS-11580, PS-11582, PS-11583, PS-11584, PS-11588,
# PS-11590, PS-11591, PS-11610, PS-11611) lives in exactly this DDL-
# refusal/dimension-mismatch space, which the happy-path rules above never
# touch by design. A "temporary version" (this batch) to confirm the fixed
# comparator finds real, already-known-to-exist asymmetries here, not just
# stays clean because nothing was ever tested that could fail.
#
# Each alternative verified live (both engines, each engine's own real
# default sql_mode, no override) before being added:
#
#   - Too-few-dimensions INSERT: a genuine, clean asymmetry -- Percona
#     silently accepts and corrupts it (PS-11578, no validation for this
#     direction in either sql_mode), MariaDB correctly refuses
#     (ERROR 1292 "Incorrect vector value"). Confirmed live 2026-09-30
#     under each product's own unmodified default (both include
#     STRICT_TRANS_TABLES) -- this is the first time this specific defect
#     has been demonstrated cross-product without needing any sql_mode
#     override at all on either side.
#   - Too-many-dimensions INSERT: both correctly refuse, but with
#     different vendor codes (Percona 1406 ER_DATA_TOO_LONG, MariaDB 1292
#     ER_TRUNCATED_WRONG_VALUE) -- the exact "both refuse, different
#     codes" control case the comparator fix targets. Included here
#     specifically to confirm the fix holds inside the REAL grammar, not
#     just the standalone scratch test used while developing the fix.
#   - No PK at all + vector index: Percona refuses (ER_NOT_SUPPORTED_YET,
#     "lacking a BIGINT UNSIGNED single column primary key"), MariaDB
#     silently accepts. A genuine, real product asymmetry -- MVP scope
#     limitation on Percona's side, not a bug exactly, but a real
#     divergence worth knowing about.
#   - INT (not BIGINT UNSIGNED) PK + vector index: same asymmetry as the
#     no-PK case, same Percona restriction, confirmed separately since
#     it's a distinct trigger (a real integer PK that's still the wrong
#     width, not merely absent).
# ---------------------------------------------------------------------------

ddl_dim_mismatch_asymmetry_check:
	DROP TABLE IF EXISTS dimtest_xdb ; CREATE TABLE dimtest_xdb ( id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL ) ; INSERT INTO dimtest_xdb VALUES ( 1, /*executor1 STRING_TO_VECTOR */ /*executor2 VEC_FromText */ ('[1,2,3]') ) |
	DROP TABLE IF EXISTS dimtest_xdb ; CREATE TABLE dimtest_xdb ( id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL ) ; INSERT INTO dimtest_xdb VALUES ( 1, /*executor1 STRING_TO_VECTOR */ /*executor2 VEC_FromText */ ('[1,2,3,4,5]') ) ;

ddl_pk_requirement_asymmetry_check:
	DROP TABLE IF EXISTS pktest_xdb ; CREATE TABLE pktest_xdb ( v VECTOR(4) NOT NULL, /*executor1 VECTOR KEY vk (v) TYPE hnsw (M = 8) */ /*executor2 VECTOR INDEX (v) */ ) |
	DROP TABLE IF EXISTS pktest_xdb ; CREATE TABLE pktest_xdb ( id INT PRIMARY KEY, v VECTOR(4) NOT NULL, /*executor1 VECTOR KEY vk (v) TYPE hnsw (M = 8) */ /*executor2 VECTOR INDEX (v) */ ) ;

# ---------------------------------------------------------------------------
# Genuine, previously-unknown asymmetries, found 2026-09-30 by deliberately
# exploring restrictions Percona enforces around VECTOR columns that had
# never actually been tried against MariaDB before (as opposed to the
# batch above, which re-demonstrates already-confirmed Percona bugs).
# Each verified live, full output inspected (not just grepped for "ERROR",
# after the UNIQUE KEY and generated-column cases below both first looked
# like silent successes and needed SHOW CREATE TABLE / a real SELECT to
# confirm that wasn't a grep artifact):
#
#   - UNIQUE KEY directly on a VECTOR column: Percona refuses (6134,
#     "Non-scalar (e.g., vector) column cannot be used as key" -- its
#     vector implementation supports no B-tree-style key at all over the
#     raw bytes, only the dedicated HNSW index type). MariaDB allows it
#     outright -- confirmed via SHOW CREATE TABLE, the UNIQUE KEY is
#     genuinely created. A real feature-parity gap, not a "bug" in either
#     product -- Percona's restriction is a deliberate MVP scope limit,
#     not incorrect behavior -- but a real, previously-undocumented
#     divergence a migrating user would hit.
#   - A generated column referencing a vector column (LENGTH(v)):
#     Percona refuses (3064, "Incorrect type for argument v in function
#     GENERATED COLUMN"). MariaDB allows it AND computes it correctly --
#     confirmed live, LENGTH(v) correctly returns 16 for a stored 4-float
#     vector. Same category as the UNIQUE KEY case: Percona restriction,
#     not a MariaDB bug.
#   - Comparison operators (<, >) on vector expressions: Percona
#     explicitly refuses (ER_WRONG_ARGUMENTS, "vectors have no natural
#     ordering" -- dml_vector_ordering_refused_check in the single-engine
#     grammar already covers this for Percona alone). MariaDB silently
#     executes it as a raw byte comparison instead -- no error, a real
#     (if semantically arbitrary) result, consistent with its own working
#     raw ORDER BY v support this file's dml_vector_raw_ordering_check
#     already relies on. Neither answer is "more correct" here (byte
#     comparison has no vector-space meaning either way), but the
#     ERROR-vs-SUCCESS asymmetry itself is real and worth tracking.
# ---------------------------------------------------------------------------

ddl_unique_key_on_vector_asymmetry_check:
	DROP TABLE IF EXISTS ukvec_xdb ; CREATE TABLE ukvec_xdb ( id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL, UNIQUE KEY uk (v) ) ;

ddl_generated_column_vector_asymmetry_check:
	DROP TABLE IF EXISTS gencolvec_xdb ; CREATE TABLE gencolvec_xdb ( id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL, v2 INT /*executor1 GENERATED ALWAYS AS (LENGTH(v)) VIRTUAL */ /*executor2 AS (LENGTH(v)) VIRTUAL */ ) ;

dml_vector_comparison_operator_asymmetry_check:
	SELECT id FROM vidx_small WHERE v < ( SELECT v FROM vidx_small WHERE id = 2 ) ;
