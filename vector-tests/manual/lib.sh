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

# lib.sh: shared helpers for the manual scripts. Each script sets W
# shellcheck shell=bash
# (its work dir) and PORT, then sources this file.
# REL / DBG: install directories (with bin/mysqld) of a release and a debug
# build of the same source. Both are required; see ../README.md.
REL=${REL:-}; DBG=${DBG:-}
for v in REL DBG; do
  [ -x "${!v}/bin/mysqld" ] || { echo "Set $v to the install directory of the $( [ $v = REL ] && echo release || echo debug ) build (it must contain bin/mysqld)"; exit 1; }
done
CLI=$REL                                  # mysql / mysqladmin used for every server
[ -x $CLI/bin/mysql ] || CLI=$DBG
KIT=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
pkill -f -- "--datadir=$W/" 2>/dev/null; sleep 1
[ "${KEEP_W:-0}" = 1 ] || rm -rf $W
mkdir -p $W/report
OUT=$W/report; ROWS=$OUT/rows.md; touch $ROWS
D=""                                      # datadir of the server q() talks to

step() { echo; echo "===== $(date '+%F %T') $*"; }
row()  { printf '| %s | %s | %s | %s |\n' "$1" "$2" "$3" "$4" >> $ROWS
         printf '%-6s %-62s %-6s %s\n' "$1" "$2" "$3" "$4"; }
pf()   { [ "$1" = "$2" ] && echo PASS || echo FAIL; }
bname(){ [ "$1" = "$DBG" ] && echo debug || echo release; }

init_dd() {   # init_dd <basedir> <datadir>
  rm -rf $2 $2.*
  $1/bin/mysqld --no-defaults --basedir=$1 --datadir=$2 --initialize-insecure > $2.init 2>&1 \
    || { echo "initialize failed, see $2.init"; return 1; }
}
waitup() {    # waitup <datadir> [pid to watch]: 0 once the server answers
  local i
  for i in $(seq 1 ${UP_TIMEOUT:-900}); do
    $CLI/bin/mysqladmin -uroot -S $1.sock ping > /dev/null 2>&1 && return 0
    [ -n "$2" ] && ! kill -0 $2 2>/dev/null && return 1
    sleep 1
  done
  return 1
}
mysqld_args() {   # mysqld_args <basedir> <datadir> [extra options]: the command line every start uses
  local b=$1 d=$2; shift 2
  echo $b/bin/mysqld --no-defaults --basedir=$b --datadir=$d --port=$PORT --socket=$d.sock \
    --mysqlx=OFF --log-error=$d.err --pid-file=$d.pid --secure-file-priv= --skip-log-bin \
    --innodb-buffer-pool-size=${BP:-1G} "$@"
}
srv() {       # srv <basedir> <datadir> [mysqld options]: start, 0 when up
  local b=$1 d=$2; shift 2
  rm -f $d.sock $d.sock.lock
  $(mysqld_args $b $d "$@") > /dev/null 2>&1 &
  D=$d; waitup $d $!
}
spid()  { cat ${1:-$D}.pid 2>/dev/null; }
alive() { local p=$(spid $1); [ -n "$p" ] && kill -0 $p 2>/dev/null; }
down() {      # down <datadir>: clean shutdown; kill -9 if it hangs for 10 minutes
  local d=${1:-$D} p=$(spid ${1:-$D}); [ -n "$p" ] && kill -0 $p 2>/dev/null || return 0
  $CLI/bin/mysqladmin -uroot -S $d.sock shutdown 2>/dev/null
  for i in $(seq 1 600); do kill -0 $p 2>/dev/null || break; sleep 1; done
  kill -0 $p 2>/dev/null && { echo "shutdown hung, kill -9"; kill -9 $p; }
  sleep 1
}
kill9() {     # kill9 <datadir>
  local p=$(spid ${1:-$D}); [ -n "$p" ] || return 0
  kill -9 $p 2>/dev/null; while kill -0 $p 2>/dev/null; do sleep 0.2; done; sleep 1
}
q()  { $CLI/bin/mysql -uroot -S $D.sock -N -B -e "SET SESSION cte_max_recursion_depth = 100000000; SET SESSION group_concat_max_len = 16777216; $1" 2>&1; }
qe() { local t0=$(date +%s%N); local o; o=$(q "$1"); echo "$o"; echo "elapsed_ms=$(( ($(date +%s%N) - t0) / 1000000 ))"; }
rss_kb() { awk '/^VmRSS/ { print $2 }' /proc/$(spid $1)/status 2>/dev/null; }
errs_since() {  # errs_since <datadir> <line no>: [ERROR] / assertion / corrupt lines logged after that line
  tail -n +$(( ${2:-0} + 1 )) ${1:-$D}.err 2>/dev/null | grep -E '\[ERROR\]|Assertion|signal [0-9]|corrupt' \
    | grep -vE 'component_percona_telemetry|MY-013129' ; }
errlines() { wc -l < ${1:-$D}.err 2>/dev/null || echo 0; }
is_debug() { q "SELECT @@version" | grep -q debug; }
interp() {   # interp <cmd> <db/table>: debug-build interpreter command (vec_aux_verify, vec_aux_dump, vec_runtime_info, vec_next_id)
  q "SET SESSION innodb_interpreter = '$1 $2'; SELECT @@session.innodb_interpreter_output"; }

# Random vectors: rvec <dims> [seed]  ->  [a,b,...]
rvec() { awk -v n=$1 -v s=${2:-$RANDOM$RANDOM} 'BEGIN { srand(s); printf "["; for (i = 1; i <= n; i++) printf "%s%.5f", (i > 1 ? "," : ""), rand() * 2 - 1; print "]" }'; }
# SQL that fills <db.table> (id, v) with <rows> random <dims>-d vectors, ids <start>.. (no index needed)
fill_sql() {  # fill_sql <db.table> <start> <rows> <dims>
  echo "INSERT INTO $1 (id, v) SELECT r.n, STRING_TO_VECTOR(CONCAT('[', GROUP_CONCAT(ROUND(RAND() * 2 - 1, 5) ORDER BY d.i), ']'))
          FROM (WITH RECURSIVE s(n) AS (SELECT $2 UNION ALL SELECT n + 1 FROM s WHERE n < $2 + $3 - 1) SELECT n FROM s) r
          JOIN (WITH RECURSIVE s(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM s WHERE i < $4) SELECT i FROM s) d
         GROUP BY r.n"
}
fill() {      # fill <db.table> <start> <rows> <dims> [chunk]: random rows in chunks
  local t=$1 s=$2 n=$3 dim=$4 ch=${5:-20000} done=0 k
  while [ $done -lt $n ]; do
    k=$ch; [ $((n - done)) -lt $k ] && k=$((n - done))
    q "$(fill_sql $t $((s + done)) $k $dim)" | grep -i error && return 1
    done=$((done + k))
  done
}

# Findability: every row's own vector must bring the row back as the top-1
# answer through the index (vectors are random, so there are no ties).
# unfind <db.table> [where] [ef_search] -> "checked missed first_missed_ids..."
unfind() {
  local t=$1 w=${2:-1} ef=${3:-100}
  q "SELECT id, VECTOR_TO_STRING(v) FROM $t WHERE $w ORDER BY id" > $W/uf.in
  awk -F'\t' -v t=$t -v ef=$ef 'BEGIN { print "SET SESSION innodb_hnsw_ef_search = " ef ";" }
       NF == 2 { printf "SELECT %s, id FROM %s FORCE INDEX (vk) ORDER BY DISTANCE(v, STRING_TO_VECTOR(\x27%s\x27), \x27EUCLIDEAN\x27) LIMIT 1;\n", $1, t, $2 }' $W/uf.in \
    | $CLI/bin/mysql -uroot -S $D.sock -N -B --force 2> $W/uf.err \
    | awk -v n=$(grep -c . $W/uf.in) 'NF >= 2 { got[$1] = $2 } END { m = 0; f = ""; for (k in got) if (got[k] != k) { m++; if (m <= 10) f = f " " k }
                                         miss_no_answer = n - length(got); print n, m + miss_no_answer, f }'
}
plan_ok() {   # plan_ok <db.table> <dims>: 0 when an ANN query on the table uses the vector index
  q "EXPLAIN SELECT id FROM $1 FORCE INDEX (vk) ORDER BY DISTANCE(v, STRING_TO_VECTOR('$(rvec $2 7)'), 'EUCLIDEAN') LIMIT 1" | grep -q vector_ann
}
zipout() {    # zipout <name>: ~/<name>.zip with the report
  [ -f $OUT/report.md ] || { echo "# $1"; echo; echo '| Case | Check | Result | Detail |'; echo '|---|---|---|---|'; cat $ROWS; } > $OUT/report.md
  ( cd $W && rm -f ~/$1.zip && zip -qr ~/$1.zip report ) && ls -l ~/$1.zip
}
report_head() { # report_head <title> <build...>
  { echo "# $1"; echo; echo "- Date: $(date)"; shift
    for b in "$@"; do echo "- $(bname $b): $($b/bin/mysqld --version | sed 's/^.*Ver //')"; done
    echo; } > $OUT/head.md
}
report_end() {  # report_end <zip name>
  { cat $OUT/head.md; echo "Totals: PASS $(grep -c '| PASS |' $ROWS), FAIL $(grep -c '| FAIL |' $ROWS), REVIEW/INFO $(grep -cE '\| (REVIEW|INFO) \|' $ROWS)"; echo
    echo '| Case | Check | Result | Detail |'; echo '|---|---|---|---|'; cat $ROWS; } > $OUT/report.md
  zipout $1
}
