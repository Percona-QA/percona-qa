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

# Structured-shape workload (use with --redefine; see init_shapes.sql and the VectorRecallDrift reporter).
#
#   VECTOR_DRIFT_TABLES=vx_shape_ticket,vx_shape_line VECTOR_DRIFT_REACH_LABEL=s VECTOR_DRIFT_INTERVAL=30 \
#   perl runall-new.pl --mysqld=--sql-mode=ONLY_FULL_GROUP_BY,STRICT_TRANS_TABLES,NO_ZERO_IN_DATE,NO_ZERO_DATE,ERROR_FOR_DIVISION_BY_ZERO,NO_ENGINE_SUBSTITUTION --basedir=<build> --grammar=conf/vector_index_hnsw/vector_index_hnsw.yy \
#     --redefine=conf/vector_index_hnsw/mix_shapes.yy --skip-gendata \
#     --post-gendata-sql=conf/vector_index_hnsw/init_shapes.sql --threads=4 --duration=900 \
#     --reporter=Backtrace,ErrorLog,QueryTimeout,VectorRecallDrift --mtr-build-thread=<free thread>
#   (VECTOR_DRIFT_REACH_LABEL=seed probes the rows loaded at start instead of the ones the workload inserts)
#
# shape_insert_* take a block of 32 consecutive positions from the counter table in ONE statement pair
# (the counter UPDATE and the INSERT are on one physical line because the grammar parser only splits a rule at ';' +
# newline), so with --threads > 1 neighbouring blocks of the same line / pattern are written by different threads at
# the same time.  The INSERT is skipped once the counter passes the cap (rows 8000 / 6000).  Rows are only ever
# INSERTED, never updated or deleted, so every row of both labels can be probed at its own vector.
# shape_ann_query is the query traffic, on points that exist (a position of the seed range) and on points that do not.
query:
	shape_insert_line |
	shape_insert_line |
	shape_insert_line |
	shape_insert_ticket |
	shape_insert_ticket |
	shape_insert_ticket |
	shape_ann_query |
	shape_ann_query ;

shape_insert_line:
	UPDATE test.vx_shape_ctr SET n = LAST_INSERT_ID(n + 32) WHERE name = 'line' ; INSERT INTO test.vx_shape_line (label, v) WITH RECURSIVE s(k) AS (SELECT 0 UNION ALL SELECT k + 1 FROM s WHERE k < 31) SELECT 's', STRING_TO_VECTOR(CONCAT('[', ROUND(0.31 + (LAST_INSERT_ID() - 31 + k) * 0.0007 * 0.7, 6), ',', ROUND(0.62 + (LAST_INSERT_ID() - 31 + k) * 0.0007 * -0.4, 6), ',', ROUND(0.17 + (LAST_INSERT_ID() - 31 + k) * 0.0007 * 0.9, 6), ',', ROUND(0.83 + (LAST_INSERT_ID() - 31 + k) * 0.0007 * 0.2, 6), ']')) FROM s WHERE LAST_INSERT_ID() <= 8000 ;

shape_insert_ticket:
	UPDATE test.vx_shape_ctr SET n = LAST_INSERT_ID(n + 32) WHERE name = 'ticket' ; INSERT INTO test.vx_shape_ticket (label, v) WITH RECURSIVE s(k) AS (SELECT 0 UNION ALL SELECT k + 1 FROM s WHERE k < 31), p(n) AS (SELECT LAST_INSERT_ID() - 31 + k FROM s) SELECT 's', STRING_TO_VECTOR(CONCAT('[', RAND(n), ',', RAND(n + 1), ',', RAND(n + 2), ',', RAND(n + 3), ',', RAND(n + 4), ',', RAND(n + 5), ',', RAND(n + 6), ',', RAND(n + 7), ']')) FROM p WHERE LAST_INSERT_ID() <= 6000 ;

shape_ann_query:
	SELECT id FROM test.vx_shape_line ORDER BY DISTANCE(v, STRING_TO_VECTOR(_shape_line_point), 'EUCLIDEAN') LIMIT _shape_limit |
	SELECT id FROM test.vx_shape_ticket ORDER BY DISTANCE(v, STRING_TO_VECTOR(_shape_ticket_point), 'EUCLIDEAN') LIMIT _shape_limit |
	SELECT id FROM test.vx_shape_line WHERE label = 's' ORDER BY DISTANCE(v, STRING_TO_VECTOR(_shape_line_point), 'EUCLIDEAN') LIMIT _shape_limit |
	SELECT id FROM test.vx_shape_ticket WHERE label = 'seed' ORDER BY DISTANCE(v, STRING_TO_VECTOR(_shape_ticket_point), 'EUCLIDEAN') LIMIT _shape_limit ;

_shape_limit:
	1 | 10 | 10 | 100 ;

# A point on the line (position 1..9000, so inside the filled part and beyond it).
_shape_line_point:
	{ my $n = 1 + $prng->uint16(0, 8999); "'[" . join(',', map { sprintf('%.6f', (0.31, 0.62, 0.17, 0.83)[$_] + $n * 0.0007 * (0.7, -0.4, 0.9, 0.2)[$_]) } (0..3)) . "]'" } ;

# A point of the RAND(n + i) pattern: position n, component i is rand(n + i) drawn with the same seeding the server uses is not
# reproducible from Perl, so query near a fresh random point and near the all-0.5 point: the ANN answer is checked by the reporter, not here.
_shape_ticket_point:
	{ "'[" . join(',', map { sprintf('%.6f', (($prng->uint16(0, 65535) * 65536 + $prng->uint16(0, 65535)) / 4294967296)) } (0..7)) . "]'" } ;
