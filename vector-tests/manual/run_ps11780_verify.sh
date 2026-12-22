#!/bin/bash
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

# Verify the PS-11780 fix (exact duplicates) on release-9.7.4-4.
#   2) exact-duplicate cases on the release build: all must pass now
#   3) PS-12029 (near-duplicates): expected to still fail; ef_construction workaround
#   4) an index built before the fix (9.7 dev build), then the fix build, then OPTIMIZE
#   5) MTR on the debug build: the PS-11780 tests, then the full vector suite
#
#   nohup ./run_ps11780_verify.sh > ps11780.out 2>&1 &
#
# Required: REL, DBG (install directories of the release and the debug build).
# Optional: OLD (a build without the fix; section 4 is skipped when unset),
# TRIALS (30, section 2 case 5), SKIP_FULL=1 (skip the full MTR suite, which takes hours).
# Result: ~/ps11780_verify.zip (report.md first).

REL=${REL:?set REL to the release build install directory}
DBG=${DBG:?set DBG to the debug build install directory}
OLD=${OLD:-/nonexistent}
TRIALS=${TRIALS:-30}
W=$HOME/v11780
for b in $REL $DBG; do [ -x $b/bin/mysqld ] || { echo "missing $b/bin/mysqld"; exit 1; }; done
pkill -f -- "--datadir=$W/" 2>/dev/null; sleep 2
rm -rf $W; mkdir -p $W/report; R=$W/report; ROWS=$R/rows.md; : > $ROWS

# ---------------------------------------------------------------- helpers
BIN=$REL                                     # server binary in use (srv sets it)
srv() {   # srv <basedir> <datadir>: start, 0 when up
  BIN=$1; local d=$2
  rm -f $d.sock $d.sock.lock
  $1/bin/mysqld --no-defaults --basedir=$1 --datadir=$d --port=3681 --socket=$d.sock --mysqlx=OFF \
    --log-error=$d.err --pid-file=$d.pid --innodb-buffer-pool-size=1G > /dev/null 2>&1 &
  for i in $(seq 1 180); do $REL/bin/mysqladmin -uroot -S $d.sock ping > /dev/null 2>&1 && return 0; sleep 1; done
  return 1
}
down() { local p=$(cat $1.pid 2>/dev/null); [ -n "$p" ] || return 0
         $REL/bin/mysql -uroot -S $1.sock -e "SET GLOBAL innodb_fast_shutdown = 0" 2>/dev/null
         $REL/bin/mysqladmin -uroot -S $1.sock shutdown 2>/dev/null
         for i in $(seq 1 300); do kill -0 $p 2>/dev/null || break; sleep 1; done; sleep 1; }
D=$W/rel
q()   { $REL/bin/mysql -uroot -S $D.sock -N -B -e "SET SESSION cte_max_recursion_depth = 1000000; $1" 2>&1; }
row() { printf '| %s | %s | %s | %s |\n' "$1" "$2" "$3" "$4" >> $ROWS; printf '%-6s %-70s %-6s %s\n' "$1" "$2" "$3" "$4"; }
pf()  { [ "$1" = "$2" ] && echo PASS || echo FAIL; }
step(){ echo; echo "===== $(date '+%T') $*"; }
cnt() { local ef=""; [ -n "$4" ] && [ "$4" != dflt ] && ef="SET SESSION innodb_hnsw_ef_search = $4;"; q "$ef SELECT COUNT(*) FROM (SELECT id FROM $1 FORCE INDEX (vk) ORDER BY DISTANCE(v, STRING_TO_VECTOR('$2'), '${5:-euclidean}') LIMIT $3) x"; }
ex()  { q "SELECT COUNT(*) FROM (SELECT id FROM $1 IGNORE INDEX (vk) ORDER BY DISTANCE(v, STRING_TO_VECTOR('$2'), '${4:-euclidean}') LIMIT $3) x"; }
two() {   # two <table> <copies> <M> <with index: 1/0> [metric] [vecA] [vecB]: two groups of identical 2-d vectors
  local key=""; [ "$4" = 1 ] && key=", VECTOR KEY vk (v) TYPE hnsw (M = $3, metric = ${5:-euclidean})"
  q "DROP TABLE IF EXISTS $1; CREATE TABLE $1 (id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY, v VECTOR(2) NOT NULL$key);
     INSERT INTO $1 (v) WITH RECURSIVE n (i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < $2)
       SELECT STRING_TO_VECTOR('${6:-[0.1,0.1]}') FROM n UNION ALL SELECT STRING_TO_VECTOR('${7:-[0.9,0.9]}') FROM n"
}

{ echo "PS-11780 fix verification $(date)"
  echo "REL: $($REL/bin/mysqld --version)"; echo "DBG: $($DBG/bin/mysqld --version)"
  [ -x $OLD/bin/mysqld ] && echo "OLD: $($OLD/bin/mysqld --version)" || echo "OLD: none (section 4 skipped)"; } | tee $R/versions.txt

$REL/bin/mysqld --no-defaults --basedir=$REL --datadir=$D --initialize-insecure > $R/init.txt 2>&1
srv $REL $D || { echo "release build does not start, see $D.err"; exit 1; }
q "CREATE DATABASE test" > /dev/null; Dsav=$D

# ---------------------------------------------------------------- 2. exact duplicates
step "2.1 ticket repro, every build path"
two test.c1 40 8 1
row 2.1 "index used (EXPLAIN shows a vector index search)" "$(q "EXPLAIN FORMAT=TREE SELECT id FROM test.c1 ORDER BY DISTANCE(v, STRING_TO_VECTOR('[0.2,0.2]'), 'euclidean') LIMIT 50" | grep -qi 'vector index' && echo PASS || echo FAIL)" ""
row 2.1 "rows inserted into the index: [0.2] LIMIT 50" "$(pf "$(cnt test.c1 '[0.2,0.2]' 50)" 50)" "index $(cnt test.c1 '[0.2,0.2]' 50), exact $(ex test.c1 '[0.2,0.2]' 50) (was 40)"
row 2.1 "rows inserted into the index: [0.8] LIMIT 80" "$(pf "$(cnt test.c1 '[0.8,0.8]' 80)" 80)" "index $(cnt test.c1 '[0.8,0.8]' 80)"
row 2.1 "same, innodb_hnsw_ef_search = 1000" "$(pf "$(cnt test.c1 '[0.2,0.2]' 50 1000)" 50)" "index $(cnt test.c1 '[0.2,0.2]' 50 1000)"
two test.c1b 40 8 0; q "ALTER TABLE test.c1b ADD VECTOR KEY vk (v) TYPE hnsw (M = 8)" > /dev/null
row 2.1 "ADD VECTOR KEY on existing rows (in-place build)" "$(pf "$(cnt test.c1b '[0.2,0.2]' 50)" 50)" "index $(cnt test.c1b '[0.2,0.2]' 50); [0.8] LIMIT 80: $(cnt test.c1b '[0.8,0.8]' 80)"
two test.c1c 40 8 0; q "ALTER TABLE test.c1c ADD VECTOR KEY vk (v) TYPE hnsw (M = 8), ALGORITHM=COPY" > /dev/null
row 2.1 "ADD VECTOR KEY, ALGORITHM=COPY" "$(pf "$(cnt test.c1c '[0.2,0.2]' 50)" 50)" "index $(cnt test.c1c '[0.2,0.2]' 50); [0.8] LIMIT 80: $(cnt test.c1c '[0.8,0.8]' 80)"
two test.c1d 40 8 1; q "OPTIMIZE TABLE test.c1d" > /dev/null
row 2.1 "OPTIMIZE TABLE" "$(pf "$(cnt test.c1d '[0.2,0.2]' 50)" 50)" "index $(cnt test.c1d '[0.2,0.2]' 50); [0.8] LIMIT 80: $(cnt test.c1d '[0.8,0.8]' 80)"
two test.c1e 40 8 1 cosine '[1,0.1]' '[0.1,1]'
row 2.1 "cosine index, two groups of identical directions" "$(pf "$(cnt test.c1e '[1,0.2]' 50 dflt cosine)" 50)" "index $(cnt test.c1e '[1,0.2]' 50 dflt cosine), exact $(ex test.c1e '[1,0.2]' 50 cosine)"
down $D; srv $REL $D
row 2.1 "after a restart (graph reloaded from disk)" "$( [ "$(cnt test.c1 '[0.2,0.2]' 50)$(cnt test.c1b '[0.2,0.2]' 50)$(cnt test.c1d '[0.2,0.2]' 50)" = 505050 ] && echo PASS || echo FAIL)" "c1 $(cnt test.c1 '[0.2,0.2]' 50), c1b $(cnt test.c1b '[0.2,0.2]' 50), c1d $(cnt test.c1d '[0.2,0.2]' 50)"

step "2.2 group size x M"
bad=0; det=""
for M in 4 8 16; do for k in 30 40 50 100; do
  two test.c2 $k $M 1; c=$(cnt test.c2 '[0.2,0.2]' 50); det="$det M$M/k$k:$c"; [ "$c" = 50 ] || bad=$((bad + 1))
done; done
row 2.2 "2 vectors x k copies (k 30/40/50/100, M 4/8/16): LIMIT 50" "$(pf $bad 0)" "$det"

step "2.3 25 random 16-d vectors x k copies, 40 random queries"
BASE=$(awk 'BEGIN { srand(1); for (g = 1; g <= 25; g++) { s = ""; for (j = 1; j <= 16; j++) s = s (j > 1 ? "," : "") sprintf("%.4f", rand() * 2 - 1); printf "%s(%d, STRING_TO_VECTOR(\"[%s]\"))", (g > 1 ? "," : ""), g, s } }')
QS=$(awk 'BEGIN { srand(2); for (k = 1; k <= 40; k++) { s = ""; for (j = 1; j <= 16; j++) s = s (j > 1 ? "," : "") sprintf("%.4f", rand() * 2 - 1); print "[" s "]" } }')
bad=0; det=""
for k in 10 24 50 100; do
  q "DROP TABLE IF EXISTS test.g, test.c3; CREATE TABLE test.g (gid INT, v VECTOR(16)); INSERT INTO test.g VALUES $BASE;
     CREATE TABLE test.c3 (id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY, v VECTOR(16) NOT NULL, VECTOR KEY vk (v) TYPE hnsw (M = 8));
     INSERT INTO test.c3 (v) SELECT g.v FROM test.g g CROSS JOIN (WITH RECURSIVE n (i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < $k) SELECT i FROM n) c" > /dev/null
  short=0; tot=0
  for qv in $QS; do c=$(cnt test.c3 "$qv" 50); tot=$((tot + c)); [ "$c" -lt 50 ] && short=$((short + 1)); done
  det="$det k$k: mean $(awk "BEGIN { printf \"%.1f\", $tot / 40 }"), short $short/40;"; bad=$((bad + short))
done
row 2.3 "25 x k copies at 16-d (k 10/24/50/100), LIMIT 50" "$(pf $bad 0)" "$det (was 35/40 short at k=10)"

step "2.4 bulk build path (the PS-11780 bulk case): 500 random + 25 identical, OPTIMIZE"
q "DROP TABLE IF EXISTS test.c4; CREATE TABLE test.c4 (id BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT, v VECTOR(4) NOT NULL, VECTOR KEY vk (v) TYPE hnsw (M = 8));
   INSERT INTO test.c4 (v) WITH RECURSIVE s(n) AS (SELECT 1 UNION ALL SELECT n + 1 FROM s WHERE n < 500)
     SELECT STRING_TO_VECTOR(CONCAT('[', ROUND(RAND(n)*200-100,4), ',', ROUND(RAND(n+1000)*200-100,4), ',', ROUND(RAND(n+2000)*200-100,4), ',', ROUND(RAND(n+3000)*200-100,4), ']')) FROM s;
   INSERT INTO test.c4 (v) WITH RECURSIVE s(n) AS (SELECT 1 UNION ALL SELECT n + 1 FROM s WHERE n < 25) SELECT STRING_TO_VECTOR('[1,2,3,4]') FROM s;
   OPTIMIZE TABLE test.c4" > /dev/null
c=$(cnt test.c4 '[0,0,0,0]' 100000 100000)
row 2.4 "full index scan after OPTIMIZE (ef_search 100000)" "$(pf "$c" 525)" "$c of 525 (was 25)"

step "2.5 update ghosts: 6 rows, alternating UPDATEs cycling 8 vectors"
VEC=(); for k in 0 1 2 3 4 5 6 7; do VEC[$k]=$(awk "BEGIN { printf \"[%.3f,%.3f,%.3f,%.3f]\", -0.19-0.07*$k, 0.11-0.07*$k, 0.41-0.07*$k, -0.39-0.07*$k }"); done
for M in 4 8 16; do for N in 16 24 40; do
  failed=0
  for t in $(seq 1 $TRIALS); do
    S="DROP TABLE IF EXISTS test.c5; CREATE TABLE test.c5 (id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL, VECTOR KEY vk (v) TYPE hnsw (M = $M));
       INSERT INTO test.c5 VALUES (1, STRING_TO_VECTOR('[0.50,-0.30,0.20,0.10]')), (2, STRING_TO_VECTOR('[0.10,0.40,-0.20,0.30]')), (3, STRING_TO_VECTOR('[-0.40,0.20,0.10,-0.10]')),
         (4, STRING_TO_VECTOR('[0.30,0.30,0.30,-0.50]')), (5, STRING_TO_VECTOR('[-0.20,-0.40,0.50,0.20]')), (6, STRING_TO_VECTOR('[0.05,-0.15,-0.45,0.35]'));"
    for u in $(seq 0 $((N - 1))); do id=$(( u % 2 == 0 ? 2 : 5 )); S="$S UPDATE test.c5 SET v = STRING_TO_VECTOR('${VEC[$((u % 8))]}') WHERE id = $id;"; done
    q "$S" > /dev/null
    miss=$(q "SELECT id, v FROM test.c5" | while read id vv; do
      got=$(q "SELECT id FROM test.c5 FORCE INDEX (vk) ORDER BY DISTANCE(v, (SELECT v FROM test.c5 WHERE id = $id), 'euclidean') LIMIT 1")
      [ "$got" = "$id" ] || echo x; done | wc -l)
    [ "$miss" -gt 0 ] && failed=$((failed + 1))
  done
  row 2.5 "M=$M, $N updates: trials with a row its own vector misses" "$(pf $failed 0)" "$failed of $TRIALS"
done; done

step "2.6 invisible cluster (uncommitted, then rolled back, then restart)"
q "DROP TABLE IF EXISTS test.c6; CREATE TABLE test.c6 (id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL, VECTOR KEY vk (v) TYPE hnsw (M = 8));
   INSERT INTO test.c6 WITH RECURSIVE s(n) AS (SELECT 1 UNION ALL SELECT n + 1 FROM s WHERE n < 1000) SELECT n, STRING_TO_VECTOR(CONCAT('[', n, ',0,0,0]')) FROM s;
   ANALYZE TABLE test.c6" > /dev/null
( q "BEGIN; INSERT INTO test.c6 WITH RECURSIVE s(n) AS (SELECT 1 UNION ALL SELECT n + 1 FROM s WHERE n < 60)
       SELECT 5000 + n, STRING_TO_VECTOR(CONCAT('[', 500.5 + (n - 30) / 100000, ',0,0,0]')) FROM s; SELECT SLEEP(20); ROLLBACK" > /dev/null ) &
holder=$!
sleep 5
a=$(cnt test.c6 '[500.5,0,0,0]' 10); wait $holder     # only the holding session: a bare wait would also wait for mysqld
b=$(cnt test.c6 '[500.5,0,0,0]' 10); down $D; srv $REL $D; c=$(cnt test.c6 '[500.5,0,0,0]' 10)
row 2.6 "LIMIT 10 while uncommitted / after ROLLBACK / after restart" "$( [ "$a$b$c" = 101010 ] && echo PASS || echo FAIL)" "$a / $b / $c rows (was 0 / 0 / 0)"

step "2.7 identical cluster deleted"
q "DROP TABLE IF EXISTS test.c7; CREATE TABLE test.c7 (id BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT, v VECTOR(4) NOT NULL, VECTOR KEY vk (v) TYPE hnsw (M = 8));
   INSERT INTO test.c7 (v) WITH RECURSIVE s(n) AS (SELECT 1 UNION ALL SELECT n + 1 FROM s WHERE n < 500)
     SELECT STRING_TO_VECTOR(CONCAT('[', ROUND(RAND(n)*20-10,4), ',', ROUND(RAND(n+1000)*20-10,4), ',', ROUND(RAND(n+2000)*20-10,4), ',', ROUND(RAND(n+3000)*20-10,4), ']')) FROM s;
   INSERT INTO test.c7 (v) WITH RECURSIVE s(n) AS (SELECT 1 UNION ALL SELECT n + 1 FROM s WHERE n < 25) SELECT STRING_TO_VECTOR('[1,2,3,4]') FROM s;
   DELETE FROM test.c7 WHERE id > 500" > /dev/null
row 2.7 "after deleting a cluster of 25 identical rows: LIMIT 10 near it" "$(pf "$(cnt test.c7 '[1,2,3,4]' 10)" 10)" "index $(cnt test.c7 '[1,2,3,4]' 10), exact $(ex test.c7 '[1,2,3,4]' 10) (constructed case; the reporter's file is on the ticket)"

# ---------------------------------------------------------------- 3. near duplicates (PS-12029)
step "3 near-duplicates (PS-12029)"
p12029() {  # p12029 <ef_construction>: count from [0.8,0.8] over two tight clusters of 200
  q "DROP TABLE IF EXISTS test.n1; CREATE TABLE test.n1 (id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY, v VECTOR(2) NOT NULL,
       VECTOR KEY vk (v) TYPE hnsw (M = 8, ef_construction = $1));
     INSERT INTO test.n1 (v) WITH RECURSIVE n (i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < 400)
       SELECT STRING_TO_VECTOR(CONCAT('[', IF(i <= 200, 0.1, 0.9) + (i * 37 % 101 - 50) / 50000, ',', IF(i <= 200, 0.1, 0.9) + (i * 61 % 103 - 51) / 50000, ']')) FROM n" > /dev/null
  cnt test.n1 '[0.8,0.8]' 400
}
c=$(p12029 16)
row 3 "PS-12029 test (ef_construction 16): [0.8] LIMIT 400" "$( [ "$c" = 400 ] && echo FIXED || echo OPEN)" "$c of 400 (expected to stay short until PS-12029 is fixed)"
c=$(p12029 256)
row 3 "workaround: ef_construction 256 > cluster size" "$(pf "$c" 400)" "$c of 400"
q "DROP TABLE IF EXISTS test.n2; CREATE TABLE test.n2 (id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY, v VECTOR(2) NOT NULL, VECTOR KEY vk (v) TYPE hnsw (M = 8));
   INSERT INTO test.n2 (v) WITH RECURSIVE n (i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < 40)
     SELECT STRING_TO_VECTOR(CONCAT('[', 0.1 + i / 100000, ',0.1]')) FROM n UNION ALL SELECT STRING_TO_VECTOR(CONCAT('[', 0.9 + i / 100000, ',0.9]')) FROM n" > /dev/null
c=$(cnt test.n2 '[0.2,0.2]' 50)
row 3 "PS-11780's near-identical case (copies 0.00001 apart): LIMIT 50" "$( [ "$c" = 50 ] && echo OK || echo OPEN)" "$c of 50 (was 27; belongs to PS-12029 if still short)"
down $D

# ---------------------------------------------------------------- 4. index built before the fix
if [ -x $OLD/bin/mysqld ]; then
step "4 index built by the old build, then the fix build"
D=$W/old
$OLD/bin/mysqld --no-defaults --basedir=$OLD --datadir=$D --initialize-insecure > $R/init_old.txt 2>&1
if srv $OLD $D; then
  q "CREATE DATABASE test" > /dev/null; two test.c1 40 8 1
  b=$(cnt test.c1 '[0.2,0.2]' 50); down $D
  row 4 "old build ($(basename $(dirname $OLD))): ticket repro" INFO "$b of 50 (40 = the bug)"
  if srv $REL $D; then
    grep -iE 'upgrad|\[ERROR\]' $D.err | grep -v telemetry | sed 's/^[0-9TZ:.-]* *[0-9]* //' > $R/upgrade_old_to_rel.txt
    a=$(cnt test.c1 '[0.2,0.2]' 50)
    row 4 "fix build on that datadir, before any rebuild" INFO "$a of 50 ($( [ "$a" = 50 ] && echo 'fixed without a rebuild' || echo 'still disconnected: a rebuild is needed'))"
    q "OPTIMIZE TABLE test.c1" > /dev/null; o=$(cnt test.c1 '[0.2,0.2]' 50)
    row 4 "after OPTIMIZE TABLE" "$(pf "$o" 50)" "$o of 50"
    down $D
  else row 4 "fix build starts on the old datadir" FAIL "see $D.err"; fi
else row 4 "old build starts" FAIL "see $D.err"; fi
fi

# ---------------------------------------------------------------- 5. MTR on the debug build
step "5 MTR"
M=$DBG/mysql-test
cp -r "$(cd "$(dirname "$0")/.." && pwd)/mysql-test/." $M/ || echo "could not copy the vector tests into $M"
(cd $M && ./mtr --suite=percona_vector --force --retry=0 --max-test-fail=0 --testcase-timeout=60 --vardir=$M/var_f1 \
   qa_ne_10 qa_repro_short_uncommitted qa_cc_03 qa_dml_16 qa_repro_unreachable) > $R/mtr_ps11780.log 2>&1
for t in qa_ne_10 qa_repro_short_uncommitted qa_cc_03; do
  r=$(grep -m1 "percona_vector.$t " $R/mtr_ps11780.log | grep -oE 'pass|fail|skipped' | head -1)
  row 5 "MTR $t (PS-11780)" "$( [ "$r" = pass ] && echo PASS || echo FAIL)" "${r:-not run}"
done
for t in qa_dml_16 qa_repro_unreachable; do
  r=$(grep -m1 "percona_vector.$t " $R/mtr_ps11780.log | grep -oE 'pass|fail|skipped' | head -1)
  row 5 "MTR $t (PS-11828, may still fail)" INFO "${r:-not run}"
done
if [ "${SKIP_FULL:-0}" != 1 ]; then
  (cd $M && ./mtr --suite=percona_vector,rpl,group_replication --big-test --force --retry=0 --max-test-fail=0 --parallel=4 \
     --testcase-timeout=60 --vardir=$M/var_f2 --do-test='qa_|rpl_vector_qa|gr_vector_qa') > $R/mtr_full.log 2>&1
  row 5 "full vector suite" INFO "$(grep -h 'Completed:' $R/mtr_full.log | tail -1); failing: $(grep -h 'Failing test' $R/mtr_full.log | sed 's/Failing test(s)://' | tr -s ' ')"
fi
find $M/var_f1 $M/var_f2 -name '*.reject' -exec cp {} $R/ \; 2>/dev/null

# ---------------------------------------------------------------- report
{
  echo "# PS-11780 fix verification"; echo; sed 's/^/- /' $R/versions.txt; echo
  echo "Totals: FAIL $(grep -c '| FAIL |' $ROWS), PASS $(grep -c '| PASS |' $ROWS)"; echo
  echo "| Section | Check | Result | Detail |"; echo "|---|---|---|---|"; cat $ROWS; echo
  echo "Sections: 2 exact duplicates (must pass), 3 near-duplicates PS-12029 (expected OPEN), 4 an index built before the fix, 5 MTR on the debug build."
} > $R/report.md
cat $R/report.md
cd $W && rm -f ~/ps11780_verify.zip && zip -qr ~/ps11780_verify.zip report && ls -l ~/ps11780_verify.zip
echo "$(date) done"
