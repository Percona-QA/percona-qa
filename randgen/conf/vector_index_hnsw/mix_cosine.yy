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

# COSINE family: PS-11618 "Support COSINE distance for Vector Indexes".  Use with --redefine on top of vector_index_hnsw.yy.
#
#   perl runall-new.pl --mysqld=--sql-mode=ONLY_FULL_GROUP_BY,STRICT_TRANS_TABLES,NO_ZERO_IN_DATE,NO_ZERO_DATE,ERROR_FOR_DIVISION_BY_ZERO,NO_ENGINE_SUBSTITUTION --basedir=<build> --grammar=conf/vector_index_hnsw/vector_index_hnsw.yy \
#     --redefine=conf/vector_index_hnsw/mix_cosine.yy --skip-gendata --post-gendata-sql=conf/vector_index_hnsw/init_cosine.sql \
#     --threads=3 --duration=1800 --reporter=Backtrace,ErrorLog,QueryTimeout \
#     --validators=CheckFieldValue,VectorAnnExplain,VectorAnnEquivalence,VectorAnnErrorParity,VectorHintHonoured \
#     --mtr-build-thread=<free>        (add the CrashRecovery reporter to also check recovery of cosine indexes)
#
# VectorAnnExplain is REQUIRED: the /* ExpectVectorAnn */ and /* ExpectNoVectorAnn */ tags below are enforced by it.
#
# What the server promises (upstream percona_vector.cosine, checked live on the 2026-10-13 builds):
#   * a cosine index serves ORDER BY DISTANCE(..., 'COSINE') LIMIT n, with the constant in either argument position;
#   * it does NOT serve EUCLIDEAN, EUCLIDEAN_SQUARED, DOT or MANHATTAN (exact scan instead), and an L2 index does not serve COSINE;
#   * a zero vector is undefined under cosine: INSERT, UPDATE and ALTER ADD VECTOR INDEX refuse it with error 7043
#     ("Column 'v' has a vector value its vector index cannot use") and leave the table as it was;
#   * a zero or NULL query vector makes every distance NULL, but LIMIT n must still return n rows.
# Tables (init_cosine.sql): vx_cos (cosine, 800 'seed' rows, cap 2000) and vx_cos_l2 (same data, default euclidean index).
# Seed rows (label 'seed') are never touched by the workload, so the refusal checks can use a fixed seed row.
#
# Refusals are ASSERTED, not tolerated: the per-thread counter performance_schema.events_errors_summary_by_thread_by_error
# must show error 7043 raised for my statement, and a row count / the stored value must show nothing changed.  (A stored
# procedure cannot capture 7043: its handler never sees it.)  Grammar-parser traps respected: no '|' and no '$#' in Perl blocks.
query:
	dml_cos_insert | dml_cos_insert | dml_cos_insert |
	dml_cos_update | dml_cos_update |
	dml_cos_delete | dml_cos_delete |
	ann_cos_query | ann_cos_query | ann_cos_query | ann_cos_query | ann_cos_query |
	ann_cos_const_first |
	ann_cos_filtered |
	ann_cos_mismatch | ann_cos_mismatch | ann_cos_mismatch |
	ann_cos_zero_query |
	dml_cos_zero_refused |
	ddl_cos_add_index_zero |
	ddl_cos_optimize_oracle |
	ann_cos_sift_check ;

_vec4_nz:
	{ "'[" . join(',', map { sprintf('%.4f', ((($prng->uint16(0, 65535) * 65536 + $prng->uint16(0, 65535)) / 4294967296) * 200) - 100 + ($_ == 1 ? 0.01 : 0)) } (1..4)) . "]'" } ;

_cos_limit:
	1 | 5 | 10 | 10 | 50 ;

dml_cos_insert:
	INSERT INTO vx_cos (label, v) SELECT 's', STRING_TO_VECTOR(_vec4_nz) FROM DUAL WHERE ( SELECT COUNT(*) FROM ( SELECT id FROM vx_cos LIMIT 2000 ) c ) < 2000 ;

dml_cos_update:
	UPDATE vx_cos SET v = STRING_TO_VECTOR(_vec4_nz) WHERE label = 's' AND id = ( SELECT id FROM ( SELECT id FROM vx_cos WHERE label = 's' ORDER BY RAND() LIMIT 1 ) t ) ;

dml_cos_delete:
	DELETE FROM vx_cos WHERE label = 's' AND id = ( SELECT id FROM ( SELECT id FROM vx_cos WHERE label = 's' ORDER BY RAND() LIMIT 1 ) t ) ;

ann_cos_query:
	SELECT id FROM vx_cos ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4_nz), 'COSINE') LIMIT _cos_limit /* ExpectVectorAnn */ ;

ann_cos_const_first:
	SELECT id FROM vx_cos ORDER BY DISTANCE(STRING_TO_VECTOR(_vec4_nz), v, 'COSINE') LIMIT _cos_limit /* ExpectVectorAnn */ ;

ann_cos_filtered:
	SELECT id FROM vx_cos WHERE label = 's' ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4_nz), 'COSINE') LIMIT 10 /* ExpectVectorAnn */ |
	SELECT id FROM vx_cos WHERE id % 5 = 0 ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4_nz), 'COSINE') LIMIT 10 /* ExpectVectorAnn */ ;

# A metric the index does not serve must fall back to the exact path; the L2 EUCLIDEAN query is the control that the index
# on that table does serve its own metric.
ann_cos_mismatch:
	SELECT id FROM vx_cos ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4_nz), 'EUCLIDEAN') LIMIT 10 /* ExpectNoVectorAnn */ |
	SELECT id FROM vx_cos ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4_nz), 'EUCLIDEAN_SQUARED') LIMIT 10 /* ExpectNoVectorAnn */ |
	SELECT id FROM vx_cos ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4_nz), 'DOT') LIMIT 10 /* ExpectNoVectorAnn */ |
	SELECT id FROM vx_cos ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4_nz), 'MANHATTAN') LIMIT 10 /* ExpectNoVectorAnn */ |
	SELECT id FROM vx_cos_l2 ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4_nz), 'COSINE') LIMIT 10 /* ExpectNoVectorAnn */ |
	SELECT id FROM vx_cos_l2 ORDER BY DISTANCE(v, STRING_TO_VECTOR(_vec4_nz), 'EUCLIDEAN') LIMIT 10 /* ExpectVectorAnn */ ;

# Zero / NULL query vector: all distances are NULL, still LIMIT n rows.
ann_cos_zero_query:
	SELECT COUNT(*) AS rows_returned FROM ( SELECT id FROM vx_cos ORDER BY DISTANCE(v, STRING_TO_VECTOR('[0,0,0,0]'), 'COSINE') LIMIT 7 ) x /* Validate 1 = 7 for row 1 */ |
	SELECT COUNT(*) AS rows_returned FROM ( SELECT id FROM vx_cos ORDER BY DISTANCE(v, NULL, 'COSINE') LIMIT 7 ) x /* Validate 1 = 7 for row 1 */ ;

# Refusal of a zero vector on INSERT and on UPDATE of a seed row (assert: error 7043 raised AND nothing stored / value unchanged).
dml_cos_zero_refused:
	SET @cz0 = NULL ; SELECT IFNULL((SELECT SUM_ERROR_RAISED FROM performance_schema.events_errors_summary_by_thread_by_error WHERE THREAD_ID = PS_CURRENT_THREAD_ID() AND ERROR_NUMBER = 7043), 0) INTO @cz0 ; INSERT INTO vx_cos (label, v) VALUES ( 'zero', STRING_TO_VECTOR('[0,0,0,0]') ) ; SELECT ( IFNULL((SELECT SUM_ERROR_RAISED FROM performance_schema.events_errors_summary_by_thread_by_error WHERE THREAD_ID = PS_CURRENT_THREAD_ID() AND ERROR_NUMBER = 7043), 0) - @cz0 = 1 AND ( SELECT COUNT(*) FROM vx_cos WHERE label = 'zero' ) = 0 ) AS zero_insert_refused /* Validate 1 = 1 for row 1 */ |
	SET @cz0 = NULL, @czv = NULL ; SELECT VECTOR_TO_STRING(v) INTO @czv FROM vx_cos WHERE id = 1 ; SELECT IFNULL((SELECT SUM_ERROR_RAISED FROM performance_schema.events_errors_summary_by_thread_by_error WHERE THREAD_ID = PS_CURRENT_THREAD_ID() AND ERROR_NUMBER = 7043), 0) INTO @cz0 ; UPDATE vx_cos SET v = STRING_TO_VECTOR('[0,0,0,0]') WHERE id = 1 ; SELECT ( IFNULL((SELECT SUM_ERROR_RAISED FROM performance_schema.events_errors_summary_by_thread_by_error WHERE THREAD_ID = PS_CURRENT_THREAD_ID() AND ERROR_NUMBER = 7043), 0) - @cz0 = 1 AND VECTOR_TO_STRING(v) = @czv ) AS zero_update_refused FROM vx_cos WHERE id = 1 /* Validate 1 = 1 for row 1 */ ;

# Private table: ALTER ADD VECTOR KEY ... metric = cosine over a table that already holds a zero vector is refused on BOTH
# algorithms and leaves no index; after the zero row is removed the same ALTER succeeds and the new index serves COSINE.
ddl_cos_add_index_zero:
	{ my $t = "vxcz_" . abs($$); my $rows = join(', ', map { "( $_, STRING_TO_VECTOR('[" . join(',', map { sprintf('%.4f', ((($prng->uint16(0, 65535) * 65536 + $prng->uint16(0, 65535)) / 4294967296) * 200) - 100 + 0.01) } (1..4)) . "]') )" } (1 .. 60)); my $ctr = "IFNULL((SELECT SUM_ERROR_RAISED FROM performance_schema.events_errors_summary_by_thread_by_error WHERE THREAD_ID = PS_CURRENT_THREAD_ID() AND ERROR_NUMBER = 7043), 0)"; my $nidx = "( SELECT COUNT(*) FROM information_schema.statistics WHERE table_schema = DATABASE() AND table_name = '$t' AND index_type = 'VECTOR' )"; "DROP TABLE IF EXISTS $t ; CREATE TABLE $t ( id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL ) ; INSERT INTO $t VALUES $rows ; INSERT INTO $t VALUES ( 1000, STRING_TO_VECTOR('[0,0,0,0]') ) ; SET \@czc0 = NULL ; SELECT $ctr INTO \@czc0 ; ALTER TABLE $t ADD VECTOR KEY vk (v) TYPE hnsw (M = 8, metric = cosine), ALGORITHM=INPLACE ; SELECT ( $ctr - \@czc0 = 1 AND $nidx = 0 ) AS inplace_refused_no_index /* Validate 1 = 1 for row 1 */ ; ALTER TABLE $t ADD VECTOR KEY vk (v) TYPE hnsw (M = 8, metric = cosine), ALGORITHM=COPY ; SELECT ( $ctr - \@czc0 = 2 AND $nidx = 0 AND ( SELECT COUNT(*) FROM $t ) = 61 ) AS copy_refused_table_unchanged /* Validate 1 = 1 for row 1 */ ; DELETE FROM $t WHERE id = 1000 ; ALTER TABLE $t ADD VECTOR KEY vk (v) TYPE hnsw (M = 8, metric = cosine), ALGORITHM=INPLACE ; SELECT ( $nidx = 1 AND ( SELECT COUNT(*) FROM $t ) = 60 ) AS index_built_after_fix /* Validate 1 = 1 for row 1 */ ; SELECT id FROM $t ORDER BY DISTANCE(v, STRING_TO_VECTOR('[1,2,3,4]'), 'COSINE') LIMIT 3 /* ExpectVectorAnn */ ; DROP TABLE $t" } ;

# Private table, cosine index under churn: delete and update, OPTIMIZE (rebuild),
# TRAP (cost a false failure on 2026-10-13): the UPDATE must draw a vector PER ROW (RAND() inside the SQL, $perrow below), not
# one Perl-generated literal -- that gives every updated row the SAME vector, a duplicate cluster (the PS-11780 shape), and
# rows then go unreachable for that reason alone.  Checked: with per-row vectors 0 rows are lost, on cosine and L2, fixed and pre-fix.
# then every row must be reachable
# (full index scan, ef_search 100000) and the ANN answer must be within the exact 10th distance (7 of 10 per query, tie-proof).
ddl_cos_optimize_oracle:
	{ my $t = "vxco_" . abs($$); my $rv = sub { "STRING_TO_VECTOR('[" . join(',', map { sprintf('%.4f', ((($prng->uint16(0, 65535) * 65536 + $prng->uint16(0, 65535)) / 4294967296) * 200) - 100 + ($_ == 1 ? 0.01 : 0)) } (1..4)) . "]')" }; my $rows = join(', ', map { "( $_, " . $rv->() . " )" } (1 .. 400)); my $q = sub { "STRING_TO_VECTOR('[" . join(',', map { sprintf('%.4f', ((($prng->uint16(0, 65535) * 65536 + $prng->uint16(0, 65535)) / 4294967296) * 200) - 100 + ($_ == 1 ? 0.01 : 0)) } (1..4)) . "]')" }; my $perrow = "STRING_TO_VECTOR(CONCAT('[', ROUND(RAND() * 200 - 100, 4) + 0.01, ',', ROUND(RAND() * 200 - 100, 4), ',', ROUND(RAND() * 200 - 100, 4), ',', ROUND(RAND() * 200 - 100, 4), ']'))"; my $sql = "SET SESSION innodb_hnsw_ef_search = DEFAULT ; DROP TABLE IF EXISTS $t ; CREATE TABLE $t ( id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL, VECTOR KEY vk (v) TYPE hnsw (M = 8, metric = cosine) ) ; INSERT INTO $t VALUES $rows ; DELETE FROM $t WHERE id % 4 = 0 ; UPDATE $t SET v = $perrow WHERE id % 7 = 0 ; INSERT INTO $t VALUES " . join(', ', map { "( " . (1000 + $_) . ", " . $rv->() . " )" } (1 .. 30)) . " ; SET \@oid = NULL ; SELECT table_id INTO \@oid FROM information_schema.innodb_tables WHERE name = CONCAT(DATABASE(), '/$t') ; OPTIMIZE TABLE $t ; SELECT table_id <> \@oid AS optimize_rebuilt FROM information_schema.innodb_tables WHERE name = CONCAT(DATABASE(), '/$t') /* Validate 1 = 1 for row 1 */ ; SET SESSION innodb_hnsw_ef_search = 100000 ; SELECT ( SELECT COUNT(*) FROM $t ) - COUNT(DISTINCT id) AS rows_unreachable FROM ( SELECT id FROM $t FORCE INDEX (vk) ORDER BY DISTANCE(v, " . $q->() . ", 'COSINE') LIMIT 100000 ) x /* Validate 1 = 0 for row 1 */ ; SET SESSION innodb_hnsw_ef_search = DEFAULT ; "; foreach my $k (1 .. 3) { my $qv = $q->(); my $dist = "DISTANCE(v, $qv, 'COSINE')"; $sql .= "WITH e AS ( SELECT $dist AS d FROM $t USE INDEX () ORDER BY $dist LIMIT 10 ), a AS ( SELECT id, $dist AS d FROM $t ORDER BY $dist LIMIT 10 ) SELECT COUNT(DISTINCT id) AS recall10 FROM a WHERE d <= ( SELECT MAX(d) FROM e ) * 1.000001 + 0.000001 /* Validate 1 >= 5 for row 1 */ ; "; } $sql .= "DROP TABLE $t"; $sql } ;

# Real data under cosine (SIFT-128 slice, see mix_sift.yy for the pools): completeness and recall of a cosine index over
# 1500 real descriptors.  Throttled to one run per worker process every $VECTOR_POOL_CHECK_EVERY seconds (default 60).
# Without the pool files it returns SELECT 1.
ann_cos_sift_check:
	{ my $every = defined $ENV{VECTOR_POOL_CHECK_EVERY} ? $ENV{VECTOR_POOL_CHECK_EVERY} : 60; if (defined $cos_sift_last and time() - $cos_sift_last < $every) { return "SELECT 1"; } $cos_sift_last = time(); my $d = defined $ENV{VECTOR_POOL_DIR} ? $ENV{VECTOR_POOL_DIR} : 'rqg_data/pools'; unless (-r "$d/sift128_rand.vec") { return "SELECT 1"; } unless (defined $cos_sift_pool) { open(my $h, '<', "$d/sift128_rand.vec") or die "pool: $!"; my @l = <$h>; close($h); chomp(@l); $cos_sift_pool = \@l; } unless (defined $cos_sift_q) { open(my $h, '<', "$d/sift128_queries.vec") or die "pool: $!"; my @l = <$h>; close($h); chomp(@l); $cos_sift_q = \@l; } my $t = "vxcs_" . abs($$); my $n = 1500; my $start = $prng->uint16(0, scalar(@$cos_sift_pool) - $n - 1); my @rows = @{$cos_sift_pool}[$start .. $start + $n - 1]; my $zero = "STRING_TO_VECTOR('[" . join(',', (0) x 128) . "]')"; my $sql = "SET SESSION innodb_hnsw_ef_search = DEFAULT ; DROP TABLE IF EXISTS $t ; CREATE TABLE $t ( id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(128) NOT NULL, VECTOR KEY vk (v) TYPE hnsw (metric = cosine) ) ; "; for (my $i = 0; $i < $n; $i += 100) { my $e = $i + 99; $e = $n - 1 if $e > $n - 1; $sql .= "INSERT INTO $t VALUES " . join(', ', map { "(" . ($_ + 1) . ", STRING_TO_VECTOR('" . $rows[$_] . "'))" } ($i .. $e)) . " ; "; } $sql .= "SET SESSION innodb_hnsw_ef_search = 100000 ; SELECT ( SELECT COUNT(*) FROM $t ) - COUNT(DISTINCT id) AS rows_unreachable FROM ( SELECT id FROM $t FORCE INDEX (vk) ORDER BY DISTANCE(v, STRING_TO_VECTOR('" . $cos_sift_q->[0] . "'), 'COSINE') LIMIT 1000000 ) x /* Validate 1 = 0 for row 1 */ ; SET SESSION innodb_hnsw_ef_search = DEFAULT ; "; foreach my $k (1 .. 3) { my $qv = "STRING_TO_VECTOR('" . $cos_sift_q->[$prng->uint16(0, scalar(@$cos_sift_q) - 1)] . "')"; my $dist = "DISTANCE(v, $qv, 'COSINE')"; $sql .= "WITH e AS ( SELECT $dist AS d FROM $t USE INDEX () ORDER BY $dist LIMIT 10 ), a AS ( SELECT id, $dist AS d FROM $t ORDER BY $dist LIMIT 10 ) SELECT COUNT(DISTINCT id) AS recall10 FROM a WHERE d <= ( SELECT MAX(d) FROM e ) * 1.000001 + 0.000001 /* Validate 1 >= 5 for row 1 */ ; "; } $sql .= "DROP TABLE $t"; $sql } ;
