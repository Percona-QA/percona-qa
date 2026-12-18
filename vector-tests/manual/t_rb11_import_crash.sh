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

# RB-11 follow-up: the server crash after a refused IMPORT TABLESPACE.
# Seen 18 Nov (run_rb_backup.sh, debug build): an exported qa.t1.ibd from a
# table WITH a vector index, imported without a .cfg into a table WITHOUT one,
# is refused (1808 Schema mismatch, "Apparent corruption" lines), and the next
# SHOW CREATE TABLE qa.t1 hits
#   Assertion failure: dict0dict.cc:1892:table->get_ref_count() == 0
#   dict_table_remove_from_cache_low <- ha_innobase::open (ha_innodb.cc:8027)
# That .ibd came from a crashed xtrabackup --prepare --export, so it may not
# have been consistent. This script makes a clean one with FLUSH TABLES ... FOR
# EXPORT (no xtrabackup) and runs, on both builds:
#   V1  vector table .ibd  -> plain table, no .cfg     (the crash seen)
#   V2  vector table .ibd  -> plain table, with .cfg
#   V3  control: plain table with one extra BIGINT column (the size of the
#       hidden label) .ibd -> plain table without it, no .cfg
#   V4  the same with no vector type at all (VARBINARY), also run on the
#       released servers in OLD_BUILDS to see whether the crash predates 9.7.4-4
# After each IMPORT: SHOW CREATE TABLE, SELECT COUNT(*), DROP TABLE, server alive?
# If V1 crashes and V3 does not, the crash is specific to vector tables.
#
#   OLD_BUILDS="$HOME/Percona-Server-9.7.1-1 $HOME/Percona-Server-8.4.11-11" ./t_rb11_import_crash.sh > rb11crash.out 2>&1
#
# About 5 minutes. Result: ~/rb11crash.zip
W=${W:-$HOME/qa_rb11crash}; PORT=${PORT:-3741}
. "$(dirname "$0")/lib.sh"
report_head "RB-11 follow-up: refused IMPORT, then SHOW CREATE TABLE" $DBG $REL

variant() {   # variant <V> <source DDL columns> <with cfg 0/1> [target DDL columns]
  local v=$1 cols=$2 cfg=$3 tcols=${4:-id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL, c INT} e0 r
  local S=src_$v T=dst_$v    # own schemas per variant: a crash leaves files behind in its dst schema
  e0=$(errlines $DD)
  q "CREATE DATABASE $S; CREATE DATABASE $T;
     CREATE TABLE $S.t1 ($cols);
     CREATE TABLE $T.t1 ($tcols);
     ALTER TABLE $T.t1 DISCARD TABLESPACE" > $OUT/${v}_${bn}_setup.txt
  if [ "$v" = V4 ]; then q "INSERT INTO $S.t1 (id, v, c) WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < 2000) SELECT i, RANDOM_BYTES(16), i FROM n" > /dev/null
  else fill $S.t1 1 2000 4; fi
  # FLUSH ... FOR EXPORT holds the lock while its session is open: keep a session
  # sleeping, copy once t1.cfg appears (the export is then complete), let it unlock.
  ( $CLI/bin/mysql -uroot -S $DD.sock -N -B -e "FLUSH TABLES $S.t1 FOR EXPORT; SHOW WARNINGS; SELECT SLEEP(15); UNLOCK TABLES" > $OUT/${v}_${bn}_export.txt 2>&1 ) & local hp=$! i
  for i in $(seq 1 40); do [ -f $DD/$S/t1.cfg ] && break; sleep 0.5; done
  cp $DD/$S/t1.ibd $DD/$T/; [ $cfg = 1 ] && cp $DD/$S/t1.cfg $DD/$T/
  echo "export cfg seen: $([ -f $DD/$S/t1.cfg ] && echo yes || echo no); copied: $(ls $DD/$T/ | tr '\n' ' ')" > $OUT/${v}_${bn}_copy.txt
  wait $hp
  [ -f $DD/$T/t1.ibd ] || { row RB-11 "$bn $v: export copied" FAIL "no t1.ibd in $T/: the variant did not run (see ${v}_${bn}_export.txt, ${v}_${bn}_copy.txt)"; return; }
  r=$(q "ALTER TABLE $T.t1 IMPORT TABLESPACE")
  echo "$v $bn IMPORT: ${r:-OK}"
  s=$(q "SHOW CREATE TABLE $T.t1" | head -c 120 | tr '\n\t' '  ')
  alive || { row RB-11 "$bn $v: SHOW CREATE TABLE after the IMPORT" FAIL "SERVER CRASHED; import said: ${r:-OK}; $(errs_since $DD $e0 | grep -E 'Assertion|signal' | head -2 | cut -c1-140 | tr '\n' ' ')"
             cp $DD.err $OUT/${v}_${bn}_crash.err; srv $B $DD; return; }
  c=$(q "SELECT COUNT(*) FROM $T.t1" | tr '\n' ' ')
  alive || { row RB-11 "$bn $v: SELECT after the IMPORT" FAIL "SERVER CRASHED; import said: ${r:-OK}"; cp $DD.err $OUT/${v}_${bn}_crash.err; srv $B $DD; return; }
  d=$(q "DROP TABLE $T.t1")
  alive || { row RB-11 "$bn $v: DROP after the IMPORT" FAIL "SERVER CRASHED; import said: ${r:-OK}"; cp $DD.err $OUT/${v}_${bn}_crash.err; srv $B $DD; return; }
  row RB-11 "$bn $v: IMPORT refused, server stays up" "$(echo "$r" | grep -q ERROR && echo PASS || echo REVIEW)" "IMPORT: ${r:-accepted}; SHOW CREATE: ${s:0:60}; COUNT: ${c:0:60}; DROP: ${d:-OK}"
}

V4S="id BIGINT UNSIGNED PRIMARY KEY, v VARBINARY(16) NOT NULL, c INT, extra BIGINT UNSIGNED NOT NULL DEFAULT 7"
V4T="id BIGINT UNSIGNED PRIMARY KEY, v VARBINARY(16) NOT NULL, c INT"
# OLD_BUILDS: released servers (e.g. ~/Percona-Server-9.7.1-1 ~/Percona-Server-8.4.11-11);
# only V4 (no vector types at all) runs there: does the crash predate 9.7.4-4?
for B in ${OLD_BUILDS:-}; do
  [ -x $B/bin/mysqld ] || { echo "skip $B (no bin/mysqld)"; continue; }
  bn=$(basename $B); DD=$W/$bn
  init_dd $B $DD && srv $B $DD || { row RB-11 "$bn: server starts" FAIL "see $DD.err"; continue; }
  step "$bn (control only)"
  row RB-11 "$bn: version" INFO "$(q "SELECT @@version")"
  variant V4 "$V4S" 0 "$V4T"
  down; cp $DD.err $OUT/$bn.err
done
for B in $DBG $REL; do
  bn=$(bname $B); DD=$W/$bn
  init_dd $B $DD && srv $B $DD || continue
  step "$bn"
  variant V1 "id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL, c INT, VECTOR KEY vk (v) TYPE hnsw (M = 16)" 0
  variant V2 "id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL, c INT, VECTOR KEY vk (v) TYPE hnsw (M = 16)" 1
  variant V3 "id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL, c INT, extra BIGINT UNSIGNED NOT NULL DEFAULT 7" 0
  variant V4 "$V4S" 0 "$V4T"
  down; cp $DD.err $OUT/$bn.err
done
report_end rb11crash
