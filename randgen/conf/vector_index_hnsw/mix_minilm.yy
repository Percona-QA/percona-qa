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

# Data model: MiniLM-384 (real text embeddings: all-MiniLM-L6-v2 over lines of this directory's README and grammar files;
# 384-d, normalized, clustered by topic).  Use with --redefine on top of vector_index_hnsw.yy.
#
#   python3 conf/vector_index_hnsw/build_vector_pools.py     # once
#   VECTOR_DRIFT_TABLES=vx_minilm VECTOR_DRIFT_QUERY_MODE=data VECTOR_DRIFT_RANGE=0.2 VECTOR_DRIFT_INTERVAL=30 \
#   perl runall-new.pl --mysqld=--sql-mode=ONLY_FULL_GROUP_BY,STRICT_TRANS_TABLES,NO_ZERO_IN_DATE,NO_ZERO_DATE,ERROR_FOR_DIVISION_BY_ZERO,NO_ENGINE_SUBSTITUTION --basedir=<build> --grammar=conf/vector_index_hnsw/vector_index_hnsw.yy \
#     --redefine=conf/vector_index_hnsw/mix_minilm.yy --skip-gendata --post-gendata-sql=rqg_data/init_minilm.sql \
#     --threads=3 --duration=1800 --reporter=Backtrace,ErrorLog,QueryTimeout,VectorRecallDrift \
#     --validators=CheckFieldValue,VectorAnnEquivalence,VectorAnnErrorParity --mtr-build-thread=<free>
#
# Same shape as mix_sift.yy (see its header for the reasoning, the READ COMMITTED guard and the grammar-parser traps), on a
# smaller pool: 3000 vectors, of which 0-2699 are data and 2700-2999 are held-out query vectors.  vx_minilm: 384-d, M = 16,
# 1000 seed rows (label 'seed'), cap 2000.  The completeness rule loads 500 / 1000 / 1500 distinct embeddings.
query:
	dml_minilm_insert | dml_minilm_insert | dml_minilm_insert | dml_minilm_insert |
	dml_minilm_churn | dml_minilm_churn | dml_minilm_churn |
	ann_minilm_query | ann_minilm_query | ann_minilm_query | ann_minilm_query |
	ann_minilm_filtered |
	ann_minilm_completeness_check ;

_vec_minilm:
	{ unless (defined $minilm_pool) { my $d = defined $ENV{VECTOR_POOL_DIR} ? $ENV{VECTOR_POOL_DIR} : 'rqg_data/pools'; open(my $h, '<', "$d/minilm384.vec") or die "pool: $!"; my @l = <$h>; close($h); chomp(@l); $minilm_pool = [ @l[0 .. 2699] ]; } "'" . $minilm_pool->[$prng->uint16(0, scalar(@$minilm_pool) - 1)] . "'" } ;

_vec_minilm_q:
	{ unless (defined $minilm_qpool) { my $d = defined $ENV{VECTOR_POOL_DIR} ? $ENV{VECTOR_POOL_DIR} : 'rqg_data/pools'; open(my $h, '<', "$d/minilm384.vec") or die "pool: $!"; my @l = <$h>; close($h); chomp(@l); $minilm_qpool = [ @l[2700 .. scalar(@l) - 1] ]; } "'" . $minilm_qpool->[$prng->uint16(0, scalar(@$minilm_qpool) - 1)] . "'" } ;

_minilm_limit:
	1 | 10 | 10 | 100 ;

dml_minilm_insert:
	SET SESSION TRANSACTION ISOLATION LEVEL READ COMMITTED ; SET @sv = _vec_minilm ; SELECT GET_LOCK(CONCAT('vx_minilm_', LEFT(SHA2(@sv, 256), 32)), 10) ; INSERT INTO vx_minilm (label, v) SELECT 's', STRING_TO_VECTOR(@sv) FROM DUAL WHERE IS_USED_LOCK(CONCAT('vx_minilm_', LEFT(SHA2(@sv, 256), 32))) = CONNECTION_ID() AND NOT EXISTS ( SELECT 1 FROM vx_minilm WHERE v = STRING_TO_VECTOR(@sv) ) AND ( SELECT COUNT(*) FROM ( SELECT id FROM vx_minilm LIMIT 2000 ) c ) < 2000 ; SELECT RELEASE_LOCK(CONCAT('vx_minilm_', LEFT(SHA2(@sv, 256), 32))) ; SET SESSION TRANSACTION ISOLATION LEVEL REPEATABLE READ ;

dml_minilm_churn:
	DELETE FROM vx_minilm WHERE label = 's' AND id = ( SELECT id FROM ( SELECT id FROM vx_minilm WHERE label = 's' ORDER BY RAND() LIMIT 1 ) t ) |
	SET SESSION TRANSACTION ISOLATION LEVEL READ COMMITTED ; SET @sv = _vec_minilm ; SELECT GET_LOCK(CONCAT('vx_minilm_', LEFT(SHA2(@sv, 256), 32)), 10) ; UPDATE vx_minilm SET v = STRING_TO_VECTOR(@sv) WHERE label = 's' AND id = ( SELECT id FROM ( SELECT id FROM vx_minilm WHERE label = 's' ORDER BY RAND() LIMIT 1 ) t ) AND IS_USED_LOCK(CONCAT('vx_minilm_', LEFT(SHA2(@sv, 256), 32))) = CONNECTION_ID() AND NOT EXISTS ( SELECT 1 FROM ( SELECT id FROM vx_minilm WHERE v = STRING_TO_VECTOR(@sv) ) d ) ; SELECT RELEASE_LOCK(CONCAT('vx_minilm_', LEFT(SHA2(@sv, 256), 32))) ; SET SESSION TRANSACTION ISOLATION LEVEL REPEATABLE READ ;

ann_minilm_query:
	SELECT id FROM vx_minilm ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec_minilm_q), 'EUCLIDEAN') LIMIT _minilm_limit ;

ann_minilm_filtered:
	SELECT id FROM vx_minilm WHERE label = 's' ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec_minilm_q), 'EUCLIDEAN') LIMIT 10 |
	SELECT id FROM vx_minilm WHERE id % 7 = 0 ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec_minilm_q), 'EUCLIDEAN') LIMIT 10 ;

# Private table, real data.  A random contiguous slice of the pool (1500 / 2000 / 3000 distinct SIFT vectors) is loaded in a
# random order (file, reversed or shuffled) with M default, 8 or 16, then:
#   1. COMPLETENESS: a full index scan (FORCE INDEX, LIMIT above the row count, ef_search 100000) returns every row.  The
#      PS-11828 check, which recall-based oracles cannot see (4 of 1500 rows is 0.27%).  Hard assertion.
#   2. RECALL: four held-out query vectors, tie-proof (index answer within the exact 10th distance), at least 3 of 10 each.
#      Measured on 5400 queries over 18 such loads: mean 0.9956, 2 queries at 6/10 (0.04%), none below 6 (threshold 7 tripped on one).
#      Re-measured 2026-10-13/14: a combinations.pl sweep trial saw ONE query at 4/10 on a fresh load, and 4 isolated runs (about 11,000 more queries) saw none, so the tail reaches 4 about
#      once per 10,000 queries; the floor is 3 (below every observation; it still catches a collapse, which the churn decay of PS-11823 produces by the thousand).
# The load is 5-30 INSERT statements; a few seconds on a release build, much slower on a debug build.  Throttled to one run per
# worker process every $VECTOR_POOL_CHECK_EVERY seconds (default 60; the other calls return SELECT 1), because otherwise it takes
# nearly all the thread time and starves the churn (measured: 0.4x turnover in 15 minutes instead of several).
ann_minilm_completeness_check:
	{ unless (defined $minilm_pool) { my $d = defined $ENV{VECTOR_POOL_DIR} ? $ENV{VECTOR_POOL_DIR} : 'rqg_data/pools'; open(my $h, '<', "$d/minilm384.vec") or die "pool: $!"; my @l = <$h>; close($h); chomp(@l); $minilm_pool = [ @l[0 .. 2699] ]; } unless (defined $minilm_qpool) { my $d = defined $ENV{VECTOR_POOL_DIR} ? $ENV{VECTOR_POOL_DIR} : 'rqg_data/pools'; open(my $h, '<', "$d/minilm384.vec") or die "pool: $!"; my @l = <$h>; close($h); chomp(@l); $minilm_qpool = [ @l[2700 .. scalar(@l) - 1] ]; } my $every = defined $ENV{VECTOR_POOL_CHECK_EVERY} ? $ENV{VECTOR_POOL_CHECK_EVERY} : 60; if (defined $minilm_cc_last and time() - $minilm_cc_last < $every) { return "SELECT 1"; } $minilm_cc_last = time(); my $t = "vxm_" . abs($$); my $n = (500, 1000, 1500)[$prng->uint16(0, 2)]; my $start = $prng->uint16(0, scalar(@$minilm_pool) - $n - 1); my @rows = @{$minilm_pool}[$start .. $start + $n - 1]; my $o = $prng->uint16(0, 2); if ($o == 1) { @rows = reverse(@rows); } elsif ($o == 2) { for (my $i = scalar(@rows) - 1; $i > 0; $i--) { my $j = $prng->uint16(0, $i); @rows[$i, $j] = @rows[$j, $i]; } } my $m = ('', '(M = 8)', '(M = 16)')[$prng->uint16(0, 2)]; my $zero = "STRING_TO_VECTOR('[" . join(',', (0) x 384) . "]')"; my $sql = "SET SESSION innodb_hnsw_ef_search = DEFAULT ; DROP TABLE IF EXISTS $t ; CREATE TABLE $t ( id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(384) NOT NULL, VECTOR KEY vk (v) TYPE hnsw $m ) ; "; for (my $i = 0; $i < $n; $i += 100) { my $e = $i + 99; $e = $n - 1 if $e > $n - 1; $sql .= "INSERT INTO $t VALUES " . join(', ', map { "(" . ($_ + 1) . ", STRING_TO_VECTOR('" . $rows[$_] . "'))" } ($i .. $e)) . " ; "; } $sql .= "SET SESSION innodb_hnsw_ef_search = 100000 ; SELECT ( SELECT COUNT(*) FROM $t ) - COUNT(DISTINCT id) AS rows_unreachable FROM ( SELECT id FROM $t FORCE INDEX (vk) ORDER BY DISTANCE(v, $zero, 'EUCLIDEAN') LIMIT 100000 ) x /* Validate 1 = 0 for row 1 */ ; SET SESSION innodb_hnsw_ef_search = DEFAULT ; "; foreach my $k (1 .. 4) { my $q = "STRING_TO_VECTOR('" . $minilm_qpool->[$prng->uint16(0, scalar(@$minilm_qpool) - 1)] . "')"; my $dist = "DISTANCE(v, $q, 'EUCLIDEAN')"; $sql .= "WITH e AS ( SELECT $dist AS d FROM $t USE INDEX () ORDER BY $dist LIMIT 10 ), a AS ( SELECT id, $dist AS d FROM $t ORDER BY $dist LIMIT 10 ) SELECT COUNT(DISTINCT id) AS recall10 FROM a WHERE d <= ( SELECT MAX(d) FROM e ) * 1.000001 + 0.000001 /* Validate 1 >= 3 for row 1 */ ; "; } $sql .= "DROP TABLE $t"; $sql } ;
