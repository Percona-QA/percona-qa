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

# NE-07 (F9): tablespace full, for real (release build).
# Expected: "The table 't' is full" (1114, transient); the graph untouched; a
# retry after space is freed succeeds; no corrupt flag.
#
# Method A (default, no root needed): mysqld runs with a file-size limit
# (RLIMIT_FSIZE = LIMIT_MB) and SIGXFSZ ignored, so a data file that tries to
# grow past the limit gets EFBIG. The aux row (vector + neighbour lists) is
# bigger than the base row, so the aux .ibd reaches the limit first; the
# script records which file did. "Freeing space" = raising the limit on the
# running server with prlimit.
# Method B (METHOD=loop, needs sudo): the datadir lives on a small loop-mounted
# ext4 file system, so the error is a real ENOSPC; freeing space = deleting a
# ballast file.
# Both run two cases: (1) INSERTs into an indexed table, (2) ADD VECTOR KEY
# (the bulk build writes the aux).
#
#   nohup ./t_ne07_table_full.sh > ne07.out 2>&1 &
#
# Optional: B ($REL), METHOD (rlimit | loop), LIMIT_MB (64), DIM (256), W (~/qa_ne07).
# About 15 minutes. Result: ~/ne07.zip
W=${W:-$HOME/qa_ne07}; PORT=${PORT:-3739}
. "$(dirname "$0")/lib.sh"
B=${B:-$REL}; METHOD=${METHOD:-rlimit}; LIMIT_MB=${LIMIT_MB:-64}; DIM=${DIM:-256}; BP=256M
command -v prlimit > /dev/null || [ $METHOD = loop ] || { echo "prlimit (util-linux) is needed for METHOD=rlimit"; exit 1; }
report_head "NE-07: tablespace full ($METHOD, limit $LIMIT_MB MB)" $B

start_limited() {   # start_limited <datadir>
  local d=$1; rm -f $d.sock $d.sock.lock; D=$d
  if [ $METHOD = rlimit ]; then
    ( trap '' XFSZ; exec prlimit --fsize=$((LIMIT_MB * 1048576)):unlimited $(mysqld_args $B $d --innodb-redo-log-capacity=8M) ) > /dev/null 2>&1 &
  else
    $(mysqld_args $B $d --innodb-redo-log-capacity=8M) > /dev/null 2>&1 &
  fi
  waitup $d $!
}
free_space() {
  if [ $METHOD = rlimit ]; then prlimit --pid $(spid) --fsize=unlimited:unlimited
  else rm -f $MNT/ballast; fi
}
setup_dd() {        # setup_dd <name>: a fresh datadir (on the loop fs for METHOD=loop)
  local d
  if [ $METHOD = loop ]; then
    MNT=$W/mnt_$1; mkdir -p $MNT; truncate -s 1G $W/fs_$1.img; mkfs.ext4 -q -F $W/fs_$1.img
    sudo mount -o loop $W/fs_$1.img $MNT && sudo chown $(id -u):$(id -g) $MNT || { echo "mount failed (sudo?)"; exit 1; }
    d=$MNT/dd
  else d=$W/dd_$1; fi
  init_dd $B $d > /dev/null || exit 1
  [ $METHOD = loop ] && fallocate -l 100M $MNT/ballast
  echo $d
}
fill_ballast() {    # METHOD=loop: leave about LIMIT_MB free on the file system
  local free=$(( $(df -k --output=avail $MNT | tail -1) / 1024 ))
  [ $free -gt $LIMIT_MB ] && fallocate -l $(( free - LIMIT_MB ))M $MNT/filler
}
sizes() { ls -l $D/test/ 2>/dev/null | awk 'NR > 1 { printf "%s=%dMB ", $9, $5 / 1048576 }'; }
after() {           # after <case>: the checks once space is back
  local c=$1 r
  r=$(unfind test.t "id IN (SELECT id FROM (SELECT id FROM test.t ORDER BY RAND() LIMIT 2000) x)")
  row NE-07 "$c: rows findable after the retry" "$(pf "$(echo $r | cut -d' ' -f2)" 0)" "checked/missed/first: $r"
  row NE-07 "$c: CHECK TABLE (no corrupt flag)" "$(q "CHECK TABLE test.t" | grep -q 'status.OK' && echo PASS || echo FAIL)" "$(q "CHECK TABLE test.t" | tail -1)"
  down; srv $B $D --innodb-redo-log-capacity=8M
  r=$(unfind test.t "id IN (SELECT id FROM (SELECT id FROM test.t ORDER BY RAND() LIMIT 2000) x)")
  row NE-07 "$c: after a restart, rows findable" "$(pf "$(echo $r | cut -d' ' -f2)" 0)" "rows $(q "SELECT COUNT(*) FROM test.t"); $r"
  down
}

# ---------------------------------------------------------------- case 1: INSERTs
step "case 1: INSERT until the table is full"
DD=$(setup_dd ins); start_limited $DD || { echo "server does not start under the limit (see $DD.err)"; exit 1; }
[ $METHOD = loop ] && fill_ballast
E0=$(errlines $DD)
q "CREATE DATABASE test; CREATE TABLE test.t (id BIGINT UNSIGNED PRIMARY KEY, v VECTOR($DIM) NOT NULL, VECTOR KEY vk (v) TYPE hnsw (M = 16))"
id=1; err=""
while [ $id -lt 2000000 ]; do
  err=$(q "$(fill_sql test.t $id 200 $DIM)" | grep ERROR); [ -n "$err" ] && break
  alive || { err="server died"; break; }
  id=$((id + 200))
done
echo "  stopped at id $id: $err"; echo "  files: $(sizes)"
row NE-07 "case 1: INSERT fails with 'table is full' (1114)" "$(echo "$err" | grep -q 1114 && echo PASS || echo FAIL)" "at rows $id: $err"
row NE-07 "case 1: which file hit the limit" INFO "$(sizes)"
tail -n +$((E0 + 1)) $DD.err | grep -vE 'MY-013129|telemetry' | grep -E 'ERROR|Warning' | head -5 > $OUT/case1_errlog.txt
row NE-07 "case 1: error log names the full table, no corruption / assertion" "$(grep -qiE 'corrupt|assert|signal' $OUT/case1_errlog.txt && echo FAIL || echo PASS)" "$(head -2 $OUT/case1_errlog.txt | cut -c1-160 | tr '\n' ' ')"
if alive; then
  before=$(q "SELECT COUNT(*) FROM test.t")
  free_space
  r=$(q "$(fill_sql test.t $id 200 $DIM)")
  row NE-07 "case 1: the same INSERT succeeds once space is freed" "$( [ -z "$r" ] && echo PASS || echo FAIL)" "rows $before -> $(q "SELECT COUNT(*) FROM test.t") $r"
  after "case 1"
fi
[ $METHOD = loop ] && sudo umount $MNT

# ---------------------------------------------------------------- case 2: ADD VECTOR KEY
step "case 2: ADD VECTOR KEY fills the table space"
DD=$(setup_dd add); start_limited $DD || exit 1
q "CREATE DATABASE test; CREATE TABLE test.t (id BIGINT UNSIGNED PRIMARY KEY, v VECTOR($DIM) NOT NULL)"
n=$(( LIMIT_MB * 1048576 * 6 / 10 / (DIM * 4 + 64) ))      # base file at about 60 % of the limit
fill test.t 1 $n $DIM 2000
[ $METHOD = loop ] && fill_ballast
E0=$(errlines $DD)
r=$(q "ALTER TABLE test.t ADD VECTOR KEY vk (v) TYPE hnsw (M = 16)")
row NE-07 "case 2: ADD VECTOR KEY fails with 'table is full'" "$(echo "$r" | grep -q 1114 && echo PASS || echo REVIEW)" "${r:-the build fit: raise n or lower LIMIT_MB}; files: $(sizes)"
row NE-07 "case 2: no vector index or aux file left behind" "$( [ "$(q "SELECT COUNT(*) FROM information_schema.innodb_tables WHERE name LIKE 'test/percona\_vec\_hnsw\_%'")" = 0 ] && echo PASS || echo FAIL)" "$(sizes)"
if alive; then
  free_space
  r=$(q "ALTER TABLE test.t ADD VECTOR KEY vk (v) TYPE hnsw (M = 16)")
  row NE-07 "case 2: the retry succeeds once space is freed" "$( [ -z "$r" ] && echo PASS || echo FAIL)" "$r"
  after "case 2"
else
  row NE-07 "case 2: server alive after the failure" FAIL "see $DD.err"
fi
[ $METHOD = loop ] && sudo umount $MNT
cp $W/dd_*.err $OUT/ 2>/dev/null
report_end ne07
