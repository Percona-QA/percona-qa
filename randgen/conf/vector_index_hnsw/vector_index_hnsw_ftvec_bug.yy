# vector_index_hnsw_ftvec_bug.yy
#
# Standalone redefine for the FULLTEXT + VECTOR "same ALTER TABLE" crash
# family -- NOT part of the default vector_index_hnsw.yy mix.  Run with
#
#   perl runall-new.pl --basedir=<bld> \
#     --grammar=conf/vector_index_hnsw/vector_index_hnsw.yy \
#     --redefine=conf/vector_index_hnsw/vector_index_hnsw_ftvec_bug.yy \
#     --gendata=conf/vector_index_hnsw/vector_index_hnsw.zz \
#     --post-gendata-sql=conf/vector_index_hnsw/init_vectors_hnsw.sql \
#     --threads=4 --duration=180 --queries=100000000 \
#     --validators=CheckFieldValue --reporter=ErrorLog,QueryTimeout
#
# --threads must be >= 2: the open crash (ddl0loader.cc:273 assertion
# `stage != nullptr`, ddl::Loader::~Loader <- ddl::Context::build <-
# ha_innobase::inplace_alter_table_impl) is a multi-thread race; one thread
# cannot reproduce it.  The rules themselves (and why they are _BUG) are
# documented next to their definitions in vector_index_hnsw.yy, family 6; this
# file only selects them: the combined ADD FULLTEXT + ADD VECTOR KEY ALTER in
# both orders (guarded and raw/unguarded), the combined drop, a same-dimension
# MODIFY COLUMN on the vector column (the third racer of the original crash),
# and concurrent MATCH / ANN / DML traffic on the same table.
#
# Expected benign errors here: 1061 duplicate key name, 1091 can't DROP,
# 1191 no FULLTEXT index for MATCH, 1846 INPLACE refusal.

query:
	ddl_ftvec_combined_add_ft_first_BUG |
	ddl_ftvec_combined_add_vk_first_BUG |
	ddl_ftvec_combined_add_unguarded_BUG | ddl_ftvec_combined_add_unguarded_BUG |
	ddl_ftvec_combined_drop_BUG |
	ddl_ftvec_normalize_BUG |
	ddl_ftvec_modify_vec_same_dim_BUG |
	dml_ftvec_match_read | dml_ftvec_match_read | dml_ftvec_match_read |
	dml_ftp_dml | dml_ftp_dml | dml_ftp_dml ;
