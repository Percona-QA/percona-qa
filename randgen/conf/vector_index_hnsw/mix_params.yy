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

# Index-parameter family: PS-11612 "Store resolved HNSW parameters in the data dictionary".  Use with --redefine on top of vector_index_hnsw.yy.
#
#   perl runall-new.pl --mysqld=--sql-mode=ONLY_FULL_GROUP_BY,STRICT_TRANS_TABLES,NO_ZERO_IN_DATE,NO_ZERO_DATE,ERROR_FOR_DIVISION_BY_ZERO,NO_ENGINE_SUBSTITUTION --basedir=<build> --grammar=conf/vector_index_hnsw/vector_index_hnsw.yy \
#     --redefine=conf/vector_index_hnsw/mix_params.yy --skip-gendata --post-gendata-sql=conf/vector_index_hnsw/init_params.sql \
#     --threads=3 --duration=1200 --reporter=Backtrace,ErrorLog,QueryTimeout \
#     --validators=CheckFieldValue,VectorIndexParams,VectorAnnEquivalence,VectorAnnErrorParity \
#     --mtr-build-thread=<free>
#   Second phase on the RESTARTED server (the stored values must survive): the same command plus --start-dirty and the same --vardir
#   (leave out --skip-gendata/--post-gendata-sql, --start-dirty skips them anyway).  See README "Index parameters (PS-11612)".
#
# VectorIndexParams is REQUIRED: the /* ExpectVectorParams ... */ tags below are enforced by it (CheckFieldValue compares numbers, and
# SHOW CREATE TABLE text is the only non-debug view of what the data dictionary holds).
#
# What the server promises (upstream percona_vector.dd_params_resolved, checked live on the 2026-10-13 builds):
#   * an index created with no option list, or only some options, is shown and stored with ALL of M, ef_construction and metric:
#     `M`=25, `ef_construction`=200, `metric`=`euclidean` for whatever the user left out;
#   * names and values are canonical: m = 006 / ef_construction = 064 / metric = COSINE are stored as M=6 / 64 / cosine;
#   * M is 2..200 and ef_construction is 1..4096, anything else (and non-numbers, ef_runtime, unknown metrics) is refused and no table appears;
#   * the set survives a restart, a rebuilding ALTER (INPLACE and COPY), OPTIMIZE, RENAME and CREATE TABLE ... LIKE;
#   * a prepared CREATE gives the same definition on every execution.
# Left out ON PURPOSE: (M = 8, M = 16) -- a duplicate option is accepted and the last one wins (PS-11588, still open).
# Tables: vx_par_keep (init_params.sql) holds the NON-default set M=8 ef_construction=48 metric=cosine and is asserted over and over; every
# other table is private to the worker process (vxp_<pid>), created and dropped inside one rule.
#
# The small ANN check at the end of a create/alter rule only runs when the generated index is a sane graph (M >= 8 and ef_construction >= 32):
# a 30-row graph with M = 2 or ef_construction = 1 can legitimately miss rows (PS-11780 / PS-11828 class) and that is not what this family tests.
# Grammar-parser traps respected: no '|' and no '#' (so no '$#array') anywhere inside a Perl block.
query:
	params_create_check | params_create_check | params_create_check |
	params_bounds_refused | params_bounds_refused |
	params_alter_check | params_alter_check | params_alter_check |
	params_prepared |
	params_keep_check | params_keep_check |
	params_keep_rebuild |
	params_keep_dml | params_keep_dml | params_keep_dml |
	params_keep_ann | params_keep_ann ;

# Defines $par_gen once per worker process: it returns ( option-list-text, expectation-tag-text, metric, M, ef_construction ) for a random
# valid option set, with the values the server must show.  Boundaries (M 2 / 200, ef_construction 1 / 4096) are drawn a quarter of the time;
# option names and values come in odd spellings (m, 006, COSINE, any order).
par_init:
	{ unless (defined $par_rows) { $par_rows = "WITH RECURSIVE s(n) AS ( SELECT 1 UNION ALL SELECT n + 1 FROM s WHERE n < 30 ) SELECT n, STRING_TO_VECTOR(CONCAT('[', n, ',', n * 2 + 1, ',3,4]')) FROM s"; } unless (defined $par_gen) { $par_gen = sub { my %w = (M => 25, ef_construction => 200, metric => 'euclidean'); my @o; my $edge = ((($prng->uint16(0, 65535) * 65536 + $prng->uint16(0, 65535)) / 4294967296) < 0.25); if ($edge or (($prng->uint16(0, 65535) * 65536 + $prng->uint16(0, 65535)) / 4294967296) < 0.6) { my $m = $edge ? (2, 200)[$prng->uint16(0, 1)] : 2 + $prng->uint16(0, 198); $w{M} = $m; push @o, (((($prng->uint16(0, 65535) * 65536 + $prng->uint16(0, 65535)) / 4294967296) < 0.5) ? "M = $m" : "m = " . sprintf('%03d', $m)); } if ($edge or (($prng->uint16(0, 65535) * 65536 + $prng->uint16(0, 65535)) / 4294967296) < 0.5) { my $e = $edge ? (1, 4096)[$prng->uint16(0, 1)] : 1 + $prng->uint16(0, 4095); $w{ef_construction} = $e; push @o, "ef_construction = " . (((($prng->uint16(0, 65535) * 65536 + $prng->uint16(0, 65535)) / 4294967296) < 0.3) ? sprintf('%04d', $e) : $e); } if ((($prng->uint16(0, 65535) * 65536 + $prng->uint16(0, 65535)) / 4294967296) < 0.5) { my $c = ((($prng->uint16(0, 65535) * 65536 + $prng->uint16(0, 65535)) / 4294967296) < 0.5) ? 'cosine' : 'euclidean'; $w{metric} = $c; push @o, "metric = " . (((($prng->uint16(0, 65535) * 65536 + $prng->uint16(0, 65535)) / 4294967296) < 0.3) ? uc($c) : $c); } for (my $i = scalar(@o) - 1; $i > 0; $i--) { my $j = $prng->uint16(0, $i); @o[$i, $j] = @o[$j, $i]; } return ((scalar(@o) ? " (" . join(", ", @o) . ")" : ""), "M=$w{M} ef_construction=$w{ef_construction} metric=$w{metric}", $w{metric}, $w{M}, $w{ef_construction}); }; } "" } ;

# The 30 rows [n, 2n+1, 3, 4] every private table gets are in $par_rows (set in par_init): non-zero (cosine refuses zero vectors); [7,15,3,4] is row 7 and the only
# row proportional to itself.  (A grammar rule cannot be used for it: the text is built inside Perl strings, where rule names are not expanded.)

_par_vec4:
	{ "'[" . join(',', map { sprintf('%.4f', ((($prng->uint16(0, 65535) * 65536 + $prng->uint16(0, 65535)) / 4294967296) * 200) - 100 + ($_ == 1 ? 0.01 : 0)) } (1..4)) . "]'" } ;

# A fresh table with a random valid option set: the definition must show the resolved set, and (for a sane graph) a 30-row ANN must find row 7.
params_create_check:
	par_init { my ($list, $exp, $metric, $m, $ef) = $par_gen->(); my $t = "vxp_" . abs($$); my $q = ($metric eq 'cosine') ? 'COSINE' : 'EUCLIDEAN'; my $ann = ($m >= 8 and $ef >= 32) ? "SELECT id FROM $t ORDER BY DISTANCE(v, STRING_TO_VECTOR('[7,15,3,4]'), '$q') LIMIT 1 /* Validate 1 = 7 for row 1 */" : "SELECT COUNT(*) FROM $t /* Validate 1 = 30 for row 1 */"; "DROP TABLE IF EXISTS $t ; CREATE TABLE $t ( id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL, VECTOR KEY vk (v) TYPE hnsw$list ) ; SHOW CREATE TABLE $t /* ExpectVectorParams $exp */ ; INSERT INTO $t $par_rows ; $ann ; DROP TABLE $t" } ;

# An invalid option list is refused and leaves no table behind.
params_bounds_refused:
	{ my @bad = ("ef_construction = 0", "ef_construction = 4097", "ef_construction = abc", "ef_construction = -5", "ef_construction = 8.5", "M = 1", "M = 201", "M = abc", "metric = foo", "metric = manhattan", "ef_runtime = 10"); my $b = $bad[$prng->uint16(0, scalar(@bad) - 1)]; my $t = "vxp_" . abs($$) . "_b"; "DROP TABLE IF EXISTS $t ; CREATE TABLE $t ( id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL, VECTOR KEY vk (v) TYPE hnsw ($b) ) ; SELECT COUNT(*) FROM information_schema.tables WHERE table_schema = 'test' AND table_name = '$t' /* Validate 1 = 0 for row 1 */ ; DROP TABLE IF EXISTS $t" } ;

# DDL on an existing table: ADD VECTOR KEY, CREATE VECTOR INDEX, INPLACE replace (resolved from the NEW statement alone, not inherited from the old key),
# rebuilds and RENAME, and CREATE TABLE ... LIKE.
params_alter_check:
	par_init { my ($la, $ea) = $par_gen->(); my ($lb, $eb) = $par_gen->(); my $t = "vxp_" . abs($$) . "_a"; my $tr = $t . "_r"; my $tl = $t . "_l"; my $hdr = "DROP TABLE IF EXISTS $t ; DROP TABLE IF EXISTS $tr ; DROP TABLE IF EXISTS $tl ; "; my $nok = "CREATE TABLE $t ( id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL ) ; INSERT INTO $t "; my $wk = "CREATE TABLE $t ( id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL, VECTOR KEY vk (v) TYPE hnsw$la ) ; INSERT INTO $t "; my $rows = $par_rows . " ; "; my $tail = " ; DROP TABLE IF EXISTS $t ; DROP TABLE IF EXISTS $tr ; DROP TABLE IF EXISTS $tl"; my $v = $prng->uint16(0, 4); my $sql; if ($v == 0) { $sql = $hdr . $nok . $rows . "ALTER TABLE $t ADD VECTOR KEY vk (v) TYPE hnsw$la ; SHOW CREATE TABLE $t /* ExpectVectorParams $ea */" } elsif ($v == 1) { $sql = $hdr . $nok . $rows . "CREATE VECTOR INDEX vk ON $t (v) TYPE hnsw$la ; SHOW CREATE TABLE $t /* ExpectVectorParams $ea */" } elsif ($v == 2) { $sql = $hdr . $wk . $rows . "ALTER TABLE $t DROP KEY vk, ADD VECTOR KEY vk2 (v) TYPE hnsw$lb, ALGORITHM=INPLACE, LOCK=SHARED ; SHOW CREATE TABLE $t /* ExpectVectorParams $eb */" } elsif ($v == 3) { my @ops = ("OPTIMIZE TABLE $t", "ALTER TABLE $t ENGINE=InnoDB, ALGORITHM=COPY", "ALTER TABLE $t ADD COLUMN extra INT, ALGORITHM=INPLACE", "ALTER TABLE $t FORCE"); my $op = $ops[$prng->uint16(0, scalar(@ops) - 1)]; $sql = $hdr . $wk . $rows . "$op ; SHOW CREATE TABLE $t /* ExpectVectorParams $ea */ ; RENAME TABLE $t TO $tr ; SHOW CREATE TABLE $tr /* ExpectVectorParams $ea */" } else { $sql = $hdr . $wk . $rows . "CREATE TABLE $tl LIKE $t ; SHOW CREATE TABLE $tl /* ExpectVectorParams $ea */" } $sql . $tail } ;

# A prepared CREATE TABLE executed twice (the parsed key is shared between executions) shows the same resolved set both times.
params_prepared:
	par_init { my ($list, $exp) = $par_gen->(); my $t = "vxp_" . abs($$) . "_p"; "DROP TABLE IF EXISTS $t ; PREPARE par_$t FROM 'CREATE TABLE $t ( id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL, VECTOR KEY vk (v) TYPE hnsw$list )' ; EXECUTE par_$t ; SHOW CREATE TABLE $t /* ExpectVectorParams $exp */ ; DROP TABLE $t ; EXECUTE par_$t ; SHOW CREATE TABLE $t /* ExpectVectorParams $exp */ ; DROP TABLE $t ; DEALLOCATE PREPARE par_$t" } ;

# The long-lived table with the non-default set: it must keep showing it, whatever happens to it (and across a restart, in phase two).
params_keep_check:
	SHOW CREATE TABLE test.vx_par_keep /* ExpectVectorParams M=8 ef_construction=48 metric=cosine */ ;

params_keep_rebuild:
	OPTIMIZE TABLE test.vx_par_keep ; SHOW CREATE TABLE test.vx_par_keep /* ExpectVectorParams M=8 ef_construction=48 metric=cosine */ |
	ALTER TABLE test.vx_par_keep ENGINE=InnoDB, ALGORITHM=COPY ; SHOW CREATE TABLE test.vx_par_keep /* ExpectVectorParams M=8 ef_construction=48 metric=cosine */ |
	ALTER TABLE test.vx_par_keep FORCE ; SHOW CREATE TABLE test.vx_par_keep /* ExpectVectorParams M=8 ef_construction=48 metric=cosine */ ;

params_keep_dml:
	INSERT INTO test.vx_par_keep (k, v) SELECT 1, STRING_TO_VECTOR(_par_vec4) FROM DUAL WHERE ( SELECT COUNT(*) FROM ( SELECT id FROM test.vx_par_keep LIMIT 2000 ) c ) < 2000 |
	UPDATE test.vx_par_keep SET v = STRING_TO_VECTOR(_par_vec4) WHERE id = ( SELECT id FROM ( SELECT id FROM test.vx_par_keep ORDER BY RAND() LIMIT 1 ) t ) |
	DELETE FROM test.vx_par_keep WHERE id = ( SELECT id FROM ( SELECT id FROM test.vx_par_keep ORDER BY RAND() LIMIT 1 ) t ) ;

params_keep_ann:
	SELECT id FROM test.vx_par_keep ORDER BY DISTANCE(v, STRING_TO_VECTOR(_par_vec4), 'COSINE') LIMIT 10 ;
