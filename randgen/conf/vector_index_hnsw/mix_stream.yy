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

# Streaming / drift workload (use with --redefine; see init_stream.sql and the VectorRecallDrift reporter).
#
#   perl runall-new.pl --mysqld=--sql-mode=ONLY_FULL_GROUP_BY,STRICT_TRANS_TABLES,NO_ZERO_IN_DATE,NO_ZERO_DATE,ERROR_FOR_DIVISION_BY_ZERO,NO_ENGINE_SUBSTITUTION --basedir=<build> --grammar=conf/vector_index_hnsw/vector_index_hnsw.yy \
#     --redefine=conf/vector_index_hnsw/mix_stream.yy --skip-gendata \
#     --post-gendata-sql=conf/vector_index_hnsw/init_stream.sql --threads=4 --duration=3600 \
#     --reporter=Backtrace,ErrorLog,QueryTimeout,VectorRecallDrift \
#     --validators=VectorAnnEquivalence,VectorAnnErrorParity --mtr-build-thread=<free thread>
#   (VECTOR_DRIFT_TABLES=vx_stream,vx_stream_hd,vx_stream_m4,vx_stream_cl,vx_stream_dup to watch all five; VECTOR_DRIFT_INTERVAL=30)
#
# Each table starts at 50% of its final size (label 'seed', never touched).  dml_stream_insert streams new
# rows (label 's') in until the cap, dml_stream_churn deletes and updates 's' rows, so the table grows to
# 100% and then keeps churning at a steady size.  ann_stream_query is the query traffic.  The measuring is
# done by the reporter, not by assertions in these rules.  Vectors are distinct (no ties) except in vx_stream_dup (exact duplicates) and vx_stream_cl (tight clusters).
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
	INSERT INTO vx_stream_hd (label, v) SELECT 's', x.v FROM ( SELECT STRING_TO_VECTOR(_vec_hd) AS v UNION ALL SELECT STRING_TO_VECTOR(_vec_hd) ) x WHERE ( SELECT COUNT(*) FROM ( SELECT id FROM vx_stream_hd LIMIT 2000 ) c ) < 1995 |
	INSERT INTO vx_stream_cl (label, v) SELECT 's', STRING_TO_VECTOR(_vec4_cl) FROM DUAL WHERE ( SELECT COUNT(*) FROM ( SELECT id FROM vx_stream_cl LIMIT 4000 ) c ) < 4000 |
	INSERT INTO vx_stream_dup (label, v) SELECT 's', STRING_TO_VECTOR(_vec4_dup) FROM DUAL WHERE ( SELECT COUNT(*) FROM ( SELECT id FROM vx_stream_dup LIMIT 4000 ) c ) < 4000 ;

dml_stream_churn:
	DELETE FROM vx_stream WHERE label = 's' AND id = ( SELECT id FROM ( SELECT id FROM vx_stream WHERE label = 's' ORDER BY RAND() LIMIT 1 ) t ) |
	UPDATE vx_stream SET v = STRING_TO_VECTOR(_vec4) WHERE label = 's' AND id = ( SELECT id FROM ( SELECT id FROM vx_stream WHERE label = 's' ORDER BY RAND() LIMIT 1 ) t ) |
	DELETE FROM vx_stream_m4 WHERE label = 's' AND id = ( SELECT id FROM ( SELECT id FROM vx_stream_m4 WHERE label = 's' ORDER BY RAND() LIMIT 1 ) t ) |
	UPDATE vx_stream_m4 SET v = STRING_TO_VECTOR(_vec4) WHERE label = 's' AND id = ( SELECT id FROM ( SELECT id FROM vx_stream_m4 WHERE label = 's' ORDER BY RAND() LIMIT 1 ) t ) |
	DELETE FROM vx_stream_hd WHERE label = 's' AND id = ( SELECT id FROM ( SELECT id FROM vx_stream_hd WHERE label = 's' ORDER BY RAND() LIMIT 1 ) t ) |
	UPDATE vx_stream_hd SET v = STRING_TO_VECTOR(_vec_hd) WHERE label = 's' AND id = ( SELECT id FROM ( SELECT id FROM vx_stream_hd WHERE label = 's' ORDER BY RAND() LIMIT 1 ) t ) |
	DELETE FROM vx_stream_cl WHERE label = 's' AND id = ( SELECT id FROM ( SELECT id FROM vx_stream_cl WHERE label = 's' ORDER BY RAND() LIMIT 1 ) t ) |
	UPDATE vx_stream_cl SET v = STRING_TO_VECTOR(_vec4_cl) WHERE label = 's' AND id = ( SELECT id FROM ( SELECT id FROM vx_stream_cl WHERE label = 's' ORDER BY RAND() LIMIT 1 ) t ) |
	DELETE FROM vx_stream_dup WHERE label = 's' AND id = ( SELECT id FROM ( SELECT id FROM vx_stream_dup WHERE label = 's' ORDER BY RAND() LIMIT 1 ) t ) |
	UPDATE vx_stream_dup SET v = STRING_TO_VECTOR(_vec4_dup) WHERE label = 's' AND id = ( SELECT id FROM ( SELECT id FROM vx_stream_dup WHERE label = 's' ORDER BY RAND() LIMIT 1 ) t ) ;

ann_stream_query:
	SELECT id FROM vx_stream ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _stream_limit |
	SELECT id FROM vx_stream_m4 ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4), 'EUCLIDEAN') LIMIT _stream_limit |
	SELECT id FROM vx_stream_hd ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec_hd), 'EUCLIDEAN') LIMIT _stream_limit |
	SELECT id FROM vx_stream_cl ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4_cl), 'EUCLIDEAN') LIMIT _stream_limit |
	SELECT id FROM vx_stream_dup ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4_dup), 'EUCLIDEAN') LIMIT _stream_limit ;

_stream_limit:
	1 | 10 | 10 | 100 ;

# Clustered data: one of 20 tight clusters (same centres as init_stream.sql), +-2 noise per component.
_vec4_cl:
	{ my $j = $prng->uint16(0, 19); "'[" . join(',', map { sprintf('%.4f', (($j * 53 + $_ * 29) % 161) - 80 + (($prng->uint16(0, 65535) * 65536 + $prng->uint16(0, 65535)) / 4294967296) * 4 - 2) } (0..3)) . "]'" } ;

# Duplicate-heavy data: one of only 50 distinct points (same points as init_stream.sql), no noise, so ~40 identical copies each.
_vec4_dup:
	{ my $i = $prng->uint16(0, 49); "'[" . join(',', map { sprintf('%.4f', (($i * 37 + $_ * 91) % 201) - 100) } (0..3)) . "]'" } ;
