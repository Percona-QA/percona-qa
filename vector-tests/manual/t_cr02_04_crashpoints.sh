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

# CR-02, CR-03, CR-04: crash at the exact points inside a graph insert.
# The branch has no DBUG hook there, so gdb provides it: mysqld runs under gdb
# with a breakpoint on the persist callback, and gdb SIGKILLs the server the
# moment that callback is entered (the same as kill -9 at that instruction).
#
#   CR-02  vec_persist_update_neighbors (1st call): the new node's row has
#          committed, no neighbour list has been rewritten, the user's INSERT
#          has not committed. Also for a vector UPDATE.
#   CR-03  vec_persist_entry_point on an insert that draws a new top layer:
#          node row and neighbour lists committed, aux record 0 still names the
#          old entry point.
#   CR-04  vec_persist_entry_point on the very first insert into an empty
#          index: node row committed, record 0 does not exist yet.
#
#   nohup ./t_cr02_04_crashpoints.sh > cr02_04.out 2>&1 &
#
# Needs gdb. Optional: BUILDS (default "dbg rel"; dbg adds aux-level checks with
# vec_aux_dump / vec_aux_verify), REL, DBG, W (~/qa_crpts). About 20-40 min
# (gdb loads the debug symbols at every start). Result: ~/cr02_04.zip
W=${W:-$HOME/qa_crpts}; PORT=${PORT:-3731}
. "$(dirname "$0")/lib.sh"
command -v gdb > /dev/null || { echo "gdb is needed"; exit 1; }
BUILDS=${BUILDS:-dbg rel}
DIM=8

gdbrun() {    # gdbrun <basedir> <datadir> <function>: mysqld under gdb, SIGKILLed when <function> is entered
  local b=$1 d=$2 fn=$3
  rm -f $d.sock $d.sock.lock
  gdb -q -batch -nx -ex 'set pagination off' -ex 'set confirm off' -ex 'set breakpoint pending off' \
      -ex 'handle SIGUSR1 SIGUSR2 SIGPIPE SIGALRM SIGHUP SIGTERM nostop noprint pass' \
      -ex "break $fn" -ex run -ex 'bt 12' -ex kill \
      --args $(mysqld_args $b $d --innodb-buffer-pool-size=512M) < /dev/null > $d.gdb 2>&1 &
  GDBPID=$!; D=$d
  waitup $d $GDBPID || { echo "server under gdb did not start (see $d.gdb, $d.err)"; return 1; }
  grep -q '^Breakpoint 1 at' $d.gdb || { echo "gdb could not set a breakpoint on $fn (no symbols?)"; return 2; }
}
hit() { grep -q "Breakpoint 1, .*$2" $1.gdb && echo yes || echo no; }   # hit <datadir> <function>
wait_gdb() { local i; for i in $(seq 1 120); do kill -0 $GDBPID 2>/dev/null || break; sleep 1; done
             kill -9 $GDBPID 2>/dev/null; kill9 $D; }   # never leave a stopped mysqld behind
mk_table() {  # mk_table <rows>: test.t with M = 4 and <rows> random rows
  q "CREATE DATABASE IF NOT EXISTS test; DROP TABLE IF EXISTS test.t;
     CREATE TABLE test.t (id BIGINT UNSIGNED PRIMARY KEY, v VECTOR($DIM) NOT NULL, VECTOR KEY vk (v) TYPE hnsw (M = 4))" > /dev/null
  [ $1 -gt 0 ] && fill test.t 1 $1 $DIM
}
ep() { interp vec_aux_dump test/t | grep -o 'id=0 level=[0-9]* base_pk=[0-9]*' | head -1; }   # aux record 0 (debug)
after_checks() {  # after_checks <case> <build> <expected rows> <crashed id or "">
  local c=$1 b=$2 n=$3 cid=$4 e0=$5 r
  r=$(q "SELECT COUNT(*) FROM test.t")
  row $c "$b: committed rows after recovery" "$(pf $r $n)" "$r of $n"
  [ -n "$cid" ] && row $c "$b: the crashed statement's row is absent" "$(pf "$(q "SELECT COUNT(*) FROM test.t WHERE id = $cid")" 0)" ""
  r=$(unfind test.t); row $c "$b: every committed row findable through the index" "$(pf "$(echo $r | cut -d' ' -f2)" 0)" "checked/missed/first: $r"
  row $c "$b: CHECK TABLE" "$(q "CHECK TABLE test.t" | grep -q 'status.OK' && echo PASS || echo FAIL)" "$(q "CHECK TABLE test.t" | tail -1)"
  if is_debug; then
    row $c "$b: aux after recovery (debug)" INFO "$(interp vec_aux_verify test/t | tr '\n' ' ' | cut -c1-160); $(interp vec_runtime_info test/t | tr '\n' ' ')"
  fi
  r=$(errs_since $D $e0 | wc -l)
  row $c "$b: no error / corruption lines at recovery" "$(pf $r 0)" "$(errs_since $D $e0 | head -2 | cut -c1-150 | tr '\n' ' ')"
}
then_works() {    # then_works <case> <build> <rows now>: 50 more inserts, restart, all findable
  local c=$1 b=$2 n=$3 r
  fill test.t 900001 50 $DIM
  down; srv $B $DD
  r=$(unfind test.t)
  row $c "$b: 50 inserts after recovery, then a restart: all findable" "$(pf "$(echo $r | cut -d' ' -f2)" 0)" "rows $(q "SELECT COUNT(*) FROM test.t"), checked/missed: $r"
  plan_ok test.t $DIM || row $c "$b: ANN plan uses the index" FAIL "EXPLAIN shows no vector_ann: the findability numbers above are not meaningful"
}

report_head "CR-02 / CR-03 / CR-04: crashes inside a graph insert (gdb breakpoints)" $REL $DBG
for bb in $BUILDS; do
  [ $bb = dbg ] && B=$DBG || B=$REL; bn=$(bname $B)
  [ -x $B/bin/mysqld ] || { echo "no $B/bin/mysqld, skipping $bn"; continue; }

  # ------------------------------------------------------------ CR-02 INSERT
  step "CR-02 $bn: crash after the node row commits, before any neighbour update (INSERT)"
  DD=$W/cr02_$bb; init_dd $B $DD && srv $B $DD; mk_table 50; down
  gdbrun $B $DD vec_persist_update_neighbors || { row CR-02 "$bn: mysqld under gdb, breakpoint on vec_persist_update_neighbors" FAIL "rc $? (2 = no symbol in this build)"; wait_gdb; continue; }
  e0=$(errlines $DD)
  q "INSERT INTO test.t VALUES (1000, STRING_TO_VECTOR('$(rvec $DIM)'))" > $OUT/cr02_${bb}_insert.txt
  wait_gdb; cp $DD.gdb $OUT/cr02_${bb}_insert.gdb
  row CR-02 "$bn: server killed inside vec_persist_update_neighbors" "$(pf $(hit $DD vec_persist_update_neighbors) yes)" "client: $(head -c 80 $OUT/cr02_${bb}_insert.txt)"
  srv $B $DD || { row CR-02 "$bn: restart after the crash" FAIL "see $DD.err"; continue; }
  after_checks CR-02 $bn 50 1000 $e0
  then_works CR-02 $bn
  down

  # ------------------------------------------------------------ CR-02 UPDATE
  step "CR-02 $bn: the same crash during a vector UPDATE"
  DD=$W/cr02u_$bb; init_dd $B $DD && srv $B $DD; mk_table 50
  old=$(q "SELECT VECTOR_TO_STRING(v) FROM test.t WHERE id = 7"); down
  gdbrun $B $DD vec_persist_update_neighbors || { row CR-02 "$bn: mysqld under gdb (UPDATE case)" FAIL "rc $?"; wait_gdb; continue; }
  e0=$(errlines $DD)
  q "UPDATE test.t SET v = STRING_TO_VECTOR('$(rvec $DIM)') WHERE id = 7" > /dev/null
  wait_gdb; cp $DD.gdb $OUT/cr02_${bb}_update.gdb
  row CR-02 "$bn: server killed inside vec_persist_update_neighbors (UPDATE)" "$(pf $(hit $DD vec_persist_update_neighbors) yes)" ""
  srv $B $DD || { row CR-02 "$bn: restart after the UPDATE crash" FAIL "see $DD.err"; continue; }
  row CR-02 "$bn: row 7 keeps its old vector" "$(pf "$(q "SELECT VECTOR_TO_STRING(v) FROM test.t WHERE id = 7")" "$old")" ""
  after_checks CR-02 $bn 50 "" $e0
  down

  # ------------------------------------------------------------ CR-03
  step "CR-03 $bn: crash before aux record 0 moves to a new top-layer node"
  DD=$W/cr03_$bb; init_dd $B $DD && srv $B $DD; mk_table 20
  ep0=$(is_debug && ep); down
  gdbrun $B $DD vec_persist_entry_point || { row CR-03 "$bn: mysqld under gdb, breakpoint on vec_persist_entry_point" FAIL "rc $?"; wait_gdb; continue; }
  e0=$(errlines $DD); cid=""
  for id in $(seq 2001 40000); do      # a new top layer is drawn at random: insert until it happens
    q "INSERT INTO test.t VALUES ($id, STRING_TO_VECTOR('$(rvec $DIM $id)'))" | grep -q 'Lost connection\|2013\|2002' && { cid=$id; break; }
    alive $DD || { cid=$id; break; }
  done
  wait_gdb; cp $DD.gdb $OUT/cr03_${bb}.gdb
  row CR-03 "$bn: server killed inside vec_persist_entry_point" "$(pf $(hit $DD vec_persist_entry_point) yes)" "on insert id ${cid:-none} (rows inserted before: $(( ${cid:-2001} - 2001 )))"
  [ -z "$cid" ] && continue
  srv $B $DD || { row CR-03 "$bn: restart after the crash" FAIL "see $DD.err"; continue; }
  n=$(( 20 + cid - 2001 ))
  if is_debug; then
    ep1=$(ep); lvl=$(interp vec_aux_dump test/t | grep " base_pk=$cid " | grep -o 'level=[0-9]*')
    row CR-03 "$bn: record 0 after recovery vs before the inserts (debug)" INFO "before: $ep0; after: $ep1; crashed node: ${lvl:-not in aux}"
  fi
  after_checks CR-03 $bn $n $cid $e0
  if is_debug; then                    # it heals through normal growth: insert until record 0 moves
    ep1=$(ep); k=0
    while [ $k -lt 3000 ] && [ "$(ep)" = "$ep1" ]; do k=$((k + 50)); fill test.t $((50001 + k)) 50 $DIM; done
    row CR-03 "$bn: a later insert moves record 0 to a higher node (heals)" "$( [ "$(ep)" != "$ep1" ] && echo PASS || echo REVIEW)" "after $k more rows: $(ep)"
  fi
  then_works CR-03 $bn
  down

  # ------------------------------------------------------------ CR-04
  step "CR-04 $bn: crash on the very first insert, before record 0 exists"
  DD=$W/cr04_$bb; init_dd $B $DD && srv $B $DD; mk_table 0; down
  gdbrun $B $DD vec_persist_entry_point || { row CR-04 "$bn: mysqld under gdb, breakpoint on vec_persist_entry_point" FAIL "rc $?"; wait_gdb; continue; }
  e0=$(errlines $DD)
  q "INSERT INTO test.t VALUES (1, STRING_TO_VECTOR('$(rvec $DIM)'))" > /dev/null
  wait_gdb; cp $DD.gdb $OUT/cr04_${bb}.gdb
  row CR-04 "$bn: server killed inside vec_persist_entry_point (first insert)" "$(pf $(hit $DD vec_persist_entry_point) yes)" ""
  srv $B $DD || { row CR-04 "$bn: restart after the crash" FAIL "see $DD.err"; continue; }
  is_debug && row CR-04 "$bn: aux after recovery (debug)" INFO "$(interp vec_aux_dump test/t | head -3 | tr '\n' ' ' | cut -c1-200)"
  r=$(q "SELECT COUNT(*) FROM (SELECT id FROM test.t FORCE INDEX (vk) ORDER BY DISTANCE(v, STRING_TO_VECTOR('$(rvec $DIM)'), 'EUCLIDEAN') LIMIT 5) x")
  row CR-04 "$bn: the index loads as empty: an ANN query returns 0 rows, no error" "$(pf "$r" 0)" "$r"
  after_checks CR-04 $bn 0 1 $e0
  fill test.t 1 50 $DIM
  r=$(unfind test.t); row CR-04 "$bn: 50 inserts after recovery all findable" "$(pf "$(echo $r | cut -d' ' -f2)" 0)" "$r"
  then_works CR-04 $bn
  down
done
for f in $W/*.err; do cp $f $OUT/ 2>/dev/null; done
report_end cr02_04
