<!-- Copyright (c) 2026 Percona LLC. GPL-2, see the LICENSE file at the root of the repository. -->

# Vector search (HNSW) QA tests

QA tests for the HNSW vector index of Percona Server for MySQL
(9.7 branch). There is one test per test-plan case (DDL, DML,
read path, durability, replication and backup, concurrency, negative and
limits), plus one verification test per fixed Jira bug and one repro test
per open bug. `manual/` holds the cases MTR cannot run (XtraBackup,
MySQL Shell, upgrade and downgrade between binaries, kill -9 under load,
soaks, memory measurements, exact crash points through gdb) as shell scripts
with a runbook.

## Layout

```
vector-tests/
  mysql-test/suite/percona_vector/t/qa_*.test        test-plan cases, bug verifications, repros
  mysql-test/suite/percona_vector/r/qa_*.result      recorded results
  mysql-test/suite/percona_vector/include/qa_*.inc   shared includes (below)
  mysql-test/suite/rpl/{t,r}/rpl_vector_qa_rb_*      replication cases
  mysql-test/suite/group_replication/{t,r}/gr_vector_qa_rb_07*
  run_vector_qa.sh                                   runs all three suites
  known_failures.txt                                 tests skipped by default, with the reason
  manual/RUNBOOK.md                                  how to run the manual scripts, case by case
  manual/*.sh, manual/gdb_hold.py                    the manual and long-running tests (below)
```

All file names start with `qa_`, `rpl_vector_qa_` or `gr_vector_qa_`, so
they never clash with the server's own tests.

| Category | Plan IDs | Tests | Suite |
|---|---|---|---|
| DDL and lifecycle | DDL-01..32 (no 30) | `qa_ddl_NN` (+ `_27_4k`, `_27_64k`) | percona_vector |
| DML maintenance | DML-01..20 | `qa_dml_NN` | percona_vector |
| Read path | RD-01..19 | `qa_rd_NN` | percona_vector |
| Durability and crash | CR-01..22 | `qa_cr_NN` (`qa_cr_22`: every InnoDB DDL-log crash point for 12 vector DDL statements, looking for PS-11784; log in `var/log/qa_cr22_crash_matrix.log`) | percona_vector |
| Replication and backup | RB-01..21 (not 10) | `rpl_vector_qa_rb_NN` (01-06, 08, 13, 14, 16, 17, 18, 20, 21: a rebuild that fits on the source but not on a replica with its graph loaded), `gr_vector_qa_rb_07`, `qa_rb_09/11/12/15/19` | rpl, group_replication, percona_vector |
| Concurrency and isolation | CC-01..14 | `qa_cc_NN` | percona_vector |
| Negative and limits | NE-01..25 | `qa_ne_NN` (+ `ne_18_rocksdb`). Memory limit and rebuilds: `qa_ne_22` (OPTIMIZE / FORCE / index replace, loaded vs not loaded), `qa_ne_23` (which DDL builds a new graph), `qa_ne_24` (one limit for all tables), `qa_ne_25` (searches during an online rebuild); memory per step in `var/log/qa_ne2N_*.log` | percona_vector |
| Fix verification | | `qa_ps11588`, `qa_ps11612`, `qa_ps11617`, `qa_ps11618`, `qa_ps11751`, `qa_repro_replace_ann` (PS-11615), `rpl_vector_qa_rb_20` (PS-11618) | percona_vector, rpl |
| Open-bug repros | | `qa_repro_unreachable` (PS-11828; passes on 9.7.4-4, recorded result), `qa_repro_cosine_plan` (PS-11839), `qa_repro_short_uncommitted` (PS-11780: 0 rows next to an invisible cluster of identical vectors; passes on 9.7.4-4), `qa_repro_import_no_cfg` (PS-12165: a refused IMPORT without the `.cfg`, then SHOW CREATE TABLE from another connection crashes the server; a general InnoDB bug that vector tables always reach; no result recorded), `qa_repro_rename_crash` (PS-11784 check: RENAME TABLE to another schema crashed at the rename-space steps recovers with the aux in place; startup logs two missing-tablespace messages, REVIEW), `qa_repro_far_point` (a row far from the others, inserted before its neighbours, is missed by every kind of build: one thread and COPY leave it one incoming edge from the far end of the data (PS-11828); parallel builds leave it none and lose other rows too (PS-11888); `innodb_hnsw_ef_search = 1000` does not find it either, because the only path to it runs through the row farthest from the query); measurement `qa_measure_purge_backlog` (purge history left per vector UPDATE vs a table without a vector index, M = 8 and 16; numbers in `var/log/qa_purge_backlog.log`) | percona_vector |

The Performance cases (PF-*) are not in MTR: they need release builds,
large datasets and timing, and belong to the benchmark harness.

## Requirements

* A **debug build** of the 9.7 branch. Nearly every test uses
  `innodb_interpreter` (`vec_aux_verify`, `vec_aux_dump`, `vec_next_id`,
  `vec_runtime_info`), DBUG fault hooks, DEBUG_SYNC or DDL-log crash points.
  The RD and DDL tests that do not source `have_debug.inc` also run on a
  release build.
* 22 tests are `big_test` (10k-50k rows, crash loops, the soak smoke test,
  NE-20's cap search): pass `--big-test`.
* Optional components; the test skips when its component is missing:

  | Test | Needs |
  |---|---|
  | CR-17 | the keyring_file component |
  | RD-10 | a hypergraph build |
  | RB-07 | the Group Replication plugin |
  | RB-09 | the clone plugin |
  | NE-18 (MyRocks) | MyRocks |
  | CR-18 | `std_data/qa_base_datadir.zip`, a datadir from a released 9.7 without the index. Not in the repository: `manual/run_upgrade_downgrade.sh` (step U1) builds it and copies it into the debug build's `mysql-test/std_data/` |

## Install and run

```
# copy the tests into the build's mysql-test directory (source or install tree)
cp -r vector-tests/mysql-test/. <build>/mysql-test/

# compare against the recorded results; known failures are skipped
vector-tests/run_vector_qa.sh <build>/mysql-test

# include the known failures
vector-tests/run_vector_qa.sh <build>/mysql-test --all

# a single test
cd <build>/mysql-test && ./mtr --suite=percona_vector --big-test qa_ddl_04
```

A failure in a compare run is either a regression or a behaviour change on
the branch. Read the diff before re-recording (`--record`), and commit the
new `.result` with a line in the commit message saying why it changed.

### Where the results were recorded

The results were recorded on a debug build of the 9.7 branch at `8c89dab`
(3-4 Nov 2026), and checked on `release-9.7.4-4` (13 Nov 2026). The failures
of that run are either in `known_failures.txt` or fixed in these files:
`qa_ne_10` was re-recorded (PS-11780 fixed: the distinct row among duplicates
is found), `qa_repro_unreachable` got its first recorded result, and
`qa_cr_18` ignores the telemetry component's load error on builds without it. Three tests give different results on the older
`vector-mvp` branch (`8437132`), because the server behaves differently there:

| Test | vector-mvp | 9.7 |
|---|---|---|
| `qa_rd_14`, `qa_rd_19` | `DISTANCE()` printed as a double computed from the floats (`0.400001522895775`) | printed as the float value (`0.40000152587890625`) |
| `qa_ne_11` | distances that overflow float raise `ER_DATA_OUT_OF_RANGE` | returned as numbers (computed in double) |

Some answers are expected-correct even though the server sometimes gets them
wrong while a bug is open: `qa_ddl_28` ([5000] must return row 2) fails on the
far-row miss shown by `qa_repro_far_point`. Repro dumps (`vec_aux_dump`) are written to
`var/log/qa_fp_dump_*.txt` and `var/log/qa_unr_dump_*.txt`.

### Known failures

`known_failures.txt` lists the tests that fail on purpose because their bug
is still open, or that need something mtr cannot provide. Each line names
the reason. When a bug is fixed, run its test with `--all`, check that it
passes, and delete its line.

### Findability checks while PS-11828 is open

The graph's levels are random, so which rows (if any) lose every incoming
edge (PS-11828) changes from run to run. `qa_all_findable.inc` and
`qa_self_top1.inc` therefore tolerate a few misses (max(2, 10 %) and 2) and
print `..._within_tolerance: 1`; the exact counts go to
`var/log/qa_findability.log`. Set `--let $vq_strict_findable = 1` for strict
counts (`qa_repro_unreachable` and `qa_dml_16` do). Make strict the default
again once PS-11828 is fixed.

## Shared includes (`suite/percona_vector/include/`)

| Include | Parameters | Prints / does |
|---|---|---|
| `qa_fill.inc` | `$vq_table $vq_rows [$vq_dim=4] [$vq_start=1]` | inserts `[n,0,…]` rows |
| `qa_verify.inc` | `$vq_tn` ('schema/table') | the `vec_aux_verify` line |
| `qa_invariant.inc` | `$vq_tn $vq_table [$vq_allow_orphans] [$vq_inv_hide_rows]` | nodes == committed rows (or ≥ with orphans allowed), no duplicate labels; dies with both numbers otherwise |
| `qa_dump.inc`, `qa_dump_same.inc` | `$vq_tn` | label → pk pairs (levels and neighbours masked) |
| `qa_next_id.inc` | `$vq_tn` | the label probe (see below) |
| `qa_ncols.inc` | `$vq_tn` | InnoDB N_COLS |
| `qa_hidden_col.inc` | `$vq_table` | the hidden column / FTS_DOC_ID in the DD |
| `qa_aux.inc`, `qa_files.inc` | `$vq_tn` | aux tables and `.ibd` files (ids masked) |
| `qa_no_leftovers.inc` | – | no aux, no `#sql`, empty `mysql.innodb_ddl_log` |
| `qa_explain.inc` | `$vq_query` | EXPLAIN with rows/filtered masked |
| `qa_self_top1.inc` | `$vq_table $vq_rows [$vq_find_metric]` | every row is top-1 for its own vector (metric default EUCLIDEAN) |
| `qa_all_findable.inc` | `$vq_table [$vq_find_metric]` | same, by exact comparison: a row without a reachable node shows up |
| `qa_ann_vs_exact.inc` | `$vq_table $vq_qv [$vq_k] [$vq_key]` | index vs exact id sets and top-1 agreement |
| `qa_procs.inc` / `qa_procs_drop.inc` | – | `vq_check_ascending(k)`, `vq_fill_random(n, dim, seed)` (same data every run) |
| `qa_parallel.inc` | `$vq_par_n $vq_par_call` | `CALL proc(n)` on N connections at once |
| `qa_kill_at_sync.inc` | `$vq_stmt $vq_sync` | parks a statement at a sync point, then kill -9 and restart |
| `qa_crash_ddl_check.inc` | `$vq_tn [$vq_checksum]` | after a crashed DDL: checksum, CHECK TABLE, aux/files/#sql, DDL log |
| `qa_errlog_count.inc` | `$vq_log_pattern $vq_log_t0 [$vq_log_label]` | matches in performance_schema.error_log |
| `qa_rpl_skip_failed.inc` | – | GTID replica: skips the failed transaction (Retrieved minus Executed) |
| `qa_ps11617_step.inc`, `qa_ps11618_quality.inc`, `qa_cp_state.inc`, `qa_repro_ra_case.inc`, `qa_ne21_case.inc`, `qa_ddl_27.inc`, `qa_ne_18_engine.inc` | – | bodies shared by one test's variants |

The crash tests also use the server's
`suite/innodb/include/ddl_crash_statement.inc`, which loops over every InnoDB
DDL-log crash point of a statement.

`vec_next_id` (used by `qa_next_id.inc`) **consumes** the label it prints, so
a second probe returns first + 1 + (labels used in between). The test
comments are written that way.

## Conventions

* Statements whose outcome the spec does not fix are written
  `--error 0,<ER_…>`, follow a `# REVIEW:` comment, and are followed by
  `--echo # got: $mysql_errname ($mysql_errno)` so the result shows which
  outcome happened (`(0)` means success). Narrow them once the behaviour is
  decided.
* Nearest-neighbour ties use `--sorted_result` or an off-grid query point,
  so results do not depend on graph order.
* Values that depend on timing or random graph levels (row counts under
  concurrency, the capacity in NE-20's error text, ids at Inf distances)
  are masked or written to `var/log`.

## Hooks the tests would like from the branch

Some plan windows have no hook yet; the tests use the closest point and read
an environment variable to switch. Until the hooks exist, the exact windows
are tested outside MTR with gdb breakpoints on the persist callbacks
(`manual/t_cr02_04_crashpoints.sh`, `manual/t_cc02_aux_lockwait.sh`,
`manual/t_ne12_label_limit.sh`).

| Case | Wanted | Switch |
|---|---|---|
| CR-02 | DEBUG_SYNC after the node row commits, before the neighbour updates | `export vq_crash_point=vec_aux_after_node_insert` |
| CR-03, CR-04 | DEBUG_SYNC between the node row and the record-0 upsert | same variable |
| CC-02 | a sync point inside the aux sub-transaction holding an aux-row lock | `export vq_aux_hold_point=…` |
| NE-12 | a hook to set the label counter (e.g. `vec_set_next_id db/t N`) | `export vq_counter_hook=vec_set_next_id` |

## Not in MTR: `manual/`

These need more than one binary, an external tool, hours of load or a
measurement, so they are shell scripts. `manual/RUNBOOK.md` has the
prerequisites, run order, pass criteria and timings for each case.

Every script needs two environment variables, the install directories
(with `bin/mysqld`) of a release and a debug build of the same source:

```
export REL=/path/to/release/install DBG=/path/to/debug/install
cd vector-tests/manual
nohup ./t_cr07_kill_load.sh > cr07.out 2>&1 &     # for example
```

User-facing outcomes (durability, memory, upgrade, table full, backups) are
measured on the release build; the debug build is used for gdb, for the
aux-level checks (`vec_aux_verify`, `vec_aux_dump`) and for MTR. Each script
writes `report.md` (and its evidence) and zips it into the home directory.

| Case | Script | Build | Time |
|---|---|---|---|
| CR-02, CR-03, CR-04: crash at the exact point inside a graph insert (gdb SIGKILLs mysqld on `vec_persist_update_neighbors` / `vec_persist_entry_point`) | `t_cr02_04_crashpoints.sh` | debug + release | 30-40 min |
| CR-07: kill -9 under 16 writers, 50 kills; flush 0 and 2 | `t_cr07_kill_load.sh` | release | 2-3 h |
| CR-16: dictionary cache eviction with RSS | `t_cr16_dict_evict.sh` | release | 1 h |
| CR-18, CR-19: upgrade from and downgrade to a released server | `run_upgrade_downgrade.sh` | release (+ debug MTR) | 30-40 min |
| CR-19: recovery paths after a downgrade crash | `run_recovery_paths.sh`, `repro_downgrade_crash.md` | release | 20 min |
| CC-02: aux lock-wait timeout (gdb holds a writer inside its aux sub-transaction) | `t_cc02_aux_lockwait.sh`, `gdb_hold.py` | debug | 10 min |
| CC-12: 24 h soak with kill -9 every 30 min | `t_cc12_soak.sh` | release | 24 h |
| NE-04: unlimited memory, 1M rows | `t_ne04_unlimited.sh` | release | 1-3 h |
| NE-07: a real full table (file-size limit, or a loop file system) | `t_ne07_table_full.sh` | release | 15 min |
| NE-12: label counter near 2^64 (gdb raises it) | `t_ne12_label_limit.sh` | debug setup, both | 10 min |
| NE-20: memory cap at 90/100/110 % of a 1M x 768 graph, RSS vs cap | `t_ne20_memcap.sh` | release | 2-4 h |
| DDL-31: aux metadata in I_S on a release build | `t_ddl31_release.sh` | release + debug | 5 min |
| RB-10, RB-11, RB-12: XtraBackup full + incremental, `--export`, mysqldump and MySQL Shell | `run_rb_backup.sh`, `rb_lib.sh`, `RB_10_11_12.md` | debug | 1.5 h |
| RB-11 follow-up: refused IMPORT then crash (PS-12165), with plain-table controls | `t_rb11_import_crash.sh`, `repro_import_crash.sh` (any server tarball) | both | 5 min |
| PS-11784 hunt: kill -9 at random points of 13 vector DDL statements, 150 iterations | `run_kill9_aux_hunt.sh` | release | hours |
| PS-11780 fix verification: duplicate clusters, PS-12029 near-duplicates, MTR | `run_ps11780_verify.sh` | release + debug | 1-4 h |

`lib.sh` and `writers.sh` are shared helpers. The scripts need gdb
(CR-02/03/04, CC-02, NE-12), prlimit (NE-07), XtraBackup and MySQL Shell
(RB-10/11/12, set `PXB` and `MYSQLSH`) and a released server tarball for
CR-18/19 (set `OLD`).

RB-02 (pt-table-checksum) stays manual: `rpl_vector_qa_rb_02` covers
CHECKSUM TABLE and diff_tables. The performance cases (PF-*) belong to the
benchmark harness.

## Bug verification tests

Each ships with its expected result: run it without `--record`; a pass
means the fix holds.

| Test | Bug | Covers |
|---|---|---|
| `qa_repro_replace_ann` | PS-11615 | an ANN reader during DROP + ADD / ADD / DROP of a vector index parked after its lock downgrade |
| `qa_ps11612` | PS-11612 | defaults stored at create, canonical SHOW CREATE, dump round-trips, ef_construction bounds, all DDL paths |
| `qa_ps11751` | PS-11751 | virtual generated columns read through `vector_ann` |
| `qa_ps11617` | PS-11617 | same-name DROP + ADD with new parameters rebuilds; same parameters keep the index; corrupt-index repair; concurrent reader |
| `qa_ps11588` | PS-11588 | repeated HNSW options refused in every DDL path; order of checks |
| `qa_ps11618`, `rpl_vector_qa_rb_20` | PS-11618 | cosine graph quality at scale (recall, findability, order), scale invariance, extreme magnitudes, zero vectors on every write path, metric argument forms, kill -9; a zero vector refused by a cosine index on the replica only |
| `qa_repro_cosine_norm` | PS-11962 | vectors with tiny or huge components in a cosine index: refused, or ranked the same through the index and the exact path; fixed on 9.7 (8c89dab) by the double-precision fallback in the distance kernel |
