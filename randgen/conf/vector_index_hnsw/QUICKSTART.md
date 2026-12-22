<!-- Copyright (c) 2026 Percona LLC. GPL-2, see the LICENSE file at the root of randgen/. -->

# Testing the HNSW vector index with RQG: quick start

This kit tests the HNSW vector index (`VECTOR KEY ... TYPE hnsw`) of Percona Server for MySQL with the Random Query
Generator. A vector search that is quietly wrong looks exactly like one that works, so most of the kit is **checkers
that know the right answer**, not crash detection. This page is the short version: what is here, how to run it, and
how to read the result. The full reference for every rule and oracle is [README.md](README.md).

## What you need

- This repository (`randgen/`). Run every command from the `randgen/` directory: grammar, init and data paths are
  relative to it.
- A Percona Server build **with the HNSW vector index** (9.7.4-4 or later) as `--basedir`: a source build tree or the
  release tarball. A server without the feature rejects `VECTOR KEY ... TYPE hnsw` as a parse error.
- A **debug** build only for `VectorFaultInjector` (it arms `DBUG_EXECUTE_IF` keywords).
- Python 3 with numpy, scikit-learn, h5py and sentence-transformers **only** to build the real-data pools (below).
- `MTR_BUILD_THREAD=<free base>`: each trial uses a port range derived from it; parallel workers take
  `base + 2 * (worker - 1)`.

## What is in the kit

| Layer | Module | What it checks |
|---|---|---|
| Answer checkers (validators) | `VectorAnnEquivalence` | The ANN answer never contradicts the data: the same query is re-run with `IGNORE INDEX` (an exact scan) and compared |
| | `VectorAnnErrorParity` | The index path and a plain scan give the same *outcome* (an error only one of them notices is a bug) |
| | `VectorAnnExplain` | A query marked `/* ExpectVectorAnn */` really used the vector index (`EXPLAIN`) |
| | `VectorHintHonoured` | Derives, from the query's own index hints, whether the plan must use the vector index, and compares with `EXPLAIN` |
| | `VectorIndexParams` | The parameters stored for an index (`SHOW CREATE TABLE`) are exactly the ones expected (PS-11612) |
| | `VectorAnnLatency` | Logs latency outliers for marked queries |
| End-of-run and background checks (reporters) | `VectorOwnVectorSweep` | A row must find itself: every row, searched with its own vector, must come back at distance 0 |
| | `VectorRecallDrift` | Time series of recall, reachability and latency while inserts, updates and deletes stream into a table |
| | `VectorMemoryAccounting` | `Innodb_hnsw_memory_used` books close: after dropping every vector table it must be exactly 0 (PS-11750) |
| | `VectorRestartCheck` | After `CrashRecovery` kills and restarts the server, the graph that is read back from disk is intact |
| | `VectorFaultInjector` | Arms one of the index's debug fault keywords under load, then checks the server and the table recovered (debug build) |
| | `ReplicaVectorQuery` | Sends ANN queries to the replica during the run (with `--rpl_mode`) |
| Workloads | `vector_index_hnsw.yy` plus the `mix_*.yy` files | The grammar and the mixes below |

Each module documents its own switches in its header comment.

## SQL mode

`runall-new.pl` starts the server with `sql_mode=no_engine_substitution` unless you pass one. The kit's expected errors
assume the server's strict default, so every command and sweep here passes it. Keep the flag if you write your own.

## Run it once

Start small to confirm the schema builds and the grammar runs, then scale up:

```bash
perl runall-new.pl --mysqld=--sql-mode=ONLY_FULL_GROUP_BY,STRICT_TRANS_TABLES,NO_ZERO_IN_DATE,NO_ZERO_DATE,ERROR_FOR_DIVISION_BY_ZERO,NO_ENGINE_SUBSTITUTION \
  --basedir=<percona-server-basedir> \
  --grammar=conf/vector_index_hnsw/vector_index_hnsw.yy \
  --gendata=conf/vector_index_hnsw/vector_index_hnsw.zz \
  --post-gendata-sql=conf/vector_index_hnsw/init_vectors_hnsw.sql \
  --threads=1 --queries=500 \
  --validators=CheckFieldValue,VectorAnnExplain \
  --reporter=Backtrace,ErrorLog,QueryTimeout \
  --mtr-build-thread=<free base>
```

For a real run use `--threads=4 --duration=600`. At more than one thread, expect the occasional benign failure
documented under `ddl_churn_small` in the README (a thread can catch the short window where another thread's
DROP and re-ADD leave no index).

### Pick a workload with `--redefine`

Put `--redefine=conf/vector_index_hnsw/<mix>.yy` after the main `--grammar`.

| Mix | Focus | Needs |
|---|---|---|
| `mix_default_safe.yy` | General-purpose mix (DML, ANN queries, DDL churn) with no `_BUG` rules; the default model of the sweeps | `vector_index_hnsw.zz` + `init_vectors_hnsw.sql` |
| `mix_scenarios.yy` | High-dimension recall, insert / update / delete then search | same |
| `mix_optimize.yy`, `mix_optimize_ceiling.yy` | `OPTIMIZE TABLE`; the second adds a tight global memory ceiling (regression test for PS-11623) | same |
| `mix_regress_fixed.yy`, `mix_regress_locks.yy` | Regression tests for fixed bugs (`_regress_locks`: PS-11614, 1 thread) | same |
| `mix_cosine.yy`, `mix_params.yy` | COSINE indexes (PS-11618), index parameters (PS-11612) | `--skip-gendata --post-gendata-sql=init_cosine.sql` / `init_params.sql` |
| `mix_stream.yy`, `mix_shapes.yy` | Streaming drift, structured data shapes | `--skip-gendata --post-gendata-sql=init_stream.sql` / `init_shapes.sql` |
| `mix_sift.yy`, `mix_minilm.yy` | Real data: SIFT-128 image descriptors, MiniLM-384 text embeddings | the pools below |
| `mix_memory.yy` | Memory accounting. **Standalone grammar**, use as `--grammar`, not `--redefine`; `--threads=1` | `--skip-gendata` |

Examples of the reporters that go with a mix:

```bash
# every row must find itself (structured shapes)
... --redefine=conf/vector_index_hnsw/mix_shapes.yy --skip-gendata --post-gendata-sql=conf/vector_index_hnsw/init_shapes.sql \
    --validators=CheckFieldValue --reporter=Backtrace,ErrorLog,QueryTimeout,VectorOwnVectorSweep

# does the graph survive a kill and restart? (CrashRecovery kills the server at the end, VectorRestartCheck then inspects it)
... --redefine=conf/vector_index_hnsw/mix_default_safe.yy --gendata=conf/vector_index_hnsw/vector_index_hnsw.zz \
    --post-gendata-sql=conf/vector_index_hnsw/init_vectors_hnsw.sql --reporter=Backtrace,ErrorLog,QueryTimeout,CrashRecovery,VectorRestartCheck

# memory accounting (list VectorMemoryAccounting LAST: it drops every vector table)
perl runall-new.pl --mysqld=--sql-mode=ONLY_FULL_GROUP_BY,STRICT_TRANS_TABLES,NO_ZERO_IN_DATE,NO_ZERO_DATE,ERROR_FOR_DIVISION_BY_ZERO,NO_ENGINE_SUBSTITUTION --basedir=<basedir> --grammar=conf/vector_index_hnsw/mix_memory.yy --skip-gendata --threads=1 --duration=300 \
    --reporters=Backtrace,ErrorLog,QueryTimeout,VectorMemoryAccounting --validators=CheckFieldValue --mysqld=--general-log=OFF
```

The README has a recommended validator list per mix (for most mixes:
`CheckFieldValue,VectorAnnErrorParity,VectorAnnEquivalence,VectorHintHonoured`).

## Real-data models (SIFT and MiniLM)

The pools and their init SQL are generated, not shipped. They live in `rqg_data/` inside `randgen/` (git-ignored).

```bash
python3 conf/vector_index_hnsw/build_vector_pools.py          # writes rqg_data/pools/*.vec, rqg_data/init_sift.sql, rqg_data/init_minilm.sql
perl runall-new.pl --mysqld=--sql-mode=ONLY_FULL_GROUP_BY,STRICT_TRANS_TABLES,NO_ZERO_IN_DATE,NO_ZERO_DATE,ERROR_FOR_DIVISION_BY_ZERO,NO_ENGINE_SUBSTITUTION ... --redefine=conf/vector_index_hnsw/mix_sift.yy --skip-gendata --post-gendata-sql=rqg_data/init_sift.sql ...
```

SIFT needs `rqg_data/sift-128-euclidean.hdf5` (the ann-benchmarks file); a pool whose source is missing is skipped with a
message. To keep the data elsewhere set `VECTOR_DATA_DIR` for the builder, and `VECTOR_POOL_DIR` for the run, and pass
the matching `--post-gendata-sql`.

## Many combinations: `combinations.pl`

`combinations.pl` draws random combinations (model x threads x server options x reporters) from a config and runs one
`runall-new.pl` per trial. Always run the smoke file first: it runs every model, every server option and `CrashRecovery`
once for 45 s.

```bash
MTR_BUILD_THREAD=2100 perl combinations.pl --config=conf/vector_index_hnsw/vector_index_hnsw_sweep_smoke.cc \
  --basedir=<basedir> --workdir=<workdir> --parallel=4 --run-all-combinations-once --force
# then the long sweep for your build type
MTR_BUILD_THREAD=2100 perl combinations.pl --config=conf/vector_index_hnsw/vector_index_hnsw_sweep_rel.cc \
  --basedir=<basedir> --workdir=<workdir> --parallel=3 --trials=24 --force
```

Files: `..._sweep_{rel,dbg,asan,smoke}.cc` (one per build type), `..._sweep_mem.cc` (memory accounting), `..._sweep_extra_rel.cc`
(shapes, regression mixes, plan check). Do **not** pass a top-level
`--seed`: it overrides the per-trial seed. A failed trial keeps its vardir as `<workdir>/vardir1_<trial>` (about 1 GB):
delete them when done.

## Reading the result

- `STATUS_OK` is a pass. Anything else prints the validator or reporter that failed and the offending query.
- **Known bugs are XFAIL, not failures.** Some data shapes lose rows (PS-11828, PS-11888). The own-vector sweep logs
  those tables as `XFAIL` when they are listed in `VECTOR_OWN_EXPECT_MISS` (for example
  `VECTOR_OWN_EXPECT_MISS=vx_shape_ticket,vx_shape_line`); a table on that list with *no* misses is reported as
  `XPASS`, which means the bug looks fixed.
- `VECTOR_KNOWN_BUGS_STRICT=1` turns an XFAIL into a failure; `VECTOR_XPASS_FAIL=1` fails the run after
  `VECTOR_XPASS_STREAK` (default 25) consecutive passes of a known-bug check.
- Useful switches: `VECTOR_EQUIV_EVERY` (check every Nth ANN query, default 3), `VECTOR_EQUIV_MAX_ROWS` (skip tables
  larger than this, default 5000), `VECTOR_RESTART_ENFORCE=0` (log only), `VECTOR_RESTART_CLEAN_RESTART=0` (skip the
  clean-restart phase), `VECTOR_RESTART_BUDGET` (seconds, default 120), `VECTOR_MEM_FINAL_DROP=0` (keep the tables for a
  post-mortem), `VECTOR_LATENCY_STRICT=1`.

## Reproducing a run

The grammars draw from RQG's seeded `$prng`, so the same `--seed` gives the same statement stream. A trial's
`trialN.log` starts with the full `# --option` header: replay from that. Write new rules with `$prng`, never Perl's
`rand()` (`t/vector_grammar_seed.t` enforces it).

## Unit tests (no server)

```bash
prove -I lib t/vector_grammar_seed.t t/vector_validators.t t/vector_reporters.t t/vector_restart_check.t t/vector_memory.t
```

## Traps that cost a run once

- RQG turns the general log on. A rule that inserts 384-d vectors fills the disk in minutes and the server then aborts
  on `ENOSPC`, which looks like a crash. Pass `--mysqld=--general-log=OFF` for long runs.
- If a trial dies with `Invalid or empty PID in pidfile`, check for an orphaned `mysqld` on that trial's ports before
  starting the next stage, or later trials fail with `Address already in use`.
- Do not vary `--innodb-page-size`: RQG reuses a 16k template datadir.
- Anything that needs a restart in the middle of a run (PS-11673, PS-11591, the PS-11612 persistence check) cannot be a
  `combinations.pl` combination: run twice on the same `--vardir`, the second time with `--start-dirty`.
