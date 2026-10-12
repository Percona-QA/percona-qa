# Streaming / drift workload (use with --redefine; see init_stream.sql and the VectorRecallDrift reporter).
#
#   perl runall-new.pl --basedir=<build> --grammar=conf/vector_index_hnsw/vector_index_hnsw.yy \
#     --redefine=conf/vector_index_hnsw/mix_stream.yy --skip-gendata \
#     --post-gendata-sql=conf/vector_index_hnsw/init_stream.sql --threads=4 --duration=3600 \
#     --reporter=Backtrace,ErrorLog,QueryTimeout,VectorRecallDrift \
#     --validators=VectorAnnEquivalence,VectorAnnErrorParity --mtr-build-thread=<free thread>
#   (VECTOR_DRIFT_TABLES=vx_stream,vx_stream_hd,vx_stream_m4 to watch all three; VECTOR_DRIFT_INTERVAL=30)
#
# Each table starts at 50% of its final size (label 'seed', never touched).  dml_stream_insert streams new
# rows (label 's') in until the cap, dml_stream_churn deletes and updates 's' rows, so the table grows to
# 100% and then keeps churning at a steady size.  ann_stream_query is the query traffic.  The measuring is
# done by the reporter, not by assertions in these rules.  All generated vectors are distinct (no ties).
query:
	dml_stream_insert |
	dml_stream_insert |
	dml_stream_insert |
	dml_stream_insert |
	dml_stream_insert |
	dml_stream_insert |
	dml_stream_churn |
	dml_stream_churn |
	dml_stream_churn |
	ann_stream_query |
	ann_stream_query |
	ann_stream_query ;

dml_stream_insert:
	INSERT INTO vx_stream (label, v) SELECT 's', STRING_TO_VECTOR(_vec4) FROM DUAL WHERE ( SELECT COUNT(*) FROM ( SELECT id FROM vx_stream LIMIT 4000 ) c ) < 4000 |
	INSERT INTO vx_stream (label, v) SELECT 's', x.v FROM ( SELECT STRING_TO_VECTOR(_vec4) AS v UNION ALL SELECT STRING_TO_VECTOR(_vec4) UNION ALL SELECT STRING_TO_VECTOR(_vec4) ) x WHERE ( SELECT COUNT(*) FROM ( SELECT id FROM vx_stream LIMIT 4000 ) c ) < 3990 |
	INSERT INTO vx_stream_m4 (label, v) SELECT 's', STRING_TO_VECTOR(_vec4) FROM DUAL WHERE ( SELECT COUNT(*) FROM ( SELECT id FROM vx_stream_m4 LIMIT 4000 ) c ) < 4000 |
	INSERT INTO vx_stream_m4 (label, v) SELECT 's', x.v FROM ( SELECT STRING_TO_VECTOR(_vec4) AS v UNION ALL SELECT STRING_TO_VECTOR(_vec4) UNION ALL SELECT STRING_TO_VECTOR(_vec4) ) x WHERE ( SELECT COUNT(*) FROM ( SELECT id FROM vx_stream_m4 LIMIT 4000 ) c ) < 3990 |
	INSERT INTO vx_stream_hd (label, v) SELECT 's', STRING_TO_VECTOR(_vec_hd) FROM DUAL WHERE ( SELECT COUNT(*) FROM ( SELECT id FROM vx_stream_hd LIMIT 2000 ) c ) < 2000 |
	INSERT INTO vx_stream_hd (label, v) SELECT 's', x.v FROM ( SELECT STRING_TO_VECTOR(_vec_hd) AS v UNION ALL SELECT STRING_TO_VECTOR(_vec_hd) ) x WHERE ( SELECT COUNT(*) FROM ( SELECT id FROM vx_stream_hd LIMIT 2000 ) c ) < 1995 ;

dml_stream_churn:
	DELETE FROM vx_stream WHERE label = 's' AND id = ( SELECT id FROM ( SELECT id FROM vx_stream WHERE label = 's' ORDER BY RAND() LIMIT 1 ) t ) |
	UPDATE vx_stream SET v = STRING_TO_VECTOR(_vec4) WHERE label = 's' AND id = ( SELECT id FROM ( SELECT id FROM vx_stream WHERE label = 's' ORDER BY RAND() LIMIT 1 ) t ) |
	DELETE FROM vx_stream_m4 WHERE label = 's' AND id = ( SELECT id FROM ( SELECT id FROM vx_stream_m4 WHERE label = 's' ORDER BY RAND() LIMIT 1 ) t ) |
	UPDATE vx_stream_m4 SET v = STRING_TO_VECTOR(_vec4) WHERE label = 's' AND id = ( SELECT id FROM ( SELECT id FROM vx_stream_m4 WHERE label = 's' ORDER BY RAND() LIMIT 1 ) t ) |
	DELETE FROM vx_stream_hd WHERE label = 's' AND id = ( SELECT id FROM ( SELECT id FROM vx_stream_hd WHERE label = 's' ORDER BY RAND() LIMIT 1 ) t ) |
	UPDATE vx_stream_hd SET v = STRING_TO_VECTOR(_vec_hd) WHERE label = 's' AND id = ( SELECT id FROM ( SELECT id FROM vx_stream_hd WHERE label = 's' ORDER BY RAND() LIMIT 1 ) t ) ;

ann_stream_query:
	SELECT id FROM vx_stream ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _stream_limit |
	SELECT id FROM vx_stream_m4 ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _stream_limit |
	SELECT id FROM vx_stream_hd ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec_hd), 'EUCLIDEAN') LIMIT _stream_limit ;

_stream_limit:
	1 | 10 | 10 | 100 ;
