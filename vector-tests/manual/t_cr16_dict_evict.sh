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

# CR-16: dictionary cache eviction with RSS (release build).
# NT vector tables (default 1000 x 2000 rows of VECTOR(64), M = 16; ~1.3 MB
# of graph each by the spec formula, ~1.2 GB for all).
#   Run A: table_definition_cache = table_open_cache = 400 (the minimum).
#          Three passes over every table: load its graph with an ANN query
#          for row 1's own vector (answer must be 1); RSS every 100 tables.
#          Then FLUSH TABLES, 2 minutes idle, RSS again.
#   Run B: control, table_definition_cache = 2000: one pass, nothing evicted.
# Expected: every answer correct; RSS in run A stops growing after the first
# pass (no leak per reload) and stays well below run B (graphs are freed
# with the evicted table).
# Note: glibc may keep freed memory in its arenas, so RSS can stay above the
# baseline even when the graphs are freed; compare A with B rather than with
# the baseline.
#
#   nohup ./t_cr16_dict_evict.sh > cr16.out 2>&1 &
#
# Optional: B ($REL), NT (1000), ROWS_T (2000), DIM (64), W (~/qa_cr16).
# About 1 h. Result: ~/cr16.zip
W=${W:-$HOME/qa_cr16}; PORT=${PORT:-3738}
. "$(dirname "$0")/lib.sh"
B=${B:-$REL}; NT=${NT:-1000}; ROWS_T=${ROWS_T:-2000}; DIM=${DIM:-64}; BP=${BP:-2G}
report_head "CR-16: $NT vector tables, table_definition_cache 400 vs 2000" $B
DD=$W/dd; init_dd $B $DD && srv $B $DD || exit 1
step "creating $NT tables"
q "CREATE DATABASE ev"
for i in $(seq 1 $NT); do
  q "CREATE TABLE ev.t$i (id BIGINT UNSIGNED PRIMARY KEY, v VECTOR($DIM) NOT NULL); $(fill_sql ev.t$i 1 $ROWS_T $DIM);
     ALTER TABLE ev.t$i ADD VECTOR KEY vk (v) TYPE hnsw (M = 16)" | grep -i error && { echo "table $i failed"; exit 1; }
  [ $((i % 100)) = 0 ] && echo "  $i tables"
done
down

pass() {      # pass <label>: one ANN query per table, RSS every 100 tables; prints wrong answers
  local lab=$1 i j wrong=0
  for i in $(seq 1 100 $NT); do
    for j in $(seq $i $((i + 99))); do [ $j -le $NT ] && echo "SELECT v INTO @q FROM ev.t$j WHERE id = 1; SELECT $j, id FROM ev.t$j FORCE INDEX (vk) ORDER BY DISTANCE(v, @q, 'EUCLIDEAN') LIMIT 1;"; done \
      | $CLI/bin/mysql -uroot -S $D.sock -N -B --force > $W/p.out 2>&1
    wrong=$((wrong + $(awk 'NF == 2 && $2 != 1' $W/p.out | wc -l) + $(grep -c ERROR $W/p.out)))
    echo "$lab $((i + 99)) $(rss_kb)" >> $OUT/rss.txt
  done
  echo $wrong
}
: > $OUT/rss.txt
step "run A: table_definition_cache = 400"
srv $B $DD --table-definition-cache=400 --table-open-cache=400 || exit 1
E0=$(errlines $DD); a0=$(rss_kb); echo "A base 0 $a0" >> $OUT/rss.txt
w1=$(pass A1); a1=$(rss_kb); w2=$(pass A2); a2=$(rss_kb); w3=$(pass A3); a3=$(rss_kb)
q "FLUSH TABLES"; sleep 120; a4=$(rss_kb); echo "A idle - $a4" >> $OUT/rss.txt
cached=$(q "SELECT COUNT(*) FROM information_schema.innodb_cached_indexes" 2>/dev/null)
e=$(errs_since $DD $E0 | wc -l)
down
step "run B: table_definition_cache = 2000 (control)"
srv $B $DD --table-definition-cache=2000 --table-open-cache=2000 || exit 1
b0=$(rss_kb); echo "B base 0 $b0" >> $OUT/rss.txt
wb=$(pass B1); b1=$(rss_kb)
down

mb() { echo $(( ($1 - $2) / 1024 )); }
row CR-16 "every ANN answer correct after eviction and reload (3 passes)" "$(pf $((w1 + w2 + w3)) 0)" "wrong or failed: $w1 / $w2 / $w3 of $NT each"
row CR-16 "control pass correct" "$(pf $wb 0)" "wrong or failed: $wb"
row CR-16 "RSS growth per pass, run A (MB over the baseline)" INFO "pass 1: $(mb $a1 $a0), pass 2: $(mb $a2 $a0), pass 3: $(mb $a3 $a0), after FLUSH TABLES + 2 min: $(mb $a4 $a0)"
row CR-16 "no growth from pass 1 to pass 3 (no leak per reload)" "$(awk "BEGIN { print ($a3 - $a1 <= 0.1 * ($a1 - $a0) + 51200) ? \"PASS\" : \"FAIL\" }")" "+$(mb $a3 $a1) MB"
row CR-16 "graphs are freed with evicted tables: run A well below run B" "$(awk "BEGIN { print ($a1 - $a0 < 0.6 * ($b1 - $b0)) ? \"PASS\" : \"REVIEW\" }")" "A: +$(mb $a1 $a0) MB, B (no eviction): +$(mb $b1 $b0) MB; spec estimate for all graphs: $(awk "BEGIN { printf \"%.0f\", $NT * $ROWS_T * (4 * $DIM + 384) / 1048576 }") MB"
row CR-16 "no error lines in the log (run A)" "$(pf $e 0)" ""
cp $DD.err $OUT/
report_end cr16
