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

# NE-12: the label counter near 2^64-1.
# Expected: a clear error once the labels run out; a label never wraps to 0
# (0 is reserved: aux record 0 holds the entry point).
#
# There is no hook to set the counter, so gdb sets it: on the debug build the
# first Vec_label_counter::assign() call has its table's in-memory counter
# (dict_table_t::vec_aux_autoinc_next_id) raised to 2^64 - 6. Two inserts then
# take labels 2^64-5 and 2^64-4, and assign() persists the counter (redo +
# DD buffer). After a clean shutdown the datadir carries a counter 4 labels
# from the end, and both builds continue from it with no gdb at all:
#   release: inserts one by one past 2^64-1, recording each outcome
#   debug:   the same (a debug assertion at the wrap is likely: ut_ad(id != 0))
#
#   nohup ./t_ne12_label_limit.sh > ne12.out 2>&1 &
#
# Needs gdb for the setup step only. Optional: W (~/qa_ne12). About 10 minutes.
# Result: ~/ne12.zip
W=${W:-$HOME/qa_ne12}; PORT=${PORT:-3733}
. "$(dirname "$0")/lib.sh"
command -v gdb > /dev/null || { echo "gdb is needed"; exit 1; }
SET_TO=0xFFFFFFFFFFFFFFFA            # 2^64 - 6: the next label handed out is 2^64 - 5
report_head "NE-12: label counter near 2^64-1" $REL $DBG
DD=$W/setup

step "setup (debug build): 10 rows, then gdb raises the counter"
init_dd $DBG $DD && srv $DBG $DD || exit 1
q "CREATE DATABASE test; CREATE TABLE test.t (id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL, VECTOR KEY vk (v) TYPE hnsw (M = 4))"
fill test.t 1 10 4
row NE-12 "counter before (vec_next_id)" INFO "$(interp vec_next_id test/t)"
down
rm -f $DD.sock $DD.sock.lock
cat > $W/setlabel.gdb <<GDB
set pagination off
set confirm off
set breakpoint pending off
handle SIGUSR1 SIGUSR2 SIGPIPE SIGALRM SIGHUP SIGTERM nostop noprint pass
break Vec_label_counter::assign
commands 1
silent
print table->vec_aux_autoinc_next_id
set var *(unsigned long *) &table->vec_aux_autoinc_next_id = $SET_TO
print table->vec_aux_autoinc_next_id
disable 1
continue
end
run
GDB
gdb -q -batch -nx -x $W/setlabel.gdb --args $(mysqld_args $DBG $DD) < /dev/null > $OUT/gdb_setup.txt 2>&1 &
GDBPID=$!; D=$DD
waitup $DD $GDBPID || { echo "server under gdb did not start (see $OUT/gdb_setup.txt)"; exit 1; }
grep -q '^Breakpoint 1 at' $OUT/gdb_setup.txt || { row NE-12 "breakpoint on Vec_label_counter::assign" FAIL "no symbol"; down; report_end ne12; exit 1; }
for id in 11 12; do q "INSERT INTO test.t VALUES ($id, STRING_TO_VECTOR('$(rvec 4)'))"; done
row NE-12 "gdb raised the counter to 2^64 - 6" "$(grep -q '_M_i = 18446744073709551610\|{ *18446744073709551610 *}\|= 18446744073709551610' $OUT/gdb_setup.txt && echo PASS || echo FAIL)" "$(grep '^\$' $OUT/gdb_setup.txt | tr '\n' ' ')"
row NE-12 "counter after two inserts (vec_next_id)" INFO "$(interp vec_next_id test/t)"
row NE-12 "labels of rows 11 and 12 (aux dump)" INFO "$(interp vec_aux_dump test/t | grep -E 'base_pk=1[12] ' | cut -d' ' -f1-3 | tr '\n' ' ')"
down; wait $GDBPID 2>/dev/null

for B in $REL $DBG; do
  bn=$(bname $B); DDB=$W/$bn
  step "$bn: insert past 2^64 - 1"
  rm -rf $DDB; cp -a $DD $DDB
  srv $B $DDB || { row NE-12 "$bn: starts on the datadir with the raised counter" FAIL "see $DDB.err"; continue; }
  e0=$(errlines $DDB)
  is_debug && row NE-12 "$bn: counter after the restart (vec_next_id)" INFO "$(interp vec_next_id test/t)"
  ok=0; first_err=""; crashed=""
  for id in $(seq 13 20); do
    r=$(q "INSERT INTO test.t VALUES ($id, STRING_TO_VECTOR('$(rvec 4)'))")
    if [ -z "$r" ]; then ok=$((ok + 1)); echo "  insert $id: OK"
    else echo "  insert $id: $r"; [ -z "$first_err" ] && first_err="row $id: $r"; fi
    alive $DDB || { crashed="server died at insert $id"; break; }
  done
  row NE-12 "$bn: inserts that succeeded after the counter (3 labels left)" "$(pf $ok 3)" "$ok of 8"
  row NE-12 "$bn: a clear error once the labels run out" "$( [ -n "$first_err" ] && [ -z "$crashed" ] && echo REVIEW || echo FAIL)" "${crashed:+$crashed; }${first_err:-no error at all: the counter wrapped}"
  tail -n +$((e0 + 1)) $DDB.err | grep -E 'ERROR|label|Assertion|wrap' | head -5 > $OUT/ne12_${bn}_errlog.txt
  if [ -n "$crashed" ]; then
    row NE-12 "$bn: error log at the crash" FAIL "$(head -2 $OUT/ne12_${bn}_errlog.txt | cut -c1-180 | tr '\n' ' ')"
    srv $B $DDB || { row NE-12 "$bn: restart after the crash" FAIL "see $DDB.err"; continue; }
  fi
  r=$(unfind test.t); row NE-12 "$bn: rows that were inserted are all findable" "$(pf "$(echo $r | cut -d' ' -f2)" 0)" "rows $(q "SELECT COUNT(*) FROM test.t"); checked/missed: $r"
  row NE-12 "$bn: no row carries label 0 (no wrap)" "$(is_debug && (interp vec_aux_dump test/t | grep -q '^id=0 level=[0-9]* base_pk=[0-9]* nb=[0-9]' && echo FAIL || echo PASS) || echo INFO)" "$(is_debug && interp vec_aux_dump test/t | grep -E '^id=(0|184467440737095516[01][0-9]) ' | cut -d' ' -f1-3 | tr '\n' ' ' || echo 'release: aux not visible; see the inserts above')"
  row NE-12 "$bn: CHECK TABLE" "$(q "CHECK TABLE test.t" | grep -q 'status.OK' && echo PASS || echo FAIL)" "$(q "CHECK TABLE test.t" | tail -1)"
  down; srv $B $DDB
  r=$(q "INSERT INTO test.t VALUES (99, STRING_TO_VECTOR('$(rvec 4)'))")
  row NE-12 "$bn: after a restart, an insert still gets the same clear error" "$( [ -n "$r" ] && echo REVIEW || echo FAIL)" "${r:-succeeded: a label was reissued or wrapped}"
  down; cp $DDB.err $OUT/ne12_$bn.err
done
report_end ne12
