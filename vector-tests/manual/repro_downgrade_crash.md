<!-- Copyright (c) 2026 Percona LLC. GPL-2, see the LICENSE file at the root of the repository. -->

# Runbook: reproduce the downgrade crash (9.7.2-2 with HNSW → 9.7.1-1)

## What it shows
A datadir that contains a table with an HNSW vector index is opened in place by
Percona Server 9.7.1-1 (a supported same-LTS downgrade). 9.7.1-1 starts, but it
reads the vector index as an ordinary B-tree prefix index (`KEY vk (v(1))`)
whose root page is `FIL_NULL` (4294967295):

| Case | Statement on 9.7.1-1 | Result |
|---|---|---|
| A | `SELECT COUNT(*) FROM test.vold` | assertion `fil0fil.cc:7486`, signal 6 |
| B | `CHECK TABLE test.vold` | "Apparent corruption … index `PRIMARY`", then the same assertion |
| C | `INSERT INTO test.vold …` | the same assertion; **every later start of 9.7.1-1 asserts in recovery rollback** (`row_undo_ins_remove_sec`), so the datadir cannot be opened |
| D (control) | the same table after `DROP INDEX vk` on the new build | 9.7.1-1 opens it, data identical |

Seen on 2026-11-05: new build `9.7.2-2-debug` (percona-server 9.7, c6af080),
old build Percona Server `9.7.1-1` release tarball (Revision 67b170e6), Ubuntu x86_64.

## 0. Prerequisites
- NEW: a 9.7 build with the HNSW vector index (the release build; the debug build works too). `$REL` below is its install directory.
- OLD: Percona Server 9.7.1-1 binary tarball, unpacked:
  ```bash
  cd ~
  wget https://downloads.percona.com/downloads/Percona-Server-9.7/Percona-Server-9.7.1-1/binary/tarball/Percona-Server-9.7.1-1-Linux.x86_64.glibc2.28.tar.gz
  mkdir -p ~/Percona-Server-9.7.1-1
  tar xzf Percona-Server-9.7.1-1-Linux.x86_64.glibc2.28.tar.gz -C ~/Percona-Server-9.7.1-1 --strip-components=1
  ```
- About 2 GB free disk, ports 3601/3602 free.

## 1. Settings and helpers (paste into one shell)
`--no-defaults` keeps any system `my.cnf` out of the way.

```bash
NEW=$REL                       # the release build's install directory
OLD=~/Percona-Server-9.7.1-1
W=~/dgrepro; rm -rf $W; mkdir -p $W

srv() {   # srv <basedir> <datadir> <port>: start mysqld in the background
  $1/bin/mysqld --no-defaults --basedir=$1 --datadir=$2 --port=$3 \
    --socket=$2.sock --mysqlx=OFF --log-error=$2.err --pid-file=$2.pid \
    --innodb-buffer-pool-size=256M > /dev/null 2>&1 &
  for i in $(seq 1 60); do $1/bin/mysqladmin -uroot -S $2.sock ping >/dev/null 2>&1 && return 0; sleep 1; done
  echo "mysqld did not come up; see $2.err"; return 1
}
cli()  { $1/bin/mysql -uroot -S $2.sock "${@:4}" -e "$3"; }       # cli <basedir> <datadir> "<sql>" [client options]
slow_stop() {                                                      # slow_stop <basedir> <datadir>
  cli $1 $2 "SET GLOBAL innodb_fast_shutdown = 0"
  $1/bin/mysqladmin -uroot -S $2.sock shutdown
  while [ -f $2.pid ]; do sleep 1; done          # wait for the slow shutdown to finish
}
```

## 2. Create the datadir with the NEW build
```bash
$NEW/bin/mysqld --no-defaults --basedir=$NEW --datadir=$W/new --initialize-insecure
srv $NEW $W/new 3601
cli $NEW $W/new "
  CREATE DATABASE test;
  CREATE TABLE test.vold (id BIGINT UNSIGNED PRIMARY KEY, v VECTOR(4) NOT NULL);
  SET SESSION cte_max_recursion_depth = 10000;
  INSERT INTO test.vold WITH RECURSIVE s(n) AS (SELECT 1 UNION ALL SELECT n + 1 FROM s WHERE n < 1000)
    SELECT n, STRING_TO_VECTOR(CONCAT('[', n, ',0,0,0]')) FROM s;
  ALTER TABLE test.vold ADD VECTOR KEY vk (v) TYPE hnsw (M = 16);
  CREATE TABLE test.plain (id INT PRIMARY KEY, c INT);
  INSERT INTO test.plain SELECT id, id FROM test.vold;
  SELECT id FROM test.vold ORDER BY DISTANCE(v, STRING_TO_VECTOR('[500,0,0,0]'), 'EUCLIDEAN') LIMIT 1;"
slow_stop $NEW $W/new
ls $W/new/test/          # vold.ibd, plain.ibd and percona_vec_hnsw_<id>_<id>.ibd
```
The query returns `500`. Keep `$W/new` untouched; every case below works on a copy.

## 3. Case A: SELECT COUNT(*) crashes 9.7.1-1
```bash
cp -a $W/new $W/a
srv $OLD $W/a 3602
grep -E 'downgrade|ready for connections' $W/a.err      # "Server downgrade from '90702' to '90701' completed"
cli $OLD $W/a "SHOW CREATE TABLE test.vold\G"           # shows: KEY `vk` (`v`(1))
cli $OLD $W/a "SHOW INDEX FROM test.vold"               # vk: Index_type SE_SPECIFIC, Sub_part 1
cli $OLD $W/a "SELECT v FROM test.vold WHERE id = 5"    # works (primary key)
cli $OLD $W/a "SELECT COUNT(*) FROM test.vold FORCE INDEX (PRIMARY)"   # works: 1000
cli $OLD $W/a "SELECT COUNT(*) FROM test.vold"          # ERROR 2013: Lost connection
grep -A3 'outside the tablespace bounds' $W/a.err | head -5
```
Expected in `a.err`:
```
[ERROR] [MY-012153] [InnoDB] Trying to access page number 4294967295 in space <N>, space name test/vold, which is outside the tablespace bounds. ...
[ERROR] [MY-012154] [InnoDB] Server exits.
[ERROR] [MY-013183] [InnoDB] Assertion failure: fil0fil.cc:7486 thread ...
mysqld got signal 6 ;
 #3 fil_report_invalid_page_access_low ... fil0fil.cc:7486
 #12 btr_cur_open_at_index_side ... btr0cur.cc:2000
 #16 ha_innobase::index_first ... ha_innodb.cc:11476
 #18 handler::records_from_index ... handler.cc:3491
Query (...): SELECT COUNT(*) FROM test.vold
```
9.7.1-1 restarts after case A (`srv $OLD $W/a 3602` works again); the crash
repeats on the same query.

## 4. Case B: CHECK TABLE
```bash
$OLD/bin/mysqladmin -uroot -S $W/a.sock shutdown 2>/dev/null; sleep 3
rm -rf $W/b*; cp -a $W/new $W/b
srv $OLD $W/b 3602
cli $OLD $W/b "CHECK TABLE test.vold"                  # ERROR 2013
grep -E 'Apparent corruption|Summed data size|Assertion' $W/b.err
```
Expected: before the assertion, InnoDB reports
`Summed data size 12685, returned by func 15045` and
`Apparent corruption in space <N> page 5 index PRIMARY` (pages 5, 6, 8, 9), then
`Assertion failure: fil0fil.cc:7486`; the query line is `CHECK TABLE test.vold`.

## 5. Case C: INSERT, then 9.7.1-1 cannot start again
```bash
rm -rf $W/c*; cp -a $W/new $W/c
srv $OLD $W/c 3602
cli $OLD $W/c "INSERT INTO test.vold VALUES (5001, STRING_TO_VECTOR('[5001,0,0,0]'))"   # ERROR 2013
sleep 3
srv $OLD $W/c 3602; sleep 10                            # may answer ping briefly ...
$OLD/bin/mysqladmin -uroot -S $W/c.sock ping            # ... then it is gone
grep -c 'Assertion failure: fil0fil.cc:7486' $W/c.err   # one more per start attempt
grep -E 'row_undo_ins_remove_sec|trx_rollback_or_clean_recovered' $W/c.err | tail -2
```
Expected: the first crash is in the INSERT (query line in the log). On every
restart, recovery rolls the insert back, `row_undo_ins_remove_sec` searches the
`vk` "B-tree", page 4294967295 is read and the same assertion fires
(`Query (0): Connection ID (thread ID): 0`, stack through
`trx_recovery_rollback_thread`). Repeat the start a few times: it never stays up.

Keep this crash-looping datadir: the recovery paths in section 8 start from
copies of it.
```bash
pkill -f "datadir=$W/c " ; sleep 2
cp -a $W/c $W/c_keep                                    # never start a server on c_keep itself
```

## 6. Case D (control): drop the vector index first
```bash
rm -rf $W/d*; cp -a $W/new $W/d
srv $NEW $W/d 3601
cli $NEW $W/d "ALTER TABLE test.vold DROP INDEX vk;
               SELECT COUNT(*), SUM(CRC32(VECTOR_TO_STRING(v))) FROM test.vold"
slow_stop $NEW $W/d
ls $W/d/test/                                           # no percona_vec_hnsw_* file left
srv $OLD $W/d 3602
cli $OLD $W/d "SELECT COUNT(*), SUM(CRC32(VECTOR_TO_STRING(v))) FROM test.vold;
               CHECK TABLE test.vold;
               INSERT INTO test.vold VALUES (5001, STRING_TO_VECTOR('[5001,0,0,0]'));"
$OLD/bin/mysqladmin -uroot -S $W/d.sock shutdown
```
Expected: same count and checksum on both servers, CHECK TABLE OK, the INSERT works.

## 7. What to attach to the ticket
- `$W/a.err`, `$W/b.err`, `$W/c.err` (stacks, query lines, the restart loop).
- The `SHOW CREATE TABLE` and `SHOW INDEX` output from case A.
- Versions: `$NEW/bin/mysqld --version`, `$OLD/bin/mysqld --version`.
- The results table from section 8 (recovery paths).

## 8. Recovery paths to verify
The developer's rule is "drop all vector indexes, then downgrade". These paths
cover a user who did not, and a user who did it carelessly. Each one starts
from a fresh copy; record the outcome in the table at the end.

Two more helpers:
```bash
crashlog() { grep -E 'Assertion failure|signal [0-9]|Apparent corruption' $1.err | tail -3; }   # crashlog <datadir>
kill9()    { kill -9 $(cat $1.pid); while [ -f $1.pid ] && kill -0 $(cat $1.pid) 2>/dev/null; do sleep 1; done; }
idxcmp() {   # idxcmp <basedir> <datadir>: index top 10 vs exact top 10 for a few vectors (works on release builds)
  for x in 3 250 500.5 777 999; do
    a=$(cli $1 $2 "SELECT GROUP_CONCAT(id ORDER BY id) FROM (SELECT id FROM test.vold FORCE INDEX (vk) ORDER BY DISTANCE(v, STRING_TO_VECTOR('[$x,0,0,0]'), 'EUCLIDEAN') LIMIT 10) t" -N)
    b=$(cli $1 $2 "SELECT GROUP_CONCAT(id ORDER BY id) FROM (SELECT id FROM test.vold IGNORE INDEX (vk) ORDER BY DISTANCE(v, STRING_TO_VECTOR('[$x,0,0,0]'), 'EUCLIDEAN') LIMIT 10) t" -N)
    [ "$a" = "$b" ] && echo "[$x] same" || echo "[$x] DIFFERENT: index $a / exact $b"
  done
  cli $1 $2 "EXPLAIN FORMAT=TREE SELECT id FROM test.vold ORDER BY DISTANCE(v, STRING_TO_VECTOR('[5,0,0,0]'), 'EUCLIDEAN') LIMIT 5" -N | grep -io 'vector index search[^(]*'
}
```
All checks below work on release builds. `idxcmp` takes the place of the debug-only
`vec_aux_verify`: the index must give the same top 10 as the exact search, and the
plan must use it.

### R1. Old server crashed on a SELECT (case A): go back to the new version
```bash
rm -rf $W/r1*; cp -a $W/new $W/r1
srv $OLD $W/r1 3602
cli $OLD $W/r1 "SELECT COUNT(*) FROM test.vold"          # crashes, as in case A
sleep 3
srv $NEW $W/r1 3601                                      # back to the new version
grep -E 'upgrade|\[ERROR\]' $W/r1.err | tail -5
cli $NEW $W/r1 "SELECT COUNT(*) FROM test.vold;
  SELECT id FROM test.vold ORDER BY DISTANCE(v, STRING_TO_VECTOR('[500,0,0,0]'), 'EUCLIDEAN') LIMIT 1;
  CHECK TABLE test.vold;"
idxcmp $NEW $W/r1
cli $NEW $W/r1 "ALTER TABLE test.vold DROP INDEX vk"
slow_stop $NEW $W/r1
srv $OLD $W/r1 3602 && cli $OLD $W/r1 "SELECT COUNT(*) FROM test.vold; CHECK TABLE test.vold"
$OLD/bin/mysqladmin -uroot -S $W/r1.sock shutdown
```
Expected: the new version starts. Count 1000, the search returns 500,
`idxcmp` shows "same" for every vector and "Vector index search", and CHECK TABLE is OK. After the
drop, the old server opens the table cleanly. **Record:** each of these, plus
any `[ERROR]` in `r1.err` from the new server's start.

### R2. Old server cannot start after the INSERT crash (case C): go back to the new version
```bash
rm -rf $W/r2*; cp -a $W/c_keep $W/r2
srv $NEW $W/r2 3601
grep -iE 'rollback|rolled back|\[ERROR\]|Assertion' $W/r2.err | tail -8
cli $NEW $W/r2 "SELECT COUNT(*), MAX(id) FROM test.vold;
  SELECT COUNT(*) FROM test.vold WHERE id = 5001;
  CHECK TABLE test.vold;
  SELECT id FROM test.vold ORDER BY DISTANCE(v, STRING_TO_VECTOR('[999,0,0,0]'), 'EUCLIDEAN') LIMIT 1;"
idxcmp $NEW $W/r2
cli $NEW $W/r2 "ALTER TABLE test.vold DROP INDEX vk"
slow_stop $NEW $W/r2
srv $OLD $W/r2 3602 && cli $OLD $W/r2 "SELECT COUNT(*) FROM test.vold; CHECK TABLE test.vold;
  INSERT INTO test.vold VALUES (5001, STRING_TO_VECTOR('[5001,0,0,0]'))"
$OLD/bin/mysqladmin -uroot -S $W/r2.sock shutdown
```
This is the main question for the developer: can the new version roll back an
undo record written by the old server (the base row inserted, nothing written to
the vector index)?
Expected: the new version starts and rolls the transaction back. Count 1000, no
row 5001, `idxcmp` all "same", CHECK TABLE OK, the search
returns 999. After the drop, the old server works, including the INSERT.
**Record:** each of these. A crash, assertion or corruption message is a bug.

### R3. The new version is not available: innodb_force_recovery on the old server
```bash
rm -rf $W/r3*; cp -a $W/c_keep $W/r3
for lvl in 3 4 6; do
  echo "== innodb_force_recovery=$lvl"
  $OLD/bin/mysqld --no-defaults --basedir=$OLD --datadir=$W/r3 --port=3602 --socket=$W/r3.sock \
    --mysqlx=OFF --log-error=$W/r3.err --pid-file=$W/r3.pid --innodb-buffer-pool-size=256M \
    --innodb-force-recovery=$lvl > /dev/null 2>&1 &
  sleep 15
  if $OLD/bin/mysqladmin -uroot -S $W/r3.sock ping 2>/dev/null; then
    cli $OLD $W/r3 "SELECT COUNT(*) FROM test.vold FORCE INDEX (PRIMARY);
                    SELECT COUNT(*) FROM test.vold WHERE id = 5001"
    $OLD/bin/mysqldump -uroot -S $W/r3.sock --set-gtid-purged=OFF test vold > $W/r3_vold_$lvl.sql 2>&1; echo "dump exit $?"
    cli $OLD $W/r3 "ALTER TABLE test.vold DROP INDEX vk"; echo "drop index exit $?"
    $OLD/bin/mysqladmin -uroot -S $W/r3.sock shutdown; sleep 5
    break
  else
    echo "did not stay up"; crashlog $W/r3
  fi
done
srv $OLD $W/r3 3602 && cli $OLD $W/r3 "SELECT COUNT(*) FROM test.vold; CHECK TABLE test.vold"   # normal start afterwards?
ls $W/r3/test/
$OLD/bin/mysqladmin -uroot -S $W/r3.sock shutdown
```
Expected: level 3 (no rollback) lets the old server stay up, and the primary-key
reads and mysqldump work. **Record:**
- the lowest level that stays up;
- whether row 5001 is visible;
- whether the dump completes, which gives a logical-dump escape route;
- whether DROP INDEX is allowed at that level;
- whether a normal start then works;
- whether a `percona_vec_hnsw_*.ibd` file is left in `test/`.

### R4. DROP INDEX on the old server (no crash before)
The index is dropped after the downgrade, by a user who noticed too late.
```bash
rm -rf $W/r4*; cp -a $W/new $W/r4
srv $OLD $W/r4 3602
cli $OLD $W/r4 "ALTER TABLE test.vold DROP INDEX vk"; echo "exit $?"
cli $OLD $W/r4 "SHOW CREATE TABLE test.vold\G
  SELECT COUNT(*) FROM test.vold; CHECK TABLE test.vold;
  SELECT name FROM information_schema.innodb_tables WHERE name LIKE 'test/%';
  INSERT INTO test.vold VALUES (5001, STRING_TO_VECTOR('[5001,0,0,0]'))"
ls $W/r4/test/                                           # orphan percona_vec_hnsw_*.ibd?
$OLD/bin/mysqladmin -uroot -S $W/r4.sock shutdown; sleep 3
srv $OLD $W/r4 3602 && cli $OLD $W/r4 "SELECT COUNT(*) FROM test.vold"; $OLD/bin/mysqladmin -uroot -S $W/r4.sock shutdown; sleep 3
srv $NEW $W/r4 3601 && cli $NEW $W/r4 "SELECT COUNT(*) FROM test.vold; CHECK TABLE test.vold;
  ALTER TABLE test.vold ADD VECTOR KEY vk (v) TYPE hnsw (M = 16);
  SELECT id FROM test.vold ORDER BY DISTANCE(v, STRING_TO_VECTOR('[500,0,0,0]'), 'EUCLIDEAN') LIMIT 1"
grep -iE 'percona_vec|orphan|\[ERROR\]' $W/r4.err | tail -5
$NEW/bin/mysqladmin -uroot -S $W/r4.sock shutdown
```
**Record:**
- whether the old server's DROP INDEX works;
- whether CHECK TABLE is then OK;
- whether the aux `.ibd` and its `innodb_tables` entry are left behind;
- whether the old server restarts cleanly;
- whether the new version, started on it again, complains about the leftover aux and can add the index back (the search returns 500).

### R5. Indexes dropped, but the new server crashed instead of a slow shutdown
```bash
rm -rf $W/r5*; cp -a $W/new $W/r5
srv $NEW $W/r5 3601
cli $NEW $W/r5 "ALTER TABLE test.vold DROP INDEX vk;
  INSERT INTO test.vold VALUES (6001, STRING_TO_VECTOR('[6001,0,0,0]'))"
kill9 $W/r5                                              # no clean shutdown
ls $W/r5/test/
srv $OLD $W/r5 3602
crashlog $W/r5
cli $OLD $W/r5 "SELECT COUNT(*) FROM test.vold; SELECT COUNT(*) FROM test.vold WHERE id = 6001; CHECK TABLE test.vold"
ls $W/r5/test/
$OLD/bin/mysqladmin -uroot -S $W/r5.sock shutdown
```
Expected: the old server recovers the redo, including the aux tablespace drop
recorded in the DDL log. Count 1001, row 6001 present, CHECK TABLE OK, no aux
file left. **Record:** each of these. If this fails, the docs must say "drop,
then slow shutdown" explicitly.

### R6. The new server crashed with the indexes still present (the developer's "crash and downgrade")
```bash
rm -rf $W/r6*; cp -a $W/new $W/r6
srv $NEW $W/r6 3601
cli $NEW $W/r6 "INSERT INTO test.vold VALUES (6001, STRING_TO_VECTOR('[6001,0,0,0]'));
  UPDATE test.vold SET v = STRING_TO_VECTOR('[7,0.5,0,0]') WHERE id = 7"
kill9 $W/r6
srv $OLD $W/r6 3602; sleep 10; $OLD/bin/mysqladmin -uroot -S $W/r6.sock ping
crashlog $W/r6
$OLD/bin/mysqladmin -uroot -S $W/r6.sock shutdown 2>/dev/null; sleep 3
srv $NEW $W/r6 3601 && cli $NEW $W/r6 "SELECT COUNT(*) FROM test.vold; CHECK TABLE test.vold" && idxcmp $NEW $W/r6
$NEW/bin/mysqladmin -uroot -S $W/r6.sock shutdown
```
The developer called this case not recommended. **Record:**
- whether the old server starts at all;
- whether it hits the same assertion as XtraBackup;
- whether going back to the new version (the R1/R2 route) restores everything (count 1001, CHECK TABLE OK, `idxcmp` all "same").

### Results
| Path | Outcome | Data intact on the final server | Notes |
|---|---|---|---|
| R1 old crashed on SELECT → new | | | |
| R2 old cannot start → new rolls back | | | |
| R3 force_recovery on old (lowest level, dump, drop) | | | |
| R4 DROP INDEX on old | | | |
| R5 drop + kill -9 → old | | | |
| R6 kill -9 with indexes → old / → new | | | |

Cleanup: `pkill -f "datadir=$W" ; rm -rf $W`.

## Notes
- No sync points or debug options are needed, and every check works on release
  builds. Use release builds for anything shared with users; the run that found
  this used a debug build of the new version.
- On data like this (all vectors on one line) an index built from existing rows
  can miss a row (PS-11888). If `idxcmp` shows DIFFERENT, run it on the untouched
  `$W/new` copy too: only a difference that is not there counts.
- The table needs a single `BIGINT UNSIGNED` primary key for the vector index.
- 1000 rows is not essential: the crash comes from the index root being
  `FIL_NULL`, so a few rows are enough.
- Automated version: `run_upgrade_downgrade.sh`, step D1 (one statement per
  fresh copy, with restart and NEW-recovery checks).
