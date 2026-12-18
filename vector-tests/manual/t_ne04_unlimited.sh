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

# NE-04: innodb_hnsw_max_memory = 0 (unlimited), load 1M rows (release build).
# Expected: no refusals. Also records the insert cost per row, which the plan
# only has for the debug build (108 ms/row, VECTOR(16), M = 16):
#   A) 5000 single-row INSERTs (the row-by-row path)
#   B) the rest of the rows through INSERT ... SELECT in batches of 10000
#   C) for comparison: the same rows, index added afterwards (bulk build)
# Then: row count, findability of 3000 random rows, RSS, and after a restart
# the first-query (cold load) time.
#
#   nohup ./t_ne04_unlimited.sh > ne04.out 2>&1 &
#
# Optional: B ($REL), ROWS (1000000), DIM (16), M (16), W (~/qa_ne04).
# About 1-3 h depending on the per-row cost. Result: ~/ne04.zip
W=${W:-$HOME/qa_ne04}; PORT=${PORT:-3736}
. "$(dirname "$0")/lib.sh"
B=${B:-$REL}; ROWS=${ROWS:-1000000}; DIM=${DIM:-16}; M=${M:-16}; BP=${BP:-4G}
report_head "NE-04: innodb_hnsw_max_memory = 0, $ROWS rows of VECTOR($DIM), M = $M" $B
DD=$W/dd; init_dd $B $DD && srv $B $DD --innodb-hnsw-max-memory=0 || exit 1
row NE-04 "innodb_hnsw_max_memory" INFO "$(q "SELECT @@global.innodb_hnsw_max_memory")"
q "CREATE DATABASE test; CREATE TABLE test.s (id BIGINT UNSIGNED PRIMARY KEY, v VECTOR($DIM) NOT NULL);
   CREATE TABLE test.t (id BIGINT UNSIGNED PRIMARY KEY, v VECTOR($DIM) NOT NULL, VECTOR KEY vk (v) TYPE hnsw (M = $M))"
step "staging: $ROWS random rows"; fill test.s 1 $ROWS $DIM
E0=$(errlines $DD); errs=0

step "A) 5000 single-row INSERTs"
NA=5000; [ $NA -gt $ROWS ] && NA=$ROWS
seq 1 $NA | awk '{ printf "INSERT INTO test.t SELECT * FROM test.s WHERE id = %d;\n", $1 }' > $W/a.sql
t0=$(date +%s%N); $CLI/bin/mysql -uroot -S $DD.sock --force < $W/a.sql > $OUT/a.out 2>&1
ms=$(( ($(date +%s%N) - t0) / 1000000 )); errs=$((errs + $(grep -c ERROR $OUT/a.out)))
row NE-04 "A) row-by-row INSERT cost" INFO "$(awk "BEGIN { printf \"%.2f ms/row\", $ms / $NA }") ($NA rows in $ms ms; debug build: 108 ms/row)"

step "B) INSERT ... SELECT in batches of 10000"
: > $OUT/batches.txt; lo=$((NA + 1))
while [ $lo -le $ROWS ]; do
  hi=$((lo + 9999)); [ $hi -gt $ROWS ] && hi=$ROWS
  t0=$(date +%s%N); r=$(q "INSERT INTO test.t SELECT * FROM test.s WHERE id BETWEEN $lo AND $hi")
  ms=$(( ($(date +%s%N) - t0) / 1000000 ))
  [ -n "$r" ] && { errs=$((errs + 1)); echo "rows $lo-$hi: $r" >> $OUT/refusals.txt; }
  echo "$lo $hi $ms $(rss_kb $DD)" >> $OUT/batches.txt
  [ $(( (lo / 10000) % 10 )) = 0 ] && echo "  rows to $hi: last batch $ms ms, RSS $(rss_kb $DD) KB"
  lo=$((hi + 1))
done
first=$(awk 'NR == 1 { print $3 }' $OUT/batches.txt); last=$(awk 'END { print $3 }' $OUT/batches.txt)
tot=$(awk '{ s += $3; n += $2 - $1 + 1 } END { printf "%.2f ms/row over %d rows", s / n, n }' $OUT/batches.txt)
row NE-04 "B) batched INSERT cost" INFO "$tot; first batch $first ms, last $last ms"
row NE-04 "no refusal or error while loading" "$(pf $errs 0)" "$( [ -s $OUT/refusals.txt ] && head -2 $OUT/refusals.txt | tr '\n' ' ')"
n=$(q "SELECT COUNT(*) FROM test.t"); row NE-04 "all rows loaded" "$(pf $n $ROWS)" "$n"
row NE-04 "RSS after the load" INFO "$(rss_kb $DD) KB (spec formula for the graph: $(awk "BEGIN { printf \"%.0f MB\", $ROWS * (4 * $DIM + $M * 2 * 8 * 1.5) / 1048576 }"))"
r=$(unfind test.t "id IN (SELECT id FROM (SELECT id FROM test.t ORDER BY RAND() LIMIT 3000) x)")
row NE-04 "3000 random rows findable through the index" "$(pf "$(echo $r | cut -d' ' -f2)" 0)" "checked/missed/first: $r"

step "C) the same rows, index built afterwards"
q "CREATE TABLE test.tb (id BIGINT UNSIGNED PRIMARY KEY, v VECTOR($DIM) NOT NULL); INSERT INTO test.tb SELECT * FROM test.s"
t0=$(date +%s%N); r=$(q "ALTER TABLE test.tb ADD VECTOR KEY vk (v) TYPE hnsw (M = $M)"); ms=$(( ($(date +%s%N) - t0) / 1000000 ))
row NE-04 "C) ADD VECTOR KEY over the same rows" "$( [ -z "$r" ] && echo PASS || echo FAIL)" "$ms ms ($(awk "BEGIN { printf \"%.3f ms/row\", $ms / $ROWS }")) $r"

step "restart: cold load"
down; srv $B $DD --innodb-hnsw-max-memory=0
r=$(qe "SELECT COUNT(*) FROM (SELECT id FROM test.t FORCE INDEX (vk) ORDER BY DISTANCE(v, STRING_TO_VECTOR('$(rvec $DIM)'), 'EUCLIDEAN') LIMIT 10) x")
row NE-04 "first ANN query after a restart (graph load)" "$(echo "$r" | head -1 | grep -qx 10 && echo PASS || echo FAIL)" "$(echo "$r" | tr '\n' ' ')"
r=$(qe "SELECT COUNT(*) FROM (SELECT id FROM test.t FORCE INDEX (vk) ORDER BY DISTANCE(v, STRING_TO_VECTOR('$(rvec $DIM)'), 'EUCLIDEAN') LIMIT 10) x")
row NE-04 "second ANN query" INFO "$(echo "$r" | tr '\n' ' ')"
e=$(errs_since $DD $E0 | wc -l); row NE-04 "no error lines in the log" "$(pf $e 0)" "$(errs_since $DD $E0 | head -2 | cut -c1-150 | tr '\n' ' ')"
down; cp $DD.err $OUT/
report_end ne04
