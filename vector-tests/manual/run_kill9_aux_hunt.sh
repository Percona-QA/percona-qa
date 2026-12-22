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

# PS-11784 hunt with a plain kill -9 (no debug build, no sync points).
# Each iteration: a fresh copy of a prepared datadir, one vector DDL statement
# under concurrent writes, kill -9 at a random moment inside the statement's
# measured run time, restart, then check that the dictionary and the files
# agree and that a vector search works (PS-11784 crashes there).
#
#   export REL=/path/to/release/install   # NEW defaults to it; a debug build also works
#   nohup ./run_kill9_aux_hunt.sh > run_kill9_aux_hunt.out 2>&1 &
#
# Optional: ITER (default 150), ROWS (default 20000), DIM (default 64),
# W (default ~/k9hunt, wiped). Result: ~/kill9_hunt.zip (report.md first).
# A case that ends in a mismatch or a crashed search keeps its datadir copy
# (before the restart) under $W/keep/ and in the zip's list of evidence.

NEW=${NEW:-${REL:-}}
W=${W:-$HOME/k9hunt}
ITER=${ITER:-150}; ROWS=${ROWS:-20000}; DIM=${DIM:-64}
[ -x $NEW/bin/mysqld ] || { echo "NEW ($NEW) has no bin/mysqld"; exit 1; }
pkill -f -- "--datadir=$W/" 2>/dev/null; sleep 2
rm -rf $W; mkdir -p $W/report $W/keep
OUT=$W/report; ROWSF=$OUT/rows.md; : > $ROWSF

srv() {   # srv <datadir> : 0 = up and still up 5 s later
  local d=$1
  rm -f $d.sock $d.sock.lock
  $NEW/bin/mysqld --no-defaults --basedir=$NEW --datadir=$d --port=3651 --socket=$d.sock \
    --mysqlx=OFF --log-error=$d.err --pid-file=$d.pid --innodb-buffer-pool-size=1G \
    --innodb-hnsw-max-memory=8G > /dev/null 2>&1 &
  local pid=$!
  for i in $(seq 1 300); do
    if $NEW/bin/mysqladmin -uroot -S $d.sock ping > /dev/null 2>&1; then
      sleep 5; kill -0 $pid 2>/dev/null && return 0; return 1
    fi
    kill -0 $pid 2>/dev/null || return 1
    sleep 1
  done
  return 1
}
q()      { $NEW/bin/mysql -uroot -S $1.sock -N -B -e "$2" 2>&1; }
down()   { local p=$(cat $1.pid 2>/dev/null); [ -n "$p" ] && kill -0 $p 2>/dev/null || return 0
           $NEW/bin/mysqladmin -uroot -S $1.sock shutdown 2>/dev/null
           for i in $(seq 1 300); do kill -0 $p 2>/dev/null || break; sleep 1; done; kill -9 $p 2>/dev/null; sleep 1; }
kill9()  { local p=$(cat $1.pid 2>/dev/null); [ -n "$p" ] && kill -9 $p 2>/dev/null; while [ -n "$p" ] && kill -0 $p 2>/dev/null; do sleep 0.2; done; sleep 1; }
auxf()   { local n=0 db; for db in test db2 db3; do n=$((n + $(ls $1/$db 2>/dev/null | grep -c '^percona_vec_hnsw_.*\.ibd$'))); done; echo $n; }
missing(){ local n; n=$(grep -c 'percona_vec_hnsw_.*is missing' $1.err 2>/dev/null); echo ${n:-0}; }
row()    { printf '| %s |\n' "$*" >> $ROWSF; echo "$*"; }

# ---------------------------------------------------------------- golden datadir
echo "$(date '+%T') golden datadir: $ROWS rows of VECTOR($DIM)"
$NEW/bin/mysqld --no-defaults --basedir=$NEW --datadir=$W/golden --initialize-insecure > $OUT/init.txt 2>&1
srv $W/golden || { echo "server does not start, see $W/golden.err"; exit 1; }
COLS="(id BIGINT UNSIGNED PRIMARY KEY, v VECTOR($DIM) NOT NULL, w VECTOR($DIM) NOT NULL, c INT)"
FILL="SET SESSION cte_max_recursion_depth = 10000000; INSERT INTO %T WITH RECURSIVE s(n) AS (SELECT 1 UNION ALL SELECT n + 1 FROM s WHERE n < $ROWS)
      SELECT n, STRING_TO_VECTOR(CONCAT('[', n, REPEAT(',0', $DIM - 1), ']')), STRING_TO_VECTOR(CONCAT('[0,', n, REPEAT(',0', $DIM - 2), ']')), n FROM s"
q $W/golden "CREATE DATABASE test; CREATE DATABASE db2; CREATE DATABASE db3;
  CREATE TABLE test.t1 $COLS; CREATE TABLE test.t1n $COLS; CREATE TABLE test.t2v $COLS; CREATE TABLE db3.t1 $COLS;
  ${FILL//%T/test.t1}; ${FILL//%T/test.t1n}; ${FILL//%T/test.t2v}; ${FILL//%T/db3.t1};
  ALTER TABLE test.t1 ADD VECTOR KEY vk (v) TYPE hnsw (M = 16);
  ALTER TABLE test.t2v ADD VECTOR KEY vk (v) TYPE hnsw (M = 16);
  ALTER TABLE db3.t1 ADD VECTOR KEY vk (v) TYPE hnsw (M = 16);" | tee $OUT/golden.txt
down $W/golden
echo "golden: $(auxf $W/golden) aux files" | tee -a $OUT/golden.txt
# one vector index per table (9.7 refuses a second one); t1, t2v and db3.t1 carry one each
if grep -q ERROR $OUT/golden.txt || [ "$(auxf $W/golden)" != 3 ]; then
  echo "golden datadir is not as expected (see $OUT/golden.txt); stopping"; exit 1
fi

STMTS=(
  "CREATE TABLE test.tc ${COLS%)}, VECTOR KEY vk (v) TYPE hnsw (M = 16)) SELECT * FROM test.t1n"
  "ALTER TABLE test.t1n ADD VECTOR KEY vk (v) TYPE hnsw (M = 16)"
  "ALTER TABLE test.t1 DROP INDEX vk"
  "ALTER TABLE test.t1 DROP INDEX vk, ADD VECTOR KEY vk2 (v) TYPE hnsw (M = 8)"
  "ALTER TABLE test.t1 ADD COLUMN c2 INT"
  "ALTER TABLE test.t1 FORCE"
  "ALTER TABLE test.t1 FORCE, ALGORITHM=COPY"
  "OPTIMIZE TABLE test.t1"
  "TRUNCATE TABLE test.t1"
  "RENAME TABLE test.t1 TO test.t9"
  "RENAME TABLE test.t1 TO db2.t1"
  "DROP TABLE test.t1"
  "DROP DATABASE db3"
)
WRITER="SET SESSION cte_max_recursion_depth = 1000;"   # concurrent writes into another vector-indexed table
for i in $(seq 1 200); do
  WRITER="$WRITER INSERT INTO test.t2v VALUES ($((ROWS + i)), STRING_TO_VECTOR(CONCAT('[', $((ROWS + i)), REPEAT(',0', $DIM - 1), ']')), STRING_TO_VECTOR(CONCAT('[0,', $i, REPEAT(',0', $DIM - 2), ']')), $i);"
done

# ---------------------------------------------------------------- calibrate: how long each statement runs
echo "$(date '+%T') calibrating"
declare -a DUR
for k in "${!STMTS[@]}"; do
  rm -rf $W/cal; cp -a $W/golden $W/cal; srv $W/cal
  t0=$(date +%s%N); q $W/cal "${STMTS[$k]}" > /dev/null; t1=$(date +%s%N)
  DUR[$k]=$(( (t1 - t0) / 1000000 )); [ ${DUR[$k]} -lt 200 ] && DUR[$k]=200
  echo "  ${DUR[$k]} ms  ${STMTS[$k]}" | tee -a $OUT/calibration.txt
  down $W/cal
done
rm -rf $W/cal

# ---------------------------------------------------------------- the loop
echo "$(date '+%T') $ITER iterations"
bad=0; anncrash=0; nostart=0
for it in $(seq 1 $ITER); do
  k=$(( RANDOM % ${#STMTS[@]} )); st=${STMTS[$k]}
  ms=$(( RANDOM * 32768 + RANDOM )); ms=$(( ms % (DUR[$k] + DUR[$k] / 10) ))
  d=$W/it; rm -rf $d $d.*; cp -a $W/golden $d
  srv $d || { row "$it | $st | - | - | - | - | - | server did not start before the kill"; continue; }
  ( q $d "$WRITER" > /dev/null ) &
  ( q $d "$st" > /dev/null ) &
  sleep $(awk "BEGIN { print $ms / 1000 }")
  kill9 $d; wait 2>/dev/null
  cp -a $d $W/keep/crash_$it                                   # evidence, removed below when clean
  m0=$(missing $d)
  if ! srv $d; then
    nostart=$((nostart + 1)); row "$it | $st | $ms ms | - | - | - | - | **server does not restart** (kept keep/crash_$it)"; continue
  fi
  keys=$(q $d "SELECT COUNT(*) FROM information_schema.statistics WHERE table_schema IN ('test','db2','db3') AND index_name IN ('vk','vk2')")
  auxdd=$(q $d "SELECT COUNT(*) FROM information_schema.innodb_tables WHERE name LIKE '%/percona\_vec\_hnsw\_%'")
  auxfs=$(auxf $d); mnew=$(( $(missing $d) - m0 ))
  state=ok
  [ "$keys" = "$auxdd" ] && [ "$auxdd" = "$auxfs" ] && [ $mnew = 0 ] || { state="**MISMATCH**"; bad=$((bad + 1)); }
  ann=""
  if [ "$state" = ok ]; then
    for t in $(q $d "SELECT DISTINCT CONCAT(table_schema,'.',table_name) FROM information_schema.statistics WHERE table_schema IN ('test','db2','db3') AND index_name IN ('vk','vk2') AND column_name = 'v'"); do
      r=$(q $d "SELECT id FROM $t ORDER BY DISTANCE(v, STRING_TO_VECTOR(CONCAT('[77', REPEAT(',0', $DIM - 1), ']')), 'EUCLIDEAN') LIMIT 1")
      if ! $NEW/bin/mysqladmin -uroot -S $d.sock ping > /dev/null 2>&1; then
        ann="$ann $t:CRASHED"; state="**SEARCH CRASHED**"; anncrash=$((anncrash + 1)); break
      fi
      ann="$ann $t:$r"
    done
  fi
  row "$it | $st | $ms of ${DUR[$k]} ms | $keys | $auxdd | $auxfs | $mnew | $state${ann:+ (search${ann})}"
  [ "$state" = ok ] && rm -rf $W/keep/crash_$it || cp $d.err $OUT/crash_$it.err
  down $d
done

# ---------------------------------------------------------------- report
{
  echo "# kill -9 hunt for PS-11784"
  echo
  echo "- Date: $(date)"
  echo "- Build: $($NEW/bin/mysqld --version | sed 's/^.*Ver //')"
  echo "- $ITER iterations, $ROWS rows of VECTOR($DIM), M=16; kill -9 at a random point inside each statement's measured run time, with 200 inserts into test.t2v running alongside."
  echo "- A mismatch means: vector keys in the dictionary, aux tables in the dictionary and aux .ibd files on disk are not all equal, or a new 'percona_vec_hnsw_... is missing' warning appeared. PS-11784 is the case with fewer files than keys."
  echo
  echo "Totals: mismatches $bad, crashed searches $anncrash, servers that did not restart $nostart"
  echo
  echo "## Statement run times (calibration)"
  echo '```'; cat $OUT/calibration.txt; echo '```'
  echo
  echo "## Iterations"
  echo "| # | Statement | Killed at | Keys | Aux in DD | Aux files | New 'is missing' | Result |"
  echo "|---|---|---|---|---|---|---|---|"
  cat $ROWSF
  echo
  echo "Kept datadirs (crash state before the restart): $(ls $W/keep | tr '\n' ' ')"
} > $OUT/report.md
cat $OUT/report.md | sed -n 1,12p
cd $W && rm -f ~/kill9_hunt.zip && zip -qr ~/kill9_hunt.zip report && ls -l ~/kill9_hunt.zip
echo "$(date) done"
