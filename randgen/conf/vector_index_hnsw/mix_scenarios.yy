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

# Focused mix for the Family 13 scenario rules (high-dimension recall, insert / update / delete then
# search).  Use with --redefine.  Background DML and ANN traffic runs beside the new rules so the shared
# 128-d table vx_hd and the global state see real concurrency; the private-table rules must stay correct
# regardless.  The memory-ceiling rules are not included (see mix_optimize_ceiling.yy; they crashed the server before the PS-11623 fix in 9.7.4-4).
#
#   perl runall-new.pl --mysqld=--sql-mode=ONLY_FULL_GROUP_BY,STRICT_TRANS_TABLES,NO_ZERO_IN_DATE,NO_ZERO_DATE,ERROR_FOR_DIVISION_BY_ZERO,NO_ENGINE_SUBSTITUTION --basedir=<build> --grammar=conf/vector_index_hnsw/vector_index_hnsw.yy \
#     --redefine=conf/vector_index_hnsw/mix_scenarios.yy \
#     --gendata=conf/vector_index_hnsw/vector_index_hnsw.zz \
#     --post-gendata-sql=conf/vector_index_hnsw/init_vectors_hnsw.sql --threads=4 \
#     --validators=CheckFieldValue,VectorAnnErrorParity,VectorAnnEquivalence,VectorHintHonoured \
#     --reporter=Backtrace,ErrorLog,QueryTimeout
query:
	ann_hd_recall_oracle |
	ann_hd_recall_oracle |
	ann_hd_recall_oracle |
	dml_hd_dml |
	dml_hd_dml |
	dml_hd_dml |
	ann_insert_then_search |
	ann_insert_then_search |
	ann_delete_then_search |
	ann_delete_then_search |
	dml_insert_small |
	dml_update_small |
	dml_delete_small |
	ann_query_small |
	ddl_churn_small |
	ddl_optimize_table ;
