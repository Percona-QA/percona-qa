<!-- Copyright (c) 2026 Percona LLC. GPL-2, see the LICENSE file at the root of the repository. -->

# Runbook: the 13 Partial and 4 Not run cases (HNSW vector index, 9.7.4-4)

This runbook closes the cases that the Test Plan (rev 400) marks Partial or Not run. Each case has one script in this folder (`vector-tests/manual/`). The scripts write a `report.md` and zip it into your home directory; attach the zips to the test report or the Jira issue.

User-facing outcomes are measured on the **release build**: performance, memory, durability, upgrade/downgrade, table full, and the label limit. The **debug build** is used only for these:
- gdb crash points and lock holds, which need full symbols
- aux-level checks (`vec_aux_verify`, `vec_aux_dump`) on top of the release result
- MTR tests that need debug

## Scope

| Case | Plan status | What was missing | Script | Build | Time | Result |
|---|---|---|---|---|---|---|
| CR-02 | Partial | exact crash point (hook wanted) | `t_cr02_04_crashpoints.sh` | debug + release | 30-40 min (all three) | `~/cr02_04.zip` |
| CR-03 | Partial | exact crash point (hook wanted) | same | debug + release | | |
| CR-04 | Partial | exact crash point (hook wanted) | same | debug + release | | |
| CR-07 | Partial | 16 writers × 50 kills, flush 0/2 | `t_cr07_kill_load.sh` | release | 2-3 h | `~/cr07.zip` |
| CR-16 | Partial | RSS not measured | `t_cr16_dict_evict.sh` | release | ~1 h | `~/cr16.zip` |
| CR-18 | Not run | base-version datadir | `run_upgrade_downgrade.sh` | release (+ debug MTR) | 30-40 min | `~/ud_results.zip` |
| CR-19 | Partial | precondition only | `run_upgrade_downgrade.sh` + `run_recovery_paths.sh` | release | +20 min | `~/recovery_report.zip` |
| RB-10 | Not run | XtraBackup, manual | `run_rb_backup.sh` | debug | ~1.5 h (all three) | `~/rb_results.zip` |
| RB-11 | Partial | `--export` manual | same | debug | | |
| RB-12 | Partial | mysqlsh manual | same | debug | | |
| CC-02 | Partial | aux-lock half (hook wanted) | `t_cc02_aux_lockwait.sh` | debug | ~10 min | `~/cc02.zip` |
| CC-12 | Partial | 24 h soak | `t_cc12_soak.sh` | release | 24 h | `~/cc12.zip` |
| NE-04 | Not run | release build | `t_ne04_unlimited.sh` | release | 1-3 h | `~/ne04.zip` |
| NE-07 | Partial | real full disk | `t_ne07_table_full.sh` | release | ~15 min | `~/ne07.zip` |
| NE-12 | Partial | counter hook wanted | `t_ne12_label_limit.sh` | debug setup, then both | ~10 min | `~/ne12.zip` |
| NE-20 | Partial | RSS vs cap at 1M × 768 | `t_ne20_memcap.sh` | release | 2-4 h | `~/ne20.zip` |
| DDL-31 | Not run | release build | `t_ddl31_release.sh` | release + debug | ~5 min | `~/ddl31.zip` |

**Replacing the missing debug hooks with gdb.** CR-02/03/04, CC-02 and NE-12 were Partial because the branch has no debug hook at those points. On release-9.7.4-4 the vector code has only two sync points: `vec_node_row_written`, and `vec_id_record_committed`. So the scripts use gdb on the persist callbacks themselves:
- `vec_persist_update_neighbors`, `vec_persist_entry_point` and `vec_aux_update_row`: these are ordinary functions, so a breakpoint is exact.
- `Vec_label_counter::assign`: gdb raises the counter in memory.

No server code changes are needed. If the developer adds hooks later, the MTR versions of these tests (`qa_cr_02`, `qa_cc_02`, `qa_ne_12`, ...) already have a variable ready for them.

---

## 0. Prerequisites (once, about 15 minutes)

### 0.1 Builds and the kit

```bash
export REL=/path/to/release/install      # contains bin/mysqld
export DBG=/path/to/debug/install
$REL/bin/mysqld --version     # e.g. Ver 9.7.4-4
$DBG/bin/mysqld --version     # e.g. Ver 9.7.4-4-debug
cd percona-qa/vector-tests/manual
```

Every script reads `REL` and `DBG` and stops with a message when either is not set.

### 0.2 Tools

```bash
gdb --version            # needed by CR-02/03/04, CC-02, NE-12 (sudo apt-get install -y gdb)
prlimit --version        # util-linux; needed by NE-07
zip -v | head -1
```

Check that gdb sees the debug build's symbols. It should print an address for each of the four functions, not "No symbol":

```bash
gdb -q -batch -ex 'info address vec_persist_update_neighbors' -ex 'info address vec_persist_entry_point' \
    -ex 'info address vec_aux_update_row' -ex 'info address Vec_label_counter::assign' $DBG/bin/mysqld
```

Run the same command against the release `mysqld` too. If it also prints addresses, CR-02/03/04 run on the release build as well; otherwise the script records "no symbol" for release and carries on with debug.

### 0.3 Other inputs

| Needed by | What | How to check |
|---|---|---|
| CR-18 / CR-19 | Percona Server **9.7.2-2** release tarball (the real downgrade target from 9.7.4), unpacked | `~/Percona-Server-9.7.2-2/bin/mysqld --version` |
| RB-10 / RB-11 | XtraBackup 9.7.2-2 (or a build from the matching PXB branch, if the developer has one) | `$PXB --version` |
| RB-12 | MySQL Shell 26.10 (Oracle's new numbering; it supports 9.7 servers) | `$MYSQLSH --version` |
| DDL-31 | MTR in both builds' install trees | `ls $REL/mysql-test/mtr $DBG/mysql-test/mtr` |
| NE-20 | ~15 GB free disk; RAM for an 8 GB buffer pool plus about 7 GB of graph | `df -h ~; free -g` |

### 0.4 Running several scripts at once

Each script uses its own port (3731-3740) and its own work folder (`~/qa_<case>`, which is wiped at start), so two scripts never clash. However, **run CR-07, CR-16, NE-04 and NE-20 alone**: their timings and RSS figures are only meaningful on an idle host. The others can share the host.

Each script prints progress lines (`===== time step`, then one line per check) to its `.out` file. `tail -f <name>.out` shows where it is.

### 0.5 Suggested order

| Day | Run | Wall time |
|---|---|---|
| 1 morning | DDL-31 → NE-12 → CC-02 → CR-02/03/04 → NE-07 (one after another) | ~1.5 h |
| 1 afternoon | CR-18/19 (`run_upgrade_downgrade.sh`, then `run_recovery_paths.sh`) | ~1 h |
| 1 afternoon | RB-10/11/12 (`run_rb_backup.sh`) in parallel | ~1.5 h |
| 1 evening | CR-07 (alone) | 2-3 h |
| 1 night | NE-04, then CR-16 (alone, one after the other) | 2-4 h |
| 2 | NE-20 (alone) | 2-4 h |
| 2-3 | CC-12, the 24 h soak (alone if possible; it is not a timing test, but other load slows the kill cycles) | 24 h |

---

## 1. DDL-31: aux metadata in I_S on a release build

**Why it was Not run.** The test needed a release build. The MTR test `qa_ddl_31` uses no debug-only command, so it runs unchanged on both builds and must match the same recorded result.

```bash
./t_ddl31_release.sh > ddl31.out 2>&1
```

What it does:
1. Copies `../mysql-test` (the MTR tests in this kit) into each build's `mysql-test` directory.
2. Runs `./mtr --suite=percona_vector qa_ddl_31`, once per build.
3. Checks both server logs for aux-related warnings.

**Pass:**
- `qa_ddl_31` passes on both builds. Same result file means the same rows in `INNODB_TABLES`, `INNODB_INDEXES` and `INNODB_TABLESPACES`.
- No aux-related warning or error appears in the server logs.

If the release install has no `mysql-test` directory, the script says so. Rebuild or install with the MTR files (`INSTALL_MYSQLTESTDIR`), or copy `mysql-test` from the source tree.

**Test Plan:** DDL-31 → Pass (or Fail with the `.reject`, which the zip contains).

---

## 2. NE-12: label counter near 2^64 − 1

**Why it was Partial.** There was no way to set the counter.

```bash
./t_ne12_label_limit.sh > ne12.out 2>&1
```

What it does:
1. **Debug build, under gdb.** At the first `Vec_label_counter::assign()`, gdb sets the table's in-memory counter (`dict_table_t::vec_aux_autoinc_next_id`) to 2^64 − 6.
2. Two inserts take labels 2^64−5 and 2^64−4. `assign()` itself persists the counter (redo plus DD buffer), so after a clean shutdown the datadir carries the raised counter, with no gdb involved any more.
3. **Release build** on a copy of that datadir: inserts rows one by one. Labels 2^64−3, −2 and −1 should succeed; the 4th insert crosses the limit. Each outcome is recorded, then the checks run: findability, CHECK TABLE, and a restart followed by another insert.
4. **Debug build** on a second copy: the same steps.

**Expected (plan):** a clear error on exhaustion, and the counter never wraps to 0.

**Likely finding.** In the code, `id = fetch_add(1) + 1` wraps to 0 after 2^64−1:
- on debug this hits `ut_ad(id != 0)`, an assertion crash;
- on release, `vec_insert_row()` refuses label 0 with "a row reached the index with label 0" (`DB_INDEX_CORRUPT`). That is an error, but neither clear nor specific to exhaustion.

The report records the exact text. If it matches, file a low-priority bug: "Label counter exhaustion is not detected; debug asserts, release reports index corruption". Attach `ne12_release_errlog.txt` and `ne12_debug_errlog.txt`.

**Test Plan:** NE-12 → Pass if the error is clear and nothing wraps; otherwise Fail with the bug.

---

## 3. CC-02: aux lock-wait timeout, aux half

**Why it was Partial.** No hook could hold an aux-row lock.

**How the lock is held.** A graph insert commits each aux write in its own sub-transaction (`vec_ctx_step_commit`), and it holds no in-memory node lock while writing. So the only window in which an aux row lock is held is between `vec_aux_update_row()` returning and that sub-transaction's commit. gdb (`gdb_hold.py`) holds writer A in exactly that window:
- it lets `vec_aux_update_row()` return, so the X lock on one neighbour's aux row is held;
- it then runs `sleep(30)` inside A's thread;
- the rest of the server keeps running, because gdb resumes the other threads during an inferior call.

Writer B then inserts next to the same three rows, so it must rewrite that neighbour's row, and it waits on A's lock.

```bash
./t_cc02_aux_lockwait.sh > cc02.out 2>&1
```

| Round | B's setting | Checks |
|---|---|---|
| 1 | `SET SESSION innodb_lock_wait_timeout = 1` | B gets 1205 within ~1 s; B's row is absent; A completes after the hold; all rows findable; CHECK TABLE; `vec_runtime_info` shows `corrupted=0`; the retry succeeds |
| 2 | `SET GLOBAL innodb_lock_wait_timeout = 1`, only if round 1 did not time out | Tells you whether the aux sub-transaction ignores the session value |
| 3 | `BEGIN; INSERT INTO other ...; INSERT INTO t ...; COMMIT` | Only the failing statement is rolled back: the `other` row commits and B's `t` row does not |

The script then restarts the server and repeats the findability and corruption checks.

**Expected (plan):** ER_LOCK_WAIT_TIMEOUT; the base row rolled back; the graph unchanged and not corrupt; the retry succeeds.

Findings to watch for:
- B waits the full 30 s and then succeeds. The aux wait does not honour `innodb_lock_wait_timeout`, so look at round 2.
- B gets a different error, such as 1712 index corrupted.
- The runtime is marked `corrupted=1`.

Each of these is a bug. The zip includes `lock_waits_round*.txt` (`performance_schema.data_lock_waits` while B waits), which shows the lock is on the aux table.

**Test Plan:** CC-02 → Pass, or Fail with the bug. Note "aux half covered with a gdb hold; no hook needed".

---

## 4. CR-02, CR-03, CR-04: crashes inside a graph insert

**Why they were Partial.** The tests used the nearest sync point, not the exact one. The order of persist calls in an insert (`vector-common/hnsw.h`, `HNSW::insert`) is:

```
insert_cb (vec_persist_insert: node row, commit)
  -> update_neighbors_cb x N (vec_persist_update_neighbors: one commit each)
  -> update_entry_point_cb (vec_persist_entry_point: aux record 0), only when the node is on a new top layer
first node of an empty index: insert_cb -> update_entry_point_cb
```

The script starts mysqld under gdb with a breakpoint on the callback. When the breakpoint is hit, gdb SIGKILLs the server, which is the same as `kill -9` at that instruction.

```bash
./t_cr02_04_crashpoints.sh > cr02_04.out 2>&1      # BUILDS="dbg rel" by default
```

| Case | Breakpoint | Trigger | After recovery, the script checks |
|---|---|---|---|
| CR-02 | first `vec_persist_update_neighbors` | INSERT row 1000 into 50 rows; and an UPDATE of row 7's vector | row 1000 absent / row 7 keeps its old vector; all 50 rows findable; CHECK TABLE; no error lines; debug: `vec_aux_verify` shows 51 nodes (one harmless orphan) and `dup_ids=0`; 50 more inserts + restart → all findable |
| CR-03 | `vec_persist_entry_point` on a non-first insert | single INSERTs into 20 rows until one draws a new top layer (usually within a few hundred) | crashed row absent; all committed rows findable; debug: aux record 0 still names the old entry point and the crashed node sits one layer higher (the lag is bounded at 1); later inserts move record 0 up (it heals) |
| CR-04 | `vec_persist_entry_point` on the first insert | INSERT row 1 into an empty indexed table | COUNT = 0; an ANN query returns 0 rows with no error (the index loads as empty); 50 inserts → all findable; restart → all findable |

**Pass:** for every case on both builds, the server restarts and every committed row is findable. Also no NODE_LOST, no corruption, and no error lines in the log.

The zip contains each gdb log (`*.gdb`), whose `bt` proves where the kill happened.

**Test Plan:** CR-02/03/04 → Pass with the note "exact crash point via gdb breakpoint on the persist callback".

---

## 5. NE-07: tablespace full, for real

**Why it was Partial.** The case was covered only by fault injection (`vec_aux_insert_transient_fail`).

```bash
./t_ne07_table_full.sh > ne07.out 2>&1                  # METHOD=rlimit (no root needed)
METHOD=loop ./t_ne07_table_full.sh > ne07_loop.out 2>&1 # optional: real ENOSPC, needs sudo
```

**Method A (rlimit).** mysqld starts with a 64 MB file-size limit and SIGXFSZ ignored, so a data file that tries to grow past 64 MB fails with EFBIG. The system tablespaces start below 64 MB, and binary logging is off. The aux row carries the vector plus the neighbour lists, so the aux `.ibd` reaches the limit first; the report lists the file sizes so you can see which file it was. "Freeing space" means raising the limit on the running server (`prlimit --pid`).

**Method B (loop).** A 1 GB ext4 image is loop-mounted under `~/qa_ne07`, with a ballast file that leaves only about 64 MB free. This gives a true ENOSPC; freeing space means deleting the ballast. Run it if you have sudo: it is the closest to a real full disk.

Both methods run two cases:
- (1) INSERTs in batches of 200 until one fails;
- (2) ADD VECTOR KEY on a table whose base file is at about 60 % of the limit (the bulk build writes the aux).

**Pass:**
- The error is 1114 "The table 't' is full".
- The server stays up, with no corruption or assertion in the log.
- The same statement succeeds after space is freed.
- CHECK TABLE is OK, rows are findable, and they are still findable after a restart.
- Case 2 leaves no aux table behind.

If InnoDB treats EFBIG as fatal (server down), Method A cannot test this case. Record it and use Method B.

**Test Plan:** NE-07 → Pass (note which method and which file filled), or Fail with the error log.

---

## 6. CR-18 and CR-19: upgrade into 9.7.4-4, downgrade to 9.7.2-2

**Why they were incomplete.** CR-18 lacked a base datadir, and CR-19 had only the precondition. Both scripts already exist; their defaults in this kit point to the 9.7.4-4 builds. NEW is the release build, and U1's MTR runs from the debug build's `mysql-test`.

```bash
export OLD=~/Percona-Server-9.7.2-2          # the released 9.7.2-2: no HNSW index, only DISTANCE()
./run_upgrade_downgrade.sh > ud.out 2>&1      # ~/ud_results.zip
./run_recovery_paths.sh > rp.out 2>&1         # ~/recovery_report.zip
```

`run_upgrade_downgrade.sh` steps:

| Step | Checks |
|---|---|
| U0 | 9.7.2-2 refuses VECTOR KEY (it really is the base) |
| U1 | builds the base datadir from 9.7.2-2, copies it to the debug build's `mysql-test/std_data/qa_base_datadir.zip`, and runs MTR `qa_cr_18` |
| U2 | in-place 9.7.2-2 → 9.7.4-4: existing tables unchanged, no upgrade step; then a vector index works |
| D0 | control: a 9.7.4-4 datadir that never had a vector index → 9.7.2-2 |
| D1 | a datadir with a vector index → 9.7.2-2 in place. Known: the index reads as `KEY vk (v(1))`; COUNT, CHECK TABLE and INSERT crash. The developer said this is expected |
| D2 | after dropping every vector index → 9.7.2-2 opens the tables |
| D3 | logical dump: VECTOR KEY lines fail on 9.7.2-2; without them the data loads and matches |

`run_recovery_paths.sh` then repeats the recovery paths from `repro_downgrade_crash.md` §8 against the released 9.7.2-2: drop the indexes, clean shutdown, downgrade; and recovery after the INSERT crash. Earlier runs verified these against 9.7.1-1 only.

**Pass:**
- CR-18: U0, U1 and U2 PASS.
- CR-19: D0, D2 and D3 PASS, and every recovery path in the report works on 9.7.2-2.
- D1 is the documented unsupported path. Record its result as "crashes, as expected per developer". The plan's expected result ("a clear error, never silent corruption") is not met, so CR-19's final status is the developer's call.

**Test Plan:**
- CR-18 → Pass.
- CR-19 → Pass with the documented rebuild path (the recovery report), or Review on the D1 crash.

---

## 7. RB-10, RB-11, RB-12: backup and restore

**Why they were incomplete.** RB-10 needed XtraBackup run by hand, RB-11's `--export` was manual, and RB-12 needed mysqlsh. All three are automated in `run_rb_backup.sh`. Every xtrabackup call now passes `--defaults-file`, which fixes the earlier RB-10 FAIL caused by the system my.cnf. `RB_10_11_12.md` describes each step.

The script uses the debug build, because its aux checks rely on `vec_aux_verify` and `vec_next_id`. The ANN-parity and fingerprint checks do not depend on the build.

```bash
export PXB=~/percona-xtrabackup-9.7.2-2/bin/xtrabackup
export MYSQLSH=~/mysql-shell-26.10.0-linux-glibc2.28-x86-64bit/bin/mysqlsh   # unset = RB-12.2 skipped
nohup ./run_rb_backup.sh > rb.out 2>&1 &      # STEPS="10 11 12" by default
```

What to check in `summary.txt`:

| Case | Checks |
|---|---|
| RB-10 | full and incremental backups under write load; the aux `.ibd` files are in the backup; prepare; two restores from the same backup; `vec_aux_verify` clean; counter not behind the labels; identical ANN results on both restores; a backup during an index replace |
| RB-11 | `xtrabackup --export` and `FLUSH TABLES ... FOR EXPORT` + import of a vector table are refused cleanly (spec §14/§20): no crash, no half-imported table |
| RB-12 | mysqldump and mysqlsh dump/load: index DDL present, no hidden column; the reload builds a new graph; top-1 the same, the tail may differ |

Observed on 9.7.4-4 with XtraBackup 9.7.2-2 (18 Nov): RB-10 is blocked (xtrabackup aborts on the vector label-counter redo record, `PM_TABLE_VEC_IDX_ID = 200`), RB-11's `--prepare --export` segfaults on vector tables, and the IMPORT without a `.cfg` leads to a server crash on the next open from another connection (PS-12165, a general InnoDB bug; `t_rb11_import_crash.sh`, `repro_import_crash.sh`). RB-12 passes with mysqldump and MySQL Shell 26.10.

Three known risks:
- **Keyring component** (seen 17 Nov). Without `--xtrabackup-plugin-dir`, xtrabackup failed to load `component_keyring_file` ("Unknown error 1126 / 3529, failed to init keyring component"), so every backup failed. The cause is not known (the server's component needs no debug-only symbols); the script now passes `--xtrabackup-plugin-dir` set to the xtrabackup tarball's `lib/plugin`, which made the load work, and `pxb_plugin_dir.txt` records what was used.
- **Server version check.** The 9.7.2-2 xtrabackup may refuse a 9.7.4 server. Record the message. If the developer agrees, retry with `--no-server-version-check` added to the xtrabackup options.
- **Redo record type 200.** The vector redo record (type 200) is unknown to PXB 9.7.2-2. A backup taken under write load may fail to parse the redo during backup or prepare. If so, record the exact error. That makes RB-10 a PXB gap rather than a server bug; it answers the plan's open question "Does XtraBackup need changes...?". Ask the developer whether a matching PXB build exists.

**Test Plan:**
- RB-10 → Pass, or Blocked (PXB) with the error.
- RB-11 → Pass.
- RB-12 → Pass, or Partial if mysqlsh is still missing.

---

## 8. CR-07: kill -9 under 16 concurrent writers (release)

**Why it was Partial.** Only an MTR smoke test existed; the 16 × 50 kill loop had not been run.

```bash
./t_cr07_kill_load.sh > cr07.out 2>&1
```

Setup:
- a golden datadir with 20,000 rows of VECTOR(16), M = 16;
- 16 writers, each running its own stream of autocommit statements: 80 % INSERT, 15 % UPDATE and 5 % DELETE of its own rows;
- each successful statement prints an acknowledgement line, so the client knows exactly what committed.

The script runs three modes, each on a fresh copy of the golden datadir:
- `innodb_flush_log_at_trx_commit = 1`: 50 kills;
- `= 2`: 15 kills;
- `= 0`: 15 kills.

Each mode begins with **iteration 0, a control with no kill**. It times the load, and its findability count is the PS-11888 baseline, because concurrent inserts alone can lose rows. After that, each iteration starts the writers, sends kill -9 at a random point between 5 % and 95 % of the control load time, and restarts on the same datadir.

After every restart:

| Check | Pass |
|---|---|
| flush 1: acknowledged INSERTs (minus acknowledged DELETEs) all present | 0 lost |
| every row written in the iteration, plus 500 random older rows, is the top-1 answer for its own vector (ef_search 100) | 0 unfindable (or no more than the control) |
| CHECK TABLE | OK |
| new error / assertion / corruption lines | 0 |

If an iteration fails, its datadir is kept (`~/qa_cr07/keep_flush*`). At the end, the debug build checks whether each unfindable row still has an aux node:
- **node exists**: the node is unreachable, which is PS-11828/PS-11888;
- **no node**: a base row exists without its node, which is a CR-07 bug and the case the plan says must never happen.

`iterations.md` has one row per kill.

**Test Plan:** CR-07 → Pass, or Fail with the classification.

---

## 9. CR-16: dictionary cache eviction with RSS (release)

**Why it was Partial.** RSS had not been measured.

```bash
./t_cr16_dict_evict.sh > cr16.out 2>&1
```

Setup: 1,000 tables of 2,000 rows each, VECTOR(64), M = 16. By the spec formula that is about 1.2 GB of graph if every table stays cached.

| Run | Settings | What is measured |
|---|---|---|
| A | `table_definition_cache = table_open_cache = 400` (the minimum) | three passes over all tables; each query is an ANN search for row 1's own vector, whose answer must be 1. RSS is sampled every 100 tables, then once more after FLUSH TABLES + 2 minutes idle |
| B (control) | 2000 | one pass, so nothing is evicted |

**Pass:**
- All 3,000 answers in run A are correct, which shows that graphs reload lazily after eviction.
- RSS does not grow from pass 1 to pass 3 (no leak per reload).
- Run A's RSS growth stays well below run B's. In run A the script expects below 60 % of B; REVIEW if not.

`rss.txt` has the samples for a chart. glibc can keep freed memory, so compare run A with run B, not with the baseline.

**Test Plan:** CR-16 → Pass with the RSS figures.

---

## 10. NE-04: unlimited memory, 1M rows (release)

**Why it was Not run.** It needed a release build; on debug, an insert costs 108 ms per row.

```bash
./t_ne04_unlimited.sh > ne04.out 2>&1
```

With `innodb_hnsw_max_memory = 0`, the script loads 1M rows of VECTOR(16), M = 16:

| Step | Recorded |
|---|---|
| A | 5,000 single-row INSERTs: ms/row (compare with debug's 108) |
| B | the rest via INSERT ... SELECT in batches of 10,000: ms/row, first vs last batch, RSS per batch |
| C | the same rows with the index added afterwards (bulk build), for comparison |

**Pass:**
- No refusal or error while loading.
- All 1M rows are present, and 3,000 random rows are findable.
- After a restart, the first ANN query (a cold graph load) returns 10 rows.

The report records the timings and RSS. `batches.txt` gives the per-batch trend; a growing batch time means the per-row cost rises with graph size.

If the per-row cost turns out to be very high, the script runs for a long time. Stop it, then rerun with `ROWS=200000` and say so in the plan.

**Test Plan:** NE-04 → Pass. Add the release ms/row figure to the open question on insert speed.

---

## 11. NE-20: memory cap at 90 / 100 / 110 % of a realistic size (release)

**Why it was Partial.** RSS against the cap had not been measured. The functional part ran in MTR at 3000 × 64.

```bash
./t_ne20_memcap.sh > ne20.out 2>&1
```

The table is 1M × VECTOR(768), M = 16. The spec estimate is rows × (4 × dims + M × 2 × 8 × 1.5) = 3,456,000,000 bytes, about 3.2 GiB. For each cap at 90 %, 100 % and 110 % of that estimate:
1. ADD VECTOR KEY under the cap. Built: the RSS growth and its percentage of the cap are recorded. Refused: the script checks that the error is a clean capacity error and that no index is left behind.
2. A cold load under the cap: restart, then the first ANN query.
3. Five minutes of mixed load at the cap: 4 inserters and 4 ANN clients, with an error tally.
4. CHECK TABLE, 1,000 random rows findable, no error lines, and RSS growth over the warm baseline compared with the cap.

The buffer pool (8 GB) is warmed with a full scan before each measurement, so the RSS growth belongs to the graph.

**Pass:**
- Refusals happen only at the cap and are clean.
- The mixed load produces no error other than capacity refusals.
- No corruption, and all sampled rows findable.

The INFO rows give the measured RSS as a percentage of the cap. That number is the answer to "how far real RSS exceeds the cap (lookup map not charged)" and feeds PF-08.

**Test Plan:** NE-20 → Pass with the RSS-vs-cap table.

---

## 12. CC-12: 24 h soak with kill -9 (release)

**Why it was Partial.** Only an MTR smoke test existed; the 24 h soak had not been run.

```bash
nohup ./t_cc12_soak.sh > cc12.out 2>&1 &
touch ~/qa_cc12/stop          # optional: end early; the report is still written
```

The load:
- **16 workers.** 12 work on `test.t` and 4 on `test.t2`. Each runs chunks of 2,000 statements: 40 % INSERT, 20 % UPDATE, 10 % DELETE, 20 % ANN, and 10 % transactions of 5 inserts that are rolled back. That adds up to millions of rolled-back inserts over 24 h.
- **A DDL thread.** Every 10 minutes it runs one of OPTIMIZE, ALTER ... FORCE, DROP INDEX / ADD VECTOR KEY on `t2`, or ANALYZE.
- **kill -9 every 30 ± 5 minutes.**

After each restart, with the workers paused, one row goes into `cycles.md`:
- recovery time;
- 3,000 random `t` rows and 1,000 `t2` rows findable;
- CHECK TABLE on both tables;
- new error lines;
- base rows vs aux rows (InnoDB statistics) and file sizes, which is the orphan-accumulation measure;
- RSS and the running statement counts.

At the end, the debug build runs `vec_aux_verify` on a copy for invariant 1: nodes ≥ rows and `dup_ids=0`.

**Pass:**
- Every kill is survived.
- No CHECK TABLE failure and no assertion or corruption line.
- Unfindable rows are 0, or at the PS-11888 rate seen in the CR-07 control.

The orphan growth is reported (INFO) for the plan's measurement. TSAN needs a TSAN build and is out of scope; note it in the plan.

**Test Plan:** CC-12 → Pass with the orphan numbers. Note "TSAN not run".

---

## 13. After the runs

1. Collect the zips (`cr02_04`, `cc02`, `ne12`, `ne07`, `ddl31`, `ud_results`, `recovery_report`, `rb_results`, `cr07`, `cr16`, `ne04`, `ne20`, `cc12`) and record the results in the test plan; file a Jira issue for each FAIL.
2. Each report's first lines give the totals. A FAIL row's detail column names the evidence file in the zip (gdb log, error log, `.reject`, or kept datadir).
3. Likely new tickets, depending on results:
   - NE-12: label exhaustion is not detected cleanly;
   - CC-02: if the aux wait ignores `innodb_lock_wait_timeout`;
   - RB-10: PXB does not understand redo type 200;
   - NE-07: if EFBIG/ENOSPC on the aux is fatal.
