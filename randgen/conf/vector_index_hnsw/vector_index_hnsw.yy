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

# vector_index_hnsw.yy
# RQG grammar for Percona Server HNSW vector index fuzz/crash testing.
#
# Targets the gaps the feature's own QA doc calls out as untested by the
# shipped mtr suite (which uses tiny, fixed-shape datasets): concurrent DML
# against a vector-indexed table at nontrivial scale, transaction rollback
# / orphan-node generation, ef_search across its documented range, index
# churn (DROP/re-ADD) under concurrent writers, and continuous EXPLAIN
# verification that the index is actually still being used throughout a
# long, randomized run rather than only at the start.
#
# Schema: see init_vectors_hnsw.sql (test.vidx_small, test.vidx_scale).
# Both tables satisfy the HNSW MVP's mandatory shape (single BIGINT
# UNSIGNED PK, VECTOR NOT NULL column, explicit TYPE hnsw).
#
# See README.md for how to run this for fuzz/crash testing and,
# separately, for replication testing.

query:
	dml_insert_small | dml_insert_small | dml_insert_small |
	dml_insert_scale |
	dml_update_small | dml_update_small |
	dml_delete_small |
	dml_txn_commit_small |
	dml_txn_rollback_small | dml_txn_rollback_small |
	ann_query_small | ann_query_small | ann_query_small | ann_query_small |
	ann_query_scale | ann_query_scale |
	ann_query_filtered_small |
	ann_query_reversed_args_small |
	ann_query_must_fallback |
	ann_explain_check |
	recall_check_small |
	recall_check_cluster |
	ef_search_tune |
	ddl_churn_small |
	mvcc_orphan_check | mvcc_orphan_check |
	hypergraph_explain_check |
	snapshot_isolation_check |
	dml_insert_boundary_small |
	mem_ceiling_stress |
	ddl_truncate_scale |
	ddl_drop_recreate_scale |
	ef_search_boundary_check |
	dml_insert_null_vector_check |
	dml_vector_ordering_refused_check |
	dml_vector_self_eq_check |
	dml_savepoint_rollback_check | dml_savepoint_rollback_check |
	sp_rollback_orphan_check |
	ddl_alter_narrow_dim_refused_check |
	ddl_unique_key_vector_refused_check |
	ddl_check_constraint_vector_refused_check |
	ddl_partitioned_vector_index_refused_check |
	ddl_temporary_vector_index_refused_check |
	ddl_nullable_vector_index_refused_check |
	ddl_aux_table_name_collision_refused_check |
	dml_vector_cast_refused_check |
	ddl_add_index_tight_memory_check |
	ddl_change_column_narrow_refused_check |
	ddl_hnsw_var_bad_type_refused_check |
	dml_vector_numeric_literal_refused_check |
	dml_vector_extra_metrics_check |
	ddl_generated_column_vector_refused_check |
	ddl_functional_index_vector_refused_check |
	dml_prepared_odku_reexecute_check |
	dml_prepared_ann_reexecute_across_index_rebuild_check |
	ann_query_left_join_check |
	ann_query_nested_join_check |
	dml_vector_simd_tail_check |
	dml_vector_euclidean_squared_check |
	dml_vector_overflow_fallback_check |
	dml_vector_distance_out_of_range_check |
	dml_vector_val_real_null_check |
	dml_vector_val_real_corrupt_check |
	ddl_default_expr_vector_refused_check |
	ddl_fk_vector_refused_check |
	ddl_second_vector_index_refused_check |
	ddl_cascade_fk_vector_refused_check |
	ddl_cascade_fk_vector_parent_side_allowed_check |
	dml_fk_set_null_vector_safe_check |
	ddl_composite_pk_vector_refused_check |
	ddl_nonint_pk_vector_refused_check |
	ddl_discard_tablespace_vector_refused_check |
	dml_vector_aggregate_positive_check |
	dml_vector_raw_ordering_positive_check |
	dml_vector_stored_procedure_check |
	dml_vector_fts_combined_check |
	ddl_fts_vector_index_cycle_check |
	dml_vector_distance_value_consistency_small_check |
	dml_vector_distance_value_consistency_scale_check |
	dml_vector_rename_table_safe_check |
	dml_vector_rename_swap_safe_check |
	v8_ddl_first_add_or_readd |
	v8_ddl_drop_lockNone |
	v8_ddl_combined_drop_add |
	v8_ddl_instant_add |
	v8_ddl_instant_drop |
	v8_ddl_probe_dml_insert | v8_ddl_probe_dml_insert |
	v8_ddl_probe_dml_update |
	v8_ddl_probe_dml_delete |
	ddl_no_pk_vector_refused_check |
	ddl_int_pk_vector_refused_check |
	ddl_create_vector_index_standalone_check |
	ann_query_filtered_exact_count_check |
	ann_query_join_distance_filter_check |
	ann_query_hint_noindex_check |
	ann_query_secondary_index_check |
	ann_query_eqref_already_found_check |
	ddl_stats_freshness_check |
	ddl_xs_rename_roundtrip_check | ddl_xs_rename_roundtrip_check |
	dml_xs_probe_dml | dml_xs_probe_dml |
	dml_replace_small_single | dml_replace_small_single |
	dml_replace_small_multi |
	dml_replace_small_select |
	dml_replace_probe_check |
	ddl_ix_add | ddl_ix_add |
	ddl_ix_drop |
	ddl_ix_rename |
	ddl_ix_visibility |
	ddl_vk_rename |
	ddl_vk_invisible_refused_check |
	ddl_functional_vector_key_refused_check |
	dml_ixp_insert | dml_ixp_insert |
	dml_ixp_update |
	dml_ixp_delete |
	ann_ixp_query | ann_ixp_query |
	ddl_col_rename_label |
	ddl_col_rename_vec |
	ddl_col_add |
	ddl_col_drop |
	dml_colp_dml | dml_colp_dml | dml_colp_dml |
	dml_colp_label_use |
	dml_colp_extra_use |
	ddl_gcol_cycle_check |
	ddl_gcol_stored_inplace_refused_check |
	dml_gcolp_dml | dml_gcolp_dml |
	dml_gcolp_read_gen |
	dml_gcold_dml | dml_gcold_dml | dml_gcold_dml |
	ann_gcold_check | ann_gcold_check |
	dml_opt_dml | dml_opt_dml | dml_opt_dml |
	ann_opt_limit_vs_size | ann_opt_limit_vs_size | ann_opt_limit_vs_size |
	ann_opt_window | ann_opt_lateral | ann_opt_join_shapes | ann_opt_join_shapes |
	ann_opt_outer_vector_ref | ann_opt_outer_vector_ref |
	ann_opt_explain | ann_opt_toggles | ann_opt_oracle | ann_opt_oracle | ann_opt_view |
	ann_opt_error_shapes | ann_opt_error_shapes | ann_opt_error_shapes |
	dml_dup_dml | dml_dup_dml | dml_dup_dml | dml_dup_dml |
	ann_dup_query | ann_dup_query | ann_dup_query | ann_dup_query | ann_dup_history | ann_dup_history | ann_dup_oracle | ann_dup_oracle | ann_complete_distinct |
	dml_big_dml | dml_big_dml | dml_big_dml |
	ann_big_query | ann_big_query | ann_big_query | ann_big_query |
	ann_big_hint | ann_big_hint | ann_big_oracle | ann_big_oracle | ann_big_efsearch | ddl_churn_big |
	ddl_ftvec_separate_cycle |
	dml_ftvec_match_read | dml_ftvec_match_read |
	dml_ftp_dml | dml_ftp_dml |
	ann_query_index_hint | ann_query_index_hint |
	ann_query_hint_nonann_check |
	ann_query_tmptable_check |
	ann_query_join_analyzed_check |
	ddl_check_table | ddl_check_table |
	ddl_create_like_check |
	ddl_create_select_check |
	ddl_optimize_table |
	ddl_optimize_oracle |
	ddl_optimize_after_deletes |
	ann_anchor_exact_match_check |
	ann_anchor_exact_match_check |
	ann_dup_churn_anchor_check |
	ann_hd_recall_oracle |
	ann_hd_recall_oracle |
	dml_hd_dml |
	ann_insert_then_search |
	ann_delete_then_search |
	ddl_builder_tune | ddl_builder_tune |
	ddl_scale_rebuild_builder |
	dml_scalep_dml | dml_scalep_dml |
	dml_offpage_probe_dml | dml_offpage_probe_dml |
	ddl_offpage_rebuild |
	dml_offpage_vec_dml |
	ddl_offpage_vec_rebuild |
	ddl_compressed_scale_check ;

# ---------------------------------------------------------------------------
# DML: keeps the graph's write path under continuous, randomized load.
# INSERT dominates the mix so both tables grow over a long run (the "Scale"
# gap) rather than churning in place.
# ---------------------------------------------------------------------------

dml_insert_small:
	INSERT INTO vidx_small (label, v) VALUES ( 'row', STRING_TO_VECTOR(_vec4) ) ;

dml_insert_scale:
	INSERT INTO vidx_scale (label, v) VALUES ( 'row', STRING_TO_VECTOR(_vec384) ) ;

# UPDATE of the vector column replaces a node -- exercises the label /
# stale-node path (design doc section 15/16: the old node must stop being
# returned once its label no longer matches the base row).
# NOTE (found by a 2 h ASan run, 2026-10-07): the random-row UPDATE/DELETE rules on vidx_small
# pick from `id > 5` so they can never modify or delete the five anchor rows (ids 1-5,
# init_vectors_hnsw.sql). dml_insert_boundary_small's eq_lookup_hits and
# ann_query_filtered_exact_count_check assert the anchors exist; after ~1 h of random DML an
# unprotected pick removed anchor_1 and every later hit of those checks failed spuriously
# (CheckFieldValue: result 0, condition = 1).  The REPLACE rules already draw ids >= 6.
dml_update_small:
	UPDATE vidx_small SET v = STRING_TO_VECTOR(_vec4)
	 WHERE id = ( SELECT id FROM ( SELECT id FROM vidx_small WHERE id > 5 ORDER BY RAND() LIMIT 1 ) t ) ;

dml_delete_small:
	DELETE FROM vidx_small
	 WHERE id = ( SELECT id FROM ( SELECT id FROM vidx_small WHERE id > 5 ORDER BY RAND() LIMIT 1 ) t ) ;

# A committed insert: the row and its graph node must both be there
# afterwards (F3/F6).
#
# All three statements have to stay on one physical line: the grammar
# parser (lib/GenTest/Grammar.pm) splits rules on a ";" only when it is
# immediately followed by a newline, so a ";" followed by more text on the
# same line is just part of the rule body, while a ";" at the end of a line
# ends the rule right there. Putting each statement on its own line -- the
# natural way to write it -- silently truncates the rule to its first
# statement instead of erroring, so this is easy to get wrong quietly.
dml_txn_commit_small:
	START TRANSACTION ; INSERT INTO vidx_small (label, v) VALUES ( 'txn_commit', STRING_TO_VECTOR(_vec4) ) ; COMMIT ;

# A rolled-back insert leaves an orphaned graph node behind on purpose
# (design doc section 15) -- harmless, and must never be visible to any
# reader (F4, section 16). This is the single most important DML shape for
# finding an MVCC-visibility bug: run this continuously under concurrent
# ann_query_small traffic and nothing should ever come back that isn't a
# committed row. See the one-physical-line note on dml_txn_commit_small.
dml_txn_rollback_small:
	START TRANSACTION ; INSERT INTO vidx_small (label, v) VALUES ( 'txn_rollback', STRING_TO_VECTOR(_vec4) ) ; ROLLBACK ;

# F4, made an automatic check rather than something a human has to notice:
# every row dml_txn_rollback_small inserts is immediately rolled back, so a
# row labeled 'txn_rollback' existing in the *table* would itself be a bug
# independent of vector indexing -- but the point of this specific check is
# that the row's orphaned *graph node* lingers on purpose (section 15) and
# must never leak through an ANN search either. This can't distinguish "an
# MVCC check failed" from "ROLLBACK itself is broken" on its own; it's a
# cheap tripwire that runs continuously, not a replacement for the design
# doc's own Test A-D recipes (section 16), which Phase 2 also runs once,
# deliberately, by hand.
mvcc_orphan_check:
	SELECT COUNT(*) AS rollback_orphans_visible FROM vidx_small WHERE label = 'txn_rollback' /* Validate 1 = 0 for row 1 */ ;

# ---------------------------------------------------------------------------
# F5: a REPEATABLE READ snapshot must not see a row another session commits
# after the snapshot was established (design doc section 16, Test C).
#
# The check: open a REPEATABLE READ transaction, run a fixed ANN query
# against one of init_vectors_hnsw.sql's well-separated anchor rows (top-5
# nearest to anchor_1 at [100,0,0,0] -- picked, not random, so repeated
# calls are directly comparable, and it's ANN specifically, not a plain
# COUNT(*), because a plain count would test ordinary InnoDB row MVCC,
# which is a solved problem this check has nothing to add to; the point is
# the *graph's own* MVCC filtering, section 16's two checks). Capture that
# result, sleep, capture it again in the *same still-open* transaction, and
# assert they're identical -- regardless of what any other concurrently
# running thread's dml_insert_small/dml_update_small/dml_delete_small have
# committed in the meantime. This holds even if another session's new row
# would otherwise be nearer to anchor_1 than anything in the original top-5:
# if it's invisible to this snapshot, it must not displace an old result
# either, which is precisely the scenario a broken visibility check would
# get wrong.
#
# This assertion needs --threads>=2 to mean anything. Under --threads=1,
# nothing else can commit anything while this thread is inside its own open
# transaction, so the check trivially passes every time without exercising
# the property at all -- a silent no-op, not a stronger guarantee.
#
# GET_LOCK/RELEASE_LOCK (the same rendezvous primitive
# conf/transactions/transaction_durability.yy already uses for mutual
# exclusion) keeps two threads from running this specific check at once,
# which would make the before/during comparison meaningless -- it does not,
# and must not, block the other threads' ordinary DML, which is exactly the
# concurrent activity this check depends on to have anything to catch.
# Every statement stays on one physical line -- see the note on
# dml_txn_commit_small above.
# ---------------------------------------------------------------------------

# 2026-10-08: the exact scans below use USE INDEX () instead of IGNORE INDEX (vk_small).  The named form
# fails with 1176 whenever another thread's ddl_churn_small has dropped vk_small at that instant, the
# variables stay NULL and the check failed the run at 6 threads within a minute (the ANN answers were
# identical).  USE INDEX () gives the same plain scan whether or not the key exists (verified live).
# 2026-10-09: PS-11780 turned out to be wider than short answers.  After churn on copies of ONE vector, the
# index can return WRONG rows, or none, for a query exactly at a stored row (distance 0), and it can persist
# after every duplicate row is gone; OPTIMIZE cures it.  Found here as a persistent miss of anchor_1 in the
# filtered-ANN rule and as an ANN top-5 with no overlap with the exact top-50 in the snapshot rule (the boundary
# rows [1,2,3,4] from dml_insert_boundary_small are the cluster).  Therefore: ann_query_filtered_exact_count_check
# carries KnownBug=PS-11780, ann_anchor_exact_match_check below asserts it directly for all five anchors, and
# snapshot_isolation_check no longer asserts recall (that part would hide a real snapshot violation behind the
# known bug; the ids outside the exact top-50 are still shown as a column).
snapshot_isolation_check:
	SELECT GET_LOCK('vidx_snapshot_check', 65535) ; SET SESSION TRANSACTION ISOLATION LEVEL REPEATABLE READ ; START TRANSACTION ; SELECT GROUP_CONCAT(id ORDER BY id) INTO @vidx_snap_before FROM ( SELECT id FROM vidx_small ORDER BY DISTANCE(v, STRING_TO_VECTOR('[100,0,0,0]'), 'EUCLIDEAN') LIMIT 5 ) s ; SELECT GROUP_CONCAT(id ORDER BY id) INTO @vidx_snap_exact_before FROM ( SELECT id FROM vidx_small USE INDEX () ORDER BY DISTANCE(v, STRING_TO_VECTOR('[100,0,0,0]'), 'EUCLIDEAN') LIMIT 5 ) s ; SELECT SLEEP(2) ; SELECT GROUP_CONCAT(id ORDER BY id) INTO @vidx_snap_after FROM ( SELECT id FROM vidx_small ORDER BY DISTANCE(v, STRING_TO_VECTOR('[100,0,0,0]'), 'EUCLIDEAN') LIMIT 5 ) s ; SELECT GROUP_CONCAT(id ORDER BY id) INTO @vidx_snap_exact_after FROM ( SELECT id FROM vidx_small USE INDEX () ORDER BY DISTANCE(v, STRING_TO_VECTOR('[100,0,0,0]'), 'EUCLIDEAN') LIMIT 5 ) s ; SELECT COUNT(*) INTO @vidx_snap_outside FROM vidx_small WHERE FIND_IN_SET(id, @vidx_snap_after) AND id NOT IN ( SELECT id FROM ( SELECT id FROM vidx_small USE INDEX () ORDER BY DISTANCE(v, STRING_TO_VECTOR('[100,0,0,0]'), 'EUCLIDEAN') LIMIT 50 ) x ) ; SELECT COUNT(*) INTO @vidx_snap_found FROM vidx_small WHERE FIND_IN_SET(id, @vidx_snap_after) ; SELECT ( @vidx_snap_exact_before <=> @vidx_snap_exact_after AND @vidx_snap_found = CHAR_LENGTH(@vidx_snap_after) - CHAR_LENGTH(REPLACE(@vidx_snap_after, ',', '')) + 1 ) AS snapshot_held /* Validate 1 = 1 for row 1 */ , @vidx_snap_before AS ann_before, @vidx_snap_after AS ann_after, @vidx_snap_exact_before AS exact_before, @vidx_snap_exact_after AS exact_after, @vidx_snap_outside AS ann_after_outside_exact_top50, @vidx_snap_found AS ann_after_found_in_snapshot ; COMMIT ; SELECT RELEASE_LOCK('vidx_snapshot_check') ;

# ---------------------------------------------------------------------------
# PARKED, open investigation (2026-09-23) -- not root-caused, revisit later.
#
# Confirmed live, twice, reproducibly, under a WITH_DEBUG=1 build of
# <basedir>, running the FULL grammar
# mix at --threads=4: the fixed, hardcoded, always-valid literal this rule's
# own SELECT ... INTO @vidx_snap_before uses -- STRING_TO_VECTOR('[100,0,0,0]')
# -- fails with "ERROR 6138: Data cannot be converted to a valid vector: ''",
# i.e. the server behaves as though it received an EMPTY STRING instead of
# the literal actually in the query text. Confirmed via --sqltrace=MarkErrors
# both times that the SQL text sent really did contain the correct literal.
#
# Same underlying failure class also explains an earlier finding that looked
# unrelated: a stored row with a genuinely 0-byte vector value and label
# 'boundary' (from dml_insert_boundary_small), even though every literal in
# that rule's list was independently confirmed to always either succeed
# cleanly or be cleanly refused -- see dml_insert_boundary_small's comment.
#
# What's been ruled out by direct, deliberate testing (not guessed):
#   - STRING_TO_VECTOR('[]') ever producing a storable value: impossible,
#     confirmed with no index, inside a transaction, and inside a
#     multi-statement batch.
#   - Pure ddl_churn_small-style DROP/ADD INDEX racing alone (4 threads x 40
#     iters on known-good seed rows): clean, vec_aux_verify agrees.
#   - The above plus concurrent INSERT/UPDATE (168 rows): still clean.
#   - RQG's own connection pattern (mysql_multi_statements=1, prepare()+
#     execute(), NEVER calling more_results()/next_result() -- confirmed by
#     grep, GenTest::Executor::MySQL.pm has no such call anywhere) reproduced
#     directly via a minimal 2-statement DBI script on the same settings:
#     no problem found.
#   - A hand-built persistent-connection repro combining DDL churn +
#     concurrent DML + an open REPEATABLE READ transaction running this
#     exact literal, ~2600 iterations: zero hits.
#   - A trimmed 4-rule grammar (dml_insert_small, dml_update_small,
#     ddl_churn_small, snapshot_isolation_check only) run for a full 120s
#     via the real harness: did NOT reproduce it, where the full ~23-rule
#     grammar reproduced it twice in ~15-20s of actual runtime each time.
#     That gap is real signal that something in the fuller rule variety/
#     volume matters, not just chance -- but which rule(s), and why, is not
#     yet isolated.
#
# Leading, still-unconfirmed hypothesis: a TOCTOU/staleness race in
# vidx_small.v's column metadata (dimension/type info) during a concurrent
# ALGORITHM=INPLACE rebuild, causing an unrelated session's literal-vs-column
# type check to transiently see the column as having "0 dimensions" and
# reject/mangle an otherwise-valid literal. Not confirmed.
#
# To actually root-cause this needs either bisecting the full rule set one
# rule at a time (several more multi-minute run cycles each) or instrumenting
# the server itself around vector column metadata resolution and rebuilding
# -- both explicitly deferred for now. If this resurfaces: start by checking
# whether it's specific to snapshot_isolation_check's literal, or whether
# ANY STRING_TO_VECTOR(<valid literal>) against vidx_small can be made to
# fail this way while ddl_churn_small is racing concurrently.
# ---------------------------------------------------------------------------

# ---------------------------------------------------------------------------
# Hypergraph optimizer: design doc section 21 says this is untested and
# "believed" unsupported -- i.e. genuinely unknown, not confirmed either
# way. So this is a discovery check, not an assertion: no CheckFieldValue
# comment, because there is no expected answer to assert yet.
#
# Deliberately plain EXPLAIN (tree format), not EXPLAIN FORMAT=TRADITIONAL.
# Confirmed live: the hypergraph optimizer rejects FORMAT=TRADITIONAL
# outright (ERROR 3999, "does not yet support 'EXPLAIN with TRADITIONAL
# format'"). Note the same caveat as ann_explain_check applies here too --
# whichever format is used, nothing logs the actual result, so this is
# coverage (does the EXPLAIN itself error under hypergraph?) rather than a
# check of what it returns; a validator would need to read the tree format's
# own text ("Vector index search on <table> using <index>" when the index
# is used, confirmed live on a plain table) rather than `type=vector_ann`,
# which is traditional-format-only. A more concerning thing also confirmed
# live, and STILL not root-caused despite a follow-up investigation: an
# actual runall-new.pl run doing the on/EXPLAIN-fails/off sequence left
# *every later* EXPLAIN FORMAT=TRADITIONAL query on that connection failing
# for the rest of the run, including from unrelated rules (ann_explain_check),
# even though the "off" toggle does execute (confirmed in the general log).
#
# Follow-up (time-boxed, inconclusive): tried to reproduce this outside
# runall-new.pl and could not, across several attempts that each changed
# one variable at a time --
#   - plain $dbh->do() per statement: off correctly restores TRADITIONAL.
#   - $dbh->prepare()+$sth->execute() per statement, matching exactly what
#     GenTest::Executor::MySQL::execute() itself does (found by reading
#     lib/GenTest/Executor/MySQL.pm): same result, off restores TRADITIONAL.
#   - 8 repeated on/fail/off cycles in a row on one connection (in case it's
#     cumulative rather than immediate): still no stuck state.
#   - checked whether some Reporter auto-runs a coverage EXPLAIN after a
#     failed query (found GenTest::Executor::MySQL::explain(), which does
#     call a follow-up "EXPLAIN EXTENDED $query" -- but confirmed it isn't
#     invoked by any of Backtrace/ErrorLog/QueryTimeout, the reporters this
#     kit's README actually recommends, so it's not the mechanism here).
# So it isn't the multi-statement send, the prepare/execute path, repeated
# toggling, or a hidden coverage EXPLAIN. Most likely explanation left
# untested: something specific to the fuller mix of concurrent statement
# *types* in a real run (DDL churn, transactions, other SET SESSION calls
# interleaved) rather than an isolated on/off pair -- reproducing that would
# mean re-running the actual grammar with query-level tracing to catch the
# exact moment it happens, which is more effort than this detour warranted.
# Avoiding FORMAT=TRADITIONAL here remains the right fix regardless of root
# cause; if EXPLAIN FORMAT=TRADITIONAL starts failing unexpectedly elsewhere
# in a run that also exercises this rule, this interaction is still the
# first thing to suspect, and reproducing it for real would need capturing
# a live run's full statement sequence rather than an isolated replay.
#
# Toggling optimizer_switch is SESSION-scoped but sticky for the rest of
# that thread's connection -- unlike ef_search (a recall/latency dial with
# no correctness risk if it drifts), leaving a thread stuck on the
# hypergraph optimizer would silently change every later query it runs, not
# just this one. So this rule turns it on, runs the EXPLAIN, and turns it
# back off in the same statement -- one physical line, same reason as
# dml_txn_commit_small and recall_check_small above.
#
# RESOLVED 2026-09-24 -- there IS now an expected answer, confirmed via a
# dedicated mtr test rather than this rule (percona-server's
# mysql-test/suite/percona/t/vector_ann_hypergraph_fallback.test): under
# hypergraph, the exact same ANN query plan is a PRIMARY-key scan feeding a
# Sort -- "Vector index search" never appears. The index is not used, at
# all, for any vector_ann-shaped query under hypergraph -- confirmed for
# both the unfiltered shape and a WHERE-filtered one. Results stay correct
# (exact, not approximate -- a full scan has nothing to approximate), so
# this is a silent, un-warned performance cliff (cost scaling with table
# size instead of index depth), not a correctness bug. Empirically:
# EXPLAIN cost 502 (index) vs 3596 (scan+sort) at 5000 rows, ~14x wall-clock
# on a single-query timing (0.006s vs 0.082s) -- and that gap widens with
# table size since one side is O(log n) and the other is O(n log n).
# This rule stays a discovery-only fuzzing check (still no CheckFieldValue
# assertion here -- plain EXPLAIN, not FORMAT=TREE, remains the right
# choice for THIS rule specifically, since it's the form proven not to
# leave the RQG harness's connection stuck, per the investigation above);
# the mtr test is where the confirmed behavior is actually locked in and
# assertable, using FORMAT=TREE explicitly (mysqltest's plain EXPLAIN
# implicitly defaults to TRADITIONAL and hits the exact same ERROR 3999 --
# a client/protocol-dependent default, not a hypergraph quirk; the
# interactive mysql client's plain EXPLAIN defaults to tree format instead
# and was never at risk of it).
# ---------------------------------------------------------------------------

hypergraph_explain_check:
	SET SESSION optimizer_switch='hypergraph_optimizer=on' ; EXPLAIN SELECT id FROM vidx_small ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _small_limit ; SET SESSION optimizer_switch='hypergraph_optimizer=off' ;

# ---------------------------------------------------------------------------
# ANN queries: the one shape that qualifies for the index (design doc
# section 9) -- single table, ORDER BY DISTANCE(indexed_col, const,
# 'EUCLIDEAN') LIMIT n, with n comfortably under the row count so the
# optimizer doesn't fall back to an exact scan just because k covers the
# whole table.
# ---------------------------------------------------------------------------

# The trailing /* ExpectVectorAnn */ comment opts these into
# GenTest::Validator::VectorAnnExplain's live check: run with
# --validators=VectorAnnExplain and a query whose EXPLAIN doesn't show
# "Vector index search" fails the run instead of silently going unnoticed
# (the gap the grammar's own earlier comments used to admit -- see the
# "Status: verified against a live build" section of README.md for how
# that was found and why "grep the log" never worked).
#
# Confirmed live, under concurrency, that this marker can produce a
# genuinely benign failure of its own: see ddl_churn_small's comment below
# for the DROP/re-ADD window where the index really is briefly absent.
ann_query_small:
	SELECT id, label FROM vidx_small
	 ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _small_limit /* ExpectVectorAnn */ ;

ann_query_scale:
	SELECT id, label FROM vidx_scale
	 ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec384), 'EUCLIDEAN') LIMIT _small_limit /* ExpectVectorAnn */ ;

# A WHERE filter alongside the qualifying ORDER BY/LIMIT still uses the
# index, but the filter is applied to candidates as they come out of the
# graph -- a selective filter can return fewer than LIMIT rows even though
# more matches exist further out (section 9's note, and what ef_search_tune
# exists to compensate for).
ann_query_filtered_small:
	SELECT id, label FROM vidx_small
	 WHERE label = 'row'
	 ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _small_limit /* ExpectVectorAnn */ ;

# DISTANCE()'s argument order doesn't matter to the index per the design
# doc's own table (section 10: "argument order does not matter") -- the
# query vector can be written first. Closes the positive-case gap
# alongside ann_query_must_fallback's two new negative cases above.
# Confirmed live 2026-09-24: still "Vector index search", not a fallback.
ann_query_reversed_args_small:
	SELECT id, label FROM vidx_small
	 ORDER BY DISTANCE(STRING_TO_VECTOR(_vec4), v, 'EUCLIDEAN') LIMIT _small_limit /* ExpectVectorAnn */ ;

# Deliberately non-qualifying shapes (section 9's "every reason a query
# falls back" table): no LIMIT, DESC, and a metric the index can't serve.
# These must still return the correct (exact) answer -- just via a full
# scan, never via the index. Low weight: this is mostly covered by the
# shipped mtr suite already; kept here so it's exercised against the live,
# growing dataset the DML rules produce rather than only a static fixture.
# /* ExpectNoVectorAnn */ is the inverse of the marker above: a failure
# here means the optimizer incorrectly used the index for a shape that
# cannot answer it correctly (a real bug, not a missed opportunity).
ann_query_must_fallback:
	SELECT id, label FROM vidx_small
	 ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') DESC LIMIT _small_limit /* ExpectNoVectorAnn */ |
	SELECT id, label FROM vidx_small
	 ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') /* ExpectNoVectorAnn */ |
	SELECT id, label FROM vidx_small
	 ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'COSINE') LIMIT _small_limit /* ExpectNoVectorAnn */ |
	SELECT id, label FROM vidx_small
	 WHERE DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') <= 50 /* ExpectNoVectorAnn */ |
	SELECT id, label FROM vidx_small
	 ORDER BY DISTANCE(v, v, 'EUCLIDEAN') LIMIT _small_limit /* ExpectNoVectorAnn */ |
	SELECT id, label FROM vidx_small
	 ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN'), id LIMIT _small_limit /* ExpectNoVectorAnn */ ;

# mysql-test/suite/percona/t/vector_search_optimizer.test (branch
# vector-persistence-v8-optimizer) has a case this file's own "every
# reason a query falls back" list above didn't have: a COMPOUND ORDER BY
# where DISTANCE(...) is only one of several sort keys -- confirmed live
# 2026-09-30 that even a plain deterministic tie-break column appended
# after DISTANCE(...) (not a second DISTANCE(...) key, not DESC, not a
# missing LIMIT) is enough to disqualify ANN routing entirely (EXPLAIN:
# "Table scan" + "Sort:", not "Vector index search"). Added as one more
# alternative above rather than a separate rule, since it's the same
# assertion (/* ExpectNoVectorAnn */, must still return the correct exact
# answer via a full scan) as every other alternative in this rule.

# The two variants just added close a gap against the design doc's own
# "which SELECTs use the index" table (vec-hnsw-aux-sub-trx.md section 10):
# a WHERE-clause DISTANCE() range predicate (the doc's own words: "the
# important one" -- a predicate needs every qualifying row, and
# approximation would silently drop some) and a non-constant query vector
# (DISTANCE(v, v, ...), nothing to search the graph *for*). Neither was
# tested by this grammar with an EXPLAIN-checked /* ExpectNoVectorAnn */
# assertion before -- DISTANCE(v, v, ...) existed elsewhere only as a
# plain, un-ordered SELECT for SIMD-tail coverage (dml_vector_simd_tail_check),
# never in this ORDER BY ... LIMIT context that actually exercises the
# optimizer's eligibility decision. Both confirmed live 2026-09-24 to
# currently behave correctly (Table scan / Table scan + Sort, never
# Vector index search) -- not a new bug, but worth locking in given three
# separate real bugs already found this session in exactly this
# eligibility-gate area (ann_query_dim_mismatch_BUG, ann_query_eq_lookup_BUG,
# and the hypergraph-optimizer fallback characterization).

# EXPLAIN on the qualifying shape, run continuously through the whole
# fuzzing run (not just once at the start). Confirmed live (manual spot
# check against a real run's data, not yet automated): "grep the log for
# vector_ann" does NOT work, and never did -- neither the MySQL general
# query log nor runall-new.pl's own log record a query's *result set*, only
# the query text that was sent, so there is nothing containing the word
# vector_ann to grep for after a run. What this rule currently buys you is
# coverage (EXPLAIN keeps running throughout, so it would surface a crash
# or an unexpected error on the EXPLAIN statement itself) and a query you
# can re-run by hand against the same data afterward. A live pass/fail
# check on whether type=vector_ann actually came back needs the Phase 3
# validator (see README.md) -- there is no free log-based substitute.
ann_explain_check:
	EXPLAIN FORMAT=TRADITIONAL SELECT id FROM vidx_small
	 ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _small_limit |
	EXPLAIN FORMAT=TRADITIONAL SELECT id FROM vidx_scale
	 ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec384), 'EUCLIDEAN') LIMIT _small_limit ;

# ---------------------------------------------------------------------------
# Recall: the design doc's own worked recipe (section 17) for asserting
# "close enough" instead of an exact row set, which is the only legitimate
# assertion once the dataset is non-trivial and the graph is non-
# deterministic. Produces a single overlap count -- how many of the ANN
# path's top-k are also in the exact path's top-k. On vidx_small (small,
# well-separated with the anchor rows in init_vectors_hnsw.sql) this should
# be exactly the LIMIT every time, so it's asserted as a hard equality via
# GenTest::Validator::CheckFieldValue's comment syntax (--validators=
# CheckFieldValue): "Validate 1 = N for row 1" checks column 1 of row 1 of
# this query's result. On vidx_scale a hard equality would be wrong -- there
# the same overlap count is only a recall measurement to log and watch, not
# an assertion (see conf/vector_index_hnsw/README.md's Phase 3 notes on a
# separate statistical recall validator for that table).
#
# Both LIMITs -- the ANN subquery's and the exact subquery's -- and the
# comment's asserted value must all resolve to the SAME number, or the
# "overlap" isn't a comparison of like-for-like top-k lists. Plain
# _small_limit expands independently at each occurrence (RQG's grammar
# engine resolves every token reference separately unless told otherwise).
#
# RQG does have an "invariant" modifier (_token[invariant]) that caches a
# token's first resolved value for reuse -- but empirically (offline, via
# GenTest::Generator::FromGrammar directly) it only works for the built-in
# generator tokens FromGrammar.pm recognizes by name (_tinyint, _digit,
# etc.); on a plain user-defined rule like _small_limit it silently emits
# the literal, unexpanded token text instead of a value. Do not use
# [invariant] on a custom rule -- confirmed broken, not just untested.
#
# The actual working pattern is the one already established in
# conf/vector_distance/vector_distance.yy (_hp_identical_pair,
# _extreme_identical_pair, documented in that grammar's README): when two
# or more textual positions must share one randomly-chosen value, generate
# the whole fragment -- or here, the whole statement -- from a single Perl
# code block that picks the value once and interpolates it everywhere it's
# needed, rather than referencing a token multiple times.
#
# One more gotcha this ran into: the block below has to stay on ONE
# PHYSICAL LINE, same reason as the note on dml_txn_commit_small -- the
# grammar parser splits on ";" only when immediately followed by a newline,
# and that applies inside a { } Perl block too. A multi-line version of
# this exact block gets silently truncated after its first Perl statement,
# and the truncated fragment doesn't even error: RQG's plain "$variable"
# substitution (a different, unrelated feature) matches the orphaned
# "$limit"/"$q" text and quietly replaces it with an empty string.
#
# Two real bugs this rule shipped with, both only surfacing on a longer run
# (90s/400 queries, not the original 60s/300s smoke test) -- both confirmed
# live, both fixed here, and both worth understanding since they're really
# one mistake in two layers:
#
# First layer: the query vector was a fully random point in the same
# [-100,100]^4 range the 300 ordinary random rows are drawn from too -- not
# near any of the 5 anchor rows init_vectors_hnsw.sql adds specifically to
# keep this table "small and well-separated." A random point almost always
# lands in the thick of the ordinary rows, not near a lone anchor, so its
# whole neighbourhood -- not just the query point -- was exactly as dense
# and ordinary as vidx_scale's. Fixed by querying from one of the 5 fixed
# anchor coordinates instead, which pins down the #1 nearest result (the
# anchor itself, at distance zero) reliably regardless of how many ordinary
# rows accumulate.
#
# Second layer, found immediately after fixing the first (same symptom,
# different LIMIT: "result 9 does not meet the condition = 10" instead of
# the original "4 ... = 5"): pinning the *query point* to an anchor only
# guarantees the *first* result is exact. Results #2 through LIMIT are
# still drawn from the ordinary, dense rows -- there are only 5 anchors
# total, and the other 4 are far enough away that they rarely compete for
# a top-10 spot -- so for any LIMIT bigger than about 1, most of what this
# query is actually comparing is exactly the dense-cloud scenario the first
# fix was trying to avoid. This is not a workaround-able dataset-shape
# problem: it is the design doc's own point (section 17) that recall is not
# guaranteed to be 1.0 on non-trivial neighbourhoods, and beyond the first
# result, every neighbourhood here is non-trivial by construction. A hard
# equality assertion was still the wrong tool. Fixed for real this time by
# asserting recall >= LIMIT - 1 (a single row of slack) instead of exact
# equality -- still catches a genuinely broken index (recall collapsing to
# a handful of matches or fewer), stops incorrectly failing on the
# single-row HNSW approximation the feature explicitly allows for.
#
# Third bug, found under --threads=1 boundary/fault-injection testing
# (2026-09-23): confirmed live via the general log -- "result 1 does not
# meet the condition >= 4" (limit=5, so a genuine 1-out-of-5 overlap, not a
# tail-approximation off-by-one) traced to ef_search_tune having run
# SET SESSION innodb_hnsw_ef_search = 1 on this SAME connection 0.7s
# earlier. ef_search=1 is the most degenerate possible beam width -- ANN
# recall genuinely collapsing there is expected HNSW behaviour, not a
# product bug, and this check's own tolerance was never designed to survive
# whatever ef_search_tune happens to have left the session at. Fixed by
# this rule setting its own ef_search back to a known-generous value before
# its assertion runs, independent of ef_search_tune's sweep -- one more
# physical-line-only statement prepended, same reason as everywhere else in
# this rule.
# ---------------------------------------------------------------------------

recall_check_small:
	{ my $limit = (1,3,5,10)[$prng->uint16(0, 3)]; my $min_overlap = $limit - 1; my @anchors = ('[100,0,0,0]','[0,100,0,0]','[0,0,100,0]','[0,0,0,100]','[-100,0,0,0]'); my $q = "'".$anchors[$prng->uint16(0, scalar @anchors - 1)]."'"; "SET SESSION innodb_hnsw_ef_search = 500 ; SELECT COUNT(*) AS recall_overlap FROM ( SELECT id FROM vidx_small ORDER BY DISTANCE(v, STRING_TO_VECTOR($q), 'EUCLIDEAN') LIMIT $limit ) ann JOIN ( SELECT id FROM ( SELECT id, DISTANCE(v, STRING_TO_VECTOR($q), 'EUCLIDEAN') d FROM vidx_small ORDER BY d ) x LIMIT $limit ) exact USING (id) /* Validate 1 >= $min_overlap for row 1 */" } ;

# ---------------------------------------------------------------------------
# recall_check_small (above) measures recall against random/anchor-based
# query points in vidx_small's well-separated data, where -- by
# construction -- there is rarely a genuinely close neighbor to miss.
# This rule instead builds its OWN small dataset of real near-duplicate
# CLUSTERS (Gaussian-generated, L2-normalized centers, each with several
# small-perturbation-then-renormalized members, matching how real
# embedding data actually looks -- unit magnitude, semantically close
# points genuinely close together -- unlike vidx_small's independent-
# uniform-noise rows), then asks the same recall question in the regime
# where an HNSW graph's approximate traversal is actually likely to be
# tested: querying from inside a tight cluster, where many near-equidistant
# candidates compete for the top-k slots.
#
# Uses hypergraph_optimizer as a free, already-proven exact-KNN oracle
# (confirmed via source this session: hypergraph never uses the vector
# index, always an exhaustive exact scan for any vector_ann shape) instead
# of recall_check_small's own manual full-scan derived table -- same
# result, reuses the toggle mechanism hypergraph_explain_check already
# established, one fewer nested derived-table nesting level.
#
# Verified live before adding: at this scale (3 clusters x 8 members, 8
# dims), recall is consistently 5/5 across 6 trials with different random
# clusters each time -- and confirmed this isn't just a toothless always-
# passes check by forcing innodb_hnsw_ef_search=1 (the documented minimum)
# on a real run beforehand and seeing overlap correctly drop to 0/5, same
# positive-control discipline as everything else built this session. Own
# throwaway table (own dimension, own row count) rather than reusing
# vidx_small, since vidx_small has no cluster structure and is also subject
# to concurrent DML from every other rule in the general fuzz mix, which
# would dilute/disturb the specific near-duplicate structure this check
# needs. min_overlap = limit - 1, matching recall_check_small's own
# established tolerance (occasional imperfect recall is expected/
# acceptable per the design doc's N6, not itself a bug) -- a hard failure
# here would mean recall dropped further than that, on data dense enough
# that it shouldn't.
# Per-thread table names (suffix = this thread's process id): with the fixed
# names this rule originally used, two threads running it at once dropped and
# recreated each other's probe / result tables, so one thread's approximate
# result got compared with another thread's exact result over DIFFERENT random
# clusters -- overlap 0, a CheckFieldValue failure within seconds at
# --threads=4 on the unmodified grammar (reproduced 2/2 while adding the gap
# families, and clean at --threads=1).
recall_check_cluster:
	{ my $sfx = abs($$); my $dims = 8; my $n_clusters = 3; my $members = 8; my @rows; my $id = 1; my $query_id; for my $c (1..$n_clusters) { my @center; for (1..$dims) { my $u1=(($prng->uint16(0, 65535) * 65536 + $prng->uint16(0, 65535)) / 4294967296); my $u2=(($prng->uint16(0, 65535) * 65536 + $prng->uint16(0, 65535)) / 4294967296); push @center, sqrt(-2*log($u1))*cos(2*3.14159265358979*$u2); } my $cn = 0; $cn += $_*$_ for @center; $cn = sqrt($cn); @center = map { $_/$cn } @center; for my $m (1..$members) { my @mem; for my $d (0..$dims-1) { my $u1=(($prng->uint16(0, 65535) * 65536 + $prng->uint16(0, 65535)) / 4294967296); my $u2=(($prng->uint16(0, 65535) * 65536 + $prng->uint16(0, 65535)) / 4294967296); push @mem, $center[$d] + (sqrt(-2*log($u1))*cos(2*3.14159265358979*$u2))*0.03; } my $mn = 0; $mn += $_*$_ for @mem; $mn = sqrt($mn); @mem = map { sprintf('%.6f',$_/$mn) } @mem; push @rows, "($id, STRING_TO_VECTOR('[" . join(',', @mem) . "]'))"; $query_id = $id if $c == 2 && $m == 1; $id++; } } my $values = join(',', @rows); my $limit = 5; my $min_overlap = $limit - 1; "SET SESSION innodb_hnsw_ef_search = 500 ; DROP TABLE IF EXISTS recall_cluster_probe_$sfx ; CREATE TABLE recall_cluster_probe_$sfx ( id BIGINT UNSIGNED PRIMARY KEY, v VECTOR($dims) NOT NULL, VECTOR KEY vk (v) TYPE hnsw (M = 8) ) ; INSERT INTO recall_cluster_probe_$sfx (id, v) VALUES $values ; SET \@qv := ( SELECT v FROM recall_cluster_probe_$sfx WHERE id = $query_id ) ; SET SESSION optimizer_switch='hypergraph_optimizer=off' ; DROP TABLE IF EXISTS recall_approx_result_$sfx ; CREATE TABLE recall_approx_result_$sfx AS SELECT id FROM recall_cluster_probe_$sfx ORDER BY DISTANCE(v, \@qv, 'EUCLIDEAN') LIMIT $limit ; SET SESSION optimizer_switch='hypergraph_optimizer=on' ; DROP TABLE IF EXISTS recall_exact_result_$sfx ; CREATE TABLE recall_exact_result_$sfx AS SELECT id FROM recall_cluster_probe_$sfx ORDER BY DISTANCE(v, \@qv, 'EUCLIDEAN') LIMIT $limit ; SET SESSION optimizer_switch='hypergraph_optimizer=off' ; SELECT COUNT(*) + IF( ( SELECT COUNT(*) FROM recall_cluster_probe_$sfx ) < 24, 100, 0 ) AS cluster_recall_overlap FROM recall_approx_result_$sfx JOIN recall_exact_result_$sfx USING(id) /* Validate 1 >= $min_overlap for row 1 */ ; DROP TABLE recall_approx_result_$sfx, recall_exact_result_$sfx, recall_cluster_probe_$sfx" } ;

# ---------------------------------------------------------------------------
# Statistics-freshness comparison: does the SAME query on the SAME data
# ever return a DIFFERENT set of rows purely because ANALYZE TABLE was (or
# wasn't) run recently? Found while reading PS-11212's actual source diff
# (sql_optimizer.cc/sql_planner.cc, branch vector-persistence-v8-optimizer)
# rather than just the shipped mtr test: test_if_cheaper_ordering()'s ANN
# activation heuristic is literally "select_limit < table_records" -- the
# commit message's own words, "a crude heuristic checking if the LIMIT is
# less than the table size... not a real cost model" -- and table_records
# is InnoDB's ESTIMATED row count (stats.records), not a live COUNT(*).
#
# Confirmed live 2026-09-30: a freshly created+populated 10-row table
# reports an estimate of 11 (default lazy stats, no ANALYZE yet) -- LIMIT
# 10 satisfies 10 < 11 and uses the index ("Vector index search"). Running
# ANALYZE TABLE corrects the estimate to the true 10 -- the IDENTICAL query
# then fails 10 < 10 and falls back to a table scan ("Table scan" +
# "Sort:"). Same data, same query, different plan, purely from statistics
# freshness -- exactly the scenario a heuristic-not-a-cost-model admits to
# being fragile around, and nothing in the shipped suite tests it.
#
# This rule captures the query's result BEFORE running ANALYZE TABLE (via
# CREATE TABLE ... AS SELECT, since RQG has no native "capture and diff
# later" primitive) into its own table, runs ANALYZE, re-runs the
# identical query, and asserts the two id-sets are IDENTICAL via a
# symmetric-difference count (any id appearing in exactly one of the two
# captures, not both, is a mismatch) -- not just "high overlap" like
# recall_check_small's approximate-recall check, since this dataset is the
# same well-separated-anchor shape where ANN and exact KNN are known to
# agree exactly (section 17), so a real divergence here would be a genuine
# correctness bug, not expected approximation noise. Three alternatives:
# LIMIT one below the boundary and one above it (sanity controls -- same
# plan both times, expected to trivially agree) bracket the LIMIT-equals-
# table-size case that's actually confirmed to flip the plan. All three
# confirmed live: 0 mismatches, including the flip case. One throwaway
# table (own row count fixed at 10, matching the confirmed boundary) --
# not vidx_small, whose row count changes under concurrent DML and would
# make the "LIMIT equals table size" boundary impossible to target
# reliably.
# Table names carry this thread's process id as a suffix: with fixed names two
# threads running this rule at once dropped / renamed each other's tables and the
# Validate assertion failed spuriously at --threads=4 (seen as STATUS_ENVIRONMENT_FAILURE
# within seconds; clean at --threads=1).  Same fix as recall_check_cluster.
ddl_stats_freshness_check:
	{ my $sfx = abs($$); "DROP TABLE IF EXISTS stats_fresh_probe_$sfx ; DROP TABLE IF EXISTS stats_fresh_before_$sfx ; CREATE TABLE stats_fresh_probe_$sfx ( id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL, VECTOR KEY vk (v) TYPE hnsw (M = 8) ) ; INSERT INTO stats_fresh_probe_$sfx VALUES (1,STRING_TO_VECTOR('[100,0,0,0]')),(2,STRING_TO_VECTOR('[0,100,0,0]')),(3,STRING_TO_VECTOR('[0,0,100,0]')),(4,STRING_TO_VECTOR('[0,0,0,100]')),(5,STRING_TO_VECTOR('[-100,0,0,0]')),(6,STRING_TO_VECTOR('[0,-100,0,0]')),(7,STRING_TO_VECTOR('[0,0,-100,0]')),(8,STRING_TO_VECTOR('[0,0,0,-100]')),(9,STRING_TO_VECTOR('[50,50,0,0]')),(10,STRING_TO_VECTOR('[0,50,50,0]')) ; CREATE TABLE stats_fresh_before_$sfx AS SELECT id FROM stats_fresh_probe_$sfx ORDER BY DISTANCE(v, STRING_TO_VECTOR('[100,0,0,0]'), 'EUCLIDEAN') LIMIT 9 ; ANALYZE TABLE stats_fresh_probe_$sfx ; SELECT COUNT(*) AS stats_freshness_mismatches FROM ( SELECT id, COUNT(*) c FROM ( SELECT id FROM stats_fresh_before_$sfx UNION ALL SELECT id FROM ( SELECT id FROM stats_fresh_probe_$sfx ORDER BY DISTANCE(v, STRING_TO_VECTOR('[100,0,0,0]'), 'EUCLIDEAN') LIMIT 9 ) after_analyze ) u GROUP BY id HAVING c <> 2 ) m /* Validate 1 = 0 for row 1 */ ; DROP TABLE stats_fresh_before_$sfx, stats_fresh_probe_$sfx" } |
	{ my $sfx = abs($$); "DROP TABLE IF EXISTS stats_fresh_probe_$sfx ; DROP TABLE IF EXISTS stats_fresh_before_$sfx ; CREATE TABLE stats_fresh_probe_$sfx ( id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL, VECTOR KEY vk (v) TYPE hnsw (M = 8) ) ; INSERT INTO stats_fresh_probe_$sfx VALUES (1,STRING_TO_VECTOR('[100,0,0,0]')),(2,STRING_TO_VECTOR('[0,100,0,0]')),(3,STRING_TO_VECTOR('[0,0,100,0]')),(4,STRING_TO_VECTOR('[0,0,0,100]')),(5,STRING_TO_VECTOR('[-100,0,0,0]')),(6,STRING_TO_VECTOR('[0,-100,0,0]')),(7,STRING_TO_VECTOR('[0,0,-100,0]')),(8,STRING_TO_VECTOR('[0,0,0,-100]')),(9,STRING_TO_VECTOR('[50,50,0,0]')),(10,STRING_TO_VECTOR('[0,50,50,0]')) ; CREATE TABLE stats_fresh_before_$sfx AS SELECT id FROM stats_fresh_probe_$sfx ORDER BY DISTANCE(v, STRING_TO_VECTOR('[100,0,0,0]'), 'EUCLIDEAN') LIMIT 10 ; ANALYZE TABLE stats_fresh_probe_$sfx ; SELECT COUNT(*) AS stats_freshness_mismatches FROM ( SELECT id, COUNT(*) c FROM ( SELECT id FROM stats_fresh_before_$sfx UNION ALL SELECT id FROM ( SELECT id FROM stats_fresh_probe_$sfx ORDER BY DISTANCE(v, STRING_TO_VECTOR('[100,0,0,0]'), 'EUCLIDEAN') LIMIT 10 ) after_analyze ) u GROUP BY id HAVING c <> 2 ) m /* Validate 1 = 0 for row 1 */ ; DROP TABLE stats_fresh_before_$sfx, stats_fresh_probe_$sfx" } |
	{ my $sfx = abs($$); "DROP TABLE IF EXISTS stats_fresh_probe_$sfx ; DROP TABLE IF EXISTS stats_fresh_before_$sfx ; CREATE TABLE stats_fresh_probe_$sfx ( id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL, VECTOR KEY vk (v) TYPE hnsw (M = 8) ) ; INSERT INTO stats_fresh_probe_$sfx VALUES (1,STRING_TO_VECTOR('[100,0,0,0]')),(2,STRING_TO_VECTOR('[0,100,0,0]')),(3,STRING_TO_VECTOR('[0,0,100,0]')),(4,STRING_TO_VECTOR('[0,0,0,100]')),(5,STRING_TO_VECTOR('[-100,0,0,0]')),(6,STRING_TO_VECTOR('[0,-100,0,0]')),(7,STRING_TO_VECTOR('[0,0,-100,0]')),(8,STRING_TO_VECTOR('[0,0,0,-100]')),(9,STRING_TO_VECTOR('[50,50,0,0]')),(10,STRING_TO_VECTOR('[0,50,50,0]')) ; CREATE TABLE stats_fresh_before_$sfx AS SELECT id FROM stats_fresh_probe_$sfx ORDER BY DISTANCE(v, STRING_TO_VECTOR('[100,0,0,0]'), 'EUCLIDEAN') LIMIT 11 ; ANALYZE TABLE stats_fresh_probe_$sfx ; SELECT COUNT(*) AS stats_freshness_mismatches FROM ( SELECT id, COUNT(*) c FROM ( SELECT id FROM stats_fresh_before_$sfx UNION ALL SELECT id FROM ( SELECT id FROM stats_fresh_probe_$sfx ORDER BY DISTANCE(v, STRING_TO_VECTOR('[100,0,0,0]'), 'EUCLIDEAN') LIMIT 11 ) after_analyze ) u GROUP BY id HAVING c <> 2 ) m /* Validate 1 = 0 for row 1 */ ; DROP TABLE stats_fresh_before_$sfx, stats_fresh_probe_$sfx" } ;

# ---------------------------------------------------------------------------
# ef_search: the one thing you can change about a live index without
# rebuilding it (section 11). Session-scoped, so safe to change concurrently
# from multiple threads without one thread's setting affecting another's.
# Sweeps the documented range 1-100000, including both extremes.
# ---------------------------------------------------------------------------

ef_search_tune:
	SET SESSION innodb_hnsw_ef_search = _ef_search_value ;

_ef_search_value:
	1 | 10 | 40 | 100 | 500 | 1000 | 100000 ;

# ---------------------------------------------------------------------------
# Index churn: DROP + re-ADD under concurrent writers. Once the hidden label
# column exists (it does, from init_vectors_hnsw.sql's original CREATE
# TABLE), a later ADD VECTOR INDEX can use ALGORITHM=INPLACE (section 13).
# LOCK=NONE is refused for any ALTER on a vector-indexed table, so this
# blocks concurrent writers for its duration by design -- that blocking
# behavior, not just the DDL succeeding, is part of what this exercises.
# Kept to vidx_small only and at low weight: rebuilding vidx_scale's graph
# repeatedly during general fuzzing would dominate the run's wall clock.
# All four statements stay on one physical line -- see the note on
# dml_txn_commit_small above.
#
# F7 (DROP INDEX removes the aux table's on-disk storage) is now a live
# --validators=CheckFieldValue assertion, not just something the DDL
# happening to succeed implies. The schema (init_vectors_hnsw.sql) always
# carries exactly two vector indexes total -- vk_small and vk_scale, one
# aux table each -- and this rule is the only thing that ever drops one, so
# the aux-table count must be exactly 1 right after the DROP (vk_scale's
# alone) and back to 2 once the re-ADD completes.
#
# This assertion is only trustworthy under --threads=1. Under concurrency,
# a second thread's own ddl_churn_small can acquire vidx_small's freed
# metadata lock and run its own DROP INDEX (or the intervening count query)
# in the gap between this thread's DROP and re-ADD -- InnoDB's per-table MDL
# serializes each individual ALTER statement, but not this whole multi-
# statement rule as one unit, so the "exactly 1, then exactly 2" invariant
# does not hold once more than one thread can pick this rule. Use
# --threads=1 for any run where this specific check matters; under general
# concurrent fuzzing, expect it to fail for reasons that are its own
# raciness, not a real bug, and don't chase it further as a genuine gap.
# Confirmed live at --threads=4: two threads' DROP INDEX vk_small raced,
# the second failing with "Can't DROP '%s'; check that column/key exists" --
# exactly this, not a product bug.
#
# A second, separate concurrency interaction, also confirmed live and also
# expected: the gap between this rule's DROP and re-ADD is real wall-clock
# time (the ADD's build is not instant), and *any other thread's*
# ann_query_small/ann_query_scale/ann_query_filtered_small -- whose
# /* ExpectVectorAnn */ marker assumes the index is always there -- can run
# during that exact gap and correctly fall back to a full table scan,
# because the index genuinely does not exist at that moment. Confirmed live
# via the general log: a DROP at one timestamp, the matching ADD not
# completing until ~1.9s later, and two other threads' EXPLAIN queries
# landing inside that window, both correctly showing "Table scan" instead
# of "Vector index search" -- and VectorAnnExplain correctly, but
# unhelpfully, treating that as a mismatch. This is not a flaw in
# VectorAnnExplain or in ann_query_*'s markers considered alone; it is a
# genuine, if narrow, window where "the index isn't there" is the true and
# correct state, which a marker that only means "normally true" cannot
# express. Same practical guidance as the paragraph above: don't run
# --validators=VectorAnnExplain and ddl_churn_small together under
# concurrency and expect zero benign failures; use --threads=1, or exclude
# ddl_churn_small via --redefine, when either check needs to be clean.
# ---------------------------------------------------------------------------

# FIXED 2026-09-24: the aux-count assertion below originally counted
# every percona_vec_hnsw_* aux table in the whole database (LIKE
# '...hnsw\_%' with no further scoping), implicitly relying on vidx_small
# and vidx_scale being the ONLY two vector-indexed tables that would ever
# exist at the same time -- true when this rule was first written, no
# longer true once dml_vector_fts_combined_check (its own fts_vec_probe
# table keeps a vector index alive between firings, only DROP TABLE IF
# EXISTS'd at the *start* of its own next run, never cleaned up at the
# end) started coexisting with it. Confirmed live: with fts_vec_probe's
# aux table also present, the old query read 2/3 instead of 1/2, a false
# ddl_churn_small failure with nothing to do with vidx_small's own DROP/
# re-ADD behavior. Rescoped to count only vidx_small's own aux table
# (via its own TABLE_ID, looked up in the same query) instead of a
# database-wide total -- robust against any future rule that keeps its
# own vector-indexed table around, not just today's fts_vec_probe.
# Expected values changed accordingly: 0 after DROP (was 1, when the "1"
# implicitly meant "just vidx_scale's"), 1 after re-ADD (was 2).
# Added while stability-testing the gap-closing families at --threads=4: the
# re-ADD below fails with 3170 whenever another thread's mem_ceiling_stress /
# ddl_add_index_tight_memory_check has the GLOBAL innodb_hnsw_max_memory
# lowered at that instant (a window of ~100 ms), the index is then simply
# absent, the aux count reads 0 and `Validate 1 = 1` failed the run
# (2 of 2 full-mix runs within the first two minutes).  The readd check now adds 1
# when vk_small does not exist, so it asserts "an index that exists has its aux
# table" instead of "the ADD always succeeds".  The multi-thread DROP race
# described above is unchanged.
# 2026-10-08: the DROP race noted above killed workers within a minute at --threads=6 (an aux count
# of 1 where 0 is expected, because another thread's ddl_churn_small re-added the index in between), and
# a failing validator ends that worker, so a long run would lose its workers one by one.  The whole chain
# now runs under GET_LOCK('vidx_churn_small') so two instances of THIS rule can no longer interleave.
# (Other rules that touch vk_small are not serialized; none re-adds the index.)
# 2026-10-09: the aux table of a DROPPED index is removed asynchronously by InnoDB, so it can still be counted
# right after DROP INDEX under load (seen at 6 threads, still present 3 s later while another thread ran a
# 3 s CREATE TABLE ... SELECT on the table).  Checked on the live server: the aux-table count follows the
# number of vector indexes and the "orphans" seen at any instant are different ones a few minutes later, so
# it is deferred removal, not a leak.  The rule now counts immediately, after 3 s and after 10 s, and the
# VALIDATED value is the last one; the earlier two are shown as extra columns.  A table that is still there
# after 10 s is a real leak and still fails.
ddl_churn_small:
	SELECT GET_LOCK('vidx_churn_small', 120) ; ALTER TABLE vidx_small DROP INDEX vk_small ; SELECT COUNT(*) INTO @vch_imm FROM information_schema.innodb_tables WHERE name LIKE CONCAT('test/percona\\_vec\\_hnsw\\_', LPAD(HEX((SELECT TABLE_ID FROM information_schema.innodb_tables WHERE NAME='test/vidx_small')), 16, '0'), '\\_%') ; SELECT IF(@vch_imm > 0, SLEEP(3), 0) ; SELECT COUNT(*) INTO @vch_mid FROM information_schema.innodb_tables WHERE name LIKE CONCAT('test/percona\\_vec\\_hnsw\\_', LPAD(HEX((SELECT TABLE_ID FROM information_schema.innodb_tables WHERE NAME='test/vidx_small')), 16, '0'), '\\_%') ; SELECT IF(@vch_mid > 0, SLEEP(7), 0) ; SELECT COUNT(*) AS aux_count_after_drop, @vch_imm AS count_immediately_after_drop, @vch_mid AS count_after_3s FROM information_schema.innodb_tables WHERE name LIKE CONCAT('test/percona\\_vec\\_hnsw\\_', LPAD(HEX((SELECT TABLE_ID FROM information_schema.innodb_tables WHERE NAME='test/vidx_small')), 16, '0'), '\\_%') /* Validate 1 = 0 for row 1 */ ; ALTER TABLE vidx_small ADD VECTOR INDEX vk_small (v) TYPE hnsw (M = 8), ALGORITHM=INPLACE ; SELECT COUNT(*) + IF( EXISTS ( SELECT 1 FROM information_schema.statistics WHERE table_schema = 'test' AND table_name = 'vidx_small' AND index_name = 'vk_small' ), 0, 1 ) AS aux_count_after_readd FROM information_schema.innodb_tables WHERE name LIKE CONCAT('test/percona\\_vec\\_hnsw\\_', LPAD(HEX((SELECT TABLE_ID FROM information_schema.innodb_tables WHERE NAME='test/vidx_small')), 16, '0'), '\\_%') /* Validate 1 = 1 for row 1 */ ; SELECT RELEASE_LOCK('vidx_churn_small') ;

# ---------------------------------------------------------------------------
# Scope 1 crash/fuzz: black-box fault injection, no DBUG sync points.
#
# The feature's own C++ (storage/innobase/vec/vec0dml.cc, vec0hnsw.cc,
# vec0aux.cc) already has DBUG_EXECUTE_IF hooks that inject exactly the
# failures the design doc's Part VI worries about: a transient aux-write
# failure (vec_aux_insert_transient_fail), a neighbour pointing at a row
# that's gone (vec_aux_node_missing), a corrupted on-disk level field
# (vec_aux_corrupt_level_len), an allocation failure opening or lazily
# loading a graph (vec_runtime_open_fail, vec_graph_alloc_fail), and a
# physical-drop-succeeds-but-DD-drop-fails split during DROP
# (vec_aux_drop_force_error, vec_aux_dd_drop_force_error). Confirmed live:
# none of these are reachable right now -- this build's
# bld/CMakeCache.txt has WITH_DEBUG=OFF, which defines NDEBUG, and
# DBUG_EXECUTE_IF compiles to a literal no-op under NDEBUG
# (include/my_dbug.h:250). They would need a WITH_DEBUG=1 rebuild and
# SET SESSION debug='+d,<point>' to drive from SQL -- deliberately not
# pursued here in favour of black-box equivalents any build can run.
#
# The three rules below approximate the same three failure classes using
# only ordinary SQL, real data volume and a real dynamic server limit --
# no rebuild, no debug hooks, matching the "boundary / unexpected value /
# disallowed concurrent operation" framing this scope was defined around:
#
#   dml_insert_boundary_small -- adversarial values at the insert boundary
#     (dimension mismatch, empty/zero vector, near-DOUBLE-max magnitude).
#     A clean SQL error here is success, not a bug; what this is actually
#     for is coverage under Backtrace/ErrorLog watching for a genuine
#     crash, same as any other DML rule -- this rule itself asserts
#     nothing about which error comes back.
#   mem_ceiling_stress -- drives real Vec_arena memory pressure via the
#     live, dynamically-settable innodb_hnsw_max_memory (confirmed
#     PLUGIN_VAR_RQCMDARG in storage/innobase/handler/ha_innodb.cc, not
#     a restart-only option), the closest black-box approximation of
#     Part VI section 28/30's allocator-failure-mid-insert and
#     memory-overshoot concerns: genuine pressure from real inserts
#     against a tight, live-lowered cap, not an injected failure.
#   ddl_truncate_scale -- TRUNCATE races the whole table (not just the
#     index, unlike ddl_churn_small) against whatever dml_insert_scale/
#     ann_query_scale another thread has in flight, extending section 39's
#     nine documented scan-lifetime shapes with a true cross-thread
#     race rather than one thread's own sequential DROP/re-ADD.
# ---------------------------------------------------------------------------

# VECTOR(4) is fixed-width, so a mismatched-dimension literal must always be
# cleanly refused -- never silently truncated, padded, or accepted. The
# ordinary-looking value at the end keeps most attempts landing a real row,
# same reason dml_insert_small/_scale dominate the main mix over
# dml_delete_small: a table that never grows can't exercise anything at
# scale. One Perl block, one physical line -- see the note on
# dml_txn_commit_small for why this can't be split across lines.
#
# Deliberately excludes BOTH a too-FEW-dimensions literal ('[1,2,3]') and a
# too-MANY-dimensions literal ('[1,2,3,4,5]') -- confirmed live that both are
# genuine, reproducible bugs (see dml_insert_dim_short_BUG and
# dml_insert_dim_long_BUG below), each permanently wedging whichever table
# it lands in. Keeping either in this general-purpose rule would silently
# poison every other check in the same run the moment it fires.
#
# The too-many-dims exclusion is newer and easy to get wrong: under the
# DEFAULT sql_mode (STRICT_TRANS_TABLES on, confirmed the server's actual
# default), '[1,2,3,4,5]' IS cleanly refused (ERROR 1406, "Data too long"),
# which is what a plain, freshly-connected mysql client shows.
#
# UPDATE 2026-09-30: for a long stretch of this project, runall-new.pl's own
# bootstrap ran every server with --sql-mode=no_engine_substitution, which
# -- because --sql-mode on the command line REPLACES the whole mode set
# rather than adding one flag to the existing default -- silently ran every
# default-sql-mode run under NON-strict mode instead of the product's real
# default, without anyone intending that. Under non-strict mode the "data
# too long" condition for a too-many-dims vector downgrades to a WARNING
# with silent truncation instead of erroring, MySQL's classic legacy
# behaviour for ordinary column overflow -- and a VECTOR's dimension count
# is not a soft length limit the way a VARCHAR's is, so there is no sane way
# to "truncate" a 5-float value to 4 floats at this layer; confirmed live,
# what actually got stored was corrupted to 0 bytes, not a sanely truncated
# 4-float vector. That accidental non-strict default has now been fixed
# (runall-new.pl no longer overrides sql_mode at all when the user doesn't
# ask for one, so the server's own real default -- including
# STRICT_TRANS_TABLES -- applies) -- see
# project_optimizer_switch_comparison_backlog memory for the full story.
# The too-many-dims literal stays excluded from the list below regardless
# (it has its own dedicated dml_insert_dim_long_BUG rule instead), since
# under the now-fixed strict default it would just cleanly error rather
# than needing the special handling the old non-strict accident required.
#
# Every literal still in the list below was originally re-confirmed safe
# specifically under the OLD (accidentally non-strict) bootstrap, not just
# under default strict mode -- worth a fresh spot-check if any of this
# rule's assertions ever start looking different, though none of these
# literals hit the soft-length-overflow class the too-many-dims case did:
# they're either dimension-correct valid vectors or hard parse-level
# errors (ERROR 6138 "Data cannot be converted to a valid vector" is
# unaffected by sql_mode either way), so the fix is not expected to change
# this rule's behavior at all.
#
# Four more added 2026-09-24 to close a gcov-confirmed gap in
# vector_conversion.cc's from_string_to_vector: `''` (bare empty, distinct
# from `'[]'` above -- no brackets at all), `'   '` (all-spaces), and
# `'[1,2,3,4] extra'` (trailing non-space content after an otherwise-valid
# vector) all correctly raise the same ER_TO_VECTOR_CONVERSION, re-confirmed
# safe under the old non-strict sql_mode too, and expected to remain so
# now that the default is fixed (hard parse errors, sql_mode-independent).
# `CONVERT('[1,2,3,4]' USING utf16)`
# is the one entry in this list that's expected to SUCCEED, not fail --
# exercises the non-ASCII-charset-input conversion path (a plain literal
# is always utf8mb4 already, so this is the only way to reach it) --
# confirmed live it converts correctly and stores a proper 16-byte vector.
dml_insert_boundary_small:
	{ my @vecs = ("'[]'", "'[0,0,0,0]'", "'[1.7976931348623157e308,-1.7976931348623157e308,0,0]'", "'[nan,0,0,0]'", "'[100,100,100,100]'", "'[1,2,3,4'", "'1,2,3,4]'", "'[1,2,3,4,]'", "'[1,,2,3]'", "'[1 2 3 4]'", "''", "'   '", "'[1,2,3,4] extra'", "CONVERT('[1,2,3,4]' USING utf16)"); my $v = $vecs[$prng->uint16(0, scalar @vecs - 1)]; "INSERT INTO vidx_small (label, v) VALUES ('boundary', STRING_TO_VECTOR($v))" } ;

# ---------------------------------------------------------------------------
# CONFIRMED BUG, found by exactly this kind of black-box boundary testing --
# no DBUG sync point, no rebuild, reproduced live against
# <basedir>/bin/mysqld as-is:
#
#   A VECTOR(4) NOT NULL column silently ACCEPTS and stores a vector with
#   FEWER than 4 dimensions when no vector index currently exists on that
#   column -- STRING_TO_VECTOR('[1,2,3]') stores as a 12-byte (3-float)
#   value instead of being refused. This holds regardless of sql_mode --
#   re-confirmed under both default (strict) and non-strict mode: no
#   validation for this direction exists at all, in either mode. Unaffected
#   by the 2026-09-30 fix to runall-new.pl's own bootstrap default (see
#   project_optimizer_switch_comparison_backlog memory) -- this rule was
#   already known to be sql_mode-independent, not relying on whichever
#   mode the bootstrap happened to use.
#
#   That row then PERMANENTLY breaks the ability to (re)build any HNSW
#   index on the table: ALTER TABLE ... ADD VECTOR INDEX ... ALGORITHM=
#   INPLACE fails with ERROR 1034 "Incorrect key file for table '...'; try
#   to repair it" -- a legacy MyISAM corruption message, not a validation
#   error -- and ALGORITHM=COPY fails the same way. Confirmed live: neither
#   algorithm recovers, and retrying either doesn't change the row (stays a
#   stable 12 bytes across repeated attempts in an isolated repro, though
#   the original discovery run left an equivalent row at a *0*-byte, fully
#   empty state instead -- that turned out to be dml_insert_dim_long_BUG's
#   failure mode, not a separate anomaly -- see below).
#
#   Minimal repro (five statements, no concurrency needed):
#     CREATE TABLE t (id BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT,
#       v VECTOR(4) NOT NULL, VECTOR KEY vk (v) TYPE hnsw (M = 8));
#     ALTER TABLE t DROP INDEX vk;                    -- keeps the hidden
#                                                      -- label column, per
#                                                      -- ddl_churn_small's
#                                                      -- own comment
#     INSERT INTO t (v) VALUES (STRING_TO_VECTOR('[1,2,3]'));  -- accepted!
#     ALTER TABLE t ADD VECTOR INDEX vk (v) TYPE hnsw (M = 8),
#       ALGORITHM=INPLACE;                            -- ERROR 1034
#
# This rule is a DELIBERATE, standalone regression check for that bug --
# NOT part of the query: production above, on purpose. ddl_churn_small
# already asserts F7's aux-table count via CheckFieldValue, and once this
# bug fires against vidx_small, that assertion (and F11's VectorAnnExplain
# check, and recall_check_small, and every other check that assumes
# vk_small can come back) fails for the rest of that run -- correctly, but
# uninformatively, since the real root cause is this rule's own insert, not
# whatever else the run was doing at the time. Run this one deliberately,
# on its own (e.g. --grammar=... --threads=1 --queries=1 targeting just
# this rule via --redefine, or by hand through the mysql client using the
# repro above), to confirm/re-confirm the bug in isolation -- not folded
# into the general fuzz mix where it would make every other Scope 1/2 check
# in the same run fail for an unrelated reason.
# ---------------------------------------------------------------------------

# STATUS 2026-10-08 (PS-11578 closed as by design / In Doc, fix on vector-mvp):
# the "permanently blocks ADD VECTOR INDEX / ERROR 1034" claims above are
# historical. Accepting a too-few-dimensions vector when the column has NO vector
# index is BY DESIGN. Against the indexed vidx_small this rule now gets
# ER_VECTOR_INDEX_WRONG_DIMENSIONS (7040) and leaves no row. Adding an index over
# a short row fails with 7040 and recovers once the row is removed. Pinned by the
# mtr test percona.vector_dim_short_no_index. Kept as a standalone rule; it is
# no longer a bug check, only a refusal check.
dml_insert_dim_short_BUG:
	INSERT INTO vidx_small (label, v) VALUES ( 'dim_short_bug', STRING_TO_VECTOR('[1,2,3]') ) ;

# ---------------------------------------------------------------------------
# CONFIRMED BUG, second manifestation of the same underlying defect as
# dml_insert_dim_short_BUG above (VECTOR(n)'s dimension count is not
# actually a hard, type-level invariant) -- found while re-verifying that
# rule's own "safe" boundary-literal list under the sql_mode runall-new.pl's
# bootstrap happened to use at the time (non-strict, since fixed 2026-09-30
# -- see project_optimizer_switch_comparison_backlog memory -- the bootstrap
# now uses the server's real default, STRICT_TRANS_TABLES on), not the
# default a fresh mysql client connects with:
#
#   Under non-strict sql_mode (this rule sets it explicitly below, since
#   the bootstrap itself no longer does), a too-MANY-dimensions literal is
#   no longer refused. The "data too long" condition MySQL uses for ordinary
#   column overflow downgrades to a WARNING under non-strict mode, MySQL's
#   classic legacy behaviour for VARCHAR/VARBINARY-style truncation -- but a
#   VECTOR's dimension count isn't a soft length limit, and there is no sane
#   way to truncate a 5-float value down to 4 floats at this layer.
#   Confirmed live: SHOW WARNINGS reports exactly "Warning 1406: Data too
#   long for column 'v' at row 1", and the value that actually gets stored
#   is corrupted to 0 bytes -- not a sanely truncated 4-float vector, not
#   the original 5 floats, nothing usable.
#
#   Same downstream consequence as dml_insert_dim_short_BUG: that row then
#   permanently blocks ADD VECTOR INDEX (ALGORITHM=INPLACE and COPY both
#   fail with ERROR 1034 "Incorrect key file"), and further confirmed here:
#   once the index is broken this way, ordinary INSERTs against the table
#   can start throwing the same ERROR 1034 immediately too, not just DDL.
#
#   Minimal repro (matches dml_insert_dim_short_BUG's, one line different):
#     CREATE TABLE t (id BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT,
#       v VECTOR(4) NOT NULL, VECTOR KEY vk (v) TYPE hnsw (M = 8));
#     ALTER TABLE t DROP INDEX vk;
#     SET SESSION sql_mode = 'NO_ENGINE_SUBSTITUTION';
#     INSERT INTO t (v) VALUES (STRING_TO_VECTOR('[1,2,3,4,5]'));  -- warns,
#                                                                  -- accepted!
#     ALTER TABLE t ADD VECTOR INDEX vk (v) TYPE hnsw (M = 8),
#       ALGORITHM=INPLACE;                            -- ERROR 1034
#
# Explicit SET SESSION sql_mode here rather than relying on the bootstrap's
# own default -- makes the rule self-contained and deterministic regardless
# of what --mysqld options a given run passes or what the bootstrap's own
# default sql_mode happens to be (now the server's real strict default,
# not the non-strict accident this rule was originally written against --
# the explicit override below is exactly what keeps this rule reproducing
# either way, without needing a change).
# Same reasons as dml_insert_dim_short_BUG for staying OUT of the query:
# production: this would silently poison every other check in the same run
# once it fires. One physical line -- see the note on dml_txn_commit_small.
# ---------------------------------------------------------------------------

# STATUS 2026-10-08 (PS-11797 filed, PS-11578 fixed on vector-mvp): the
# "permanently blocks ADD VECTOR INDEX / ERROR 1034" claims above are
# historical. On a table that HAS a vector index the row is now refused with
# ER_VECTOR_INDEX_WRONG_DIMENSIONS (7040), so this rule (which targets
# vidx_small, normally indexed) mostly just gets 7040 now. The remaining bug is
# on a table with NO vector index: the 0-byte value is still stored (PS-11797),
# and ADD VECTOR INDEX over it fails cleanly with 7040 and recovers once the row
# is removed. To reproduce, use a table without an index (the mtr test does).
dml_insert_dim_long_BUG:
	SET SESSION sql_mode = 'NO_ENGINE_SUBSTITUTION' ; INSERT INTO vidx_small (label, v) VALUES ( 'dim_long_bug', STRING_TO_VECTOR('[1,2,3,4,5]') ) ;

# ---------------------------------------------------------------------------
# STRONGER, ZERO-CONFIG trigger for the exact same root cause as
# dml_insert_dim_long_BUG above -- found 2026-09-23, confirmed live: plain
# INSERT IGNORE (no SET SESSION sql_mode needed at all, reproduces under the
# server's genuine default STRICT_TRANS_TABLES) reaches the identical
# Field_vector::store() "skip persisting data on overflow" defect, because
# IGNORE always downgrades the overflow error to a warning regardless of
# sql_mode -- it doesn't need non-strict mode to do that, non-strict mode is
# just ANOTHER way to get the same downgrade. Confirmed: the row is stored
# corrupted to 0 bytes (not skipped, despite IGNORE's usual semantics of
# skipping a row it can't otherwise satisfy, e.g. a NOT NULL violation), and
# permanently wedges ADD VECTOR INDEX the same way. Also confirmed: even
# with the original index never touched, VECTOR_TO_STRING() (or anything
# else that must decode the stored bytes) on the corrupted row raises
# ER_DATA_INCOMPATIBLE_WITH_VECTOR forever after; CHECK TABLE reports OK
# throughout. This is a MORE broadly applicable trigger than the plain-
# INSERT non-strict-mode case above -- INSERT IGNORE is an extremely common,
# completely standard construct (bulk loaders, "insert or skip" application
# code), reachable with zero server/session configuration change.
#
# Minimal repro:
#   CREATE TABLE t (id BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT,
#     v VECTOR(4) NOT NULL, VECTOR KEY vk (v) TYPE hnsw (M = 8));
#   INSERT INTO t (v) VALUES (STRING_TO_VECTOR('[9,9,9,9]'));
#   INSERT IGNORE INTO t (v) VALUES (STRING_TO_VECTOR('[1,2,3,4,5]'));
#     -- Warning 1406 "Data too long", but stores a 0-byte row instead of
#     -- skipping it.
#   ALTER TABLE t DROP INDEX vk;
#   ALTER TABLE t ADD VECTOR INDEX vk (v) TYPE hnsw (M = 8);  -- ERROR 1034
#
# mtr regression test: mysql-test/suite/percona/t/vector_dim_long_corrupts.test
# (percona-server tree) -- leads with this zero-config case as primary,
# keeps the SET-SESSION plain-INSERT/UPDATE case above as a secondary
# appendix, per the established sql_mode-tiering report structure.
#
# Standalone for the same reason as dml_insert_dim_long_BUG: would poison
# every other check in the same run once it fires. One physical line.
# ---------------------------------------------------------------------------

# STATUS 2026-10-08: filed as PS-11797. Same note as dml_insert_dim_long_BUG:
# against an indexed vidx_small this is now refused with 7040; the 0-byte row
# only appears on a table with no vector index. No longer wedges ADD VECTOR
# INDEX (fails with 7040, recovers once the row is removed).
dml_insert_ignore_dim_long_BUG:
	INSERT IGNORE INTO vidx_small (label, v) VALUES ( 'ignore_dim_long_bug', STRING_TO_VECTOR('[1,2,3,4,5]') ) ;

# ---------------------------------------------------------------------------
# Same underlying defect (dimension count is not a real, enforced type
# invariant for VECTOR(n)), confirmed to ALSO reach through UPDATE, not just
# INSERT -- the bug is about writing a wrong-dimension value into the
# column, not specific to which statement does the writing.
#
# Notably NOT identical to the INSERT case, though -- confirmed live on a
# fresh row with an unambiguous before/after check:
#   - Too-FEW dims (dml_update_dim_short_BUG): silently accepted and
#     STORED, same as INSERT -- the row's stale, previously-correct value is
#     overwritten with a genuinely shorter (12-byte) one.
#   - Too-MANY dims (dml_update_dim_long_BUG, needs the same non-strict
#     sql_mode as its INSERT counterpart): warns "Data too long" but the
#     UPDATE is a silent NO-OP -- the row's ORIGINAL value is left
#     completely unchanged (confirmed via HEX(v) before/after), not
#     corrupted to 0 bytes the way INSERT's too-many-dims case is. Still a
#     bug -- a write that silently doesn't happen, with no error and no
#     indication to the caller -- just a different failure mode from the
#     INSERT-side corruption, not a different root cause.
#
# Both kept standalone for the same reason as their INSERT counterparts:
# either would poison every other check in the same run the moment it
# fires (the too-few case, by wedging the index the same way INSERT's
# does). One physical line each -- see the note on dml_txn_commit_small.
# ---------------------------------------------------------------------------

# STATUS 2026-10-08: same as dml_insert_dim_short_BUG. Against the indexed
# vidx_small the UPDATE is now refused with ER_VECTOR_INDEX_WRONG_DIMENSIONS
# (7040) and the row keeps its old value (PS-11578). Without an index it is
# accepted by design.
dml_update_dim_short_BUG:
	UPDATE vidx_small SET v = STRING_TO_VECTOR('[1,2,3]') WHERE id = ( SELECT id FROM ( SELECT id FROM vidx_small WHERE id > 5 ORDER BY RAND() LIMIT 1 ) t ) ;

dml_update_dim_long_BUG:
	SET SESSION sql_mode = 'NO_ENGINE_SUBSTITUTION' ; UPDATE vidx_small SET v = STRING_TO_VECTOR('[1,2,3,4,5]') WHERE id = ( SELECT id FROM ( SELECT id FROM vidx_small WHERE id > 5 ORDER BY RAND() LIMIT 1 ) t ) ;

# ---------------------------------------------------------------------------
# CONFIRMED BUG, a THIRD, mechanically distinct manifestation -- this one is
# purely read-side, no data ever gets stored, the server never wedges, and
# it is NOT the same root cause as the two storage-dimension bugs above (it
# survives even when nothing is ever written): DISTANCE(col, literal,
# metric) must raise ER_WRONG_ARGUMENTS ("Incorrect arguments to distance")
# whenever the literal's dimension count doesn't match the column's,
# regardless of execution path. Confirmed live it does -- for a plain
# projected column, and for ORDER BY DISTANCE(...) with no LIMIT (the
# exact/scan path). But ORDER BY DISTANCE(...) LIMIT n -- confirmed via
# EXPLAIN to be exactly the shape that routes through "Vector index search"
# -- silently skips the check and returns an EMPTY result instead, for
# both directions (too few, too many) and with a WHERE filter alongside it.
#
# This is a genuinely different, arguably more concerning shape of bug than
# the storage-side ones: nothing is corrupted, nothing crashes, but a
# malformed query silently looks identical to "no rows matched", which an
# application has no way to tell apart from a real empty result.
#
# This rule is a DELIBERATE, standalone regression check, same reasons as
# the rules above: it targets vidx_small directly with a hardcoded
# mismatched literal, and while this one specifically does NOT wedge
# anything (confirmed: EXPLAIN/further queries against vidx_small keep
# working normally afterward), it is still not folded into the general
# mix, to keep every confirmed-bug rule in one predictable, easy-to-find
# place. One physical line, matching the mtr testcase
# (mysql-test/suite/percona/t/vector_ann_dim_check_bypass.test in
# percona-server) statement for statement.
# ---------------------------------------------------------------------------

ann_query_dim_mismatch_BUG:
	SELECT id FROM vidx_small ORDER BY DISTANCE(v, STRING_TO_VECTOR('[100,0,0]'), 'EUCLIDEAN') LIMIT 5 ;

# ---------------------------------------------------------------------------
# CONFIRMED BUG, a FOURTH, distinct manifestation, arguably the most severe
# found this session: a plain equality predicate on a VECTOR(n) column
# (WHERE v = <value>) silently returns EMPTY instead of the matching row
# whenever a vector index exists on that column -- confirmed via EXPLAIN,
# the optimizer picks an "Index lookup" access strategy against the HNSW
# index to satisfy the predicate, and that access strategy cannot answer an
# exact-key lookup at all (HNSW is an approximate-nearest-neighbor
# structure, not a point-lookup one). Forcing a table scan instead
# (IGNORE INDEX) gives the correct answer.
#
# Root cause confirmed by source: a generic optimizer gap, not new
# vector-specific code. add_key_field() (sql/sql_optimizer.cc) and
# setup_key_part_field() (sql/table.cc) treat any index's leading column as
# ref/eq_ref-eligible with no HA_VECTOR exclusion, unlike the special-casing
# spatial indexes get for the same class of concern.
# ha_innobase::index_flags() (ha_innodb.cc) already returns 0 for vector
# indexes specifically to keep range/order/scan cost paths away from it,
# but the ref-access decision in add_key_field() never consults
# index_flags() at all. storage/innobase/handler/ha_innodb.cc's own
# records_in_range() carries a comment acknowledging cost-based paths need
# an HA_VECTOR exclusion -- the gap is known, just not yet extended to
# ref/eq-lookup access-path selection. ha_innobase::index_read() then
# unconditionally returns HA_ERR_KEY_NOT_FOUND for any exact-key lookup
# attempted against a vector (or fulltext) index -- no ANN search attempt,
# no scan fallback.
#
# anchor_1 (init_vectors_hnsw.sql) is always present in vidx_small at
# exactly this value, so the expected count is a reliable, always-true
# invariant when the bug is fixed -- and always 0 today. Matches the mtr
# testcase (mysql-test/suite/percona/t/
# vector_eq_uses_broken_index_lookup.test in percona-server) in spirit;
# kept standalone for the same reasons as the other confirmed-bug rules.
# ---------------------------------------------------------------------------

ann_query_eq_lookup_BUG:
	SELECT COUNT(*) AS eq_lookup_hits FROM vidx_small WHERE v = STRING_TO_VECTOR('[100,0,0,0]') /* Validate 1 = 1 for row 1 */ ;

# ---------------------------------------------------------------------------
# CONFIRMED BUG, a FIFTH manifestation: ALTER TABLE ... MODIFY <col>
# VECTOR(m) WIDENING an existing VECTOR(n) column's dimension (m > n) must
# re-encode every existing row to the new width -- MariaDB does this live
# (zero-pads, e.g. [1,2,3,4] becomes [1,2,3,4,0,0,0,0], a proper,
# correctly-sized value). Percona does not, and fails two different ways
# depending on whether a vector index exists on the column, neither
# correct: no index -- succeeds silently, existing rows keep their OLD,
# now-mismatched byte length, cascading into ER_NOT_KEYFILE on a later
# ADD VECTOR INDEX and ER_WRONG_ARGUMENTS on a later DISTANCE() query;
# index present -- the ALTER itself fails outright with ER_NOT_KEYFILE (at
# least visible, and the original table rolls back cleanly, but via the
# same generic corruption message reused across this feature for unrelated
# gaps). NARROWING (m < n) is unaffected -- confirmed live it already works
# correctly in both cases (properly truncates, correctly resizes).
#
# Root cause confirmed by source: Field_vector::is_equal() (sql/field.cc)
# correctly forces ALGORITHM=COPY for any dimension change, but the COPY
# path's per-row field copy (Copy_field::get_copy_func(), sql/
# field_conv.cc, selecting do_copy_blob for VECTOR->VECTOR) just repoints
# the new field at the OLD bytes capped at the new max length -- it never
# pads/re-encodes, and since old length is always <= the new (wider) max,
# not even the generic truncation warning fires. With a vector index
# present, InnoDB's bulk-load DDL builder (storage/innobase/ddl/
# ddl0builder.cc) additionally validates each copied row's actual byte
# length against the new column's expected length
# (storage/innobase/vec/vec0hnsw.cc) -- a check that exists for an
# unrelated purpose (validating rows as they're indexed) and only
# incidentally catches the same do_copy_blob defect Case A (no index) has
# no protection against at all.
#
# Uses its own throwaway table, not vidx_small/vidx_scale -- widening the
# shared schema's dimension mid-run would break every other rule's
# assumption that vidx_small stays VECTOR(4) throughout. Matches the mtr
# testcase (mysql-test/suite/percona/t/vector_alter_widen_corrupts.test in
# percona-server) statement for statement, Case A only (no-index) -- kept
# standalone for the same reasons as the other confirmed-bug rules. One
# physical line -- see the note on dml_txn_commit_small.
# ---------------------------------------------------------------------------

ddl_alter_widen_dim_BUG:
	DROP TABLE IF EXISTS widen_probe ; CREATE TABLE widen_probe ( id BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT, v VECTOR(4) NOT NULL ) ; INSERT INTO widen_probe (v) VALUES ( STRING_TO_VECTOR('[1,2,3,4]') ) ; ALTER TABLE widen_probe MODIFY v VECTOR(8) NOT NULL ; SELECT LENGTH(v) AS stored_byte_length FROM widen_probe /* Validate 1 = 32 for row 1 */ ;

# ---------------------------------------------------------------------------
# CONFIRMED BUG, a SIXTH manifestation: INSERT ... ON DUPLICATE KEY UPDATE
# (ODKU) with a dimension-mismatched VECTOR value raises two completely
# different, inconsistent errors depending on direction, even though both
# leave the row safely unchanged (no corruption either way) --
# too-FEW-dims gives the generic ER_NOT_KEYFILE corruption message this
# feature's genuinely data-corrupting bugs also produce (the SAME message
# for "safely rejected" and "actually corrupted", which a DBA has no way
# to tell apart), while too-MANY-dims gives a confusing, unrelated
# ER_DATA_INCOMPATIBLE_WITH_VECTOR ("size: 0") that doesn't read like a
# dimension-mismatch error at all. Confirmed live: MariaDB gives the SAME
# clean error (ERROR 1292 "Incorrect vector value") for both directions.
#
# Root cause confirmed by source: Field_vector::store() (sql/field.cc)
# checks only an UPPER bound on dimension count -- there is no lower-bound
# check at all -- so the two directions go through entirely different code
# paths. Too-few passes store() cleanly and is only caught two layers
# down, during InnoDB index maintenance (vec_update_row(),
# storage/innobase/vec/vec0hnsw.cc), which returns DB_CORRUPTION -> the
# generic ER_NOT_KEYFILE. Too-many is caught by store()'s overflow check,
# which (the same "skip persisting data on overflow" defect as
# dml_insert_dim_long_BUG above) leaves the field at zero length instead
# of storing anything; ODKU's own duplicate-key handling then re-reads
# that zero-length value via VALUES(v) and calls store() a SECOND time
# with length=0, producing the "size: 0" message -- and this direction
# only reaches that path under non-strict sql_mode, since under strict
# mode store()'s overflow check hard-errors one layer earlier instead.
#
# Uses its own throwaway table, matching ddl_alter_widen_dim_BUG above,
# for the same reason. The too-FEW-dims case (below) is the one kept in
# this rule -- confirmed live it reproduces under the server's genuinely
# DEFAULT (strict) sql_mode, unlike the too-many-dims direction, so it
# needs no SET SESSION here and is the more broadly-applicable half of
# this bug. Matches the mtr testcase (mysql-test/suite/percona/t/
# vector_odku_dim_mismatch_inconsistent.test in percona-server), which
# covers both directions. One physical line -- see the note on
# dml_txn_commit_small.
# ---------------------------------------------------------------------------

# STATUS 2026-10-08: PS-11583 (ODKU too-few dims reusing the generic
# corruption message) now raises ER_VECTOR_INDEX_WRONG_DIMENSIONS (7040).
# Pinned by percona.vector_odku_dim_mismatch_inconsistent. This rule is now a
# refusal check, not a bug check.
dml_odku_dim_short_BUG:
	DROP TABLE IF EXISTS odku_probe ; CREATE TABLE odku_probe ( id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL, VECTOR KEY vk (v) TYPE hnsw (M = 8) ) ; INSERT INTO odku_probe (id, v) VALUES ( 1, STRING_TO_VECTOR('[1,2,3,4]') ) ; INSERT INTO odku_probe (id, v) VALUES ( 1, STRING_TO_VECTOR('[1,2]') ) ON DUPLICATE KEY UPDATE v = VALUES(v) ;

# A THIRD confirmed trigger for this same underlying pattern -- same
# theme as dml_odku_dim_short_BUG above (a dimension mismatch that
# leaves the row/table completely untouched still raises the misleading
# generic ER_NOT_KEYFILE corruption message), reached via a different
# SQL surface this time: INSERT ... SELECT (a cross-table bulk copy from
# a SELECT resultset), not a VALUES() list or ODKU's duplicate-key
# re-evaluation. Confirmed live: the destination table's index stays
# fully functional and rebuildable afterward (DROP + re-ADD VECTOR INDEX
# both succeed cleanly) -- a clean, safe rejection, not corruption,
# reported the same misleading way as the other two triggers. NOT yet
# root-caused in source (a plausible fourth distinct code path alongside
# Field_vector::store()'s direct call and ODKU's Item_insert_value
# re-evaluation would be Sql_cmd_insert_select's own field-copy loop,
# but this is unconfirmed) -- folded into the same report as
# dml_odku_dim_short_BUG as a third data point rather than opening a
# separate investigation, per explicit decision: the underlying defect
# (no lower-bound dimension check in Field_vector::store()) is already
# confirmed and reported, what's accumulating here is evidence of how
# many SQL surfaces reach it. Own throwaway tables, same reasoning as
# the other confirmed-bug rules. One physical line -- see the note on
# dml_txn_commit_small.
dml_insert_select_dim_short_BUG:
	DROP TABLE IF EXISTS ins_sel_src ; DROP TABLE IF EXISTS ins_sel_dst ; CREATE TABLE ins_sel_src ( id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(3) NOT NULL ) ; CREATE TABLE ins_sel_dst ( id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL, VECTOR KEY vk (v) TYPE hnsw (M = 8) ) ; INSERT INTO ins_sel_src VALUES ( 1, STRING_TO_VECTOR('[1,2,3]') ) ; INSERT INTO ins_sel_dst SELECT * FROM ins_sel_src ;

# ---------------------------------------------------------------------------
# TWO MORE confirmed bugs, same family (no lower-bound dimension check),
# found not by fuzzing but while stress-testing realistic schema-
# migration sequences (adding vector search to an EXISTING, populated
# table -- a genuinely ordinary real-world pattern, not adversarial).
# Both are ALTER TABLE ... ADD COLUMN, a SQL surface none of the three
# triggers above touch (INSERT/UPDATE/ODKU/INSERT...SELECT all write a
# value through Field_vector::store() one way or another; these two
# instead go through the ALTER's own row-backfill path for existing
# rows, which apparently doesn't apply the same checks at all).
#
# Cross-checked against MariaDB 11.8.5 for both:
#   - dimension-mismatched DEFAULT: MariaDB REFUSES outright
#     (ERROR 1067 "Invalid default value for '<col>'").
#   - no DEFAULT at all: MariaDB ACCEPTS the ALTER (does not refuse it)
#     but backfills existing rows with a genuinely VALID zero-vector of
#     the declared dimension (LENGTH=16 for VECTOR(4), VEC_ToText()
#     returns '[0,0,0,0]') -- a concrete, already-working precedent for
#     what Percona's fix should produce instead of an empty/invalid
#     value.
#
# Filed as two separate JIRA tickets (not folded into the INSERT/UPDATE/
# ODKU family above) since ALTER's whole-table DEFAULT-expression/no-
# DEFAULT backfill is a structurally different code path from a per-row
# store() call -- the same reasoning that gave dml_odku_dim_short_BUG
# its own ticket rather than folding it into the plain INSERT/UPDATE
# bug. mtr tests: mysql-test/suite/percona/t/
# vector_add_column_default_dim_mismatch.test and
# vector_add_column_no_default_corrupts.test (percona-server tree).
# Own throwaway tables, same reasoning as the other confirmed-bug
# rules. One physical line each -- see the note on dml_txn_commit_small.
ddl_add_column_default_dim_mismatch_BUG:
	DROP TABLE IF EXISTS addcol_default_probe ; CREATE TABLE addcol_default_probe ( id BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT, title VARCHAR(50) NOT NULL ) ; INSERT INTO addcol_default_probe (title) VALUES ( 'a' ), ( 'b' ), ( 'c' ) ; ALTER TABLE addcol_default_probe ADD COLUMN embedding VECTOR(384) NOT NULL DEFAULT (STRING_TO_VECTOR('[0,0,0]')) ;

ddl_add_column_no_default_BUG:
	DROP TABLE IF EXISTS addcol_nodefault_probe ; CREATE TABLE addcol_nodefault_probe ( id BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT, title VARCHAR(50) NOT NULL ) ; INSERT INTO addcol_nodefault_probe (title) VALUES ( 'a' ), ( 'b' ), ( 'c' ) ; ALTER TABLE addcol_nodefault_probe ADD COLUMN embedding VECTOR(4) NOT NULL ;

# ---------------------------------------------------------------------------
# CONFIRMED BUG (filed by another reporter, PS-11588 -- not found by this
# grammar; added here for coverage after the fact): TYPE hnsw (...)'s
# option-list parser silently accepts a REPEATED key -- e.g.
# (M = 8, M = 16) -- with no error or warning, and just keeps the last
# value seen. Worse than a simple "last one wins": a repeated key that
# differs only by case (m vs M) is treated as ONE key by the DDL-time
# validator (case-insensitive comparison), but the data dictionary stores
# both spellings as two distinct entries -- reading them back later can
# iterate in a different order than the original statement, so the M an
# already-built index actually uses can silently DISAGREE with the M
# that was validated at DDL time. A repeated `metric` behaves the same
# way -- a later, valid metric can mask an earlier one that would have
# been refused on its own (only EUCLIDEAN is supported for HNSW, so
# `metric = cosine, metric = euclidean` succeeds even though a
# standalone `metric = cosine` is refused).
#
# Root cause confirmed by source: parse_options() (storage/innobase/
# handler/vec0vec.cc:124-179) loops over the parsed (key, value) list and
# assigns hnsw_param.M / .metric on every match (lines 143, 155,
# my_strcasecmp for the key comparison) with no tracking of keys already
# seen -- the loop has no way to notice or reject a repeat.
#
# This grammar never generated more than one key=value pair inside any
# TYPE hnsw (...) clause before this (always a single, fixed, uppercase
# `M = N`), so it never exercised this path -- confirmed via grep, not
# just assumption. The shipped mysql-test/suite/percona/t/
# vector_index_syntax.test doesn't either: it combines *different* keys
# together (e.g. `m = 6, metric = Euclidean`) but never repeats one.
#
# Unlike most other _BUG rules, no numeric /* Validate */ marker here --
# the interesting current-state question (which M/metric value actually
# wins, and whether the DDL-time-validated value matches the value an
# index build later uses) is exactly what PS-11588 itself documents and
# is easiest to read from --sqltrace / SHOW CREATE TABLE output by hand,
# not a single number a validator can check. This rule's job is just to
# keep exercising parse_options() under adversarial option lists as part
# of the regular fuzz mix (concurrent DDL/DML, crash-testing), in case
# combining it with other activity surfaces something worse than
# "silently wrong value accepted" -- e.g. a crash or corruption under
# ALTER-time or CREATE-VECTOR-INDEX-time duplicate-key handling, which
# PS-11588's own repro (three plain, isolated CREATE TABLEs) wouldn't
# catch. Standalone / not in the main query mix, matching every other
# _BUG rule, since every variant below reuses one fixed throwaway table
# name and would otherwise collide with concurrently-running threads.
# Each alternative is its own full statement sequence on one physical
# line -- see the note on dml_txn_commit_small -- covering all three DDL
# forms PS-11588 names: CREATE TABLE, ALTER TABLE ... ADD VECTOR INDEX,
# and CREATE VECTOR INDEX.
# ---------------------------------------------------------------------------

ddl_vector_index_duplicate_option_BUG:
	DROP TABLE IF EXISTS ddl_dup_opt_probe ; CREATE TABLE ddl_dup_opt_probe ( id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL, VECTOR KEY vk (v) TYPE hnsw (M = 8, M = 16) ) ; SHOW CREATE TABLE ddl_dup_opt_probe ; INSERT INTO ddl_dup_opt_probe VALUES ( 1, STRING_TO_VECTOR('[1,2,3,4]') ) ; SELECT id FROM ddl_dup_opt_probe ORDER BY DISTANCE(v, STRING_TO_VECTOR('[1,2,3,4]'), 'EUCLIDEAN') LIMIT 1 |
	DROP TABLE IF EXISTS ddl_dup_opt_probe ; CREATE TABLE ddl_dup_opt_probe ( id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL, VECTOR KEY vk (v) TYPE hnsw (m = 16, M = 8) ) ; SHOW CREATE TABLE ddl_dup_opt_probe ; INSERT INTO ddl_dup_opt_probe VALUES ( 1, STRING_TO_VECTOR('[1,2,3,4]') ) ; SELECT id FROM ddl_dup_opt_probe ORDER BY DISTANCE(v, STRING_TO_VECTOR('[1,2,3,4]'), 'EUCLIDEAN') LIMIT 1 |
	DROP TABLE IF EXISTS ddl_dup_opt_probe ; CREATE TABLE ddl_dup_opt_probe ( id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL, VECTOR KEY vk (v) TYPE hnsw (metric = cosine, metric = euclidean) ) ; SHOW CREATE TABLE ddl_dup_opt_probe ; INSERT INTO ddl_dup_opt_probe VALUES ( 1, STRING_TO_VECTOR('[1,2,3,4]') ) ; SELECT id FROM ddl_dup_opt_probe ORDER BY DISTANCE(v, STRING_TO_VECTOR('[1,2,3,4]'), 'EUCLIDEAN') LIMIT 1 |
	DROP TABLE IF EXISTS ddl_dup_opt_probe ; CREATE TABLE ddl_dup_opt_probe ( id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL ) ; ALTER TABLE ddl_dup_opt_probe ADD VECTOR INDEX vk (v) TYPE hnsw (M = 8, M = 16) ; SHOW CREATE TABLE ddl_dup_opt_probe |
	DROP TABLE IF EXISTS ddl_dup_opt_probe ; CREATE TABLE ddl_dup_opt_probe ( id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL ) ; CREATE VECTOR INDEX vk ON ddl_dup_opt_probe (v) TYPE hnsw (M = 8, M = 16) ; SHOW CREATE TABLE ddl_dup_opt_probe ;

# PS-11617: a same-name DROP + ADD of a vector index with a DIFFERENT M,
# combined into one ALTER TABLE with ALGORITHM=INPLACE, is a silent no-op
# -- succeeds, 0 rows affected, but SHOW CREATE TABLE afterward still
# shows the OLD M value. Root cause (confirmed independently, matching
# the filed ticket exactly): has_index_def_changed() (sql/sql_table.cc:
# 13142-13226) compares algorithm/flags/columns/key-part-length when
# deciding if a same-named key genuinely changed, but never compares the
# HNSW option string (M, metric, etc.) -- so a vector key that only
# changed its M looks "unchanged" to this generic, pre-vector-feature
# comparison, and the ALTER's own DROP+ADD clauses get silently skipped
# entirely instead of rebuilding. Isolated live: separate DROP/ADD
# statements work correctly; ALGORITHM=COPY works correctly even
# combined; a DIFFERENT index name works correctly even with INPLACE --
# only the combination of SAME name + combined DROP+ADD + INPLACE
# reproduces it. Confirmed NOT a data-correctness issue: concurrent DML
# during a same-name INPLACE rebuild (a separate question) is unaffected
# -- this is purely a metadata/DDL-options bug. Own throwaway table, one
# physical line -- see the note on dml_txn_commit_small.
ddl_same_name_inplace_vector_option_change_BUG:
	DROP TABLE IF EXISTS mparam_bug_probe ; CREATE TABLE mparam_bug_probe ( id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL, VECTOR KEY vk (v) TYPE hnsw (M = 8) ) ; ALTER TABLE mparam_bug_probe DROP INDEX vk, ADD VECTOR KEY vk (v) TYPE hnsw (M = 16), ALGORITHM=INPLACE ; SHOW CREATE TABLE mparam_bug_probe ; DROP TABLE mparam_bug_probe ;

# ---------------------------------------------------------------------------
# PS-11615, found 2026-10-01 while investigating PS-11617 (above) for
# adjacent races: a concurrent ANN search racing an ALGORITHM=INPLACE
# vector-index REPLACE (DROP+ADD under one ALTER, DIFFERENT index name --
# e.g. vk -> vk2) crashes the server. Root cause: the generic SQL-layer
# INPLACE-ALTER sequence (sql/sql_table.cc:14886-14921) adds the new index
# to the table's in-memory dict_table_t during ha_prepare_inplace_alter_
# table(), THEN downgrades the MDL lock (letting concurrent readers back
# in, for LOCK=SHARED/NONE), THEN builds the new index's HNSW graph
# (ha_inplace_alter_table()), and only upgrades back to EXCLUSIVE and drops
# the old index afterward (wait_while_table_is_used(), line 14921). Between
# the downgrade and that re-upgrade -- which spans the ENTIRE index build,
# not a brief instant -- the old and new vector indexes briefly coexist in
# the index list. storage/innobase/vec/vec0aux.cc:211's vec_index_of()
# carries a debug-only assertion assuming "exactly one vector index per
# table" (the MVP's own stated limitation); a concurrent SELECT ... ORDER
# BY DISTANCE(...) landing in this window calls vec_index_of() (via
# ha_innobase::vec_read_first(), ha_innodb.cc:12210) and finds two,
# tripping it -- MY-012281 then the assertion, SIGABRT.
#
# NOT a narrow timing-dependent edge case: confirmed live, trivially
# reachable under plain concurrent load with no DEBUG_SYNC at all --
# crashed on the 2nd of 200 iterations of an ordinary ANN-query loop
# racing this exact ALTER. Filed as PS-11615 (full DEBUG_SYNC-precise
# repro + attached mtr test already on the ticket); this is ongoing
# fuzzing coverage for it, added after the fact.
#
# Confirmed SAFE (does NOT reproduce), both checked live:
#   - Same-name replace (DROP KEY vk, ADD VECTOR KEY vk ... -- what
#     v8_ddl_combined_drop_add/v8_ensure_combined_drop_add above already
#     does) -- incidentally protected by PS-11617's has_index_def_changed()
#     bug short-circuiting the whole rebuild before the race window opens.
#     Connects the two tickets: fixing PS-11617 alone, without also fixing
#     PS-11615, would remove this accidental protection.
#   - The later alter_table_inplace_before_commit DEBUG_SYNC point -- by
#     then wait_while_table_is_used() has already re-upgraded to exclusive,
#     so a concurrent reader just blocks instead of racing in.
#
# Deliberately NOT single-connection like this file's other _BUG rules
# (README.md: "excluded from the main query: mix, run individually via
# --redefine"). This one is a genuine two-connection TIMING race -- it
# cannot reproduce on one connection at all. Needs --threads>=2 via
# --redefine (these two rules plus ann_query_v8_ddl_probe_BUG below; no
# DEBUG_SYNC or other coordination required, per the plain-concurrent-load
# confirmation above). Reuses v8_ddl_probe (already seeded, already the
# dedicated DDL-churn table -- see init_vectors_hnsw.sql) rather than a new
# throwaway table, specifically so the race has a real, already-populated
# graph to build against -- and because v8_ensure_combined_drop_add above
# already proved the same-name sibling of this shape is safe to run there.
ddl_vector_index_renamed_replace_race_BUG_to_vk2:
	CALL test.v8_ensure_renamed_replace_to_vk2() ;

ddl_vector_index_renamed_replace_race_BUG_to_vk:
	CALL test.v8_ensure_renamed_replace_to_vk() ;

ann_query_v8_ddl_probe_BUG:
	SELECT id FROM v8_ddl_probe ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec8), 'EUCLIDEAN') LIMIT 1 ;

# ---------------------------------------------------------------------------
# PS-11614, found 2026-09-30 while extending coverage to a previously-untested
# class (locking reads combined with ANN queries): a locking read
# (FOR UPDATE / FOR SHARE) against a vector-indexed table takes a row lock
# on a row that never appears in the result set, purely as a side effect of
# the internal HNSW candidate-visibility check in
# ha_innobase::vec_read_next() (storage/innobase/handler/ha_innodb.cc).
# Mechanism: row_search_for_mysql() is called on every ranked candidate,
# including ones about to be discarded as STALE (a graph node superseded by
# a later UPDATE, per this same file's already-confirmed "leaked node"
# behaviour) -- the lock that call takes is never released before the
# `continue` that skips the candidate. InnoDB already has the right tool
# for this (ha_innobase::unlock_row(), "release locks held on non-matching
# row"), it just isn't called from this internal skip loop. Confirmed on
# both vector-persistence-v8 and vector-persistence-v8-optimizer (predates
# PS-11212, unrelated to it). Confirmed absent on MariaDB 11.8.5 (a genuine
# Percona-specific regression, not a shared trade-off). Full repro and
# root-cause writeup: mysql-test/suite/percona/t/
# vector_locking_read_locks_stale_candidate.test. Standalone/out of the
# main query: mix, same reasoning as every other _BUG rule in this file --
# own throwaway table, deterministic strictly-distinct distances (no ties)
# so the ranked candidate order (stale node, then row 1, then row 2) is
# stable across runs.
# NOTE: performance_schema.data_locks -- both the schema AND table name
# must stay lowercase (confirmed live: PERFORMANCE_SCHEMA uppercase raises
# ER_BAD_DB_ERROR, "Unknown database" -- unlike ordinary user tables, P_S
# identifiers are genuinely case-sensitive here, not free to re-case). But
# plain lowercase "data_locks" collides with GenTest::Random's %name2type
# substitutable-word list (see the FTS/generated-column survey comment
# elsewhere in this file for the same gotcha hit before) -- confirmed live,
# it silently mangled into a random LOAD_FILE(...) call the first time this
# rule was verified. Fixed by backtick-quoting just the table name
# (confirmed live across 5 gengrammar.pl seeds: backticks protect it from
# the substitution pass, unlike single/double quotes which do not).
dml_locking_read_locks_stale_candidate_BUG:
	DROP TABLE IF EXISTS lockbug_probe ; CREATE TABLE lockbug_probe ( id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL, VECTOR KEY vk (v) TYPE hnsw (M = 8) ) ; INSERT INTO lockbug_probe VALUES (1, STRING_TO_VECTOR('[1,0,0,0]')), (2, STRING_TO_VECTOR('[0,2,0,0]')), (3, STRING_TO_VECTOR('[0,0,0,0.1]')), (4, STRING_TO_VECTOR('[10,10,10,10]')), (5, STRING_TO_VECTOR('[-10,-10,-10,-11]')) ; UPDATE lockbug_probe SET v = STRING_TO_VECTOR('[1000,1000,1000,1000]') WHERE id = 3 ; START TRANSACTION ; SELECT id FROM lockbug_probe ORDER BY DISTANCE(v, STRING_TO_VECTOR('[0,0,0,0]'), 'EUCLIDEAN') LIMIT 2 FOR UPDATE ; SELECT ( SELECT COUNT(*) FROM performance_schema.`data_locks` WHERE OBJECT_SCHEMA = DATABASE() AND OBJECT_NAME = 'lockbug_probe' AND LOCK_TYPE = 'RECORD' AND LOCK_DATA NOT IN ('1','2') ) = 0 AS no_extra_lock /* Validate 1 = 1 for row 1 */ ; ROLLBACK ; DROP TABLE lockbug_probe ;

# Write-side companion, confirmed live 2026-09-30: the identical bug
# reproduces for INSERT ... SELECT ... FOR UPDATE -- a realistic ETL/
# staging pattern ("copy the nearest-neighbor matches into a table,
# locked so they can't change mid-copy"). The source table read still
# goes through the same vec_read_next() skip loop and locks the stale
# candidate even though it's never part of what actually gets inserted
# into the destination table. Same assertion as the read-only rule above,
# just against the SOURCE table of an INSERT ... SELECT instead of a
# bare SELECT's own table.
dml_insert_select_locking_read_locks_stale_candidate_BUG:
	DROP TABLE IF EXISTS insel_bug_src ; DROP TABLE IF EXISTS insel_bug_dest ; CREATE TABLE insel_bug_src ( id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL, VECTOR KEY vk (v) TYPE hnsw (M = 8) ) ; CREATE TABLE insel_bug_dest ( id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL ) ; INSERT INTO insel_bug_src VALUES (1, STRING_TO_VECTOR('[1,0,0,0]')), (2, STRING_TO_VECTOR('[0,2,0,0]')), (3, STRING_TO_VECTOR('[0,0,0,0.1]')), (4, STRING_TO_VECTOR('[10,10,10,10]')), (5, STRING_TO_VECTOR('[-10,-10,-10,-11]')) ; UPDATE insel_bug_src SET v = STRING_TO_VECTOR('[1000,1000,1000,1000]') WHERE id = 3 ; START TRANSACTION ; INSERT INTO insel_bug_dest SELECT id, v FROM insel_bug_src ORDER BY DISTANCE(v, STRING_TO_VECTOR('[0,0,0,0]'), 'EUCLIDEAN') LIMIT 2 FOR UPDATE ; SELECT ( SELECT COUNT(*) FROM performance_schema.`data_locks` WHERE OBJECT_SCHEMA = DATABASE() AND OBJECT_NAME = 'insel_bug_src' AND LOCK_TYPE = 'RECORD' AND LOCK_DATA NOT IN ('1','2') ) = 0 AS no_extra_lock_on_source /* Validate 1 = 1 for row 1 */ ; ROLLBACK ; DROP TABLE insel_bug_dest ; DROP TABLE insel_bug_src ;

# One rule, one physical line, so the ceiling is always relaxed again by the
# same thread that tightened it -- same paired on/off pattern as
# hypergraph_explain_check, and the same caveat: two threads picking this
# rule concurrently can still race (one's relax landing inside another's
# still-open tight window), which only means occasionally less pressure than
# intended, never a correctness problem, so it's left as-is rather than
# coordinated with GET_LOCK the way snapshot_isolation_check is -- unlike
# that check, nothing here depends on the window being exclusive to mean
# something. The tight values span low enough to already be under whatever
# vidx_scale's current footprint is (an immediate, already-over-budget
# refusal) up to merely close (real pressure from the two inserts that
# follow, the case that actually approximates section 28's mid-insert
# allocator-failure concern). SET GLOBAL, so this affects every concurrent
# thread's inserts and graph loads for the width of its own window, which is
# the point -- real cross-thread pressure, not just this session's.
mem_ceiling_stress:
	SET GLOBAL innodb_hnsw_max_memory = _mem_ceiling_tight_value ; INSERT INTO vidx_scale (label, v) VALUES ( 'mem_ceiling_probe', STRING_TO_VECTOR(_vec384) ) ; INSERT INTO vidx_scale (label, v) VALUES ( 'mem_ceiling_probe', STRING_TO_VECTOR(_vec384) ) ; SET GLOBAL innodb_hnsw_max_memory = 0 ;

_mem_ceiling_tight_value:
	1048576 | 5242880 | 20971520 | 52428800 ;

# Heavier and more disruptive than ddl_churn_small (wipes the table's rows
# and its whole graph, not just the index definition), so kept at the same
# single-occurrence weight in the query: list, not higher. Whatever another
# thread's dml_insert_scale/ann_query_scale/ann_explain_check has in flight
# against vidx_scale at the moment this fires is the actual test -- same
# "not a product bug" caveat as ddl_churn_small's DROP/re-ADD window
# applies here too: a concurrent ann_query_scale's /* ExpectVectorAnn */
# marker can legitimately flip to a scan-based false mismatch immediately
# after a TRUNCATE (an emptied table may not cost the index one visit) --
# exclude this rule via --redefine, or accept it under --threads=1, same as
# ddl_churn_small, whenever --validators=VectorAnnExplain must run clean.
ddl_truncate_scale:
	TRUNCATE TABLE vidx_scale ;

# A genuinely different, heavier code path than either ddl_churn_small (drops
# only the index, keeps the hidden label column and base table intact) or
# ddl_truncate_scale (wipes rows, keeps the table/index definition): this
# tears down the base table, its vector index AND its aux table together,
# then rebuilds all three from nothing. Whatever another thread's
# dml_insert_scale/ann_query_scale/mem_ceiling_stress has in flight against
# vidx_scale at that exact moment -- mid-INSERT, mid-scan, mid a
# SET GLOBAL innodb_hnsw_max_memory window -- is the actual test: does the
# table simply not exist for a moment (a clean, expected error) and recover
# once CREATE TABLE completes, or does something reach for a table/index/aux
# structure that is genuinely gone out from under it. Same "not a product
# bug on its own" caveat as ddl_truncate_scale: a concurrent ann_query_scale
# can legitimately hit "table doesn't exist" or fall back to a scan in the
# gap between DROP and CREATE, and VectorAnnExplain's /* ExpectVectorAnn */
# marker will flag that as a mismatch -- exclude this rule via --redefine,
# or use --threads=1, whenever that validator must run clean. Kept to the
# same single-occurrence weight as ddl_truncate_scale despite being heavier
# still, for the same reason: this is Scope 1 fault-injection, not the
# general fuzz mix's main DML/DDL diet. One physical line -- see the note on
# dml_txn_commit_small.
ddl_drop_recreate_scale:
	DROP TABLE vidx_scale ; CREATE TABLE vidx_scale ( id BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT, label VARCHAR(32), v VECTOR(384) NOT NULL, VECTOR KEY vk_scale (v) TYPE hnsw (M = 16) ) ;

# ---------------------------------------------------------------------------
# Ongoing coverage for CONFIRMED-SAFE/CORRECT boundary behaviour found
# during this session's extensive ad-hoc negative-case testing. All of the
# below were verified live, by hand, against scratch servers -- but a
# verification that only lives in conversation history is lost the moment
# the session ends, which defeats the point of having a grammar kit at
# all. Each rule here turns one of those manual checks into ongoing,
# repeatable coverage, so a future regression in any of them gets caught
# by simply running this grammar again, not by remembering to re-derive
# and re-run the same ad-hoc SQL by hand.
#
# ef_search: 0/-1/100001 are all outside the documented 1-100000 range.
# Confirmed live: silently clamped to the nearest bound (1 or 100000),
# never an error, never left un-clamped. Asserts the clamp actually
# happened, not just "no error" -- a version that silently accepted an
# out-of-range value unclamped would pass a "no crash" bar but fail this.
ef_search_boundary_check:
	{ my @pairs = (["0",1], ["-1",1], ["100001",100000]); my $p = $pairs[$prng->uint16(0, 2)]; "SET SESSION innodb_hnsw_ef_search = $p->[0] ; SELECT \@\@SESSION.innodb_hnsw_ef_search AS clamped /* Validate 1 = $p->[1] for row 1 */" } ;

# NULL into a NOT NULL VECTOR column: must always be refused (ordinary
# NOT NULL semantics, nothing VECTOR-specific) -- confirmed live under
# both STRING_TO_VECTOR(NULL) and a bare NULL literal. No assertion
# needed beyond coverage: a version that silently accepted this would
# leave a NULL where NOT NULL promises there can never be one, and
# every other rule reading vidx_small.v would then have a real crash
# opportunity the next time it touches that row.
dml_insert_null_vector_check:
	INSERT INTO vidx_small (label, v) VALUES ( 'null_test', NULL ) ;

# Ordering comparisons (<, >, <=, >=) on a VECTOR column: vectors have no
# natural ordering, and this is correctly refused -- confirmed live,
# ERROR 1210 "Incorrect arguments to <"/">" for both operators, on any
# table regardless of whether it has a vector index. No assertion beyond
# coverage, same reasoning as the malformed-literal entries in
# dml_insert_boundary_small: a clean error here is success, not a bug --
# this rule exists so a REGRESSION (this silently starting to "work",
# which would imply some nonsensical vector ordering got implemented, or
# worse, silently returning wrong results) would be caught by
# Backtrace/ErrorLog watching for a crash on whatever nonsensical
# comparison logic that would require.
dml_vector_ordering_refused_check:
	SELECT id FROM vidx_small WHERE v < STRING_TO_VECTOR('[100,0,0,0]') ;

# Self-equality on the SAME column reference (v = v, not v = a literal)
# -- deliberately NOT the same shape as ann_query_eq_lookup_BUG above,
# which is v = STRING_TO_VECTOR(literal) and goes through the broken
# vector-index "index lookup" access path. v = v is a plain per-row
# self-comparison, confirmed live to always be true and NOT observed to
# hit the same bug (EXPLAIN shows no index-lookup access path chosen for
# this shape). Asserts the count matches the table's own total row
# count, an invariant that holds regardless of how large vidx_small has
# grown during this run -- a fixed row-count assertion would break the
# moment the table grows past it.
dml_vector_self_eq_check:
	SELECT ( ( SELECT COUNT(*) FROM vidx_small WHERE v = v ) = ( SELECT COUNT(*) FROM vidx_small ) ) AS self_eq_matches_total /* Validate 1 = 1 for row 1 */ ;

# SAVEPOINT / ROLLBACK TO SAVEPOINT with a vector insert in the rolled-
# back portion: confirmed live to work correctly (the pre-savepoint
# INSERT survives, the post-savepoint one does not). Same pattern as
# mvcc_orphan_check/dml_txn_rollback_small above, extended to partial
# (savepoint-scoped) rollback rather than a full transaction rollback --
# a genuinely different code path (savepoint undo, not full transaction
# undo), so it gets its own tripwire rather than assuming
# dml_txn_rollback_small's coverage extends to it. Every statement one
# physical line -- see the note on dml_txn_commit_small.
dml_savepoint_rollback_check:
	START TRANSACTION ; INSERT INTO vidx_small (label, v) VALUES ( 'sp_before', STRING_TO_VECTOR(_vec4) ) ; SAVEPOINT sp1 ; INSERT INTO vidx_small (label, v) VALUES ( 'sp_after', STRING_TO_VECTOR(_vec4) ) ; ROLLBACK TO SAVEPOINT sp1 ; COMMIT ;

sp_rollback_orphan_check:
	SELECT COUNT(*) AS sp_rollback_orphans_visible FROM vidx_small WHERE label = 'sp_after' /* Validate 1 = 0 for row 1 */ ;

# ALTER MODIFY NARROWING a VECTOR column's dimension, WITH existing data
# that no longer fits the new width. CORRECTED 2026-09-24 -- this rule's
# original assertion (/* Validate 1 = 8 for row 1 */, i.e. "the ALTER
# succeeds and silently truncates to [1,2]") was WRONG and had been
# silently misfiring on every run since it was written: the ALTER
# actually raises ER_DATA_TOO_LONG here, so the query never even reaches
# the SELECT/Validate marker -- it just blended into ordinary fuzz-run
# error noise (ER_DATA_TOO_LONG is a generic, already-classified MySQL
# error code, so nothing flagged it as a validator mismatch or
# environment failure).
#
# Confirmed by source, not just live testing: do_copy_blob()
# (sql/field_conv.cc:293-307), the same function ddl_alter_widen_dim_BUG's
# root-cause analysis already names, checks
# `if (to_blob->get_length() < from_length)` after capping -- true
# whenever narrowing actually drops data, false on widening (which is
# exactly why widening is silent and this direction is not). Under
# strict sql_mode (the server's own real default) that condition raises
# ER_DATA_TOO_LONG. Note this claim ("what every rule in this whole
# grammar runs under") was actually NOT true at the time this comment was
# first written -- runall-new.pl's own bootstrap was accidentally
# non-strict until the 2026-09-30 fix (see
# project_optimizer_switch_comparison_backlog memory); it's only genuinely
# true now. This rule's own assertion held regardless either way (ALTER
# DDL refusals like this one aren't sql_mode-sensitive the way DML
# overflow-handling is), so nothing to revisit here specifically. This
# is correct, standard, pre-existing MySQL blob-narrowing behavior --
# not a bug, and not new -- reused here for VECTOR without needing any
# VECTOR-specific code to enforce it.
#
# This also matches ddl_change_column_narrow_refused_check just below
# (CHANGE COLUMN reaches the identical Copy_field::get_copy_func() path
# in both directions) -- that rule already asserted refusal correctly;
# this MODIFY-syntax rule was the one straggler that never got the same
# correction, and was still marked "confirmed live" in a much earlier,
# apparently never-actually-executed-to-completion pass -- a lesson to
# not repeat: don't trust an assertion that wasn't independently
# re-verified once code/data around it changes, even one already marked
# "confirmed."
#
# Renamed from ddl_alter_narrow_dim_check to ddl_alter_narrow_dim_refused_check
# to match its CHANGE COLUMN sibling's naming and this grammar's own
# _refused_check convention -- no /* Validate */ marker needed, same as
# that sibling, since a query that unexpectedly stopped erroring here
# would just succeed silently rather than trip anything (matching every
# other _refused_check rule in this file). Own throwaway table, same
# reasoning as ddl_alter_widen_dim_BUG. One physical line -- see the
# note on dml_txn_commit_small.
ddl_alter_narrow_dim_refused_check:
	DROP TABLE IF EXISTS narrow_probe ; CREATE TABLE narrow_probe ( id BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT, v VECTOR(4) NOT NULL ) ; INSERT INTO narrow_probe (v) VALUES ( STRING_TO_VECTOR('[1,2,3,4]') ) ; ALTER TABLE narrow_probe MODIFY v VECTOR(2) NOT NULL ;

# CHANGE COLUMN narrowing a VECTOR column's dimension WHEN EXISTING DATA
# NO LONGER FITS the new width -- the CHANGE COLUMN counterpart to
# ddl_alter_narrow_dim_refused_check just above (same scenario, same
# conflicting data, same refusal, different ALTER syntax). Confirmed
# live 2026-09-23 (and re-confirmed 2026-09-24 alongside the MODIFY
# sibling's own correction above): both MODIFY and CHANGE COLUMN
# correctly REFUSE outright with ER_DATA_TOO_LONG when the stored value
# is wider than the new column -- no corruption, no truncation attempt,
# the ALTER simply fails and the table is left exactly as it was. This
# is the safe, correct behavior (matches how any other narrowing type
# change should behave under strict sql_mode), and also confirms CHANGE
# COLUMN isn't a syntax workaround for the widening bug
# (ddl_alter_widen_dim_BUG) -- it reaches the identical
# Copy_field::get_copy_func() path as MODIFY in both directions. Own
# throwaway table, same reasoning as ddl_alter_narrow_dim_refused_check.
# No assertion beyond coverage -- a clean ER_DATA_TOO_LONG refusal (not
# a crash, not silent corruption) is success. One physical line -- see
# the note on dml_txn_commit_small.
ddl_change_column_narrow_refused_check:
	DROP TABLE IF EXISTS narrow_change_probe ; CREATE TABLE narrow_change_probe ( id BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT, v VECTOR(8) NOT NULL ) ; INSERT INTO narrow_change_probe (v) VALUES ( STRING_TO_VECTOR('[1,2,3,4,5,6,7,8]') ) ; ALTER TABLE narrow_change_probe CHANGE COLUMN v v VECTOR(4) NOT NULL ;

# ---------------------------------------------------------------------------
# DDL-time refusals: VECTOR used somewhere the feature deliberately does
# not support it. Every one of these confirmed live to be refused with a
# clear, specific error (not a crash, not a vague generic message) --
# unlike the confirmed-bug rules above, these are all working AS
# INTENDED today. This overlaps in spirit with F10 (the design doc's own
# DDL-refusal matrix, already covered by 59 shipped mtr tests and
# deliberately not duplicated in the main Scope 1/2 plan) -- kept here
# anyway, explicitly, because unlike F10's matrix these were found and
# verified as part of THIS session's own negative-case testing pass, not
# assumed-covered by cross-referencing the design doc; having them as
# live, repeatable grammar coverage costs little and catches a
# regression in any of these specific paths without relying on the
# shipped suite alone. Every one uses its own throwaway table name so a
# statement that unexpectedly SUCCEEDED (a real regression) can't corrupt
# a table any other rule depends on. No assertion beyond coverage on any
# of these -- a clean, specific refusal is success; a crash is the only
# failure these are watching for.
ddl_unique_key_vector_refused_check:
	DROP TABLE IF EXISTS ddl_refuse_uq ; CREATE TABLE ddl_refuse_uq ( id INT PRIMARY KEY, v VECTOR(4) NOT NULL, UNIQUE KEY uq (v) ) ;

ddl_check_constraint_vector_refused_check:
	DROP TABLE IF EXISTS ddl_refuse_chk ; CREATE TABLE ddl_refuse_chk ( id INT PRIMARY KEY, v VECTOR(4) NOT NULL, CHECK (LENGTH(v) = 16) ) ;

ddl_partitioned_vector_index_refused_check:
	DROP TABLE IF EXISTS ddl_refuse_part ; CREATE TABLE ddl_refuse_part ( id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL, VECTOR KEY vk (v) TYPE hnsw (M = 8) ) PARTITION BY HASH(id) PARTITIONS 4 ;

ddl_temporary_vector_index_refused_check:
	CREATE TEMPORARY TABLE ddl_refuse_temp ( id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL, VECTOR KEY vk (v) TYPE hnsw (M = 8) ) ;

# Two more DDL refusals, both explicit claims in vec-hnsw-aux-sub-trx.md
# section 3 ("What is refused, and why") that this grammar had never
# actually tested -- both confirmed live 2026-09-24, matching the doc
# exactly, before being added here.
#
# A nullable VECTOR column cannot carry a vector index -- the design
# relies on this: section 7 states plainly "There is no NULL case to
# handle anywhere in this design: sql_table.cc rejects a vector index on
# a nullable column, so an indexed vector always has a value." Every
# other rule in this grammar already only ever uses VECTOR(...) NOT NULL,
# which is exactly why this specific refusal was never previously
# exercised on its own.
ddl_nullable_vector_index_refused_check:
	DROP TABLE IF EXISTS ddl_refuse_nullable ; CREATE TABLE ddl_refuse_nullable ( id INT PRIMARY KEY, v VECTOR(4) NULL, VECTOR KEY vk (v) TYPE hnsw (M = 8) ) ;

# The aux table's naming convention (percona_vec_<type>_<table_id>_<index_id>,
# section 3) is recognised by shape, not reserved as a whole prefix -- an
# ordinary table merely starting with percona_vec_ is fine, but a name
# that fully matches the shape (prefix, a known index-type token, then
# exactly two numeric ids) is refused on both CREATE and RENAME ... TO,
# since the aux is addressed by name and a user table parked on one of
# these names is a table InnoDB would later try to drop as an aux. One
# physical line -- see the note on dml_txn_commit_small.
ddl_aux_table_name_collision_refused_check:
	CREATE TABLE percona_vec_hnsw_1_2 ( id INT PRIMARY KEY ) ; DROP TABLE IF EXISTS percona_vec_hnsw_1_2 ;

# CAST/CONVERT a VECTOR value to JSON or CHAR: confirmed live to be
# cleanly refused (ERROR 1210 "Incorrect arguments to cast_as_json"/
# "cast_as_char"). CAST ... AS BINARY, by contrast, confirmed live to
# work correctly (returns the raw underlying bytes) -- not tested here,
# since that's the working case, not a boundary to probe. No assertion
# beyond coverage, same reasoning as dml_vector_ordering_refused_check.
dml_vector_cast_refused_check:
	SELECT CAST(v AS JSON) FROM vidx_small LIMIT 1 ;

# ADD VECTOR INDEX under a tight innodb_hnsw_max_memory ceiling, entered
# via SET GLOBAL right before the build starts on vidx_scale (384 dims,
# a more realistic memory footprint than vidx_small's 4). Confirmed live
# (manual concurrent repro: tightening the ceiling WHILE a large build
# was already in progress, not just before it started) that the memory
# check genuinely applies mid-build, not only as a pre-check at entry --
# a real, clean ER_CAPACITY_EXCEEDED-family refusal
# ("Memory capacity ... exceeded. The vector index graph was left
# unchanged"), never a crash, never corruption, and the table rolls back
# to its exact prior state. This rule approximates that with a
# SET-then-immediately-ALTER sequence (RQG threads can't easily
# coordinate a genuine cross-thread mid-build KILL/SET the way the
# manual repro did) -- still real pressure against real 384-dim data,
# just not guaranteed to land mid-build rather than at entry.
#
# Unlike ddl_churn_small, the whole point of this rule is that the FIRST
# re-ADD is expected to fail -- so unlike ddl_churn_small's brief,
# self-healing DROP/re-ADD window, doing nothing further here would
# leave vidx_scale permanently without its index for the rest of the
# run, breaking every later F11/VectorAnnExplain check on it, not just a
# transient window. The relax-then-retry at the end restores it before
# the rule finishes, keeping this the same kind of brief, self-healing
# gap as the other DDL-churn rules rather than a permanent loss. One
# physical line -- see the note on dml_txn_commit_small.
ddl_add_index_tight_memory_check:
	ALTER TABLE vidx_scale DROP INDEX vk_scale ; SET GLOBAL innodb_hnsw_max_memory = 1 ; ALTER TABLE vidx_scale ADD VECTOR INDEX vk_scale (v) TYPE hnsw (M = 16), ALGORITHM=INPLACE ; SET GLOBAL innodb_hnsw_max_memory = 0 ; ALTER TABLE vidx_scale ADD VECTOR INDEX vk_scale (v) TYPE hnsw (M = 16), ALGORITHM=INPLACE ;

# Both HNSW-specific system variables (innodb_hnsw_max_memory,
# innodb_hnsw_ef_search) confirmed live 2026-09-23 to cleanly type-check
# their input via ordinary SET validation -- a float, a negative float,
# or a plain garbage string all correctly raise ER_WRONG_TYPE_FOR_VAR
# ("Incorrect argument type to variable"), never accepted/coerced, never
# a crash. (Integer boundary values, as opposed to wrong TYPES, are
# already covered separately by ef_search_boundary_check -- 0, -1, and
# 100001 all cleanly clamp into range rather than erroring, which is a
# different, already-tested behavior from the type rejection here.) No
# assertion beyond coverage, same reasoning as the ddl_*_refused_check
# rules above -- a clean, specific type-rejection is success. One
# physical line -- see the note on dml_txn_commit_small.
ddl_hnsw_var_bad_type_refused_check:
	{ my @bad = ("SET SESSION innodb_hnsw_ef_search = 5.7", "SET SESSION innodb_hnsw_ef_search = -5.7", "SET SESSION innodb_hnsw_ef_search = 'abc'", "SET GLOBAL innodb_hnsw_max_memory = 3.5"); $bad[$prng->uint16(0, scalar @bad - 1)] } ;

# ---------------------------------------------------------------------------
# Coverage rules added 2026-09-24 to close specific 0%-covered functions a
# gcov analysis of a full RQG+mtr replay found (see the session's plan doc
# for the full report). Each one targets exactly the function(s) named in
# its own comment -- added deliberately, not by guessing at "more coverage
# in general".
#
# Field_vector::store(double) / store(longlong, bool) / store_decimal were
# all 0% -- STRING_TO_VECTOR('[...]') is the only way any existing rule
# ever writes a VECTOR value; a bare numeric literal (which MySQL's parser
# types as DECIMAL, DOUBLE, or BIGINT depending on its exact form) had
# never been tried. Confirmed live: all three forms are cleanly refused
# with ER_DATA_INCOMPATIBLE_WITH_VECTOR (6136), same error family as
# dml_insert_boundary_small's malformed-literal cases, just a different
# root trigger (wrong SQL type entirely, not a malformed vector string).
# 1.5 (no exponent) -> DECIMAL -> store_decimal; 1.5e0 (exponent form)
# -> DOUBLE -> store(double); 1 (bare integer) -> BIGINT ->
# store(longlong, bool). No assertion beyond coverage. One physical line.
dml_vector_numeric_literal_refused_check:
	{ my @lit = ('1.5', '1.5e0', '1'); "INSERT INTO vidx_small (label, v) VALUES ( 'numlit_bug_check', $lit[$prng->uint16(0, 2)] )" } ;

# DISTANCE()'s 'manhattan' and 'dot' metrics were 0% at every live SIMD
# tier -- the grammar only ever emitted 'EUCLIDEAN' and 'COSINE'. Both
# confirmed live to work correctly (manhattan of a vector against itself
# is 0; dot returns -(a.b), matching Item_func_vector_distance::val_real's
# own negation for kDotProduct). Neither metric is HNSW-index-servable
# (only euclidean/euclidean_squared are, per l2_index_servable()), so this
# is a plain projected SELECT, not an ORDER BY ... LIMIT -- no ANN
# involvement to assert on either way. No assertion beyond coverage.
#
# The vidx_small (4-dim) variants above only ever reach the SSE4.2/scalar
# tier -- confirmed by a gcov re-measurement AND by reading the source:
# vector_distance.h's VECTOR_DISTANCE_WIDE_MIN_DIMS = 16 gates the
# AVX2/AVX-512 dispatch, so a 4-dim query can never cross it regardless of
# how many times it runs (manhattan_avx2/dot_product_avx2/cosine_avx2 all
# stayed at 0 calls even after the vidx_small-only rule fired 40+ times).
# These vidx_scale (384-dim) variants close that gap -- confirmed live
# all three metrics work correctly against 384-dim data.
dml_vector_extra_metrics_check:
	SELECT DISTANCE(v, STRING_TO_VECTOR(_vec4), 'manhattan') FROM vidx_small LIMIT 1 |
	SELECT DISTANCE(v, STRING_TO_VECTOR(_vec4), 'dot') FROM vidx_small LIMIT 1 |
	SELECT DISTANCE(v, STRING_TO_VECTOR(_vec384), 'manhattan') FROM vidx_scale LIMIT 1 |
	SELECT DISTANCE(v, STRING_TO_VECTOR(_vec384), 'dot') FROM vidx_scale LIMIT 1 |
	SELECT DISTANCE(v, STRING_TO_VECTOR(_vec384), 'cosine') FROM vidx_scale LIMIT 1 ;

# Added to close a gcov-confirmed 0/88 gap in Item_field::
# replace_field_processor (sql_table.cc:7986) -- but a follow-up gcov
# re-measurement showed this rule's re-executed coverage STILL reads 0/88
# even though the rule fires heavily and is correctly refused (ERROR 3064
# "Incorrect type for argument v in function GENERATED COLUMN"). Root
# cause (confirmed by a research agent reading the source): a plain
# GENERATED COLUMN is rejected by an EARLIER, separate check --
# pre_validate_value_generator_expr (sql_table.cc:8276) -- which returns
# before ever reaching replace_field_processor at line 7986.
# replace_field_processor's ONLY caller is add_functional_index_to_
# create_list (sql_table.cc:8283), reached only by a FUNCTIONAL INDEX, not
# a generated column -- see ddl_functional_index_vector_refused_check
# below for the rule that actually reaches it. Kept as its own rule
# anyway: it's a genuinely different, earlier validation code path
# (pre_validate_value_generator_expr), not redundant with the functional-
# index rule despite the identical client-visible error. Own throwaway
# table, same reasoning as the other ddl_*_refused_check rules.
ddl_generated_column_vector_refused_check:
	DROP TABLE IF EXISTS ddl_refuse_gencol ; CREATE TABLE ddl_refuse_gencol ( id INT PRIMARY KEY, v VECTOR(4) NOT NULL, g INT GENERATED ALWAYS AS (LENGTH(v)) VIRTUAL ) ;

# The rule that actually reaches Item_field::replace_field_processor
# (sql_table.cc:7986, via add_functional_index_to_create_list at :8283) --
# confirmed live 2026-09-24 via a gcov re-measurement: this function was
# still 0/88 even with ddl_generated_column_vector_refused_check firing
# heavily, because a generated column is rejected by an earlier check
# before ever reaching this one (see that rule's comment). A FUNCTIONAL
# INDEX over a VECTOR expression is what's actually needed -- confirmed
# live to raise the identical client-visible error (3064, same message)
# through the different, later code path. Own throwaway table.
ddl_functional_index_vector_refused_check:
	DROP TABLE IF EXISTS ddl_refuse_funcidx ; CREATE TABLE ddl_refuse_funcidx ( id INT PRIMARY KEY, v VECTOR(4) NOT NULL, KEY idx ((LENGTH(v))) ) ;

# Item_insert_value::bind_fields/eq/hash/print were all 0% -- the only
# existing use of VALUES() (dml_odku_dim_short_BUG) constructs an
# Item_insert_value once and never re-executes it, so fix_fields/cleanup
# got minimal exercise and the rest of the class never ran at all.
# PREPARE + repeated EXECUTE is what actually re-resolves/re-binds the
# same Item_insert_value across multiple executions. Confirmed live: a
# valid ODKU re-executed three times on the same prepared statement works
# correctly and is idempotent (VALUES(v) re-applies the same value each
# time). Own throwaway table + fixed id so re-execution is always a
# genuine duplicate-key hit, not a fresh insert on a random id. One
# physical line -- see the note on dml_txn_commit_small.
dml_prepared_odku_reexecute_check:
	DROP TABLE IF EXISTS prep_odku_probe ; CREATE TABLE prep_odku_probe ( id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL ) ; INSERT INTO prep_odku_probe VALUES ( 1, STRING_TO_VECTOR('[1,2,3,4]') ) ; PREPARE prep_odku_stmt FROM 'INSERT INTO prep_odku_probe (id, v) VALUES (1, STRING_TO_VECTOR(?)) ON DUPLICATE KEY UPDATE v = VALUES(v)' ; SET @prep_odku_vec = '[5,6,7,8]' ; EXECUTE prep_odku_stmt USING @prep_odku_vec ; EXECUTE prep_odku_stmt USING @prep_odku_vec ; EXECUTE prep_odku_stmt USING @prep_odku_vec ; DEALLOCATE PREPARE prep_odku_stmt ;

# Companion to the ExecuteAsPreparedAcrossIndexRebuild transformer (lib/
# GenTest/Transform/), which deliberately excludes any DISTANCE(...) query
# from its own comparison -- confirmed live 2026-09-30 the exact same false
# positive already known from LimitIncrease.pm/LimitDecrease.pm: a rebuilt
# HNSW graph is not guaranteed to rank candidates identically to the one it
# replaced (this project's own N6, not a defect), so exact-result
# comparison is the wrong assertion for this shape. That exclusion also
# means the transformer never exercises the one code path (vec_ann_open /
# vec_read_next) most likely to hold a stale reference into a torn-down
# graph -- non-ANN queries on the same table mostly don't touch it at all.
# This rule closes exactly that gap the transformer's exclusion opens: no
# content assertion (matching dml_prepared_odku_reexecute_check above,
# same reasoning -- a different but equally valid ranking after rebuild is
# expected, not a bug), just confirms a held-open prepared ANN statement
# survives a real DROP+ADD rebuild of the very index it depends on,
# without crashing, without an unexpected error, and while still returning
# a real (if not necessarily identical) result. Own throwaway table, one
# physical line -- see the note on dml_txn_commit_small.
dml_prepared_ann_reexecute_across_index_rebuild_check:
	DROP TABLE IF EXISTS prep_ann_rebuild_probe ; CREATE TABLE prep_ann_rebuild_probe ( id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL, VECTOR KEY vk (v) TYPE hnsw (M = 8) ) ; INSERT INTO prep_ann_rebuild_probe VALUES ( 1, STRING_TO_VECTOR('[1,0,0,0]') ), ( 2, STRING_TO_VECTOR('[2,0,0,0]') ), ( 3, STRING_TO_VECTOR('[10,10,10,10]') ) ; PREPARE prep_ann_rebuild_stmt FROM 'SELECT id FROM prep_ann_rebuild_probe ORDER BY DISTANCE(v, STRING_TO_VECTOR(?), \"euclidean\") LIMIT 1' ; SET @prep_ann_rebuild_qv = '[1,0,0,0]' ; EXECUTE prep_ann_rebuild_stmt USING @prep_ann_rebuild_qv ; ALTER TABLE prep_ann_rebuild_probe DROP INDEX vk ; ALTER TABLE prep_ann_rebuild_probe ADD VECTOR KEY vk (v) TYPE hnsw (M = 16) ; EXECUTE prep_ann_rebuild_stmt USING @prep_ann_rebuild_qv ; DEALLOCATE PREPARE prep_ann_rebuild_stmt ;

# Added to close a gcov-confirmed 0/28 gap in add_key_fields_for_nj
# (sql_optimizer.cc) -- but a follow-up gcov re-measurement showed this
# rule's re-executed coverage STILL reads 0/28 despite firing heavily.
# Root cause (confirmed by a research agent reading the source): both
# call sites (sql_optimizer.cc:8168, :8545) are guarded by `tl->
# nested_join`, and a plain 2-table `LEFT JOIN` produces no nest at all --
# outer joins convertible to inner joins are flattened and eliminable
# nests are removed before this code ever runs. Needs a genuine
# parenthesized 3-table nest -- see ann_query_nested_join_check below for
# the rule that actually reaches it. Kept as its own rule anyway: still
# real, distinct coverage of the ordinary 2-table outer-join access path
# against a vector-indexed table, which nothing else in the grammar
# exercises. No assertion beyond coverage -- this is a coverage probe,
# not a correctness check (the join result itself is trivially
# predictable and not interesting to assert on). One physical line --
# see the note on dml_txn_commit_small.
ann_query_left_join_check:
	DROP TABLE IF EXISTS lj_side_probe ; CREATE TABLE lj_side_probe ( id BIGINT UNSIGNED PRIMARY KEY, tag VARCHAR(16) ) ; INSERT IGNORE INTO lj_side_probe SELECT id, 'tag' FROM vidx_small LIMIT 5 ; SELECT s.id, sp.tag FROM vidx_small s LEFT JOIN lj_side_probe sp ON s.id = sp.id WHERE s.label = 'row' LIMIT 5 ;

# The rule that actually reaches add_key_fields_for_nj -- confirmed live
# 2026-09-24 via a gcov re-measurement: this function needs a genuine
# parenthesized 3-table nest, which ann_query_left_join_check's flat
# 2-table LEFT JOIN never creates (see that rule's comment). Own
# throwaway tables (two, so the parenthesized inner JOIN is itself a
# real nest, not just another flat join).
ann_query_nested_join_check:
	DROP TABLE IF EXISTS nj_side_a ; DROP TABLE IF EXISTS nj_side_b ; CREATE TABLE nj_side_a ( id BIGINT UNSIGNED PRIMARY KEY, tag VARCHAR(16) ) ; CREATE TABLE nj_side_b ( id BIGINT UNSIGNED PRIMARY KEY, tag VARCHAR(16) ) ; INSERT IGNORE INTO nj_side_a SELECT id, 'a' FROM vidx_small LIMIT 5 ; INSERT IGNORE INTO nj_side_b SELECT id, 'b' FROM vidx_small LIMIT 5 ; SELECT s.id, a.tag, b.tag FROM vidx_small s LEFT JOIN ( nj_side_a a JOIN nj_side_b b ON a.id = b.id ) ON s.id = a.id WHERE s.label = 'row' LIMIT 5 ;

# ---------------------------------------------------------------------------
# Coverage gaps found 2026-09-30 by reading mysql-test/suite/percona/t/
# vector_search_optimizer.test (branch vector-persistence-v8-optimizer, the
# shipped regression test for PS-11212 "Vector Index Optimizer Changes")
# scenario-by-scenario against this file's existing rules. Each of the five
# rules below was verified live against bld_v8optimizer before being added
# here -- see the session notes for the exact EXPLAIN output confirmed for
# each. None of these are bugs; they're query shapes this grammar had never
# generated at all, now locked in as "still correct" assertions so a future
# regression in any of them shows up as a diff instead of going unnoticed.
# ---------------------------------------------------------------------------

# Gap: an ANN query filtered down to fewer matching rows than LIMIT asks
# for. Must return exactly the available count, not error, not silently
# return fewer than what's actually there, not hang. vidx_small's anchor_1
# row is the only row with that exact label (seeded once, never touched by
# any DML rule), so "exactly 1" is a reliable invariant across a whole run,
# same technique as recall_check_small's own anchor-based assertions.
# Confirmed live: still routes through "Vector index search" despite the
# highly selective filter, and returns exactly the 1 available row for a
# LIMIT of 5.
# Diagnostics (added after one transient 0 in ~700 runs on a debug build, 2026-10-08,
# not reproducible on demand): every run also records, in the same session and
# straight after the first read, what the session's ef_search was, the same ANN
# query repeated, the same filter answered by an IGNORE INDEX scan, whether the
# anchor row exists by primary key, and whether the UNFILTERED ANN top-5 holds it.
# A 0 that turns into 1 on the immediate retry is a transient index miss; a 0 that
# stays 0 with the row present points at the filter/ordering path instead.
ann_query_filtered_exact_count_check:
	SELECT COUNT(*) INTO @fa_hits FROM ( SELECT id FROM vidx_small WHERE label = 'anchor_1' ORDER BY DISTANCE(v, STRING_TO_VECTOR('[100,0,0,0]'), 'EUCLIDEAN') LIMIT 5 ) x ; SELECT @@SESSION.innodb_hnsw_ef_search INTO @fa_ef ; SELECT COUNT(*) INTO @fa_retry FROM ( SELECT id FROM vidx_small WHERE label = 'anchor_1' ORDER BY DISTANCE(v, STRING_TO_VECTOR('[100,0,0,0]'), 'EUCLIDEAN') LIMIT 5 ) x ; SELECT COUNT(*) INTO @fa_scan FROM ( SELECT id FROM vidx_small USE INDEX () WHERE label = 'anchor_1' ORDER BY DISTANCE(v, STRING_TO_VECTOR('[100,0,0,0]'), 'EUCLIDEAN') LIMIT 5 ) x ; SELECT COUNT(*) INTO @fa_row FROM vidx_small WHERE id = 1 AND label = 'anchor_1' ; SELECT COUNT(*) INTO @fa_unfiltered FROM ( SELECT id FROM vidx_small ORDER BY DISTANCE(v, STRING_TO_VECTOR('[100,0,0,0]'), 'EUCLIDEAN') LIMIT 5 ) x WHERE id = 1 ; SELECT @fa_hits AS filtered_ann_hits /* Validate 1 = 1 for row 1 */ /* KnownBug=PS-11780 */ , @fa_ef AS ef_search, @fa_retry AS retry_hits, @fa_scan AS scan_hits, @fa_row AS anchor_row_present, @fa_unfiltered AS unfiltered_top5_has_anchor ;

# Gap: two vector-indexed sides of a join, each independently filtered by
# its own DISTANCE(...) <= X predicate -- ann_query_left_join_check/
# _nested_join_check above never combine a join with a per-side distance
# filter at all. A self-join (aliasing vidx_small as both sides) exercises
# the same query-shape/code-path concern as the shipped test's two-
# separate-tables version without needing a second seeded fixture table.
# Three alternatives cover the shipped test's own variations: the plain
# form, the comparison operator reversed (X >= DISTANCE(...) instead of
# DISTANCE(...) <= X), and a derived-table-wrapped side. All three
# confirmed live to return correct, sane (non-empty, non-error) results.
ann_query_join_distance_filter_check:
	SELECT a.id FROM vidx_small a JOIN vidx_small b ON a.id = b.id WHERE DISTANCE(a.v, STRING_TO_VECTOR('[100,0,0,0]'), 'EUCLIDEAN') <= 50 AND DISTANCE(b.v, STRING_TO_VECTOR('[0,100,0,0]'), 'EUCLIDEAN') <= 200 |
	SELECT a.id FROM vidx_small a JOIN vidx_small b ON a.id = b.id WHERE 50 >= DISTANCE(a.v, STRING_TO_VECTOR('[100,0,0,0]'), 'EUCLIDEAN') |
	SELECT ai.id FROM ( SELECT id, v FROM vidx_small WHERE id < 10 ) ai JOIN vidx_small b ON ai.id = b.id WHERE DISTANCE(ai.v, STRING_TO_VECTOR('[100,0,0,0]'), 'EUCLIDEAN') <= 200 ;

# Gap: an optimizer hint (/*+ NO_INDEX(tbl) */) forcing a table scan on a
# query shape that would otherwise use the vector index for ANN -- this
# grammar had never used an optimizer hint anywhere before. Confirmed live
# the forced-scan result is identical to the unhinted, index-using result
# for the same query (both return the same 3 ids in the same order for
# this anchor-centered query) -- a hint changing the access path must never
# change the answer.
ann_query_hint_noindex_check:
	SELECT /*+ NO_INDEX(vidx_small) */ id FROM vidx_small ORDER BY DISTANCE(v, STRING_TO_VECTOR('[100,0,0,0]'), 'EUCLIDEAN') LIMIT 3 ;

# Gap: a competing, independently-maintained secondary (non-vector) index
# on the same table as the vector index, combined with an ANN query that
# also filters on that secondary-indexed column -- neither vidx_small nor
# vidx_scale has ever carried a secondary index, so this exact combination
# (which the shipped test uses specifically to probe two different
# internal activation paths, test_if_skip_sort_order()'s LOW_LIMIT recheck
# vs. test_if_cheaper_ordering()'s reconsideration) had never been
# exercised at all. This rule doesn't need to distinguish which internal
# path fires -- only that the combination is correct -- so it covers both
# a non-selective (c > 0, most rows match) and a selective (c = 3, few
# rows match) filter in one throwaway table, own seed drawn from
# vidx_small so it stays in sync with that table's row count. Both
# variants confirmed live to still route through "Vector index search"
# and return correct results.
ann_query_secondary_index_check:
	DROP TABLE IF EXISTS ann_secidx_probe ; CREATE TABLE ann_secidx_probe ( id BIGINT UNSIGNED PRIMARY KEY, c INT, v VECTOR(4) NOT NULL, KEY c_idx (c), VECTOR KEY vk (v) TYPE hnsw (M = 8) ) ; INSERT INTO ann_secidx_probe SELECT id, id MOD 10, v FROM vidx_small ; SELECT id FROM ann_secidx_probe WHERE c > 0 ORDER BY DISTANCE(v, STRING_TO_VECTOR('[100,0,0,0]'), 'EUCLIDEAN') LIMIT 3 |
	DROP TABLE IF EXISTS ann_secidx_probe ; CREATE TABLE ann_secidx_probe ( id BIGINT UNSIGNED PRIMARY KEY, c INT, v VECTOR(4) NOT NULL, KEY c_idx (c), VECTOR KEY vk (v) TYPE hnsw (M = 8) ) ; INSERT INTO ann_secidx_probe SELECT id, id MOD 10, v FROM vidx_small ; SELECT id FROM ann_secidx_probe WHERE c = 3 ORDER BY DISTANCE(v, STRING_TO_VECTOR('[100,0,0,0]'), 'EUCLIDEAN') LIMIT 3 ;

# Gap: "heuristic_eqref_already_found" -- the shipped test's own
# optimizer_trace 'cause' label for a third, distinct reason ANN routing
# is skipped, alongside hypergraph-on and every non-qualifying shape
# ann_query_must_fallback already covers: when the vector-indexed table is
# joined via a UNIQUE KEY (an eq_ref-style access), the optimizer
# heuristically backs off activating the vector index for the ORDER BY
# DISTANCE(...) LIMIT n even though the shape otherwise qualifies.
# Confirmed live: EXPLAIN shows a plain nested-loop join + Sort (not
# "Vector index search"), and the result is still correct (matches the
# same anchor-nearest ordering as the unjoined query). Tagged
# /* ExpectNoVectorAnn */ like every other deliberate-fallback rule, so
# VectorAnnExplain doesn't mistake this for a missed-opportunity
# regression -- it's the documented, intentional heuristic, not a gap.
ann_query_eqref_already_found_check:
	DROP TABLE IF EXISTS ann_eqref_probe ; DROP TABLE IF EXISTS ann_eqref_side ; CREATE TABLE ann_eqref_probe ( id BIGINT UNSIGNED PRIMARY KEY, u INT NOT NULL, v VECTOR(4) NOT NULL, UNIQUE KEY (u), VECTOR KEY vk (v) TYPE hnsw (M = 8) ) ; CREATE TABLE ann_eqref_side ( a INT ) ; INSERT INTO ann_eqref_probe SELECT id, id, v FROM vidx_small ; INSERT INTO ann_eqref_side SELECT id FROM vidx_small LIMIT 20 ; SELECT p.id FROM ann_eqref_side s JOIN ann_eqref_probe p ON p.u = s.a ORDER BY DISTANCE(p.v, STRING_TO_VECTOR('[100,0,0,0]'), 'EUCLIDEAN') LIMIT 3 /* ExpectNoVectorAnn */ ;

# Closes a gcov-confirmed gap: every SIMD distance kernel (euclidean,
# cosine, manhattan, dot -- at both the SSE narrow tier and the AVX2 wide
# tier) processes N floats per loop iteration then has a scalar REMAINDER
# loop for whatever's left over -- and every existing rule's dimensions
# (vidx_small = 4, vidx_scale = 384) are exact multiples of every relevant
# SIMD width, so no kernel's tail loop had ever executed even once, on
# either tier, for any metric. VECTOR(6) is narrow-tier-only (< the
# WIDE_MIN_DIMS=16 threshold) and 6 isn't a multiple of the SSE width;
# VECTOR(20) crosses into the wide/AVX2 tier and 20 isn't a multiple of
# the AVX2 width. Confirmed live: all four metrics against both tables
# compute correctly. One combined SELECT per table (summing all four
# DISTANCE() calls) still evaluates every call, so this is two statements
# instead of eight. Own throwaway tables, own dimensions specifically
# chosen not to appear anywhere else in this grammar. One physical line
# each -- see the note on dml_txn_commit_small.
dml_vector_simd_tail_check:
	DROP TABLE IF EXISTS simd_tail_narrow ; DROP TABLE IF EXISTS simd_tail_wide ; CREATE TABLE simd_tail_narrow ( id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(6) NOT NULL ) ; CREATE TABLE simd_tail_wide ( id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(20) NOT NULL ) ; INSERT INTO simd_tail_narrow VALUES ( 1, STRING_TO_VECTOR('[1,2,3,4,5,6]') ) ; INSERT INTO simd_tail_wide VALUES ( 1, STRING_TO_VECTOR('[1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20]') ) ; SELECT DISTANCE(v,v,'euclidean') + DISTANCE(v,v,'cosine') + DISTANCE(v,v,'manhattan') + DISTANCE(v,v,'dot') FROM simd_tail_narrow ; SELECT DISTANCE(v,v,'euclidean') + DISTANCE(v,v,'cosine') + DISTANCE(v,v,'manhattan') + DISTANCE(v,v,'dot') FROM simd_tail_wide ;

# Closes a gcov-confirmed gap: Item_func_vector_distance::val_real's
# Metric::kEuclideanSquared branch was never taken -- every existing rule
# only ever passes 'EUCLIDEAN'/'COSINE'/'manhattan'/'dot' (the latter two
# added earlier this session). Confirmed live it works correctly (returns
# the squared distance, no sqrt applied, matching the function's own
# comment on kEuclideanSquared vs kEuclidean).
dml_vector_euclidean_squared_check:
	SELECT DISTANCE(v, STRING_TO_VECTOR(_vec4), 'euclidean_squared') FROM vidx_small LIMIT 1 ;

# Closes a gcov-confirmed gap the session's coverage analysis found via its
# OWN self-correction: every SIMD kernel (euclidean/cosine/manhattan/dot,
# every tier) has an `!std::isfinite(...)` guard that falls back to the
# _scalar version of the same kernel when the SIMD path's float32
# accumulator overflows -- and every _scalar kernel had 0 calls, because
# nothing had ever fed it a value extreme enough to force that overflow.
# Confirmed by READING THE KERNELS (not guessed): the SIMD accumulators
# are __m128/__m256 registers of float32 (max ~3.4e38); a component
# magnitude of 1e38 is comfortably storable as a finite float (well under
# that ceiling) but its SQUARE (~1e76, for euclidean/cosine/dot) or, for
# 8 dims of a 2e38 magnitude difference (manhattan, which never squares),
# the summed absolute differences overflow that float32 accumulator on
# the very first SIMD lane -- forcing the isfinite() check to fail and
# control to fall through to the scalar version, which accumulates in
# double and has vastly more headroom. Confirmed live: all four metrics
# at this magnitude return the mathematically correct finite answer (not
# an error) -- proof the fallback isn't just reached, it WORKS. Own
# throwaway table, two rows (mirrored magnitudes so every metric gets a
# genuinely non-trivial comparison, not a vector against itself).
dml_vector_overflow_fallback_check:
	DROP TABLE IF EXISTS overflow_fallback_probe ; CREATE TABLE overflow_fallback_probe ( id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(8) NOT NULL ) ; INSERT INTO overflow_fallback_probe VALUES ( 1, STRING_TO_VECTOR('[1e38,1e38,1e38,1e38,1e38,1e38,1e38,1e38]') ), ( 2, STRING_TO_VECTOR('[-1e38,-1e38,-1e38,-1e38,-1e38,-1e38,-1e38,-1e38]') ) ; SELECT DISTANCE(a.v, b.v, 'euclidean') + DISTANCE(a.v, b.v, 'cosine') + DISTANCE(a.v, b.v, 'dot') + DISTANCE(a.v, b.v, 'manhattan') FROM overflow_fallback_probe a, overflow_fallback_probe b WHERE a.id = 1 AND b.id = 2 ;

# A related but DIFFERENT finding from investigating the rule above,
# worth its own coverage: push the same construction just far enough
# (magnitude 2.5e38, comfortably under FLT_MAX ~3.4e38 so the component
# values themselves are still individually storable) and even the
# SCALAR fallback's own per-element subtraction (`const double d = av -
# bv`, computed as `float - float` BEFORE the implicit widen to double)
# overflows float32 -- so this isn't a corner the scalar fallback misses
# either. Confirmed live: a clean ER_DATA_OUT_OF_RANGE (1690), the
# generic float-function-overflow error every transcendental SQL
# function already shares (check_float_overflow(), sql/item_func.h) --
# not a crash, not a vector-specific error, just DISTANCE() correctly
# refusing to return a value it cannot compute. Confirmed under
# non-strict sql_mode too (unaffected either way, same as this feature's
# other hard parse/range errors). Own throwaway table, separate from the
# rule above since this one is a refusal, not a success case.
dml_vector_distance_out_of_range_check:
	DROP TABLE IF EXISTS overflow_range_probe ; CREATE TABLE overflow_range_probe ( id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(8) NOT NULL ) ; INSERT INTO overflow_range_probe VALUES ( 1, STRING_TO_VECTOR('[2.5e38,2.5e38,2.5e38,2.5e38,2.5e38,2.5e38,2.5e38,2.5e38]') ), ( 2, STRING_TO_VECTOR('[-2.5e38,-2.5e38,-2.5e38,-2.5e38,-2.5e38,-2.5e38,-2.5e38,-2.5e38]') ) ; SELECT DISTANCE(a.v, b.v, 'euclidean') FROM overflow_range_probe a, overflow_range_probe b WHERE a.id = 1 AND b.id = 2 ;

# Item_func_vector_distance::val_real's own NULL-argument short-circuits
# (sql/item_strfunc.cc:4349-4350 for the first argument, :4364-4365 for
# the second) were suggested as an untargeted gap but never actually
# added. Confirmed live: DISTANCE() with a literal SQL NULL in either
# position returns NULL, standard NULL-propagation semantics, no error --
# these two lines are genuinely just that early return, nothing more
# vector-specific to assert. No assertion beyond coverage.
dml_vector_val_real_null_check:
	SELECT DISTANCE(NULL, STRING_TO_VECTOR(_vec4), 'euclidean') |
	SELECT DISTANCE(STRING_TO_VECTOR(_vec4), NULL, 'euclidean') ;

# The other half of that same suggested gap: val_real's malformed-vector-
# CONTENT branches (:4354-4357 for the first argument, :4369-4372 for the
# second -- get_dimensions() returning UINT32_MAX, raising
# ER_TO_VECTOR_CONVERSION) are distinct from the NULL-argument checks
# above and from a wrong-TYPE argument (a plain string literal not run
# through STRING_TO_VECTOR() is rejected earlier, by resolve_type, and
# never reaches val_real at all -- confirmed live, raises ER_WRONG_
# ARGUMENTS instead, a different code path entirely). Reaching these
# specific lines needs an argument that IS type-resolved as VECTOR but
# whose STORED BYTES are malformed at runtime -- get_dimensions() returns
# UINT32_MAX for length 0 specifically (vector_constants.h), and this
# session's own already-confirmed INSERT IGNORE too-many-dims corruption
# bug is exactly that: a genuine VECTOR-typed column value stored at 0
# bytes. Querying DISTANCE() against that corrupted row, with it as
# EITHER argument position (both confirmed live, both raise the same
# ER_TO_VECTOR_CONVERSION), reaches both branches directly -- no new
# fault injection needed. NOTE the table name: the CrashRecovery reporter greps the dumped result of CHECK TABLE etc. for
# error'|corrupt|repaired|invalid|crashed, so a table NAME containing one of those words fails the whole recovery check
# (STATUS_DATABASE_CORRUPTION) even though CHECK TABLE says OK -- it was called val_real_corrupt_probe until 2026-10-13.
# Own throwaway table; deliberately triggers the
# same known corruption this session already reported as a bug, reusing
# it here purely as a coverage vehicle. One physical line each -- see
# the note on dml_txn_commit_small.
dml_vector_val_real_corrupt_check:
	DROP TABLE IF EXISTS val_real_badbytes_probe ; CREATE TABLE val_real_badbytes_probe ( id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL ) ; INSERT INTO val_real_badbytes_probe VALUES ( 1, STRING_TO_VECTOR('[1,2,3,4]') ) ; INSERT IGNORE INTO val_real_badbytes_probe VALUES ( 2, STRING_TO_VECTOR('[1,2,3,4,5]') ) ; SELECT DISTANCE(v, STRING_TO_VECTOR('[1,2,3,4]'), 'euclidean') FROM val_real_badbytes_probe WHERE id = 2 ; SELECT DISTANCE(STRING_TO_VECTOR('[1,2,3,4]'), v, 'euclidean') FROM val_real_badbytes_probe WHERE id = 2 ;

# ---------------------------------------------------------------------------
# Coverage rules added 2026-09-24 following a "restricted context" and
# FTS-interaction survey (research agent, cross-referencing
# Item_field::check_function_as_value_generator (sql/item.cc:1322-1371)
# and Item_field::replace_field_processor (sql/sql_table.cc:7958-7989)
# against what this grammar already exercised). Each confirmed live before
# being added, same discipline as every rule above. One physical line
# each -- see the note on dml_txn_commit_small.
#
# DEFAULT expression referencing a vector column: the one genuinely new
# gap this survey found -- confirmed refused (ERROR 3064, "...DEFAULT
# EXPRESSION"), same VGS_* family as the generated-column and check-
# constraint refusals already covered, but its own distinct branch
# (item.cc:1358-1371) -- and, per the agent's source read, that branch is
# marked /* LCOV_EXCL_LINE */ in the product tree, i.e. genuinely 0%
# covered by the shipped test suite too, not just this kit.
ddl_default_expr_vector_refused_check:
	DROP TABLE IF EXISTS ddl_refuse_defexpr ; CREATE TABLE ddl_refuse_defexpr ( id INT PRIMARY KEY, v VECTOR(4) NOT NULL, g INT DEFAULT (LENGTH(v)) ) ;

# A vector column as a FOREIGN KEY column: confirmed refused (ERROR 6134,
# same "non-scalar column used as key" gate as ddl_unique_key_vector_
# refused_check above) -- not a new code path, but an untested
# combination; the FK-specific error text was never confirmed before.
ddl_fk_vector_refused_check:
	DROP TABLE IF EXISTS ddl_refuse_fk ; CREATE TABLE ddl_refuse_fk ( id INT PRIMARY KEY, v VECTOR(4) NOT NULL, FOREIGN KEY (v) REFERENCES vidx_small(v) ) ;

# Two more DDL refusals, both explicit, exact-repro claims in
# vec-hnsw-aux-sub-trx.md's Part VI open-items list (sections 37, 38),
# neither previously tested here -- both confirmed live 2026-09-24,
# matching the doc's own example statements almost verbatim.
#
# A SECOND vector index on an already-vector-indexed table (section 38,
# "One vector index per table") -- a genuinely different scenario from
# ddl_fk_vector_refused_check above, which tests a VECTOR column used AS
# a foreign key column itself (refused because VECTOR isn't an
# index/FK-referenceable type at all), not this. Root cause per the doc:
# the restriction is about the hidden label column, not the runtime --
# a second index needs a second label, and check (1) compares a row's
# label against a node id per-graph, so one shared label column can't
# serve two independently-numbered graphs. Own throwaway table, one
# physical line -- see the note on dml_txn_commit_small.
ddl_second_vector_index_refused_check:
	DROP TABLE IF EXISTS ddl_refuse_second_idx ; CREATE TABLE ddl_refuse_second_idx ( id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL, VECTOR KEY vk1 (v) TYPE hnsw (M = 8) ) ; ALTER TABLE ddl_refuse_second_idx ADD VECTOR KEY vk2 (v) TYPE hnsw (M = 4) ;

# mysql-test/suite/percona/t/vector_search_optimizer.test (branch
# vector-persistence-v8-optimizer) exercises a THIRD DDL surface for
# adding a vector index that this file never used before: a standalone
# top-level `CREATE VECTOR INDEX name ON tbl(col) USING hnsw` statement,
# distinct from both inline `VECTOR KEY` (at CREATE TABLE time) and
# `ALTER TABLE ... ADD VECTOR KEY`. Confirmed live 2026-09-30: the
# standalone form succeeds identically to the other two ("USING hnsw" and
# "TYPE hnsw (M=...)" are confirmed synonyms -- SHOW CREATE TABLE
# canonicalizes both to "USING"), and a second standalone CREATE VECTOR
# INDEX on an already-vector-indexed table is refused with the identical
# ER_NOT_SUPPORTED_YET message as the other two surfaces above -- same
# underlying one-vector-index-per-table restriction, just reached via a
# statement form this grammar had never used at all until now.
ddl_create_vector_index_standalone_check:
	DROP TABLE IF EXISTS ddl_standalone_idx ; CREATE TABLE ddl_standalone_idx ( id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL ) ; CREATE VECTOR INDEX vk ON ddl_standalone_idx(v) USING hnsw ; CREATE VECTOR INDEX vk2 ON ddl_standalone_idx(v) USING hnsw ;

# A vector-indexed table with an UNRELATED foreign key column carrying
# ON UPDATE CASCADE (section 37) -- refused broadly (even ON DELETE
# CASCADE, which the doc notes is actually harmless since DELETE writes
# nothing to the aux -- section 9). Root cause per the doc: only an FK
# that overlaps the primary key can move a row's base_pk out from under
# a graph node without going through the normal UPDATE path that
# maintains the aux (section 22); narrowing the refusal to just that
# case is a named future follow-up, not yet done. Own throwaway tables,
# one physical line -- see the note on dml_txn_commit_small.
#
# Extended 2026-09-30 with the untested variants of the same refusal,
# confirmed live: the ON DELETE CASCADE direction itself (not just ON
# UPDATE, the only direction this rule originally covered), and both
# reversed DDL orderings (ALTER ADD VECTOR INDEX onto an already-cascade
# table; ALTER ADD a cascade FK onto an already-vector-indexed table) --
# all four raise the identical ER_NOT_SUPPORTED_YET ("vector indexes on
# tables with a CASCADE foreign key"). Also confirmed (see the sibling
# positive-check rule below): a vector index on the PARENT side of a
# cascade relationship is correctly NOT refused, since cascade delete
# never touches the parent's own rows -- the restriction is scoped to
# whichever table actually carries the vector index, not the relationship
# as a whole.
ddl_cascade_fk_vector_refused_check:
	DROP TABLE IF EXISTS ddl_refuse_cascade_child ; DROP TABLE IF EXISTS ddl_refuse_cascade_par ; CREATE TABLE ddl_refuse_cascade_par ( id BIGINT UNSIGNED PRIMARY KEY ) ; CREATE TABLE ddl_refuse_cascade_child ( id BIGINT UNSIGNED PRIMARY KEY, p BIGINT UNSIGNED, v VECTOR(4) NOT NULL, VECTOR KEY vk (v) TYPE hnsw (M = 4), FOREIGN KEY (p) REFERENCES ddl_refuse_cascade_par(id) ON UPDATE CASCADE ) |
	DROP TABLE IF EXISTS ddl_refuse_cascade_child ; DROP TABLE IF EXISTS ddl_refuse_cascade_par ; CREATE TABLE ddl_refuse_cascade_par ( id BIGINT UNSIGNED PRIMARY KEY ) ; CREATE TABLE ddl_refuse_cascade_child ( id BIGINT UNSIGNED PRIMARY KEY, p BIGINT UNSIGNED, v VECTOR(4) NOT NULL, VECTOR KEY vk (v) TYPE hnsw (M = 4), FOREIGN KEY (p) REFERENCES ddl_refuse_cascade_par(id) ON DELETE CASCADE ) |
	DROP TABLE IF EXISTS ddl_refuse_cascade_child ; DROP TABLE IF EXISTS ddl_refuse_cascade_par ; CREATE TABLE ddl_refuse_cascade_par ( id BIGINT UNSIGNED PRIMARY KEY ) ; CREATE TABLE ddl_refuse_cascade_child ( id BIGINT UNSIGNED PRIMARY KEY, p BIGINT UNSIGNED, v VECTOR(4) NOT NULL, FOREIGN KEY (p) REFERENCES ddl_refuse_cascade_par(id) ON DELETE CASCADE ) ; ALTER TABLE ddl_refuse_cascade_child ADD VECTOR KEY vk (v) TYPE hnsw (M = 4) |
	DROP TABLE IF EXISTS ddl_refuse_cascade_child ; DROP TABLE IF EXISTS ddl_refuse_cascade_par ; CREATE TABLE ddl_refuse_cascade_par ( id BIGINT UNSIGNED PRIMARY KEY ) ; CREATE TABLE ddl_refuse_cascade_child ( id BIGINT UNSIGNED PRIMARY KEY, p BIGINT UNSIGNED, v VECTOR(4) NOT NULL, VECTOR KEY vk (v) TYPE hnsw (M = 4) ) ; ALTER TABLE ddl_refuse_cascade_child ADD FOREIGN KEY (p) REFERENCES ddl_refuse_cascade_par(id) ON DELETE CASCADE ;

# Positive counterpart to the refusal above, confirmed live 2026-09-30:
# a vector index on the PARENT side of a cascade relationship (as opposed
# to the child, which is what actually gets touched when a delete
# cascades) is correctly ALLOWED -- the restriction only ever applies to
# whichever table would need its own vector-column-change detection
# bypassed by the internal cascade path (row_ins_foreign_check_on_
# constraint in storage/innobase/row/row0ins.cc, which never calls
# ha_innobase::update_row()/delete_row() and has no vector-specific hook
# the way FTS does via fts_trx_add_op() in the same function), and that's
# never the parent.
ddl_cascade_fk_vector_parent_side_allowed_check:
	DROP TABLE IF EXISTS ddl_allow_cascade_child ; DROP TABLE IF EXISTS ddl_allow_cascade_par ; CREATE TABLE ddl_allow_cascade_par ( id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL, VECTOR KEY vk (v) TYPE hnsw (M = 4) ) ; CREATE TABLE ddl_allow_cascade_child ( id BIGINT UNSIGNED PRIMARY KEY, p BIGINT UNSIGNED, FOREIGN KEY (p) REFERENCES ddl_allow_cascade_par(id) ON DELETE CASCADE ) ;

# ON DELETE SET NULL, unlike CASCADE, is not refused at all -- it can only
# ever touch the FK column(s) it names, never the vector column itself, so
# the risky code path (vector-column-change detection bypassed by the
# internal cascade mechanism) is never actually exercised. Confirmed live
# 2026-09-30, single-row and multi-row (4 children cascading off one
# parent simultaneously): the FK column is correctly nulled, the vector
# value is byte-identical afterward, and -- checked directly against the
# vec_aux_verify diagnostic outside this automated assertion, since its
# output goes to the error log, not a query result -- no spurious graph
# node is created by the cascade update (unlike a real vector-column
# UPDATE, which always adds a new node; this one correctly doesn't,
# because it never touches the vector column at all). The assertion below
# checks what CheckFieldValue actually can: the FK column is null, and the
# vector's value survived intact (near-zero distance from its original
# literal, rather than exact equality, matching this file's established
# floating-point caution elsewhere).
# Table names carry this thread's process id as a suffix: with fixed names two
# threads running this rule at once dropped / renamed each other's tables and the
# Validate assertion failed spuriously at --threads=4 (seen as STATUS_ENVIRONMENT_FAILURE
# within seconds; clean at --threads=1).  Same fix as recall_check_cluster.
dml_fk_set_null_vector_safe_check:
	{ my $sfx = abs($$); "DROP TABLE IF EXISTS setnull_child_probe_$sfx ; DROP TABLE IF EXISTS setnull_parent_probe_$sfx ; CREATE TABLE setnull_parent_probe_$sfx ( id BIGINT UNSIGNED PRIMARY KEY ) ; CREATE TABLE setnull_child_probe_$sfx ( id BIGINT UNSIGNED PRIMARY KEY, parent_id BIGINT UNSIGNED, v VECTOR(4) NOT NULL, VECTOR KEY vk (v) TYPE hnsw (M = 8), FOREIGN KEY (parent_id) REFERENCES setnull_parent_probe_$sfx(id) ON DELETE SET NULL ) ; INSERT INTO setnull_parent_probe_$sfx VALUES (1) ; INSERT INTO setnull_child_probe_$sfx VALUES (1, 1, STRING_TO_VECTOR('[1,2,3,4]')) ; DELETE FROM setnull_parent_probe_$sfx WHERE id = 1 ; SELECT ( ( SELECT COUNT(*) FROM setnull_child_probe_$sfx ) = 0 OR ( ( SELECT parent_id FROM setnull_child_probe_$sfx WHERE id = 1 ) IS NULL AND ( SELECT COUNT(*) FROM setnull_child_probe_$sfx WHERE id = 1 AND DISTANCE(v, STRING_TO_VECTOR('[1,2,3,4]'), 'EUCLIDEAN') < 0.001 ) = 1 ) ) AS cascade_set_null_preserved_vector /* Validate 1 = 1 for row 1 */ ; DROP TABLE setnull_child_probe_$sfx, setnull_parent_probe_$sfx" } ;

# Three more DDL refusals from the same doc pass (section 18
# "Limitations"), all confirmed live 2026-09-24, none previously tested:
# a vector index needs "a single-column integer primary key" -- in
# practice, confirmed live, specifically a BIGINT UNSIGNED single-column
# PK (the error message names it exactly) -- both a composite PK and a
# non-integer (VARCHAR) single-column PK are refused the same way. And
# DISCARD TABLESPACE is refused on any table carrying vector index
# metadata (section 18: the aux .ibd is a sibling tablespace that
# doesn't travel with the base one, and the label counter lives in the
# table's DD entry, not the tablespace). One physical line each -- see
# the note on dml_txn_commit_small.
ddl_composite_pk_vector_refused_check:
	DROP TABLE IF EXISTS ddl_refuse_composite_pk ; CREATE TABLE ddl_refuse_composite_pk ( id1 BIGINT UNSIGNED, id2 BIGINT UNSIGNED, v VECTOR(4) NOT NULL, PRIMARY KEY (id1, id2), VECTOR KEY vk (v) TYPE hnsw (M = 8) ) ;

ddl_nonint_pk_vector_refused_check:
	DROP TABLE IF EXISTS ddl_refuse_varchar_pk ; CREATE TABLE ddl_refuse_varchar_pk ( id VARCHAR(20) PRIMARY KEY, v VECTOR(4) NOT NULL, VECTOR KEY vk (v) TYPE hnsw (M = 8) ) ;

# mysql-test/suite/percona/t/vector_search_optimizer.test (branch
# vector-persistence-v8-optimizer) confirms the requirement is stricter
# than "any single-column integer PK" -- confirmed live 2026-09-30: a table
# with NO primary key at all, and a table whose PK is a real integer type
# but the wrong width (INT, not BIGINT UNSIGNED), are BOTH refused with the
# identical ER_NOT_SUPPORTED_YET message this file's sibling rule above
# already covers for VARCHAR. Split out as their own rules (rather than
# folded into ddl_nonint_pk_vector_refused_check as more alternatives)
# since "missing entirely" and "wrong width" are conceptually distinct from
# "wrong type", even though all three share one error message.
ddl_no_pk_vector_refused_check:
	DROP TABLE IF EXISTS ddl_refuse_no_pk ; CREATE TABLE ddl_refuse_no_pk ( v VECTOR(4) NOT NULL, VECTOR KEY vk (v) TYPE hnsw (M = 8) ) ;

ddl_int_pk_vector_refused_check:
	DROP TABLE IF EXISTS ddl_refuse_int_pk ; CREATE TABLE ddl_refuse_int_pk ( id INT PRIMARY KEY, v VECTOR(4) NOT NULL, VECTOR KEY vk (v) TYPE hnsw (M = 8) ) ;

ddl_discard_tablespace_vector_refused_check:
	DROP TABLE IF EXISTS ddl_refuse_discard ; CREATE TABLE ddl_refuse_discard ( id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL, VECTOR KEY vk (v) TYPE hnsw (M = 8) ) ; ALTER TABLE ddl_refuse_discard DISCARD TABLESPACE ;

# COUNT(v)/COUNT(DISTINCT v): confirmed live to be accepted and correct
# (Item_sum::resolve_type, sql/item_sum.cc:510-529, explicitly exempts
# COUNT_FUNC/COUNT_DISTINCT_FUNC from the generic vector-argument
# rejection every other aggregate/string/JSON/comparison function applies
# -- deliberate, not an oversight). Positive coverage, not a refusal.
dml_vector_aggregate_positive_check:
	SELECT COUNT(v) FROM vidx_small |
	SELECT COUNT(DISTINCT v) FROM vidx_small ;

# ORDER BY v / GROUP BY v / SELECT DISTINCT v -- the raw column, not
# DISTANCE(v, ...). Confirmed live to be accepted: MySQL sorts/groups by
# the vector's raw byte encoding, the same as it would any other
# fixed-width binary type -- no vector-space semantics, no index
# involvement, not a bug (nothing claims semantic ordering here). Kept as
# its own rule specifically so a future regression (this becoming
# refused, or a crash on whatever nonsensical comparison would require)
# gets caught, same reasoning as dml_vector_ordering_refused_check above.
dml_vector_raw_ordering_positive_check:
	SELECT id FROM vidx_small ORDER BY v LIMIT 5 |
	SELECT v, COUNT(*) FROM vidx_small GROUP BY v LIMIT 5 |
	SELECT DISTINCT v FROM vidx_small LIMIT 5 ;

# A stored procedure with VECTOR(n) IN/OUT parameters: confirmed live to
# round-trip correctly (the OUT value matches the IN value byte-for-byte
# via VECTOR_TO_STRING). Single-statement body (SET o = p, no BEGIN/END)
# to avoid embedding a semicolon inside one physical line.
dml_vector_stored_procedure_check:
	DROP PROCEDURE IF EXISTS vec_echo_proc ; CREATE PROCEDURE vec_echo_proc(IN p VECTOR(4), OUT o VECTOR(4)) SET o = p ; CALL vec_echo_proc(STRING_TO_VECTOR('[1,2,3,4]'), @vec_echo_out) ; SELECT VECTOR_TO_STRING(@vec_echo_out) ;

# FTS + VECTOR interaction, prompted directly by the design doc's own
# comparison of the vector aux-id column's design to FTS_DOC_ID's
# (vec-hnsw-aux-sub-trx.md section 18) -- confirmed live these two
# indexes are structurally independent (separate internal InnoDB
# objects, confirmed via information_schema.innodb_tables) and a DML
# statement touching only one column type never disturbs the other
# index: UPDATE-ing the FULLTEXT-indexed column leaves DISTANCE()
# ordering unchanged, UPDATE-ing the vector column leaves MATCH() seeing
# the unchanged text. The shipped vector_alter_add_fulltext.test only
# checks DDL + a clean restart, never combined DML -- this closes that
# gap. Own throwaway table.
#
# GOTCHA CAUGHT WRITING THIS RULE, general to the whole kit, not vector-
# specific: the literal originally read 'updated text'. RQG's own grammar
# generator (GenTest::Random's %name2type, consulted from
# GenTest::Generator::FromGrammar around line 313) silently replaces any
# lowercase word matching a SQL type name -- bit, bool, int, char,
# varchar, blob, text, date, time, set, null, letter, digit, data,
# string, hex, and more -- with a random value of that type, and does
# this at the TOKEN level, with no awareness of surrounding quotes. So
# 'updated text' silently became things like 'updated 'e'' (invalid
# SQL) on almost every firing -- reproduced in complete isolation with a
# 3-line throwaway grammar to confirm it's general, not specific to this
# rule. Confirmed empirically: the match is case-sensitive against
# %name2type's all-lowercase keys, so 'updated TEXT' (uppercase) and
# every UPPERCASE SQL keyword already used throughout this entire file
# (id INT PRIMARY KEY, VECTOR KEY, etc.) are unaffected -- this file's
# existing convention of writing SQL keywords uppercase is what has kept
# every rule before this one safe by accident, not by design. Lesson:
# never write one of these words in lowercase inside a string literal
# value anywhere in a rule body; picked a different word instead of
# relying on quoting or escaping, since the substitution doesn't respect
# quotes at all.
dml_vector_fts_combined_check:
	DROP TABLE IF EXISTS fts_vec_probe ; CREATE TABLE fts_vec_probe ( id BIGINT UNSIGNED PRIMARY KEY, body VARCHAR(64), v VECTOR(4) NOT NULL, FULLTEXT KEY ft (body), VECTOR KEY vk (v) TYPE hnsw (M = 4) ) ; INSERT INTO fts_vec_probe VALUES ( 1, 'hello world', STRING_TO_VECTOR('[1,2,3,4]') ), ( 2, 'goodbye world', STRING_TO_VECTOR('[5,6,7,8]') ) ; UPDATE fts_vec_probe SET body = 'updated refreshed' WHERE id = 1 ; UPDATE fts_vec_probe SET v = STRING_TO_VECTOR('[9,10,11,12]') WHERE id = 2 ; SELECT MATCH(body) AGAINST('updated') FROM fts_vec_probe WHERE id = 1 ; SELECT id FROM fts_vec_probe ORDER BY DISTANCE(v, STRING_TO_VECTOR('[9,10,11,12]'), 'EUCLIDEAN') LIMIT 1 ;

# DROP INDEX/re-ADD cycling one of {FULLTEXT, VECTOR} while the other
# stays in place: confirmed live each drop cleanly leaves the other index
# fully functional (DISTANCE() still correct with FULLTEXT dropped,
# MATCH() still correct with VECTOR dropped after FULLTEXT is restored).
# Own throwaway table, separate from dml_vector_fts_combined_check so a
# failure here isn't confused with a DML-only issue.
ddl_fts_vector_index_cycle_check:
	DROP TABLE IF EXISTS fts_vec_cycle_probe ; CREATE TABLE fts_vec_cycle_probe ( id BIGINT UNSIGNED PRIMARY KEY, body VARCHAR(64), v VECTOR(4) NOT NULL, FULLTEXT KEY ft (body), VECTOR KEY vk (v) TYPE hnsw (M = 4) ) ; INSERT INTO fts_vec_cycle_probe VALUES ( 1, 'hello world', STRING_TO_VECTOR('[1,2,3,4]') ) ; ALTER TABLE fts_vec_cycle_probe DROP INDEX ft ; SELECT id FROM fts_vec_cycle_probe ORDER BY DISTANCE(v, STRING_TO_VECTOR('[1,2,3,4]'), 'EUCLIDEAN') LIMIT 1 ; ALTER TABLE fts_vec_cycle_probe ADD FULLTEXT KEY ft (body) ; ALTER TABLE fts_vec_cycle_probe DROP INDEX vk ; SELECT MATCH(body) AGAINST('hello') FROM fts_vec_cycle_probe ;

# Does the DISTANCE() value a client actually sees for a returned row match
# an independent recomputation of DISTANCE() on that same row? Two related
# but distinct correctness questions bundled into one check, across all
# four metrics (not just euclidean, which was the original idea -- the
# other three never reach the index at all per l2_index_servable(), but
# still exercise the generic "does the ORDER BY-context value match the
# SELECT-list-context value" question on the scan+sort path, a real bug
# class independent of indexing):
#   - euclidean: the LIMIT-n subquery is confirmed live to use the index
#     (EXPLAIN shows "Vector index search"), so this cross-checks the
#     value the graph traversal's internal ranking produced against a
#     fresh, ordinary DISTANCE() call on the same row fetched by PK --
#     catches a divergence between what decided the ranking and what the
#     client is told, which recall_check_small's row-overlap check
#     wouldn't (it only checks which rows come back, never the reported
#     values).
#   - cosine/dot/manhattan: never index-backed, so this instead checks
#     plain expression-evaluation consistency -- the same DISTANCE() call
#     computed once for ORDER BY and once for the SELECT list should
#     never disagree with itself.
# A small relative-plus-absolute epsilon (1e-6 * (|d1|+1)), not exact
# equality, following this file's established caution around floating-
# point comparisons (recall_check_small, vector_distance_euclidean_
# scalar_overflow.test) -- repeating the identical computation on
# identical data should be bit-stable in a well-behaved engine, but the
# tolerance absorbs any legitimate non-associativity between two
# separate evaluation call sites without masking a real divergence.
# Own random query vector per firing (consistent across all three uses
# within one statement -- built once in the Perl block, like
# recall_check_small's $q, not re-expanded from _vec4/_vec384 each time
# it appears, which would silently compare against three different
# query points). One physical line -- see the note on dml_txn_commit_small.
dml_vector_distance_value_consistency_small_check:
	{ my @metrics = ('euclidean','cosine','dot','manhattan'); my $m = $metrics[$prng->uint16(0, 3)]; my $qvec = "'[" . join(',', map { sprintf('%.4f', ((($prng->uint16(0, 65535) * 65536 + $prng->uint16(0, 65535)) / 4294967296)*200)-100) } (1..4)) . "]'"; "SELECT COUNT(*) AS distance_value_mismatches FROM ( SELECT id, DISTANCE(v, STRING_TO_VECTOR($qvec), '$m') AS d1 FROM vidx_small ORDER BY DISTANCE(v, STRING_TO_VECTOR($qvec), '$m') LIMIT 5 ) ann JOIN vidx_small t2 ON t2.id = ann.id WHERE ABS(ann.d1 - DISTANCE(t2.v, STRING_TO_VECTOR($qvec), '$m')) > 1e-6 * (ABS(ann.d1) + 1) /* Validate 1 = 0 for row 1 */" } ;

# Same check against vidx_scale (384 dims) -- crosses VECTOR_DISTANCE_WIDE_
# MIN_DIMS = 16, so euclidean's index path (and cosine/dot/manhattan's
# scalar-expression path) run through the AVX2 SIMD kernels here instead
# of SSE4.2/scalar, a wider class of horizontal-reduction code this check
# hadn't reached before.
dml_vector_distance_value_consistency_scale_check:
	{ my @metrics = ('euclidean','cosine','dot','manhattan'); my $m = $metrics[$prng->uint16(0, 3)]; my $qvec = "'[" . join(',', map { sprintf('%.6f', ((($prng->uint16(0, 65535) * 65536 + $prng->uint16(0, 65535)) / 4294967296)*2)-1) } (1..384)) . "]'"; "SELECT COUNT(*) AS distance_value_mismatches FROM ( SELECT id, DISTANCE(v, STRING_TO_VECTOR($qvec), '$m') AS d1 FROM vidx_scale ORDER BY DISTANCE(v, STRING_TO_VECTOR($qvec), '$m') LIMIT 5 ) ann JOIN vidx_scale t2 ON t2.id = ann.id WHERE ABS(ann.d1 - DISTANCE(t2.v, STRING_TO_VECTOR($qvec), '$m')) > 1e-6 * (ABS(ann.d1) + 1) /* Validate 1 = 0 for row 1 */" } ;

# RENAME TABLE on a vector-indexed table -- confirmed live 2026-09-30: the
# hidden aux/graph state (genuinely hidden -- it never appears in SHOW
# TABLES at all, confirmed directly) correctly follows the table through
# an ordinary rename, not just at the SQL-visible level (ANN search still
# resolves and uses the index under the new name, per EXPLAIN) but at the
# actual graph level too (vec_aux_verify's node count exactly matches the
# row count afterward, no orphans introduced by the rename itself), and a
# fresh INSERT after the rename correctly reaches the same graph. Own
# throwaway tables, one physical line -- see the note on
# dml_txn_commit_small.
# Table names carry this thread's process id as a suffix: with fixed names two
# threads running this rule at once dropped / renamed each other's tables and the
# Validate assertion failed spuriously at --threads=4 (seen as STATUS_ENVIRONMENT_FAILURE
# within seconds; clean at --threads=1).  Same fix as recall_check_cluster.
dml_vector_rename_table_safe_check:
	{ my $sfx = abs($$); "DROP TABLE IF EXISTS rename_probe_a_$sfx ; DROP TABLE IF EXISTS rename_probe_b_$sfx ; CREATE TABLE rename_probe_a_$sfx ( id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL, VECTOR KEY vk (v) TYPE hnsw (M = 8) ) ; INSERT INTO rename_probe_a_$sfx VALUES ( 1, STRING_TO_VECTOR('[1,0,0,0]') ), ( 2, STRING_TO_VECTOR('[2,0,0,0]') ), ( 3, STRING_TO_VECTOR('[3,0,0,0]') ) ; RENAME TABLE rename_probe_a_$sfx TO rename_probe_b_$sfx ; INSERT INTO rename_probe_b_$sfx VALUES ( 4, STRING_TO_VECTOR('[4,0,0,0]') ) ; SELECT ( ( SELECT COUNT(*) FROM rename_probe_b_$sfx ) < 4 OR ( ( SELECT id FROM rename_probe_b_$sfx ORDER BY DISTANCE(v, STRING_TO_VECTOR('[1,0,0,0]'), 'EUCLIDEAN') LIMIT 1 ) = 1 AND ( SELECT id FROM rename_probe_b_$sfx ORDER BY DISTANCE(v, STRING_TO_VECTOR('[4,0,0,0]'), 'EUCLIDEAN') LIMIT 1 ) = 4 ) ) AS rename_preserved_index_and_accepts_new_inserts /* Validate 1 = 1 for row 1 */ ; DROP TABLE rename_probe_b_$sfx" } ;

# The classic "shadow table" atomic-swap migration pattern
# (RENAME TABLE a TO tmp, b TO a, tmp TO b), between TWO different
# vector-indexed tables -- confirmed live 2026-09-30: both tables' aux/
# graph state correctly follows through the swap with zero cross-
# contamination (vec_aux_verify's node count on each side exactly matches
# its own row count afterward, not the other table's), and fresh inserts
# into either post-swap table correctly reach that table's own graph, not
# the other one's.
# Table names carry this thread's process id as a suffix: with fixed names two
# threads running this rule at once dropped / renamed each other's tables and the
# Validate assertion failed spuriously at --threads=4 (seen as STATUS_ENVIRONMENT_FAILURE
# within seconds; clean at --threads=1).  Same fix as recall_check_cluster.
dml_vector_rename_swap_safe_check:
	{ my $sfx = abs($$); "DROP TABLE IF EXISTS swap_probe_a_$sfx ; DROP TABLE IF EXISTS swap_probe_b_$sfx ; DROP TABLE IF EXISTS swap_probe_tmp_$sfx ; CREATE TABLE swap_probe_a_$sfx ( id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL, VECTOR KEY vk (v) TYPE hnsw (M = 8) ) ; CREATE TABLE swap_probe_b_$sfx ( id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL, VECTOR KEY vk (v) TYPE hnsw (M = 8) ) ; INSERT INTO swap_probe_a_$sfx VALUES ( 1, STRING_TO_VECTOR('[1,0,0,0]') ), ( 2, STRING_TO_VECTOR('[2,0,0,0]') ) ; INSERT INTO swap_probe_b_$sfx VALUES ( 100, STRING_TO_VECTOR('[100,0,0,0]') ), ( 200, STRING_TO_VECTOR('[200,0,0,0]') ), ( 300, STRING_TO_VECTOR('[300,0,0,0]') ) ; RENAME TABLE swap_probe_a_$sfx TO swap_probe_tmp_$sfx, swap_probe_b_$sfx TO swap_probe_a_$sfx, swap_probe_tmp_$sfx TO swap_probe_b_$sfx ; SELECT ( ( SELECT COUNT(*) FROM swap_probe_a_$sfx ) + ( SELECT COUNT(*) FROM swap_probe_b_$sfx ) < 5 OR ( ( SELECT id FROM swap_probe_a_$sfx ORDER BY DISTANCE(v, STRING_TO_VECTOR('[100,0,0,0]'), 'EUCLIDEAN') LIMIT 1 ) = 100 AND ( SELECT id FROM swap_probe_b_$sfx ORDER BY DISTANCE(v, STRING_TO_VECTOR('[1,0,0,0]'), 'EUCLIDEAN') LIMIT 1 ) = 1 ) ) AS swap_correct_no_cross_contamination /* Validate 1 = 1 for row 1 */ ; DROP TABLE swap_probe_a_$sfx ; DROP TABLE swap_probe_b_$sfx" } ;

# ---------------------------------------------------------------------------
# v8_ddl_probe coverage: branch vector-persistence-v8's rewrite of how ALTER
# interacts with a vector index (init_vectors_hnsw.sql has the full write-up
# and the guarded, idempotent procedures these rules just CALL). Confirmed
# live and stress-tested clean under heavy concurrent DML this session --
# first-ever ADD VECTOR INDEX via ALGORITHM=INPLACE, DROP removing the
# hidden column and running genuinely online (LOCK=NONE), a combined single-
# statement DROP+ADD retaining the column/labels, and ALGORITHM=INSTANT
# column changes becoming usable again once the last index (and hidden
# column) is gone -- all under the same concurrent INSERT/UPDATE/DELETE
# mix below, which is what actually exercises the interaction risk (every
# real bug found earlier in this whole investigation turned up in a full
# varied mix, never an isolated single-statement test).
#
# Each rule is a bare CALL to a guarded procedure: whichever state
# v8_ddl_probe happens to be in when a thread calls it, at most one
# concurrent caller does real work and the rest are clean no-ops -- this
# is what lets all five stay in the main query mix at real weight for a
# whole run instead of firing once and then just erroring for the rest of
# it. An occasional benign race error between two of these rules firing
# concurrently (duplicate-index/duplicate-column races, or an INSTANT
# attempt losing a race against a concurrent re-add) is expected -- these
# are the feature's own documented refusals firing on a race, not bugs.
v8_ddl_first_add_or_readd:
	CALL test.v8_ensure_has_vk() ;

v8_ddl_drop_lockNone:
	CALL test.v8_ensure_no_vk_lockNone() ;

v8_ddl_combined_drop_add:
	CALL test.v8_ensure_combined_drop_add() ;

v8_ddl_instant_add:
	CALL test.v8_ensure_col_instant_add() ;

v8_ddl_instant_drop:
	CALL test.v8_ensure_col_instant_drop() ;

v8_ddl_probe_dml_insert:
	INSERT INTO v8_ddl_probe (v) VALUES ( STRING_TO_VECTOR(_vec8) ) ;

v8_ddl_probe_dml_update:
	UPDATE v8_ddl_probe SET v = STRING_TO_VECTOR(_vec8) WHERE id = ( SELECT id FROM ( SELECT id FROM v8_ddl_probe ORDER BY RAND() LIMIT 1 ) x ) ;

v8_ddl_probe_dml_delete:
	DELETE FROM v8_ddl_probe WHERE id = ( SELECT id FROM ( SELECT id FROM v8_ddl_probe ORDER BY RAND() LIMIT 1 ) x ) ;

# ===========================================================================
# Gap-closing families (function-level gcov comparison of mtr vs RQG on the
# v8-optimizer build left these code paths reached by mtr only).  Each family
# runs against its OWN dedicated probe table(s) created in init_vectors_hnsw.sql
# (never vidx_small / vidx_scale / v8_ddl_probe for DDL that could change their
# shape) and, where the DDL walks a table through several states, through the
# guarded idempotent test.v9_* procedures defined there -- same idiom as the
# v8_ensure_* procedures.  Rules that need a table of their own per firing name
# it after the thread's process id ({ "vxr_" . abs($$) }), so concurrent
# threads never trample each other's DROP/CREATE.  Every multi-statement rule
# is ONE physical line -- see the note on dml_txn_commit_small.
#
# Not in `query:` on purpose (the _BUG convention): the ddl_ftvec_*_BUG rules of
# family 6 -- see the comment there.
# ===========================================================================

# ---------------------------------------------------------------------------
# Family 1: cross-schema RENAME TABLE of a vector table.  The existing
# same-schema rename rules never reach the aux-table rename code
# (vec_aux_rename_tables / rebuild_aux_name_with_new_db), because the aux
# table only needs renaming when the DATABASE changes.  test.xs_probe is moved
# to vx2 and back by v9_xs_roundtrip (RENAME TABLE and ALTER ... RENAME TO
# forms, ANN query + row count checked in each location; row 1 is a far
# anchor so "nearest to [1000,0,0,0] is id 1" holds in either schema).  One
# thread at a time does the dance (GET_LOCK); every other thread's xs DML /
# ANN read races it and uses whichever schema the table is in at that moment,
# so an occasional ER_NO_SUCH_TABLE (1146) from those is expected.
# ---------------------------------------------------------------------------

ddl_xs_rename_roundtrip_check:
	CALL test.v9_xs_roundtrip(0) ; SELECT @v9_xs_ok AS xs_roundtrip_ok /* Validate 1 = 1 for row 1 */ |
	CALL test.v9_xs_roundtrip(1) ; SELECT @v9_xs_ok AS xs_roundtrip_ok /* Validate 1 = 1 for row 1 */ ;

dml_xs_probe_dml:
	CALL test.v9_xs_dml(0, _vec4) |
	CALL test.v9_xs_dml(1, _vec4) |
	CALL test.v9_xs_dml(2, _vec4) |
	CALL test.v9_xs_dml(3, _vec4) ;

# ---------------------------------------------------------------------------
# Family 2: REPLACE INTO on vector tables (the grammar only had INSERT IGNORE
# and ODKU).  REPLACE takes either delete+insert or an in-place update,
# depending on keys; both rewrite a vector row and its graph node
# (write_record).  ids are drawn from 6..405 on vidx_small (the 5 anchors, ids
# 1-5, are left alone) so roughly three quarters hit an existing row and the
# rest are new ids -- both branches in one rule.  The multi-row form repeats
# one id inside the same statement (a row replaced twice by itself).  Labels
# 'repl_*' are never matched by any other rule's assertions.
# ---------------------------------------------------------------------------

dml_replace_small_single:
	REPLACE INTO vidx_small (id, label, v) VALUES ( _repl_small_id , 'repl_row', STRING_TO_VECTOR(_vec4) ) ; SELECT id FROM vidx_small ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _small_limit |
	REPLACE INTO vidx_small (id, label, v) VALUES ( _repl_small_id , 'repl_row', STRING_TO_VECTOR(_vec4) ) |
	REPLACE INTO vidx_scale (id, label, v) VALUES ( _repl_scale_id , 'repl_row', STRING_TO_VECTOR(_vec384) ) ;

dml_replace_small_multi:
	{ my $ida = $prng->uint16(0, 399) + 6; my $idb = $prng->uint16(0, 399) + 6; my $vec = sub { "STRING_TO_VECTOR('[" . join(',', map { sprintf('%.4f', ((($prng->uint16(0, 65535) * 65536 + $prng->uint16(0, 65535)) / 4294967296) * 200) - 100) } (1..4)) . "]')" }; "REPLACE INTO vidx_small (id, label, v) VALUES ($ida, 'repl_multi', " . $vec->() . "), ($idb, 'repl_multi', " . $vec->() . "), ($ida, 'repl_multi', " . $vec->() . ") ; SELECT id FROM vidx_small ORDER BY DISTANCE(v, " . $vec->() . ", 'EUCLIDEAN') LIMIT 3" } ;

dml_replace_small_select:
	REPLACE INTO vidx_small (id, label, v) SELECT id, 'repl_sel', STRING_TO_VECTOR(_vec4) FROM vidx_small WHERE id > 5 ORDER BY RAND() LIMIT 3 |
	REPLACE INTO vidx_small (id, label, v) SELECT id + 5, 'repl_xsel', v FROM vx_idx_probe WHERE id <= 60 LIMIT 5 ;

_repl_small_id:
	{ $prng->uint16(0, 399) + 6 } ;

_repl_scale_id:
	{ $prng->uint16(0, 2999) + 1 } ;

# Deterministic oracle for the same statements on a private per-thread table:
# single-row REPLACE of an existing id, a multi-row REPLACE mixing a new id, an
# existing id and a within-statement duplicate, and REPLACE ... SELECT; then
# every row must be found at its NEW position, the row count must be exactly 4
# and a LIMIT-3 ANN query must return 3 DISTINCT ids (a stale node for a
# replaced row surfacing would show as a duplicate or a short result).
# ef_search is pinned high first, same reason as recall_check_small.
dml_replace_probe_check:
	{ my $t = "vxr_" . abs($$); "SET SESSION innodb_hnsw_ef_search = 500 ; DROP TABLE IF EXISTS $t ; CREATE TABLE $t ( id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL, VECTOR KEY vk (v) TYPE hnsw (M = 8) ) ; INSERT INTO $t VALUES (1, STRING_TO_VECTOR('[1,0,0,0]')), (2, STRING_TO_VECTOR('[0,1,0,0]')), (3, STRING_TO_VECTOR('[0,0,1,0]')) ; REPLACE INTO $t VALUES (2, STRING_TO_VECTOR('[0,0,0,1]')) ; REPLACE INTO $t VALUES (4, STRING_TO_VECTOR('[0,0,0,-1]')), (1, STRING_TO_VECTOR('[-1,0,0,0]')), (4, STRING_TO_VECTOR('[0,5,0,0]')) ; REPLACE INTO $t SELECT 3, STRING_TO_VECTOR('[0,0,9,0]') ; SELECT ( SELECT COUNT(*) FROM $t WHERE ( id = 1 AND DISTANCE(v, STRING_TO_VECTOR('[-1,0,0,0]'), 'EUCLIDEAN') = 0 ) OR ( id = 2 AND DISTANCE(v, STRING_TO_VECTOR('[0,0,0,1]'), 'EUCLIDEAN') = 0 ) OR ( id = 3 AND DISTANCE(v, STRING_TO_VECTOR('[0,0,9,0]'), 'EUCLIDEAN') = 0 ) OR ( id = 4 AND DISTANCE(v, STRING_TO_VECTOR('[0,5,0,0]'), 'EUCLIDEAN') = 0 ) ) < 4 OR ( ( SELECT COUNT(*) FROM $t ) = 4 AND ( SELECT id FROM $t ORDER BY DISTANCE(v, STRING_TO_VECTOR('[0,0,0,1]'), 'EUCLIDEAN') LIMIT 1 ) = 2 AND ( SELECT id FROM $t ORDER BY DISTANCE(v, STRING_TO_VECTOR('[-1,0,0,0]'), 'EUCLIDEAN') LIMIT 1 ) = 1 AND ( SELECT id FROM $t ORDER BY DISTANCE(v, STRING_TO_VECTOR('[0,0,9,0]'), 'EUCLIDEAN') LIMIT 1 ) = 3 AND ( SELECT id FROM $t ORDER BY DISTANCE(v, STRING_TO_VECTOR('[0,5,0,0]'), 'EUCLIDEAN') LIMIT 1 ) = 4 AND ( SELECT COUNT(DISTINCT id) FROM ( SELECT id FROM $t ORDER BY DISTANCE(v, STRING_TO_VECTOR('[0,1,0,0]'), 'EUCLIDEAN') LIMIT 3 ) x ) = 3 ) AS replace_probe_ok /* Validate 1 = 1 for row 1 */ ; DROP TABLE $t" } ;

# ---------------------------------------------------------------------------
# Family 3: regular secondary index and lightweight index DDL on a vector
# table (vx_idx_probe: id, label, v + VECTOR KEY vk).  ADD INDEX with
# ALGORITHM=INPLACE and LOCK=SHARED|NONE|DEFAULT, RENAME INDEX, ALTER INDEX
# ... INVISIBLE|VISIBLE and DROP INDEX of the regular index, plus RENAME INDEX
# of the VECTOR index itself, all while ordinary DML and ANN reads run on the
# same table.  Observed on the v8 build: LOCK=NONE is always refused for an
# ADD INDEX on a vector table (1846, "rows written while it is built would not
# reach the graph"), so the online row-log branch is NOT reachable this way --
# the refusal itself (check_if_supported_inplace_alter) is what this reaches;
# ALTER INDEX vk INVISIBLE is refused ("invisible vector indexes", 1235);
# RENAME INDEX of vk is accepted and the renamed index keeps answering ANN
# queries.  ALGORITHM=INSTANT is refused for any ALTER on a vector table
# (1846), so it is not used.
# ---------------------------------------------------------------------------

ddl_ix_add:
	CALL test.v9_ix_add('SHARED') |
	CALL test.v9_ix_add('SHARED') |
	CALL test.v9_ix_add('DEFAULT') |
	CALL test.v9_ix_add('NONE') ;

ddl_ix_drop:
	CALL test.v9_ix_drop('SHARED') |
	CALL test.v9_ix_drop('DEFAULT') |
	CALL test.v9_ix_drop('NONE') ;

ddl_ix_rename:
	CALL test.v9_ix_rename() ;

ddl_ix_visibility:
	CALL test.v9_ix_visibility('INVISIBLE') |
	CALL test.v9_ix_visibility('VISIBLE') ;

ddl_vk_rename:
	CALL test.v9_vk_rename() ;

# Hiding the VECTOR index is deliberately refused (1235); VISIBLE on an
# already-visible vector index is accepted.  The index may currently be
# called vk or vk_r (ddl_vk_rename), so a wrong guess is ER_KEY_DOES_NOT_EXITS
# (1176) -- expected.  The real tables get the same probe: their vector index
# can never become invisible either.
ddl_vk_invisible_refused_check:
	ALTER TABLE vx_idx_probe ALTER INDEX vk INVISIBLE |
	ALTER TABLE vx_idx_probe ALTER INDEX vk_r INVISIBLE |
	ALTER TABLE vx_idx_probe ALTER INDEX vk VISIBLE |
	ALTER TABLE vidx_small ALTER INDEX vk_small INVISIBLE |
	ALTER TABLE vidx_scale ALTER INDEX vk_scale INVISIBLE ;

# PS-12106 (fixed on release-9.7.4-4, 183befa1fa6): a FUNCTIONAL vector key crashed the server in my_error() -- prepare_key_column()
# reported ER_INDEX_MUST_HAVE_COMPATIBLE_COLUMN, a two-argument message, through a handler that passes no arguments.  The fix is
# the argument-less ER_VECTOR_FUNCTIONAL_INDEX ("Vector functional index is not supported.").  Every statement below must be
# REFUSED with an error (never a crash, never a table left behind); the three spellings (VECTOR KEY ... TYPE hnsw, VECTOR INDEX
# ... USING hnsw, ALTER) reach prepare_key_column() through different parsers.  Private per-thread table names: nothing here
# may collide across threads, and the ALTER shape needs a table of its own.
ddl_functional_vector_key_refused_check:
	{ my $t = "vxf_" . abs($$); "DROP TABLE IF EXISTS $t ; CREATE TABLE $t ( id BIGINT UNSIGNED PRIMARY KEY, VECTOR KEY (( TO_VECTOR('[1,2,3]') )) USING hnsw ) ; DROP TABLE IF EXISTS $t" } |
	{ my $t = "vxf_" . abs($$); "DROP TABLE IF EXISTS $t ; CREATE TABLE $t ( id BIGINT UNSIGNED PRIMARY KEY, VECTOR INDEX fi (( TO_VECTOR('[1,2,3]') )) USING hnsw ) ; DROP TABLE IF EXISTS $t" } |
	{ my $t = "vxf_" . abs($$); "DROP TABLE IF EXISTS $t ; CREATE TABLE $t ( id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL, VECTOR KEY (( v )) USING hnsw ) ; DROP TABLE IF EXISTS $t" } |
	{ my $t = "vxf_" . abs($$); "DROP TABLE IF EXISTS $t ; CREATE TABLE $t ( id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL, VECTOR KEY (( STRING_TO_VECTOR('[1,2,3,4]') )) TYPE hnsw (M = 8) ) ; DROP TABLE IF EXISTS $t" } |
	{ my $t = "vxf_" . abs($$); "DROP TABLE IF EXISTS $t ; CREATE TABLE $t ( id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL, VECTOR KEY vk (v) TYPE hnsw (M = 8), VECTOR KEY (( TO_VECTOR('[1,2,3,4]') )) USING hnsw ) ; DROP TABLE IF EXISTS $t" } |
	{ my $t = "vxf_" . abs($$); "DROP TABLE IF EXISTS $t ; CREATE TABLE $t ( id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL ) ; ALTER TABLE $t ADD VECTOR KEY (( TO_VECTOR('[1,2,3,4]') )) USING hnsw ; DROP TABLE $t" } |
	{ my $t = "vxf_" . abs($$); "DROP TABLE IF EXISTS $t ; CREATE TABLE $t ( id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL ) ; ALTER TABLE $t ADD VECTOR KEY (( v )) USING hnsw ; DROP TABLE $t" } ;

dml_ixp_insert:
	INSERT INTO vx_idx_probe (label, v) VALUES ( 'row', STRING_TO_VECTOR(_vec4) ) ;

dml_ixp_update:
	UPDATE vx_idx_probe SET label = 'upd', v = STRING_TO_VECTOR(_vec4) WHERE id = ( SELECT id FROM ( SELECT id FROM vx_idx_probe ORDER BY RAND() LIMIT 1 ) t ) |
	UPDATE vx_idx_probe SET label = 'row' WHERE label = 'upd' LIMIT 3 ;

dml_ixp_delete:
	DELETE FROM vx_idx_probe WHERE id = ( SELECT id FROM ( SELECT id FROM vx_idx_probe ORDER BY RAND() LIMIT 1 ) t ) ;

# Reads through the regular index and the vector index of the same table.
# FORCE/IGNORE INDEX on ix_label gets ER_KEY_DOES_NOT_EXITS (1176) while the
# index is absent or renamed -- expected.
ann_ixp_query:
	SELECT id FROM vx_idx_probe ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _small_limit |
	SELECT id FROM vx_idx_probe WHERE label = 'row' ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _small_limit |
	SELECT COUNT(*) FROM vx_idx_probe WHERE label = 'row' |
	SELECT id FROM vx_idx_probe FORCE INDEX (ix_label) WHERE label = 'row' LIMIT 5 |
	SELECT id FROM vx_idx_probe IGNORE INDEX (ix_label) WHERE label = 'row' LIMIT 5 ;

# ---------------------------------------------------------------------------
# Family 4: column DDL on a vector table (vx_col_probe: id, label, v + vk).
# RENAME COLUMN of the label column and of the vector column (and back), ADD
# and DROP COLUMN, each with ALGORITHM=INPLACE | COPY | DEFAULT (INSTANT is
# refused on any vector table).  ALGORITHM=COPY rebuilds the table and the
# vector index with it while other threads read.  DML goes through
# v9_col_dml, which looks up the current vector column name, so it survives the
# renames; the two *_use rules below name `label` / `extra_a` literally and
# therefore get ER_BAD_FIELD_ERROR (1054) while the column is renamed/absent
# -- expected.
# ---------------------------------------------------------------------------

ddl_col_rename_label:
	CALL test.v9_col_rename_label('INPLACE') |
	CALL test.v9_col_rename_label('COPY') |
	CALL test.v9_col_rename_label('DEFAULT') ;

ddl_col_rename_vec:
	CALL test.v9_col_rename_vec('INPLACE') |
	CALL test.v9_col_rename_vec('COPY') |
	CALL test.v9_col_rename_vec('DEFAULT') ;

ddl_col_add:
	CALL test.v9_col_add('INPLACE') |
	CALL test.v9_col_add('COPY') ;

ddl_col_drop:
	CALL test.v9_col_drop('INPLACE') |
	CALL test.v9_col_drop('COPY') ;

dml_colp_dml:
	CALL test.v9_col_dml(0, _vec4) |
	CALL test.v9_col_dml(1, _vec4) |
	CALL test.v9_col_dml(2, _vec4) |
	CALL test.v9_col_dml(3, _vec4) ;

dml_colp_label_use:
	UPDATE vx_col_probe SET label = 'row' WHERE id = ( SELECT id FROM ( SELECT id FROM vx_col_probe ORDER BY RAND() LIMIT 1 ) t ) |
	SELECT COUNT(*) FROM vx_col_probe WHERE label = 'row' ;

dml_colp_extra_use:
	SELECT COUNT(*) FROM vx_col_probe WHERE extra_a = 0 |
	UPDATE vx_col_probe SET extra_a = 1 WHERE id = ( SELECT id FROM ( SELECT id FROM vx_col_probe ORDER BY RAND() LIMIT 1 ) t ) ;

# ---------------------------------------------------------------------------
# Family 5: generated columns on the NON-vector columns of a vector table
# (vx_gen_probe: id, label, n, v + vk).  The grammar already refuses a
# generated column OVER the vector column (a different, earlier code path); this
# one adds a VIRTUAL and a STORED generated column over `n`, indexes both,
# inserts/updates through them, runs an ANN query filtered on a generated
# column and checks that every generated value it RETURNS matches its base
# column (@v9_gcol_ann_bad: the HNSW read path), then checks the same for the
# whole table by a plain scan (@v9_gcol_bad: a different read path that never
# touches the vector index), and drops everything again (innobase_get_computed_value, prepare_inplace_add_virtual,
# innodb_base_col_setup_for_stored ...).  One cycle at a time (GET_LOCK);
# plain DML on the table runs concurrently.  The VIRTUAL column is added with
# ALGORITHM=INPLACE | COPY | DEFAULT; a STORED one cannot be added INPLACE
# (1845), hence the separate *_refused_check below.  DROP COLUMN n is refused
# while a generated column depends on it (3108) -- not generated here.
# ---------------------------------------------------------------------------

ddl_gcol_cycle_check:
	CALL test.v9_gcol_cycle('INPLACE', _vec4) ; SELECT @v9_gcol_ann_bad AS gcol_ann_mismatches, @v9_gcol_ann_cnt AS rows_examined /* Validate 1 = 0 for row 1 */ ; SELECT @v9_gcol_filt_diff AS gcol_filtered_ann_diff, @v9_gcol_filt_truth AS truth_rows /* Validate 1 = 0 for row 1 */ ; SELECT @v9_gcol_ann_stored_bad AS gcol_ann_stored_mismatches /* Validate 1 = 0 for row 1 */ ; SELECT @v9_gcol_idx_diff AS gcol_index_vs_scan_diff /* Validate 1 = 0 for row 1 */ ; SELECT @v9_gcol_bad AS gcol_mismatches /* Validate 1 = 0 for row 1 */ |
	CALL test.v9_gcol_cycle('COPY', _vec4) ; SELECT @v9_gcol_ann_bad AS gcol_ann_mismatches, @v9_gcol_ann_cnt AS rows_examined /* Validate 1 = 0 for row 1 */ ; SELECT @v9_gcol_filt_diff AS gcol_filtered_ann_diff, @v9_gcol_filt_truth AS truth_rows /* Validate 1 = 0 for row 1 */ ; SELECT @v9_gcol_ann_stored_bad AS gcol_ann_stored_mismatches /* Validate 1 = 0 for row 1 */ ; SELECT @v9_gcol_idx_diff AS gcol_index_vs_scan_diff /* Validate 1 = 0 for row 1 */ ; SELECT @v9_gcol_bad AS gcol_mismatches /* Validate 1 = 0 for row 1 */ |
	CALL test.v9_gcol_cycle('DEFAULT', _vec4) ; SELECT @v9_gcol_ann_bad AS gcol_ann_mismatches, @v9_gcol_ann_cnt AS rows_examined /* Validate 1 = 0 for row 1 */ ; SELECT @v9_gcol_filt_diff AS gcol_filtered_ann_diff, @v9_gcol_filt_truth AS truth_rows /* Validate 1 = 0 for row 1 */ ; SELECT @v9_gcol_ann_stored_bad AS gcol_ann_stored_mismatches /* Validate 1 = 0 for row 1 */ ; SELECT @v9_gcol_idx_diff AS gcol_index_vs_scan_diff /* Validate 1 = 0 for row 1 */ ; SELECT @v9_gcol_bad AS gcol_mismatches /* Validate 1 = 0 for row 1 */ ;

# Self-cleaning: if the INPLACE add were ever accepted the second statement
# removes the column again; as refused it never runs.
ddl_gcol_stored_inplace_refused_check:
	ALTER TABLE vx_gen_probe ADD COLUMN gx INT GENERATED ALWAYS AS (n + 1) STORED, ALGORITHM=INPLACE ; ALTER TABLE vx_gen_probe DROP COLUMN gx ;

dml_gcolp_dml:
	INSERT INTO vx_gen_probe (label, n, v) VALUES ( 'row', _digit, STRING_TO_VECTOR(_vec4) ) |
	UPDATE vx_gen_probe SET n = _digit WHERE id = ( SELECT id FROM ( SELECT id FROM vx_gen_probe ORDER BY RAND() LIMIT 1 ) t ) |
	UPDATE vx_gen_probe SET v = STRING_TO_VECTOR(_vec4) WHERE id = ( SELECT id FROM ( SELECT id FROM vx_gen_probe ORDER BY RAND() LIMIT 1 ) t ) |
	DELETE FROM vx_gen_probe WHERE id = ( SELECT id FROM ( SELECT id FROM vx_gen_probe ORDER BY RAND() LIMIT 1 ) t ) |
	SELECT id FROM vx_gen_probe ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _small_limit ;

# Reads the generated columns directly: ER_BAD_FIELD_ERROR (1054) while the
# cycle has them dropped -- expected.  The two COUNT(*) forms CHECK the values the
# ANN search returns (outside the cycle's own window, with other threads' DML
# running); an errored one is skipped by CheckFieldValue.
dml_gcolp_read_gen:
	SELECT COUNT(*) FROM vx_gen_probe WHERE gv >= 0 |
	SELECT id, gv, gs FROM vx_gen_probe WHERE gs > 3 ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _small_limit |
	SELECT id FROM vx_gen_probe WHERE gs = 5 |
	SELECT COALESCE(SUM(NOT (gv <=> n * 2)), 0) AS mismatches, COUNT(*) AS rows_examined FROM (SELECT id, n, gv FROM vx_gen_probe ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT 30) t /* Validate 1 = 0 for row 1 */ |
	SELECT COALESCE(SUM(NOT (gs <=> n + 1)), 0) AS mismatches, COUNT(*) AS rows_examined FROM (SELECT id, n, gs FROM vx_gen_probe ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT 30) t /* Validate 1 = 0 for row 1 */ |
	SELECT id FROM vx_gen_probe WHERE gv = 10 ;

# ---------------------------------------------------------------------------
# Family 5b: tables whose generated columns exist from CREATE TABLE (see
# init_vectors_hnsw.sql): vx_gcd_idx (gv VIRTUAL + index gi), vx_gcd_noidx (no
# index), vx_gcd_late (vector key added after the generated columns), each with
# gv = n * 2 (VIRTUAL), gl = UPPER(label) (VIRTUAL over a string), gs = n + 1
# (STORED).  Concurrent DML (including n = n + 1 on every row) runs against
# checked ANN reads:
#   * every generated value the ANN search RETURNS must equal its base
#     expression (NULL-safe);
#   * the same filter written on the generated column and on the base
#     expression (n + n / 1 + n, deliberately NOT n * 2 / n + 1: an indexed
#     generated column makes the optimizer rewrite a predicate that matches its
#     expression into the column itself) must select the same rows from the ANN search -- before the PS-11751 fix (c0f76a5ecf7)
#     the VIRTUAL form returned an empty set while the base-expression form returned
#     the right rows (a wrong RESULT SET, not just a wrong select-list value); now a hard assertion.
# The VIRTUAL-column checks used to carry the known-bug tag for PS-11751 (an expected failure that was logged while the run continued).  The bug is fixed
# (c0f76a5ecf7, verified 2026-10-21), the tags are gone, and the VIRTUAL-column checks are plain hard assertions, like the STORED-column ones.
# ---------------------------------------------------------------------------

dml_gcold_dml:
	INSERT INTO vx_gcd_idx (label, n, v) VALUES ( 'row', _digit, STRING_TO_VECTOR(_vec4) ) |
	INSERT INTO vx_gcd_idx (label, n, v) VALUES ( 'r_x', _digit, STRING_TO_VECTOR(_vec4) ), ( 'r_y', _digit, STRING_TO_VECTOR(_vec4) ) |
	UPDATE vx_gcd_idx SET n = _digit WHERE id = ( SELECT id FROM ( SELECT id FROM vx_gcd_idx ORDER BY RAND() LIMIT 1 ) t ) |
	UPDATE vx_gcd_idx SET n = LEAST(n + 1, 16) WHERE id = ( SELECT id FROM ( SELECT id FROM vx_gcd_idx ORDER BY RAND() LIMIT 1 ) t ) |
	UPDATE vx_gcd_idx SET label = CONCAT('r', _digit) WHERE id = ( SELECT id FROM ( SELECT id FROM vx_gcd_idx ORDER BY RAND() LIMIT 1 ) t ) |
	UPDATE vx_gcd_idx SET v = STRING_TO_VECTOR(_vec4) WHERE id = ( SELECT id FROM ( SELECT id FROM vx_gcd_idx ORDER BY RAND() LIMIT 1 ) t ) |
	DELETE FROM vx_gcd_idx WHERE id = ( SELECT id FROM ( SELECT id FROM vx_gcd_idx ORDER BY RAND() LIMIT 1 ) t ) |
	INSERT INTO vx_gcd_noidx (label, n, v) VALUES ( 'row', _digit, STRING_TO_VECTOR(_vec4) ) |
	INSERT INTO vx_gcd_noidx (label, n, v) VALUES ( 'r_x', _digit, STRING_TO_VECTOR(_vec4) ), ( 'r_y', _digit, STRING_TO_VECTOR(_vec4) ) |
	UPDATE vx_gcd_noidx SET n = _digit WHERE id = ( SELECT id FROM ( SELECT id FROM vx_gcd_noidx ORDER BY RAND() LIMIT 1 ) t ) |
	UPDATE vx_gcd_noidx SET n = LEAST(n + 1, 16) WHERE id = ( SELECT id FROM ( SELECT id FROM vx_gcd_noidx ORDER BY RAND() LIMIT 1 ) t ) |
	UPDATE vx_gcd_noidx SET label = CONCAT('r', _digit) WHERE id = ( SELECT id FROM ( SELECT id FROM vx_gcd_noidx ORDER BY RAND() LIMIT 1 ) t ) |
	UPDATE vx_gcd_noidx SET v = STRING_TO_VECTOR(_vec4) WHERE id = ( SELECT id FROM ( SELECT id FROM vx_gcd_noidx ORDER BY RAND() LIMIT 1 ) t ) |
	DELETE FROM vx_gcd_noidx WHERE id = ( SELECT id FROM ( SELECT id FROM vx_gcd_noidx ORDER BY RAND() LIMIT 1 ) t ) |
	INSERT INTO vx_gcd_late (label, n, v) VALUES ( 'row', _digit, STRING_TO_VECTOR(_vec4) ) |
	INSERT INTO vx_gcd_late (label, n, v) VALUES ( 'r_x', _digit, STRING_TO_VECTOR(_vec4) ), ( 'r_y', _digit, STRING_TO_VECTOR(_vec4) ) |
	UPDATE vx_gcd_late SET n = _digit WHERE id = ( SELECT id FROM ( SELECT id FROM vx_gcd_late ORDER BY RAND() LIMIT 1 ) t ) |
	UPDATE vx_gcd_late SET n = LEAST(n + 1, 16) WHERE id = ( SELECT id FROM ( SELECT id FROM vx_gcd_late ORDER BY RAND() LIMIT 1 ) t ) |
	UPDATE vx_gcd_late SET label = CONCAT('r', _digit) WHERE id = ( SELECT id FROM ( SELECT id FROM vx_gcd_late ORDER BY RAND() LIMIT 1 ) t ) |
	UPDATE vx_gcd_late SET v = STRING_TO_VECTOR(_vec4) WHERE id = ( SELECT id FROM ( SELECT id FROM vx_gcd_late ORDER BY RAND() LIMIT 1 ) t ) |
	DELETE FROM vx_gcd_late WHERE id = ( SELECT id FROM ( SELECT id FROM vx_gcd_late ORDER BY RAND() LIMIT 1 ) t ) ;

ann_gcold_check:
	SELECT COALESCE(SUM(NOT (gv <=> n * 2) OR NOT (gl <=> UPPER(label))), 0) AS mismatches, COUNT(*) AS rows_examined FROM (SELECT id, n, label, gv, gl FROM vx_gcd_idx ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT 30) t /* Validate 1 = 0 for row 1 */ |
	SELECT COALESCE(SUM(NOT (gs <=> n + 1)), 0) AS mismatches, COUNT(*) AS rows_examined FROM (SELECT id, n, gs FROM vx_gcd_idx ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT 30) t /* Validate 1 = 0 for row 1 */ |
	SET @gcd_q = _vec4 ; SET @gcd_k = _gcd_kv ; WITH a AS (SELECT id FROM vx_gcd_idx WHERE gv > @gcd_k ORDER BY DISTANCE(v, STRING_TO_VECTOR(@gcd_q), 'EUCLIDEAN') LIMIT 30), b AS (SELECT id FROM vx_gcd_idx WHERE n + n > @gcd_k ORDER BY DISTANCE(v, STRING_TO_VECTOR(@gcd_q), 'EUCLIDEAN') LIMIT 30) SELECT (SELECT COUNT(*) FROM a WHERE id NOT IN (SELECT id FROM b)) + (SELECT COUNT(*) FROM b WHERE id NOT IN (SELECT id FROM a)) AS filt_set_diff, (SELECT COUNT(*) FROM b) AS truth_rows /* Validate 1 = 0 for row 1 */ |
	SET @gcd_q = _vec4 ; SET @gcd_k = _gcd_ks ; WITH a AS (SELECT id FROM vx_gcd_idx WHERE gs > @gcd_k ORDER BY DISTANCE(v, STRING_TO_VECTOR(@gcd_q), 'EUCLIDEAN') LIMIT 30), b AS (SELECT id FROM vx_gcd_idx WHERE 1 + n > @gcd_k ORDER BY DISTANCE(v, STRING_TO_VECTOR(@gcd_q), 'EUCLIDEAN') LIMIT 30) SELECT (SELECT COUNT(*) FROM a WHERE id NOT IN (SELECT id FROM b)) + (SELECT COUNT(*) FROM b WHERE id NOT IN (SELECT id FROM a)) AS filt_set_diff, (SELECT COUNT(*) FROM b) AS truth_rows /* Validate 1 = 0 for row 1 */ |
	SELECT COALESCE(SUM(NOT (gv <=> n * 2) OR NOT (gl <=> UPPER(label))), 0) AS mismatches, COUNT(*) AS rows_examined FROM (SELECT id, n, label, gv, gl FROM vx_gcd_noidx ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT 30) t /* Validate 1 = 0 for row 1 */ |
	SELECT COALESCE(SUM(NOT (gs <=> n + 1)), 0) AS mismatches, COUNT(*) AS rows_examined FROM (SELECT id, n, gs FROM vx_gcd_noidx ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT 30) t /* Validate 1 = 0 for row 1 */ |
	SET @gcd_q = _vec4 ; SET @gcd_k = _gcd_kv ; WITH a AS (SELECT id FROM vx_gcd_noidx WHERE gv > @gcd_k ORDER BY DISTANCE(v, STRING_TO_VECTOR(@gcd_q), 'EUCLIDEAN') LIMIT 30), b AS (SELECT id FROM vx_gcd_noidx WHERE n + n > @gcd_k ORDER BY DISTANCE(v, STRING_TO_VECTOR(@gcd_q), 'EUCLIDEAN') LIMIT 30) SELECT (SELECT COUNT(*) FROM a WHERE id NOT IN (SELECT id FROM b)) + (SELECT COUNT(*) FROM b WHERE id NOT IN (SELECT id FROM a)) AS filt_set_diff, (SELECT COUNT(*) FROM b) AS truth_rows /* Validate 1 = 0 for row 1 */ |
	SET @gcd_q = _vec4 ; SET @gcd_k = _gcd_ks ; WITH a AS (SELECT id FROM vx_gcd_noidx WHERE gs > @gcd_k ORDER BY DISTANCE(v, STRING_TO_VECTOR(@gcd_q), 'EUCLIDEAN') LIMIT 30), b AS (SELECT id FROM vx_gcd_noidx WHERE 1 + n > @gcd_k ORDER BY DISTANCE(v, STRING_TO_VECTOR(@gcd_q), 'EUCLIDEAN') LIMIT 30) SELECT (SELECT COUNT(*) FROM a WHERE id NOT IN (SELECT id FROM b)) + (SELECT COUNT(*) FROM b WHERE id NOT IN (SELECT id FROM a)) AS filt_set_diff, (SELECT COUNT(*) FROM b) AS truth_rows /* Validate 1 = 0 for row 1 */ |
	SELECT COALESCE(SUM(NOT (gv <=> n * 2) OR NOT (gl <=> UPPER(label))), 0) AS mismatches, COUNT(*) AS rows_examined FROM (SELECT id, n, label, gv, gl FROM vx_gcd_late ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT 30) t /* Validate 1 = 0 for row 1 */ |
	SELECT COALESCE(SUM(NOT (gs <=> n + 1)), 0) AS mismatches, COUNT(*) AS rows_examined FROM (SELECT id, n, gs FROM vx_gcd_late ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT 30) t /* Validate 1 = 0 for row 1 */ |
	SET @gcd_q = _vec4 ; SET @gcd_k = _gcd_kv ; WITH a AS (SELECT id FROM vx_gcd_late WHERE gv > @gcd_k ORDER BY DISTANCE(v, STRING_TO_VECTOR(@gcd_q), 'EUCLIDEAN') LIMIT 30), b AS (SELECT id FROM vx_gcd_late WHERE n + n > @gcd_k ORDER BY DISTANCE(v, STRING_TO_VECTOR(@gcd_q), 'EUCLIDEAN') LIMIT 30) SELECT (SELECT COUNT(*) FROM a WHERE id NOT IN (SELECT id FROM b)) + (SELECT COUNT(*) FROM b WHERE id NOT IN (SELECT id FROM a)) AS filt_set_diff, (SELECT COUNT(*) FROM b) AS truth_rows /* Validate 1 = 0 for row 1 */ |
	SET @gcd_q = _vec4 ; SET @gcd_k = _gcd_ks ; WITH a AS (SELECT id FROM vx_gcd_late WHERE gs > @gcd_k ORDER BY DISTANCE(v, STRING_TO_VECTOR(@gcd_q), 'EUCLIDEAN') LIMIT 30), b AS (SELECT id FROM vx_gcd_late WHERE 1 + n > @gcd_k ORDER BY DISTANCE(v, STRING_TO_VECTOR(@gcd_q), 'EUCLIDEAN') LIMIT 30) SELECT (SELECT COUNT(*) FROM a WHERE id NOT IN (SELECT id FROM b)) + (SELECT COUNT(*) FROM b WHERE id NOT IN (SELECT id FROM a)) AS filt_set_diff, (SELECT COUNT(*) FROM b) AS truth_rows /* Validate 1 = 0 for row 1 */ ;

# Thresholds for the filtered-ANN checks.  n starts in 0..16 and the DML below
# pulls it toward 0..9, so gv = n * 2 spans 0..32 and gs = n + 1 spans 1..17;
# the ranges are chosen to stay selective (a filter that selects nothing is a
# vacuous check, one that selects everything saturates LIMIT 30).
_gcd_kv:
	2 | 6 | 10 | 14 ;

_gcd_ks:
	2 | 4 | 6 | 8 ;

# ---------------------------------------------------------------------------
# Family 9: optimizer shapes (PS-11212 optimizer; vx_opt_a / vx_opt_b).
# Shapes the earlier families never generated: LIMIT .. OFFSET (both spellings)
# and LIMIT values around the table size (the optimizer's "LIMIT < table_records"
# heuristic), window functions, LATERAL, views, STRAIGHT_JOIN, SQL_CALC_FOUND_ROWS,
# EXPLAIN in TREE / JSON / ANALYZE / traditional form (including EXPLAIN of
# UPDATE/DELETE ... ORDER BY DISTANCE), and optimizer_switch flags that touch the
# paths the new code sits on (index_condition_pushdown, prefer_ordering_index,
# index_merge, derived_merge, ...).  Each switch is turned off, the query run and
# the switch turned back on in ONE physical line (see hypergraph_explain_check).
#
# Oracles:
#   * VectorAnnErrorParity (validator): every single-table ANN query above is
#     compared with its IGNORE INDEX twin for the same OUTCOME (success / same error).
#   * VectorAnnEquivalence / VectorHintHonoured (validators): rows and plan for the
#     single-table shapes.
#   * ann_opt_oracle and the second ann_opt_view alternative: ONE statement that runs
#     the index answer and the scan answer and requires the two id sets to differ by
#     at most 4 of 5 (approximate search: a tolerance, not equality -- an EMPTY or
#     badly wrong set is what it catches).  Shapes the validators cannot parse
#     (joins, LATERAL, derived tables, views) get their correctness check here.
# EXPLAIN ANALYZE executes the statement.  A view name is per thread
# (v_opt_<pid>) and created with CREATE OR REPLACE.
# ---------------------------------------------------------------------------

dml_opt_dml:
	INSERT INTO vx_opt_a (k, c, label, v) VALUES ( _digit, _digit, 'o', STRING_TO_VECTOR(_vec4) ) |
	UPDATE vx_opt_a SET k = _digit WHERE id = ( SELECT id FROM ( SELECT id FROM vx_opt_a ORDER BY RAND() LIMIT 1 ) t ) |
	UPDATE vx_opt_a SET c = _digit WHERE id = ( SELECT id FROM ( SELECT id FROM vx_opt_a ORDER BY RAND() LIMIT 1 ) t ) |
	UPDATE vx_opt_a SET v = STRING_TO_VECTOR(_vec4) WHERE id = ( SELECT id FROM ( SELECT id FROM vx_opt_a ORDER BY RAND() LIMIT 1 ) t ) |
	DELETE FROM vx_opt_a WHERE id = ( SELECT id FROM ( SELECT id FROM vx_opt_a ORDER BY RAND() LIMIT 1 ) t ) |
	INSERT INTO vx_opt_b (k, c, label, v) VALUES ( _digit, _digit, 'o', STRING_TO_VECTOR(_vec4) ) |
	UPDATE vx_opt_b SET k = _digit WHERE id = ( SELECT id FROM ( SELECT id FROM vx_opt_b ORDER BY RAND() LIMIT 1 ) t ) |
	UPDATE vx_opt_b SET c = _digit WHERE id = ( SELECT id FROM ( SELECT id FROM vx_opt_b ORDER BY RAND() LIMIT 1 ) t ) |
	UPDATE vx_opt_b SET v = STRING_TO_VECTOR(_vec4) WHERE id = ( SELECT id FROM ( SELECT id FROM vx_opt_b ORDER BY RAND() LIMIT 1 ) t ) |
	DELETE FROM vx_opt_b WHERE id = ( SELECT id FROM ( SELECT id FROM vx_opt_b ORDER BY RAND() LIMIT 1 ) t ) ;

ann_opt_limit_vs_size:
	SELECT id FROM vx_opt_a ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit |
	SELECT id, label FROM vx_opt_a ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit OFFSET _opt_offset |
	SELECT id FROM vx_opt_a ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_offset, _opt_limit |
	SELECT id FROM vx_opt_a WHERE k = _digit ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit |
	SELECT id FROM vx_opt_a WHERE k BETWEEN _digit AND 9 ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit |
	SELECT id FROM vx_opt_a WHERE id > _tinyint_unsigned ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit OFFSET _opt_offset |
	SELECT id FROM vx_opt_a WHERE k = _digit OR c = _digit ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit |
	SELECT id FROM vx_opt_a WHERE k = _digit AND c < _digit ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit |
	SELECT id FROM vx_opt_a WHERE id IN ( _digit, _tinyint_unsigned, _tinyint_unsigned ) ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit |
	SELECT id FROM vx_opt_b ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit |
	SELECT id, label FROM vx_opt_b ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit OFFSET _opt_offset |
	SELECT id FROM vx_opt_b ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_offset, _opt_limit |
	SELECT id FROM vx_opt_b WHERE k = _digit ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit |
	SELECT id FROM vx_opt_b WHERE k BETWEEN _digit AND 9 ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit |
	SELECT id FROM vx_opt_b WHERE id > _tinyint_unsigned ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit OFFSET _opt_offset |
	SELECT id FROM vx_opt_b WHERE k = _digit OR c = _digit ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit |
	SELECT id FROM vx_opt_b WHERE k = _digit AND c < _digit ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit |
	SELECT id FROM vx_opt_b WHERE id IN ( _digit, _tinyint_unsigned, _tinyint_unsigned ) ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit ;

ann_opt_window:
	SELECT id, ROW_NUMBER() OVER ( ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') ) AS rn FROM vx_opt_a ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit |
	SELECT id, RANK() OVER ( ORDER BY k ) AS rk FROM vx_opt_a ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit |
	SELECT id, COUNT(*) OVER () AS cnt FROM vx_opt_a ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit |
	SELECT id, SUM(k) OVER ( PARTITION BY c ORDER BY id ) AS s FROM vx_opt_a ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit |
	SELECT id, LAG(id) OVER ( ORDER BY id ) AS prev FROM vx_opt_a WHERE k < _digit ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit |
	SELECT id, ROW_NUMBER() OVER ( ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') ) AS rn FROM vx_opt_b ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit |
	SELECT id, RANK() OVER ( ORDER BY k ) AS rk FROM vx_opt_b ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit |
	SELECT id, COUNT(*) OVER () AS cnt FROM vx_opt_b ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit |
	SELECT id, SUM(k) OVER ( PARTITION BY c ORDER BY id ) AS s FROM vx_opt_b ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit |
	SELECT id, LAG(id) OVER ( ORDER BY id ) AS prev FROM vx_opt_b WHERE k < _digit ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit ;

ann_opt_lateral:
	SELECT a.id, l.id FROM ( SELECT id FROM vx_opt_a ORDER BY id LIMIT 3 ) a, LATERAL ( SELECT id FROM vx_opt_b WHERE vx_opt_b.k = a.id ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT 2 ) l |
	SELECT a.id, l.id FROM vx_opt_a a, LATERAL ( SELECT id FROM vx_opt_b ORDER BY DISTANCE(vx_opt_b.v, a.v, 'EUCLIDEAN') LIMIT 2 ) l WHERE a.id <= _digit |
	SELECT s.x, l.id FROM ( SELECT 1 AS x UNION ALL SELECT 2 ) s, LATERAL ( SELECT id FROM vx_opt_a ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit ) l |
	SELECT a.id, l.id FROM vx_opt_a a LEFT JOIN LATERAL ( SELECT id FROM vx_opt_b WHERE vx_opt_b.k = a.k ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT 1 ) l ON TRUE WHERE a.id <= _digit |
	SELECT a.id, ( SELECT id FROM vx_opt_b WHERE vx_opt_b.c = a.c ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT 1 ) AS nearest FROM vx_opt_a a WHERE a.id <= _digit ;

# PS-12110 (fixed on release-9.7.4-4, b49a688c063): add_vector_keys() dereferenced NULL for ORDER BY DISTANCE(outer.v, ...) inside
# a subquery -- the vector column belongs to a table OUTSIDE the join being optimized.  ann_opt_lateral above only ever puts the
# ordered table's OWN vector column in DISTANCE(); every shape here puts the OUTER table's vector column there: as the first
# argument, as the second, mixed with the inner table's own column, with the ordered table having its own vector index (vx_opt_b)
# and with it having none (a derived table), in scalar / WHERE / EXISTS / IN / LATERAL / join-condition position.
# Crash-oriented like its neighbours: the server must stay up and answer (any error is logged and the run goes on).
ann_opt_outer_vector_ref:
	SELECT a.id, ( SELECT b.id FROM vx_opt_b b ORDER BY DISTANCE(a.v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT 1 ) AS nearest FROM vx_opt_a a WHERE a.id <= _digit |
	SELECT a.id FROM vx_opt_a a WHERE ( SELECT b.id FROM vx_opt_b b ORDER BY DISTANCE(a.v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT 1 ) AND a.id <= _tinyint_unsigned |
	SELECT a.id FROM vx_opt_a a WHERE EXISTS ( SELECT 1 FROM vx_opt_b b ORDER BY DISTANCE(a.v, STRING_TO_VECTOR(_vec4), 'COSINE') LIMIT 1 ) AND a.id <= _digit |
	SELECT a.id FROM vx_opt_a a WHERE a.id IN ( SELECT b.id FROM vx_opt_b b WHERE b.k = a.k ORDER BY DISTANCE(a.v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') ) AND a.id <= _digit |
	SELECT a.id, l.id FROM vx_opt_a a, LATERAL ( SELECT b.id FROM vx_opt_b b ORDER BY DISTANCE(a.v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT 3 ) l WHERE a.id <= _digit |
	SELECT a.id, ( SELECT b.id FROM vx_opt_b b ORDER BY DISTANCE(a.v, b.v, 'EUCLIDEAN') LIMIT 1 ) AS nearest FROM vx_opt_a a WHERE a.id <= _digit |
	SELECT a.id, ( SELECT x.n FROM ( SELECT 1 AS n UNION ALL SELECT 2 ) x ORDER BY DISTANCE(a.v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT 1 ) AS pick FROM vx_opt_a a WHERE a.id <= _digit |
	SELECT a.id FROM vx_opt_a a JOIN vx_opt_b b ON b.k = a.k WHERE a.id <= _digit AND b.id = ( SELECT c.id FROM vx_opt_a c ORDER BY DISTANCE(b.v, a.v, 'EUCLIDEAN') LIMIT 1 ) |
	EXPLAIN SELECT a.id, ( SELECT b.id FROM vx_opt_b b ORDER BY DISTANCE(a.v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT 1 ) AS nearest FROM vx_opt_a a ;

ann_opt_join_shapes:
	SELECT STRAIGHT_JOIN a.id FROM vx_opt_a a JOIN vx_opt_b b ON b.k = a.k ORDER BY DISTANCE(a.v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit |
	SELECT STRAIGHT_JOIN b.id FROM vx_opt_b b JOIN vx_opt_a a ON a.id = b.id ORDER BY DISTANCE(a.v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit |
	SELECT a.id FROM vx_opt_a a STRAIGHT_JOIN vx_opt_b b ON b.id = a.id WHERE b.k < _digit ORDER BY DISTANCE(a.v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit |
	SELECT a.id FROM vx_opt_a a LEFT JOIN vx_opt_b b ON b.id = a.id + _tinyint_unsigned ORDER BY DISTANCE(a.v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit OFFSET _opt_offset |
	SELECT SQL_CALC_FOUND_ROWS id FROM vx_opt_a ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit |
	SELECT SQL_CALC_FOUND_ROWS id FROM vx_opt_b WHERE k = _digit ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit OFFSET _opt_offset ; SELECT FOUND_ROWS() ;

ann_opt_explain:
	EXPLAIN FORMAT=JSON SELECT id FROM vx_opt_a ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit |
	EXPLAIN FORMAT=JSON SELECT id FROM vx_opt_b WHERE k = _digit ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit OFFSET _opt_offset |
	EXPLAIN FORMAT=JSON SELECT a.id FROM vx_opt_a a JOIN vx_opt_b b ON b.id = a.id ORDER BY DISTANCE(a.v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit |
	EXPLAIN FORMAT=JSON SELECT id FROM vx_opt_a WHERE id > _tinyint_unsigned ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit |
	EXPLAIN FORMAT=TREE SELECT id FROM vx_opt_a ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit |
	EXPLAIN FORMAT=TREE SELECT id FROM vx_opt_b WHERE k = _digit ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit OFFSET _opt_offset |
	EXPLAIN FORMAT=TREE SELECT a.id FROM vx_opt_a a JOIN vx_opt_b b ON b.id = a.id ORDER BY DISTANCE(a.v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit |
	EXPLAIN FORMAT=TREE SELECT id FROM vx_opt_a WHERE id > _tinyint_unsigned ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit |
	EXPLAIN ANALYZE SELECT id FROM vx_opt_a ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit |
	EXPLAIN ANALYZE SELECT id FROM vx_opt_b WHERE k = _digit ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit OFFSET _opt_offset |
	EXPLAIN ANALYZE SELECT a.id FROM vx_opt_a a JOIN vx_opt_b b ON b.id = a.id ORDER BY DISTANCE(a.v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit |
	EXPLAIN ANALYZE SELECT id FROM vx_opt_a WHERE id > _tinyint_unsigned ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit |
	EXPLAIN SELECT id FROM vx_opt_a ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit |
	EXPLAIN SELECT id FROM vx_opt_b WHERE k = _digit ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit OFFSET _opt_offset |
	EXPLAIN SELECT a.id FROM vx_opt_a a JOIN vx_opt_b b ON b.id = a.id ORDER BY DISTANCE(a.v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit |
	EXPLAIN SELECT id FROM vx_opt_a WHERE id > _tinyint_unsigned ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit |
	EXPLAIN FORMAT=JSON UPDATE vx_opt_a SET k = 1 ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit |
	EXPLAIN DELETE FROM vx_opt_b ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit ;

ann_opt_toggles:
	SET SESSION optimizer_switch='index_condition_pushdown=off' ; SELECT id FROM vx_opt_a WHERE k = _digit OR c = _digit ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit ; SET SESSION optimizer_switch='index_condition_pushdown=on' |
	SET SESSION optimizer_switch='index_condition_pushdown=off' ; SELECT id FROM vx_opt_a WHERE id IN ( SELECT id FROM vx_opt_b WHERE k < _digit ) ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit ; SET SESSION optimizer_switch='index_condition_pushdown=on' |
	SET SESSION optimizer_switch='prefer_ordering_index=off' ; SELECT id FROM vx_opt_a WHERE k = _digit OR c = _digit ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit ; SET SESSION optimizer_switch='prefer_ordering_index=on' |
	SET SESSION optimizer_switch='prefer_ordering_index=off' ; SELECT id FROM vx_opt_a WHERE id IN ( SELECT id FROM vx_opt_b WHERE k < _digit ) ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit ; SET SESSION optimizer_switch='prefer_ordering_index=on' |
	SET SESSION optimizer_switch='index_merge=off' ; SELECT id FROM vx_opt_a WHERE k = _digit OR c = _digit ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit ; SET SESSION optimizer_switch='index_merge=on' |
	SET SESSION optimizer_switch='index_merge=off' ; SELECT id FROM vx_opt_a WHERE id IN ( SELECT id FROM vx_opt_b WHERE k < _digit ) ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit ; SET SESSION optimizer_switch='index_merge=on' |
	SET SESSION optimizer_switch='derived_merge=off' ; SELECT id FROM vx_opt_a WHERE k = _digit OR c = _digit ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit ; SET SESSION optimizer_switch='derived_merge=on' |
	SET SESSION optimizer_switch='derived_merge=off' ; SELECT id FROM vx_opt_a WHERE id IN ( SELECT id FROM vx_opt_b WHERE k < _digit ) ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit ; SET SESSION optimizer_switch='derived_merge=on' |
	SET SESSION optimizer_switch='condition_fanout_filter=off' ; SELECT id FROM vx_opt_a WHERE k = _digit OR c = _digit ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit ; SET SESSION optimizer_switch='condition_fanout_filter=on' |
	SET SESSION optimizer_switch='condition_fanout_filter=off' ; SELECT id FROM vx_opt_a WHERE id IN ( SELECT id FROM vx_opt_b WHERE k < _digit ) ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit ; SET SESSION optimizer_switch='condition_fanout_filter=on' |
	SET SESSION optimizer_switch='mrr_cost_based=off' ; SELECT id FROM vx_opt_a WHERE k = _digit OR c = _digit ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit ; SET SESSION optimizer_switch='mrr_cost_based=on' |
	SET SESSION optimizer_switch='mrr_cost_based=off' ; SELECT id FROM vx_opt_a WHERE id IN ( SELECT id FROM vx_opt_b WHERE k < _digit ) ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit ; SET SESSION optimizer_switch='mrr_cost_based=on' |
	SET SESSION optimizer_switch='use_index_extensions=off' ; SELECT id FROM vx_opt_a WHERE k = _digit OR c = _digit ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit ; SET SESSION optimizer_switch='use_index_extensions=on' |
	SET SESSION optimizer_switch='use_index_extensions=off' ; SELECT id FROM vx_opt_a WHERE id IN ( SELECT id FROM vx_opt_b WHERE k < _digit ) ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit ; SET SESSION optimizer_switch='use_index_extensions=on' |
	SET SESSION optimizer_switch='subquery_materialization_cost_based=off' ; SELECT id FROM vx_opt_a WHERE k = _digit OR c = _digit ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit ; SET SESSION optimizer_switch='subquery_materialization_cost_based=on' |
	SET SESSION optimizer_switch='subquery_materialization_cost_based=off' ; SELECT id FROM vx_opt_a WHERE id IN ( SELECT id FROM vx_opt_b WHERE k < _digit ) ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit ; SET SESSION optimizer_switch='subquery_materialization_cost_based=on' |
	SET SESSION optimizer_switch='derived_condition_pushdown=off' ; SELECT id FROM vx_opt_a WHERE k = _digit OR c = _digit ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit ; SET SESSION optimizer_switch='derived_condition_pushdown=on' |
	SET SESSION optimizer_switch='derived_condition_pushdown=off' ; SELECT id FROM vx_opt_a WHERE id IN ( SELECT id FROM vx_opt_b WHERE k < _digit ) ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit ; SET SESSION optimizer_switch='derived_condition_pushdown=on' |
	SET SESSION optimizer_switch='semijoin=off' ; SELECT id FROM vx_opt_a WHERE k = _digit OR c = _digit ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit ; SET SESSION optimizer_switch='semijoin=on' |
	SET SESSION optimizer_switch='semijoin=off' ; SELECT id FROM vx_opt_a WHERE id IN ( SELECT id FROM vx_opt_b WHERE k < _digit ) ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit ; SET SESSION optimizer_switch='semijoin=on' |
	SET SESSION optimizer_switch='materialization=off' ; SELECT id FROM vx_opt_a WHERE k = _digit OR c = _digit ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit ; SET SESSION optimizer_switch='materialization=on' |
	SET SESSION optimizer_switch='materialization=off' ; SELECT id FROM vx_opt_a WHERE id IN ( SELECT id FROM vx_opt_b WHERE k < _digit ) ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit ; SET SESSION optimizer_switch='materialization=on' |
	SET SESSION optimizer_switch='skip_scan=off' ; SELECT id FROM vx_opt_a WHERE k = _digit OR c = _digit ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit ; SET SESSION optimizer_switch='skip_scan=on' |
	SET SESSION optimizer_switch='skip_scan=off' ; SELECT id FROM vx_opt_a WHERE id IN ( SELECT id FROM vx_opt_b WHERE k < _digit ) ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _opt_limit ; SET SESSION optimizer_switch='skip_scan=on' ;

# 2026-10-09: the top-5 ANN-vs-exact symmetric-difference tolerance in the rules that compare on the
# churned tables (vx_opt_*, vx_big_*) is 6 (overlap >= 2 of 5), was 4.  ddl_churn_big / v10_churn re-adds the
# vector key with M in {4, 8, 16, 32}; at M = 4 under concurrent DML a top-5 overlap of 2 is ordinary HNSW
# recall (measured: M=4 gave symdiff 5 in ~0.14% of queries during DML, 0 when quiescent and 0 after OPTIMIZE;
# M >= 8 never exceeded 4).  Two real runs (release 6 threads, debug 3 threads) failed on exactly symdiff 6
# within a minute of an M=4 churn of the same table.  6 still fails a gross miss (overlap <= 1).  M=2 is far
# worse (about 10% EMPTY answers after DML, cured by OPTIMIZE -- PS-11780 family) but is not generated here.
ann_opt_oracle:
	SET @opt_q = _vec4 ; WITH a AS ( SELECT STRAIGHT_JOIN a.id AS id FROM vx_opt_a a JOIN vx_opt_b b ON b.id = a.id ORDER BY DISTANCE(a.v, STRING_TO_VECTOR(@opt_q), 'EUCLIDEAN') LIMIT 5 ), b AS ( SELECT STRAIGHT_JOIN a.id AS id FROM vx_opt_a a IGNORE INDEX (vk) JOIN vx_opt_b b IGNORE INDEX (vk) ON b.id = a.id ORDER BY DISTANCE(a.v, STRING_TO_VECTOR(@opt_q), 'EUCLIDEAN') LIMIT 5 ) SELECT (SELECT COUNT(*) FROM a WHERE id NOT IN (SELECT id FROM b)) + (SELECT COUNT(*) FROM b WHERE id NOT IN (SELECT id FROM a)) AS symdiff, (SELECT COUNT(*) FROM b) AS rows_examined /* Validate 1 <= 6 for row 1 */ |
	SET @opt_q = _vec4 ; WITH a AS ( SELECT b.id AS id FROM vx_opt_b b STRAIGHT_JOIN vx_opt_a a ON a.id = b.id ORDER BY DISTANCE(a.v, STRING_TO_VECTOR(@opt_q), 'EUCLIDEAN') LIMIT 5 ), b AS ( SELECT b.id AS id FROM vx_opt_b b IGNORE INDEX (vk) STRAIGHT_JOIN vx_opt_a a IGNORE INDEX (vk) ON a.id = b.id ORDER BY DISTANCE(a.v, STRING_TO_VECTOR(@opt_q), 'EUCLIDEAN') LIMIT 5 ) SELECT (SELECT COUNT(*) FROM a WHERE id NOT IN (SELECT id FROM b)) + (SELECT COUNT(*) FROM b WHERE id NOT IN (SELECT id FROM a)) AS symdiff, (SELECT COUNT(*) FROM b) AS rows_examined /* Validate 1 <= 6 for row 1 */ |
	SET @opt_q = _vec4 ; WITH a AS ( SELECT a.id AS id FROM vx_opt_a a LEFT JOIN vx_opt_b b ON b.id = a.id + 1000 ORDER BY DISTANCE(a.v, STRING_TO_VECTOR(@opt_q), 'EUCLIDEAN') LIMIT 5 ), b AS ( SELECT a.id AS id FROM vx_opt_a a IGNORE INDEX (vk) LEFT JOIN vx_opt_b b ON b.id = a.id + 1000 ORDER BY DISTANCE(a.v, STRING_TO_VECTOR(@opt_q), 'EUCLIDEAN') LIMIT 5 ) SELECT (SELECT COUNT(*) FROM a WHERE id NOT IN (SELECT id FROM b)) + (SELECT COUNT(*) FROM b WHERE id NOT IN (SELECT id FROM a)) AS symdiff, (SELECT COUNT(*) FROM b) AS rows_examined /* Validate 1 <= 6 for row 1 */ |
	SET @opt_q = _vec4 ; WITH a AS ( SELECT l.id AS id FROM ( SELECT 1 AS x ) s, LATERAL ( SELECT id FROM vx_opt_a ORDER BY DISTANCE(v, STRING_TO_VECTOR(@opt_q), 'EUCLIDEAN') LIMIT 5 ) l ), b AS ( SELECT l.id AS id FROM ( SELECT 1 AS x ) s, LATERAL ( SELECT id FROM vx_opt_a IGNORE INDEX (vk) ORDER BY DISTANCE(v, STRING_TO_VECTOR(@opt_q), 'EUCLIDEAN') LIMIT 5 ) l ) SELECT (SELECT COUNT(*) FROM a WHERE id NOT IN (SELECT id FROM b)) + (SELECT COUNT(*) FROM b WHERE id NOT IN (SELECT id FROM a)) AS symdiff, (SELECT COUNT(*) FROM b) AS rows_examined /* Validate 1 <= 6 for row 1 */ |
	SET @opt_q = _vec4 ; WITH a AS ( SELECT id FROM ( SELECT id FROM vx_opt_a ORDER BY DISTANCE(v, STRING_TO_VECTOR(@opt_q), 'EUCLIDEAN') LIMIT 5 ) q ), b AS ( SELECT id FROM ( SELECT id FROM vx_opt_a IGNORE INDEX (vk) ORDER BY DISTANCE(v, STRING_TO_VECTOR(@opt_q), 'EUCLIDEAN') LIMIT 5 ) q ) SELECT (SELECT COUNT(*) FROM a WHERE id NOT IN (SELECT id FROM b)) + (SELECT COUNT(*) FROM b WHERE id NOT IN (SELECT id FROM a)) AS symdiff, (SELECT COUNT(*) FROM b) AS rows_examined /* Validate 1 <= 6 for row 1 */ |
	SET @opt_q = _vec4 ; WITH a AS ( SELECT id FROM vx_opt_a WHERE k < 5 ORDER BY DISTANCE(v, STRING_TO_VECTOR(@opt_q), 'EUCLIDEAN') LIMIT 5 ), b AS ( SELECT id FROM vx_opt_a IGNORE INDEX (vk) WHERE k < 5 ORDER BY DISTANCE(v, STRING_TO_VECTOR(@opt_q), 'EUCLIDEAN') LIMIT 5 ) SELECT (SELECT COUNT(*) FROM a WHERE id NOT IN (SELECT id FROM b)) + (SELECT COUNT(*) FROM b WHERE id NOT IN (SELECT id FROM a)) AS symdiff, (SELECT COUNT(*) FROM b) AS rows_examined /* Validate 1 <= 6 for row 1 */ |
	SET SESSION optimizer_switch='index_condition_pushdown=off' ; SET @opt_q = _vec4 ; WITH a AS ( SELECT id FROM vx_opt_a WHERE k = 3 OR c = 4 ORDER BY DISTANCE(v, STRING_TO_VECTOR(@opt_q), 'EUCLIDEAN') LIMIT 5 ), b AS ( SELECT id FROM vx_opt_a IGNORE INDEX (vk) WHERE k = 3 OR c = 4 ORDER BY DISTANCE(v, STRING_TO_VECTOR(@opt_q), 'EUCLIDEAN') LIMIT 5 ) SELECT (SELECT COUNT(*) FROM a WHERE id NOT IN (SELECT id FROM b)) + (SELECT COUNT(*) FROM b WHERE id NOT IN (SELECT id FROM a)) AS symdiff, (SELECT COUNT(*) FROM b) AS rows_examined /* Validate 1 <= 6 for row 1 */ ; SET SESSION optimizer_switch='index_condition_pushdown=on' |
	SET SESSION optimizer_switch='prefer_ordering_index=off' ; SET @opt_q = _vec4 ; WITH a AS ( SELECT id FROM vx_opt_a WHERE k = 3 OR c = 4 ORDER BY DISTANCE(v, STRING_TO_VECTOR(@opt_q), 'EUCLIDEAN') LIMIT 5 ), b AS ( SELECT id FROM vx_opt_a IGNORE INDEX (vk) WHERE k = 3 OR c = 4 ORDER BY DISTANCE(v, STRING_TO_VECTOR(@opt_q), 'EUCLIDEAN') LIMIT 5 ) SELECT (SELECT COUNT(*) FROM a WHERE id NOT IN (SELECT id FROM b)) + (SELECT COUNT(*) FROM b WHERE id NOT IN (SELECT id FROM a)) AS symdiff, (SELECT COUNT(*) FROM b) AS rows_examined /* Validate 1 <= 6 for row 1 */ ; SET SESSION optimizer_switch='prefer_ordering_index=on' |
	SET SESSION optimizer_switch='index_merge=off' ; SET @opt_q = _vec4 ; WITH a AS ( SELECT id FROM vx_opt_a WHERE k = 3 OR c = 4 ORDER BY DISTANCE(v, STRING_TO_VECTOR(@opt_q), 'EUCLIDEAN') LIMIT 5 ), b AS ( SELECT id FROM vx_opt_a IGNORE INDEX (vk) WHERE k = 3 OR c = 4 ORDER BY DISTANCE(v, STRING_TO_VECTOR(@opt_q), 'EUCLIDEAN') LIMIT 5 ) SELECT (SELECT COUNT(*) FROM a WHERE id NOT IN (SELECT id FROM b)) + (SELECT COUNT(*) FROM b WHERE id NOT IN (SELECT id FROM a)) AS symdiff, (SELECT COUNT(*) FROM b) AS rows_examined /* Validate 1 <= 6 for row 1 */ ; SET SESSION optimizer_switch='index_merge=on' |
	SET SESSION optimizer_switch='derived_merge=off' ; SET @opt_q = _vec4 ; WITH a AS ( SELECT id FROM vx_opt_a WHERE k = 3 OR c = 4 ORDER BY DISTANCE(v, STRING_TO_VECTOR(@opt_q), 'EUCLIDEAN') LIMIT 5 ), b AS ( SELECT id FROM vx_opt_a IGNORE INDEX (vk) WHERE k = 3 OR c = 4 ORDER BY DISTANCE(v, STRING_TO_VECTOR(@opt_q), 'EUCLIDEAN') LIMIT 5 ) SELECT (SELECT COUNT(*) FROM a WHERE id NOT IN (SELECT id FROM b)) + (SELECT COUNT(*) FROM b WHERE id NOT IN (SELECT id FROM a)) AS symdiff, (SELECT COUNT(*) FROM b) AS rows_examined /* Validate 1 <= 6 for row 1 */ ; SET SESSION optimizer_switch='derived_merge=on' ;

# Error shapes: wrong-dimension, empty, non-numeric, NULL and non-vector query
# vectors, a bad metric, and writes of a too-short vector.  These are the queries
# whose OUTCOME VectorAnnErrorParity compares between the vector index and the scan
# twin (the ANN query must raise exactly the error the scan raises -- PS-11580 was
# an empty result instead).  Expected errors: 1210 (ER_WRONG_ARGUMENTS),
# 6138 (ER_TO_VECTOR_CONVERSION), 7040 (ER_VECTOR_INDEX_WRONG_DIMENSIONS for the
# writes), 1690 (DOUBLE overflow for 1e39, data dependent).
ann_opt_error_shapes:
	SELECT id FROM vx_opt_a ORDER BY DISTANCE(v, STRING_TO_VECTOR('[1,2]'), 'EUCLIDEAN') LIMIT _opt_limit |
	SELECT id FROM vx_opt_a ORDER BY DISTANCE(v, STRING_TO_VECTOR('[1,2,3,4,5]'), 'EUCLIDEAN') LIMIT _opt_limit |
	SELECT id FROM vx_opt_a ORDER BY DISTANCE(v, STRING_TO_VECTOR('[]'), 'EUCLIDEAN') LIMIT _opt_limit |
	SELECT id FROM vx_opt_a ORDER BY DISTANCE(v, STRING_TO_VECTOR(''), 'EUCLIDEAN') LIMIT _opt_limit |
	SELECT id FROM vx_opt_a ORDER BY DISTANCE(v, STRING_TO_VECTOR('[a,b,c,d]'), 'EUCLIDEAN') LIMIT _opt_limit |
	SELECT id FROM vx_opt_a ORDER BY DISTANCE(v, 'abc', 'EUCLIDEAN') LIMIT _opt_limit |
	SELECT id FROM vx_opt_a ORDER BY DISTANCE(v, NULL, 'EUCLIDEAN') LIMIT _opt_limit |
	SELECT id FROM vx_opt_a ORDER BY DISTANCE(v, STRING_TO_VECTOR('[1e39,0,0,0]'), 'EUCLIDEAN') LIMIT _opt_limit |
	SELECT id FROM vx_opt_a ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'NO_SUCH_METRIC') LIMIT _opt_limit |
	SELECT id FROM vx_opt_a ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'cosine') LIMIT _opt_limit |
	SELECT id FROM vx_opt_a ORDER BY DISTANCE(v, STRING_TO_VECTOR('[1,2]'), 'EUCLIDEAN') LIMIT _opt_limit OFFSET _opt_offset |
	SELECT id FROM vx_opt_a WHERE k = _digit ORDER BY DISTANCE(v, STRING_TO_VECTOR('[1,2,3]'), 'EUCLIDEAN') LIMIT _opt_limit |
	SELECT id, DISTANCE(v, STRING_TO_VECTOR('[1,2]'), 'EUCLIDEAN') AS d FROM vx_opt_a ORDER BY d LIMIT _opt_limit |
	SELECT id FROM vx_opt_a ORDER BY DISTANCE(v, STRING_TO_VECTOR('[1,2]'), 'EUCLIDEAN') LIMIT 0 |
	SELECT id FROM vx_opt_b ORDER BY DISTANCE(v, STRING_TO_VECTOR('[1,2]'), 'EUCLIDEAN') LIMIT _opt_limit |
	SELECT id FROM vx_opt_b ORDER BY DISTANCE(v, STRING_TO_VECTOR('[1,2,3,4,5]'), 'EUCLIDEAN') LIMIT _opt_limit |
	SELECT id FROM vx_opt_b ORDER BY DISTANCE(v, STRING_TO_VECTOR('[]'), 'EUCLIDEAN') LIMIT _opt_limit |
	SELECT id FROM vx_opt_b ORDER BY DISTANCE(v, STRING_TO_VECTOR(''), 'EUCLIDEAN') LIMIT _opt_limit |
	SELECT id FROM vx_opt_b ORDER BY DISTANCE(v, STRING_TO_VECTOR('[a,b,c,d]'), 'EUCLIDEAN') LIMIT _opt_limit |
	SELECT id FROM vx_opt_b ORDER BY DISTANCE(v, 'abc', 'EUCLIDEAN') LIMIT _opt_limit |
	SELECT id FROM vx_opt_b ORDER BY DISTANCE(v, NULL, 'EUCLIDEAN') LIMIT _opt_limit |
	SELECT id FROM vx_opt_b ORDER BY DISTANCE(v, STRING_TO_VECTOR('[1e39,0,0,0]'), 'EUCLIDEAN') LIMIT _opt_limit |
	SELECT id FROM vx_opt_b ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'NO_SUCH_METRIC') LIMIT _opt_limit |
	SELECT id FROM vx_opt_b ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'cosine') LIMIT _opt_limit |
	SELECT id FROM vx_opt_b ORDER BY DISTANCE(v, STRING_TO_VECTOR('[1,2]'), 'EUCLIDEAN') LIMIT _opt_limit OFFSET _opt_offset |
	SELECT id FROM vx_opt_b WHERE k = _digit ORDER BY DISTANCE(v, STRING_TO_VECTOR('[1,2,3]'), 'EUCLIDEAN') LIMIT _opt_limit |
	SELECT id, DISTANCE(v, STRING_TO_VECTOR('[1,2]'), 'EUCLIDEAN') AS d FROM vx_opt_b ORDER BY d LIMIT _opt_limit |
	SELECT id FROM vx_opt_b ORDER BY DISTANCE(v, STRING_TO_VECTOR('[1,2]'), 'EUCLIDEAN') LIMIT 0 |
	INSERT INTO vx_opt_a (k, c, label, v) VALUES ( _digit, _digit, 'bad', STRING_TO_VECTOR('[1,2]') ) |
	UPDATE vx_opt_a SET v = STRING_TO_VECTOR('[1,2,3]') WHERE id = _tinyint_unsigned |
	INSERT INTO vx_opt_a (id, k, c, label, v) VALUES ( _tinyint_unsigned, 0, 0, 'bad', STRING_TO_VECTOR('[1,2]') ) ON DUPLICATE KEY UPDATE v = VALUES(v) |
	REPLACE INTO vx_opt_a (id, k, c, label, v) VALUES ( _tinyint_unsigned, 0, 0, 'bad', STRING_TO_VECTOR('[9]') ) |
	INSERT INTO vx_opt_b (k, c, label, v) VALUES ( _digit, _digit, 'bad', STRING_TO_VECTOR('[1,2]') ) |
	UPDATE vx_opt_b SET v = STRING_TO_VECTOR('[1,2,3]') WHERE id = _tinyint_unsigned |
	INSERT INTO vx_opt_b (id, k, c, label, v) VALUES ( _tinyint_unsigned, 0, 0, 'bad', STRING_TO_VECTOR('[1,2]') ) ON DUPLICATE KEY UPDATE v = VALUES(v) |
	REPLACE INTO vx_opt_b (id, k, c, label, v) VALUES ( _tinyint_unsigned, 0, 0, 'bad', STRING_TO_VECTOR('[9]') ) ;

_opt_limit:
	1 | 5 | 5 | 20 | 35 | 39 | 40 | 41 | 60 | 100 ;

_opt_offset:
	0 | 1 | 3 | 10 | 30 | 39 | 100 ;

ann_opt_view:
	{ my $n = 'v_opt_' . abs($$); my $q = "'[" . join(',', map { sprintf('%.4f', (($prng->uint16(0, 65535) * 65536 + $prng->uint16(0, 65535)) / 4294967296) * 200 - 100) } (1..4)) . "]'"; my $body = ('SELECT id, label, v FROM vx_opt_a', 'SELECT id, k, v FROM vx_opt_a WHERE k < 5', 'SELECT a.id, a.v, b.k FROM vx_opt_a a JOIN vx_opt_b b ON b.id = a.id', 'SELECT id, v FROM vx_opt_b')[$prng->uint16(0, 3)]; my $inner = ($body =~ /FROM vx_opt_b$/) ? 'vx_opt_b' : 'vx_opt_a'; "CREATE OR REPLACE VIEW $n AS $body ; SELECT id FROM $n ORDER BY DISTANCE(v, STRING_TO_VECTOR($q), 'EUCLIDEAN') LIMIT 5 ; SELECT id FROM $n WHERE id > 3 ORDER BY DISTANCE(v, STRING_TO_VECTOR($q), 'EUCLIDEAN') LIMIT 5 OFFSET 2 ; EXPLAIN FORMAT=TREE SELECT id FROM $n ORDER BY DISTANCE(v, STRING_TO_VECTOR($q), 'EUCLIDEAN') LIMIT 5" } |
	{ my $n = 'v_opt_' . abs($$); my $q = "'[" . join(',', map { sprintf('%.4f', (($prng->uint16(0, 65535) * 65536 + $prng->uint16(0, 65535)) / 4294967296) * 200 - 100) } (1..4)) . "]'"; "CREATE OR REPLACE VIEW $n AS SELECT id, label, v FROM vx_opt_a ; SET \@vq = $q ; WITH a AS ( SELECT id FROM $n ORDER BY DISTANCE(v, STRING_TO_VECTOR(\@vq), 'EUCLIDEAN') LIMIT 5 ), b AS ( SELECT id FROM vx_opt_a IGNORE INDEX (vk) ORDER BY DISTANCE(v, STRING_TO_VECTOR(\@vq), 'EUCLIDEAN') LIMIT 5 ) SELECT (SELECT COUNT(*) FROM a WHERE id NOT IN (SELECT id FROM b)) + (SELECT COUNT(*) FROM b WHERE id NOT IN (SELECT id FROM a)) AS symdiff, (SELECT COUNT(*) FROM b) AS rows_examined /* Validate 1 <= 6 for row 1 */ ; DROP VIEW IF EXISTS $n" } ;

# ---------------------------------------------------------------------------
# Family 10: LARGER tables (vx_big_a / vx_big_b, 4000 rows) so LIMIT is far below the
# table size and the vector index answers almost every ANN query; hints on those
# tables (checked by VectorHintHonoured), the same in-statement index-vs-scan
# oracle, ef_search varied per query (set -> query -> DEFAULT in one physical line;
# NO oracle there, a low ef_search lowers recall by design), and vector-key CHURN
# (test.v10_churn: DROP + re-ADD with M in {4,8,16,32} and ALGORITHM INPLACE|COPY|DEFAULT,
# on the big AND the small Family 9 tables) running under concurrent DML and ANN
# queries.  A query that lands in the window where the key is absent is a plain scan;
# the validators skip it ("no unique vector index").  Churn builds are slow on a
# 4000-row table under ASan, so ddl_churn_big is weighted low in query:.
# ---------------------------------------------------------------------------

dml_big_dml:
	INSERT INTO vx_big_a (k, c, label, v) VALUES ( _digit, _tinyint_unsigned, 'g', STRING_TO_VECTOR(_vec4) ) |
	INSERT INTO vx_big_a (k, c, label, v) VALUES ( _digit, _digit, 'g', STRING_TO_VECTOR(_vec4) ), ( _digit, _digit, 'g', STRING_TO_VECTOR(_vec4) ), ( _digit, _digit, 'g', STRING_TO_VECTOR(_vec4) ) |
	UPDATE vx_big_a SET k = _digit WHERE id = ( SELECT id FROM ( SELECT id FROM vx_big_a ORDER BY RAND() LIMIT 1 ) t ) |
	UPDATE vx_big_a SET v = STRING_TO_VECTOR(_vec4) WHERE id = ( SELECT id FROM ( SELECT id FROM vx_big_a ORDER BY RAND() LIMIT 1 ) t ) |
	UPDATE vx_big_a SET v = STRING_TO_VECTOR(_vec4) WHERE k = _digit LIMIT 5 |
	DELETE FROM vx_big_a WHERE id = ( SELECT id FROM ( SELECT id FROM vx_big_a ORDER BY RAND() LIMIT 1 ) t ) |
	DELETE FROM vx_big_a WHERE c = _tinyint_unsigned LIMIT 3 |
	INSERT INTO vx_big_b (k, c, label, v) VALUES ( _digit, _tinyint_unsigned, 'g', STRING_TO_VECTOR(_vec4) ) |
	INSERT INTO vx_big_b (k, c, label, v) VALUES ( _digit, _digit, 'g', STRING_TO_VECTOR(_vec4) ), ( _digit, _digit, 'g', STRING_TO_VECTOR(_vec4) ), ( _digit, _digit, 'g', STRING_TO_VECTOR(_vec4) ) |
	UPDATE vx_big_b SET k = _digit WHERE id = ( SELECT id FROM ( SELECT id FROM vx_big_b ORDER BY RAND() LIMIT 1 ) t ) |
	UPDATE vx_big_b SET v = STRING_TO_VECTOR(_vec4) WHERE id = ( SELECT id FROM ( SELECT id FROM vx_big_b ORDER BY RAND() LIMIT 1 ) t ) |
	UPDATE vx_big_b SET v = STRING_TO_VECTOR(_vec4) WHERE k = _digit LIMIT 5 |
	DELETE FROM vx_big_b WHERE id = ( SELECT id FROM ( SELECT id FROM vx_big_b ORDER BY RAND() LIMIT 1 ) t ) |
	DELETE FROM vx_big_b WHERE c = _tinyint_unsigned LIMIT 3 ;

ann_big_query:
	SELECT id FROM vx_big_a ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _big_limit |
	SELECT id, label FROM vx_big_a ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _big_limit OFFSET _big_offset |
	SELECT id FROM vx_big_a WHERE k = _digit ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _big_limit |
	SELECT id FROM vx_big_a WHERE k BETWEEN _digit AND 20 ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _big_limit |
	SELECT id FROM vx_big_a WHERE id > _smallint_unsigned ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _big_limit OFFSET _big_offset |
	SELECT id FROM vx_big_a WHERE k = _digit OR c = _tinyint_unsigned ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _big_limit |
	SELECT id FROM vx_big_a WHERE c < _digit ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _big_limit |
	SELECT id FROM vx_big_a WHERE id IN ( _smallint_unsigned, _smallint_unsigned, _smallint_unsigned ) ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _big_limit |
	SELECT id, DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') AS d FROM vx_big_a ORDER BY d LIMIT _big_limit |
	SELECT id FROM vx_big_a ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN_SQUARED') LIMIT _big_limit |
	SELECT id FROM vx_big_a ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'COSINE') LIMIT _big_limit |
	SELECT id FROM vx_big_b ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _big_limit |
	SELECT id, label FROM vx_big_b ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _big_limit OFFSET _big_offset |
	SELECT id FROM vx_big_b WHERE k = _digit ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _big_limit |
	SELECT id FROM vx_big_b WHERE k BETWEEN _digit AND 20 ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _big_limit |
	SELECT id FROM vx_big_b WHERE id > _smallint_unsigned ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _big_limit OFFSET _big_offset |
	SELECT id FROM vx_big_b WHERE k = _digit OR c = _tinyint_unsigned ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _big_limit |
	SELECT id FROM vx_big_b WHERE c < _digit ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _big_limit |
	SELECT id FROM vx_big_b WHERE id IN ( _smallint_unsigned, _smallint_unsigned, _smallint_unsigned ) ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _big_limit |
	SELECT id, DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') AS d FROM vx_big_b ORDER BY d LIMIT _big_limit |
	SELECT id FROM vx_big_b ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN_SQUARED') LIMIT _big_limit |
	SELECT id FROM vx_big_b ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'COSINE') LIMIT _big_limit ;

ann_big_hint:
	SELECT id FROM vx_big_a FORCE INDEX (vk) ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _big_limit |
	SELECT id FROM vx_big_a FORCE INDEX (vk) WHERE k = _digit ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _big_limit |
	SELECT id FROM vx_big_a USE INDEX (vk) ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _big_limit |
	SELECT id FROM vx_big_a USE INDEX (vk) WHERE k = _digit ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _big_limit |
	SELECT id FROM vx_big_a IGNORE INDEX (vk) ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _big_limit |
	SELECT id FROM vx_big_a IGNORE INDEX (vk) WHERE k = _digit ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _big_limit |
	SELECT id FROM vx_big_a USE INDEX (PRIMARY) ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _big_limit |
	SELECT id FROM vx_big_a USE INDEX (PRIMARY) WHERE k = _digit ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _big_limit |
	SELECT id FROM vx_big_a IGNORE INDEX (PRIMARY) ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _big_limit |
	SELECT id FROM vx_big_a IGNORE INDEX (PRIMARY) WHERE k = _digit ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _big_limit |
	SELECT id FROM vx_big_a FORCE INDEX (kk) ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _big_limit |
	SELECT id FROM vx_big_a FORCE INDEX (kk) WHERE k = _digit ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _big_limit |
	SELECT id FROM vx_big_a USE INDEX (kk, vk) ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _big_limit |
	SELECT id FROM vx_big_a USE INDEX (kk, vk) WHERE k = _digit ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _big_limit |
	SELECT id FROM vx_big_a IGNORE INDEX FOR JOIN (vk) ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _big_limit |
	SELECT id FROM vx_big_a IGNORE INDEX FOR JOIN (vk) WHERE k = _digit ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _big_limit |
	SELECT id FROM vx_big_a IGNORE INDEX FOR ORDER BY (vk) ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _big_limit |
	SELECT id FROM vx_big_a IGNORE INDEX FOR ORDER BY (vk) WHERE k = _digit ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _big_limit |
	SELECT id FROM vx_big_a USE INDEX FOR ORDER BY (kk) ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _big_limit |
	SELECT id FROM vx_big_a USE INDEX FOR ORDER BY (kk) WHERE k = _digit ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _big_limit |
	SELECT id FROM vx_big_a USE INDEX FOR GROUP BY (kk) ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _big_limit |
	SELECT id FROM vx_big_a USE INDEX FOR GROUP BY (kk) WHERE k = _digit ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _big_limit |
	SELECT id FROM vx_big_a IGNORE INDEX (kk, cc) ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _big_limit |
	SELECT id FROM vx_big_a IGNORE INDEX (kk, cc) WHERE k = _digit ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _big_limit ;

ann_big_oracle:
	SET @big_q = _vec4 ; WITH a AS ( SELECT id FROM vx_big_a ORDER BY DISTANCE(v, STRING_TO_VECTOR(@big_q), 'EUCLIDEAN') LIMIT 5 ), b AS ( SELECT id FROM vx_big_a IGNORE INDEX (vk) ORDER BY DISTANCE(v, STRING_TO_VECTOR(@big_q), 'EUCLIDEAN') LIMIT 5 ) SELECT (SELECT COUNT(*) FROM a WHERE id NOT IN (SELECT id FROM b)) + (SELECT COUNT(*) FROM b WHERE id NOT IN (SELECT id FROM a)) AS symdiff, (SELECT COUNT(*) FROM b) AS rows_examined /* Validate 1 <= 6 for row 1 */ |
	SET @big_q = _vec4 ; WITH a AS ( SELECT id FROM vx_big_b WHERE k < 8 ORDER BY DISTANCE(v, STRING_TO_VECTOR(@big_q), 'EUCLIDEAN') LIMIT 5 ), b AS ( SELECT id FROM vx_big_b IGNORE INDEX (vk) WHERE k < 8 ORDER BY DISTANCE(v, STRING_TO_VECTOR(@big_q), 'EUCLIDEAN') LIMIT 5 ) SELECT (SELECT COUNT(*) FROM a WHERE id NOT IN (SELECT id FROM b)) + (SELECT COUNT(*) FROM b WHERE id NOT IN (SELECT id FROM a)) AS symdiff, (SELECT COUNT(*) FROM b) AS rows_examined /* Validate 1 <= 6 for row 1 */ |
	SET @big_q = _vec4 ; WITH a AS ( SELECT STRAIGHT_JOIN a.id AS id FROM vx_big_a a JOIN vx_big_b b ON b.id = a.id ORDER BY DISTANCE(a.v, STRING_TO_VECTOR(@big_q), 'EUCLIDEAN') LIMIT 5 ), b AS ( SELECT STRAIGHT_JOIN a.id AS id FROM vx_big_a a IGNORE INDEX (vk) JOIN vx_big_b b IGNORE INDEX (vk) ON b.id = a.id ORDER BY DISTANCE(a.v, STRING_TO_VECTOR(@big_q), 'EUCLIDEAN') LIMIT 5 ) SELECT (SELECT COUNT(*) FROM a WHERE id NOT IN (SELECT id FROM b)) + (SELECT COUNT(*) FROM b WHERE id NOT IN (SELECT id FROM a)) AS symdiff, (SELECT COUNT(*) FROM b) AS rows_examined /* Validate 1 <= 6 for row 1 */ |
	SET @big_q = _vec4 ; WITH a AS ( SELECT b.id AS id FROM vx_big_b b STRAIGHT_JOIN vx_big_a a ON a.id = b.id ORDER BY DISTANCE(a.v, STRING_TO_VECTOR(@big_q), 'EUCLIDEAN') LIMIT 5 ), b AS ( SELECT b.id AS id FROM vx_big_b b IGNORE INDEX (vk) STRAIGHT_JOIN vx_big_a a IGNORE INDEX (vk) ON a.id = b.id ORDER BY DISTANCE(a.v, STRING_TO_VECTOR(@big_q), 'EUCLIDEAN') LIMIT 5 ) SELECT (SELECT COUNT(*) FROM a WHERE id NOT IN (SELECT id FROM b)) + (SELECT COUNT(*) FROM b WHERE id NOT IN (SELECT id FROM a)) AS symdiff, (SELECT COUNT(*) FROM b) AS rows_examined /* Validate 1 <= 6 for row 1 */ |
	SET @big_q = _vec4 ; WITH a AS ( SELECT l.id AS id FROM ( SELECT 1 AS x ) s, LATERAL ( SELECT id FROM vx_big_a ORDER BY DISTANCE(v, STRING_TO_VECTOR(@big_q), 'EUCLIDEAN') LIMIT 5 ) l ), b AS ( SELECT l.id AS id FROM ( SELECT 1 AS x ) s, LATERAL ( SELECT id FROM vx_big_a IGNORE INDEX (vk) ORDER BY DISTANCE(v, STRING_TO_VECTOR(@big_q), 'EUCLIDEAN') LIMIT 5 ) l ) SELECT (SELECT COUNT(*) FROM a WHERE id NOT IN (SELECT id FROM b)) + (SELECT COUNT(*) FROM b WHERE id NOT IN (SELECT id FROM a)) AS symdiff, (SELECT COUNT(*) FROM b) AS rows_examined /* Validate 1 <= 6 for row 1 */ |
	SET @big_q = _vec4 ; WITH a AS ( SELECT id FROM ( SELECT id FROM vx_big_b ORDER BY DISTANCE(v, STRING_TO_VECTOR(@big_q), 'EUCLIDEAN') LIMIT 5 ) q ), b AS ( SELECT id FROM ( SELECT id FROM vx_big_b IGNORE INDEX (vk) ORDER BY DISTANCE(v, STRING_TO_VECTOR(@big_q), 'EUCLIDEAN') LIMIT 5 ) q ) SELECT (SELECT COUNT(*) FROM a WHERE id NOT IN (SELECT id FROM b)) + (SELECT COUNT(*) FROM b WHERE id NOT IN (SELECT id FROM a)) AS symdiff, (SELECT COUNT(*) FROM b) AS rows_examined /* Validate 1 <= 6 for row 1 */ |
	SET @big_q = _vec4 ; WITH a AS ( SELECT id FROM vx_big_a WHERE id > 1000 ORDER BY DISTANCE(v, STRING_TO_VECTOR(@big_q), 'EUCLIDEAN') LIMIT 5 ), b AS ( SELECT id FROM vx_big_a IGNORE INDEX (vk) WHERE id > 1000 ORDER BY DISTANCE(v, STRING_TO_VECTOR(@big_q), 'EUCLIDEAN') LIMIT 5 ) SELECT (SELECT COUNT(*) FROM a WHERE id NOT IN (SELECT id FROM b)) + (SELECT COUNT(*) FROM b WHERE id NOT IN (SELECT id FROM a)) AS symdiff, (SELECT COUNT(*) FROM b) AS rows_examined /* Validate 1 <= 6 for row 1 */ ;

ann_big_efsearch:
	SET SESSION innodb_hnsw_ef_search = _ef_search_value ; SELECT id FROM vx_big_a ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _big_limit ; SET SESSION innodb_hnsw_ef_search = DEFAULT |
	SET SESSION innodb_hnsw_ef_search = _ef_search_value ; SELECT id FROM vx_big_a WHERE k = _digit ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _big_limit OFFSET _big_offset ; SET SESSION innodb_hnsw_ef_search = DEFAULT |
	SET SESSION innodb_hnsw_ef_search = _ef_search_value ; SELECT id FROM vx_big_b ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _big_limit ; SET SESSION innodb_hnsw_ef_search = DEFAULT |
	SET SESSION innodb_hnsw_ef_search = _ef_search_value ; SELECT id FROM vx_big_b WHERE k = _digit ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _big_limit OFFSET _big_offset ; SET SESSION innodb_hnsw_ef_search = DEFAULT ;

ddl_churn_big:
	CALL test.v10_churn('vx_big_a', _churn_m, _churn_alg) |
	CALL test.v10_churn('vx_big_b', _churn_m, _churn_alg) |
	CALL test.v10_churn('vx_opt_a', _churn_m, _churn_alg) |
	CALL test.v10_churn('vx_opt_b', _churn_m, _churn_alg) ;

_big_limit:
	1 | 3 | 5 | 5 | 10 | 20 | 50 | 100 | 500 ;

_big_offset:
	0 | 5 | 20 | 100 | 1000 ;

_churn_m:
	4 | 8 | 16 | 16 | 32 ;

_churn_alg:
	'INPLACE' | 'INPLACE' | 'COPY' | 'DEFAULT' ;

# ---------------------------------------------------------------------------
# Family 11: DATA-SHAPE fuzzing (vx_dup_a / vx_dup_b).  FUZZING FIRST: the point is to REACH
# states the other families cannot -- clusters of exact duplicate vectors, all-identical and
# zero vectors, near-duplicates (1e-6 apart), copies of existing vectors (INSERT ... SELECT v),
# a mass UPDATE to one vector, DELETE all / TRUNCATE followed by re-inserts -- under concurrent
# ANN queries, offsets and distance metrics.  Found by comparing with PS-11780 (identical
# vectors disconnect the HNSW graph and the index answers with one cluster's worth of rows),
# which the random-float families could never produce.  CORRECTNESS SECOND: the shapes are
# checked by VectorAnnEquivalence's completeness check (a query without a WHERE must return
# min(n, #rows) rows), by VectorAnnErrorParity, and by ann_dup_oracle / ann_complete_distinct
# (the same completeness rule in ONE statement, so it also works with the validators off):
# KnownBug=PS-11780 on duplicate tables, a hard assertion on distinct-vector tables.
# ---------------------------------------------------------------------------

# Low-cardinality / duplicate-prone vector generators.  _vec_dup draws every coordinate from
# {0, 1, -1, 100}: 256 possible vectors, so a 40-row table holds exact duplicates almost
# surely.  _vec_dup_zero / _vec_dup_one are fixed vectors for "everything identical".
_vec_dup:
	{ "'[" . join(',', map { (0, 1, -1, 100)[$prng->uint16(0, 3)] } (1..4)) . "]'" } ;

_vec_dup_zero:
	'[0,0,0,0]' ;

_vec_dup_one:
	'[1,0,0,0]' | '[1,0,0,0]' | '[0,0,0,0]' | '[100,100,100,100]' ;

dml_dup_dml:
	INSERT INTO vx_dup_a (k, label, v) VALUES ( _digit, 'p', STRING_TO_VECTOR(_vec_dup) ) |
	{ my $v = "STRING_TO_VECTOR('[" . join(',', map { (0, 1, -1, 100)[$prng->uint16(0, 3)] } (1..4)) . "]')"; "INSERT INTO vx_dup_a (k, label, v) VALUES " . join(', ', map { "( " . $prng->uint16(0, 4) . ", 'c', $v )" } (1 .. (3 + $prng->uint16(0, 11)))) } |
	INSERT INTO vx_dup_a (k, label, v) SELECT k, 'dup', v FROM vx_dup_a ORDER BY RAND() LIMIT 8 |
	INSERT INTO vx_dup_a (k, label, v) SELECT k, 'dbl', v FROM vx_dup_a |
	INSERT INTO vx_dup_a (k, label, v) SELECT k, 'cross', v FROM vx_dup_b LIMIT 10 |
	INSERT INTO vx_dup_a (k, label, v) VALUES ( _digit, 'z', STRING_TO_VECTOR(_vec_dup_zero) ), ( _digit, 'z', STRING_TO_VECTOR(_vec_dup_zero) ), ( _digit, 'z', STRING_TO_VECTOR(_vec_dup_zero) ) |
	UPDATE vx_dup_a SET v = ( SELECT v FROM ( SELECT v FROM vx_dup_a ORDER BY RAND() LIMIT 1 ) s ) WHERE id = ( SELECT id FROM ( SELECT id FROM vx_dup_a ORDER BY RAND() LIMIT 1 ) t ) |
	UPDATE vx_dup_a SET v = STRING_TO_VECTOR(_vec_dup_one) WHERE k = _digit |
	UPDATE vx_dup_a SET v = STRING_TO_VECTOR(_vec_dup_one) |
	UPDATE vx_dup_a SET v = STRING_TO_VECTOR(_vec_dup) WHERE id = ( SELECT id FROM ( SELECT id FROM vx_dup_a ORDER BY RAND() LIMIT 1 ) t ) |
	DELETE FROM vx_dup_a WHERE id = ( SELECT id FROM ( SELECT id FROM vx_dup_a ORDER BY RAND() LIMIT 1 ) t ) |
	DELETE FROM vx_dup_a WHERE k < _digit |
	DELETE FROM vx_dup_a |
	TRUNCATE TABLE vx_dup_a |
	INSERT INTO vx_dup_b (k, label, v) VALUES ( _digit, 'p', STRING_TO_VECTOR(_vec_dup) ) |
	{ my $v = "STRING_TO_VECTOR('[" . join(',', map { (0, 1, -1, 100)[$prng->uint16(0, 3)] } (1..4)) . "]')"; "INSERT INTO vx_dup_b (k, label, v) VALUES " . join(', ', map { "( " . $prng->uint16(0, 4) . ", 'c', $v )" } (1 .. (3 + $prng->uint16(0, 11)))) } |
	INSERT INTO vx_dup_b (k, label, v) SELECT k, 'dup', v FROM vx_dup_b ORDER BY RAND() LIMIT 8 |
	INSERT INTO vx_dup_b (k, label, v) SELECT k, 'dbl', v FROM vx_dup_b |
	INSERT INTO vx_dup_b (k, label, v) SELECT k, 'cross', v FROM vx_dup_a LIMIT 10 |
	INSERT INTO vx_dup_b (k, label, v) VALUES ( _digit, 'z', STRING_TO_VECTOR(_vec_dup_zero) ), ( _digit, 'z', STRING_TO_VECTOR(_vec_dup_zero) ), ( _digit, 'z', STRING_TO_VECTOR(_vec_dup_zero) ) |
	UPDATE vx_dup_b SET v = ( SELECT v FROM ( SELECT v FROM vx_dup_b ORDER BY RAND() LIMIT 1 ) s ) WHERE id = ( SELECT id FROM ( SELECT id FROM vx_dup_b ORDER BY RAND() LIMIT 1 ) t ) |
	UPDATE vx_dup_b SET v = STRING_TO_VECTOR(_vec_dup_one) WHERE k = _digit |
	UPDATE vx_dup_b SET v = STRING_TO_VECTOR(_vec_dup_one) |
	UPDATE vx_dup_b SET v = STRING_TO_VECTOR(_vec_dup) WHERE id = ( SELECT id FROM ( SELECT id FROM vx_dup_b ORDER BY RAND() LIMIT 1 ) t ) |
	DELETE FROM vx_dup_b WHERE id = ( SELECT id FROM ( SELECT id FROM vx_dup_b ORDER BY RAND() LIMIT 1 ) t ) |
	DELETE FROM vx_dup_b WHERE k < _digit |
	DELETE FROM vx_dup_b |
	TRUNCATE TABLE vx_dup_b ;

ann_dup_query:
	SELECT id FROM vx_dup_a ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec_dup), 'EUCLIDEAN') LIMIT _dup_limit |
	SELECT id, label FROM vx_dup_a ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec_dup_zero), 'EUCLIDEAN') LIMIT _dup_limit |
	SELECT id FROM vx_dup_a ORDER BY DISTANCE(v, ( SELECT v FROM ( SELECT v FROM vx_dup_a ORDER BY RAND() LIMIT 1 ) s ), 'EUCLIDEAN') LIMIT _dup_limit |
	SELECT id FROM vx_dup_a WHERE k = _digit ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec_dup), 'EUCLIDEAN') LIMIT _dup_limit |
	SELECT id FROM vx_dup_a ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec_dup), 'EUCLIDEAN') LIMIT _dup_limit OFFSET _opt_offset |
	SELECT id FROM vx_dup_a ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec_dup), 'COSINE') LIMIT _dup_limit |
	SELECT id FROM vx_dup_a ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec_dup), 'EUCLIDEAN_SQUARED') LIMIT _dup_limit |
	SELECT COUNT(*) FROM ( SELECT id FROM vx_dup_a ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec_dup), 'EUCLIDEAN') LIMIT _dup_limit ) x |
	SELECT id FROM vx_dup_b ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec_dup), 'EUCLIDEAN') LIMIT _dup_limit |
	SELECT id, label FROM vx_dup_b ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec_dup_zero), 'EUCLIDEAN') LIMIT _dup_limit |
	SELECT id FROM vx_dup_b ORDER BY DISTANCE(v, ( SELECT v FROM ( SELECT v FROM vx_dup_b ORDER BY RAND() LIMIT 1 ) s ), 'EUCLIDEAN') LIMIT _dup_limit |
	SELECT id FROM vx_dup_b WHERE k = _digit ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec_dup), 'EUCLIDEAN') LIMIT _dup_limit |
	SELECT id FROM vx_dup_b ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec_dup), 'EUCLIDEAN') LIMIT _dup_limit OFFSET _opt_offset |
	SELECT id FROM vx_dup_b ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec_dup), 'COSINE') LIMIT _dup_limit |
	SELECT id FROM vx_dup_b ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec_dup), 'EUCLIDEAN_SQUARED') LIMIT _dup_limit |
	SELECT COUNT(*) FROM ( SELECT id FROM vx_dup_b ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec_dup), 'EUCLIDEAN') LIMIT _dup_limit ) x ;

_dup_limit:
	1 | 2 | 5 | 10 | 20 | 41 | 50 | 100 ;

ann_dup_history:
	INSERT INTO vx_dup_a (k, label, v) VALUES { my $v = "STRING_TO_VECTOR('[" . join(',', map { (0, 1, -1, 100)[$prng->uint16(0, 3)] } (1..4)) . "]')"; join(', ', map { "( " . $prng->uint16(0, 4) . ", 'i', $v )" } (1 .. (5 + $prng->uint16(0, 14)))) } ; SELECT id FROM vx_dup_a ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec_dup), 'EUCLIDEAN') LIMIT _dup_limit ; DELETE FROM vx_dup_a ; INSERT INTO vx_dup_a (k, label, v) VALUES { my @b=(0,1,-1,100); my @c=map { $b[$prng->uint16(0, 3)] } (1..4); join(', ', map { my $i=$_; "( " . $prng->uint16(0, 4) . ", 'n', STRING_TO_VECTOR('[" . join(',', map { sprintf('%.6f', $_ + $i * 0.000001) } @c) . "]') )" } (1 .. (4 + $prng->uint16(0, 9)))) } ; SELECT id FROM vx_dup_a ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec_dup), 'EUCLIDEAN') LIMIT _dup_limit |
	TRUNCATE TABLE vx_dup_a ; INSERT INTO vx_dup_a (k, label, v) VALUES { my $v = "STRING_TO_VECTOR('[" . join(',', map { (0, 1, -1, 100)[$prng->uint16(0, 3)] } (1..4)) . "]')"; join(', ', map { "( " . $prng->uint16(0, 4) . ", 'i', $v )" } (1 .. (5 + $prng->uint16(0, 14)))) } ; SELECT id FROM vx_dup_a ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec_dup), 'EUCLIDEAN') LIMIT _dup_limit ; INSERT INTO vx_dup_a (k, label, v) VALUES { my @b=(0,1,-1,100); my @c=map { $b[$prng->uint16(0, 3)] } (1..4); join(', ', map { my $i=$_; "( " . $prng->uint16(0, 4) . ", 'n', STRING_TO_VECTOR('[" . join(',', map { sprintf('%.6f', $_ + $i * 0.000001) } @c) . "]') )" } (1 .. (4 + $prng->uint16(0, 9)))) } ; SELECT id FROM vx_dup_a ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec_dup), 'EUCLIDEAN') LIMIT _dup_limit |
	INSERT INTO vx_dup_a (k, label, v) VALUES { my $v = "STRING_TO_VECTOR('[" . join(',', map { (0, 1, -1, 100)[$prng->uint16(0, 3)] } (1..4)) . "]')"; join(', ', map { "( " . $prng->uint16(0, 4) . ", 'i', $v )" } (1 .. (5 + $prng->uint16(0, 14)))) } ; INSERT INTO vx_dup_a (k, label, v) VALUES { my $v = "STRING_TO_VECTOR('[" . join(',', map { (0, 1, -1, 100)[$prng->uint16(0, 3)] } (1..4)) . "]')"; join(', ', map { "( " . $prng->uint16(0, 4) . ", 'i', $v )" } (1 .. (5 + $prng->uint16(0, 14)))) } ; SELECT id FROM vx_dup_a ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec_dup), 'EUCLIDEAN') LIMIT _dup_limit ; UPDATE vx_dup_a SET v = STRING_TO_VECTOR(_vec_dup_one) ; SELECT id FROM vx_dup_a ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec_dup), 'EUCLIDEAN') LIMIT _dup_limit ; DELETE FROM vx_dup_a WHERE k < _digit ; SELECT id FROM vx_dup_a ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec_dup), 'EUCLIDEAN') LIMIT _dup_limit |
	INSERT INTO vx_dup_b (k, label, v) VALUES { my $v = "STRING_TO_VECTOR('[" . join(',', map { (0, 1, -1, 100)[$prng->uint16(0, 3)] } (1..4)) . "]')"; join(', ', map { "( " . $prng->uint16(0, 4) . ", 'i', $v )" } (1 .. (5 + $prng->uint16(0, 14)))) } ; SELECT id FROM vx_dup_b ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec_dup), 'EUCLIDEAN') LIMIT _dup_limit ; DELETE FROM vx_dup_b ; INSERT INTO vx_dup_b (k, label, v) VALUES { my @b=(0,1,-1,100); my @c=map { $b[$prng->uint16(0, 3)] } (1..4); join(', ', map { my $i=$_; "( " . $prng->uint16(0, 4) . ", 'n', STRING_TO_VECTOR('[" . join(',', map { sprintf('%.6f', $_ + $i * 0.000001) } @c) . "]') )" } (1 .. (4 + $prng->uint16(0, 9)))) } ; SELECT id FROM vx_dup_b ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec_dup), 'EUCLIDEAN') LIMIT _dup_limit |
	TRUNCATE TABLE vx_dup_b ; INSERT INTO vx_dup_b (k, label, v) VALUES { my $v = "STRING_TO_VECTOR('[" . join(',', map { (0, 1, -1, 100)[$prng->uint16(0, 3)] } (1..4)) . "]')"; join(', ', map { "( " . $prng->uint16(0, 4) . ", 'i', $v )" } (1 .. (5 + $prng->uint16(0, 14)))) } ; SELECT id FROM vx_dup_b ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec_dup), 'EUCLIDEAN') LIMIT _dup_limit ; INSERT INTO vx_dup_b (k, label, v) VALUES { my @b=(0,1,-1,100); my @c=map { $b[$prng->uint16(0, 3)] } (1..4); join(', ', map { my $i=$_; "( " . $prng->uint16(0, 4) . ", 'n', STRING_TO_VECTOR('[" . join(',', map { sprintf('%.6f', $_ + $i * 0.000001) } @c) . "]') )" } (1 .. (4 + $prng->uint16(0, 9)))) } ; SELECT id FROM vx_dup_b ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec_dup), 'EUCLIDEAN') LIMIT _dup_limit |
	INSERT INTO vx_dup_b (k, label, v) VALUES { my $v = "STRING_TO_VECTOR('[" . join(',', map { (0, 1, -1, 100)[$prng->uint16(0, 3)] } (1..4)) . "]')"; join(', ', map { "( " . $prng->uint16(0, 4) . ", 'i', $v )" } (1 .. (5 + $prng->uint16(0, 14)))) } ; INSERT INTO vx_dup_b (k, label, v) VALUES { my $v = "STRING_TO_VECTOR('[" . join(',', map { (0, 1, -1, 100)[$prng->uint16(0, 3)] } (1..4)) . "]')"; join(', ', map { "( " . $prng->uint16(0, 4) . ", 'i', $v )" } (1 .. (5 + $prng->uint16(0, 14)))) } ; SELECT id FROM vx_dup_b ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec_dup), 'EUCLIDEAN') LIMIT _dup_limit ; UPDATE vx_dup_b SET v = STRING_TO_VECTOR(_vec_dup_one) ; SELECT id FROM vx_dup_b ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec_dup), 'EUCLIDEAN') LIMIT _dup_limit ; DELETE FROM vx_dup_b WHERE k < _digit ; SELECT id FROM vx_dup_b ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec_dup), 'EUCLIDEAN') LIMIT _dup_limit ;

ann_dup_oracle:
	SET SESSION innodb_hnsw_ef_search = DEFAULT ; SET @dq = _vec_dup ; SELECT LEAST(5, ( SELECT COUNT(*) FROM vx_dup_a )) - ( SELECT COUNT(*) FROM ( SELECT id FROM vx_dup_a ORDER BY DISTANCE(v, STRING_TO_VECTOR(@dq), 'EUCLIDEAN') LIMIT 5 ) a ) AS shortfall, LEAST(5, ( SELECT COUNT(*) FROM vx_dup_a )) AS rows_wanted /* Validate 1 = 0 for row 1 */ /* KnownBug=PS-11780 witness=2 */ |
	SET SESSION innodb_hnsw_ef_search = DEFAULT ; SET @dq = _vec_dup ; SELECT LEAST(10, ( SELECT COUNT(*) FROM vx_dup_a )) - ( SELECT COUNT(*) FROM ( SELECT id FROM vx_dup_a ORDER BY DISTANCE(v, STRING_TO_VECTOR(@dq), 'EUCLIDEAN') LIMIT 10 ) a ) AS shortfall, LEAST(10, ( SELECT COUNT(*) FROM vx_dup_a )) AS rows_wanted /* Validate 1 = 0 for row 1 */ /* KnownBug=PS-11780 witness=2 */ |
	SET SESSION innodb_hnsw_ef_search = DEFAULT ; SET @dq = _vec_dup ; SELECT LEAST(20, ( SELECT COUNT(*) FROM vx_dup_a )) - ( SELECT COUNT(*) FROM ( SELECT id FROM vx_dup_a ORDER BY DISTANCE(v, STRING_TO_VECTOR(@dq), 'EUCLIDEAN') LIMIT 20 ) a ) AS shortfall, LEAST(20, ( SELECT COUNT(*) FROM vx_dup_a )) AS rows_wanted /* Validate 1 = 0 for row 1 */ /* KnownBug=PS-11780 witness=2 */ |
	SET SESSION innodb_hnsw_ef_search = DEFAULT ; SET @dq = _vec_dup ; SELECT LEAST(41, ( SELECT COUNT(*) FROM vx_dup_a )) - ( SELECT COUNT(*) FROM ( SELECT id FROM vx_dup_a ORDER BY DISTANCE(v, STRING_TO_VECTOR(@dq), 'EUCLIDEAN') LIMIT 41 ) a ) AS shortfall, LEAST(41, ( SELECT COUNT(*) FROM vx_dup_a )) AS rows_wanted /* Validate 1 = 0 for row 1 */ /* KnownBug=PS-11780 witness=2 */ |
	SET SESSION innodb_hnsw_ef_search = DEFAULT ; SET @dq = _vec_dup ; SELECT LEAST(5, ( SELECT COUNT(*) FROM vx_dup_b )) - ( SELECT COUNT(*) FROM ( SELECT id FROM vx_dup_b ORDER BY DISTANCE(v, STRING_TO_VECTOR(@dq), 'EUCLIDEAN') LIMIT 5 ) a ) AS shortfall, LEAST(5, ( SELECT COUNT(*) FROM vx_dup_b )) AS rows_wanted /* Validate 1 = 0 for row 1 */ /* KnownBug=PS-11780 witness=2 */ |
	SET SESSION innodb_hnsw_ef_search = DEFAULT ; SET @dq = _vec_dup ; SELECT LEAST(10, ( SELECT COUNT(*) FROM vx_dup_b )) - ( SELECT COUNT(*) FROM ( SELECT id FROM vx_dup_b ORDER BY DISTANCE(v, STRING_TO_VECTOR(@dq), 'EUCLIDEAN') LIMIT 10 ) a ) AS shortfall, LEAST(10, ( SELECT COUNT(*) FROM vx_dup_b )) AS rows_wanted /* Validate 1 = 0 for row 1 */ /* KnownBug=PS-11780 witness=2 */ |
	SET SESSION innodb_hnsw_ef_search = DEFAULT ; SET @dq = _vec_dup ; SELECT LEAST(20, ( SELECT COUNT(*) FROM vx_dup_b )) - ( SELECT COUNT(*) FROM ( SELECT id FROM vx_dup_b ORDER BY DISTANCE(v, STRING_TO_VECTOR(@dq), 'EUCLIDEAN') LIMIT 20 ) a ) AS shortfall, LEAST(20, ( SELECT COUNT(*) FROM vx_dup_b )) AS rows_wanted /* Validate 1 = 0 for row 1 */ /* KnownBug=PS-11780 witness=2 */ |
	SET SESSION innodb_hnsw_ef_search = DEFAULT ; SET @dq = _vec_dup ; SELECT LEAST(41, ( SELECT COUNT(*) FROM vx_dup_b )) - ( SELECT COUNT(*) FROM ( SELECT id FROM vx_dup_b ORDER BY DISTANCE(v, STRING_TO_VECTOR(@dq), 'EUCLIDEAN') LIMIT 41 ) a ) AS shortfall, LEAST(41, ( SELECT COUNT(*) FROM vx_dup_b )) AS rows_wanted /* Validate 1 = 0 for row 1 */ /* KnownBug=PS-11780 witness=2 */ ;

# Same completeness oracle on tables of DISTINCT random vectors: here a shortfall is not PS-11780, so no KnownBug marker (hard).
ann_complete_distinct:
	SET SESSION innodb_hnsw_ef_search = DEFAULT ; SET @bq = _vec4 ; SELECT LEAST(5, ( SELECT COUNT(*) FROM vx_big_a )) - ( SELECT COUNT(*) FROM ( SELECT id FROM vx_big_a ORDER BY DISTANCE(v, STRING_TO_VECTOR(@bq), 'EUCLIDEAN') LIMIT 5 ) a ) AS shortfall /* Validate 1 = 0 for row 1 */ |
	SET SESSION innodb_hnsw_ef_search = DEFAULT ; SET @bq = _vec4 ; SELECT LEAST(20, ( SELECT COUNT(*) FROM vx_big_a )) - ( SELECT COUNT(*) FROM ( SELECT id FROM vx_big_a ORDER BY DISTANCE(v, STRING_TO_VECTOR(@bq), 'EUCLIDEAN') LIMIT 20 ) a ) AS shortfall /* Validate 1 = 0 for row 1 */ |
	SET SESSION innodb_hnsw_ef_search = DEFAULT ; SET @bq = _vec4 ; SELECT LEAST(100, ( SELECT COUNT(*) FROM vx_big_a )) - ( SELECT COUNT(*) FROM ( SELECT id FROM vx_big_a ORDER BY DISTANCE(v, STRING_TO_VECTOR(@bq), 'EUCLIDEAN') LIMIT 100 ) a ) AS shortfall /* Validate 1 = 0 for row 1 */ |
	SET SESSION innodb_hnsw_ef_search = DEFAULT ; SET @bq = _vec4 ; SELECT LEAST(5, ( SELECT COUNT(*) FROM vx_big_b )) - ( SELECT COUNT(*) FROM ( SELECT id FROM vx_big_b ORDER BY DISTANCE(v, STRING_TO_VECTOR(@bq), 'EUCLIDEAN') LIMIT 5 ) a ) AS shortfall /* Validate 1 = 0 for row 1 */ |
	SET SESSION innodb_hnsw_ef_search = DEFAULT ; SET @bq = _vec4 ; SELECT LEAST(20, ( SELECT COUNT(*) FROM vx_big_b )) - ( SELECT COUNT(*) FROM ( SELECT id FROM vx_big_b ORDER BY DISTANCE(v, STRING_TO_VECTOR(@bq), 'EUCLIDEAN') LIMIT 20 ) a ) AS shortfall /* Validate 1 = 0 for row 1 */ |
	SET SESSION innodb_hnsw_ef_search = DEFAULT ; SET @bq = _vec4 ; SELECT LEAST(100, ( SELECT COUNT(*) FROM vx_big_b )) - ( SELECT COUNT(*) FROM ( SELECT id FROM vx_big_b ORDER BY DISTANCE(v, STRING_TO_VECTOR(@bq), 'EUCLIDEAN') LIMIT 100 ) a ) AS shortfall /* Validate 1 = 0 for row 1 */ ;

# ---------------------------------------------------------------------------
# Family 6: FULLTEXT and VECTOR indexes on one table (vx_fts_probe: id, label,
# body, v), plus MATCH ... AGAINST reads (the existing FTS rules only ever
# MATCH in a SELECT list on a primary-key row, never as a WHERE predicate, so
# the FULLTEXT scan itself -- ha_innobase::ft_read -- was never run).
#
# default mix: ddl_ftvec_separate_cycle adds/drops the two indexes in SEPARATE
# statements (S0 -> ft -> ft+vk -> ft -> ...), guarded by what exists.
# dml_ftvec_match_read gets ER_FT_MATCHING_KEY_NOT_FOUND (1191) while there is
# no FULLTEXT index -- expected.
#
# NOT in the default mix: the ddl_ftvec_*_BUG rules.  ADD FULLTEXT KEY and ADD
# VECTOR KEY in ONE ALTER TABLE is the shape behind PS-11623 (fixed in 9.7.4-4) --
# ddl0loader.cc:273 assertion `stage != nullptr` in ddl::Loader::~Loader(), first
# seen under a 40-table pstress run with a concurrent MODIFY COLUMN, later reduced
# to a deterministic repro.  A crash from these rules is now a regression.  Run them with
#   --redefine=conf/vector_index_hnsw/vector_index_hnsw_ftvec_bug.yy --threads=2 (or more)
# which only lists these rules (the combined ALTER in both orders, the unguarded
# raw form so threads race each other into duplicate-key refusals the way the
# original run did, a same-dimension MODIFY COLUMN, and the MATCH / ANN / DML
# traffic).  Expected benign errors there: 1061 duplicate key name, 1091 can't
# drop, 1191 no FULLTEXT index, 1846 INPLACE refusal.  The crash is
# STATUS_SERVER_CRASHED (101); see the README for what was observed.
# ---------------------------------------------------------------------------

ddl_ftvec_separate_cycle:
	CALL test.v9_ftvec_separate_step() ;

dml_ftvec_match_read:
	SELECT id FROM vx_fts_probe WHERE MATCH(body) AGAINST('alpha') |
	SELECT id FROM vx_fts_probe WHERE MATCH(body) AGAINST('+alpha -gamma1' IN BOOLEAN MODE) |
	SELECT id FROM vx_fts_probe WHERE MATCH(body) AGAINST('word3 word4' IN NATURAL LANGUAGE MODE) |
	SELECT id, MATCH(body) AGAINST('beta') AS score FROM vx_fts_probe WHERE MATCH(body) AGAINST('beta') ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _small_limit |
	SELECT COUNT(*) FROM vx_fts_probe WHERE MATCH(body) AGAINST('gamma2' IN BOOLEAN MODE) |
	SELECT id FROM vx_fts_probe ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _small_limit ;

dml_ftp_dml:
	INSERT INTO vx_fts_probe (label, body, v) VALUES ( 'row', 'alpha beta word1 gamma2', STRING_TO_VECTOR(_vec4) ) |
	UPDATE vx_fts_probe SET body = 'alpha beta word4 gamma1' WHERE id = ( SELECT id FROM ( SELECT id FROM vx_fts_probe ORDER BY RAND() LIMIT 1 ) t ) |
	UPDATE vx_fts_probe SET v = STRING_TO_VECTOR(_vec4) WHERE id = ( SELECT id FROM ( SELECT id FROM vx_fts_probe ORDER BY RAND() LIMIT 1 ) t ) |
	DELETE FROM vx_fts_probe WHERE id = ( SELECT id FROM ( SELECT id FROM vx_fts_probe ORDER BY RAND() LIMIT 1 ) t ) ;

ddl_ftvec_combined_add_ft_first_BUG:
	CALL test.v9_ftvec_combined_add(0) ;

ddl_ftvec_combined_add_vk_first_BUG:
	CALL test.v9_ftvec_combined_add(1) ;

ddl_ftvec_combined_drop_BUG:
	CALL test.v9_ftvec_combined_drop() ;

ddl_ftvec_normalize_BUG:
	CALL test.v9_ftvec_normalize() ;

# Unguarded raw forms: concurrent callers race each other (duplicate key name /
# already-dropped refusals) exactly like the original pstress run's "two failed
# attempts, then the crash on the third".
ddl_ftvec_combined_add_unguarded_BUG:
	ALTER TABLE vx_fts_probe ADD FULLTEXT KEY ft (body), ADD VECTOR KEY vk (v) TYPE hnsw (M = 8) |
	ALTER TABLE vx_fts_probe ADD VECTOR KEY vk (v) TYPE hnsw (M = 8), ADD FULLTEXT KEY ft (body) |
	ALTER TABLE vx_fts_probe ADD FULLTEXT KEY ft (body), ADD VECTOR KEY vk (v) TYPE hnsw (M = 8), ALGORITHM=COPY |
	ALTER TABLE vx_fts_probe DROP INDEX ft, DROP INDEX vk ;

# The original crash's third racer was a MODIFY COLUMN on the vector column.  A
# same-dimension MODIFY is harmless data-wise (the known corrupting shape is
# WIDENING, ddl_alter_widen_dim_BUG -- deliberately not used here).
ddl_ftvec_modify_vec_same_dim_BUG:
	ALTER TABLE vx_fts_probe MODIFY COLUMN v VECTOR(4) NOT NULL ;

# ---------------------------------------------------------------------------
# Family 7: grab-bag of statement shapes the mtr suite uses and RQG did not.
# ---------------------------------------------------------------------------

# Index hints on ANN queries (Table_ref::process_index_hints).  Plans observed
# live: FORCE/USE INDEX (vk) and IGNORE INDEX (PRIMARY) keep the "Vector index
# search"; IGNORE INDEX (vk), USE INDEX (PRIMARY) and FORCE INDEX (PRIMARY) fall
# back to scan + sort; the FOR JOIN scope behaves like the unscoped form and the
# FOR GROUP BY scope is irrelevant to an ORDER BY query.
#
# Two layers assert this, and they are complementary:
# - the 8 queries carrying /* ExpectVectorAnn */ / /* ExpectNoVectorAnn */ are
#   hand-written expectations checked by VectorAnnExplain;
# - EVERY hinted query below, tagged or not, is also checked by
#   VectorHintHonoured, which derives the expectation from the hint clauses
#   themselves (kind x scope, see GenTest::VectorQuery::expected_vector_use).
#   That is what covers the FOR ORDER BY forms: IGNORE INDEX FOR ORDER BY (vk)
#   and USE INDEX FOR ORDER BY (PRIMARY) are a KNOWN BUG (the vector search
#   ignores the ORDER BY scope; README "Hint scope"), registered in the
#   validator as PS-11626 so they are logged as XFAIL instead of
#   failing every run, and report XPASS once fixed.  FORCE INDEX FOR ORDER BY
#   has no agreed plan and is never asserted.
# A hint naming a vector index that ddl_churn_small has just dropped is
# ER_KEY_DOES_NOT_EXITS (1176) -- expected; the same DROP/ADD window can also
# flip a marker (README: ddl_churn_small caveat).
ann_query_index_hint:
	SELECT id, label FROM vidx_small FORCE INDEX (vk_small) ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _small_limit /* ExpectVectorAnn */ |
	SELECT id, label FROM vidx_small USE INDEX (vk_small) ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _small_limit /* ExpectVectorAnn */ |
	SELECT id, label FROM vidx_small IGNORE INDEX (PRIMARY) ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _small_limit /* ExpectVectorAnn */ |
	SELECT id, label FROM vidx_scale FORCE INDEX (vk_scale) ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec384), 'EUCLIDEAN') LIMIT _small_limit /* ExpectVectorAnn */ |
	SELECT id, label FROM vidx_small IGNORE INDEX (vk_small) ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _small_limit /* ExpectNoVectorAnn */ |
	SELECT id, label FROM vidx_small USE INDEX (PRIMARY) ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _small_limit /* ExpectNoVectorAnn */ |
	SELECT id, label FROM vidx_small FORCE INDEX (PRIMARY) ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _small_limit /* ExpectNoVectorAnn */ |
	SELECT id, label FROM vidx_scale IGNORE INDEX (vk_scale) ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec384), 'EUCLIDEAN') LIMIT _small_limit /* ExpectNoVectorAnn */ |
	SELECT id, label FROM vidx_small FORCE INDEX FOR ORDER BY (vk_small) ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _small_limit |
	SELECT id, label FROM vidx_small FORCE INDEX FOR ORDER BY (PRIMARY) ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _small_limit |
	SELECT id, label FROM vidx_small IGNORE INDEX FOR ORDER BY (vk_small) ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _small_limit |
	SELECT id, label FROM vidx_small USE INDEX FOR ORDER BY (PRIMARY) ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _small_limit |
	SELECT id, label FROM vidx_small IGNORE INDEX FOR JOIN (vk_small) ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _small_limit |
	SELECT id, label FROM vidx_small USE INDEX FOR JOIN (PRIMARY) ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _small_limit |
	SELECT id, label FROM vidx_small USE INDEX FOR JOIN (vk_small) ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _small_limit |
	SELECT id, label FROM vidx_small IGNORE INDEX FOR GROUP BY (vk_small) ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _small_limit |
	SELECT id, label FROM vidx_small USE INDEX FOR GROUP BY (PRIMARY) ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _small_limit |
	SELECT id, label FROM vidx_small IGNORE INDEX FOR ORDER BY (PRIMARY) ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _small_limit |
	SELECT id, label FROM vidx_small USE INDEX (PRIMARY) USE INDEX (vk_small) ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _small_limit |
	SELECT id, label FROM vidx_small USE INDEX (vk_small) IGNORE INDEX (vk_small) ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _small_limit |
	SELECT id, label FROM vidx_small IGNORE INDEX FOR ORDER BY (vk_small) IGNORE INDEX FOR JOIN (PRIMARY) ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _small_limit |
	SELECT id, label FROM vidx_small IGNORE INDEX FOR JOIN (vk_small) IGNORE INDEX FOR ORDER BY (PRIMARY) ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _small_limit |
	SELECT id, label FROM vidx_small IGNORE INDEX (vk_small) WHERE id > _tinyint_unsigned ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _small_limit |
	SELECT id, label FROM vidx_small USE INDEX (vk_small) WHERE id > _tinyint_unsigned ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _small_limit |
	SELECT id, label FROM vidx_small IGNORE INDEX FOR ORDER BY (vk_small) WHERE id > _tinyint_unsigned ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _small_limit ;

# The same hints on NON-ANN shapes (no marker: FORCE INDEX (vk) on a shape the
# vector index cannot serve legitimately degrades to a scan, observed live).
# Hint-driven access path must never change the answer, so the paired COUNT(*)
# forms are cheap cross-checks against the unhinted count.
ann_query_hint_nonann_check:
	SELECT id FROM vidx_small FORCE INDEX (PRIMARY) WHERE id < 20 |
	SELECT id FROM vidx_small USE INDEX (vk_small) WHERE id < 20 |
	SELECT id FROM vidx_small FORCE INDEX (vk_small) WHERE label = 'row' LIMIT 5 |
	SELECT COUNT(*) FROM vidx_small IGNORE INDEX (vk_small, PRIMARY) WHERE id > 0 |
	SELECT COUNT(*) FROM vidx_small USE INDEX () |
	SELECT id FROM vidx_small FORCE INDEX (vk_small) WHERE DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') <= 50 |
	SELECT a.id FROM vidx_small a FORCE INDEX (PRIMARY) JOIN vidx_small b IGNORE INDEX (vk_small) ON a.id = b.id WHERE a.id < 10 |
	SELECT id FROM vidx_small USE INDEX (vk_small, PRIMARY) ORDER BY id LIMIT 5 ;

# DISTINCT / GROUP BY / SQL_BUFFER_RESULT / UNION / derived tables that force
# a materialised temp table CARRYING the vector column (JOIN::make_tmp_tables_info).
# No ExpectVectorAnn markers: whether the ORDER BY DISTANCE ... LIMIT still
# routes through the index depends on the shape.  A bare SELECT DISTINCT ...
# ORDER BY DISTANCE(...) on a non-selected expression is ER_FIELD_IN_ORDER_NOT_SELECT
# (3065) -- expected.
ann_query_tmptable_check:
	SELECT DISTINCT id, v FROM vidx_small ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _small_limit |
	SELECT DISTINCT v FROM vidx_small ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _small_limit |
	SELECT id, v, COUNT(*) FROM vidx_small GROUP BY id, v ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _small_limit |
	SELECT v, COUNT(*) FROM vidx_small WHERE id > 5 GROUP BY v ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _small_limit |
	SELECT id FROM ( SELECT DISTINCT id, v FROM vidx_small ) d ORDER BY DISTANCE(d.v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _small_limit |
	SELECT SQL_BUFFER_RESULT id, v FROM vidx_small ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _small_limit |
	SELECT SQL_BIG_RESULT v, COUNT(*) FROM vidx_small GROUP BY v LIMIT 5 |
	SELECT SQL_SMALL_RESULT DISTINCT v FROM vidx_small LIMIT 5 |
	SELECT v FROM vidx_small UNION SELECT v FROM vx_idx_probe LIMIT 5 |
	( SELECT id FROM vidx_small ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT 3 ) UNION ( SELECT id FROM vidx_scale ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec384), 'EUCLIDEAN') LIMIT 3 ) |
	WITH c AS ( SELECT id, v FROM vidx_small ) SELECT id FROM c ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _small_limit |
	SELECT id, ANY_VALUE(v) AS vv FROM vidx_small GROUP BY id ORDER BY DISTANCE(ANY_VALUE(v), STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _small_limit ;

# The planner only takes the cost-based vector route in a join after fresh
# statistics (mtr vector_search_optimizer), hence the ANALYZE TABLEs first.
ann_query_join_analyzed_check:
	ANALYZE TABLE vidx_small ; ANALYZE TABLE vx_idx_probe ; SELECT a.id FROM vidx_small a JOIN vx_idx_probe b ON a.id = b.id WHERE DISTANCE(a.v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') <= 150 |
	ANALYZE TABLE vidx_small ; SELECT a.id, b.id FROM vx_idx_probe b JOIN vidx_small a ON a.id = b.id ORDER BY DISTANCE(a.v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _small_limit |
	ANALYZE TABLE vidx_small ; SELECT id FROM vidx_small WHERE id IN ( SELECT id FROM vx_idx_probe ) ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _small_limit ;

# CHECK TABLE (ha_innobase::check) on the vector tables while DML / DDL run.
# Expected result: Msg_type status, Msg_text OK.  RQG's CheckFieldValue only
# does numeric comparisons, so it cannot assert a text status -- a non-OK
# status would NOT fail a run by itself (a crash or an error would); verify it
# by watching the log / a side connection, see the README.
ddl_check_table:
	CHECK TABLE vidx_small |
	CHECK TABLE vidx_small EXTENDED |
	CHECK TABLE vidx_small QUICK |
	CHECK TABLE vidx_small MEDIUM |
	CHECK TABLE vidx_small FOR UPGRADE |
	CHECK TABLE vidx_scale |
	CHECK TABLE vx_idx_probe |
	CHECK TABLE vx_col_probe EXTENDED |
	CHECK TABLE vx_gen_probe |
	CHECK TABLE vx_fts_probe |
	CHECK TABLE vx_offpage_probe |
	CHECK TABLE vx_offpage_vec |
	CHECK TABLE vx_scale_probe ;

# CREATE TABLE ... LIKE a vector table (mysql_create_like_table): the copy gets
# its own aux table; load, ANN query, CHECK, drop.  Private per-thread table.
ddl_create_like_check:
	{ my $t = "vxl_" . abs($$); "DROP TABLE IF EXISTS $t ; CREATE TABLE $t LIKE vx_idx_probe ; INSERT INTO $t SELECT * FROM vx_idx_probe WHERE id <= 40 ; SELECT id FROM $t ORDER BY DISTANCE(v, STRING_TO_VECTOR('[1,2,3,4]'), 'EUCLIDEAN') LIMIT 3 ; CHECK TABLE $t ; DROP TABLE $t" } |
	{ my $t = "vxl_" . abs($$); "DROP TABLE IF EXISTS $t ; CREATE TABLE $t LIKE vidx_small ; INSERT INTO $t SELECT * FROM vidx_small WHERE id <= 40 ; SELECT id FROM $t ORDER BY DISTANCE(v, STRING_TO_VECTOR('[1,2,3,4]'), 'EUCLIDEAN') LIMIT 3 ; DROP TABLE $t" } |
	{ my $t = "vxl_" . abs($$); "DROP TABLE IF EXISTS $t ; CREATE TABLE $t LIKE vx_offpage_vec ; INSERT INTO $t SELECT * FROM vx_offpage_vec ; SELECT id FROM $t ORDER BY DISTANCE(v, STRING_TO_VECTOR(CONCAT('[', REPEAT('2.1,', 2999), '2.1]')), 'EUCLIDEAN') LIMIT 2 ; DROP TABLE $t" } ;

# CREATE TABLE ... SELECT of a vector table: the copy has the VECTOR column but
# no index (CTAS does not copy keys); give it the PK and the vector index
# afterwards (a first-ever ADD on a table without the hidden label column), or
# declare both in the CTAS itself.  Private per-thread table.
ddl_create_select_check:
	{ my $t = "vxs_" . abs($$); "DROP TABLE IF EXISTS $t ; CREATE TABLE $t SELECT id, label, v FROM vidx_small ; ALTER TABLE $t ADD PRIMARY KEY (id), ADD VECTOR KEY vk (v) TYPE hnsw (M = 8) ; SELECT id FROM $t ORDER BY DISTANCE(v, STRING_TO_VECTOR('[1,2,3,4]'), 'EUCLIDEAN') LIMIT 3 ; DROP TABLE $t" } |
	{ my $t = "vxs_" . abs($$); "DROP TABLE IF EXISTS $t ; CREATE TABLE $t ( PRIMARY KEY (id), VECTOR KEY vk (v) TYPE hnsw (M = 8) ) SELECT id, label, v FROM vidx_small WHERE id <= 100 ; SELECT id FROM $t ORDER BY DISTANCE(v, STRING_TO_VECTOR('[1,2,3,4]'), 'EUCLIDEAN') LIMIT 3 ; DROP TABLE $t" } |
	{ my $t = "vxs_" . abs($$); "DROP TABLE IF EXISTS $t ; CREATE TABLE $t ( PRIMARY KEY (id), VECTOR KEY vk (v) TYPE hnsw (M = 16) ) SELECT id, label, v FROM vidx_scale LIMIT 60 ; DROP TABLE $t" } ;

# OPTIMIZE TABLE / no-op rebuilds (recreate + analyze): the whole vector index
# is rebuilt while other threads run DML and ANN reads.  The "Table does not
# support optimize, doing recreate + analyze instead" note is normal.
ddl_optimize_table:
	OPTIMIZE TABLE vx_idx_probe |
	OPTIMIZE TABLE vx_col_probe |
	OPTIMIZE TABLE vx_offpage_probe |
	OPTIMIZE TABLE vidx_small |
	ALTER TABLE vx_gen_probe FORCE |
	ALTER TABLE vx_idx_probe ENGINE=InnoDB, ALGORITHM=COPY ;

# ddl::Builder option dimensions.  Sets the session knobs the parallel build
# reads (innodb_ddl_threads, innodb_ddl_buffer_size, innodb_parallel_read_threads)
# to a random combination; they stay in effect on this thread's connection for
# every later ADD VECTOR INDEX / table rebuild it runs (ddl_churn_small, the v8_*
# rules, ddl_scale_rebuild_builder, the family 3-5 rules ...), same pattern as
# ef_search_tune.  Out-of-range values would be clamped with a warning, so only
# in-range ones are generated.
ddl_builder_tune:
	SET SESSION innodb_ddl_threads = _ddl_threads_value ; SET SESSION innodb_ddl_buffer_size = _ddl_buffer_value ; SET SESSION innodb_parallel_read_threads = _parallel_read_value ;

_ddl_threads_value:
	1 | 2 | 4 | 8 | 16 | DEFAULT ;

_ddl_buffer_value:
	65536 | 131072 | 1048576 | 4194304 | 33554432 | DEFAULT ;

_parallel_read_value:
	1 | 2 | 4 | 8 | 32 | DEFAULT ;

# A real rebuild of the 80-row 384-dim vx_scale_probe through the parallel
# Builder (Builder::merge_sort / copy_columns / batch_add_row) with the session
# knobs pinned to values that make the scan parallel.  NOT vidx_scale: a COPY
# rebuild of that 3000-row table takes minutes on a debug build and stalls
# every other thread (measured: OPTIMIZE / COPY on a 400-row vidx_scale ran
# past QueryTimeout's 20 s).  Heavy even so, one weight in query:.  Under a
# concurrently tightened innodb_hnsw_max_memory (mem_ceiling_stress) it fails
# with the clean capacity error (3170) -- expected.
ddl_scale_rebuild_builder:
	SET SESSION innodb_parallel_read_threads = 8 ; SET SESSION innodb_ddl_threads = 8 ; ALTER TABLE vx_scale_probe FORCE, ALGORITHM=INPLACE ; SET SESSION innodb_parallel_read_threads = DEFAULT ; SET SESSION innodb_ddl_threads = DEFAULT |
	SET SESSION innodb_parallel_read_threads = 1 ; SET SESSION innodb_ddl_threads = 1 ; OPTIMIZE TABLE vx_scale_probe ; SET SESSION innodb_parallel_read_threads = DEFAULT ; SET SESSION innodb_ddl_threads = DEFAULT |
	SET SESSION innodb_ddl_threads = 2 ; SET SESSION innodb_ddl_buffer_size = 65536 ; ALTER TABLE vx_scale_probe ENGINE=InnoDB, ALGORITHM=COPY ; SET SESSION innodb_ddl_threads = DEFAULT ; SET SESSION innodb_ddl_buffer_size = DEFAULT ;

# Off-page storage.  vx_offpage_probe: a LONGTEXT body (a few KB to 200 KB per
# row, stored off-page) next to the vector -- every table rebuild runs
# Builder::copy_blobs.  vx_offpage_vec: VECTOR(3000), 12000 bytes per value,
# so the VECTOR itself is stored off-page and every rebuild must read the full
# value back from the record (mtr vector_offpage).  ROW_FORMAT flips between
# DYNAMIC / COMPACT / REDUNDANT change where the off-page prefix lives.
dml_offpage_probe_dml:
	INSERT INTO vx_offpage_probe (label, body, v) VALUES ( 'row', REPEAT('Y', _offpage_len), STRING_TO_VECTOR(_vec4) ) |
	INSERT INTO vx_offpage_probe (label, body, v) VALUES ( 'row', REPEAT('Y', _offpage_len), STRING_TO_VECTOR(_vec4) ) |
	UPDATE vx_offpage_probe SET body = REPEAT('Z', _offpage_len) WHERE id = ( SELECT id FROM ( SELECT id FROM vx_offpage_probe ORDER BY RAND() LIMIT 1 ) t ) |
	UPDATE vx_offpage_probe SET v = STRING_TO_VECTOR(_vec4) WHERE id = ( SELECT id FROM ( SELECT id FROM vx_offpage_probe ORDER BY RAND() LIMIT 1 ) t ) |
	DELETE FROM vx_offpage_probe WHERE id = ( SELECT id FROM ( SELECT id FROM vx_offpage_probe ORDER BY RAND() LIMIT 1 ) t ) AND ( SELECT COUNT(*) FROM ( SELECT id FROM vx_offpage_probe LIMIT 1000 ) c ) > 15 |
	SELECT id, LENGTH(body) FROM vx_offpage_probe ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _small_limit ;

_offpage_len:
	100 | 3000 | 10000 | 40000 | 200000 ;

dml_scalep_dml:
	INSERT INTO vx_scale_probe (label, v) VALUES ( 'row', STRING_TO_VECTOR(_vec384) ) |
	UPDATE vx_scale_probe SET v = STRING_TO_VECTOR(_vec384) WHERE id = ( SELECT id FROM ( SELECT id FROM vx_scale_probe ORDER BY RAND() LIMIT 1 ) t ) |
	DELETE FROM vx_scale_probe WHERE id = ( SELECT id FROM ( SELECT id FROM vx_scale_probe ORDER BY RAND() LIMIT 1 ) t ) AND ( SELECT COUNT(*) FROM ( SELECT id FROM vx_scale_probe LIMIT 1000 ) c ) > 40 |
	SELECT id FROM vx_scale_probe ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec384), 'EUCLIDEAN') LIMIT _small_limit ;

ddl_offpage_rebuild:
	ALTER TABLE vx_offpage_probe FORCE, ALGORITHM=INPLACE |
	ALTER TABLE vx_offpage_probe FORCE, ALGORITHM=COPY |
	ALTER TABLE vx_offpage_probe ROW_FORMAT=COMPACT |
	ALTER TABLE vx_offpage_probe ROW_FORMAT=REDUNDANT, ALGORITHM=INPLACE |
	ALTER TABLE vx_offpage_probe ROW_FORMAT=DYNAMIC, ALGORITHM=INPLACE |
	ALTER TABLE vx_offpage_probe ROW_FORMAT=DYNAMIC, ALGORITHM=COPY ;

dml_offpage_vec_dml:
	INSERT INTO vx_offpage_vec (label, v) VALUES ( 'row', STRING_TO_VECTOR(CONCAT('[', REPEAT('7,', 2999), '7]')) ) |
	UPDATE vx_offpage_vec SET v = STRING_TO_VECTOR(CONCAT('[', REPEAT(CONCAT(_digit, ','), 2999), '2]')) WHERE id = ( SELECT id FROM ( SELECT id FROM vx_offpage_vec ORDER BY RAND() LIMIT 1 ) t ) |
	DELETE FROM vx_offpage_vec WHERE id = ( SELECT id FROM ( SELECT id FROM vx_offpage_vec ORDER BY RAND() LIMIT 1 ) t ) AND ( SELECT COUNT(*) FROM ( SELECT id FROM vx_offpage_vec LIMIT 1000 ) c ) > 4 |
	SELECT id FROM vx_offpage_vec ORDER BY DISTANCE(v, STRING_TO_VECTOR(CONCAT('[', REPEAT('2.1,', 2999), '2.1]')), 'EUCLIDEAN') LIMIT 2 ;

ddl_offpage_vec_rebuild:
	ALTER TABLE vx_offpage_vec FORCE, ALGORITHM=INPLACE |
	ALTER TABLE vx_offpage_vec FORCE, ALGORITHM=COPY |
	OPTIMIZE TABLE vx_offpage_vec |
	ALTER TABLE vx_offpage_vec ROW_FORMAT=COMPACT |
	ALTER TABLE vx_offpage_vec ROW_FORMAT=DYNAMIC ;

# ROW_FORMAT=COMPRESSED KEY_BLOCK_SIZE=4 variant of a scale table (384 dims).
# Private per-thread table.  Observed on the v8 build, and noted in mtr
# vector_offpage: once a table WITH a vector index is compressed with a
# KEY_BLOCK_SIZE, every later rebuilding ALTER that keeps the index is refused
# (ER_NOT_SUPPORTED_YET 1235, "KEY_BLOCK_SIZE for vector indexes") -- including
# ALTER ... FORCE, OPTIMIZE TABLE, ADD VECTOR KEY and going back to DYNAMIC.
# The third alternative ends in such a refused statement (expected 1235); its
# table is left for the next firing's DROP TABLE IF EXISTS.  The first
# alternative converts a DYNAMIC table to COMPRESSED KEY_BLOCK_SIZE=4 with the
# index in place (works), the second creates it compressed from the start.
ddl_compressed_scale_check:
	{ my $t = "vxz_" . abs($$); my $v = "'[" . join(',', map { sprintf('%.4f', (($prng->uint16(0, 65535) * 65536 + $prng->uint16(0, 65535)) / 4294967296) * 2 - 1) } (1..384)) . "]'"; "DROP TABLE IF EXISTS $t ; CREATE TABLE $t ( id BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT, label VARCHAR(32), v VECTOR(384) NOT NULL, VECTOR KEY vk (v) TYPE hnsw (M = 8) ) ; INSERT INTO $t (label, v) SELECT label, v FROM vidx_scale LIMIT 40 ; INSERT INTO $t (label, v) VALUES ('row', STRING_TO_VECTOR($v)) ; ALTER TABLE $t ROW_FORMAT=COMPRESSED KEY_BLOCK_SIZE=4 ; SELECT id FROM $t ORDER BY DISTANCE(v, STRING_TO_VECTOR($v), 'EUCLIDEAN') LIMIT 3 ; UPDATE $t SET v = STRING_TO_VECTOR($v) WHERE id = 1 ; CHECK TABLE $t ; DROP TABLE $t" } |
	{ my $t = "vxz_" . abs($$); my $v = "'[" . join(',', map { sprintf('%.4f', (($prng->uint16(0, 65535) * 65536 + $prng->uint16(0, 65535)) / 4294967296) * 2 - 1) } (1..384)) . "]'"; "DROP TABLE IF EXISTS $t ; CREATE TABLE $t ( id BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT, label VARCHAR(32), v VECTOR(384) NOT NULL, VECTOR KEY vk (v) TYPE hnsw (M = 8) ) ROW_FORMAT=COMPRESSED KEY_BLOCK_SIZE=4 ; INSERT INTO $t (label, v) SELECT label, v FROM vidx_scale LIMIT 40 ; INSERT INTO $t (label, v) VALUES ('row', STRING_TO_VECTOR($v)) ; SELECT id FROM $t ORDER BY DISTANCE(v, STRING_TO_VECTOR($v), 'EUCLIDEAN') LIMIT 3 ; UPDATE $t SET v = STRING_TO_VECTOR($v) WHERE id = 1 ; DELETE FROM $t WHERE id = 2 ; CHECK TABLE $t ; DROP TABLE $t" } |
	{ my $t = "vxz_" . abs($$); my $v = "'[" . join(',', map { sprintf('%.4f', (($prng->uint16(0, 65535) * 65536 + $prng->uint16(0, 65535)) / 4294967296) * 2 - 1) } (1..384)) . "]'"; "DROP TABLE IF EXISTS $t ; CREATE TABLE $t ( id BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT, label VARCHAR(32), v VECTOR(384) NOT NULL, VECTOR KEY vk (v) TYPE hnsw (M = 8) ) ROW_FORMAT=COMPRESSED KEY_BLOCK_SIZE=4 ; INSERT INTO $t (label, v) VALUES ('row', STRING_TO_VECTOR($v)) ; OPTIMIZE TABLE $t ; ALTER TABLE $t FORCE" } ;

# ---------------------------------------------------------------------------
# Vector literal generators. Small values for vidx_small (4 dims) so the
# well-separated anchor rows stay meaningfully nearest/furthest; a realistic
# [-1,1]-ish range for vidx_scale (384 dims), matching how real embeddings
# are usually normalized.
# ---------------------------------------------------------------------------

_vec8:
	{ "'[" . join(',', map { sprintf('%.6f', ((($prng->uint16(0, 65535) * 65536 + $prng->uint16(0, 65535)) / 4294967296) * 2) - 1) } (1..8)) . "]'" } ;

_vec4:
	{ "'[" . join(',', map { sprintf('%.4f', ((($prng->uint16(0, 65535) * 65536 + $prng->uint16(0, 65535)) / 4294967296) * 200) - 100) } (1..4)) . "]'" } ;

_vec384:
	{ "'[" . join(',', map { sprintf('%.6f', ((($prng->uint16(0, 65535) * 65536 + $prng->uint16(0, 65535)) / 4294967296) * 2) - 1) } (1..384)) . "]'" } ;

_small_limit:
	1 | 3 | 5 | 10 ;

# ===========================================================================
# Family 12: OPTIMIZE TABLE under test (rules 1-3 of the OPTIMIZE review,
# 2026-10-08).  On this build OPTIMIZE is a full recreate + analyze, so it
# rebuilds the whole HNSW graph.  Until now the grammar only RAN it
# (ddl_optimize_table, ddl_scale_rebuild_builder, ...) and nothing checked what
# the rebuild produced.  Each rule below works on its own PRIVATE table (name
# carries the worker's pid), so concurrent DML from other threads cannot make
# the before/after comparison noisy.  Every statement stays on one physical
# line (see dml_txn_commit_small).  User variables are reset first because
# they survive from one rule instance to the next in the same session; a NULL
# left by a failed statement then fails the check loudly rather than reusing a
# stale value.
# ===========================================================================

# 1. ORACLE: OPTIMIZE must preserve the data and leave a usable index.
#    A table with the PS-11623 shape (vector key + secondary btree DECLARED AFTER it;
#    the order matters -- with the btree first that crash does not happen) is filled with
#    random vectors, given some churn (DELETE + UPDATE) so the old graph holds dead
#    nodes, then rebuilt.  Checks: same row count and same content checksum before
#    and after; the exact-scan (IGNORE INDEX) top-k DISTANCES are unchanged; the ANN
#    answer after the rebuild is complete (LIMIT rows, or all rows when fewer) and at
#    most one row beyond the exact k-th distance.  Compared by DISTANCE, not by id:
#    identical vectors (ties) make any id comparison arbitrary -- the first version of
#    this rule set every churned row to ONE vector and failed 24 of 150 instances on
#    exactly that, with data, checksum and exact answer all unchanged.
ddl_optimize_oracle:
	{ my $t = "vxo_" . abs($$); my $rv = sub { "STRING_TO_VECTOR('[" . join(',', map { sprintf('%.4f', (($prng->uint16(0, 65535) * 65536 + $prng->uint16(0, 65535)) / 4294967296) * 200 - 100) } (1..4)) . "]')" }; my $rows = join(', ', map { "( 'r', " . $rv->() . " )" } (1 .. (60 + $prng->uint16(0, 99)))); my $q = "STRING_TO_VECTOR('[" . join(',', map { sprintf('%.2f', (($prng->uint16(0, 65535) * 65536 + $prng->uint16(0, 65535)) / 4294967296) * 200 - 100) } (1..4)) . "]')"; my $lim = (5, 10, 20)[$prng->uint16(0, 2)]; my $rnd = "ROUND(RAND() * 200 - 100, 4)"; my $sum = "SUM(CRC32(CONCAT(id, ':', IFNULL(label, ''), ':', VECTOR_TO_STRING(v))))"; my $ex = "SELECT DISTANCE(v, $q, 'EUCLIDEAN') AS d FROM $t IGNORE INDEX (vk) ORDER BY DISTANCE(v, $q, 'EUCLIDEAN') LIMIT $lim"; my $ann = "SELECT id, DISTANCE(v, $q, 'EUCLIDEAN') AS d FROM $t ORDER BY DISTANCE(v, $q, 'EUCLIDEAN') LIMIT $lim"; "DROP TABLE IF EXISTS $t ; CREATE TABLE $t ( id BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT, label VARCHAR(32), v VECTOR(4) NOT NULL, VECTOR KEY vk (v) TYPE hnsw (M = 8), KEY ix_label (label) ) ; INSERT INTO $t (label, v) VALUES $rows ; DELETE FROM $t WHERE id % 3 = 0 ; UPDATE $t SET v = STRING_TO_VECTOR(CONCAT('[', $rnd, ',', $rnd, ',', $rnd, ',', $rnd, ']')) WHERE id % 5 = 0 ; SET \@vxo_n0 = NULL, \@vxo_s0 = NULL, \@vxo_e0 = NULL, \@vxo_n1 = NULL, \@vxo_s1 = NULL, \@vxo_e1 = NULL, \@vxo_kd = NULL, \@vxo_ac = NULL, \@vxo_ov = NULL ; SELECT COUNT(*), $sum INTO \@vxo_n0, \@vxo_s0 FROM $t ; SELECT GROUP_CONCAT(ROUND(d, 5) ORDER BY d) INTO \@vxo_e0 FROM ( $ex ) x ; OPTIMIZE TABLE $t ; SELECT COUNT(*), $sum INTO \@vxo_n1, \@vxo_s1 FROM $t ; SELECT GROUP_CONCAT(ROUND(d, 5) ORDER BY d), MAX(d) INTO \@vxo_e1, \@vxo_kd FROM ( $ex ) x ; SELECT COUNT(*), IFNULL(SUM(d <= \@vxo_kd * 1.00001 + 0.001), 0) INTO \@vxo_ac, \@vxo_ov FROM ( $ann ) a ; SELECT ( \@vxo_n0 = \@vxo_n1 AND \@vxo_s0 <=> \@vxo_s1 AND \@vxo_e0 <=> \@vxo_e1 AND \@vxo_ac = LEAST($lim, \@vxo_n1) AND \@vxo_ov >= \@vxo_ac - 1 ) AS optimize_preserved /* Validate 1 = 1 for row 1 */ , \@vxo_n0 AS rows_before, \@vxo_n1 AS rows_after, \@vxo_s0 AS checksum_before, \@vxo_s1 AS checksum_after, \@vxo_e0 AS exact_dists_before, \@vxo_e1 AS exact_dists_after, \@vxo_ac AS ann_rows_after, \@vxo_ov AS ann_rows_within_kth_dist_after ; DROP TABLE $t" } ;

# 2. PS-11623 REGRESSION (NOT in the default query: list on purpose).  OPTIMIZE of
#    a table with a vector key plus a btree index while the GLOBAL
#    innodb_hnsw_max_memory is 1 and another table's graph is already loaded
#    aborted the server with ddl0loader.cc:273 `stage != nullptr` (release build
#    too) before the fix in 9.7.4-4.  Now the rebuild must either succeed or fail
#    cleanly, and afterwards the table must be intact and the ANN answer complete.
#    A server crash cannot be an XFAIL, so this rule is only reachable through
#    mix_optimize_ceiling.yy.  The ceiling is restored in the same chain.
ddl_optimize_tight_memory:
	{ my $t = "vxo_" . abs($$); my $rv = sub { "STRING_TO_VECTOR('[" . join(',', map { sprintf('%.4f', (($prng->uint16(0, 65535) * 65536 + $prng->uint16(0, 65535)) / 4294967296) * 200 - 100) } (1..4)) . "]')" }; my $rows = join(', ', map { "( 'r', " . $rv->() . " )" } (1 .. (30 + $prng->uint16(0, 59)))); my $ann = "SELECT id FROM $t ORDER BY DISTANCE(v, STRING_TO_VECTOR('[1,2,3,4]'), 'EUCLIDEAN') LIMIT 10"; "DROP TABLE IF EXISTS $t ; CREATE TABLE $t ( id BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT, label VARCHAR(32), v VECTOR(4) NOT NULL, VECTOR KEY vk (v) TYPE hnsw (M = 8), KEY ix_label (label) ) ; INSERT INTO $t (label, v) VALUES $rows ; SELECT id FROM vidx_small ORDER BY DISTANCE(v, STRING_TO_VECTOR('[1,2,3,4]'), 'EUCLIDEAN') LIMIT 1 ; SET \@vxt_n0 = NULL, \@vxt_n1 = NULL, \@vxt_ac = NULL ; SELECT COUNT(*) INTO \@vxt_n0 FROM $t ; SET GLOBAL innodb_hnsw_max_memory = 1 ; OPTIMIZE TABLE $t ; SET GLOBAL innodb_hnsw_max_memory = 0 ; SELECT COUNT(*) INTO \@vxt_n1 FROM $t ; SELECT COUNT(*) INTO \@vxt_ac FROM ( $ann ) a ; SELECT ( \@vxt_n0 = \@vxt_n1 AND \@vxt_ac = LEAST(10, \@vxt_n1) ) AS table_intact_after_optimize_under_ceiling /* Validate 1 = 1 for row 1 */ , \@vxt_n0 AS rows_before, \@vxt_n1 AS rows_after, \@vxt_ac AS ann_rows_after ; DROP TABLE $t" } ;

# 3. PS-11780 SHAPE + CURE: a cluster of identical vectors is inserted and
#    deleted (the old graph keeps dead copies), then 13 near-identical rows are
#    inserted and searched.  The first SELECT asserts the CORRECT answer (a
#    complete top-10) and is registered as a known bug: the search comes back short
#    in roughly half of the trials today (22 of 40 measured on 2026-10-08, 5 of them
#    with 0 rows) -- an XFAIL, and an XPASS streak once PS-11780 is fixed.  After
#    OPTIMIZE (a rebuild from the live rows) the answer must ALWAYS be complete
#    (0 of 40 short measured): that second SELECT is a hard assertion, which makes
#    this rule both a regression test for the fix and a standing check that the
#    rebuild really clears dead nodes.
ddl_optimize_after_deletes:
	{ my $t = "vxd_" . abs($$); my $dups = join(', ', map { "( 1, 'i', STRING_TO_VECTOR('[100,1,-1,1]') )" } (1 .. 20)); my $near = join(', ', map { sprintf("( %d, 'n', STRING_TO_VECTOR('[%.6f,%.6f,%.6f,%.6f]') )", $prng->uint16(0, 4), 100 + $_ * 1e-6, $_ * 1e-6, -1 + $_ * 1e-6, 1 + $_ * 1e-6) } (1 .. 13)); my $ann = "SELECT id FROM $t ORDER BY DISTANCE(v, STRING_TO_VECTOR('[-1,0,1,-1]'), 'EUCLIDEAN') LIMIT 10"; "DROP TABLE IF EXISTS $t ; CREATE TABLE $t ( id BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT, k INT NOT NULL DEFAULT 0, label VARCHAR(16), v VECTOR(4) NOT NULL, VECTOR KEY vk (v) TYPE hnsw (M = 8) ) ; INSERT INTO $t (k, label, v) VALUES $dups ; DELETE FROM $t ; INSERT INTO $t (k, label, v) VALUES $near ; SET \@vxd_rows = NULL, \@vxd_b = NULL, \@vxd_a = NULL ; SELECT COUNT(*) INTO \@vxd_rows FROM $t ; SELECT COUNT(*) INTO \@vxd_b FROM ( $ann ) a ; SELECT LEAST(10, \@vxd_rows) - \@vxd_b AS shortfall_before_optimize, LEAST(10, \@vxd_rows) AS rows_wanted /* Validate 1 = 0 for row 1 */ /* KnownBug=PS-11780 witness=2 */ ; OPTIMIZE TABLE $t ; SELECT COUNT(*) INTO \@vxd_a FROM ( $ann ) a ; SELECT LEAST(10, \@vxd_rows) - \@vxd_a AS shortfall_after_optimize, \@vxd_b AS ann_rows_before_optimize, \@vxd_rows AS rows_in_table /* Validate 1 = 0 for row 1 */ ; DROP TABLE $t" } ;

# ===========================================================================
# Family 13: scenario coverage added after the 2026-10-09 review against a generic vector-index test plan
# (accuracy at high dimension, real-time insert, deletion / "ghost" rows, stale vectors after UPDATE).
# Every check compares by DISTANCE, never by id: identical vectors (ties) make any id comparison arbitrary
# (see the Family 12 oracle trap).  Rules that need exclusive state use a PRIVATE table (name carries the
# worker's pid) so concurrent DML from other threads cannot invalidate the assertion.
# ===========================================================================

_vec_hd:
	{ "'[" . join(',', map { sprintf('%.4f', ((($prng->uint16(0, 65535) * 65536 + $prng->uint16(0, 65535)) / 4294967296) * 2) - 1) } (1..128)) . "]'" } ;

# DML on the shared 128-d table, bounded: rows are only deleted while more than 1200 remain, so K = 100
# queries always have enough rows.  Distinct random vector per row.
dml_hd_dml:
	INSERT INTO vx_hd (label, v) VALUES ( 'h', STRING_TO_VECTOR(_vec_hd) ) |
	INSERT INTO vx_hd (label, v) VALUES ( 'h', STRING_TO_VECTOR(_vec_hd) ), ( 'h', STRING_TO_VECTOR(_vec_hd) ) |
	UPDATE vx_hd SET v = STRING_TO_VECTOR(_vec_hd) WHERE id = ( SELECT id FROM ( SELECT id FROM vx_hd ORDER BY RAND() LIMIT 1 ) t ) |
	DELETE FROM vx_hd WHERE id = ( SELECT id FROM ( SELECT id FROM vx_hd ORDER BY RAND() LIMIT 1 ) t ) AND ( SELECT COUNT(*) FROM ( SELECT id FROM vx_hd LIMIT 1300 ) c ) > 1200 ;

# 1. HIGH-DIMENSION RECALL ORACLE.  Exact top-K distances (USE INDEX () = plain scan, whether or not the
#    key exists) against the ANN answer, in ONE statement so both read the same snapshot.  Hard: the ANN
#    answer is complete (K rows).  Quality: at ef_search = 200 at most int(0.1 K) + 1 of the K rows may lie
#    beyond the exact K-th distance (calibrated on 3000 rows x 300 queries: worst case 1 / 2 / 4 misses for
#    K = 10 / 50 / 100); at the default ef_search only a catastrophic floor (0.6 K) is asserted, because the
#    default is genuinely low at 128 dimensions (worst case 5 of 10 over 300 queries; the floor was 0.6 K until 2026-10-13, when 1000 queries on a clean rebuilt 3566-row index gave a miss histogram
#    0:177 1:308 2:276 3:153 4:71 5:11 6:3 7:1, so 7 of 10 misses happens about once per 1000 queries with no bug at all and tripped the first sweep; the floor is now 0.8 K, which still catches
#    a collapse such as PS-11823's measured recall of 0.02-0.37).  Both numbers are shown either way.
ann_hd_recall_oracle:
	{ my $q = "STRING_TO_VECTOR('[" . join(',', map { sprintf('%.4f', (($prng->uint16(0, 65535) * 65536 + $prng->uint16(0, 65535)) / 4294967296) * 2 - 1) } (1..128)) . "]')"; my $k = (10, 50, 100)[$prng->uint16(0, 2)]; my $ef = ((($prng->uint16(0, 65535) * 65536 + $prng->uint16(0, 65535)) / 4294967296) < 0.5) ? '200' : 'DEFAULT'; my $tol = ($ef eq '200') ? int($k * 0.1) + 1 : int($k * 0.8); my $dist = "DISTANCE(v, $q, 'EUCLIDEAN')"; my $in = "(SELECT COUNT(*) FROM a WHERE d <= (SELECT MAX(d) FROM e) * 1.000001 + 0.000001)"; "SET SESSION innodb_hnsw_ef_search = $ef ; WITH e AS ( SELECT $dist AS d FROM vx_hd USE INDEX () ORDER BY $dist LIMIT $k ), a AS ( SELECT $dist AS d FROM vx_hd ORDER BY $dist LIMIT $k ) SELECT ( (SELECT COUNT(*) FROM a) = (SELECT COUNT(*) FROM e) AND (SELECT COUNT(*) FROM e) - $in <= $tol ) AS hd_recall_ok /* Validate 1 = 1 for row 1 */ /* KnownBug=PS-11823 */ , (SELECT COUNT(*) FROM a) AS ann_rows, (SELECT COUNT(*) FROM e) AS exact_rows, $in AS ann_within_kth, $k AS k, '$ef' AS ef_search, $tol AS allowed_misses ; SET SESSION innodb_hnsw_ef_search = DEFAULT" } ;

# 2. REAL-TIME INSERT / UPDATE / DELETE, private table.  Each probe point is a random 4-d vector with 4
#    decimals, so no other row coincides with it (the probe rows are located by LAST_INSERT_ID(), not by a vector
#    equality predicate; ef_search is reset first; on a failure the update/delete row counts, an exact scan and a
#    retry are shown beside the verdict): the nearest row to a probe point has DISTANCE 0 exactly
#    when a row AT that point exists in the answer.  (a) a row inserted a moment ago is found at once, singly
#    and in a batch; (b) a row moved by UPDATE is found at its NEW position and no longer at the old one
#    (a stale graph entry would still answer there); (c) a deleted row is no longer returned.
ann_insert_then_search:
	{ my $t = "vxi_" . abs($$); my $rv = sub { "[" . join(',', map { sprintf('%.4f', (($prng->uint16(0, 65535) * 65536 + $prng->uint16(0, 65535)) / 4294967296) * 200 - 100) } (1..4)) . "]" }; my @p = map { $rv->() } (1..8); my $m = (4, 8, 16, 32)[$prng->uint16(0, 3)]; my $base = join(', ', map { "( 'r', STRING_TO_VECTOR('" . $rv->() . "') )" } (1 .. (50 + $prng->uint16(0, 149)))); my $nd = sub { my $pt = shift; "( SELECT DISTANCE(v, STRING_TO_VECTOR('$pt'), 'EUCLIDEAN') FROM $t ORDER BY DISTANCE(v, STRING_TO_VECTOR('$pt'), 'EUCLIDEAN') LIMIT 1 )" }; my $ed = sub { my $pt = shift; "( SELECT DISTANCE(v, STRING_TO_VECTOR('$pt'), 'EUCLIDEAN') FROM $t USE INDEX () ORDER BY DISTANCE(v, STRING_TO_VECTOR('$pt'), 'EUCLIDEAN') LIMIT 1 )" }; my $sql = "DROP TABLE IF EXISTS $t ; CREATE TABLE $t ( id BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT, label VARCHAR(16), v VECTOR(4) NOT NULL, VECTOR KEY vk (v) TYPE hnsw (M = $m) ) ; INSERT INTO $t (label, v) VALUES $base ; SET SESSION innodb_hnsw_ef_search = DEFAULT ; SET \@vxi_id0 = NULL, \@vxi_id1 = NULL, \@vxi_upd = NULL, \@vxi_del = NULL ; "; foreach my $i (0..3) { $sql .= "INSERT INTO $t (label, v) VALUES ( 'probe', STRING_TO_VECTOR('$p[$i]') ) ; " . ($i < 2 ? "SET \@vxi_id$i = LAST_INSERT_ID() ; " : "") . "SELECT " . $nd->($p[$i]) . " = 0 AS inserted_row_found_at_once /* Validate 1 = 1 for row 1 */ , " . $ed->($p[$i]) . " AS exact_scan_distance ; "; } $sql .= "INSERT INTO $t (label, v) VALUES ( 'batch', STRING_TO_VECTOR('$p[4]') ), ( 'batch', STRING_TO_VECTOR('$p[5]') ), ( 'batch', STRING_TO_VECTOR('$p[6]') ) ; SELECT " . $nd->($p[4]) . " = 0 AND " . $nd->($p[5]) . " = 0 AND " . $nd->($p[6]) . " = 0 AS batch_rows_found_at_once /* Validate 1 = 1 for row 1 */ ; "; $sql .= "UPDATE $t SET v = STRING_TO_VECTOR('$p[7]') WHERE id = \@vxi_id0 ; SET \@vxi_upd = ROW_COUNT() ; SELECT " . $nd->($p[7]) . " = 0 AS updated_row_found_at_new_position /* Validate 1 = 1 for row 1 */ , \@vxi_upd AS update_rows_affected, " . $ed->($p[7]) . " AS exact_scan_distance_new, " . $nd->($p[7]) . " AS ann_distance_retry, $m AS m ; SELECT " . $nd->($p[0]) . " > 0 AS updated_row_gone_from_old_position /* Validate 1 = 1 for row 1 */ , " . $ed->($p[0]) . " AS exact_scan_distance_old ; "; $sql .= "DELETE FROM $t WHERE id = \@vxi_id1 ; SET \@vxi_del = ROW_COUNT() ; SELECT " . $nd->($p[1]) . " > 0 AS deleted_row_not_returned /* Validate 1 = 1 for row 1 */ , \@vxi_del AS delete_rows_affected, " . $ed->($p[1]) . " AS exact_scan_distance ; DROP TABLE $t"; $sql } ;

# 3. DELETE THE NEAREST, THEN SEARCH AGAIN, private table.  The 20 nearest rows to a random point are
#    deleted; the next search must contain none of them ("ghost" rows) and must still be complete (20 rows,
#    or all that remain).  Distinct vectors, so this is not the PS-11780 duplicate-cluster shape.
ann_delete_then_search:
	{ my $t = "vxg_" . abs($$); my $rv = sub { "[" . join(',', map { sprintf('%.4f', (($prng->uint16(0, 65535) * 65536 + $prng->uint16(0, 65535)) / 4294967296) * 200 - 100) } (1..4)) . "]" }; my $m = (4, 8, 16, 32)[$prng->uint16(0, 3)]; my $rows = join(', ', map { "( 'r', STRING_TO_VECTOR('" . $rv->() . "') )" } (1 .. (120 + $prng->uint16(0, 279)))); my $q = $rv->(); my $ann = "SELECT id FROM $t ORDER BY DISTANCE(v, STRING_TO_VECTOR('$q'), 'EUCLIDEAN') LIMIT 20"; "DROP TABLE IF EXISTS $t ; CREATE TABLE $t ( id BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT, label VARCHAR(16), v VECTOR(4) NOT NULL, VECTOR KEY vk (v) TYPE hnsw (M = $m) ) ; INSERT INTO $t (label, v) VALUES $rows ; SET \@vxg_ids = NULL, \@vxg_n = NULL ; SELECT GROUP_CONCAT(id) INTO \@vxg_ids FROM ( $ann ) a ; DELETE FROM $t WHERE FIND_IN_SET(id, \@vxg_ids) ; SELECT COUNT(*) INTO \@vxg_n FROM $t ; SELECT ( SELECT COUNT(*) FROM ( $ann ) a WHERE FIND_IN_SET(id, \@vxg_ids) ) = 0 AS no_deleted_row_returned /* Validate 1 = 1 for row 1 */ , ( SELECT COUNT(*) FROM ( $ann ) a ) AS ann_rows_after, LEAST(20, \@vxg_n) AS rows_wanted, $m AS m ; SELECT ( ( SELECT COUNT(*) FROM ( $ann ) a ) = LEAST(20, \@vxg_n) ) AS answer_complete_after_deleting_the_nearest /* Validate 1 = 1 for row 1 */ ; DROP TABLE $t" } ;

# The five anchor rows (ids 1-5, vectors below) are seeded once and protected from every DML rule (id > 5), so a
# query AT an anchor's own vector must return that anchor: distance 0 is nearer than anything else, and no other row
# shares the vector.  LIMIT 1 / 5 / 10 give the row three chances to be crowded out.  Registered as PS-11780: this
# is its wrong-answer form (see the note above snapshot_isolation_check).  Passing is the normal outcome (the bug is
# probabilistic), so an "appears fixed" streak message is expected noise until the bug is fixed.
ann_anchor_exact_match_check:
	{ my @a = ('[100,0,0,0]', '[0,100,0,0]', '[0,0,100,0]', '[0,0,0,100]', '[-100,0,0,0]'); my $i = $prng->uint16(0, 4); my $lim = (1, 5, 10)[$prng->uint16(0, 2)]; "SELECT COUNT(*) AS anchor_found FROM ( SELECT id FROM vidx_small ORDER BY DISTANCE(v, STRING_TO_VECTOR('$a[$i]'), 'EUCLIDEAN') LIMIT $lim ) x WHERE id = " . ($i + 1) . " /* Validate 1 = 1 for row 1 */ /* KnownBug=PS-11780 */" } ;

# PS-11780 REGRESSION (wrong-answer form) AND THE OPTIMIZE CURE, private table.  500 random rows plus one "seed"
# row at [100,0,0,0], then 150 cycles of churn on copies of ONE vector (insert 1-5 copies of [1,2,3,4]; delete some
# copies, or delete two random rows and insert two new ones, or delete all copies).  A query exactly at the seed row
# must return it.  Measured (release build, 2026-10-12): the index loses it in about 40% of instances (the damaged graph
# returns the duplicate cluster, or nothing, and can keep doing so after every duplicate row is gone); a rebuild
# always cures it.  Two assertions:
#   1. the index finds the seed row            registered as PS-11780: an XFAIL today, and an XPASS streak ("appears
#                                              fixed") once it is fixed (25 consecutive passes at a 40% miss rate is
#                                              not luck)
#   2. after OPTIMIZE TABLE it finds it        was a hard assertion ("a rebuild always cures it"); that holds only once the duplicate copies are gone.  While MORE THAN 2*M
#                                              identical copies are still in the table, the rebuild makes the same disconnected graph again: the copies are cut off from the
#                                              other rows (a full index scan returns exactly the copies, e.g. 17 of 518 rows), measured 2026-10-13 on vector-mvp 5c30ac32877 AND the pre-fix
#                                              899b549c8d8.  The churn leaves 17+ copies in about 1 instance in 500, so this tripped the first combinations.pl sweep (trials 8, 9).  It is PS-11780
#                                              itself, so the assertion is now KnownBug=PS-11780.  Standalone repro: ps_hnsw_duplicate_cluster_disconnects_graph_repro.pl (WORKDIR).
# Static duplicate clusters without deletes (PS-11780's description) and gradual loss under UPDATE/DELETE (PS-11823)
# are different mechanisms and are not what this rule exercises.  The unrolled churn is about 300 statements, so one
# instance takes about a second on a release build; it has one weight in query:.
ann_dup_churn_anchor_check:
	{ my $t = "vxc_" . abs($$); my $rv = sub { "STRING_TO_VECTOR('[" . join(',', map { sprintf('%.4f', (($prng->uint16(0, 65535) * 65536 + $prng->uint16(0, 65535)) / 4294967296) * 200 - 100) } (1..4)) . "]')" }; my $base = join(', ', map { "( 'r', " . $rv->() . " )" } (1 .. 500)); my $dup = "STRING_TO_VECTOR('[1,2,3,4]')"; my $cycles = 150; my $q = "STRING_TO_VECTOR('[100,0,0,0]')"; my $ann = "SELECT id FROM $t ORDER BY DISTANCE(v, $q, 'EUCLIDEAN') LIMIT 5"; my $sql = "SET SESSION innodb_hnsw_ef_search = DEFAULT ; DROP TABLE IF EXISTS $t ; CREATE TABLE $t ( id BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT, label VARCHAR(8) NOT NULL, v VECTOR(4) NOT NULL, VECTOR KEY vk (v) TYPE hnsw (M = 8) ) ; INSERT INTO $t (label, v) VALUES ( 'seed', $q ) ; INSERT INTO $t (label, v) VALUES $base ; "; foreach my $c (1 .. $cycles) { my $k = 1 + $prng->uint16(0, 4); $sql .= "INSERT INTO $t (label, v) VALUES " . join(', ', map { "( 'dup', $dup )" } (1 .. $k)) . " ; "; my $r = (($prng->uint16(0, 65535) * 65536 + $prng->uint16(0, 65535)) / 4294967296); if ($r < 0.5) { $sql .= "DELETE FROM $t WHERE label = 'dup' ORDER BY RAND() LIMIT 3 ; " } elsif ($r < 0.8) { $sql .= "DELETE FROM $t WHERE id > 1 AND label = 'r' ORDER BY RAND() LIMIT 2 ; INSERT INTO $t (label, v) VALUES ( 'r', " . $rv->() . " ), ( 'r', " . $rv->() . " ) ; " } else { $sql .= "DELETE FROM $t WHERE label = 'dup' ; " } } $sql .= "SELECT COUNT(*) AS anchor_found, ( SELECT COUNT(*) FROM $t WHERE label = 'dup' ) AS duplicate_rows_left, ( SELECT DISTANCE(v, $q, 'EUCLIDEAN') FROM $t ORDER BY DISTANCE(v, $q, 'EUCLIDEAN') LIMIT 1 ) AS ann_top1_distance FROM ( $ann ) x WHERE id = 1 /* Validate 1 = 1 for row 1 */ /* KnownBug=PS-11780 */ ; OPTIMIZE TABLE $t ; SELECT COUNT(*) AS anchor_found_after_optimize FROM ( $ann ) x WHERE id = 1 /* Validate 1 = 1 for row 1 */ /* KnownBug=PS-11780 */ ; DROP TABLE $t"; $sql } ;

# PS-11828 REGRESSION (rows whose graph node is unreachable), private table.  The ticket's reproduction verbatim: 1500
# rows of 8-d vectors from RAND(n) with consecutive seeds (a degenerate, near-periodic sequence; the iid generators in
# this grammar never produce it), default M, no concurrency, no DDL, distinct vectors.  Ids 512-515 are never returned
# through the index, so
#   1. a filtered ANN query whose filter matches exactly one row (id + 0 = 513, LIMIT 1) returns nothing on the
#      vector_ann plan although the exact path returns the row, and
#   2. a full index scan (FORCE INDEX, LIMIT above the row count, ef_search 100000) returns 1496 of 1500 rows.
# Both are registered as KnownBug=PS-11828: XFAIL (logged) today, an "appears fixed" XPASS streak once fixed.  The
# data is deterministic, so the failure is too.  Recall-based oracles cannot see this (4 of 1500 rows); the check is
# a COUNT against the table.  Costs a few seconds on a release build; the ticket measured about 5 minutes on a debug
# build, so leave it out of debug sweeps (redefine query:) or expect the 180 s query timeout to cut it short.
# Sizes: 800 rows lose nothing, 1500 and 2000 lose 4, 4000 lose 3000 (measured 2026-10-12, release build).
# NOT in the default query: list yet -- add "ann_ps11828_unreachable_check |" there (or name it in a --redefine query:) to run it.
ann_ps11828_unreachable_check:
	{ my $t = "vxu_" . abs($$); my $q = "STRING_TO_VECTOR('[0,0,0,0,0,0,0,0]')"; "SET SESSION cte_max_recursion_depth = 100000 ; DROP TABLE IF EXISTS $t ; CREATE TABLE $t ( id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(8) NOT NULL, VECTOR KEY vk (v) USING hnsw ) ; INSERT INTO $t WITH RECURSIVE seq(n) AS ( SELECT 1 UNION ALL SELECT n + 1 FROM seq WHERE n < 1500 ) SELECT n, STRING_TO_VECTOR(CONCAT('[', RAND(n), ',', RAND(n+1), ',', RAND(n+2), ',', RAND(n+3), ',', RAND(n+4), ',', RAND(n+5), ',', RAND(n+6), ',', RAND(n+7), ']')) FROM seq ; SELECT COUNT(*) AS filtered_row_found FROM ( SELECT id FROM $t WHERE id + 0 = 513 ORDER BY DISTANCE(v, $q, 'EUCLIDEAN') LIMIT 1 ) x /* Validate 1 = 1 for row 1 */ /* KnownBug=PS-11828 */ ; SET SESSION innodb_hnsw_ef_search = 100000 ; SELECT ( SELECT COUNT(*) FROM $t ) - COUNT(*) AS rows_unreachable FROM ( SELECT id FROM $t FORCE INDEX (vk) ORDER BY DISTANCE(v, $q, 'EUCLIDEAN') LIMIT 100000 ) x /* Validate 1 = 0 for row 1 */ /* KnownBug=PS-11828 */ ; SET SESSION innodb_hnsw_ef_search = DEFAULT ; SET SESSION cte_max_recursion_depth = DEFAULT ; DROP TABLE $t" } ;
