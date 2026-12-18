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

# CC-12: long mixed stress / soak with kill -9 (release build).
# 16 workers run INSERT / UPDATE / DELETE / ANN / rolled-back transactions
# (5 inserts each) for DURATION; a DDL thread runs OPTIMIZE, FORCE, DROP INDEX /
# ADD VECTOR KEY and ANALYZE on a second table every DDL_EVERY; the server is
# killed with kill -9 every KILL_EVERY (+-5 min) and restarted.
# After every restart (workers paused): recovery time, CHECK TABLE, 3000
# random rows findable through their node, error log, and the orphan measure:
# base rows vs aux rows (InnoDB statistics) and file sizes, plus RSS.
# At the end the debug build counts nodes vs rows on a copy (invariant 1).
# TSAN is out of scope here (needs a TSAN build).
#
#   nohup ./t_cc12_soak.sh > cc12.out 2>&1 &
#   touch ~/qa_cc12/stop        # ends the soak early (the report is still written)
#
# Optional: B ($REL), DURATION (86400 s), KILL_EVERY (1800 s), DDL_EVERY (600 s),
# WORKERS (16; a quarter of them write the DDL table), DIM (16), W (~/qa_cc12).
# Result: ~/cc12.zip
W=${W:-$HOME/qa_cc12}; PORT=${PORT:-3735}
. "$(dirname "$0")/lib.sh"
. $KIT/writers.sh
B=${B:-$REL}; DURATION=${DURATION:-86400}; KILL_EVERY=${KILL_EVERY:-1800}; DDL_EVERY=${DDL_EVERY:-600}
WORKERS=${WORKERS:-16}; DIM=${DIM:-16}
report_head "CC-12: ${DURATION} s soak, kill -9 every ${KILL_EVERY} s" $B
DD=$W/dd; mkdir -p $W/acks
init_dd $B $DD && srv $B $DD || exit 1
q "CREATE DATABASE test;
   CREATE TABLE test.t  (id BIGINT UNSIGNED PRIMARY KEY, v VECTOR($DIM) NOT NULL, w INT);
   CREATE TABLE test.t2 (id BIGINT UNSIGNED PRIMARY KEY, v VECTOR($DIM) NOT NULL, w INT)"
fill test.t 1 20000 $DIM; fill test.t2 1 5000 $DIM
q "ALTER TABLE test.t ADD VECTOR KEY vk (v) TYPE hnsw (M = 16); ALTER TABLE test.t2 ADD VECTOR KEY vk (v) TYPE hnsw (M = 16)"

up()     { $CLI/bin/mysqladmin -uroot -S $DD.sock ping > /dev/null 2>&1; }
paused() { [ -f $W/pause ]; }
worker() {    # worker <n>: chunks of 2000 statements until stop
  local w=$1 c=0 tbl=test.t
  [ $((w % 4)) = 0 ] && tbl=test.t2
  while [ ! -f $W/stop ]; do
    while paused || ! up; do [ -f $W/stop ] && return; sleep 1; done
    c=$((c + 1))
    gen_stream $w $(( 1000000000000 + w * 10000000000 + c * 100000 )) 2000 $DIM soak $tbl > $W/acks/s$w.sql
    $CLI/bin/mysql -uroot -S $DD.sock -N -B < $W/acks/s$w.sql >> $W/acks/a$w.txt 2>> $W/acks/e$w.txt
  done
}
ddl() {
  local stmts=("OPTIMIZE TABLE test.t2" "ALTER TABLE test.t2 FORCE" "ALTER TABLE test.t2 DROP INDEX vk"
               "ALTER TABLE test.t2 ADD VECTOR KEY vk (v) TYPE hnsw (M = 16)" "ANALYZE TABLE test.t") s
  while [ ! -f $W/stop ]; do
    sleep $DDL_EVERY; paused || ! up && continue
    if [ "$(q "SELECT COUNT(*) FROM information_schema.statistics WHERE table_schema = 'test' AND table_name = 't2' AND index_name = 'vk'")" = 0 ]; then
      s=${stmts[3]}; else s=${stmts[$(( RANDOM % 5 ))]}; [ "$s" = "${stmts[3]}" ] && s=${stmts[2]}; fi
    echo "$(date '+%F %T') $s: $(q "$s" | tr '\n' ' ' | cut -c1-120)" >> $OUT/ddl.log
  done
}
aux_stats() {     # aux_stats <table>: "aux_rows aux_bytes base_bytes"
  q "SELECT IFNULL(MAX(st.NUM_ROWS), -1), IFNULL(MAX(sp.FILE_SIZE), -1),
            (SELECT FILE_SIZE FROM information_schema.innodb_tablespaces WHERE NAME = 'test/$1')
       FROM information_schema.innodb_tables p
       JOIN information_schema.innodb_tables a ON a.NAME LIKE CONCAT('test/percona\_vec\_hnsw\_', LPAD(LOWER(HEX(p.TABLE_ID)), 16, '0'), '\_%')
       LEFT JOIN information_schema.innodb_tablestats st ON st.TABLE_ID = a.TABLE_ID
       LEFT JOIN information_schema.innodb_tablespaces sp ON sp.SPACE = a.SPACE
      WHERE p.NAME = 'test/$1'"
}
cycle_check() {   # cycle_check <cycle> <recovery s>
  local c=$1 rec=$2 r1 r2 ck e br1 br2
  r1=$(unfind test.t "id IN (SELECT id FROM (SELECT id FROM test.t ORDER BY RAND() LIMIT 3000) s)")
  r2="0 0 (t2 has no vector index right now)"
  [ "$(q "SELECT COUNT(*) FROM information_schema.statistics WHERE table_schema = 'test' AND table_name = 't2' AND index_name = 'vk'")" != 0 ] \
    && r2=$(unfind test.t2 "id IN (SELECT id FROM (SELECT id FROM test.t2 ORDER BY RAND() LIMIT 1000) s)")
  ck=$(q "CHECK TABLE test.t, test.t2" | grep -vc 'status.OK')
  e=$(errs_since $DD $E0 | wc -l); errs_since $DD $E0 >> $OUT/error_lines.txt
  br1=$(q "SELECT COUNT(*) FROM test.t"); br2=$(q "SELECT COUNT(*) FROM test.t2")
  printf '%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s\n' "$c" "$(date '+%F %T')" "$rec" "$(echo $r1 | cut -d' ' -f1-2)" "$(echo $r2 | cut -d' ' -f1-2)" \
    "$ck" "$e" "$br1 / $(aux_stats t)" "$br2 / $(aux_stats t2)" "$(rss_kb $DD)" "$(cat $W/acks/a*.txt 2>/dev/null | awk '{ n[$1]++ } END { printf "I%d U%d D%d A%d R%d", n["I"], n["U"], n["D"], n["A"], n["R"] }')" >> $W/cycles.txt
  tail -1 $W/cycles.txt
}

rm -f $W/stop $W/pause; : > $W/cycles.txt; : > $OUT/ddl.log
E0=$(errlines $DD); cycle_check 0 0
for w in $(seq 1 $WORKERS); do worker $w & done
ddl & DDLPID=$!
T_END=$(( $(date +%s) + DURATION )); c=0; nostart=0
while [ $(date +%s) -lt $T_END ] && [ ! -f $W/stop ]; do
  nap=$(( KILL_EVERY - 300 + RANDOM % 601 )); left=$(( T_END - $(date +%s) )); [ $nap -gt $left ] && nap=$left
  for i in $(seq 1 $nap); do [ -f $W/stop ] && break; sleep 1; done
  [ -f $W/stop ] && break
  c=$((c + 1)); step "cycle $c: kill -9"
  touch $W/pause; kill9 $DD; sleep 2
  t0=$(date +%s); E0=$(errlines $DD)
  srv $B $DD || { nostart=$((nostart + 1)); echo "server does not restart; keeping the datadir"; cp -a $DD $W/keep_nostart; cp $DD.err $OUT/; break; }
  cycle_check $c $(( $(date +%s) - t0 ))
  rm -f $W/pause
done
touch $W/stop; kill $DDLPID 2>/dev/null; sleep 5; wait 2>/dev/null
step "end of the soak"
E0=$(errlines $DD); up || srv $B $DD; cycle_check end -
down

{ echo '| Cycle | Time | Recovery s | t checked/unfindable | t2 checked/unfindable | CHECK not OK | Error lines | t rows / aux rows, aux bytes, base bytes | t2 same | RSS KB | Acked so far |'
  echo '|---|---|---|---|---|---|---|---|---|---|---|'; sed 's/|/ | /g; s/^/| /; s/$/ |/' $W/cycles.txt; } > $OUT/cycles.md
miss=$(awk -F'|' '{ split($4, a, " "); split($5, b, " "); s += a[2] + b[2] } END { print s + 0 }' $W/cycles.txt)
ck=$(awk -F'|' '{ s += $6 } END { print s + 0 }' $W/cycles.txt)
el=$(awk -F'|' '{ s += $7 } END { print s + 0 }' $W/cycles.txt)
row CC-12 "kills survived (server restarts every time)" "$(pf $nostart 0)" "$c kills over $(( DURATION / 3600 )) h"
row CC-12 "rows findable through their node after every restart" "$(pf $miss 0)" "unfindable in samples: $miss (PS-11888 can cause some under concurrent inserts)"
row CC-12 "CHECK TABLE after every restart" "$(pf $ck 0)" ""
row CC-12 "no error / assertion / corruption lines" "$(pf $el 0)" "see error_lines.txt"
row CC-12 "orphan accumulation (aux rows vs base rows, start -> end)" INFO "t: $(sed -n 1p $W/cycles.txt | cut -d'|' -f8) -> $(tail -1 $W/cycles.txt | cut -d'|' -f8)"
row CC-12 "statements acknowledged" INFO "$(tail -1 $W/cycles.txt | cut -d'|' -f11) (R = rolled-back transactions of 5 inserts)"
row CC-12 "DDL statements run" INFO "$(grep -c . $OUT/ddl.log) (errors: $(grep -ci error $OUT/ddl.log))"
if [ -x $DBG/bin/mysqld ]; then
  step "debug build: invariant 1 on a copy"
  rm -rf $W/dbg; cp -a $DD $W/dbg; srv $DBG $W/dbg && {
    for t in t t2; do row CC-12 "debug: aux verify test/$t (nodes >= rows, dup_ids=0)" INFO "rows $(q "SELECT COUNT(*) FROM test.$t"); $(interp vec_aux_verify test/$t | tr '\n' ' ' | cut -c1-140)"; done
    down; }
fi
cp $DD.err $OUT/ 2>/dev/null; cat $W/acks/e*.txt 2>/dev/null | sort | uniq -c | sort -rn | head -20 > $OUT/client_errors.txt
report_end cc12
