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

# Memory-accounting family: PS-11750 "Innodb_hnsw_memory_used" (the bytes held by all HNSW graph arenas, the number innodb_hnsw_max_memory is compared with).
# SINGLE-THREAD, STANDALONE grammar (not a --redefine): the counter is server-global, so exact arithmetic needs every other graph in the server to stand still.
#
#   perl runall-new.pl --mysqld=--sql-mode=ONLY_FULL_GROUP_BY,STRICT_TRANS_TABLES,NO_ZERO_IN_DATE,NO_ZERO_DATE,ERROR_FOR_DIVISION_BY_ZERO,NO_ENGINE_SUBSTITUTION --basedir=<build> --grammar=conf/vector_index_hnsw/mix_memory.yy --skip-gendata \
#     --threads=1 --duration=300 --reporters=Backtrace,ErrorLog,QueryTimeout,VectorMemoryAccounting --validators=CheckFieldValue \
#     --mysqld=--general-log=OFF --mtr-build-thread=<free>
#   (VectorMemoryAccounting LAST: its end-of-run check drops every table with a vector index and asserts the counter is exactly 0.)
#
# What each rule promises (all measured on the 2026-10-21 builds, release/debug/ASan; ps11750_check.py T1..T8, ps11750_scope_check.py S3):
#   mem_lifecycle   create, insert N rows: the counter grew by ~(4*dims + 16*M + 50) * N (band: -10% / +10% and two 64 KB slabs, the slab is the step size);
#                   DROP TABLE gives back EXACTLY what was taken.
#   mem_free_exact  two tables add up (the second one's growth is in the band) and dropping the first leaves EXACTLY the second's share.
#   mem_ddl         TRUNCATE, ALTER ... DROP KEY, DROP TABLE, DROP DATABASE free the graph exactly; RENAME (same and cross schema) does not change the counter.
#   mem_failing_dml 30 failing INSERTs (duplicate key, wrong dimension, NULL) change the counter by exactly 0.
#   mem_cap_build   cap at 0.5 of the graph: ALTER ... ADD VECTOR KEY is refused, the index is not created and NOTHING is left counted; cap at 1.6: it works.
#   mem_cap_optimize cap at 1.5 x the loaded graph: OPTIMIZE is refused and EXACTLY the old graph stays counted; at 2.5 x it is accepted (rows intact, counter sane).
#   mem_cap_fill    cap ~0.6 MB above the baseline, ~1.7 MB inserted: some INSERT is refused, the counter stops at the cap and overshoots by at most 8 slabs.
# Every rule ends by dropping its tables, restores innodb_hnsw_max_memory, and works relative to a baseline read at its start (@mb), so a leftover from an earlier rule
# shows up as a failure of THAT rule and not as noise in the others.  The reporter's end-of-run check then asserts the absolute 0.
#
# Not here (standalone scripts, they need RSS / restart / eviction): node map and scratch space (ps11750_scope_check.py S4/S5), eviction (S2), restart (T6).
# Grammar-parser traps respected: no '|' and no '#' inside a Perl block, '@' in SQL only inside single quotes (a double-quoted Perl string would interpolate an array).
query:
	mem_lifecycle | mem_lifecycle | mem_lifecycle |
	mem_free_exact | mem_free_exact |
	mem_ddl | mem_ddl | mem_ddl |
	mem_failing_dml |
	mem_cap_build |
	mem_cap_optimize |
	mem_cap_fill ;

# Defines the per-worker helpers once.  Everything is a code ref returning SQL text, because rule names are not expanded inside Perl strings.
mem_init:
	{ unless (defined $mem_ready) { $mem_ready = 1; $mem_gs = "FROM performance_schema.global_status WHERE variable_name = 'Innodb_hnsw_memory_used'"; $mem_set = 'SET SESSION cte_max_recursion_depth = 100000'; $mem_base = 'SELECT CAST(variable_value AS SIGNED) INTO @mb ' . $mem_gs; $mem_oldcap = 'SELECT @@global.innodb_hnsw_max_memory INTO @oldcap'; $mem_restore = 'SET @rs = CONCAT(\'SET GLOBAL innodb_hnsw_max_memory = \', @oldcap) ; PREPARE mrs FROM @rs ; EXECUTE mrs ; DEALLOCATE PREPARE mrs'; $mem_model = sub { my ($d, $m) = @_; return 4 * $d + 16 * $m + 50; }; $mem_vec = sub { my $d = shift; return "STRING_TO_VECTOR(CONCAT('[', CONCAT_WS(',', " . join(',', map { 'ROUND(RAND()*2-1,3)' } (1..$d)) . "), ']'))"; }; $mem_mk = sub { my ($t, $d, $m, $key) = @_; return "DROP TABLE IF EXISTS $t ; CREATE TABLE $t ( id BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT, v VECTOR($d) NOT NULL" . ($key ? ", VECTOR KEY vk (v) TYPE hnsw (M = $m)" : "") . " )"; }; $mem_load = sub { my ($t, $n, $d) = @_; return "INSERT INTO $t (v) SELECT " . $mem_vec->($d) . " FROM ( WITH RECURSIVE s(n) AS ( SELECT 1 UNION ALL SELECT n + 1 FROM s WHERE n < $n ) SELECT n FROM s ) q"; }; $mem_delta = "SELECT CAST(variable_value AS SIGNED) - \@mb $mem_gs"; $mem_snap = sub { my $v = shift; return "SELECT CAST(variable_value AS SIGNED) - \@mb INTO $v $mem_gs"; }; $mem_eq = sub { my ($expr, $val) = @_; return "SELECT CAST(variable_value AS SIGNED) - \@mb - ($expr) $mem_gs /* Validate 1 = $val for row 1 */"; }; $mem_band = sub { my ($expr, $n, $d, $m) = @_; my $mod = $mem_model->($d, $m) * $n; my $lo = int(0.9 * $mod) - 131072; my $hi = int(1.1 * $mod) + 131072; return "SELECT ($expr) BETWEEN $lo AND $hi /* Validate 1 = 1 for row 1 */"; }; $mem_setcap = sub { my ($base_expr, $add_expr) = @_; return "SET \@cs = CONCAT('SET GLOBAL innodb_hnsw_max_memory = ', $base_expr + $add_expr) ; PREPARE mcs FROM \@cs ; EXECUTE mcs ; DEALLOCATE PREPARE mcs"; }; } "" } ;

# Create, load, measure the growth, drop: the counter is back at the baseline exactly.
mem_lifecycle:
	mem_init { my $d = (4, 16, 32)[$prng->uint16(0, 2)]; my $m = (4, 8, 16)[$prng->uint16(0, 2)]; my $n = 300 + $prng->uint16(0, 1699); my $t = "vxm_" . abs($$); join(' ; ', $mem_set, $mem_base, $mem_mk->($t, $d, $m, 1), $mem_load->($t, $n, $d), $mem_band->('SELECT CAST(variable_value AS SIGNED) - @mb ' . $mem_gs, $n, $d, $m), "DROP TABLE $t", $mem_eq->('0', 0)) } ;

# Two tables add up and one drop frees exactly one table's share.
mem_free_exact:
	mem_init { my $d1 = (4, 16, 32)[$prng->uint16(0, 2)]; my $m1 = (4, 8, 16)[$prng->uint16(0, 2)]; my $n1 = 300 + $prng->uint16(0, 1199); my $d2 = (4, 16, 32)[$prng->uint16(0, 2)]; my $m2 = (4, 8, 16)[$prng->uint16(0, 2)]; my $n2 = 300 + $prng->uint16(0, 1199); my $a = "vxm_" . abs($$) . "_a"; my $b = "vxm_" . abs($$) . "_b"; join(' ; ', $mem_set, $mem_base, $mem_mk->($a, $d1, $m1, 1), $mem_load->($a, $n1, $d1), $mem_snap->('@ua'), $mem_mk->($b, $d2, $m2, 1), $mem_load->($b, $n2, $d2), $mem_snap->('@uab'), $mem_band->('@uab - @ua', $n2, $d2, $m2), "DROP TABLE $a", $mem_eq->('@uab - @ua', 0), "DROP TABLE $b", $mem_eq->('0', 0)) } ;

# DDL that must free the graph exactly (or leave the counter alone).
mem_ddl:
	mem_init { my $d = (4, 16, 32)[$prng->uint16(0, 2)]; my $m = (4, 8, 16)[$prng->uint16(0, 2)]; my $n = 400 + $prng->uint16(0, 1199); my $t = "vxm_" . abs($$); my $db = "vxm_db_" . abs($$); my $v = $prng->uint16(0, 5); my @s = ($mem_set, $mem_base, $mem_mk->($t, $d, $m, 1), $mem_load->($t, $n, $d), $mem_snap->('@u1')); if ($v == 0) { push @s, "TRUNCATE TABLE $t", $mem_eq->('0', 0), "DROP TABLE $t" } elsif ($v == 1) { push @s, "ALTER TABLE $t DROP KEY vk", $mem_eq->('0', 0), "DROP TABLE $t" } elsif ($v == 2) { push @s, "RENAME TABLE $t TO ${t}_r", $mem_eq->('@u1', 0), "DROP TABLE ${t}_r" } elsif ($v == 3) { push @s, "CREATE DATABASE IF NOT EXISTS $db", "RENAME TABLE $t TO $db.x", $mem_eq->('@u1', 0), "DROP TABLE $db.x", "DROP DATABASE $db" } elsif ($v == 4) { push @s, "CREATE DATABASE IF NOT EXISTS $db", "RENAME TABLE $t TO $db.x", "DROP DATABASE $db" } else { push @s, "DROP TABLE $t" } push @s, $mem_eq->('0', 0); join(' ; ', @s) } ;

# Statements that fail must not move the counter.
mem_failing_dml:
	mem_init { my $d = (4, 8, 16)[$prng->uint16(0, 2)]; my $t = "vxm_" . abs($$); my @bad; for my $i (1..10) { push @bad, "INSERT INTO $t (id, v) VALUES (1, " . $mem_vec->($d) . ")", "INSERT INTO $t (v) VALUES (STRING_TO_VECTOR('[1,2,3]'))", "INSERT INTO $t (v) VALUES (NULL)"; } join(' ; ', $mem_set, $mem_base, $mem_mk->($t, $d, 8, 1), $mem_load->($t, 1000, $d), $mem_snap->('@u1'), @bad, $mem_eq->('@u1', 0), "DROP TABLE $t", $mem_eq->('0', 0)) } ;

# Bulk build under a cap: refused at half the graph with nothing left counted, accepted at 1.6 times.
mem_cap_build:
	mem_init { my $d = 16; my $m = 8; my $n = 2000; my $t = "vxm_" . abs($$); my $mod = $mem_model->($d, $m) * $n; my $half = int(0.5 * $mod); my $big = int(1.6 * $mod); join(' ; ', $mem_set, $mem_oldcap, $mem_mk->($t, $d, $m, 0), $mem_load->($t, $n, $d), $mem_base, $mem_setcap->('@mb', $half), "ALTER TABLE $t ADD VECTOR KEY vk (v) TYPE hnsw (M = $m)", $mem_eq->('0', 0), "SELECT COUNT(*) FROM information_schema.statistics WHERE table_schema = DATABASE() AND table_name = '$t' AND index_name = 'vk' /* Validate 1 = 0 for row 1 */", $mem_setcap->('@mb', $big), "ALTER TABLE $t ADD VECTOR KEY vk (v) TYPE hnsw (M = $m)", "SELECT COUNT(*) FROM information_schema.statistics WHERE table_schema = DATABASE() AND table_name = '$t' AND index_name = 'vk' /* Validate 1 = 1 for row 1 */", "SELECT COUNT(*) FROM $t /* Validate 1 = $n for row 1 */", $mem_restore, "DROP TABLE $t", $mem_eq->('0', 0)) } ;

# OPTIMIZE needs room for the old graph and the new one: refused at 1.5 x the old graph (exactly the old graph stays counted), accepted at 2.5 x.
mem_cap_optimize:
	mem_init { my $d = 16; my $m = 8; my $n = 2000; my $t = "vxm_" . abs($$); join(' ; ', $mem_set, $mem_oldcap, $mem_mk->($t, $d, $m, 1), $mem_base, $mem_load->($t, $n, $d), $mem_snap->('@g'), "SET \@tid = NULL", "SELECT table_id INTO \@tid " . "FROM information_schema.innodb_tables WHERE name = CONCAT(DATABASE(), '/$t')", $mem_setcap->('@mb', 'ROUND(1.5 * @g)'), "OPTIMIZE TABLE $t", "SELECT table_id = \@tid " . "FROM information_schema.innodb_tables WHERE name = CONCAT(DATABASE(), '/$t')" . " /* Validate 1 = 1 for row 1 */", $mem_eq->('@g', 0), "SELECT COUNT(*) FROM $t /* Validate 1 = $n for row 1 */", $mem_setcap->('@mb', 'ROUND(2.5 * @g)'), "OPTIMIZE TABLE $t", "SELECT table_id <> \@tid " . "FROM information_schema.innodb_tables WHERE name = CONCAT(DATABASE(), '/$t')" . " /* Validate 1 = 1 for row 1 */", "SELECT COUNT(*) FROM $t /* Validate 1 = $n for row 1 */", "SELECT (CAST(variable_value AS SIGNED) - \@mb) BETWEEN 0 AND ROUND(1.2 * \@g) + 131072 $mem_gs /* Validate 1 = 1 for row 1 */", $mem_restore, "DROP TABLE $t", $mem_eq->('0', 0)) } ;

# Fill the budget: a refusal comes, the counter stops at the cap (overshoot of a few slabs at most), the table is still droppable and everything comes back.
mem_cap_fill:
	mem_init { my $d = 16; my $t = "vxm_" . abs($$); my $cap = 600000 + int((($prng->uint16(0, 65535) * 65536 + $prng->uint16(0, 65535)) / 4294967296) * 200000); my @ins; for my $i (1..14) { push @ins, $mem_load->($t, 500, $d); } join(' ; ', $mem_set, $mem_oldcap, $mem_mk->($t, $d, 8, 1), $mem_base, $mem_setcap->('@mb', $cap), @ins, "SELECT CAST(variable_value AS SIGNED) - \@mb >= $cap $mem_gs /* Validate 1 = 1 for row 1 */", "SELECT CAST(variable_value AS SIGNED) - \@mb <= $cap + 524288 $mem_gs /* Validate 1 = 1 for row 1 */", $mem_restore, "DROP TABLE $t", $mem_eq->('0', 0)) } ;
