# Focused mix for OPTIMIZE TABLE (Family 12).  Use with --redefine; the three
# oracle rules carry most of the weight, the rest is background DML and ANN
# traffic so the rebuilds race real activity on the shared tables.
#
#   perl runall-new.pl --basedir=<build> --grammar=conf/vector_index_hnsw/vector_index_hnsw.yy \
#     --redefine=conf/vector_index_hnsw/mix_optimize.yy \
#     --gendata=conf/vector_index_hnsw/vector_index_hnsw.zz \
#     --post-gendata-sql=conf/vector_index_hnsw/init_vectors_hnsw.sql --threads=4 \
#     --validators=CheckFieldValue,VectorAnnErrorParity,VectorAnnEquivalence,VectorHintHonoured \
#     --reporter=Backtrace,ErrorLog,QueryTimeout
#
# ddl_optimize_oracle        preserved data / checksum / exact answer / complete ANN answer
# ddl_optimize_after_deletes PS-11780 shape: XFAIL before the rebuild, hard check after it
# The memory-ceiling rule is NOT here (see mix_optimize_ceiling.yy).
query:
	ddl_optimize_oracle |
	ddl_optimize_oracle |
	ddl_optimize_oracle |
	ddl_optimize_after_deletes |
	ddl_optimize_after_deletes |
	ddl_optimize_table |
	dml_insert_small |
	dml_insert_small |
	dml_update_small |
	dml_delete_small |
	dml_txn_commit_small |
	ann_query_small |
	ann_query_small |
	ann_query_filtered_small |
	recall_check_small |
	ann_query_scale ;
