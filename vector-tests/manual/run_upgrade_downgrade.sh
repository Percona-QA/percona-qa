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

# CR-18 (upgrade) and CR-19 (downgrade) for the HNSW vector index.
# OLD = a released Percona Server 9.7 without the HNSW index (9.7.1-1 or 9.7.2-2
# tarball); NEW = the build under test (default $REL, the release build; U1 runs
# MTR from B97 = the debug build's mysql-test).
#
#   export OLD=~/ps-9.7.1-1             # unpacked release tarball (has bin/mysqld)
#   export OLD84=~/ps-8.4.x             # optional: also 8.4 -> NEW upgrade, 9.7 -> 8.4 logical
#   nohup ./run_upgrade_downgrade.sh > run_upgrade_downgrade.out 2>&1 &
#
# Steps:
#   U0 OLD refuses VECTOR KEY (it really is a base without the index)
#   U1 MTR qa_cr_18 on a base datadir built here from OLD (U1=1 or no .result: --record)
#   U2 in-place upgrade OLD -> NEW: tables unchanged, then vector indexes work
#   U3 (OLD84) in-place upgrade 8.4 -> NEW, then a vector column + index
#   D0 control: a NEW datadir that never had a vector index -> OLD in place
#   D1 a NEW datadir with a vector index -> OLD in place (supported same-LTS path):
#      must refuse cleanly or open; never crash or corrupt other tables
#   D2 the same after DROP of every vector index -> OLD in place: must open
#   D3 logical NEW -> OLD: dump with VECTOR KEY fails on OLD; with the key lines
#      removed it loads and the data match
#   D4 (OLD84) logical 9.7 -> 8.4: tables without VECTOR load; VECTOR tables fail
# Results: ~/ud_results.zip (summary.txt first). About 30-40 minutes.

NEW=${NEW:-${REL:-}}
B97=${B97:-${DBG:-}/mysql-test}   # qa_cr_18 is a debug-build MTR test
WORK=${WORK:-$HOME/udtest}
[ -x "${OLD:-}/bin/mysqld" ] || { echo "Set OLD to an unpacked Percona Server 9.7 release tarball"; exit 1; }
[ -x $NEW/bin/mysqld ] || { echo "NEW ($NEW) has no bin/mysqld"; exit 1; }
for d in $WORK/*/; do [ -S $d/mysqld.sock ] && $NEW/bin/mysqladmin -uroot -S $d/mysqld.sock shutdown 2>/dev/null; done
rm -rf $WORK; mkdir -p $WORK/results
R=$WORK/results; S=$R/summary.txt
res()  { printf '%-4s %-62s %-5s %s\n' "$1" "$2" "$3" "$4" | tee -a $S; }
step() { echo; echo "===== $(date '+%F %T') $*"; }

port_of() { echo $(( 3500 + $(echo "$1" | cksum | cut -d' ' -f1) % 400 )); }
sock_of() { echo $WORK/$1/mysqld.sock; }
cnf() {                         # cnf <inst> <basedir>
  mkdir -p $WORK/$1
  cat > $WORK/$1/my.cnf <<EOF
[mysqld]
basedir=$2
datadir=$WORK/$1/data
port=$(port_of $1)
socket=$(sock_of $1)
mysqlx=OFF
log-error=$WORK/$1/mysqld.err
pid-file=$WORK/$1/mysqld.pid
innodb-buffer-pool-size=512M
secure-file-priv=$WORK
EOF
  echo "$2" > $WORK/$1/basedir
}
bd()    { cat $WORK/$1/basedir; }
init()  { cnf $1 $2; $2/bin/mysqld --defaults-file=$WORK/$1/my.cnf --initialize-insecure > $WORK/$1/init.log 2>&1; }
start() {                       # start <inst>: 0 when it answers within 180 s
  local b=$(bd $1)
  $b/bin/mysqld --defaults-file=$WORK/$1/my.cnf > /dev/null 2>&1 &
  for i in $(seq 1 180); do
    $b/bin/mysqladmin -uroot -S $(sock_of $1) ping > /dev/null 2>&1 && return 0
    kill -0 $! 2>/dev/null || return 1
    sleep 1
  done
  return 1
}
stop_slow() {                   # slow shutdown (innodb_fast_shutdown=0), wait for the exit
  local b=$(bd $1) p=$(cat $WORK/$1/mysqld.pid 2>/dev/null)
  $b/bin/mysql -uroot -S $(sock_of $1) -e "SET GLOBAL innodb_fast_shutdown = 0" 2>/dev/null
  $b/bin/mysqladmin -uroot -S $(sock_of $1) shutdown 2>/dev/null
  for i in $(seq 1 120); do [ -n "$p" ] && kill -0 $p 2>/dev/null || break; sleep 1; done
}
sql()  { $(bd $1)/bin/mysql -uroot -S $(sock_of $1) -N -B -e "$2" 2>&1; }
copy_dd() { mkdir -p $WORK/$2; cp -a $WORK/$1/data $WORK/$2/data; }   # copy_dd <from> <to>
crashed() { grep -iqE 'assert|signal [0-9]|segfault|terminate called|stack_bottom|Got signal' $WORK/$1/mysqld.err; }
keep_err() { cp $WORK/$1/mysqld.err $R/$1_mysqld.err 2>/dev/null; }

checksums() {                   # checksums <inst> [skip regex]: one line per table (sorted)
  local t
  for t in $(sql $1 "SELECT CONCAT(table_schema,'.',table_name) FROM information_schema.tables WHERE table_schema = 'test' AND table_type = 'BASE TABLE' ORDER BY 1" | grep -vE "${2:-^$}"); do
    echo "$t $(sql $1 "SELECT COUNT(*) FROM $t") $(sql $1 "CHECKSUM TABLE $t" | cut -f2)"
  done
}

base_tables() {                 # base_tables <inst> <with VECTOR column: 1/0>
  sql $1 "CREATE DATABASE IF NOT EXISTS test"
  sql $1 "SET SESSION cte_max_recursion_depth = 100000;
    CREATE TABLE test.plain (id INT PRIMARY KEY, c VARCHAR(20), KEY kc (c));
    INSERT INTO test.plain WITH RECURSIVE s(n) AS (SELECT 1 UNION ALL SELECT n + 1 FROM s WHERE n < 1000) SELECT n, CONCAT('c', n) FROM s;
    CREATE TABLE test.ft (id INT PRIMARY KEY, body TEXT, FULLTEXT KEY fb (body));
    INSERT INTO test.ft SELECT id, CONCAT('word', id, ' common text') FROM test.plain WHERE id <= 200;
    CREATE TABLE test.part (id INT PRIMARY KEY, c INT) PARTITION BY HASH (id) PARTITIONS 4;
    INSERT INTO test.part SELECT id, id FROM test.plain;
    CREATE TABLE test.js (id INT PRIMARY KEY, j JSON, g INT AS (j->>'\$.a') VIRTUAL, KEY kg (g));
    INSERT INTO test.js (id, j) SELECT id, JSON_OBJECT('a', id) FROM test.plain WHERE id <= 300;
    CREATE TABLE test.big (id BIGINT UNSIGNED PRIMARY KEY, c INT);
    INSERT INTO test.big SELECT id, id FROM test.plain;"
  if [ "$2" = 1 ]; then
    sql $1 "SET SESSION cte_max_recursion_depth = 100000;
      CREATE TABLE test.vold (id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL);
      INSERT INTO test.vold WITH RECURSIVE s(n) AS (SELECT 1 UNION ALL SELECT n + 1 FROM s WHERE n < 1000)
        SELECT n, STRING_TO_VECTOR(CONCAT('[', n, ',0,0,0]')) FROM s;"
  fi
}

ann_ok() {                      # ann_ok <inst> <table> <n>: the index returns row n for [n,0,0,0]
  local got=$(sql $1 "SELECT id FROM $2 FORCE INDEX (vk) ORDER BY DISTANCE(v, STRING_TO_VECTOR('[$3,0,0,0]'), 'EUCLIDEAN') LIMIT 1")
  local plan=$(sql $1 "EXPLAIN SELECT id FROM $2 ORDER BY DISTANCE(v, STRING_TO_VECTOR('[$3,0,0,0]'), 'EUCLIDEAN') LIMIT 1" | cut -f6 | head -1)
  echo "$2 [$3]: index returns $got, plan key $plan" >> $R/ann_$1.txt
  [ "$got" = "$3" ]
}

{ echo "Upgrade / downgrade run $(date)"; echo "OLD: $($OLD/bin/mysqld --version)"; echo "NEW: $($NEW/bin/mysqld --version)"
  [ -n "${OLD84:-}" ] && echo "OLD84: $($OLD84/bin/mysqld --version)"; echo; } | tee $S

# ---------------------------------------------------------------- U0
step "U0 OLD has no vector index"
init base $OLD && start base || { res U0 "OLD initializes and starts" FAIL "see base/init.log, base_mysqld.err"; keep_err base; exit 1; }
sql base "CREATE DATABASE IF NOT EXISTS test"
out=$(sql base "CREATE TABLE test.probe (id INT PRIMARY KEY, v VECTOR(4) NOT NULL, VECTOR KEY vk (v) TYPE hnsw (M = 8))")
echo "$out" > $R/u0_old_vector_key.txt
if echo "$out" | grep -q ERROR; then res U0 "OLD refuses VECTOR KEY (a base without the index)" PASS "$(echo "$out" | head -1 | cut -c1-70)"
else res U0 "OLD refuses VECTOR KEY (a base without the index)" FAIL "OLD accepted it: pick an older base"; sql base "DROP TABLE test.probe"; fi

# ---------------------------------------------------------------- U1
step "U1 base datadir and MTR qa_cr_18"
base_tables base 1
checksums base > $R/checksums_base.txt
stop_slow base; keep_err base
(cd $WORK/base && rm -f qa_base_datadir.zip && zip -qr qa_base_datadir.zip data)
cp $WORK/base/qa_base_datadir.zip $R/
# The repository does not ship the zip (a binary datadir): copy this run's
# into std_data, where later full MTR runs also find it. qa_cr_18 is
# compared with its recorded result; U1=1, or a missing .result, records it.
mkdir -p $B97/std_data
cp $WORK/base/qa_base_datadir.zip $B97/std_data/qa_base_datadir.zip
REC=
if [ "${U1:-0}" = 1 ] || [ ! -f $B97/suite/percona_vector/r/qa_cr_18.result ]; then
  REC=--record
fi
(cd $B97 && ./mtr --force --retry=0 --big-test --testcase-timeout=30 --vardir=$B97/var_ud $REC --suite=percona_vector qa_cr_18) > $R/mtr_qa_cr_18.log 2>&1
cp $B97/suite/percona_vector/r/qa_cr_18.result $R/ 2>/dev/null
find $B97/var_ud -name 'qa_cr_18.reject' -exec cp {} $R/ \; 2>/dev/null
if grep -q '\[ pass' $R/mtr_qa_cr_18.log; then res U1 "qa_cr_18 on the base datadir ${REC:+(result recorded)}" PASS "${REC:+review qa_cr_18.result}"
elif grep -q 'skipped' $R/mtr_qa_cr_18.log; then res U1 "qa_cr_18 runs on the OLD datadir" FAIL "skipped: see mtr_qa_cr_18.log"
else res U1 "qa_cr_18 runs on the OLD datadir" FAIL "see mtr_qa_cr_18.log"; fi

# ---------------------------------------------------------------- U2
step "U2 in-place upgrade OLD -> NEW"
copy_dd base up; cnf up $NEW
if start up; then
  res U2 "NEW starts on the OLD datadir" PASS ""
  grep -iE 'upgrad|\[ERROR\]|\[Warning\].*(table|dictionary|tablespace)' $WORK/up/mysqld.err > $R/u2_upgrade_lines.txt
  checksums up > $R/checksums_up.txt
  diff $R/checksums_base.txt $R/checksums_up.txt > $R/u2_diff.txt && res U2 "all tables unchanged (rows, checksums)" PASS "" || res U2 "all tables unchanged (rows, checksums)" FAIL "see u2_diff.txt"
  $NEW/bin/mysqlcheck -uroot -S $(sock_of up) --all-databases 2>&1 | grep -v 'OK$' > $R/u2_mysqlcheck.txt
  [ -s $R/u2_mysqlcheck.txt ] && res U2 "mysqlcheck --all-databases" FAIL "see u2_mysqlcheck.txt" || res U2 "mysqlcheck --all-databases" PASS ""
  n=$(sql up "SELECT COUNT(*) FROM information_schema.columns WHERE table_schema = 'test' AND column_name LIKE 'percona_vec%'")
  [ "$n" = 0 ] && res U2 "no upgrade step added hidden columns" PASS "" || res U2 "no upgrade step added hidden columns" FAIL "$n"
  sql up "ALTER TABLE test.vold ADD VECTOR KEY vk (v) TYPE hnsw (M = 16)" > $R/u2_add_index.txt
  ann_ok up test.vold 500 && res U2 "vector index on the old table works" PASS "" || res U2 "vector index on the old table works" FAIL "see ann_up.txt, u2_add_index.txt"
  sql up "CREATE TABLE test.vnew (id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL, VECTOR KEY vk (v) TYPE hnsw (M = 8));
          INSERT INTO test.vnew SELECT id, v FROM test.vold WHERE id <= 300"
  ann_ok up test.vnew 200 && res U2 "new vector table works" PASS "" || res U2 "new vector table works" FAIL "see ann_up.txt"
  for t in vold vnew; do echo "$t $(sql up "SET SESSION innodb_interpreter = 'vec_aux_verify test/$t'; SELECT @@session.innodb_interpreter_output")"; done > $R/u2_verify.txt
  stop_slow up; start up
  ann_ok up test.vold 777 && ann_ok up test.vnew 111 && res U2 "after a restart both indexes still work" PASS "" || res U2 "after a restart both indexes still work" FAIL "see ann_up.txt"
  crashed up && res U2 "no crash in the error log" FAIL "see up_mysqld.err" || res U2 "no crash in the error log" PASS ""
  stop_slow up
else
  res U2 "NEW starts on the OLD datadir" FAIL "see up_mysqld.err"
fi
keep_err up

# ---------------------------------------------------------------- U3
if [ -n "${OLD84:-}" ]; then
  step "U3 in-place upgrade 8.4 -> NEW"
  init b84 $OLD84 && start b84 && base_tables b84 0
  checksums b84 > $R/checksums_b84.txt; stop_slow b84; keep_err b84
  copy_dd b84 up84; cnf up84 $NEW
  if start up84; then
    res U3 "NEW starts on an 8.4 datadir" PASS ""
    grep -iE 'upgrad|\[ERROR\]' $WORK/up84/mysqld.err > $R/u3_upgrade_lines.txt
    checksums up84 > $R/checksums_up84.txt
    diff $R/checksums_b84.txt $R/checksums_up84.txt > $R/u3_diff.txt && res U3 "all tables unchanged" PASS "" || res U3 "all tables unchanged" FAIL "see u3_diff.txt"
    # vector indexes need a single BIGINT UNSIGNED primary key (test.big)
    sql up84 "ALTER TABLE test.big ADD COLUMN v VECTOR(4);
              UPDATE test.big SET v = STRING_TO_VECTOR(CONCAT('[', id, ',0,0,0]'));
              ALTER TABLE test.big MODIFY v VECTOR(4) NOT NULL;
              ALTER TABLE test.big ADD VECTOR KEY vk (v) TYPE hnsw (M = 16)" > $R/u3_vector.txt
    ann_ok up84 test.big 640 && res U3 "VECTOR column + index on an upgraded 8.4 table" PASS "" || res U3 "VECTOR column + index on an upgraded 8.4 table" FAIL "see u3_vector.txt, ann_up84.txt"
    stop_slow up84; start up84
    ann_ok up84 test.big 641 && res U3 "after a restart the index still works" PASS "" || res U3 "after a restart the index still works" FAIL ""
    crashed up84 && res U3 "no crash in the error log" FAIL "see up84_mysqld.err" || res U3 "no crash in the error log" PASS ""
    stop_slow up84
  else
    res U3 "NEW starts on an 8.4 datadir" FAIL "see up84_mysqld.err"
  fi
  keep_err up84
fi

# ---------------------------------------------------------------- D0-D2
step "D: NEW datadirs"
init n0 $NEW && start n0 && base_tables n0 1          # never had a vector index
checksums n0 > $R/checksums_n0.txt; stop_slow n0; keep_err n0
init n1 $NEW && start n1 && base_tables n1 1          # with a vector index
sql n1 "ALTER TABLE test.vold ADD VECTOR KEY vk (v) TYPE hnsw (M = 16);
        CREATE TABLE test.vt (id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL, VECTOR KEY vk (v) TYPE hnsw (M = 8));
        INSERT INTO test.vt SELECT id, v FROM test.vold WHERE id <= 300"
checksums n1 > $R/checksums_n1.txt
sql n1 "SELECT name FROM information_schema.innodb_tables WHERE name LIKE 'test/%' ORDER BY name" > $R/n1_innodb_tables.txt
stop_slow n1; keep_err n1

downgrade() {                   # downgrade <from> <to> <case> <label>: OLD in place on a copy
  copy_dd $1 $2; cnf $2 $OLD
  if start $2; then
    res $3 "$4: OLD starts" PASS ""
    checksums $2 > $R/checksums_$2.txt
    sql $2 "SHOW CREATE TABLE test.vold; SELECT COUNT(*) FROM test.vold;
            SELECT id FROM test.vold ORDER BY DISTANCE(v, STRING_TO_VECTOR('[500,0,0,0]'), 'EUCLIDEAN') LIMIT 1;
            SELECT name FROM information_schema.innodb_tables WHERE name LIKE 'test/%' ORDER BY name;
            CHECK TABLE test.plain, test.ft, test.part, test.js, test.vold" > $R/$2_queries.txt
    sql $2 "SHOW CREATE TABLE test.vt; SELECT COUNT(*) FROM test.vt" >> $R/$2_queries.txt
    crashed $2 && res $3 "$4: no crash" FAIL "see $2_mysqld.err" || res $3 "$4: no crash" PASS ""
    stop_slow $2
  else
    crashed $2 && res $3 "$4: OLD starts" FAIL "crashed on startup, see $2_mysqld.err" \
               || res $3 "$4: OLD starts" CHECK "refused to start: $(grep -m1 '\[ERROR\]' $WORK/$2/mysqld.err | sed 's/^.*\[ERROR\] //' | cut -c1-80)"
  fi
  keep_err $2
}

step "D0 control: NEW datadir without a vector index -> OLD"
downgrade n0 d0 D0 "no vector index ever"
[ -f $R/checksums_d0.txt ] && { diff $R/checksums_n0.txt $R/checksums_d0.txt > $R/d0_diff.txt && res D0 "tables unchanged after the downgrade" PASS "" || res D0 "tables unchanged after the downgrade" FAIL "see d0_diff.txt"; }

step "D1 NEW datadir with vector indexes -> OLD (same-LTS in-place downgrade)"
alive() { sleep 5; $(bd $1)/bin/mysqladmin -uroot -S $(sock_of $1) ping > /dev/null 2>&1; }   # still up 5 s later
copy_dd n1 d1; cnf d1 $OLD
if start d1 && alive d1; then
  res D1 "vector indexes present: OLD starts" PASS ""
  checksums d1 '^test\.(vold|vt)$' > $R/checksums_d1.txt
  diff <(grep -vE '^test\.(vold|vt) ' $R/checksums_n1.txt) $R/checksums_d1.txt > $R/d1_diff_other.txt \
    && res D1 "tables without a vector index unchanged" PASS "" || res D1 "tables without a vector index unchanged" FAIL "see d1_diff_other.txt"
  has_distance=$(sql d1 "SELECT DISTANCE(STRING_TO_VECTOR('[1]'), STRING_TO_VECTOR('[2]'), 'EUCLIDEAN')" | grep -vc ERROR)
  stop_slow d1
else
  crashed d1 && res D1 "vector indexes present: OLD starts" FAIL "crashed on startup" || res D1 "vector indexes present: OLD starts" CHECK "refused to start, see d1_mysqld.err"
fi
keep_err d1
# Each statement on its own fresh copy: OLD runs it; after a crash, does OLD
# restart, and if not, does NEW start and recover the datadir?
ncrash=0; nbrick=0; k=0
echo "result | statement | output | OLD restarts | NEW recovers" > $R/d1_probes.txt
while IFS= read -r q; do
  case "$q" in *DISTANCE*) [ "${has_distance:-0}" = 1 ] || { echo "skip  | $q | OLD has no DISTANCE()" >> $R/d1_probes.txt; continue; };; esac
  k=$((k + 1)); i=d1p$k
  copy_dd n1 $i; cnf $i $OLD
  start $i < /dev/null && alive $i || { echo "nostart | $q" >> $R/d1_probes.txt; keep_err $i; continue; }
  out=$(sql $i "$q" < /dev/null | tr '\n' ' ' | cut -c1-160)
  if alive $i; then echo "ok    | $q | $out | - | -" >> $R/d1_probes.txt; stop_slow $i; rm -rf $WORK/$i; continue; fi
  ncrash=$((ncrash + 1))
  if start $i < /dev/null && alive $i; then rs=yes; stop_slow $i
  else
    rs=NO; nbrick=$((nbrick + 1)); cnf $i $NEW
    if start $i < /dev/null && alive $i; then
      rc="yes: rows $(sql $i "SELECT COUNT(*) FROM test.vold"), $(sql $i "SET SESSION innodb_interpreter = 'vec_aux_verify test/vold'; SELECT @@session.innodb_interpreter_output" | grep -o 'nodes=[0-9]*.*dup_ids=[0-9]*')"
      stop_slow $i
    else rc=NO; fi
  fi
  echo "CRASH | $q | $out | $rs | ${rc:--}" >> $R/d1_probes.txt; rc=
  keep_err $i; rm -rf $WORK/$i
done <<'EOQ'
SHOW CREATE TABLE test.vold
SHOW INDEX FROM test.vold
SELECT v FROM test.vold WHERE id = 5
SELECT COUNT(*) FROM test.vold FORCE INDEX (PRIMARY)
SELECT COUNT(*) FROM test.vold
SELECT id FROM test.vold ORDER BY DISTANCE(v, STRING_TO_VECTOR('[500,0,0,0]'), 'EUCLIDEAN') LIMIT 1
SELECT id FROM test.vold FORCE INDEX (vk) ORDER BY DISTANCE(v, STRING_TO_VECTOR('[500,0,0,0]'), 'EUCLIDEAN') LIMIT 1
CHECK TABLE test.vold
INSERT INTO test.vold VALUES (5001, STRING_TO_VECTOR('[5001,0,0,0]'))
UPDATE test.vold SET v = STRING_TO_VECTOR('[5,0.5,0,0]') WHERE id = 5
UPDATE test.vold SET id = 7001 WHERE id = 7
DELETE FROM test.vold WHERE id = 6
ALTER TABLE test.vold DROP INDEX vk
ALTER TABLE test.vold FORCE
TRUNCATE TABLE test.vold
DROP TABLE test.vold
EOQ
[ $ncrash = 0 ] && res D1 "vector tables on OLD: no crash" PASS "see d1_probes.txt" \
  || res D1 "vector tables on OLD: no crash" FAIL "$ncrash statements crash OLD; after $nbrick of them OLD cannot restart (see d1_probes.txt)"

step "D2 NEW datadir after DROP of every vector index -> OLD"
copy_dd n1 n2; cnf n2 $NEW; start n2
sql n2 "ALTER TABLE test.vold DROP INDEX vk; ALTER TABLE test.vt DROP INDEX vk"
n=$(sql n2 "SELECT COUNT(*) FROM information_schema.innodb_tables WHERE name LIKE 'test/percona_vec%'")
f=$(ls $WORK/n2/data/test/ | grep -c percona_vec)
[ "$n$f" = 00 ] && res D2 "after DROP: no aux table or file left" PASS "" || res D2 "after DROP: no aux table or file left" FAIL "dictionary $n, files $f"
checksums n2 > $R/checksums_n2.txt; stop_slow n2; keep_err n2
downgrade n2 d2 D2 "vector indexes dropped"
[ -f $R/checksums_d2.txt ] && { diff $R/checksums_n2.txt $R/checksums_d2.txt > $R/d2_diff.txt && res D2 "all tables unchanged on OLD (incl. VECTOR data)" PASS "" || res D2 "all tables unchanged on OLD (incl. VECTOR data)" FAIL "see d2_diff.txt"; }

# ---------------------------------------------------------------- D3
step "D3 logical downgrade NEW -> OLD"
cnf n1 $NEW; start n1
$NEW/bin/mysqldump -uroot -S $(sock_of n1) --set-gtid-purged=OFF --databases test > $WORK/dump_new.sql 2> $R/d3_dump.err
v1=$(sql n1 "SELECT SUM(CRC32(VECTOR_TO_STRING(v))) FROM test.vold")
stop_slow n1
init lo $OLD && start lo
$OLD/bin/mysql -uroot -S $(sock_of lo) < $WORK/dump_new.sql > $R/d3_load_as_is.txt 2>&1
grep -q ERROR $R/d3_load_as_is.txt && res D3 "dump with VECTOR KEY refused by OLD" PASS "$(grep -m1 ERROR $R/d3_load_as_is.txt | cut -c1-70)" \
  || res D3 "dump with VECTOR KEY refused by OLD" CHECK "loaded without error: see d3_load_as_is.txt"
stop_slow lo; rm -rf $WORK/lo; init lo $OLD && start lo
perl -0pe 's/,\n\s*VECTOR KEY [^\n]*//g' $WORK/dump_new.sql > $WORK/dump_new_nokey.sql
grep -c 'VECTOR KEY' $WORK/dump_new_nokey.sql > $R/d3_keys_left.txt
$OLD/bin/mysql -uroot -S $(sock_of lo) < $WORK/dump_new_nokey.sql > $R/d3_load_nokey.txt 2>&1
grep -q ERROR $R/d3_load_nokey.txt && res D3 "dump without the VECTOR KEY lines loads on OLD" FAIL "see d3_load_nokey.txt" || res D3 "dump without the VECTOR KEY lines loads on OLD" PASS ""
checksums lo > $R/checksums_lo.txt
diff <(cut -d' ' -f1,2 $R/checksums_n1.txt) <(cut -d' ' -f1,2 $R/checksums_lo.txt) > $R/d3_diff.txt && res D3 "same tables and row counts as NEW" PASS "" || res D3 "same tables and row counts as NEW" FAIL "see d3_diff.txt"
v2=$(sql lo "SELECT SUM(CRC32(VECTOR_TO_STRING(v))) FROM test.vold")
[ "$v1" = "$v2" ] && res D3 "vectors identical after the logical downgrade" PASS "" || res D3 "vectors identical after the logical downgrade" FAIL "NEW $v1, OLD $v2"
stop_slow lo; keep_err lo

# ---------------------------------------------------------------- D4
if [ -n "${OLD84:-}" ]; then
  step "D4 logical 9.7 -> 8.4 (rollback only)"
  init l84 $OLD84 && start l84
  $OLD84/bin/mysql -uroot -S $(sock_of l84) < $WORK/dump_new_nokey.sql > $R/d4_load_all.txt 2>&1
  grep -q ERROR $R/d4_load_all.txt && res D4 "VECTOR tables refused by 8.4" PASS "$(grep -m1 ERROR $R/d4_load_all.txt | cut -c1-60)" || res D4 "VECTOR tables refused by 8.4" CHECK "loaded"
  sql l84 "DROP DATABASE IF EXISTS test"
  cnf n1 $NEW; start n1
  $NEW/bin/mysqldump -uroot -S $(sock_of n1) --set-gtid-purged=OFF --databases test --ignore-table=test.vold --ignore-table=test.vt > $WORK/dump_novec.sql 2>> $R/d3_dump.err
  stop_slow n1
  $OLD84/bin/mysql -uroot -S $(sock_of l84) < $WORK/dump_novec.sql > $R/d4_load_novec.txt 2>&1
  grep -q ERROR $R/d4_load_novec.txt && res D4 "tables without VECTOR load on 8.4" FAIL "see d4_load_novec.txt" || res D4 "tables without VECTOR load on 8.4" PASS ""
  stop_slow l84; keep_err l84
fi

# ---------------------------------------------------------------- collect
step "collect"
echo; cat $S
echo; echo "FAIL: $(grep -c ' FAIL ' $S)  CHECK: $(grep -c ' CHECK ' $S)  PASS: $(grep -c ' PASS ' $S)"
cd $WORK && rm -f ~/ud_results.zip && zip -qr ~/ud_results.zip results && ls -l ~/ud_results.zip
echo "$(date) done"
