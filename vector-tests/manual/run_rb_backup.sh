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

# RB-10 (10.1-10.5), RB-11 and RB-12: backup and restore of tables with an
# HNSW vector index. Follows RB_10_11_12.md; needs rb_lib.sh in the same folder.
#
#   export PXB=/path/to/percona-xtrabackup-9.7.2-2/bin/xtrabackup
#   export MYSQLSH=/path/to/mysqlsh          # optional: RB-12.2 is skipped without it
#   nohup ./run_rb_backup.sh > run_rb_backup.out 2>&1 &
#
# Optional: SERVER_SRC (default $DBG, the debug build), WORK
# (default ~/rbtest, wiped at the start), ROWS (default 5000), KR_OPT (the
# xtrabackup keyring option, if auto-detection picks the wrong one),
# EXTRA=1 (also mysqlsh dumpInstance / dumpTables), STEPS (default "10 11 12",
# e.g. STEPS="10 11" to skip the 25-minute RB-12 reloads).
# Every xtrabackup call gets --defaults-file, so the system my.cnf
# (datadir=/var/lib/mysql) is never read, and --xtrabackup-plugin-dir = the
# xtrabackup tarball's lib/plugin (override with PXB_PLUGIN_DIR), so the
# keyring component it loads is its own (see the setup step).
# Takes about 1.5 h on a debug build (row-by-row reloads cost ~100 ms per row).
# Results: ~/rb_results.zip (summary.txt first).

cd "$(dirname "$0")" || exit 1
export SERVER_SRC=${SERVER_SRC:-${DBG:-}}
[ -x "$SERVER_SRC/bin/mysqld" ] || { echo "Set DBG (or SERVER_SRC) to the debug build's install directory"; exit 1; }
export WORK=${WORK:-$HOME/rbtest}
export ROWS=${ROWS:-5000}
[ -x "${PXB:-}" ] || { echo "Set PXB to the xtrabackup binary"; exit 1; }
for n in src r1 r2 r3 imp ld_qa ld_qa_hex sh_fulltext sh_off sh_all sh_inst sh_t1 r1tk; do
  [ -S $WORK/$n/mysqld.sock ] && $SERVER_SRC/bin/mysqladmin -uroot -S $WORK/$n/mysqld.sock shutdown 2>/dev/null
done
rm -rf $WORK; mkdir -p $WORK
. ./rb_lib.sh
R=$WORK/results; mkdir -p $R $WORK/bk      # xtrabackup creates --target-dir but not its parent
S=$R/summary.txt
res()  { printf '%-6s %-55s %-5s %s\n' "$1" "$2" "$3" "$4" | tee -a $S; }
step() { echo; echo "===== $(date '+%F %T') $*"; }
has_mysqlsh() { [ -n "${MYSQLSH:-}" ] && "$MYSQLSH" --version > /dev/null 2>&1; }
keep() { cp "$@" $R/ 2>/dev/null; }       # copy files into the results
STEPS=${STEPS:-10 11 12}
want() { case " $STEPS " in *" $1 "*) return 0;; esac; return 1; }

# ---------------------------------------------------------------- setup
step "setup"
rb_prepare_server 2>&1 | tee $R/versions.txt
has_mysqlsh || echo "mysqlsh: not found (RB-12.2 skipped)" >> $R/versions.txt
$PXB --help > $R/pxb_help.txt 2>&1
# Keyring component: without --xtrabackup-plugin-dir, xtrabackup 9.7.2-2 failed
# to load component_keyring_file against this server ("Unknown error 1126 /
# 3529", "failed to init keyring component"; 17 Nov). The server's component
# needs no debug-only symbols (pxb_plugin_dir.txt), so the cause is not known;
# pointing xtrabackup at its own lib/plugin made the load work (18 Nov).
PXB_PLUGIN_DIR=${PXB_PLUGIN_DIR:-$(cd "$(dirname "$PXB")/../lib/plugin" 2>/dev/null && pwd)}
pxb() {        # pxb --defaults-file=... <options>: xtrabackup with its own plugin dir
  local df=$1; shift
  if [ -n "$PXB_PLUGIN_DIR" ]; then $PXB "$df" --xtrabackup-plugin-dir=$PXB_PLUGIN_DIR "$@"; else $PXB "$df" "$@"; fi
}
{ echo "xtrabackup plugin dir: ${PXB_PLUGIN_DIR:-none (server plugin_dir is used)}"
  ls $PXB_PLUGIN_DIR/component_keyring_file.so 2>&1
  echo "server component: $(ls $SERVER_SRC/lib/plugin/component_keyring_file.so 2>&1); debug symbols it needs: $(nm -D --undefined-only $SERVER_SRC/lib/plugin/component_keyring_file.so 2>/dev/null | grep -cE '_db_|dbug')"
} | tee $R/pxb_plugin_dir.txt
KRCNF=$WORK/src/data/component_keyring_file.cnf
if [ -n "${KR_OPT:-}" ]; then KROPT=$KR_OPT
elif grep -q -- '--component-keyring-config' $R/pxb_help.txt; then KROPT=--component-keyring-config
elif grep -q -- '--component-keyring-file-config' $R/pxb_help.txt; then KROPT=--component-keyring-file-config
else KROPT=; fi
KR=; [ -n "$KROPT" ] && KR="$KROPT=$KRCNF"
# 9.7.2-2 renamed three options (old names still work, with a warning).
O_APPLY=--apply-log-only; O_INCBASE=--incremental-basedir; O_INCDIR=--incremental-dir
grep -q -- '--apply-redo-only' $R/pxb_help.txt && O_APPLY=--apply-redo-only
grep -q -- '--backup-incremental-base' $R/pxb_help.txt && O_INCBASE=--backup-incremental-base
grep -q -- '--prepare-incremental-from-dir' $R/pxb_help.txt && O_INCDIR=--prepare-incremental-from-dir
echo "option names used: $O_APPLY $O_INCBASE $O_INCDIR" | tee -a $R/versions.txt
grep -iE 'keyring|component|lock-ddl|transition|apply-redo|incremental' $R/pxb_help.txt > $R/pxb_help_keyring.txt
echo "keyring option used: ${KR:-none found}" | tee -a $R/versions.txt
{ echo "RB backup run $(date)"; cat $R/versions.txt; echo; } > $S

rb_init src && rb_start src || { res setup "source server starts" FAIL "see $WORK/src/mysqld.err"; exit 1; }
sqlv src "SELECT * FROM performance_schema.keyring_component_status" > $R/src_keyring_status.txt 2>&1
grep -qi 'Active' $R/src_keyring_status.txt && res setup "keyring component active on the source" PASS "" \
  || res setup "keyring component active on the source" FAIL "t2 cannot be encrypted; see src_keyring_status.txt"
rb_load_data src > $R/src_load.txt 2>&1
rb_fingerprint src base; keep $WORK/src/fp_base.txt
n_aux=$(grep -c 'percona_vec_hnsw_' <(sql src "SELECT name FROM information_schema.innodb_tablespaces WHERE name LIKE 'qa/%'"))
[ "$n_aux" = 3 ] && res setup "3 aux tablespaces on the source" PASS "" || res setup "3 aux tablespaces on the source" FAIL "found $n_aux"

# ---------------------------------------------------------------- RB-10
if want 10; then
step "RB-10.1 full backup under write load"
rb_writer_start src; sleep 20
pxb --defaults-file=$WORK/src/my.cnf --backup --user=root --socket=$(sock_of src) --target-dir=$WORK/bk/full > $R/bk_full.log 2>&1
rc_full=$?
sleep 20
ls -la $WORK/bk/full/qa/ > $R/ls_bk_full_qa.txt 2>&1
n=$(ls $WORK/bk/full/qa/ 2>/dev/null | grep -c '^percona_vec_hnsw_.*\.ibd$')
[ $rc_full = 0 ] && grep -q 'completed OK!' $R/bk_full.log && res RB-10 "full backup completes" PASS "" \
  || res RB-10 "full backup completes" FAIL "exit $rc_full, see bk_full.log"
[ "$n" = 3 ] && res RB-10 "aux .ibd files in the full backup" PASS "3 of 3" || res RB-10 "aux .ibd files in the full backup" FAIL "$n of 3 (a restore without them hits PS-11784)"
grep -iE 'percona_vec|unknown|warning|error' $R/bk_full.log | grep -v 'completed OK' > $R/bk_full_warnings.txt
[ -s $R/bk_full_warnings.txt ] && res RB-10 "backup log free of warnings" CHECK "see bk_full_warnings.txt" || res RB-10 "backup log free of warnings" PASS ""

step "RB-10.2 incremental backup, writes still running"
pxb --defaults-file=$WORK/src/my.cnf --backup --user=root --socket=$(sock_of src) --target-dir=$WORK/bk/inc1 \
     $O_INCBASE=$WORK/bk/full > $R/bk_inc1.log 2>&1
rc_inc=$?
rb_writer_stop src > $R/writer_stop.txt 2>&1
keep $WORK/src/writer.log
ls -la $WORK/bk/inc1/qa/ > $R/ls_bk_inc1_qa.txt 2>&1
n=$(ls $WORK/bk/inc1/qa/ 2>/dev/null | grep -c '^percona_vec_hnsw_.*\.ibd\.delta$')
[ $rc_inc = 0 ] && res RB-10 "incremental backup completes" PASS "" || res RB-10 "incremental backup completes" FAIL "exit $rc_inc, see bk_inc1.log"
[ "$n" -ge 1 ] && res RB-10 "incremental has .delta files for the aux" PASS "$n aux deltas" || res RB-10 "incremental has .delta files for the aux" FAIL "none"

step "RB-10.3 prepare"
cp -a $WORK/bk/full $WORK/bk/full_only
pxb --defaults-file=$WORK/bk/full/backup-my.cnf --prepare $O_APPLY --target-dir=$WORK/bk/full $KR > $R/prep1.log 2>&1
pxb --defaults-file=$WORK/bk/full/backup-my.cnf --prepare --target-dir=$WORK/bk/full $O_INCDIR=$WORK/bk/inc1 $KR > $R/prep2.log 2>&1
prep_ok=0
grep -q 'completed OK!' $R/prep1.log && grep -q 'completed OK!' $R/prep2.log && prep_ok=1
[ $prep_ok = 1 ] && res RB-10 "prepare full + incremental (keyring: ${KROPT:-none})" PASS "" \
  || res RB-10 "prepare full + incremental (keyring: ${KROPT:-none})" FAIL "see prep1.log / prep2.log"
grep -iE 'percona_vec' $R/prep1.log $R/prep2.log > $R/prep_aux_lines.txt

restore() {   # restore <inst> <backup dir> [extra copy-back options]: copy-back, keyring, start
  local n=$1 b=$2; shift 2
  rm -rf $WORK/$n; mkdir -p $WORK/$n; rb_cnf $n
  pxb --defaults-file=$WORK/$n/my.cnf --copy-back --target-dir=$b --datadir=$(dd_of $n) "$@" > $R/copyback_$n.log 2>&1
  rb_keyring_files $n
  [ -f $WORK/$n/keyring ] || cp $WORK/src/keyring $WORK/$n/keyring
  rb_start $n
}

if [ $prep_ok = 1 ]; then
  step "RB-10.4 restore two servers from the same backup"
  for r in r1 r2; do
    restore $r $WORK/bk/full $KR && res RB-10 "restore $r starts" PASS "" || res RB-10 "restore $r starts" FAIL "see copyback_$r.log, $r.err"
  done

  step "RB-10.5 checks on the restored servers"
  rb_fingerprint r1 restored; rb_fingerprint r2 restored
  keep $WORK/r1/fp_restored.txt; cp $WORK/r2/fp_restored.txt $R/fp_restored_r2.txt; mv $R/fp_restored.txt $R/fp_restored_r1.txt
  diff <(sed '1d;/^-- error log/,$d' $WORK/r1/fp_restored.txt) <(sed '1d;/^-- error log/,$d' $WORK/r2/fp_restored.txt) > $R/diff_r1_r2.txt
  [ -s $R/diff_r1_r2.txt ] && res RB-10 "r1 and r2 identical (same graph restored)" FAIL "see diff_r1_r2.txt" \
    || res RB-10 "r1 and r2 identical (same graph restored)" PASS ""
  for t in t1 t2 t3; do
    v=$(grep "^$t " $WORK/r1/fp_restored.txt | grep -o 'dup_ids=[0-9]*' | head -1)
    [ "$v" = dup_ids=0 ] && res RB-10 "r1 vec_aux_verify $t" PASS "$v" || res RB-10 "r1 vec_aux_verify $t" FAIL "${v:-no output}"
  done
  grep -q "_hnsw_.*Y" <(sql r1 "SELECT name, encryption FROM information_schema.innodb_tablespaces WHERE name LIKE 'qa/percona_vec%'") \
    && res RB-10 "an encrypted aux tablespace after restore (t2)" PASS "" || res RB-10 "an encrypted aux tablespace after restore (t2)" FAIL ""
  sql r1 "CHECK TABLE qa.t1, qa.t2, qa.t3" > $R/r1_check_table.txt 2>&1
  grep -qvi 'status.OK' $R/r1_check_table.txt && res RB-10 "CHECK TABLE on r1" FAIL "see r1_check_table.txt" || res RB-10 "CHECK TABLE on r1" PASS ""
  grep -iE 'rebuild|corrupt|assert' $WORK/r1/mysqld.err > $R/r1_err_hits.txt
  [ -s $R/r1_err_hits.txt ] && res RB-10 "no rebuild / corruption lines in r1 error log" FAIL "see r1_err_hits.txt" || res RB-10 "no rebuild / corruption lines in r1 error log" PASS ""
  echo "source baseline:"; grep selftop1 $WORK/src/fp_base.txt; echo "r1:"; grep selftop1 $WORK/r1/fp_restored.txt
  res RB-10 "own-vector misses r1 vs source" INFO "$(grep 'selftop1 t1' $WORK/r1/fp_restored.txt | grep -o 'misses [0-9]*') (source $(grep 'selftop1 t1' $WORK/src/fp_base.txt | grep -o 'misses [0-9]*'))"

  # Label counter: not behind the labels already in the aux.
  {
    echo "-- MAX(percona_vec_aux_id) (if the hidden column can be selected)"
    sql r1 "SELECT MAX(percona_vec_aux_id) FROM qa.t1" 2>&1
    echo "-- vec_aux_dump header (max_id)"
    sql r1 "SET SESSION innodb_interpreter = 'vec_aux_dump qa/t1'; SELECT @@session.innodb_interpreter_output" | head -c 300; echo
    echo "-- vec_next_id"
    sql r1 "SET SESSION innodb_interpreter = 'vec_next_id qa/t1'; SELECT @@session.innodb_interpreter_output"
  } > $R/r1_label_counter.txt 2>&1
  sql r1 "INSERT INTO qa.t1 VALUES (9000001, STRING_TO_VECTOR('[777777,0,0,0]'), 0)"
  got=$(sql r1 "SELECT id FROM qa.t1 ORDER BY DISTANCE(v, STRING_TO_VECTOR('[777777,0,0,0]'), 'EUCLIDEAN') LIMIT 1")
  ver=$(sql r1 "SET SESSION innodb_interpreter = 'vec_aux_verify qa/t1'; SELECT @@session.innodb_interpreter_output")
  echo "after the insert: top-1 $got; $ver" >> $R/r1_label_counter.txt
  [ "$got" = 9000001 ] && echo "$ver" | grep -q 'dup_ids=0 ' && res RB-10 "new row after restore: found, no duplicate label" PASS "" \
    || res RB-10 "new row after restore: found, no duplicate label" FAIL "top-1 $got; see r1_label_counter.txt"
  res RB-10 "label counter vs highest label" CHECK "compare the lines in r1_label_counter.txt"
  rb_stop r1; rb_start r1
  got=$(sql r1 "SELECT id FROM qa.t1 ORDER BY DISTANCE(v, STRING_TO_VECTOR('[777777,0,0,0]'), 'EUCLIDEAN') LIMIT 1")
  t2n=$(sql r1 "SELECT COUNT(*) FROM qa.t2 FORCE INDEX (vk)" 2>&1)
  t2a=$(sql r1 "SELECT id FROM qa.t2 ORDER BY DISTANCE(v, STRING_TO_VECTOR('[500,0,0,0]'), 'EUCLIDEAN') LIMIT 1" 2>&1)
  [ "$got" = 9000001 ] && res RB-10 "r1 after restart: new row still found" PASS "" || res RB-10 "r1 after restart: new row still found" FAIL "got $got"
  [ -n "$t2a" ] && ! echo "$t2a" | grep -q ERROR && res RB-10 "r1 after restart: encrypted t2 searchable" PASS "rows $t2n, top-1 for [500] $t2a" \
    || res RB-10 "r1 after restart: encrypted t2 searchable" FAIL "$t2a"
  for r in r1 r2; do cp $WORK/$r/mysqld.err $R/${r}_mysqld.err; rb_stop $r; done

  step "RB-10.5 full-only restore"
  pxb --defaults-file=$WORK/bk/full_only/backup-my.cnf --prepare --target-dir=$WORK/bk/full_only $KR > $R/prep_full_only.log 2>&1
  if restore r3 $WORK/bk/full_only $KR; then
    rb_fingerprint r3 full_only; keep $WORK/r3/fp_full_only.txt
    bad=$(grep -E '^t[123] ' $WORK/r3/fp_full_only.txt | grep 'nodes=' | grep -vc 'dup_ids=0 ')
    [ "$bad" = 0 ] && res RB-10 "full-only restore: vec_aux_verify clean" PASS "" || res RB-10 "full-only restore: vec_aux_verify clean" FAIL "see fp_full_only.txt"
    cp $WORK/r3/mysqld.err $R/r3_mysqld.err; rb_stop r3
  else
    res RB-10 "full-only restore starts" FAIL "see copyback_r3.log"
  fi
else
  step "RB-10 fallback: --transition-key (keyring option did not work)"
  pxb --defaults-file=$WORK/src/my.cnf --backup --user=root --socket=$(sock_of src) --target-dir=$WORK/bk/full_tk --transition-key=rbtk > $R/bk_full_tk.log 2>&1
  pxb --defaults-file=$WORK/bk/full_tk/backup-my.cnf --prepare --target-dir=$WORK/bk/full_tk --transition-key=rbtk > $R/prep_tk.log 2>&1
  if grep -q 'completed OK!' $R/prep_tk.log; then
    res RB-10 "prepare with --transition-key" PASS "full backup only, no incremental"
    mkdir -p $WORK/r1tk/kr
    echo "{ \"path\": \"$WORK/r1tk/keyring\", \"read_only\": false }" > $WORK/r1tk/kr/component_keyring_file.cnf
    KRR=; [ -n "$KROPT" ] && KRR="$KROPT=$WORK/r1tk/kr/component_keyring_file.cnf"
    rm -rf $WORK/r1tk/data; rb_cnf r1tk
    pxb --defaults-file=$WORK/r1tk/my.cnf --copy-back --target-dir=$WORK/bk/full_tk --datadir=$(dd_of r1tk) --transition-key=rbtk --generate-new-master-key $KRR > $R/copyback_r1tk.log 2>&1
    rb_keyring_files r1tk
    if rb_start r1tk; then
      rb_fingerprint r1tk restored; keep $WORK/r1tk/fp_restored.txt
      res RB-10 "restore with --transition-key starts" PASS "check fp_restored.txt like r1"
      cp $WORK/r1tk/mysqld.err $R/r1tk_mysqld.err; rb_stop r1tk
    else
      res RB-10 "restore with --transition-key starts" FAIL "see copyback_r1tk.log"
    fi
  else
    res RB-10 "prepare with --transition-key" FAIL "see prep_tk.log; RB-10 restores not run"
  fi
fi

fi
# ---------------------------------------------------------------- RB-11
if want 11; then
step "RB-11.1 partial backup by table name"
pxb --defaults-file=$WORK/src/my.cnf --backup --user=root --socket=$(sock_of src) --tables='^qa[.]t1$' --target-dir=$WORK/bk/part_t1 > $R/bk_part_t1.log 2>&1
pxb --defaults-file=$WORK/src/my.cnf --backup --user=root --socket=$(sock_of src) --tables='^qa[.](t1|percona_vec_hnsw_.*)$' --target-dir=$WORK/bk/part_t1_aux > $R/bk_part_t1_aux.log 2>&1
for b in part_t1 part_t1_aux; do
  pxb --defaults-file=$WORK/bk/$b/backup-my.cnf --prepare --export --target-dir=$WORK/bk/$b $KR > $R/prep_$b.log 2>&1
  ls -la $WORK/bk/$b/qa/ > $R/ls_${b}_qa.txt 2>&1
  aux=$(ls $WORK/bk/$b/qa/ 2>/dev/null | grep -c '^percona_vec_hnsw_.*\.ibd$')
  cfg=$(ls $WORK/bk/$b/qa/ 2>/dev/null | grep '\.cfg$' | sed 's/[0-9a-f]\{16\}_[0-9a-f]\{16\}/<id>/' | tr '\n' ' ')
  res RB-11 "$b: aux .ibd in backup / .cfg written" INFO "aux files $aux; cfg: ${cfg:-none}"
done

step "RB-11.2 import is refused"
rb_init imp && rb_start imp
{
  echo "== (a) target with the vector index: DISCARD"
  sql imp "CREATE DATABASE qa"
  sql imp "CREATE TABLE qa.t1 (id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL, c INT, VECTOR KEY vk (v) TYPE hnsw (M = 16))"
  sql imp "ALTER TABLE qa.t1 DISCARD TABLESPACE"; echo "exit $?"
  sql imp "SELECT COUNT(*) FROM qa.t1"
} > $R/rb11_import_a.txt 2>&1
grep -q '^exit 0' $R/rb11_import_a.txt && res RB-11 "(a) DISCARD refused when the target has a vector index" FAIL "DISCARD accepted" \
  || res RB-11 "(a) DISCARD refused when the target has a vector index" PASS "$(grep ERROR $R/rb11_import_a.txt | head -1 | cut -c1-90)"
{
  echo "== (b) target without the vector index: IMPORT of the exported t1"
  sql imp "DROP TABLE qa.t1"
  sql imp "CREATE TABLE qa.t1 (id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL, c INT)"
  sql imp "ALTER TABLE qa.t1 DISCARD TABLESPACE"; echo "discard exit $?"
  cp $WORK/bk/part_t1_aux/qa/t1.ibd $WORK/bk/part_t1_aux/qa/t1.cfg $(dd_of imp)/qa/ ; echo "copied: $(ls $(dd_of imp)/qa/)"
  sql imp "ALTER TABLE qa.t1 IMPORT TABLESPACE"; echo "exit $?"
  sqlv imp "SHOW WARNINGS"
  sql imp "SHOW CREATE TABLE qa.t1"
  sql imp "SELECT COUNT(*) FROM qa.t1"
  sql imp "DROP TABLE qa.t1"; echo "files left in qa/ after DROP: $(ls $(dd_of imp)/qa/ | tr '\n' ' ')"
} > $R/rb11_import_b.txt 2>&1
grep -q '^exit 0' $R/rb11_import_b.txt && res RB-11 "(b) IMPORT refused into a table without the index" FAIL "IMPORT accepted: rows with labels the counter does not know (design s18)" \
  || res RB-11 "(b) IMPORT refused into a table without the index" PASS "$(grep ERROR $R/rb11_import_b.txt | head -1 | cut -c1-90)"
grep -iE 'assert|signal|corrupt' $WORK/imp/mysqld.err > $R/imp_err_hits.txt
[ -s $R/imp_err_hits.txt ] && res RB-11 "no crash / corruption in the import server log" FAIL "see imp_err_hits.txt" || res RB-11 "no crash / corruption in the import server log" PASS ""
cp $WORK/imp/mysqld.err $R/imp_mysqld.err; rb_stop imp

step "RB-11.3 FLUSH TABLES ... FOR EXPORT on the source"
{
  sqlv src "FLUSH TABLES qa.t1 FOR EXPORT; SHOW WARNINGS; SELECT SLEEP(1); UNLOCK TABLES"; echo "exit $?"
  echo "cfg files left: $(ls $(dd_of src)/qa/*.cfg 2>/dev/null)"
  sql src "INSERT INTO qa.t1 VALUES (9100001, STRING_TO_VECTOR('[888888,0,0,0]'), 0)"; echo "insert after UNLOCK exit $?"
  sql src "DELETE FROM qa.t1 WHERE id = 9100001"
} > $R/rb11_flush_export.txt 2>&1
res RB-11 "FLUSH FOR EXPORT: warning only, writes continue" CHECK "see rb11_flush_export.txt"

fi
# ---------------------------------------------------------------- RB-12
if want 12; then
step "RB-12 baseline"
rb_fingerprint src before_dump; keep $WORK/src/fp_before_dump.txt
D=$WORK/dump; mkdir -p $D
cmp_fp() {    # cmp_fp <inst> <label> <case>: counts, checksums, definitions, verify vs the source
  local f=$WORK/$1/fp_$2.txt
  cp $f $R/fp_${1}_$2.txt
  diff <(sed -n '/^-- rows/,/^-- aux/p' $WORK/src/fp_before_dump.txt) <(sed -n '/^-- rows/,/^-- aux/p' $f) > $R/diff_src_$1.txt
  [ -s $R/diff_src_$1.txt ] && res RB-12 "$3: rows, vector checksums, DDL equal the source" FAIL "see diff_src_$1.txt" \
    || res RB-12 "$3: rows, vector checksums, DDL equal the source" PASS ""
  local bad=$(grep -E '^t[123] .*nodes=' $f | grep -vc 'dup_ids=0 ')
  [ "$bad" = 0 ] && res RB-12 "$3: vec_aux_verify clean" PASS "" || res RB-12 "$3: vec_aux_verify clean" FAIL "see fp_${1}_$2.txt"
  res RB-12 "$3: own-vector misses t1 / t3" INFO "$(grep selftop1 $f | grep -o 'misses [0-9]*' | tr '\n' ' ')(source $(grep selftop1 $WORK/src/fp_before_dump.txt | grep -o 'misses [0-9]*' | tr '\n' ' '))"
  # ANN query set: first id of each line the same as on the source
  paste <(sed -n '/^-- ANN/,/^after/p' $WORK/src/fp_before_dump.txt | grep ': ') <(sed -n '/^-- ANN/,/^after/p' $f | grep ': ') |
    awk -F'\t' '{ split($1, a, ": "); split($2, b, ": "); split(a[2], x, ","); split(b[2], y, ","); n++; if (x[1] == y[1]) s++ } END { print s + 0, n + 0 }' > $R/ann_$1.txt
  read same total < $R/ann_$1.txt
  [ "$same" = "$total" ] && res RB-12 "$3: ANN top-1 same as source" PASS "$same of $total" || res RB-12 "$3: ANN top-1 same as source" CHECK "$same of $total"
}

step "RB-12.1 mysqldump"
$BASE/bin/mysqldump -uroot -S $(sock_of src) --single-transaction --set-gtid-purged=OFF --databases qa > $D/qa.sql 2> $R/mysqldump.err
$BASE/bin/mysqldump -uroot -S $(sock_of src) --single-transaction --set-gtid-purged=OFF --hex-blob --databases qa > $D/qa_hex.sql 2>> $R/mysqldump.err
n=$(cat $D/qa.sql $D/qa_hex.sql | grep -c percona_vec)
[ "$n" = 0 ] && res RB-12 "mysqldump: no hidden column / aux in the dumps" PASS "" || res RB-12 "mysqldump: no hidden column / aux in the dumps" FAIL "$n lines"
grep -iE 'VECTOR KEY|ENCRYPTION' $D/qa.sql > $R/mysqldump_ddl.txt
[ "$(grep -c 'VECTOR KEY' $R/mysqldump_ddl.txt)" = 3 ] && res RB-12 "mysqldump: 3 vector keys in the DDL" PASS "parameters in mysqldump_ddl.txt" \
  || res RB-12 "mysqldump: 3 vector keys in the DDL" FAIL "see mysqldump_ddl.txt"
for f in qa qa_hex; do
  rb_init ld_$f && rb_start ld_$f
  s0=$(date +%s); $BASE/bin/mysql -uroot -S $(sock_of ld_$f) < $D/$f.sql > $R/reload_$f.log 2>&1; rc=$?
  res RB-12 "mysqldump $f: reload" "$([ $rc = 0 ] && echo PASS || echo FAIL)" "$(( $(date +%s) - s0 )) s"
  rb_fingerprint ld_$f reload; cmp_fp ld_$f reload "mysqldump $f"
  rb_stop ld_$f
done

step "RB-12.2 MySQL Shell dump and load"
if has_mysqlsh; then
  SH="$MYSQLSH --socket=$(sock_of src) --user=root --password= --js"
  $SH -e "util.dumpSchemas(['qa'], '$D/sh_qa', {threads: 4})" > $R/sh_dump.log 2>&1
  [ $? = 0 ] && res RB-12 "mysqlsh dumpSchemas" PASS "" || res RB-12 "mysqlsh dumpSchemas" FAIL "see sh_dump.log"
  n=$(grep -rl percona_vec $D/sh_qa 2>/dev/null | wc -l)
  [ "$n" = 0 ] && res RB-12 "mysqlsh dump: no hidden column / aux" PASS "" || res RB-12 "mysqlsh dump: no hidden column / aux" FAIL "$n files"
  grep -hiE 'VECTOR KEY|ENCRYPTION' $D/sh_qa/qa@t*.sql > $R/sh_dump_ddl.txt 2>&1
  for mode in fulltext off all; do
    rb_init sh_$mode && rb_start sh_$mode
    s0=$(date +%s)
    $MYSQLSH --socket=$(sock_of sh_$mode) --user=root --password= --js -e \
      "util.loadDump('$D/sh_qa', {threads: 4, deferTableIndexes: '$mode', resetProgress: true})" > $R/sh_load_$mode.log 2>&1
    rc=$?
    res RB-12 "mysqlsh load deferTableIndexes=$mode" "$([ $rc = 0 ] && echo PASS || echo FAIL)" "$(( $(date +%s) - s0 )) s"
    grep -iE 'alter table|vector|index' $R/sh_load_$mode.log | head -20 > $R/sh_load_${mode}_index_lines.txt
    rb_fingerprint sh_$mode reload; cmp_fp sh_$mode reload "mysqlsh $mode"
    rb_stop sh_$mode
  done
  if [ "${EXTRA:-0}" = 1 ]; then
    $SH -e "util.dumpInstance('$D/sh_inst', {threads: 4})" > $R/sh_dump_inst.log 2>&1
    $SH -e "util.dumpTables('qa', ['t1', 't2', 't3'], '$D/sh_t1')" > $R/sh_dump_tables.log 2>&1
    for x in inst t1; do
      rb_init sh_$x && rb_start sh_$x
      [ $x = t1 ] && sql sh_$x "CREATE DATABASE qa"
      opt="{threads: 4, resetProgress: true}"; [ $x = t1 ] && opt="{threads: 4, resetProgress: true, schema: 'qa'}"
      $MYSQLSH --socket=$(sock_of sh_$x) --user=root --password= --js -e "util.loadDump('$D/sh_$x', $opt)" > $R/sh_load_$x.log 2>&1
      rb_fingerprint sh_$x reload; cmp_fp sh_$x reload "mysqlsh dump$x"
      rb_stop sh_$x
    done
  fi
else
  res RB-12 "MySQL Shell dump and load" SKIP "MYSQLSH not set or not runnable"
fi

fi
# ---------------------------------------------------------------- collect
step "collect"
cp $WORK/src/mysqld.err $R/src_mysqld.err
for n in ld_qa ld_qa_hex sh_fulltext sh_off sh_all sh_inst sh_t1; do
  [ -f $WORK/$n/mysqld.err ] && cp $WORK/$n/mysqld.err $R/${n}_mysqld.err
done
rb_stop src
echo; echo "===== summary"; cat $S
echo; echo "FAIL: $(grep -c ' FAIL ' $S)  CHECK: $(grep -c ' CHECK ' $S)  PASS: $(grep -c ' PASS ' $S)"
cd $WORK && rm -f ~/rb_results.zip && zip -qr ~/rb_results.zip results && ls -l ~/rb_results.zip
echo "$(date) done"
