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

# Data model: SIFT-128 (real image descriptors, 128-d, integer 0..180).  Use with --redefine on top of vector_index_hnsw.yy.
#
#   python3 conf/vector_index_hnsw/build_vector_pools.py     # once
#   VECTOR_DRIFT_TABLES=vx_sift VECTOR_DRIFT_QUERY_MODE=data VECTOR_DRIFT_RANGE=180 VECTOR_DRIFT_INTERVAL=30 \
#   perl runall-new.pl --mysqld=--sql-mode=ONLY_FULL_GROUP_BY,STRICT_TRANS_TABLES,NO_ZERO_IN_DATE,NO_ZERO_DATE,ERROR_FOR_DIVISION_BY_ZERO,NO_ENGINE_SUBSTITUTION --basedir=<build> --grammar=conf/vector_index_hnsw/vector_index_hnsw.yy \
#     --redefine=conf/vector_index_hnsw/mix_sift.yy --skip-gendata --post-gendata-sql=rqg_data/init_sift.sql \
#     --threads=3 --duration=1800 --reporter=Backtrace,ErrorLog,QueryTimeout,VectorRecallDrift \
#     --validators=CheckFieldValue,VectorAnnEquivalence,VectorAnnErrorParity --mtr-build-thread=<free>
#
# Why a real-data model: the grammar's own generators are iid random, small-integer anchors, clusters and duplicates.
# Real descriptors have the natural clusters and near-neighbour structure of real data, and a baseline with no known
# failure: every row must be reachable and recall is about 1.0 on a fresh load (measured 2026-10-12, 78 loads of SIFT,
# digits and MiniLM slices: 0 lost rows).  Anything that fails on this model is a finding, not noise.
#
# Pools are read from $VECTOR_POOL_DIR (default rqg_data/pools, relative to randgen/) once per worker process.
#   sift128_rand.vec     6000 distinct SIFT train vectors, shuffled; the first 2000 are the seed rows in init_sift.sql
#   sift128_queries.vec  500 SIFT test queries (real queries, same distribution)
# vx_sift: 128-d, M = 16, 2000 seed rows (label 'seed', never touched), cap 4000.  Inserts and updates take a pool
# vector only if no row already holds it (vector equality), so the table stays free of duplicates (PS-11780's
# mechanism) and the oracles stay tie-free.  That guard scans the table, which takes shared locks at REPEATABLE READ
# and deadlocks the workers (measured: the guarded UPDATE changed 0 rows in 5000 tries), so those two statements run at
# READ COMMITTED and put the level back.  At that level two workers can both find a vector absent and both write it,
# so each takes a named lock on the vector first and writes only while it holds it (different vectors do not wait).
# Also: '#' starts a comment even inside a Perl block, so no '$#array'.  NB: the grammar parser splits on '|' even inside Perl blocks, so the
# blocks below avoid '||' and '|='.
query:
	dml_sift_insert | dml_sift_insert | dml_sift_insert | dml_sift_insert |
	dml_sift_churn | dml_sift_churn | dml_sift_churn |
	ann_sift_query | ann_sift_query | ann_sift_query | ann_sift_query |
	ann_sift_filtered |
	ann_sift_completeness_check ;

_vec_sift:
	{ unless (defined $sift_pool) { my $d = defined $ENV{VECTOR_POOL_DIR} ? $ENV{VECTOR_POOL_DIR} : 'rqg_data/pools'; open(my $h, '<', "$d/sift128_rand.vec") or die "pool: $!"; my @l = <$h>; close($h); chomp(@l); $sift_pool = \@l; } "'" . $sift_pool->[$prng->uint16(0, scalar(@$sift_pool) - 1)] . "'" } ;

_vec_sift_q:
	{ unless (defined $sift_qpool) { my $d = defined $ENV{VECTOR_POOL_DIR} ? $ENV{VECTOR_POOL_DIR} : 'rqg_data/pools'; open(my $h, '<', "$d/sift128_queries.vec") or die "pool: $!"; my @l = <$h>; close($h); chomp(@l); $sift_qpool = \@l; } "'" . $sift_qpool->[$prng->uint16(0, scalar(@$sift_qpool) - 1)] . "'" } ;

_sift_limit:
	1 | 10 | 10 | 100 ;

dml_sift_insert:
	SET SESSION TRANSACTION ISOLATION LEVEL READ COMMITTED ; SET @sv = _vec_sift ; SELECT GET_LOCK(CONCAT('vx_sift_', LEFT(SHA2(@sv, 256), 32)), 10) ; INSERT INTO vx_sift (label, v) SELECT 's', STRING_TO_VECTOR(@sv) FROM DUAL WHERE IS_USED_LOCK(CONCAT('vx_sift_', LEFT(SHA2(@sv, 256), 32))) = CONNECTION_ID() AND NOT EXISTS ( SELECT 1 FROM vx_sift WHERE v = STRING_TO_VECTOR(@sv) ) AND ( SELECT COUNT(*) FROM ( SELECT id FROM vx_sift LIMIT 4000 ) c ) < 4000 ; SELECT RELEASE_LOCK(CONCAT('vx_sift_', LEFT(SHA2(@sv, 256), 32))) ; SET SESSION TRANSACTION ISOLATION LEVEL REPEATABLE READ ;

dml_sift_churn:
	DELETE FROM vx_sift WHERE label = 's' AND id = ( SELECT id FROM ( SELECT id FROM vx_sift WHERE label = 's' ORDER BY RAND() LIMIT 1 ) t ) |
	SET SESSION TRANSACTION ISOLATION LEVEL READ COMMITTED ; SET @sv = _vec_sift ; SELECT GET_LOCK(CONCAT('vx_sift_', LEFT(SHA2(@sv, 256), 32)), 10) ; UPDATE vx_sift SET v = STRING_TO_VECTOR(@sv) WHERE label = 's' AND id = ( SELECT id FROM ( SELECT id FROM vx_sift WHERE label = 's' ORDER BY RAND() LIMIT 1 ) t ) AND IS_USED_LOCK(CONCAT('vx_sift_', LEFT(SHA2(@sv, 256), 32))) = CONNECTION_ID() AND NOT EXISTS ( SELECT 1 FROM ( SELECT id FROM vx_sift WHERE v = STRING_TO_VECTOR(@sv) ) d ) ; SELECT RELEASE_LOCK(CONCAT('vx_sift_', LEFT(SHA2(@sv, 256), 32))) ; SET SESSION TRANSACTION ISOLATION LEVEL REPEATABLE READ ;

ann_sift_query:
	SELECT id FROM vx_sift ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec_sift_q), 'EUCLIDEAN') LIMIT _sift_limit ;

ann_sift_filtered:
	SELECT id FROM vx_sift WHERE label = 's' ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec_sift_q), 'EUCLIDEAN') LIMIT 10 |
	SELECT id FROM vx_sift WHERE id % 7 = 0 ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec_sift_q), 'EUCLIDEAN') LIMIT 10 ;

# Private table, real data.  A random contiguous slice of the pool (1500 / 2000 / 3000 distinct SIFT vectors) is loaded in a
# random order (file, reversed or shuffled) with M default, 8 or 16, then:
#   1. COMPLETENESS: a full index scan (FORCE INDEX, LIMIT above the row count, ef_search 100000) returns every row.  The
#      PS-11828 check, which recall-based oracles cannot see (4 of 1500 rows is 0.27%).  Hard assertion.
#   2. RECALL: four real SIFT test queries, tie-proof (index answer within the exact 10th distance), at least 7 of 10 each.
#      Measured 0.99-1.0 mean on such slices; a query under 7/10 would be an anomaly.  Hard assertion.
# The load is 5-30 INSERT statements; a few seconds on a release build, much slower on a debug build.  Throttled to one run per
# worker process every $VECTOR_POOL_CHECK_EVERY seconds (default 60; the other calls return SELECT 1), because otherwise it takes
# nearly all the thread time and starves the churn (measured: 0.4x turnover in 15 minutes instead of several).
ann_sift_completeness_check:
	{ unless (defined $sift_pool) { my $d = defined $ENV{VECTOR_POOL_DIR} ? $ENV{VECTOR_POOL_DIR} : 'rqg_data/pools'; open(my $h, '<', "$d/sift128_rand.vec") or die "pool: $!"; my @l = <$h>; close($h); chomp(@l); $sift_pool = \@l; } unless (defined $sift_qpool) { my $d = defined $ENV{VECTOR_POOL_DIR} ? $ENV{VECTOR_POOL_DIR} : 'rqg_data/pools'; open(my $h, '<', "$d/sift128_queries.vec") or die "pool: $!"; my @l = <$h>; close($h); chomp(@l); $sift_qpool = \@l; } my $every = defined $ENV{VECTOR_POOL_CHECK_EVERY} ? $ENV{VECTOR_POOL_CHECK_EVERY} : 60; if (defined $sift_cc_last and time() - $sift_cc_last < $every) { return "SELECT 1"; } $sift_cc_last = time(); my $t = "vxs_" . abs($$); my $n = (1500, 2000, 3000)[$prng->uint16(0, 2)]; my $start = $prng->uint16(0, scalar(@$sift_pool) - $n - 1); my @rows = @{$sift_pool}[$start .. $start + $n - 1]; my $o = $prng->uint16(0, 2); if ($o == 1) { @rows = reverse(@rows); } elsif ($o == 2) { for (my $i = scalar(@rows) - 1; $i > 0; $i--) { my $j = $prng->uint16(0, $i); @rows[$i, $j] = @rows[$j, $i]; } } my $m = ('', '(M = 8)', '(M = 16)')[$prng->uint16(0, 2)]; my $zero = "STRING_TO_VECTOR('[" . join(',', (0) x 128) . "]')"; my $sql = "SET SESSION innodb_hnsw_ef_search = DEFAULT ; DROP TABLE IF EXISTS $t ; CREATE TABLE $t ( id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(128) NOT NULL, VECTOR KEY vk (v) TYPE hnsw $m ) ; "; for (my $i = 0; $i < $n; $i += 100) { my $e = $i + 99; $e = $n - 1 if $e > $n - 1; $sql .= "INSERT INTO $t VALUES " . join(', ', map { "(" . ($_ + 1) . ", STRING_TO_VECTOR('" . $rows[$_] . "'))" } ($i .. $e)) . " ; "; } $sql .= "SET SESSION innodb_hnsw_ef_search = 100000 ; SELECT ( SELECT COUNT(*) FROM $t ) - COUNT(DISTINCT id) AS rows_unreachable FROM ( SELECT id FROM $t FORCE INDEX (vk) ORDER BY DISTANCE(v, $zero, 'EUCLIDEAN') LIMIT 100000 ) x /* Validate 1 = 0 for row 1 */ ; SET SESSION innodb_hnsw_ef_search = DEFAULT ; "; foreach my $k (1 .. 4) { my $q = "STRING_TO_VECTOR('" . $sift_qpool->[$prng->uint16(0, scalar(@$sift_qpool) - 1)] . "')"; my $dist = "DISTANCE(v, $q, 'EUCLIDEAN')"; $sql .= "WITH e AS ( SELECT $dist AS d FROM $t USE INDEX () ORDER BY $dist LIMIT 10 ), a AS ( SELECT id, $dist AS d FROM $t ORDER BY $dist LIMIT 10 ) SELECT COUNT(DISTINCT id) AS recall10 FROM a WHERE d <= ( SELECT MAX(d) FROM e ) * 1.000001 + 0.000001 /* Validate 1 >= 7 for row 1 */ ; "; } $sql .= "DROP TABLE $t"; $sql } ;
