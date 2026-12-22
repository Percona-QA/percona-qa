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

# CR-07: kill -9 under concurrent write load (release build).
# 16 writers (80 % INSERT, 15 % UPDATE, 5 % DELETE of their own rows, all
# autocommit) on one table with a vector index; kill -9 at a random moment;
# restart on the same datadir; repeat. Then the same with
# innodb_flush_log_at_trx_commit = 2 and 0.
# After every restart:
#   - flush 1: every INSERT the client saw commit (and did not later delete) is there
#   - all modes: every row written in the iteration, plus 500 older rows, comes
#     back as top-1 for its own vector (a base row must never exist without its node)
#   - CHECK TABLE, and no error / corruption lines in the log
# Iteration 0 is a control: the same load with no kill, so misses caused by
# concurrent inserts alone (PS-11888) are known before any crash.
#
#   nohup ./t_cr07_kill_load.sh > cr07.out 2>&1 &
#
# Optional: B (build, default $REL), ITER1 (50, flush = 1), ITER02 (15 each for
# flush = 2 and 0), WRITERS (16), PER (statements per writer per iteration,
# 3000), BASE_ROWS (20000), DIM (16), W (~/qa_cr07), DBGCHECK (1: at the end,
# the debug build counts nodes on a copy of each datadir that had misses).
# About 2-3 h. Result: ~/cr07.zip
W=${W:-$HOME/qa_cr07}; PORT=${PORT:-3734}
. "$(dirname "$0")/lib.sh"
. $KIT/writers.sh
B=${B:-$REL}; ITER1=${ITER1:-50}; ITER02=${ITER02:-15}; WRITERS=${WRITERS:-16}; PER=${PER:-3000}
BASE_ROWS=${BASE_ROWS:-20000}; DIM=${DIM:-16}; DBGCHECK=${DBGCHECK:-1}
report_head "CR-07: kill -9 under $WRITERS concurrent writers" $B
mkdir -p $W/acks

step "golden datadir: $BASE_ROWS rows of VECTOR($DIM), index built after the load"
G=$W/golden; init_dd $B $G && srv $B $G || exit 1
q "CREATE DATABASE test; CREATE TABLE test.t (id BIGINT UNSIGNED PRIMARY KEY, v VECTOR($DIM) NOT NULL, w INT, VECTOR KEY vk (v) TYPE hnsw (M = 16))"
q "ALTER TABLE test.t DROP INDEX vk" > /dev/null; fill test.t 1 $BASE_ROWS $DIM
q "ALTER TABLE test.t ADD VECTOR KEY vk (v) TYPE hnsw (M = 16)"
plan_ok test.t $DIM || echo "WARNING: EXPLAIN shows no vector_ann for the probe query"
down

run_writers() {   # run_writers <iteration> <kill after s, or 0 = let them finish>: start the writers
  local it=$1 w
  rm -f $W/acks/*; WPIDS=""
  for w in $(seq 1 $WRITERS); do
    gen_stream $w $(( it * 10000000 + w * 100000 + 1000000000 )) $PER $DIM dml > $W/acks/s$w.sql
  done
  for w in $(seq 1 $WRITERS); do
    $CLI/bin/mysql -uroot -S $D.sock -N -B < $W/acks/s$w.sql > $W/acks/a$w.txt 2> $W/acks/e$w.txt & WPIDS="$WPIDS $!"
  done
}
check_iter() {    # check_iter <mode> <iteration> <flush>: the checks after a restart
  local mode=$1 it=$2 fl=$3 lo hi lost=0 r chk miss first
  lo=$(( it * 10000000 + 1000000000 )); hi=$(( lo + 10000000 - 1 ))
  cat $W/acks/a*.txt > $W/acks/all.txt 2>/dev/null
  acked=$(grep -c '^I' $W/acks/all.txt)
  if [ $fl = 1 ]; then
    awk '$1 == "I" { i[$2] = 1 } $1 == "D" { delete i[$2] } END { for (k in i) print k }' $W/acks/all.txt | sort -n > $W/acks/expect.txt
    q "SELECT id FROM test.t WHERE id BETWEEN $lo AND $hi ORDER BY id" > $W/acks/have.txt
    lost=$(comm -23 <(sort $W/acks/expect.txt) <(sort $W/acks/have.txt) | wc -l)
  fi
  r=$(unfind test.t "id BETWEEN $lo AND $hi OR id IN (SELECT id FROM (SELECT id FROM test.t WHERE id <= $BASE_ROWS ORDER BY RAND() LIMIT 500) s)")
  chk=$(echo $r | cut -d' ' -f1); miss=$(echo $r | cut -d' ' -f2); first=$(echo $r | cut -d' ' -f3-)
  c=$(q "CHECK TABLE test.t" | grep -q 'status.OK' && echo ok || echo BAD)
  e=$(errs_since $D $E0 | wc -l)
  printf '%s|%s|%s|%s|%s|%s|%s|%s|%s\n' "$mode" "$it" "$KILLMS" "$acked" "$lost" "$chk" "$miss" "$c" "$e" >> $W/iters.txt
  echo "  $mode it $it: killed at ${KILLMS} ms, acked inserts $acked, lost acked $lost, checked $chk, unfindable $miss ($first), CHECK $c, error lines $e"
  [ "$miss" != 0 ] && echo "$mode $it $first" >> $W/missed_ids.txt
  [ "$lost" = 0 ] && [ "$miss" = 0 ] && [ "$c" = ok ] && [ "$e" = 0 ]
}

: > $W/iters.txt
for mode in "1:$ITER1" "2:$ITER02" "0:$ITER02"; do
  fl=${mode%%:*}; n=${mode##*:}; [ "$n" -gt 0 ] || continue
  M=flush$fl; DD=$W/$M; rm -rf $DD; cp -a $G $DD
  step "$M: control (no kill) to time the load"
  srv $B $DD --innodb-flush-log-at-trx-commit=$fl || exit 1
  E0=$(errlines $DD); t0=$(date +%s%N); KILLMS=none
  run_writers 0 0; wait $WPIDS
  CAL=$(( ($(date +%s%N) - t0) / 1000000 ))
  echo "  the load takes $CAL ms with no kill"
  check_iter $M 0 $fl; ctrl_miss=$(tail -1 $W/iters.txt | cut -d'|' -f7)
  row CR-07 "$M: control without a kill (PS-11888 baseline)" "$(pf $ctrl_miss 0)" "load ${CAL} ms; unfindable rows: $ctrl_miss"
  down
  bad=0; nostart=0
  for it in $(seq 1 $n); do
    srv $B $DD --innodb-flush-log-at-trx-commit=$fl || { nostart=$((nostart + 1)); cp -a $DD $W/keep_${M}_$it; echo "  server does not restart"; break; }
    E0=$(errlines $DD)
    KILLMS=$(( (RANDOM * 32768 + RANDOM) % (CAL * 9 / 10 + 1) + CAL / 20 ))
    run_writers $it 1
    sleep $(awk "BEGIN { print $KILLMS / 1000 }"); kill9 $DD; wait $WPIDS 2>/dev/null
    E0=$(errlines $DD)
    srv $B $DD --innodb-flush-log-at-trx-commit=$fl || { nostart=$((nostart + 1)); cp -a $DD $W/keep_${M}_$it; cp $DD.err $OUT/${M}_nostart_$it.err; echo "  server does not restart after the kill"; break; }
    check_iter $M $it $fl || { bad=$((bad + 1)); [ -d $W/keep_$M ] || { down; cp -a $DD $W/keep_$M; echo $it > $W/keep_$M.it; srv $B $DD --innodb-flush-log-at-trx-commit=$fl; }; }
    down
  done
  lost=$(awk -F'|' -v m=$M '$1 == m && $2 > 0 { s += $5 } END { print s + 0 }' $W/iters.txt)
  miss=$(awk -F'|' -v m=$M '$1 == m && $2 > 0 { s += $7 } END { print s + 0 }' $W/iters.txt)
  [ $fl = 1 ] && row CR-07 "$M: every acknowledged commit survives ($n kills)" "$(pf $lost 0)" "lost: $lost"
  row CR-07 "$M: every base row findable through its node ($n kills)" "$(pf $miss 0)" "unfindable in total: $miss (control: $ctrl_miss); iterations with any problem: $bad"
  row CR-07 "$M: server restarts after every kill" "$(pf $nostart 0)" ""
  row CR-07 "$M: CHECK TABLE and error log clean" "$(awk -F'|' -v m=$M '$1 == m && ($8 != "ok" || $9 != 0) { b++ } END { print (b ? "FAIL" : "PASS") }' $W/iters.txt)" "$(awk -F'|' -v m=$M '$1 == m && ($8 != "ok" || $9 != 0) { printf "it %s: CHECK %s, error lines %s; ", $2, $8, $9 }' $W/iters.txt)"
  cp $DD.err $OUT/$M.err
done

if [ "$DBGCHECK" = 1 ] && [ -s $W/missed_ids.txt ] && [ -x $DBG/bin/mysqld ]; then
  step "debug build: do the unfindable rows have an aux node? (unreachable node = PS-11828/11888; no node = a CR-07 bug)"
  for k in $W/keep_flush*; do
    [ -d $k ] && [ -f $k.it ] || continue
    DDD=$W/dbgcopy; rm -rf $DDD; cp -a $k $DDD
    srv $DBG $DDD || { echo "debug build does not start on $k"; continue; }
    interp vec_aux_dump test/t > $W/dump.txt
    for id in $(awk -v m=$(basename $k | sed 's/keep_//') -v it=$(cat $k.it) '$1 == m && $2 == it { for (i = 3; i <= NF; i++) print $i }' $W/missed_ids.txt | head -20); do
      grep -q " base_pk=$id " $W/dump.txt && echo "node" || echo "NO NODE"
    done | sort | uniq -c > $OUT/$(basename $k)_nodes.txt
    row CR-07 "$(basename $k): unfindable rows that still have a node (debug)" INFO "$(tr '\n' ' ' < $OUT/$(basename $k)_nodes.txt); $(interp vec_aux_verify test/t | tr '\n' ' ' | cut -c1-120)"
    down
  done
fi
{ echo '| Mode | Iteration | Killed at (ms) | Acked inserts | Lost acked | Checked | Unfindable | CHECK | Error lines |'; echo '|---|---|---|---|---|---|---|---|---|'
  sed 's/^/| /; s/|/ | /g; s/$/ |/' $W/iters.txt; } > $OUT/iterations.md
cp $W/missed_ids.txt $OUT/ 2>/dev/null
report_end cr07
