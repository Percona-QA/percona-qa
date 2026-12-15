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
	/* ddl_churn_small removed: isolates the ExpectVectorAnn race hypothesis */
	mvcc_orphan_check | mvcc_orphan_check |
	hypergraph_explain_check |
	snapshot_isolation_check |
	dml_insert_boundary_small |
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
