# Regression mix for fixes that landed on 9.7: the _BUG rules that no other mix lists (the main grammar says
# "excluded from the main query: mix, run individually via --redefine").  A clean STATUS_OK run means the fixes hold;
# any failure here is a regression of that ticket.  Use with --redefine and --threads>=2 (PS-11615 is a two-connection race).
#
#   PS-11615  concurrent ANN search racing an INPLACE vector-index REPLACE (vk -> vk2 / vk2 -> vk): debug assert vec_index_of()
#   (PS-11614 lives in mix_regress_locks.yy: its rules use fixed table names, so they are single-connection only)
#   PS-11623  ADD FULLTEXT KEY + ADD VECTOR KEY in one ALTER (any order, DROP, COPY, MODIFY of the vector column) crashed the server
#   PS-12125  VECTOR values in ROCKSDB tables read back wrong (every row = the last one written / garbage)  } dml_engine_vector_values_check
#   PS-11969  the same bug class in ENGINE=MEMORY (+ MyISAM / ARCHIVE as an independent check)              } (self-checking, see its rule)
#
# The OPTIMIZE-under-a-tight-memory-ceiling half of PS-11623 stays in mix_optimize_ceiling.yy (it lowers a GLOBAL variable,
# which would drown this mix in unrelated memory-cap errors).  PS-11780 / PS-11907 are covered by their own checks (ann_anchor_exact_match_check,
# the restart reporters), not by a rule here.  PS-11969 / PS-12125 are on release-9.7.4-4 and later, NOT on the older 9.7 tip.
#
# The ROCKSDB half of dml_engine_vector_values_check needs the RocksDB plugin on the server; add to the command line
#   --mysqld=--plugin-dir=<basedir>/plugin_output_directory --mysqld=--plugin-load-add=rocksdb=ha_rocksdb.so
# Without it that engine's ALTER fails (unknown engine) and the rule is a logged no-op for ROCKSDB; MEMORY / MyISAM / ARCHIVE still run.
#
#   perl runall-new.pl --basedir=/home/saikumar/WORKDIR/PS/percona-server/bld_974 --grammar=conf/vector_index_hnsw/vector_index_hnsw.yy \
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
	recall_check_small |
	dml_engine_vector_values_check | dml_engine_vector_values_check ;

# Self-checking: VECTOR values written into a non-InnoDB engine must read back as the values written.  The expected values are an
# InnoDB control table (${t}_c) holding the same four rows -- never the table under test.  The batch is ONE statement string and
# contains exactly one SELECT, the last, whose result CheckFieldValue judges ("mismatches" must be 0); every other statement is DDL/DML,
# so whichever result set the executor keeps is that SELECT.  If the engine REFUSES the ALTER (no plugin, or an upstream-style refusal
# of VECTOR) the batch stops at the ALTER, no result set exists, and the rule is a no-op -- refusal is acceptable, wrong values are not.
# The row written through the engine's own INSERT path (INSERT ... SELECT) and an UPDATE of one row cover the encoder both ways;
# PS-12125 was the encoder storing the blob's length + pointer instead of its bytes, PS-11969 every row sharing one buffer.
# Private per-thread tables; integer-valued vectors so the text comparison is exact.
dml_engine_vector_values_check:
	{ my $t = "vxe_" . abs($$); my $e = ('ROCKSDB','ROCKSDB','MEMORY','MyISAM','ARCHIVE')[$prng->uint16(0, 4)]; my @r = map("(" . $_ . ", STRING_TO_VECTOR('[" . join(",", map($prng->uint16(0, 200) - 100, 1..4)) . "]'))", 1..4); my $pk = ($e eq 'ARCHIVE') ? " NOT NULL" : " PRIMARY KEY"; my $u = ($e eq 'ARCHIVE') ? "DO 0" : "UPDATE $t SET v = STRING_TO_VECTOR('[5,6,7,8]') WHERE id = 3"; my $uc = ($e eq 'ARCHIVE') ? "DO 0" : "UPDATE ${t}_c SET v = STRING_TO_VECTOR('[5,6,7,8]') WHERE id = 3"; "DROP TABLE IF EXISTS ${t}_c ; DROP TABLE IF EXISTS $t ; CREATE TABLE ${t}_c ( id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL ) ENGINE=InnoDB ; INSERT INTO ${t}_c VALUES " . join(", ", @r) . " ; CREATE TABLE $t ( id BIGINT UNSIGNED$pk, v VECTOR(4) NOT NULL ) ENGINE=InnoDB ; ALTER TABLE $t ENGINE=$e ; INSERT INTO $t SELECT * FROM ${t}_c ; $u ; $uc ; SELECT COALESCE(SUM(VECTOR_TO_STRING(r.v) <> VECTOR_TO_STRING(c.v)), 0) + ABS(COUNT(r.id) - 4) AS mismatches FROM ${t}_c c LEFT JOIN $t r ON r.id = c.id /* Validate 1 = 0 for row 1 */ ; DROP TABLE $t ; DROP TABLE ${t}_c" } ;
