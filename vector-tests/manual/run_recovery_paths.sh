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

# Downgrade crash and recovery paths (repro_downgrade_crash.md, sections 2-8),
# with a report. NEW = the 9.7 build with HNSW, OLD = a release without it.
#
#   export OLD=~/Percona-Server-9.7.1-1        # or ~/Percona-Server-9.7.2-2
#   nohup ./run_recovery_paths.sh > run_recovery_paths.out 2>&1 &
#
# Optional: NEW (default $REL, the release build; the debug build works too:
# vec_aux_verify is then skipped and the index is checked against the exact
# search), W (default ~/dgrepro, wiped).
# About 15-20 minutes. Result: ~/recovery_report.zip (report.md first).

NEW=${NEW:-${REL:-}}
W=${W:-$HOME/dgrepro}
[ -x "${OLD:-}/bin/mysqld" ] || { echo "Set OLD to an unpacked Percona Server 9.7 release tarball"; exit 1; }
[ -x $NEW/bin/mysqld ] || { echo "NEW ($NEW) has no bin/mysqld"; exit 1; }
pkill -f -- "--datadir=$W/" 2>/dev/null; sleep 2
rm -rf $W; mkdir -p $W/report
OUT=$W/report; REP=$OUT/report.md; ROWS=$OUT/rows.md
: > $ROWS

# ---------------------------------------------------------------- helpers
srv() {   # srv <basedir> <datadir> <port> [mysqld options]: 0 = up and still up 8 s later
  local b=$1 d=$2 p=$3; shift 3
  rm -f $d.sock $d.sock.lock
  $b/bin/mysqld --no-defaults --basedir=$b --datadir=$d --port=$p --socket=$d.sock \
    --mysqlx=OFF --log-error=$d.err --pid-file=$d.pid --innodb-buffer-pool-size=256M "$@" > /dev/null 2>&1 &
  local pid=$!
  for i in $(seq 1 120); do
    if $NEW/bin/mysqladmin -uroot -S $d.sock ping > /dev/null 2>&1; then
      sleep 8
      kill -0 $pid 2>/dev/null && $NEW/bin/mysqladmin -uroot -S $d.sock ping > /dev/null 2>&1 && return 0
      return 1
    fi
    kill -0 $pid 2>/dev/null || return 1
    sleep 1
  done
  return 1
}
down() {  # down <datadir> [slow]: clean (or slow) shutdown, kill -9 if it hangs
  local d=$1 p=$(cat $1.pid 2>/dev/null)
  if [ -n "$p" ] && kill -0 $p 2>/dev/null; then
    [ "$2" = slow ] && $NEW/bin/mysql -uroot -S $d.sock -e "SET GLOBAL innodb_fast_shutdown = 0" 2>/dev/null
    $NEW/bin/mysqladmin -uroot -S $d.sock shutdown 2>/dev/null
    for i in $(seq 1 180); do kill -0 $p 2>/dev/null || break; sleep 1; done
    kill -0 $p 2>/dev/null && kill -9 $p
  fi
  sleep 1
}
kill9() { local p=$(cat $1.pid); kill -9 $p; while kill -0 $p 2>/dev/null; do sleep 1; done; sleep 1; }
q()     { $NEW/bin/mysql -uroot -S $1.sock -N -B -e "$2" 2>&1; }                 # q <datadir> "<sql>"
nass()  { local n; n=$(grep -c 'Assertion failure' $1.err 2>/dev/null); echo ${n:-0}; }   # assertions so far
DEBUG=$($NEW/bin/mysqld --version | grep -c debug)                             # vec_aux_verify: debug builds only
verify(){ [ "$DEBUG" = 1 ] && q $1 "SET SESSION innodb_interpreter = 'vec_aux_verify test/vold'; SELECT @@session.innodb_interpreter_output" || echo "n/a (release build)"; }
vgood() { case "$1" in n/a*) return 0;; esac; echo "$1" | grep -q 'dup_ids=0 '; }   # no duplicate label
nodes_ok() { case "$1" in n/a*) return 0;; esac; [ "$(echo "$1" | grep -o 'nodes=[0-9]*' | cut -d= -f2)" = "$2" ]; }
idx_exact() {  # idx_exact <datadir>: probes whose top 10 through the index equal the exact top 10 (release-build check)
  local ok=0 n=0 x
  for x in 3 250 500.5 777 999; do
    n=$((n + 1))
    a=$(q $1 "SELECT GROUP_CONCAT(id ORDER BY d, id) FROM (SELECT id, DISTANCE(v, STRING_TO_VECTOR('[$x,0,0,0]'), 'EUCLIDEAN') d FROM test.vold FORCE INDEX (vk) ORDER BY DISTANCE(v, STRING_TO_VECTOR('[$x,0,0,0]'), 'EUCLIDEAN') LIMIT 10) t")
    b=$(q $1 "SELECT GROUP_CONCAT(id ORDER BY d, id) FROM (SELECT id, DISTANCE(v, STRING_TO_VECTOR('[$x,0,0,0]'), 'EUCLIDEAN') d FROM test.vold IGNORE INDEX (vk) ORDER BY DISTANCE(v, STRING_TO_VECTOR('[$x,0,0,0]'), 'EUCLIDEAN') LIMIT 10) t")
    [ -n "$a" ] && [ "$a" = "$b" ] && ok=$((ok + 1))
  done
  echo "$ok/$n"
}
uses_idx() { q $1 "EXPLAIN FORMAT=TREE SELECT id FROM test.vold ORDER BY DISTANCE(v, STRING_TO_VECTOR('[5,0,0,0]'), 'EUCLIDEAN') LIMIT 5" | grep -qi 'vector index'; }
chk()   { q $1 "CHECK TABLE test.vold" | grep -q 'status.OK'; }
ann()   { q $1 "SELECT id FROM test.vold ORDER BY DISTANCE(v, STRING_TO_VECTOR('[$2,0,0,0]'), 'EUCLIDEAN') LIMIT 1"; }
csum()  { q $1 "SELECT COUNT(*), SUM(CRC32(VECTOR_TO_STRING(v))) FROM test.vold" | tr '\t' ' '; }
auxf()  { ls $1/test/ 2>/dev/null | grep -c '^percona_vec_hnsw_'; }
auxd()  { q $1 "SELECT COUNT(*) FROM information_schema.innodb_tables WHERE name LIKE 'test/percona_vec%'"; }
row()   { printf '| %s | %s | %s | %s |\n' "$1" "$2" "$3" "$4" >> $ROWS; printf '%-4s %-62s %-6s %s\n' "$1" "$2" "$3" "$4"; }
yn()    { "$@" && echo PASS || echo FAIL; }
step()  { echo; echo "===== $(date '+%T') $*"; }
log()   { tee -a $OUT/$1.txt; }

# ---------------------------------------------------------------- S0 the datadir
step "S0 datadir with a vector index (NEW)"
$NEW/bin/mysqld --no-defaults --basedir=$NEW --datadir=$W/new --initialize-insecure > $OUT/S0_init.txt 2>&1
srv $NEW $W/new 3601 || { row S0 "NEW starts" FAIL "see new.err"; cp $W/new.err $OUT/; exit 1; }
q $W/new "CREATE DATABASE test;
  CREATE TABLE test.vold (id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL);
  SET SESSION cte_max_recursion_depth = 10000;
  INSERT INTO test.vold WITH RECURSIVE s(n) AS (SELECT 1 UNION ALL SELECT n + 1 FROM s WHERE n < 1000)
    SELECT n, STRING_TO_VECTOR(CONCAT('[', n, ',0,0,0]')) FROM s;
  ALTER TABLE test.vold ADD VECTOR KEY vk (v) TYPE hnsw (M = 16);
  CREATE TABLE test.plain (id INT PRIMARY KEY, c INT);
  INSERT INTO test.plain SELECT id, id FROM test.vold;" | log S0
BASE_SUM=$(csum $W/new)
BASE_IE=$(idx_exact $W/new)    # baseline: on near-linear data a build may miss rows (PS-11888), so compare with this
row S0 "baseline: index top 10 = exact top 10" INFO "$BASE_IE probes"
row S0 "vector table created, search returns 500" "$( [ "$(ann $W/new 500)" = 500 ] && echo PASS || echo FAIL)" "count/checksum $BASE_SUM"
down $W/new slow

# ---------------------------------------------------------------- A, B, C, D
step "A SELECT COUNT(*) on OLD"
cp -a $W/new $W/a
if srv $OLD $W/a 3602; then
  grep -E 'downgrade' $W/a.err | sed 's/^.*\] //' | log A
  idx=$(q $W/a "SHOW CREATE TABLE test.vold" | grep -o 'KEY `vk`[^\\]*' | head -1)
  row A "OLD starts; how it shows the index" INFO "${idx:-?}"
  row A "COUNT(*) FORCE INDEX (PRIMARY) works" "$( [ "$(q $W/a "SELECT COUNT(*) FROM test.vold FORCE INDEX (PRIMARY)")" = 1000 ] && echo PASS || echo FAIL)" ""
  n0=$(nass $W/a); q $W/a "SELECT COUNT(*) FROM test.vold" | log A; sleep 3
  [ $(nass $W/a) -gt $n0 ] && row A "SELECT COUNT(*) crashes OLD (expected)" REPRO "fil0fil.cc:7486" || row A "SELECT COUNT(*) crashes OLD (expected)" NOREPRO "no assertion"
  srv $OLD $W/a 3602 && row A "OLD restarts after the crash" PASS "" || row A "OLD restarts after the crash" FAIL ""
  down $W/a
else row A "OLD starts" FAIL "see a.err"; fi

step "B CHECK TABLE on OLD"
cp -a $W/new $W/b
if srv $OLD $W/b 3602; then
  n0=$(nass $W/b); q $W/b "CHECK TABLE test.vold" | log B; sleep 3
  cor=$(grep -c 'Apparent corruption' $W/b.err)
  [ $(nass $W/b) -gt $n0 ] && row B "CHECK TABLE crashes OLD" REPRO "\"Apparent corruption\" lines first: $cor" || row B "CHECK TABLE crashes OLD" NOREPRO "corruption lines: $cor"
  down $W/b
else row B "OLD starts" FAIL ""; fi

step "C INSERT on OLD, then restarts"
cp -a $W/new $W/c
if srv $OLD $W/c 3602; then
  n0=$(nass $W/c); q $W/c "INSERT INTO test.vold VALUES (5001, STRING_TO_VECTOR('[5001,0,0,0]'))" | log C; sleep 3
  [ $(nass $W/c) -gt $n0 ] && row C "INSERT crashes OLD" REPRO "" || row C "INSERT crashes OLD" NOREPRO ""
  ups=0; n1=$(nass $W/c)
  for t in 1 2 3; do srv $OLD $W/c 3602 && { ups=$((ups + 1)); down $W/c; }; done
  [ $ups = 0 ] && row C "OLD starts after the INSERT crash" FAIL "0 of 3 starts; $(( $(nass $W/c) - n1 )) more assertions (recovery rollback)" \
               || row C "OLD starts after the INSERT crash" PASS "$ups of 3 starts"
  grep -m1 -oE 'row_undo_ins_remove_sec[^ ]*' $W/c.err | head -1 | log C
  pkill -f -- "--datadir=$W/c " 2>/dev/null; sleep 2
  cp -a $W/c $W/c_keep
else row C "OLD starts" FAIL ""; fi

step "D control: DROP INDEX on NEW, slow shutdown, OLD"
cp -a $W/new $W/d
srv $NEW $W/d 3601; q $W/d "ALTER TABLE test.vold DROP INDEX vk" | log D; s1=$(csum $W/d); down $W/d slow
row D "no aux table or file after the drop" "$( [ $(auxf $W/d) = 0 ] && echo PASS || echo FAIL)" "files $(auxf $W/d)"
if srv $OLD $W/d 3602; then
  s2=$(csum $W/d)
  row D "OLD: same rows and vectors" "$( [ "$s1" = "$s2" ] && echo PASS || echo FAIL)" "$s2"
  row D "OLD: CHECK TABLE OK" "$(yn chk $W/d)" ""
  r=$(q $W/d "INSERT INTO test.vold VALUES (5001, STRING_TO_VECTOR('[5001,0,0,0]'))")
  row D "OLD: INSERT works" "$( [ -z "$r" ] && echo PASS || echo FAIL)" "$r"
  down $W/d
else row D "OLD starts" FAIL ""; fi

# ---------------------------------------------------------------- R1
step "R1 OLD crashed on a SELECT -> back to NEW"
cp -a $W/new $W/r1
srv $OLD $W/r1 3602 && { q $W/r1 "SELECT COUNT(*) FROM test.vold" > /dev/null; sleep 3; }
pkill -f -- "--datadir=$W/r1 " 2>/dev/null; sleep 2
if srv $NEW $W/r1 3601; then
  row R1 "NEW starts after the OLD crash" PASS "$(grep -c '\[ERROR\]' $W/r1.err) [ERROR] lines in r1.err (all runs)"
  row R1 "NEW: rows and vectors unchanged" "$( [ "$(csum $W/r1)" = "$BASE_SUM" ] && echo PASS || echo FAIL)" "$(csum $W/r1)"
  row R1 "NEW: search returns 500" "$( [ "$(ann $W/r1 500)" = 500 ] && echo PASS || echo FAIL)" ""
  v=$(verify $W/r1); row R1 "NEW: vec_aux_verify clean, nodes 1000" "$(vgood "$v" && nodes_ok "$v" 1000 && echo PASS || echo FAIL)" "$v"
  row R1 "NEW: CHECK TABLE OK" "$(yn chk $W/r1)" ""
  e=$(idx_exact $W/r1); row R1 "NEW: plan uses the index; index top 10 = exact top 10" "$(uses_idx $W/r1 && { [ "$e" = 5/5 ] || [ "$e" = "$BASE_IE" ]; } && echo PASS || echo FAIL)" "$e probes"
  q $W/r1 "ALTER TABLE test.vold DROP INDEX vk" | log R1; down $W/r1 slow
  if srv $OLD $W/r1 3602; then row R1 "then drop + downgrade: OLD CHECK TABLE OK" "$(yn chk $W/r1)" "$(csum $W/r1)"; down $W/r1
  else row R1 "then drop + downgrade: OLD starts" FAIL ""; fi
else row R1 "NEW starts after the OLD crash" FAIL "see r1.err"; fi

# ---------------------------------------------------------------- R2
step "R2 OLD cannot start after the INSERT crash -> NEW"
if [ -d $W/c_keep ]; then
  cp -a $W/c_keep $W/r2
  if srv $NEW $W/r2 3601; then
    row R2 "NEW starts on the datadir OLD cannot open" PASS ""
    grep -iE 'roll(ing|ed)? ?back|\[ERROR\]|Assertion' $W/r2.err | tail -6 | sed 's/^[0-9TZ:.-]* *[0-9]* //' | log R2
    row R2 "NEW: the old INSERT rolled back (1000 rows, no 5001)" "$( [ "$(q $W/r2 "SELECT COUNT(*) FROM test.vold")" = 1000 ] && [ "$(q $W/r2 "SELECT COUNT(*) FROM test.vold WHERE id = 5001")" = 0 ] && echo PASS || echo FAIL)" "$(csum $W/r2)"
    v=$(verify $W/r2); row R2 "NEW: vec_aux_verify clean, no orphan node" "$(vgood "$v" && nodes_ok "$v" 1000 && echo PASS || echo FAIL)" "$v"
    row R2 "NEW: CHECK TABLE OK" "$(yn chk $W/r2)" "$(grep -c 'Apparent corruption' $W/r2.err) 'Apparent corruption' lines"
    row R2 "NEW: search returns 999" "$( [ "$(ann $W/r2 999)" = 999 ] && echo PASS || echo FAIL)" ""
    e=$(idx_exact $W/r2); row R2 "NEW: plan uses the index; index top 10 = exact top 10" "$(uses_idx $W/r2 && { [ "$e" = 5/5 ] || [ "$e" = "$BASE_IE" ]; } && echo PASS || echo FAIL)" "$e probes"
    # Follow-up on the CHECK TABLE result: does it persist after a restart, and does a rebuild clear it?
    { echo "-- CHECK TABLE output:"; q $W/r2 "CHECK TABLE test.vold"
      echo "-- error log lines from CHECK TABLE:"; grep -E 'Summed data size|Apparent corruption|In page' $W/r2.err | sed 's/^[0-9TZ:.-]* *[0-9]* //'; } | log R2_check
    down $W/r2
    if srv $NEW $W/r2 3601; then
      n0=$(grep -c 'Apparent corruption' $W/r2.err)
      row R2 "NEW: CHECK TABLE OK after a restart" "$(yn chk $W/r2)" "$(( $(grep -c 'Apparent corruption' $W/r2.err) - n0 )) new 'Apparent corruption' lines"
      r=$(q $W/r2 "ALTER TABLE test.vold FORCE")
      n0=$(grep -c 'Apparent corruption' $W/r2.err)
      row R2 "NEW: ALTER TABLE FORCE, then CHECK TABLE OK" "$( [ -z "$r" ] && chk $W/r2 && echo PASS || echo FAIL)" "${r:-rebuild ok}; $(( $(grep -c 'Apparent corruption' $W/r2.err) - n0 )) new 'Apparent corruption' lines"
      v=$(verify $W/r2)
      e=$(idx_exact $W/r2); row R2 "NEW: after FORCE: index top 10 = exact top 10" "$( { [ "$e" = 5/5 ] || [ "$e" = "$BASE_IE" ]; } && echo PASS || echo FAIL)" "$e probes"
      row R2 "NEW: after FORCE: same rows, verify clean, search returns 999" "$( [ "$(csum $W/r2)" = "$BASE_SUM" ] && vgood "$v" && [ "$(ann $W/r2 999)" = 999 ] && echo PASS || echo FAIL)" "$v"
    else row R2 "NEW restarts" FAIL "see r2.err"; fi
    q $W/r2 "ALTER TABLE test.vold DROP INDEX vk" | log R2; down $W/r2 slow
    if srv $OLD $W/r2 3602; then
      r=$(q $W/r2 "INSERT INTO test.vold VALUES (5001, STRING_TO_VECTOR('[5001,0,0,0]'))")
      row R2 "then drop + downgrade: OLD CHECK TABLE OK, INSERT works" "$(chk $W/r2 && [ -z "$r" ] && echo PASS || echo FAIL)" "$r"
      down $W/r2
    else row R2 "then drop + downgrade: OLD starts" FAIL ""; fi
  else row R2 "NEW starts on the datadir OLD cannot open" FAIL "see r2.err (the main recovery path is broken)"; fi
else row R2 "skipped" INFO "case C produced no crash-looping datadir"; fi

# ---------------------------------------------------------------- R3
step "R3 innodb_force_recovery on OLD"
if [ -d $W/c_keep ]; then
  cp -a $W/c_keep $W/r3; lvl_up=
  for lvl in 1 2 3 4 5 6; do
    if srv $OLD $W/r3 3602 --innodb-force-recovery=$lvl; then lvl_up=$lvl; break; fi
    pkill -f -- "--datadir=$W/r3 " 2>/dev/null; sleep 2
  done
  if [ -n "$lvl_up" ]; then
    row R3 "lowest innodb_force_recovery that stays up" INFO "$lvl_up"
    row R3 "PK reads work; row 5001 visible?" INFO "count $(q $W/r3 "SELECT COUNT(*) FROM test.vold FORCE INDEX (PRIMARY)"), row 5001: $(q $W/r3 "SELECT COUNT(*) FROM test.vold FORCE INDEX (PRIMARY) WHERE id = 5001")"
    $NEW/bin/mysqldump -uroot -S $W/r3.sock --set-gtid-purged=OFF test vold > $OUT/R3_dump.sql 2> $OUT/R3_dump.err; rc=$?
    row R3 "mysqldump of the table (logical way out)" "$( [ $rc = 0 ] && echo PASS || echo FAIL)" "$(grep -c '^INSERT' $OUT/R3_dump.sql) INSERT lines; $(head -c 120 $OUT/R3_dump.err)"
    r=$(q $W/r3 "ALTER TABLE test.vold DROP INDEX vk")
    row R3 "DROP INDEX at that level" "$( [ -z "$r" ] && echo PASS || echo INFO)" "${r:-ok}"
    down $W/r3
    if srv $OLD $W/r3 3602; then
      row R3 "normal start afterwards" PASS "CHECK TABLE: $(chk $W/r3 && echo OK || echo not OK); aux files left $(auxf $W/r3), dictionary $(auxd $W/r3)"
      down $W/r3
    else row R3 "normal start afterwards" FAIL "$(( $(nass $W/r3) )) assertions in total"; fi
  else row R3 "lowest innodb_force_recovery that stays up" FAIL "none of 1-6"; fi
else row R3 "skipped" INFO "no c_keep"; fi

# ---------------------------------------------------------------- R4
step "R4 DROP INDEX on OLD"
cp -a $W/new $W/r4
if srv $OLD $W/r4 3602; then
  r=$(q $W/r4 "ALTER TABLE test.vold DROP INDEX vk")
  row R4 "OLD: DROP INDEX" "$( [ -z "$r" ] && echo PASS || echo FAIL)" "${r:-ok}"
  row R4 "OLD: COUNT(*) and CHECK TABLE afterwards" "$( [ "$(q $W/r4 "SELECT COUNT(*) FROM test.vold")" = 1000 ] && chk $W/r4 && echo PASS || echo FAIL)" ""
  row R4 "aux tablespace left behind" "$( [ "$(auxf $W/r4)$(auxd $W/r4)" = 00 ] && echo PASS || echo CHECK)" "files $(auxf $W/r4), dictionary $(auxd $W/r4)"
  r=$(q $W/r4 "INSERT INTO test.vold VALUES (5001, STRING_TO_VECTOR('[5001,0,0,0]'))")
  row R4 "OLD: INSERT afterwards" "$( [ -z "$r" ] && echo PASS || echo FAIL)" "$r"
  down $W/r4
  srv $OLD $W/r4 3602 && { row R4 "OLD restarts" PASS ""; down $W/r4; } || row R4 "OLD restarts" FAIL ""
  if srv $NEW $W/r4 3601; then
    q $W/r4 "ALTER TABLE test.vold ADD VECTOR KEY vk (v) TYPE hnsw (M = 16)" | log R4
    row R4 "back on NEW: CHECK TABLE OK, index re-added, search returns 500" "$(chk $W/r4 && [ "$(ann $W/r4 500)" = 500 ] && echo PASS || echo FAIL)" "$(grep -ciE 'percona_vec|orphan' $W/r4.err) aux/orphan lines in r4.err"
    down $W/r4
  else row R4 "back on NEW: starts" FAIL "see r4.err"; fi
else row R4 "OLD starts" FAIL ""; fi

# ---------------------------------------------------------------- R5
step "R5 DROP INDEX on NEW, kill -9 (no slow shutdown), OLD"
cp -a $W/new $W/r5
srv $NEW $W/r5 3601
q $W/r5 "ALTER TABLE test.vold DROP INDEX vk; INSERT INTO test.vold VALUES (6001, STRING_TO_VECTOR('[6001,0,0,0]'))" | log R5
kill9 $W/r5
if srv $OLD $W/r5 3602; then
  row R5 "OLD recovers after the kill" PASS "assertions $(nass $W/r5)"
  row R5 "OLD: 1001 rows incl. 6001, CHECK TABLE OK" "$( [ "$(q $W/r5 "SELECT COUNT(*) FROM test.vold")" = 1001 ] && [ "$(q $W/r5 "SELECT COUNT(*) FROM test.vold WHERE id = 6001")" = 1 ] && chk $W/r5 && echo PASS || echo FAIL)" ""
  row R5 "no aux file left" "$( [ $(auxf $W/r5) = 0 ] && echo PASS || echo FAIL)" "files $(auxf $W/r5)"
  down $W/r5
else row R5 "OLD recovers after the kill" FAIL "assertions $(nass $W/r5); see r5.err"; fi

# ---------------------------------------------------------------- R6
step "R6 kill -9 with the index present, OLD, then NEW"
cp -a $W/new $W/r6
srv $NEW $W/r6 3601
q $W/r6 "INSERT INTO test.vold VALUES (6001, STRING_TO_VECTOR('[6001,0,0,0]'));
         UPDATE test.vold SET v = STRING_TO_VECTOR('[7,0.5,0,0]') WHERE id = 7" | log R6
kill9 $W/r6
if srv $OLD $W/r6 3602; then row R6 "OLD starts after the kill (index present)" INFO "yes; assertions $(nass $W/r6)"; down $W/r6
else row R6 "OLD starts after the kill (index present)" INFO "no; assertions $(nass $W/r6) (not recommended, per the developer)"; fi
pkill -f -- "--datadir=$W/r6 " 2>/dev/null; sleep 2
if srv $NEW $W/r6 3601; then
  v=$(verify $W/r6)
  e=$(idx_exact $W/r6); row R6 "back on NEW: index top 10 = exact top 10" "$( { [ "$e" = 5/5 ] || [ "$e" = "$BASE_IE" ]; } && echo PASS || echo FAIL)" "$e probes"
  row R6 "back on NEW: 1001 rows, verify clean, search returns 6001" "$( [ "$(q $W/r6 "SELECT COUNT(*) FROM test.vold")" = 1001 ] && vgood "$v" && [ "$(ann $W/r6 6001)" = 6001 ] && echo PASS || echo FAIL)" "$v"
  down $W/r6
else row R6 "back on NEW: starts" FAIL "see r6.err"; fi

# ---------------------------------------------------------------- report
step "report"
for d in new a b c d r1 r2 r3 r4 r5 r6; do [ -f $W/$d.err ] && cp $W/$d.err $OUT/; done
{
  echo "# Downgrade crash and recovery paths"
  echo
  echo "- Date: $(date)"
  echo "- NEW: $($NEW/bin/mysqld --version | sed 's/^.*Ver //') ($( [ "$DEBUG" = 1 ] && echo 'debug: vec_aux_verify used' || echo 'release: vec_aux_verify skipped, index checked against the exact search'))"
  echo "- OLD: $($OLD/bin/mysqld --version | sed 's/^.*Ver //')"
  echo "- Table: test.vold, 1000 rows of VECTOR(4), VECTOR KEY vk (M=16); slow shutdown before every downgrade unless the path says kill -9."
  echo "- Results: PASS/FAIL = check met or not; REPRO = expected crash reproduced; INFO/CHECK = record for the developer."
  echo
  echo "Totals: FAIL $(grep -c '| FAIL |' $ROWS), PASS $(grep -c '| PASS |' $ROWS), REPRO $(grep -c '| REPRO |' $ROWS), INFO/CHECK $(grep -cE '\| (INFO|CHECK) \|' $ROWS)"
  echo
  echo "| Path | Check | Result | Detail |"
  echo "|---|---|---|---|"
  cat $ROWS
  echo
  echo "## Paths"
  echo "- A/B/C: SELECT COUNT(*) / CHECK TABLE / INSERT on OLD with the vector index present; C then tries 3 restarts."
  echo "- D: control, index dropped on NEW + slow shutdown before OLD."
  echo "- R1: OLD crashed on a SELECT, back to NEW, drop, downgrade again."
  echo "- R2: OLD cannot start after the INSERT crash; NEW must roll the old server's insert back; CHECK TABLE again after a restart and after ALTER TABLE FORCE."
  echo "- R3: no NEW available: innodb_force_recovery 1-6 on OLD, mysqldump, DROP INDEX, normal start."
  echo "- R4: DROP INDEX on OLD after the downgrade; aux left behind?; back to NEW."
  echo "- R5: DROP INDEX on NEW, kill -9 instead of a slow shutdown, OLD."
  echo "- R6: kill -9 on NEW with the index present, OLD, then back to NEW."
  echo
  echo "## First assertion per datadir"
  for d in a b c r1 r3 r5 r6; do
    [ -f $W/$d.err ] || continue
    l=$(grep -m1 'Assertion failure' $W/$d.err | sed 's/^.*\[InnoDB\] //'); qy=$(grep -m1 '^Query (' $W/$d.err | cut -c1-120)
    [ -n "$l" ] && echo "- $d: $l; $qy"
  done
  echo
  echo "Logs: <datadir>.err for every datadir, <path>.txt for statement output."
} > $REP
cat $REP
cd $W && rm -f ~/recovery_report.zip && zip -qr ~/recovery_report.zip report && ls -l ~/recovery_report.zip
pkill -f -- "--datadir=$W/" 2>/dev/null
echo "$(date) done"
