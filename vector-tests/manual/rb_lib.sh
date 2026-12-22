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

# Helpers for the manual backup / restore cases RB-10, RB-11 and RB-12
# (see RB_10_11_12.md). Source it:   . ./rb_lib.sh
#
# Settings (environment):
#   SERVER_SRC  the install to copy (default $DBG, the debug build). It is copied
#               to $WORK/server once, so keyring manifests written here never
#               touch the install that MTR uses.
#   WORK        working directory (default ~/rbtest)
#   PXB         xtrabackup binary (default: xtrabackup in PATH)
#   MYSQLSH     MySQL Shell binary (default: mysqlsh in PATH)
#   ROWS        rows in qa.t1 (default 5000; use 20000 on a release build)
SERVER_SRC=${SERVER_SRC:-${DBG:-}}
WORK=${WORK:-$HOME/rbtest}
PXB=${PXB:-xtrabackup}
MYSQLSH=${MYSQLSH:-mysqlsh}
ROWS=${ROWS:-5000}
BASE=$WORK/server

rb_prepare_server() {           # copy the install once and set up keyring lookup
  mkdir -p $WORK
  [ -x $BASE/bin/mysqld ] || cp -a "$SERVER_SRC" $BASE || return 1
  # Global manifest and config only say "look in the datadir", so each
  # instance has its own keyring file.
  echo '{ "read_local_manifest": true }' > $BASE/bin/mysqld.my
  echo '{ "read_local_config": true }' > $BASE/lib/plugin/component_keyring_file.cnf
  $BASE/bin/mysqld --version
  $PXB --version 2>&1 | head -2
  $MYSQLSH --version
}

port_of() {                     # a fixed port per instance name
  case $1 in
    src) echo 3407;; r1) echo 3408;; r2) echo 3409;; r3) echo 3410;; r4) echo 3411;; imp) echo 3412;;
    ld_qa) echo 3413;; ld_qa_hex) echo 3414;; sh_fulltext) echo 3415;; sh_off) echo 3416;; sh_all) echo 3417;;
    *) echo $(( 3420 + $(echo "$1" | cksum | cut -d' ' -f1) % 500 ));;
  esac
}
sock_of() { echo $WORK/$1/mysqld.sock; }
dd_of()   { echo $WORK/$1/data; }

rb_keyring_files() {            # per-instance keyring manifest + config in the datadir
  local d=$(dd_of $1)
  echo '{ "components": "file://component_keyring_file" }' > $d/mysqld.my
  echo "{ \"path\": \"$WORK/$1/keyring\", \"read_only\": false }" > $d/component_keyring_file.cnf
}

rb_cnf() {                      # my.cnf for one instance
  local n=$1 d=$(dd_of $1)
  cat > $WORK/$n/my.cnf <<EOF
[mysqld]
basedir=$BASE
datadir=$d
port=$(port_of $n)
socket=$(sock_of $n)
mysqlx=OFF
log-error=$WORK/$n/mysqld.err
pid-file=$WORK/$n/mysqld.pid
server-id=$(port_of $n)
log-bin=binlog
gtid-mode=ON
enforce-gtid-consistency=ON
binlog-format=ROW
local-infile=ON
innodb-buffer-pool-size=1G
innodb-hnsw-max-memory=4G
secure-file-priv=$WORK
EOF
}

rb_init() {                     # rb_init <name>: new empty instance
  local n=$1
  rm -rf $WORK/$n; mkdir -p $WORK/$n
  rb_cnf $n
  $BASE/bin/mysqld --defaults-file=$WORK/$n/my.cnf --initialize-insecure || return 1
  rb_keyring_files $n
}

rb_start() {
  local n=$1
  $BASE/bin/mysqld --defaults-file=$WORK/$n/my.cnf > /dev/null 2>&1 &
  for i in $(seq 1 120); do
    $BASE/bin/mysqladmin -uroot -S $(sock_of $n) ping > /dev/null 2>&1 && return 0
    sleep 1
  done
  echo "$n did not start; see $WORK/$n/mysqld.err"; tail -20 $WORK/$n/mysqld.err; return 1
}

rb_stop() { $BASE/bin/mysqladmin -uroot -S $(sock_of $1) shutdown 2>/dev/null; sleep 2; }

sql()  { $BASE/bin/mysql -uroot -S $(sock_of $1) --local-infile=1 -N -B -e "$2"; }
sqlv() { $BASE/bin/mysql -uroot -S $(sock_of $1) -t -e "$2"; }     # table output

rb_load_data() {                # rb_load_data <name>: schema qa, t1, t2 (encrypted), t3
  local n=$1
  sql $n "CREATE DATABASE qa"
  sql $n "SET SESSION cte_max_recursion_depth = 10000000;
    CREATE TABLE qa.t1 (id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL, c INT);
    INSERT INTO qa.t1 WITH RECURSIVE s(n) AS (SELECT 1 UNION ALL SELECT n + 1 FROM s WHERE n < $ROWS)
      SELECT n, STRING_TO_VECTOR(CONCAT('[', n, ',0,0,0]')), n FROM s;
    SET SESSION innodb_parallel_read_threads = 1;
    ALTER TABLE qa.t1 ADD VECTOR KEY vk (v) TYPE hnsw (M = 16);
    CREATE TABLE qa.t2 (id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL,
                        VECTOR KEY vk (v) TYPE hnsw (M = 8)) ENCRYPTION = 'Y';
    INSERT INTO qa.t2 SELECT id, v FROM qa.t1 WHERE id <= 1000;
    CREATE TABLE qa.t3 (id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(32) NOT NULL);
    INSERT INTO qa.t3
      SELECT s.n, STRING_TO_VECTOR(CONCAT('[', GROUP_CONCAT(ROUND(SIN(s.n * 13 + k.k * 7), 6) ORDER BY k.k), ']'))
      FROM (WITH RECURSIVE s(n) AS (SELECT 1 UNION ALL SELECT n + 1 FROM s WHERE n < 2000) SELECT n FROM s) s
      CROSS JOIN (WITH RECURSIVE kk(k) AS (SELECT 1 UNION ALL SELECT k + 1 FROM kk WHERE k < 32) SELECT k FROM kk) k
      GROUP BY s.n;
    ALTER TABLE qa.t3 ADD VECTOR KEY vk (v) TYPE hnsw (M = 16, metric = cosine);
    ANALYZE TABLE qa.t1, qa.t2, qa.t3;"
  sql $n "SELECT table_name, table_rows FROM information_schema.tables WHERE table_schema = 'qa'"
}

rb_writer_start() {             # rb_writer_start <name>: INSERT / UPDATE / DELETE loop
  local n=$1
  ( i=1000000
    while :; do
      i=$((i + 1)); u=$(( (RANDOM % ROWS) + 1 )); d=$(( (RANDOM % ROWS) + 1 ))
      echo "INSERT INTO qa.t1 VALUES ($i, STRING_TO_VECTOR('[$((i - 990000)).5,0,0,0]'), $i);"
      echo "UPDATE qa.t1 SET v = STRING_TO_VECTOR('[$u.25,0,0,0]'), c = -1 WHERE id = $u;"
      echo "DELETE FROM qa.t1 WHERE id = $d AND c <> -1;"
      echo "UPDATE qa.t2 SET v = STRING_TO_VECTOR('[$((u % 1000)).75,0,0,0]') WHERE id = $(( (u % 1000) + 1 ));"
      [ $((i % 50)) -eq 0 ] && echo "SELECT SLEEP(0.05);"
    done ) | $BASE/bin/mysql -uroot -S $(sock_of $n) --force > $WORK/$n/writer.log 2>&1 &
  echo $! > $WORK/$n/writer.pid
  echo "writer started on $n"
}

rb_writer_stop() {
  local n=$1
  [ -f $WORK/$n/writer.pid ] && pkill -P $(cat $WORK/$n/writer.pid) 2>/dev/null
  kill $(cat $WORK/$n/writer.pid) 2>/dev/null; pkill -f "mysql -uroot -S $(sock_of $n) --force" 2>/dev/null
  rm -f $WORK/$n/writer.pid; sleep 1
  echo "writer stopped on $n; errors: $(grep -c ERROR $WORK/$n/writer.log 2>/dev/null)"
}

rb_selftop1() {                 # rb_selftop1 <name> <table> <n ids>: own-vector top-1 misses
  local n=$1 t=$2 k=${3:-300} f=$WORK/$1/selftop1_$2.sql
  sql $n "SELECT id FROM qa.$t ORDER BY RAND(1) LIMIT $k" |
    awk -v t=$t '{ printf "SELECT v INTO @q FROM qa.%s WHERE id = %s; SELECT %s, IFNULL((SELECT id FROM qa.%s ORDER BY DISTANCE(v, @q, \"EUCLIDEAN\") LIMIT 1), 0);\n", t, $1, $1, t }' > $f
  $BASE/bin/mysql -uroot -S $(sock_of $n) -N -B < $f | awk '$1 != $2 { m++; if (!f) f = $1 } END { printf "selftop1 %s: checked %d, misses %d, first %s\n", "'$t'", NR, m + 0, f }'
}

rb_ann_set() {                  # rb_ann_set <name>: fixed ANN query set, top 10 each
  local n=$1
  for q in 7 120 555 999 1777 2500 3333 4100 4999; do
    echo "t1 [$q.5]: $(sql $n "SELECT GROUP_CONCAT(id ORDER BY d, id) FROM (SELECT id, DISTANCE(v, STRING_TO_VECTOR('[$q.5,0,0,0]'), 'EUCLIDEAN') d FROM qa.t1 ORDER BY DISTANCE(v, STRING_TO_VECTOR('[$q.5,0,0,0]'), 'EUCLIDEAN') LIMIT 10) x")"
  done
  for q in 3 33 333 999; do
    echo "t3 row $q: $(sql $n "SELECT v INTO @q FROM qa.t3 WHERE id = $q; SELECT GROUP_CONCAT(id ORDER BY d, id) FROM (SELECT id, DISTANCE(v, @q, 'COSINE') d FROM qa.t3 ORDER BY DISTANCE(v, @q, 'COSINE') LIMIT 10) x")"
  done
}

rb_fingerprint() {              # rb_fingerprint <name> <label>: everything compared later
  local n=$1 out=$WORK/$1/fp_$2.txt
  {
    echo "== $n $2 $(date)"
    echo "-- rows and vector checksums"
    for t in t1 t2 t3; do echo "$t $(sql $n "SELECT COUNT(*), SUM(CRC32(VECTOR_TO_STRING(v))) FROM qa.$t")"; done
    echo "-- definitions"
    for t in t1 t2 t3; do sql $n "SHOW CREATE TABLE qa.$t" | tr '\t' '\n' | grep -iE 'vector key|ENCRYPTION'; done
    echo "-- aux tables (dictionary, encryption, files)"
    sql $n "SELECT name, encryption FROM information_schema.innodb_tablespaces WHERE name LIKE 'qa/%' ORDER BY name" | sed 's/[0-9a-f]\{16\}_[0-9a-f]\{16\}/<id>/'
    ls $(dd_of $n)/qa/ | sed 's/[0-9a-f]\{16\}_[0-9a-f]\{16\}/<id>/' | sort | tr '\n' ' '; echo
    echo "-- vec_aux_verify (debug builds)"
    for t in t1 t2 t3; do echo "$t $(sql $n "SET SESSION innodb_interpreter = 'vec_aux_verify qa/$t'; SELECT @@session.innodb_interpreter_output")"; done
    echo "-- plan"
    sql $n "EXPLAIN SELECT id FROM qa.t1 ORDER BY DISTANCE(v, STRING_TO_VECTOR('[10,0,0,0]'), 'EUCLIDEAN') LIMIT 5" | cut -f4,6
    echo "-- check table"
    sql $n "CHECK TABLE qa.t1, qa.t2, qa.t3"
    echo "-- graph memory before / after the query set (lazy load, no rebuild)"
    echo "before $(sql $n "SHOW GLOBAL STATUS LIKE 'Innodb_hnsw_memory_used'")"
    echo "-- ANN query set"
    rb_ann_set $n
    echo "after $(sql $n "SHOW GLOBAL STATUS LIKE 'Innodb_hnsw_memory_used'")"
    echo "-- own-vector top-1"
    rb_selftop1 $n t1 300
    rb_selftop1 $n t3 300
    echo "-- error log: corruption, missing tablespace, assertion"
    grep -iE 'corrupt|missing|assert|percona_vec' $WORK/$n/mysqld.err | sed 's/^[0-9T:.Z-]* *[0-9]* //' | tail -10
  } > $out 2>&1
  echo "fingerprint: $out"
}
