# Focused mix for the Family 13 scenario rules (high-dimension recall, insert / update / delete then
# search).  Use with --redefine.  Background DML and ANN traffic runs beside the new rules so the shared
# 128-d table vx_hd and the global state see real concurrency; the private-table rules must stay correct
# regardless.  The memory-ceiling rules are not included (see mix_optimize_ceiling.yy; they crashed the server before the PS-11623 fix in 9.7.4-4).
#
#   perl runall-new.pl --basedir=<build> --grammar=conf/vector_index_hnsw/vector_index_hnsw.yy \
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
