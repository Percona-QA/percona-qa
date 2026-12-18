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

# CC-02 (F9), aux half: a graph write meets a lock held by another writer's
# aux sub-transaction, with innodb_lock_wait_timeout = 1.
# Expected: ER_LOCK_WAIT_TIMEOUT (1205); the base row is rolled back; the graph
# is unchanged and not corrupt; a retry succeeds.
#
# How the lock is held without a DBUG hook: mysqld runs under gdb
# (gdb_hold.py). Writer A's INSERT stops right after vec_aux_update_row()
# returns, holding the X lock on one neighbour's aux row (its sub-transaction
# commits only afterwards). gdb then keeps A asleep for HOLD_SECS while the
# rest of the server runs. Writer B inserts next to the same rows, so B has to
# rewrite that neighbour's row and waits on A's lock.
#   Round 1: B sets SESSION innodb_lock_wait_timeout = 1.
#   Round 2: (only if round 1 did not time out) GLOBAL innodb_lock_wait_timeout = 1,
#            in case the aux sub-transaction does not use the session value.
#   Round 3: B inside BEGIN ... COMMIT with an earlier insert into another
#            table: only the failing statement is rolled back.
#
#   nohup ./t_cc02_aux_lockwait.sh > cc02.out 2>&1 &
#
# Needs gdb. Optional: B (build, default the debug build $DBG; the release build
# works if gdb can see its symbols), HOLD_SECS (30), W (~/qa_cc02).
# About 10 minutes. Result: ~/cc02.zip
W=${W:-$HOME/qa_cc02}; PORT=${PORT:-3732}
. "$(dirname "$0")/lib.sh"
command -v gdb > /dev/null || { echo "gdb is needed"; exit 1; }
B=${B:-$DBG}; bn=$(bname $B); HOLD_SECS=${HOLD_SECS:-30}
DD=$W/dd

holdrun() {   # holdrun <round>: start mysqld under gdb with the hold armed
  rm -f $DD.sock $DD.sock.lock $W/held $W/released
  HOLD_FN=vec_aux_update_row HOLD_COND='id != 0' HOLD_SECS=$HOLD_SECS HOLD_MARK=$W/held HOLD_DONE=$W/released \
    gdb -q -batch -nx -x $KIT/gdb_hold.py --args $(mysqld_args $B $DD --innodb-buffer-pool-size=512M) < /dev/null > $OUT/gdb_round$1.txt 2>&1 &
  GDBPID=$!; D=$DD
  waitup $DD $GDBPID || { echo "server under gdb did not start (see $OUT/gdb_round$1.txt)"; exit 1; }
}
waitfile() { local i; for i in $(seq 1 $2); do [ -f $1 ] && return 0; sleep 1; done; return 1; }
state() {     # state <round>: checks after the round
  local r
  r=$(unfind test.t); row CC-02 "round $1: every committed row findable" "$(pf "$(echo $r | cut -d' ' -f2)" 0)" "checked/missed/first: $r"
  row CC-02 "round $1: CHECK TABLE" "$(q "CHECK TABLE test.t" | grep -q 'status.OK' && echo PASS || echo FAIL)" ""
  if is_debug; then
    r=$(interp vec_runtime_info test/t); row CC-02 "round $1: runtime not marked corrupted (debug)" "$(echo "$r" | grep -q 'corrupted=0' && echo PASS || echo FAIL)" "$r"
    row CC-02 "round $1: aux verify (debug)" INFO "$(interp vec_aux_verify test/t | tr '\n' ' ' | cut -c1-160)"
  fi
}

report_head "CC-02: aux lock-wait timeout (gdb hold)" $B
init_dd $B $DD && srv $B $DD || exit 1
q "CREATE DATABASE test; CREATE TABLE test.other (id INT PRIMARY KEY);
   CREATE TABLE test.t (id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL, VECTOR KEY vk (v) TYPE hnsw (M = 4));
   INSERT INTO test.t VALUES (1, STRING_TO_VECTOR('[0,0,0,0]')), (2, STRING_TO_VECTOR('[1,0,0,0]')), (3, STRING_TO_VECTOR('[0,1,0,0]'))"
down

for round in 1 2 3; do
  if [ $round = 2 ] && [ "${R1_TIMEOUT:-0}" = 1 ]; then echo "round 1 timed out: round 2 not needed"; continue; fi
  step "round $round"
  e0=$(errlines $DD)
  holdrun $round
  a=$((round * 100)); b=$((a + 1))
  # Writer A: blocks for HOLD_SECS inside its neighbour update, then finishes.
  ( q "INSERT INTO test.t VALUES ($a, STRING_TO_VECTOR('[0.5,0.5,0,0]'))" > $OUT/a_round$round.txt ) & apid=$!
  if ! waitfile $W/held 120; then row CC-02 "round $round: A held inside vec_aux_update_row" FAIL "hold never started (see gdb_round$round.txt)"; wait $apid; down; continue; fi
  row CC-02 "round $round: A held inside vec_aux_update_row" PASS "$(grep -o 'HOLD:.*' $OUT/gdb_round$round.txt | head -1)"
  case $round in
    1) pre="SET SESSION innodb_lock_wait_timeout = 1;" ; post="" ;;
    2) q "SET GLOBAL innodb_lock_wait_timeout = 1" > /dev/null; pre="" ; post="" ;;
    3) pre="SET SESSION innodb_lock_wait_timeout = 1; BEGIN; INSERT INTO test.other VALUES ($b);"; post="COMMIT;" ;;
  esac
  q "SELECT COUNT(*) FROM performance_schema.data_lock_waits" > /dev/null
  t0=$(date +%s%N)
  ( $CLI/bin/mysql -uroot -S $DD.sock -N -B --force -e "$pre INSERT INTO test.t VALUES ($b, STRING_TO_VECTOR('[0.6,0.5,0,0]')); $post" > $OUT/b_round$round.txt 2>&1 ) & bpid=$!
  sleep 3; q "SELECT * FROM performance_schema.data_lock_waits\G" > $OUT/lock_waits_round$round.txt
  wait $bpid; ms=$(( ($(date +%s%N) - t0) / 1000000 ))
  bout=$(tr '\n' ' ' < $OUT/b_round$round.txt | cut -c1-200)
  waited=$(grep -c 'REQUESTING_ENGINE_TRANSACTION_ID\|ENGINE' $OUT/lock_waits_round$round.txt)
  if grep -q 1205 $OUT/b_round$round.txt; then
    row CC-02 "round $round: B fails with ER_LOCK_WAIT_TIMEOUT (1205)" PASS "after $ms ms: $bout"
    [ $round = 1 ] && R1_TIMEOUT=1
  else
    row CC-02 "round $round: B fails with ER_LOCK_WAIT_TIMEOUT (1205)" FAIL "after $ms ms (A held $HOLD_SECS s): ${bout:-no error}; lock wait seen in performance_schema: $([ $waited -gt 0 ] && echo yes || echo no)"
  fi
  waitfile $W/released $((HOLD_SECS + 60)); wait $apid
  row CC-02 "round $round: A completes once released" "$(grep -q ERROR $OUT/a_round$round.txt && echo FAIL || echo PASS)" "$(head -c 120 $OUT/a_round$round.txt)"
  [ $round = 2 ] && q "SET GLOBAL innodb_lock_wait_timeout = DEFAULT" > /dev/null
  if grep -q 1205 $OUT/b_round$round.txt; then
    row CC-02 "round $round: B's row was rolled back" "$(pf "$(q "SELECT COUNT(*) FROM test.t WHERE id = $b")" 0)" ""
    [ $round = 3 ] && row CC-02 "round 3: the earlier statement in B's transaction committed" "$(pf "$(q "SELECT COUNT(*) FROM test.other WHERE id = $b")" 1)" "only the failing statement is rolled back (innodb_rollback_on_timeout = OFF)"
  fi
  state $round
  r=$(q "INSERT INTO test.t VALUES ($((b + 10)), STRING_TO_VECTOR('[0.6,0.5,0,0]'))")
  row CC-02 "round $round: the retry succeeds" "$( [ -z "$r" ] && echo PASS || echo FAIL)" "$r"
  r=$(errs_since $DD $e0 | wc -l)
  row CC-02 "round $round: no error / corruption lines" "$(pf $r 0)" "$(errs_since $DD $e0 | head -2 | cut -c1-150 | tr '\n' ' ')"
  down; wait $GDBPID 2>/dev/null
done
step "after a restart"
srv $B $DD; state restart
r=$(unfind test.t); down
cp $DD.err $OUT/
report_end cc02
