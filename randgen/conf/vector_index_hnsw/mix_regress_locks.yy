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

# PS-11614 regression: a locking vector search (FOR UPDATE / INSERT ... SELECT ... FOR UPDATE) must not keep a row lock on a stale HNSW candidate outside the result.
# The fix calls unlock_row(): under READ COMMITTED the lock is released, under REPEATABLE READ it is kept BY DESIGN, so these rules run under READ COMMITTED.
# Use with --threads=1: the rules create / drop fixed-name tables (lockbug_probe, insel_bug_*) and count performance_schema.data_locks for them, so a second
# connection running the same rule would add its own locks to the count.  (4 threads gave a false 'extra lock' within seconds.)
#
#   perl runall-new.pl --mysqld=--sql-mode=ONLY_FULL_GROUP_BY,STRICT_TRANS_TABLES,NO_ZERO_IN_DATE,NO_ZERO_DATE,ERROR_FOR_DIVISION_BY_ZERO,NO_ENGINE_SUBSTITUTION --basedir=<build> --grammar=conf/vector_index_hnsw/vector_index_hnsw.yy --redefine=conf/vector_index_hnsw/mix_regress_locks.yy \
#     --gendata=conf/vector_index_hnsw/vector_index_hnsw.zz --post-gendata-sql=conf/vector_index_hnsw/init_vectors_hnsw.sql --threads=1 \
#     --validators=CheckFieldValue,VectorAnnErrorParity,VectorAnnEquivalence,VectorHintHonoured --reporter=Backtrace,ErrorLog,QueryTimeout
query:
	dml_locking_read_stale_candidate_rc | dml_locking_read_stale_candidate_rc |
	dml_insert_select_locking_read_stale_candidate_rc | dml_insert_select_locking_read_stale_candidate_rc |
	dml_insert_small | dml_update_small | dml_delete_small | dml_txn_commit_small |
	ann_query_small | ann_query_small | ann_query_filtered_small | recall_check_small ;

# PS-11614 under READ COMMITTED: the main grammar's _BUG rules assert 'no extra lock' under the default REPEATABLE READ, where the fix keeps it by design.
dml_locking_read_stale_candidate_rc:
	DROP TABLE IF EXISTS lockbug_probe ; CREATE TABLE lockbug_probe ( id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL, VECTOR KEY vk (v) TYPE hnsw (M = 8) ) ; INSERT INTO lockbug_probe VALUES (1, STRING_TO_VECTOR('[1,0,0,0]')), (2, STRING_TO_VECTOR('[0,2,0,0]')), (3, STRING_TO_VECTOR('[0,0,0,0.1]')), (4, STRING_TO_VECTOR('[10,10,10,10]')), (5, STRING_TO_VECTOR('[-10,-10,-10,-11]')) ; UPDATE lockbug_probe SET v = STRING_TO_VECTOR('[1000,1000,1000,1000]') WHERE id = 3 ; SET SESSION TRANSACTION ISOLATION LEVEL READ COMMITTED ; START TRANSACTION ; SELECT id FROM lockbug_probe ORDER BY DISTANCE(v, STRING_TO_VECTOR('[0,0,0,0]'), 'EUCLIDEAN') LIMIT 2 FOR UPDATE ; SELECT ( SELECT COUNT(*) FROM performance_schema.`data_locks` WHERE OBJECT_SCHEMA = DATABASE() AND OBJECT_NAME = 'lockbug_probe' AND LOCK_TYPE = 'RECORD' AND LOCK_DATA NOT IN ('1','2') ) = 0 AS no_extra_lock /* Validate 1 = 1 for row 1 */ ; ROLLBACK ; DROP TABLE lockbug_probe ; SET SESSION TRANSACTION ISOLATION LEVEL REPEATABLE READ ;

dml_insert_select_locking_read_stale_candidate_rc:
	DROP TABLE IF EXISTS insel_bug_src ; DROP TABLE IF EXISTS insel_bug_dest ; CREATE TABLE insel_bug_src ( id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL, VECTOR KEY vk (v) TYPE hnsw (M = 8) ) ; CREATE TABLE insel_bug_dest ( id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL ) ; INSERT INTO insel_bug_src VALUES (1, STRING_TO_VECTOR('[1,0,0,0]')), (2, STRING_TO_VECTOR('[0,2,0,0]')), (3, STRING_TO_VECTOR('[0,0,0,0.1]')), (4, STRING_TO_VECTOR('[10,10,10,10]')), (5, STRING_TO_VECTOR('[-10,-10,-10,-11]')) ; UPDATE insel_bug_src SET v = STRING_TO_VECTOR('[1000,1000,1000,1000]') WHERE id = 3 ; SET SESSION TRANSACTION ISOLATION LEVEL READ COMMITTED ; START TRANSACTION ; INSERT INTO insel_bug_dest SELECT id, v FROM insel_bug_src ORDER BY DISTANCE(v, STRING_TO_VECTOR('[0,0,0,0]'), 'EUCLIDEAN') LIMIT 2 FOR UPDATE ; SELECT ( SELECT COUNT(*) FROM performance_schema.`data_locks` WHERE OBJECT_SCHEMA = DATABASE() AND OBJECT_NAME = 'insel_bug_src' AND LOCK_TYPE = 'RECORD' AND LOCK_DATA NOT IN ('1','2') ) = 0 AS no_extra_lock_on_source /* Validate 1 = 1 for row 1 */ ; ROLLBACK ; DROP TABLE insel_bug_dest ; DROP TABLE insel_bug_src ; SET SESSION TRANSACTION ISOLATION LEVEL REPEATABLE READ ;
