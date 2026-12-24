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

# Regression mix for fixes that landed on 9.7: the _BUG rules that no other mix lists (the main grammar says
# "excluded from the main query: mix, run individually via --redefine").  A clean STATUS_OK run means the fixes hold;
# any failure here is a regression of that ticket.  Use with --redefine and --threads>=2 (PS-11615 is a two-connection race).
#
#   PS-11615  concurrent ANN search racing an INPLACE vector-index REPLACE (vk -> vk2 / vk2 -> vk): debug assert vec_index_of()
#   (PS-11614 lives in mix_regress_locks.yy: its rules use fixed table names, so they are single-connection only)
#   PS-11623  ADD FULLTEXT KEY + ADD VECTOR KEY in one ALTER (any order, DROP, COPY, MODIFY of the vector column) crashed the server
#
# The OPTIMIZE-under-a-tight-memory-ceiling half of PS-11623 stays in mix_optimize_ceiling.yy (it lowers a GLOBAL variable,
# which would drown this mix in unrelated memory-cap errors).  PS-11780 / PS-11907 are covered by their own checks (ann_anchor_exact_match_check,
# the restart reporters), not by a rule here.
#
#   perl runall-new.pl --mysqld=--sql-mode=ONLY_FULL_GROUP_BY,STRICT_TRANS_TABLES,NO_ZERO_IN_DATE,NO_ZERO_DATE,ERROR_FOR_DIVISION_BY_ZERO,NO_ENGINE_SUBSTITUTION --basedir=<basedir> --grammar=conf/vector_index_hnsw/vector_index_hnsw.yy \
#     --redefine=conf/vector_index_hnsw/mix_regress_fixed.yy --gendata=conf/vector_index_hnsw/vector_index_hnsw.zz \
#     --post-gendata-sql=conf/vector_index_hnsw/init_vectors_hnsw.sql --threads=4 \
#     --validators=CheckFieldValue,VectorAnnErrorParity,VectorAnnEquivalence,VectorHintHonoured \
#     --reporter=Backtrace,ErrorLog,QueryTimeout
query:
	ddl_vector_index_renamed_replace_race_BUG_to_vk2 |
	ddl_vector_index_renamed_replace_race_BUG_to_vk |
	ann_query_v8_ddl_probe_BUG | ann_query_v8_ddl_probe_BUG | ann_query_v8_ddl_probe_BUG | ann_query_v8_ddl_probe_BUG |
	ddl_ftvec_combined_add_ft_first_BUG |
	ddl_ftvec_combined_add_vk_first_BUG |
	ddl_ftvec_combined_drop_BUG |
	ddl_ftvec_normalize_BUG |
	ddl_ftvec_combined_add_unguarded_BUG |
	ddl_ftvec_modify_vec_same_dim_BUG |
	ddl_ftvec_separate_cycle |
	dml_ftvec_match_read | dml_ftvec_match_read |
	dml_ftp_dml | dml_ftp_dml |
	dml_insert_small | dml_insert_small |
	dml_update_small |
	dml_delete_small |
	dml_txn_commit_small |
	ann_query_small | ann_query_small |
	ann_query_filtered_small |
	recall_check_small ;
