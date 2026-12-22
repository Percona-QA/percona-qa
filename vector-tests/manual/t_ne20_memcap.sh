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

# NE-20: memory cap close to a realistic size (release build).
# Table: ROWS x VECTOR(DIM), M = 16 (default 1M x 768). Spec formula for the
# graph: rows x (4 x dims + M x 2 x 8 x 1.5) bytes (about 3.2 GiB here).
# For cap = 90 %, 100 % and 110 % of that estimate:
#   1) ADD VECTOR KEY under the cap: built or refused cleanly
#   2) a cold load under the cap (restart, first ANN query)
#   3) 5 minutes of mixed load at the cap: 4 inserters + 4 ANN clients;
#      the only errors allowed are clean capacity refusals
#   4) CHECK TABLE, 1000 random rows findable, and how far RSS grew past the
#      cap (the graph's lookup map is not charged to the cap)
# The buffer pool is warmed with a full scan first, so the RSS growth that
# is measured belongs to the graph.
#
#   nohup ./t_ne20_memcap.sh > ne20.out 2>&1 &
#
# Optional: B ($REL), ROWS (1000000), DIM (768), PCTS ("90 100 110"),
# LOAD_SECS (300), BP (8G), W (~/qa_ne20). Needs about 3 x the table size in
# free disk (~12 GB at the defaults) and RAM for BP + 2 graphs.
# About 2-4 h. Result: ~/ne20.zip
W=${W:-$HOME/qa_ne20}; PORT=${PORT:-3737}
. "$(dirname "$0")/lib.sh"
B=${B:-$REL}; ROWS=${ROWS:-1000000}; DIM=${DIM:-768}; M=16; PCTS=${PCTS:-90 100 110}
LOAD_SECS=${LOAD_SECS:-300}; BP=${BP:-8G}
EST=$(awk "BEGIN { printf \"%.0f\", $ROWS * (4 * $DIM + $M * 2 * 8 * 1.5) }")
report_head "NE-20: cap at ${PCTS// /\/} % of the spec estimate ($EST bytes) for $ROWS x VECTOR($DIM)" $B
DD=$W/dd; init_dd $B $DD && srv $B $DD --innodb-hnsw-max-memory=0 || exit 1
q "CREATE DATABASE test; CREATE TABLE test.t (id BIGINT UNSIGNED PRIMARY KEY, v VECTOR($DIM) NOT NULL)"
step "fill: $ROWS random rows (no index)"; fill test.t 1 $ROWS $DIM 2000
down; cp -a $DD $W/base           # every cap starts from the same table without an index

warm() { q "SELECT COUNT(*), SUM(LENGTH(v)) FROM test.t" > /dev/null; sleep 5; }
mixed() {     # mixed <secs>: 4 inserters, 4 ANN clients; prints the error tally
  local end=$(( $(date +%s) + $1 )) i
  rm -f $W/mx_*
  for i in 1 2 3 4; do
    ( id=$(( 10000000 + i * 1000000 )); while [ $(date +%s) -lt $end ]; do
        q "INSERT INTO test.t VALUES ($id, STRING_TO_VECTOR('$(rvec $DIM)'))" >> $W/mx_ins_$i; id=$((id + 1)); done ) &
    ( while [ $(date +%s) -lt $end ]; do
        q "SELECT COUNT(*) FROM (SELECT id FROM test.t FORCE INDEX (vk) ORDER BY DISTANCE(v, STRING_TO_VECTOR('$(rvec $DIM)'), 'EUCLIDEAN') LIMIT 10) x" >> $W/mx_ann_$i; done ) &
  done
  wait
  cat $W/mx_ins_* | grep ERROR | sed 's/ at line.*//' | sort | uniq -c | sort -rn > $W/mx_ins_err
  cat $W/mx_ann_* | grep ERROR | sed 's/ at line.*//' | sort | uniq -c | sort -rn > $W/mx_ann_err
  echo "inserts ok $(cat $W/mx_ins_* | grep -vc ERROR) / errors $(cat $W/mx_ins_* | grep -c ERROR); ANN ok $(cat $W/mx_ann_* | grep -c '^10$') / short $(cat $W/mx_ann_* | grep -v ERROR | grep -vc '^10$') / errors $(cat $W/mx_ann_* | grep -c ERROR)"
}

for pct in $PCTS; do
  CAP=$(( EST * pct / 100 )); P="cap $pct %"
  step "$P = $CAP bytes"
  rm -rf $DD; cp -a $W/base $DD
  srv $B $DD --innodb-hnsw-max-memory=$CAP || { row NE-20 "$P: server starts" FAIL ""; continue; }
  E0=$(errlines $DD); warm; r0=$(rss_kb $DD)
  t0=$(date +%s); r=$(q "ALTER TABLE test.t ADD VECTOR KEY vk (v) TYPE hnsw (M = $M)"); secs=$(( $(date +%s) - t0 ))
  r1=$(rss_kb $DD)
  if [ -z "$r" ]; then built=1; row NE-20 "$P: ADD VECTOR KEY" INFO "built in $secs s; RSS +$(( (r1 - r0) / 1024 )) MB = $(awk "BEGIN { printf \"%.0f\", ($r1 - $r0) * 1024 * 100 / $CAP }") % of the cap"
  else built=0; row NE-20 "$P: ADD VECTOR KEY" INFO "refused after $secs s: $r"; fi
  alive $DD || { row NE-20 "$P: server alive after the build" FAIL "see $DD.err"; cp $DD.err $OUT/ne20_$pct.err; continue; }
  if [ $built = 0 ]; then
    row NE-20 "$P: refusal is a clean capacity error, no index left behind" "$(echo "$r" | grep -qiE 'capacity|memory' && [ "$(q "SELECT COUNT(*) FROM information_schema.statistics WHERE table_schema='test' AND index_name='vk'")" = 0 ] && echo PASS || echo FAIL)" ""
    down; continue
  fi
  down; srv $B $DD --innodb-hnsw-max-memory=$CAP; warm; r0=$(rss_kb $DD)
  r=$(qe "SELECT COUNT(*) FROM (SELECT id FROM test.t FORCE INDEX (vk) ORDER BY DISTANCE(v, STRING_TO_VECTOR('$(rvec $DIM)'), 'EUCLIDEAN') LIMIT 10) x" | tr '\n' ' ')
  r1=$(rss_kb $DD)
  row NE-20 "$P: cold load (first ANN query after a restart)" INFO "$r; RSS +$(( (r1 - r0) / 1024 )) MB = $(awk "BEGIN { printf \"%.0f\", ($r1 - $r0) * 1024 * 100 / $CAP }") % of the cap"
  m=$(mixed $LOAD_SECS); r2=$(rss_kb $DD)
  other=$(cat $W/mx_ins_err $W/mx_ann_err | grep -viE 'capacity|memory' | awk '{ s += $1 } END { print s + 0 }')
  row NE-20 "$P: mixed load ${LOAD_SECS}s: only clean capacity refusals" "$(pf $other 0)" "$m; errors: $(cat $W/mx_ins_err $W/mx_ann_err | head -3 | tr '\n' ' ' | cut -c1-200)"
  row NE-20 "$P: RSS growth over the cap after the mixed load" INFO "RSS +$(( (r2 - r0) / 1024 )) MB over the warm baseline; cap $(( CAP / 1048576 )) MB; $(awk "BEGIN { printf \"%.0f\", ($r2 - $r0) * 1024 * 100 / $CAP }") % of the cap"
  row NE-20 "$P: CHECK TABLE" "$(q "CHECK TABLE test.t" | grep -q 'status.OK' && echo PASS || echo FAIL)" ""
  r=$(unfind test.t "id IN (SELECT id FROM (SELECT id FROM test.t ORDER BY RAND() LIMIT 1000) x)" 200)
  row NE-20 "$P: 1000 random rows findable" "$(pf "$(echo $r | cut -d' ' -f2)" 0)" "checked/missed/first: $r"
  e=$(errs_since $DD $E0 | wc -l); row NE-20 "$P: no error / corruption lines" "$(pf $e 0)" "$(errs_since $DD $E0 | head -2 | cut -c1-150 | tr '\n' ' ')"
  down; cp $DD.err $OUT/ne20_$pct.err
done
report_end ne20
