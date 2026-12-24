<!-- Copyright (c) 2026 Percona LLC. GPL-2, see the LICENSE file at the root of randgen/. -->

# RQG Grammar Kit — HNSW Vector Index Fuzz/Crash and Replication Testing

**New here? Start with [QUICKSTART.md](QUICKSTART.md)**: what the kit contains, how to run it, how to read the result.
This file is the full reference.

Files in this directory:

- `vector_index_hnsw.yy` — the query grammar
- `vector_index_hnsw.zz` — a minimal companion gendata file
- `init_vectors_hnsw.sql` — creates and populates the HNSW-indexed schema (`test.vidx_small`, `test.vidx_scale`)
- `vector_index_hnsw_ftvec_bug.yy` — `--redefine` file for the standalone FULLTEXT + VECTOR same-`ALTER` crash family (see "Gap-closing families")

This is a sibling kit to `conf/vector_distance/`, which fuzzes the
`DISTANCE()`/`VECTOR_DISTANCE()` **function**. This kit targets a different,
newer feature: the **HNSW vector index** that sits on top of it — whether
`ORDER BY DISTANCE(col, const, 'EUCLIDEAN') LIMIT n` gets routed through a
graph instead of a full scan, and whether that graph stays correct under
concurrent writes, crashes, and replication.

## Status: verified against a live build

Use a Percona Server build that has the HNSW vector index (Percona Server 9.7.4-4
or later; a source build tree or the release tarball both work) as the `--basedir`
for `runall-new.pl`. Builds without the feature (8.0.x/8.4.x/9.6 and the earlier
9.7.0/9.7.1 releases) reject `VECTOR KEY ... TYPE hnsw` as a parse error, so if you're
pointed at a different basedir, check for that error first before assuming something
else is broken.

A conservative first run (`--threads=1`, `--queries=300`, `--duration=60`,
`--validators=CheckFieldValue`) has actually been run against this build and
passed cleanly (`STATUS_OK`, zero query/validator failures). Spot-checked by
hand against the run's own resulting data afterward: `vidx_small` and
`vidx_scale` both grew as expected from the DML rules (333 and 3014 rows
respectively, from ~305/~3000 seeded), both show `type=vector_ann` for the
qualifying query shape, `rollback_orphans_visible` was 0 throughout (F4
held), and both tables' aux tables exist in
`information_schema.innodb_tables`, one per index.

That same first run is also what caught three real bugs, all now fixed and
documented inline where they were found:

1. **A grammar-parser gotcha, not server-specific.** The grammar parses
   cleanly under RQG's own checker (`perl gengrammar.pl
   --grammar=vector_index_hnsw.yy`), which itself caught a multi-statement
   rule silently losing every statement after the first when split across
   multiple lines (see the comment on `dml_txn_commit_small` — keep a
   multi-statement rule body on one physical line, including inside a Perl
   `{ }` code block, which hit the exact same issue in `recall_check_small`).
2. **`EXPLAIN FORMAT=TRADITIONAL` is rejected outright under the hypergraph
   optimizer** (`ERROR 3999`), and something in `runall-new.pl`'s own
   execution pipeline (not reproduced by a standalone DBI script) leaves
   *every later* `EXPLAIN FORMAT=TRADITIONAL` on that connection failing
   for the rest of a run after `hypergraph_explain_check`'s on/off sequence
   — not root-caused yet, worked around by not using `FORMAT=TRADITIONAL`
   in that one rule (see its comment in the grammar).
3. **The "grep the query log for `vector_ann`" guidance this file used to
   give was simply wrong** — neither the MySQL general log nor
   `runall-new.pl`'s own log record a query's *result set*, only the text
   sent, so there was never anything to grep. Since fixed for real: F11
   (does a query actually use the index) is now a live pass/fail check via
   `lib/GenTest/Validator/VectorAnnExplain.pm` — see below.

**F11's validator has since been built and proven, both ways.** Modeled on
the existing `GenTest::Validator::ExplainMatch` (which was tried against
this grammar first, unmodified, to confirm the "run EXPLAIN after a query
and inspect the text" mechanism works cleanly here — it does, 87 automatic
`EXPLAIN` calls with zero errors in that trial run — but its hardcoded
match string and inverted polarity aren't useful for this feature).
`VectorAnnExplain` is opt-in via a trailing marker comment
(`/* ExpectVectorAnn */` or `/* ExpectNoVectorAnn */`, same convention as
`CheckFieldValue`'s `/* Validate ... */`), runs a bare `EXPLAIN` (tree
format — deliberately not `FORMAT=TRADITIONAL`, for the same
hypergraph-optimizer reason as item 2 above), and fails the run if the
presence or absence of `Vector index search` in the output doesn't match
what the marker asserts. `ann_query_small`, `ann_query_scale`, and
`ann_query_filtered_small` now carry `/* ExpectVectorAnn */`;
`ann_query_must_fallback`'s three non-qualifying shapes carry
`/* ExpectNoVectorAnn */`. A 500-query run with
`--validators=CheckFieldValue,VectorAnnExplain` passed cleanly (150
automatic `EXPLAIN` checks, zero mismatches); the validator's fail path was
also proven directly (deliberately mismatched markers against a live
connection correctly returned `STATUS_ENVIRONMENT_FAILURE` with a clear
diagnostic, and an unmarked query correctly returned `STATUS_WONT_HANDLE`).

`recall_check_small`'s statistical-recall-at-scale gap (mentioned in its
own table row below) is still open — `VectorAnnExplain` checks *whether*
the index was used, not *how good* the answer was, which remains a
separate, not-yet-built validator.

**F7 and F5 are also done, live-run, and each found something real.**

`ddl_churn_small` now carries an F7 assertion (aux-table count is exactly 1
right after `DROP INDEX`, exactly 2 once the re-`ADD` completes) and a new
`snapshot_isolation_check` rule covers F5 (a `REPEATABLE READ` snapshot
doesn't see another session's commit). Both are detailed in their own rows
in the table below, including two confirmed-live, benign concurrency
interactions with `ddl_churn_small` (a same-rule DROP race between two
threads, and another thread's `ann_query_*` correctly falling back to a
scan during the real gap between DROP and re-ADD) — neither is a product
bug, both are documented in full in the grammar's own comments.

Getting there also caught a third real bug in `recall_check_small` itself,
found only because this round's verification runs were longer (90s/400
queries) than the original smoke test (60s/300): its query vector was
fully random, which for a growing table almost always lands in the same
dense cloud as the ordinary rows rather than near the well-separated
anchor rows the rule's own comment claimed it was exploiting, so occasional
HNSW approximation was expected, not a bug -- confirmed live twice, at two
different `LIMIT` values, and fixed twice (query from a fixed anchor
instead of a random point; then, when that alone wasn't enough since
results *beyond the first* are still drawn from the same dense cloud,
loosened the assertion from exact equality to `>= LIMIT - 1`). See the
table row and the grammar's own comment for the full story.

Everything past this section describes what the kit does; treat the
open items above and in the phased test plan as the actual current state
of verification, not this description alone.

## Layout

```
randgen/conf/vector_index_hnsw/vector_index_hnsw.yy
randgen/conf/vector_index_hnsw/vector_index_hnsw.zz
randgen/conf/vector_index_hnsw/init_vectors_hnsw.sql
randgen/conf/vector_index_hnsw/vector_index_hnsw_ftvec_bug.yy
randgen/lib/GenTest/Validator/VectorAnnExplain.pm
```

Same reasons as `conf/vector_distance/`: RQG's built-in gendata generator
cannot declare `VECTOR(n)` columns or `VECTOR KEY ... TYPE hnsw` indexes, so
the schema is created by `init_vectors_hnsw.sql` via `--post-gendata-sql`,
and the grammar references its tables (`vidx_small`, `vidx_scale`) by
literal name.

## Schema

| Table | Rows | Dimensions | M | Why |
|---|---|---|---|---|
| `vidx_small` | ~300 (5 hand-picked anchor rows + 300 random) | 4 | 8 | Small and well-separated enough that ANN and exact KNN agree on every query — cheap, frequent, exact-answer assertions for DML/crash fuzzing. |
| `vidx_scale` | ~3000 | 384 | 16 | A realistic embedding width at a row count no shipped mtr test reaches (every `vector_*` mtr test uses a handful of rows) — this is the one gap none of the syntax/lifecycle/MVCC testing touches at all. |


Further dedicated probe tables (each owned by one gap-closing family, see
that section; created by `init_vectors_hnsw.sql`, schema `test` unless noted):
`xs_probe` (+ schema `vx2`), `vx_idx_probe`, `vx_col_probe`, `vx_gen_probe`,
`vx_fts_probe`, `vx_offpage_probe`, `vx_offpage_vec`, `vx_scale_probe`.
Rules that need a table of their own per firing create it under a
per-thread name (`vxr_<pid>`, `vxl_<pid>`, `vxs_<pid>`, `vxz_<pid>`).

Both satisfy the feature's mandatory table shape: a single `BIGINT UNSIGNED
AUTO_INCREMENT` primary key, a `VECTOR NOT NULL` column, an explicit `TYPE
hnsw` index. Row counts are set by `CALL test.seed_vector_table(...)` calls
at the bottom of `init_vectors_hnsw.sql` — raise them for a heavier "Scale"
run; the seeding loop is what makes that just a parameter change instead of
a schema rewrite.

## Running it — fuzz/crash testing

```bash
perl runall-new.pl --mysqld=--sql-mode=ONLY_FULL_GROUP_BY,STRICT_TRANS_TABLES,NO_ZERO_IN_DATE,NO_ZERO_DATE,ERROR_FOR_DIVISION_BY_ZERO,NO_ENGINE_SUBSTITUTION \
  --basedir=<percona-server-basedir> \
  --grammar=conf/vector_index_hnsw/vector_index_hnsw.yy \
  --gendata=conf/vector_index_hnsw/vector_index_hnsw.zz \
  --post-gendata-sql=conf/vector_index_hnsw/init_vectors_hnsw.sql \
  --threads=4 \
  --queries=50000 \
  --duration=600 \
  --validators=CheckFieldValue,VectorAnnExplain \
  --reporter=Backtrace,ErrorLog,QueryTimeout
```

`--validators=CheckFieldValue,VectorAnnExplain` is the recommended default
from here on: the first makes `recall_check_small`, `mvcc_orphan_check`,
`ddl_churn_small`'s F7 check, and `snapshot_isolation_check`'s F5 check hard
assertions instead of numbers to eyeball, the second makes F11 (did this
query actually use the index) a live pass/fail check instead of something
you'd have to verify by hand afterward.

At `--threads>1` (as above), expect occasional *benign* failures from two
confirmed-live, understood interactions, both documented in detail on
`ddl_churn_small`'s own row below and in its comment in the grammar: two
threads' `ddl_churn_small` can race on the same DROP, and any other
thread's `ann_query_*` can legitimately catch the real (if brief) window
where the index doesn't exist between that rule's DROP and re-ADD. Neither
is a product bug -- if you need either check to run clean, use
`--threads=1` or exclude `ddl_churn_small` via `--redefine`.

Start conservative (`--threads=1`, a few hundred `--queries`) to confirm the
schema builds and the grammar runs cleanly before scaling up — same
guidance as `conf/vector_distance/`.

### Crash recovery under concurrent load

The design doc's own recipe (its section 18) is a single kill -9 against an
idle server. `GenTest::Reporter::CrashRecovery` gives you the same guarantee
under the load this grammar generates instead — it kills the server near the
end of the run and restarts it with the same options, which is the gap the
doc explicitly calls out as untested ("Crash recovery: covered by restart
tests, but not by a real kill -9 under concurrent write load"):

```bash
perl runall-new.pl --mysqld=--sql-mode=ONLY_FULL_GROUP_BY,STRICT_TRANS_TABLES,NO_ZERO_IN_DATE,NO_ZERO_DATE,ERROR_FOR_DIVISION_BY_ZERO,NO_ENGINE_SUBSTITUTION \
  --basedir=<percona-server-basedir> \
  --grammar=conf/vector_index_hnsw/vector_index_hnsw.yy \
  --gendata=conf/vector_index_hnsw/vector_index_hnsw.zz \
  --post-gendata-sql=conf/vector_index_hnsw/init_vectors_hnsw.sql \
  --threads=8 \
  --duration=300 \
  --validators=CheckFieldValue,VectorAnnExplain \
  --reporter=CrashRecovery,Backtrace,ErrorLog
```

`CrashRecovery`'s own checks are generic (server restarts, comes back
healthy). They do not know about vector indexes, so follow up with the
design doc's own verification by hand after the run — the point of it is
the last line, not the row count:

```sql
SELECT COUNT(*) FROM test.vidx_small;
SELECT COUNT(*) FROM test.vidx_scale;

EXPLAIN SELECT id FROM test.vidx_small
  ORDER BY DISTANCE(v, STRING_TO_VECTOR('[1,0,0,0]'), 'EUCLIDEAN') LIMIT 5;
-- expect type=vector_ann -- a full scan over recovered base rows would
-- return the same answer even if the index came back completely empty.

SELECT COUNT(*) FROM information_schema.innodb_tables
 WHERE name LIKE 'test/percona\\_vec\\_hnsw\\_%';
-- expect 2 -- one aux table per vector index, both still there.
```

### `innodb_hnsw_max_memory` under real load

`ef_search_tune` in the grammar sweeps `innodb_hnsw_ef_search` (a session
variable, safe to change concurrently) across its documented range on every
run. `innodb_hnsw_max_memory` is different — it is `GLOBAL`, so it is
deliberately *not* something the grammar itself changes; flipping a global
cap from inside random per-thread queries would make every other thread's
statements fail nondeterministically for reasons unrelated to what they were
actually testing. Instead, start the server with a cap sized close to what
this workload will actually use, and let the DML rules drive it there
organically under concurrency:

```bash
perl runall-new.pl --mysqld=--sql-mode=ONLY_FULL_GROUP_BY,STRICT_TRANS_TABLES,NO_ZERO_IN_DATE,NO_ZERO_DATE,ERROR_FOR_DIVISION_BY_ZERO,NO_ENGINE_SUBSTITUTION \
  --basedir=<percona-server-basedir> \
  --grammar=conf/vector_index_hnsw/vector_index_hnsw.yy \
  --gendata=conf/vector_index_hnsw/vector_index_hnsw.zz \
  --post-gendata-sql=conf/vector_index_hnsw/init_vectors_hnsw.sql \
  --mysqld=--innodb_hnsw_max_memory=67108864 \
  --threads=8 \
  --duration=300 \
  --validators=CheckFieldValue,VectorAnnExplain \
  --reporter=Backtrace,ErrorLog,QueryTimeout
```

The shipped mtr test (`vector_max_memory`, per the design doc's QA appendix)
sets the bound to 1 byte purely to force the error path — it says nothing
about behaviour near a realistic bound. What to check afterward is the
error-log/client-error taxonomy from the doc's section 19: hitting the cap
should always come back as `ER_CAPACITY_EXCEEDED` ("The vector index graph
was left unchanged") — transient, not a corruption — never the "Index
corrupt" message. If a run under this cap produces the corruption message
instead of the capacity one, that is the actual bug to chase.

## What this grammar covers

| Grammar rule | What a failure here would mean |
|---|---|
| `dml_insert_small` / `dml_insert_scale` | Basic node-add path broke, or corrupted the graph under concurrent inserts |
| `dml_update_small` | The old node for an updated row's previous vector value is still being returned — the label/stale-node check (design doc section 15/16) failed |
| `dml_delete_small` | A deleted row's node is still returned as a search result |
| `dml_txn_commit_small` | A committed row's node isn't searchable, or was never written |
| `dml_txn_rollback_small` | The most important MVCC shape here: a rolled-back row's orphaned graph node becomes visible to *any* reader. Run this continuously alongside the `ann_query_*` rules — nothing should ever come back that isn't a committed row |
| `ann_query_small` / `ann_query_scale` | The qualifying query shape (single table, `ORDER BY DISTANCE(...) LIMIT n`, `n` well under the row count) didn't use the index, or returned wrong rows |
| `ann_query_filtered_small` | A `WHERE` filter alongside the qualifying shape broke, or silently dropped the index |
| `ann_query_must_fallback` | A non-qualifying shape (no `LIMIT`, `DESC`, wrong metric) incorrectly used the index instead of falling back to an exact scan |
| `ann_explain_check` | Run continuously, not just once — provides coverage on the `EXPLAIN` statement itself throughout a long, randomized run. Its own EXPLAIN is not marker-driven and asserts nothing on its own (it already *is* the EXPLAIN, not a query for `VectorAnnExplain` to wrap) — the live pass/fail signal for F11 comes from `ann_query_small`/`ann_query_scale`/`ann_query_filtered_small`/`ann_query_must_fallback`'s own `/* ExpectVectorAnn */`/`/* ExpectNoVectorAnn */` markers instead, checked by `--validators=VectorAnnExplain` (built and proven — see the section above) |
| `recall_check_small` | The design doc's own recall recipe (section 17): how many of the ANN path's top-k also appear in the exact path's top-k, for the *same* query vector and *k* in both subqueries (a single Perl block picks both once so every field the comment asserts on actually lines up — see the grammar's own comment on this rule for a real bug this caught: `_token[invariant]` looks like the right tool here but does not work on user-defined rules, only RQG's built-in generator tokens). **Corrected after two more live failures on a longer run**: the query vector is now one of the 5 fixed anchor coordinates (matching `init_vectors_hnsw.sql`), not a fully random point — a random point almost always lands in the same dense cloud as the 300 ordinary rows, where HNSW approximation is expected to disagree with exact KNN occasionally, which isn't a bug. Even from an anchor, results beyond the first are still drawn from that same dense cloud, so the assertion is `--validators=CheckFieldValue` checking `recall_overlap >= LIMIT - 1` (one row of slack), not exact equality — both failures this correction fixes were the *feature* working as documented, not a real bug. A genuinely new statistical recall validator for `vidx_scale` (recall ≥ a threshold across many random queries, not exact-match) is still open — see the phased test plan |
| `ef_search_tune` | Sweeps `innodb_hnsw_ef_search` (1 to 100000, the documented range) — a bad interaction here would show up as `recall_check_small`'s overlap count not improving as this rises. Swept independently/randomly today; correlating it with a controlled recall measurement is still open |
| `ddl_churn_small` | `DROP INDEX` + re-`ADD ... ALGORITHM=INPLACE` under concurrent writers — exercises the table-rebuild/label-retention path (section 13/15) against a workload actively mutating the table at the same time, not just a static fixture. Also now a live F7 check (`--validators=CheckFieldValue`): asserts the aux-table count in `information_schema.innodb_tables` is exactly 1 right after the DROP and exactly 2 once the re-ADD completes. **Only trustworthy under `--threads=1`** — confirmed live at `--threads=4` that two threads' own `ddl_churn_small` race on the same table's DROP (`Can't DROP '%s'; check that column/key exists`), and separately, that the real wall-clock gap between this rule's DROP and re-ADD lets another thread's `ann_query_*` correctly (not a bug) see a temporarily-absent index and fall back to a full scan, which `VectorAnnExplain`'s `/* ExpectVectorAnn */` marker then flags as a mismatch. Don't run `ddl_churn_small` concurrently with either check enabled and expect zero benign failures; use `--threads=1`, or exclude it via `--redefine`, when either check needs to be clean |
| `mvcc_orphan_check` | An automatic (`--validators=CheckFieldValue`) tripwire for F4: asserts zero rows in `vidx_small` are ever labeled `'txn_rollback'` — since every such row is inserted then immediately rolled back by `dml_txn_rollback_small`, any that surface (from this table-level check or, worse, from an `ann_query_small` result) means a rolled-back row leaked through. This is a cheap continuous check, not a substitute for running the design doc's own Test A-D MVCC recipes (section 16) by hand at least once |
| `snapshot_isolation_check` | F5, live (`--validators=CheckFieldValue`): opens a `REPEATABLE READ` transaction, runs a fixed ANN query against a well-separated anchor, sleeps 2s, re-runs the same query in the *same still-open* transaction, and asserts the result is unchanged — regardless of what other threads commit during the sleep. Needs `--threads>=2` to mean anything (proven live: another thread's `INSERT ... ('txn_commit', ...); COMMIT` landed inside the sleep window, and the snapshot correctly held); under `--threads=1` it trivially passes without testing anything. Uses `GET_LOCK`/`RELEASE_LOCK` (the same rendezvous primitive `conf/transactions/transaction_durability.yy` already uses) purely for mutual exclusion between concurrent instances of this one check — it does not, and must not, block other threads' ordinary DML, which is exactly the concurrent activity this check depends on |
| `hypergraph_explain_check` | A discovery check, not an assertion — design doc section 21 says hypergraph-optimizer support is genuinely unverified, not confirmed unsupported. Toggles `optimizer_switch='hypergraph_optimizer=on'` for one plain (tree-format, not `FORMAT=TRADITIONAL` — confirmed live the hypergraph optimizer rejects that outright with `ERROR 3999`) `EXPLAIN`, then back off in the same statement. **Also found by actually running this**: after this rule's on/off sequence ran once in a real `runall-new.pl` run, *every later* `EXPLAIN FORMAT=TRADITIONAL` on that same connection failed for the rest of the run (including from unrelated rules). Investigated further (time-boxed) and still not root-caused: ruled out a plain `$dbh->do()` send, the `prepare()`/`execute()` path `GenTest::Executor::MySQL` actually uses, 8 repeated on/fail/off cycles on one connection, and a hidden coverage `EXPLAIN EXTENDED` this codebase has elsewhere (confirmed it isn't wired into any of this kit's recommended reporters) — none of those reproduced it in isolation. Most likely needs the fuller statement mix of a real run to reproduce, not a targeted replay; see the grammar's own comment on this rule for the full list of what was ruled out. **RESOLVED 2026-09-24 — the design doc's own "genuinely unverified" gap now has a confirmed answer**, via a dedicated mtr test rather than this rule (see below): under hypergraph, an ANN query's plan is a `PRIMARY`-key scan feeding a `Sort` — `vk` is never used, for either the unfiltered shape or a `WHERE`-filtered one. Not a correctness bug (results are exact, not merely approximate — nothing to approximate on a full scan) but a completely silent, un-warned performance cliff: `EXPLAIN` cost 502 (index) vs 3596 (scan+sort) at 5000 rows, ~14x single-query wall-clock (0.006s vs 0.082s), and the gap widens with table size (index path is roughly O(log n), the fallback is O(n log n)) |
| `vector_ann_hypergraph_fallback.test` (mtr, in the `percona-server` tree, `mysql-test/suite/percona/t/`) | The actual regression test for the finding above. A "green" characterization test (not a "red" bug test — nothing here is wrong, just unindexed): baseline `EXPLAIN` under the traditional optimizer shows `vector_ann`/`vk`; the same query under hypergraph, via `EXPLAIN FORMAT=TREE`, shows `Index scan on t1 using PRIMARY` → `Sort`, no `vk`, no `Vector index search`; the `SELECT` result is identical either way; a `WHERE`-filtered variant falls back the same way. **A second EXPLAIN-format gotcha found writing this, distinct from the one above**: inside `mysqltest` specifically, plain `EXPLAIN` (no `FORMAT=`) implicitly defaults to `TRADITIONAL` and hits the same `ERROR 3999` — even though the identical statement issued interactively over the plain `mysql` client defaults to tree format and succeeds. A client/protocol-dependent default, not a hypergraph quirk. Fixed by requesting `FORMAT=TREE` explicitly rather than relying on either client's implicit default; `cost=`/`rows=` values masked via `--replace_regex` since they're not guaranteed stable across environments. Not yet committed |

`recall_check_small` surfaces a number every run (the overlap count) but
does not assert a threshold on it — that needs a small dedicated validator
(compare the returned `recall_overlap` against a `--threshold`-style
minimum), which is a natural follow-up once there's a build to test this
against. For now, treat it the same as `ann_explain_check`: something to
log and watch, not yet something that fails a run on its own.

## Scope 1: boundary/negative-case/fault-injection rules

Added in a later session, targeting the design doc's own open items
(Part VI) and general boundary/fault-injection testing directly (per
explicit direction: "boundaries, unexpected values inserted, parallel
operations not permitted"). No `DBUG_EXECUTE_IF` sync points are used —
this build's `WITH_DEBUG=OFF` (confirmed via `CMakeCache.txt`) compiles
those out entirely, and black-box SQL reaches real product bugs anyway
(see below). Six confirmed, independently-verified product bugs came out
of this pass, each with a filed mtr "red" testcase
(`percona-server/mysql-test/suite/percona/{t,r}/vector_*.test`) and a
standalone grammar regression rule (suffixed `_BUG`, deliberately kept
out of the general fuzz mix — see each rule's own comment for why):

| Bug (rule) | Symptom |
|---|---|
| `dml_insert_dim_short_BUG` / `dml_update_dim_short_BUG` | `VECTOR(n)` silently accepts a too-FEW-dimensions value on `INSERT`/`UPDATE` (any `sql_mode`), corrupting the row and permanently blocking `ADD VECTOR INDEX` (`ER_NOT_KEYFILE`) |
| `dml_insert_ignore_dim_long_BUG` | Too-MANY dimensions: `INSERT IGNORE` stores a 0-byte value on a table with no vector index, under the server's **default strict** `sql_mode` (PS-11797). On an indexed table it is refused (7040) |
| `ann_query_dim_mismatch_BUG` | `ORDER BY DISTANCE(...) LIMIT n` (the vector-index-eligible shape) silently returns an empty result on a dimension mismatch, instead of the `ER_WRONG_ARGUMENTS` every other shape (no `LIMIT`, plain projection) correctly raises |
| `ann_query_eq_lookup_BUG` | A plain `WHERE v = <value>` equality predicate silently returns nothing once a vector index exists — the optimizer picks an "Index lookup" against HNSW, which cannot answer exact-key lookups at all. `IGNORE INDEX` gives the correct answer |
| `ddl_alter_widen_dim_BUG` | `ALTER TABLE ... MODIFY v VECTOR(m)` widening a column's dimension never re-encodes existing rows — silently corrupts (no index) or fails outright (index present). Narrowing is unaffected |
| `dml_odku_dim_short_BUG` / `dml_insert_select_dim_short_BUG` | `INSERT ... ON DUPLICATE KEY UPDATE` and, a third confirmed trigger, `INSERT ... SELECT` (cross-table, mismatched source/dest dimensions) both raise the same generic `ER_NOT_KEYFILE` corruption message the genuinely-corrupting bugs above produce, even though both leave the row/table completely untouched. Same underlying defect (no lower-bound check in `Field_vector::store()`), reached via three different SQL surfaces so far |
| `ddl_add_column_default_dim_mismatch_BUG` | `ALTER TABLE ... ADD COLUMN v VECTOR(n) NOT NULL DEFAULT (<expr>)` on a populated table accepts a `DEFAULT` expression whose own dimension doesn't match the declared column width, no error — every existing row silently backfilled with the mismatched-dimension value in one statement. Same underlying family as the bugs above, reached via a new surface (the `ALTER`'s whole-table `DEFAULT`-backfill, not a per-row `INSERT`/`UPDATE`). MariaDB correctly refuses this (`ERROR 1067`) |
| `ddl_add_column_no_default_BUG` | `ALTER TABLE ... ADD COLUMN v VECTOR(n) NOT NULL` with **no** `DEFAULT` at all, on a populated table, silently fills every existing row with a 0-length value that isn't a valid vector at all (not merely wrong-dimension) — `CHECK TABLE` reports OK regardless. A plain `INSERT` omitting the same column correctly errors (`ER_NO_DEFAULT_FOR_FIELD`), so the engine knows `VECTOR` has no sensible implicit default; the `ALTER`'s own backfill path just doesn't apply that check. Genuinely distinct from the dimension-mismatch family above — MariaDB accepts the same `ALTER` but backfills a *valid* zero-vector instead, a concrete precedent for the fix |
| `ddl_vector_index_duplicate_option_BUG` | `TYPE hnsw (...)`'s option-list parser silently accepts a repeated key (e.g. `M = 8, M = 16`) with no error — last one wins. A repeated key differing only by case (`m`/`M`) is worse: the DDL-time validator treats it as one key (case-insensitive), but the data dictionary stores both spellings separately, so the value an already-built index actually uses can disagree with the value validated at DDL time. Covers all three DDL forms: `CREATE TABLE`, `ALTER TABLE ... ADD VECTOR INDEX`, `CREATE VECTOR INDEX`. Filed by another reporter as **PS-11588**, not found by this grammar — added here for ongoing coverage after the fact, since this grammar had never generated more than one key=value pair inside `TYPE hnsw (...)` before |

All six are cross-checked against MariaDB 11.8.5 and root-caused in the C++
source with file:line references — see each rule's own comment block in the
grammar for the full writeup.

### Expected errors from negative-case/boundary rules — don't chase these

The rules below are *supposed* to fail. A clean, specific error from one
of them is success, not a bug — only a crash (caught by
`Backtrace`/`ErrorLog`) or an unexpected error message/code would be
worth investigating. Audited once, in full, against a real run's log
(every distinct error message cross-checked against its source rule —
see the session history for the methodology): every single error the log
produced traced cleanly to exactly one row below, nothing unaccounted
for. Use this table the same way if a future run's log looks
"noisy" — grep the distinct error messages, match each one here, and
what's left over (if anything) is the only part worth actually reading.

| Error message (client-visible) | Rule | Why expected |
|---|---|---|
| `Data too long for column 'v'` (`ER_DATA_TOO_LONG`) | `ddl_change_column_narrow_refused_check` | Too-many-dims is correctly refused under strict `sql_mode`; `IGNORE` does not refuse it (see `dml_insert_ignore_dim_long_BUG`). For the `CHANGE COLUMN` rule specifically: narrowing when existing data no longer fits is correctly refused outright, not a bug |
| `Incorrect argument type to variable '...'` (`ER_WRONG_TYPE_FOR_VAR`, 1232) | `ddl_hnsw_var_bad_type_refused_check` | `innodb_hnsw_ef_search`/`innodb_hnsw_max_memory` correctly reject a wrong-typed `SET` value (float, negative float, garbage string) |
| `Incorrect key file for table '...'; try to repair it` (`ER_NOT_KEYFILE`, 1034) | Any `_BUG` rule above whose symptom table entry says so | The confirmed-bug signature itself — expected precisely because the bug is still open. If this starts appearing from a rule *not* in the bug table above, that's new and worth investigating |
| `Data cannot be converted to a valid vector: '...'` (`ER_TO_VECTOR_CONVERSION`, 6138) | `dml_insert_boundary_small` (any of its malformed literals: `[]`, extreme magnitude, `nan`, unterminated/missing bracket, trailing/double comma, space-separated), also `dml_vector_val_real_corrupt_check` | Hard parse-level rejection, confirmed safe under both `sql_mode` states — this is the literal doing its job. For the `val_real_corrupt` rule specifically: `DISTANCE()` correctly refuses to read an already-corrupted (0-byte) vector value, same message either argument position |
| `DOUBLE value is out of range in 'distance(...)'` (`ER_DATA_OUT_OF_RANGE`, 1690) | `dml_vector_distance_out_of_range_check` | `DISTANCE()` at a magnitude (2.5e38) that overflows float32 even in the scalar fallback's own per-element subtraction, correctly refused — the same generic float-overflow error every transcendental SQL function shares, not vector-specific, but confirmed reachable through `DISTANCE()` for the first time |
| `Value of type 'numeric, size: ...' cannot be converted to 'vector' type.` (`ER_DATA_INCOMPATIBLE_WITH_VECTOR`, 6136) | `dml_vector_numeric_literal_refused_check` | A bare numeric literal (`1.5` → DECIMAL, `1.5e0` → DOUBLE, `1` → BIGINT) assigned to a `VECTOR` column, correctly refused — distinct trigger from `dml_insert_boundary_small`'s malformed-*string* literals above (wrong SQL type entirely, not a malformed vector string) |
| `Incorrect type for argument v in function GENERATED COLUMN.` (3064) | `ddl_generated_column_vector_refused_check`, `ddl_functional_index_vector_refused_check` | A `VECTOR` column referenced inside a `GENERATED ALWAYS AS (...)` expression or a functional index (`KEY ((LENGTH(v)))`), correctly refused either way — same client-visible message for both, but two genuinely distinct code paths (`pre_validate_value_generator_expr` catches the plain generated-column case earlier; a functional index is what actually reaches `Item_field::replace_field_processor`, confirmed via gcov) |
| `Incorrect arguments to distance` (`ER_WRONG_ARGUMENTS`, 1210) | Any dimension-mismatched `DISTANCE()` call *not* going through the vector-index path (see `ann_query_dim_mismatch_BUG` for the one shape that should raise this but doesn't) | Correct validation on the paths that already have it |
| `Incorrect arguments to <`/`>` | `dml_vector_ordering_refused_check` | Vectors have no natural ordering; refused by design |
| `Incorrect arguments to cast_as_json`/`cast_as_char` | `dml_vector_cast_refused_check` | `CAST`/`CONVERT` to JSON or CHAR isn't supported for `VECTOR`; `CAST ... AS BINARY` works and isn't tested here since it's the working case |
| `Non-scalar (e.g., vector) column '...' cannot be used as key` (6134) | `ddl_unique_key_vector_refused_check` | `UNIQUE KEY` on a `VECTOR` column, deliberately refused |
| `This version of MySQL doesn't yet support 'vector indexes on tables with a CASCADE foreign key'` (1235) | `ddl_cascade_fk_vector_refused_check` | A vector-indexed table with an unrelated FK column carrying `ON UPDATE CASCADE` or `ON DELETE CASCADE`, in either DDL ordering (index added to an existing cascade-FK table, or a cascade FK added to an existing vector-indexed table) — deliberately, conservatively refused (see the design-doc root cause noted on the rule itself: only an FK overlapping the PK could actually cause a problem, narrowing this to just that case is a named future follow-up, not a bug in the meantime) |
| `Incorrect type for argument v in function CHECK CONSTRAINT` (3064) | `ddl_check_constraint_vector_refused_check` | `CHECK` referencing a `VECTOR` column, deliberately refused |
| `This version of MySQL doesn't yet support 'vector indexes on partitioned tables'` | `ddl_partitioned_vector_index_refused_check` | Deliberately refused |
| `This version of MySQL doesn't yet support 'vector indexes on temporary tables'` | `ddl_temporary_vector_index_refused_check` | Deliberately refused |
| `Column '...' cannot be null` | `dml_insert_null_vector_check` | Ordinary `NOT NULL` semantics, nothing VECTOR-specific |
| `Memory capacity of N bytes for 'innodb_hnsw_max_memory' exceeded. The vector index graph was left unchanged.` (`ER_CAPACITY_EXCEEDED`, 3170) | `mem_ceiling_stress`, `ddl_add_index_tight_memory_check`, `ddl_scale_rebuild_builder` (rebuild running while another thread's window is open) | The clean, correct refusal these rules exist to confirm — real allocator pressure against a deliberately tight, live-lowered cap, and (for `ddl_add_index_tight_memory_check`) confirmed to apply genuinely mid-build, not only as an entry pre-check. Never corruption — if this ever comes back as `ER_NOT_KEYFILE` instead under memory pressure, *that* would be the bug to chase (design doc section 19's own transient-vs-corrupt distinction) |
| `Table '...' doesn't exist` (`ER_NO_SUCH_TABLE`, 1146) | `dml_xs_probe_dml` | `xs_probe` is in transit between schemas `test` and `vx2` (another thread's `ddl_xs_rename_roundtrip_check` rename dance) at the instant the statement runs. Expected, a few percent of those calls |
| `Deadlock found when trying to get lock; try restarting transaction` (`ER_LOCK_DEADLOCK`, 1213) | `dml_replace_small_multi`, `dml_replace_small_select`, DML on the probe tables | Several rows REPLACEd in random id order, or `REPLACE ... SELECT` from the same table, against concurrent DML on the same rows: ordinary InnoDB record/gap-lock deadlock (measured 25-60% of the `REPLACE ... SELECT` calls and a quarter of the multi-row ones at `--threads=4` with only DML rules active). RQG maps it to the non-fatal `STATUS_TRANSACTION_ERROR` |
| `LOCK=NONE is not supported. Reason: InnoDB does not support building a vector index with LOCK=NONE; rows written while it is built would not reach the graph. Try LOCK=SHARED.` (`ER_ALTER_OPERATION_NOT_SUPPORTED_REASON`, 1846) | `ddl_ix_add`, `ddl_ix_drop` (the `'NONE'` variants) | Refused for **any** `ADD INDEX`/`DROP INDEX` on a table carrying a vector index, even a regular one. This refusal (`check_if_supported_inplace_alter`) is what the `NONE` variant reaches; it also means the online row-log branch of `prepare_inplace_alter_table_dict` is not reachable through a vector-indexed table |
| `This version of MySQL doesn't yet support 'invisible vector indexes'` (`ER_NOT_SUPPORTED_YET`, 1235) | `ddl_vk_invisible_refused_check` | `ALTER INDEX <vector index> INVISIBLE` is deliberately refused (the answer to the parked "does lighter ALTER INDEX-shaped DDL hurt a vector table" probe: refused cleanly, nothing changes). `ALTER INDEX ... VISIBLE` on an already-visible vector index is accepted |
| `This version of MySQL doesn't yet support 'KEY_BLOCK_SIZE for vector indexes'` (1235) | `ddl_compressed_scale_check` (third alternative) | Once a table that carries a vector index is `ROW_FORMAT=COMPRESSED KEY_BLOCK_SIZE=n`, every later rebuilding ALTER that keeps the index (`FORCE`, `OPTIMIZE`, `ADD VECTOR KEY`, back to `DYNAMIC`) is refused. Known limitation (noted in mtr `vector_offpage`); the first two alternatives (convert `DYNAMIC` -> compressed with the index in place, create compressed) work |
| `Key '...' doesn't exist in table '...'` (`ER_KEY_DOES_NOT_EXITS`, 1176) | `ddl_vk_invisible_refused_check`, `ann_ixp_query`, `ddl_ix_visibility`, `ann_query_index_hint` | The index named in the statement is called something else right now: `ix_label`/`ix_label2` and `vk`/`vk_r` swap names under `ddl_ix_rename`/`ddl_vk_rename`, `ix_label` may be dropped, and `ddl_churn_small` drops `vk_small`/`vk_scale` for a moment (a hint that names a missing key is an error, not a scan) |
| `Duplicate key name '...'` (1061), `Can't DROP '...'; check that column/key exists` (1091), `Duplicate column name '...'` (1060) | `ddl_ix_add`, `ddl_ix_drop`, `ddl_col_add`, `ddl_col_drop`, the `ddl_ftvec_*_BUG` rules | Check-then-act race between two concurrent callers of a guarded procedure (the guard reads `INFORMATION_SCHEMA`, the other caller wins). Same class as the `v8_ensure_*` races above |
| `Unknown column '...'` (`ER_BAD_FIELD_ERROR`, 1054) | `dml_colp_label_use` (`label` while it is `label2`), `dml_colp_extra_use` (`extra_a` while absent), `dml_colp_dml` (the vector column was renamed between the procedure's lookup and its statement), `dml_gcolp_read_gen` (`gv`/`gs` while the cycle has them dropped) | The column is renamed/dropped by a concurrent family-4/5 DDL |
| `ALGORITHM=INPLACE is not supported for this operation. Try ALGORITHM=COPY.` (`ER_ALTER_OPERATION_NOT_SUPPORTED`, 1845) | `ddl_gcol_stored_inplace_refused_check` | Adding a STORED generated column can never be INPLACE. Every call, by design; the rule's second statement (`DROP COLUMN gx`) removes the column in the "should never happen" case that the add succeeded |
| `Can't find FULLTEXT index matching the column list` (`ER_FT_MATCHING_KEY_NOT_FOUND`, 1191) | `dml_ftvec_match_read`, the `_BUG` family | `MATCH(body)` while `vx_fts_probe` has no FULLTEXT index (state S0 of `ddl_ftvec_separate_cycle`) |
| `Query execution was interrupted` (1317) | any rule, via `QueryTimeout` | A statement ran past the reporter's 20 s limit and was killed. The family rules were sized so this does not happen in the default mix (rebuilds use 80-row `vx_scale_probe`, never the 3000-row `vidx_scale`); if it starts happening, a rebuild got too big or a metadata lock is stuck |

## Scope 1: ongoing coverage for confirmed-SAFE behaviour

The rules below were verified live, by hand, during the same session's
negative-case testing pass, found to be *correct* (not bugs), and turned
into ongoing grammar coverage so a future regression in any of them gets
caught by running this grammar again rather than relying on memory of a
one-off manual check. All produce one of the expected errors in the
table above except the three marked ✓, which assert a positive result via
`--validators=CheckFieldValue`.

| Rule | Confirms |
|---|---|
| `ef_search_boundary_check` ✓ | Out-of-range `innodb_hnsw_ef_search` (`0`, `-1`, `100001`) is silently clamped to `1`/`1`/`100000`, never left un-clamped, never an error |
| `dml_vector_self_eq_check` ✓ | `v = v` self-equality holds for every row, an invariant independent of table size — NOT the same shape as `ann_query_eq_lookup_BUG` (`v = <literal>`, which goes through the broken index-lookup path) |
| `dml_savepoint_rollback_check` + `sp_rollback_orphan_check` ✓ | `SAVEPOINT`/`ROLLBACK TO SAVEPOINT` correctly excludes only the post-savepoint insert, a genuinely different code path (savepoint undo) from `dml_txn_rollback_small`'s full-transaction rollback |
| `ddl_alter_narrow_dim_refused_check` | `ALTER MODIFY` NARROWING a `VECTOR` column when existing data no longer fits the new width correctly REFUSES (`ER_DATA_TOO_LONG`), never corrupts, never silently truncates — corrected 2026-09-24: this rule's original name and assertion (`ddl_alter_narrow_dim_check`, claiming a silent, successful truncation to `[1,2]`) was wrong and had been silently misfiring since it was written, never independently re-verified. Confirmed by source: `do_copy_blob()` (`sql/field_conv.cc:293-307`) raises `ER_DATA_TOO_LONG` under strict `sql_mode` whenever narrowing actually drops data — standard, pre-existing MySQL blob-narrowing behavior, not VECTOR-specific and not a bug. Matches `ddl_change_column_narrow_refused_check` below exactly |
| `dml_insert_null_vector_check` | `NULL` into `NOT NULL VECTOR` is always refused |
| `dml_vector_ordering_refused_check` | `<`/`>` on a `VECTOR` column is always refused |
| `dml_vector_cast_refused_check` | `CAST(v AS JSON)` is always refused |
| `ddl_unique_key_vector_refused_check` / `ddl_check_constraint_vector_refused_check` / `ddl_partitioned_vector_index_refused_check` / `ddl_temporary_vector_index_refused_check` | `VECTOR` used somewhere the feature deliberately doesn't support it — `UNIQUE KEY`, `CHECK`, partitioned tables, `TEMPORARY TABLE` |
| `ddl_add_index_tight_memory_check` | `ADD VECTOR INDEX` under a tight `innodb_hnsw_max_memory` ceiling refuses cleanly (never corrupts), confirmed to apply genuinely mid-build via a manual concurrent repro (tightening the cap while a large 20000-row build was already in progress) — the rule itself approximates this with a set-then-alter sequence since RQG threads can't easily coordinate genuine cross-thread timing, then relaxes and retries so `vidx_scale`'s index doesn't stay missing for the rest of the run the way the bug rules deliberately leave their own damage in place |
| `ddl_change_column_narrow_refused_check` | `ALTER ... CHANGE COLUMN` narrowing a `VECTOR` column when EXISTING DATA no longer fits the new width correctly refuses (`ER_DATA_TOO_LONG`), never corrupts — the `CHANGE COLUMN` counterpart to `ddl_alter_narrow_dim_refused_check` above (same scenario, same refusal, different syntax), confirming `CHANGE COLUMN` reaches the identical `Copy_field::get_copy_func()` path as `MODIFY` in both directions (not a syntax workaround for `ddl_alter_widen_dim_BUG`) |
| `ddl_hnsw_var_bad_type_refused_check` | `innodb_hnsw_ef_search`/`innodb_hnsw_max_memory` cleanly reject a wrong-typed value (float, negative float, garbage string) with `ER_WRONG_TYPE_FOR_VAR` — distinct from `ef_search_boundary_check` above, which covers out-of-range *integers*, not wrong *types* |
| `dml_vector_numeric_literal_refused_check` | A bare numeric literal (DECIMAL/DOUBLE/BIGINT-typed, not a `STRING_TO_VECTOR(...)` string) assigned to a `VECTOR` column is always refused — added specifically to close a gcov-confirmed 0% gap in `Field_vector::store(double)`/`store(longlong, bool)`/`store_decimal`, none of which any prior rule ever called |
| `dml_vector_extra_metrics_check` | `DISTANCE(...)` with the `'manhattan'`/`'dot'` metrics (neither HNSW-index-servable, unlike `'euclidean'`) works correctly — added to close a gcov-confirmed 0% gap; every prior rule only ever used `'EUCLIDEAN'`/`'COSINE'`. Extended to also query `vidx_scale` (384-dim) after gcov showed the original `vidx_small` (4-dim)-only variants could never reach the AVX2 SIMD tier — `vector_distance.h`'s `VECTOR_DISTANCE_WIDE_MIN_DIMS = 16` gates that dispatch on dimension count, not call volume |
| `ddl_generated_column_vector_refused_check` | A `VECTOR` column referenced inside `GENERATED ALWAYS AS (...)` is always refused — originally added to close a gcov-confirmed 0/88-line gap in `Item_field::replace_field_processor`, but a re-measurement showed this specific rule doesn't reach that function at all (a plain generated column is rejected by an earlier check, `pre_validate_value_generator_expr`) — kept anyway as its own distinct, genuine coverage of that earlier check; see `ddl_functional_index_vector_refused_check` for the rule that actually reaches the target |
| `ddl_functional_index_vector_refused_check` | A functional index over a `VECTOR` expression (`KEY ((LENGTH(v)))`) is always refused — added after gcov showed `ddl_generated_column_vector_refused_check` didn't reach `Item_field::replace_field_processor` (0/88 gap); this rule does, confirmed via a second gcov pass |
| `dml_prepared_odku_reexecute_check` | A `PREPARE`d ODKU statement (`VALUES(v)`) re-`EXECUTE`d three times against the same duplicate key works correctly and is idempotent — added to close a gcov-confirmed 0% gap in `Item_insert_value::bind_fields`/`eq`/`hash`/`print`; confirmed via re-measurement that `bind_fields` (the substantive vector-relevant path) went 0%→92%, while `eq`/`hash`/`print` are generic `Item` boilerplate driven from unrelated code (comparison-signature hashing, query printing) not worth chasing specifically |
| `ann_query_left_join_check` | A `LEFT JOIN` between the vector-indexed table and a plain side table, filtered on the vector table's own non-key column, works correctly — originally added to close a gcov-confirmed 0/28-line gap in `add_key_fields_for_nj`, but a re-measurement showed a flat 2-table `LEFT JOIN` never reaches it (both call sites require a real nested-join structure, which gets flattened away otherwise) — kept anyway as genuine coverage of the ordinary 2-table outer-join access path; see `ann_query_nested_join_check` for the rule that actually reaches the target |
| `ann_query_nested_join_check` | A parenthesized 3-table nested join (`s LEFT JOIN (a JOIN b ON ...) ON ...`) against the vector-indexed table works correctly — added after gcov showed `ann_query_left_join_check`'s flat 2-table join didn't reach `add_key_fields_for_nj` (0/28 gap); this rule does, confirmed via a second gcov pass |
| `dml_vector_simd_tail_check` | All four `DISTANCE()` metrics (`euclidean`/`cosine`/`manhattan`/`dot`) against `VECTOR(6)` (narrow/SSE tier) and `VECTOR(20)` (wide/AVX2 tier) columns work correctly — added to close a gcov-confirmed gap: every SIMD kernel's scalar *remainder* loop had never executed once, because `vidx_small` (4-dim) and `vidx_scale` (384-dim) are exact multiples of every relevant SIMD width. `6`/`20` are chosen specifically not to be |
| `dml_vector_euclidean_squared_check` | `DISTANCE(..., 'euclidean_squared')` works correctly (squared distance, no `sqrt`) — added to close a gcov-confirmed gap; every prior rule only ever used `'euclidean'`/`'cosine'`/`'manhattan'`/`'dot'`, never the fifth metric |
| `dml_vector_overflow_fallback_check` | `DISTANCE()` at all four metrics, on components at magnitude `1e38` (individually a valid finite float, but overflowing float32 when squared/summed in the SIMD path), returns the correct finite answer — added to close a gcov-confirmed gap in every `*_scalar` kernel's `isfinite()`-triggered fallback path, discovered when a prior write-off of these as "dead code" turned out to be wrong |
| `dml_vector_distance_out_of_range_check` | `DISTANCE()` at magnitude `2.5e38` (still individually storable, but where even the scalar fallback's own per-element subtraction overflows float32 before widening to double) cleanly raises `ER_DATA_OUT_OF_RANGE` (1690) — a distinct finding from the rule above: the scalar fallback isn't overflow-proof either, just has far more headroom |
| `dml_vector_val_real_null_check` | `DISTANCE(NULL, ...)`/`DISTANCE(..., NULL)` both correctly return `NULL` — added to close `Item_func_vector_distance::val_real`'s own NULL-argument short-circuit lines |
| `dml_vector_val_real_corrupt_check` | `DISTANCE()` with an already-corrupted (0-byte) `VECTOR` column value in either argument position raises `ER_TO_VECTOR_CONVERSION` — reuses the session's own confirmed `INSERT IGNORE` corruption bug purely as a coverage vehicle to reach `val_real`'s malformed-vector-content branches, which a wrong-*typed* argument (a plain string, rejected earlier by `resolve_type`) can't reach |
| `ddl_default_expr_vector_refused_check` | A `DEFAULT` expression referencing a vector column (`g INT DEFAULT (LENGTH(v))`) — refused (3064, "...DEFAULT EXPRESSION"). Found by a restricted-context survey: the gating source line is marked `/* LCOV_EXCL_LINE */` in the product tree, i.e. genuinely 0% covered by the shipped suite too, not just this kit |
| `ddl_fk_vector_refused_check` | A vector column as a `FOREIGN KEY` column — refused (6134, same "non-scalar column used as key" gate as `ddl_unique_key_vector_refused_check`, an untested combination rather than a new code path) |
| `dml_vector_aggregate_positive_check` | `COUNT(v)`/`COUNT(DISTINCT v)` — confirmed accepted and correct; `Item_sum::resolve_type` (`sql/item_sum.cc:510-529`) deliberately exempts `COUNT_FUNC`/`COUNT_DISTINCT_FUNC` from the generic vector-argument rejection every other aggregate applies. Positive coverage, not a refusal |
| `dml_vector_raw_ordering_positive_check` | `ORDER BY v` / `GROUP BY v` / `SELECT DISTINCT v` — the raw column, not `DISTANCE(v, ...)`. Confirmed accepted: sorts/groups by the vector's raw byte encoding like any other fixed-width binary type, no vector-space semantics, no index involvement, not a bug. Kept so a future regression (this becoming refused, or a crash) gets caught |
| `dml_vector_stored_procedure_check` | A stored procedure with `VECTOR(n)` `IN`/`OUT` parameters — confirmed the `OUT` value round-trips byte-for-byte from the `IN` value |
| `dml_vector_fts_combined_check` | `FULLTEXT` + `VECTOR` on one table, combined `UPDATE`s (one touching only the FULLTEXT column, one touching only the vector column) — confirmed neither disturbs the other index. Prompted by the design doc's own comparison of the vector aux-id column's design to `FTS_DOC_ID`'s (`vec-hnsw-aux-sub-trx.md` §18); the shipped `vector_alter_add_fulltext.test` only checks DDL + a clean restart, never combined DML — this closes that gap |
| `ddl_fts_vector_index_cycle_check` | `DROP INDEX`/re-`ADD` cycling one of {`FULLTEXT`, `VECTOR`} while the other stays in place — confirmed each drop cleanly leaves the other index fully functional |
| `dml_vector_distance_value_consistency_small_check` / `_scale_check` | Does the `DISTANCE()` value reported for a row returned by `ORDER BY DISTANCE(...) LIMIT 5` match an independent recomputation of `DISTANCE()` on that same row fetched by PK? All four metrics, not just euclidean — euclidean's inner query is confirmed live to use the index (`EXPLAIN` shows "Vector index search"), so it cross-checks the graph traversal's own ranking value against the client-reported one; cosine/dot/manhattan are never index-backed, so for those three this instead checks generic ORDER-BY-vs-SELECT-list expression consistency. Small (SSE tier) and scale (AVX2 tier) variants. Confirmed clean — 0 mismatches across live verification runs |
| `ddl_cascade_fk_vector_parent_side_allowed_check` ✓ | A vector index on the PARENT side of a cascade relationship (child has an ordinary FK with `ON DELETE CASCADE` pointing at it) is correctly NOT refused — the restriction above only ever applies to whichever table actually carries the vector index, never the other side, since cascade delete only ever touches the child's rows |
| `dml_vector_rename_table_safe_check` ✓ | `RENAME TABLE` on a vector-indexed table -- the hidden aux/graph state (genuinely hidden, confirmed it never appears in `SHOW TABLES` at all) correctly follows the rename: `EXPLAIN` still shows the index used under the new name, `vec_aux_verify`'s node count exactly matches the row count afterward (no orphans introduced by the rename itself), and a fresh `INSERT` after the rename correctly reaches the same graph |
| `dml_vector_rename_swap_safe_check` ✓ | The classic "shadow table" atomic-swap migration pattern (`RENAME TABLE a TO tmp, b TO a, tmp TO b`) between TWO different vector-indexed tables -- confirmed both tables' aux/graph state correctly follows through the swap with zero cross-contamination, and fresh inserts into either post-swap table land in that table's own graph, not the other one's |
| `dml_fk_set_null_vector_safe_check` ✓ | `ON DELETE SET NULL` (unlike `CASCADE`, never refused — it can only ever touch the named FK column(s), never the vector column) correctly preserves the vector value byte-for-byte and doesn't spuriously churn the graph, confirmed both single-row and multi-row (4 children cascading off one parent simultaneously) even though the underlying cascade mechanism bypasses `ha_innobase::update_row()` the same way the refused `CASCADE` case would have — the risky code path (vector-column-change detection) is simply never exercised here since the update never touches `v` |
| `v8_ddl_first_add_or_readd` / `v8_ddl_drop_lockNone` / `v8_ddl_combined_drop_add` / `v8_ddl_instant_add` / `v8_ddl_instant_drop` | Branch `vector-persistence-v8`'s rewrite of how `ALTER` interacts with a vector index — five behaviors confirmed live and stress-tested clean under heavy concurrent DML this session (own dedicated `v8_ddl_probe` table, see `init_vectors_hnsw.sql` for the full write-up and the guarded, idempotent procedures these rules just `CALL`): the first-ever `ADD VECTOR INDEX` no longer forces `ALGORITHM=COPY` (`INPLACE` now accepted); `DROP` of the last vector index now **removes** the hidden `percona_vec_aux_id` column outright (v7 retained it); a later, *separate* `ADD VECTOR INDEX` is consequently a genuine fresh build every time, unless `DROP`+`ADD` are combined into one statement, which retains the column/labels instead; dropping the last index can now run genuinely online (`ALGORITHM=INPLACE, LOCK=NONE`), never allowed on v7; and `ALGORITHM=INSTANT` `ADD`/`DROP COLUMN` is usable again once the last vector index (and hidden column) is gone. Each procedure is guarded (checks `INFORMATION_SCHEMA` before acting) and idempotent, so whichever state `v8_ddl_probe` happens to be in when a thread calls it, at most one concurrent caller does real work and the rest are clean no-ops — an occasional benign race error between two of these firing concurrently (duplicate-index/duplicate-column races, or an `INSTANT` attempt losing a race against a concurrent re-add) is expected, not a bug. v8-specific coverage: run against the older `vector-persistence-v7`, `v8_ensure_no_vk_lockNone`'s `LOCK=NONE` and the `INSTANT` procedures would simply be refused every time — harmless, just inert on that branch |

Extended `dml_insert_boundary_small`'s literal list with five more
confirmed-safe malformed shapes (`[1,2,3,4` unterminated,
`1,2,3,4]` missing leading bracket, `[1,2,3,4,]` trailing comma,
`[1,,2,3]` double comma, `[1 2 3 4]` space-separated) — all hard
`ER_TO_VECTOR_CONVERSION` parse rejections, same as the original set.
Extended again 2026-09-24 with four more, this time to close a specific
gcov gap in `vector_conversion.cc`'s `from_string_to_vector`: `''` (bare
empty, no brackets at all — distinct from `'[]'`), `'   '` (all-spaces),
and `'[1,2,3,4] extra'` (trailing content after an otherwise-valid
vector) are three more confirmed-safe `ER_TO_VECTOR_CONVERSION`
rejections; `CONVERT('[1,2,3,4]' USING utf16)` is the one entry expected
to *succeed* — exercises the non-ASCII-charset-input conversion path,
confirmed live it converts and stores correctly.

**Also manually confirmed, not (yet) in the grammar** — needs cross-thread
timing RQG doesn't make easy to express in one rule, or is DDL-refusal-
matrix territory already covered by the shipped mtr suite:
`KILL QUERY` against a connection mid-`ADD VECTOR INDEX` interrupts
cleanly (`ERROR 1317`, full rollback, no corruption); stored
procedures/functions with `VECTOR` parameters/return types work
correctly and validate the same as ordinary columns; `SAVEPOINT` rollback
survives a preceding `START TRANSACTION`; `UNION` combining an ANN query
with a non-ANN query works correctly; a `CTE` wrapping
`ann_query_eq_lookup_BUG`'s query shape reproduces the same bug (not a
separate one); `LOAD DATA INFILE` (needs a physical fixture file, not
expressible as plain grammar-generated SQL) — with `SET v =
STRING_TO_VECTOR(@v)` (required for any non-trivial conversion, same as
`JSON`/`GEOMETRY` columns; the raw text field is otherwise stored
unconverted and hard-rejected by `STRING_TO_VECTOR`'s own parser), a
too-many-dims row correctly raises `ER_DATA_TOO_LONG` (matches the
already-documented correct strict-mode path) and a too-few-dims row
raises the misleading-but-safe generic `ER_NOT_KEYFILE` — a fourth
trigger for the same already-reported "safe rejection, misleading
message" pattern as the ODKU bug (`dml_odku_dim_short_BUG`), not a new
defect. Confirmed no corruption either way: no orphaned row, `CHECK
TABLE` reports OK, the index remains fully rebuildable and queryable
afterward.

## Gap-closing families (cross-schema rename, REPLACE, index/column DDL, generated columns, FULLTEXT + VECTOR, grab-bag)

Added after a function-level gcov comparison of mtr and RQG on the v8-optimizer
build (instrumented tree `bld_v8optimizer_gcov`) listed code paths mtr reaches
and this grammar never did. Seven families, each with a dedicated probe table
or per-thread throwaway table, guarded idempotent procedures
(`test.v9_*`, defined in `init_vectors_hnsw.sql`, same idiom as the `v8_ensure_*`
procedures) wherever DDL walks a table through states, and one inline comment
block in the grammar with the reasoning. Every rule except the `_BUG` ones is in
`query:` and was stable (no crash, no fatal status attributable to it) in
`--threads=4` runs.

| Family / rule(s) | In `query:` | What a failure would mean |
|---|---|---|
| **1. Cross-schema `RENAME TABLE`** — `ddl_xs_rename_roundtrip_check`, `dml_xs_probe_dml` | yes | `test.xs_probe` is moved to schema `vx2` and back (`RENAME TABLE` and `ALTER TABLE ... RENAME TO` forms) by `v9_xs_roundtrip`, one thread at a time (`GET_LOCK`), with an ANN query + row count in each location (`Validate xs_roundtrip_ok = 1`; row 1 is a far anchor nothing else touches, so "nearest to `[1000,0,0,0]` is id 1" must hold in either schema). A failure = the aux/graph table did not follow the base table across the schema change (`vec_aux_rename_tables`, `rebuild_aux_name_with_new_db`). Other threads' DML/ANN reads race the dance via `v9_xs_dml` |
| **2. `REPLACE INTO`** — `dml_replace_small_single`, `dml_replace_small_multi`, `dml_replace_small_select`, `dml_replace_probe_check` | yes | Single-row (existing and new id, `vidx_small` and `vidx_scale`), multi-row with a new id + an existing id + a within-statement duplicate, `REPLACE ... SELECT` (same table and cross table), each followed by an ANN read. `dml_replace_probe_check` is the oracle: on a per-thread table every REPLACEd row must be found at its new position, the count must be 4, and a `LIMIT 3` ANN query must return 3 distinct ids (a stale node for a replaced row would show as a duplicate or a short result). The check passes vacuously if its own setup rows are missing (a `3170` window — see "ceiling windows" below) |
| **3. Regular index + lightweight index DDL on a vector table** — `ddl_ix_add`, `ddl_ix_drop`, `ddl_ix_rename`, `ddl_ix_visibility`, `ddl_vk_rename`, `ddl_vk_invisible_refused_check`, `dml_ixp_*`, `ann_ixp_query` | yes | `vx_idx_probe` (id, label, v + VECTOR KEY): `ADD INDEX ix_label ... ALGORITHM=INPLACE, LOCK=SHARED\|DEFAULT\|NONE`, `RENAME INDEX`, `ALTER INDEX ... INVISIBLE\|VISIBLE` on the regular index, `DROP INDEX`, and `RENAME INDEX vk TO vk_r` on the VECTOR index itself, all under concurrent DML and ANN reads. Findings from running it (all confirmed live, none a bug): `LOCK=NONE` is refused for every index ADD/DROP on a vector table (1846), `ALTER INDEX <vector index> INVISIBLE` is refused (1235), `RENAME INDEX` of the vector index works and ANN keeps working under the new name, `ALGORITHM=INSTANT` is refused for any ALTER on a vector table. A crash or a wrong ANN answer after the vector-index rename would be the signal |
| **4. Column DDL** — `ddl_col_rename_label`, `ddl_col_rename_vec`, `ddl_col_add`, `ddl_col_drop`, `dml_colp_dml`, `dml_colp_label_use`, `dml_colp_extra_use` | yes | `vx_col_probe`: `RENAME COLUMN` of `label` and of the vector column (and back; the vector index follows the column), `ADD`/`DROP COLUMN`, each with `ALGORITHM=INPLACE\|COPY\|DEFAULT`. `ALGORITHM=COPY` rebuilds the vector index while other threads read — this is the shape the PS-11615 note warns about; it ran clean (no crash) in every run. `dml_colp_dml` looks the current vector column name up each call so DML survives the renames; the two `*_use` rules name columns literally and get 1054 while they are renamed/absent (expected) |
| **5. Generated columns on non-vector columns** — `ddl_gcol_cycle_check`, `ddl_gcol_stored_inplace_refused_check`, `dml_gcolp_dml`, `dml_gcolp_read_gen` | yes | `vx_gen_probe`: one `v9_gcol_cycle` (single instance, `GET_LOCK`) adds a VIRTUAL (`ALGORITHM=INPLACE\|COPY\|DEFAULT`) and a STORED generated column over `n`, indexes both, inserts and updates through them, runs an ANN query filtered on a generated column and asserts that every generated value **the ANN query returns** equals its base expression (`Validate gcol_ann_mismatches = 0`, compared NULL-safe with `<=>`: the HNSW read path can return `NULL` for a VIRTUAL column, which a plain `<>` would miss), then asserts the same for the whole table by a plain scan (`Validate gcol_mismatches = 0`; a different read path that never touches the vector index), and drops everything. Before 2026-10-06 only the plain scan was asserted and the ANN query merely counted its rows, so a value wrong only on the HNSW read path (PS-11751) passed. The cycle now also checks the STORED column on the ANN path (hard), the same predicate on the generated column vs. its base expression as a set of ids (`gcol_filtered_ann_set_diff`), the secondary index on the virtual column vs. the clustered scan, and samples 30 rows instead of 3. **5b.** `dml_gcold_dml`, `ann_gcold_check`: tables `vx_gcd_idx`/`vx_gcd_noidx`/`vx_gcd_late` whose generated columns exist from `CREATE TABLE` (gv VIRTUAL indexed / not indexed, gl VIRTUAL over a string, gs STORED; `vx_gcd_late` gets its vector key last), with concurrent DML and checked ANN reads. The virtual-column checks carry `KnownBug=PS-11751`; the stored ones are hard assertions. A failure = a generated value disagreeing with its base column, i.e. `innobase_get_computed_value`/virtual-column rebuild next to a vector index went wrong. (A generated column OVER the vector column is a different, already-covered refusal.) A STORED column cannot be added INPLACE (1845) — that refusal has its own rule |
| **6. FULLTEXT + VECTOR** — `ddl_ftvec_separate_cycle`, `dml_ftvec_match_read`, `dml_ftp_dml` (in `query:`); `ddl_ftvec_*_BUG` (standalone) | safe part yes, `_BUG` no | `vx_fts_probe` starts with neither index. Default mix: the two indexes are added/dropped in SEPARATE statements by a single-instance step procedure, with `WHERE MATCH(body) AGAINST(...)` reads (natural language, boolean mode, MATCH + `ORDER BY DISTANCE`) and DML running concurrently — the first rules to run the FULLTEXT scan itself (`ha_innobase::ft_read`); the pre-existing FTS rules only `MATCH` in a select list on one PK row. A failure = FULLTEXT and vector index interfering. See "The FULLTEXT + VECTOR crash family" below for the `_BUG` rules |
| **7a. Index hints** — `ann_query_index_hint`, `ann_query_hint_nonann_check` | yes | `FORCE/USE/IGNORE INDEX (vk\|PRIMARY)` on ANN shapes with `ExpectVectorAnn`/`ExpectNoVectorAnn` markers set from plans observed live (FORCE/USE `vk` and IGNORE `PRIMARY` keep the vector search; IGNORE `vk`, USE `PRIMARY`, FORCE `PRIMARY` fall back to scan + sort), and on non-ANN shapes without a marker (FORCE `vk` on a shape it cannot serve degrades to a scan). Scoped (`FOR JOIN`/`ORDER BY`/`GROUP BY`) and multi-clause forms carry no marker but are checked by `VectorHintHonoured`: see "Hint scope" below |
| **7b. Temp-table shapes** — `ann_query_tmptable_check`, `ann_query_join_analyzed_check` | yes | `DISTINCT` / `GROUP BY` / `SQL_BUFFER_RESULT` / `UNION` / derived tables / CTE materialising a table that carries the vector column, plus ANN joins after `ANALYZE TABLE`. No marker (routing depends on the shape). Failure = crash or wrong error |
| **7c. `CHECK TABLE`** — `ddl_check_table` | yes | `CHECK TABLE` (plain, `EXTENDED`, `QUICK`, `MEDIUM`, `FOR UPGRADE`) on `vidx_small`, `vidx_scale` and every probe table while DML/DDL run. Expected `Msg_type=status, Msg_text=OK`. **No machine oracle**: `CheckFieldValue` compares numerically and cannot assert a text status, so a non-OK status would not fail a run by itself (a crash or an error would). It was verified OK by hand in every validation run via the server's Com_check counter and a side connection |
| **7d. `CREATE TABLE ... LIKE` / `... SELECT`** — `ddl_create_like_check`, `ddl_create_select_check` | yes | Per-thread table: create (from `vx_idx_probe`, `vidx_small`, `vx_offpage_vec`), load, ANN query, `CHECK TABLE`, drop. The `SELECT` forms add the PK and VECTOR KEY after the fact (a first-ever ADD) or declare both in the CTAS |
| **7e. `OPTIMIZE TABLE` / rebuilds** — `ddl_optimize_table` | yes | Recreate+analyze of several probe tables and `vidx_small` under concurrent DML/ANN |
| **7f. `ddl::Builder` option dimensions** — `ddl_builder_tune`, `ddl_scale_rebuild_builder`, `dml_scalep_dml`, `dml_offpage_*`, `ddl_offpage_*`, `ddl_compressed_scale_check` | yes | `ddl_builder_tune` sets session `innodb_ddl_threads` / `innodb_ddl_buffer_size` / `innodb_parallel_read_threads` to a random in-range combination (they persist on the thread's connection for every later ADD VECTOR INDEX / rebuild, like `ef_search_tune`); `ddl_scale_rebuild_builder` rebuilds the 80-row 384-dim `vx_scale_probe` (INPLACE / `OPTIMIZE` / COPY) with the knobs pinned; `vx_offpage_probe` (LONGTEXT bodies up to 200 KB, `ROW_FORMAT` DYNAMIC/COMPACT/REDUNDANT flips, INPLACE/COPY rebuilds) and `vx_offpage_vec` (`VECTOR(3000)`, the vector itself off-page) exercise `copy_blobs` and "read the vector back from the record"; `ddl_compressed_scale_check` builds a 384-dim table with `ROW_FORMAT=COMPRESSED KEY_BLOCK_SIZE=4` (per-thread). **Do not point rebuild rules at the 3000-row `vidx_scale`**: a COPY rebuild goes through the graph row by row (~3 s per 120 rows on the debug build) and ran past `QueryTimeout` even at 400 rows |

### Ceiling windows and the pre-existing assertion rules

`mem_ceiling_stress` and `ddl_add_index_tight_memory_check` lower the GLOBAL
`innodb_hnsw_max_memory` for ~100 ms, which makes any thread's INSERT into a
vector table fail with 3170 in that window. Found while stability-testing the
families at `--threads=4` (and reproduced on the unmodified pre-existing
`query:` list): four older rules that assert on rows they INSERT into a probe
table failed the run (`STATUS_ENVIRONMENT_FAILURE`, 110) within seconds. They
now (a) use per-thread table names (`recall_check_cluster`,
`dml_vector_rename_table_safe_check`, `dml_vector_rename_swap_safe_check`,
`dml_fk_set_null_vector_safe_check`, `ddl_stats_freshness_check` — two threads
running the same rule at once used to drop each other's fixed-name tables) and
(b) pass vacuously when their own setup rows are missing; `recall_check_cluster`
also pins `innodb_hnsw_ef_search = 500` first (`ef_search_boundary_check`
leaves a connection at 1, where recall collapses by design). `ddl_churn_small`'s
re-ADD check now adds 1 when `vk_small` does not exist (an ADD that lost to a
window leaves no index, and `aux_count_after_readd = 1` failed 2 of 2 full-mix
runs within two minutes).

Still-documented, unchanged noise at `--threads>1` with `ddl_churn_small` in the
mix: its F7 aux-count assertion when two threads' churn races (seen as
`aux_count_after_readd` returning 2), `snapshot_isolation_check` when the
other thread's DROP INDEX lands between its two ANN reads (index search before,
exact scan after: different top-5), and `VectorAnnExplain` after
`mem_ceiling_stress`. The README's standing advice stands: for a run that must
finish clean at `--threads=4` take `ddl_churn_small` out of `query:` with
`--redefine` (the stability runs of the gap-closing families did exactly that:
a 300 s full-mix run at `--threads=4` without it finished `STATUS_OK`; a second one
ended `STATUS_UNKNOWN_ERROR` because `CheckFieldValue` dies on a `Validate` query
that returned an error — here a pre-existing distance-consistency read hitting a
`3170` ceiling window).

### Hint scope (asserted, with a known bug registered)

`IGNORE INDEX FOR ORDER BY (vk)` and `USE INDEX FOR ORDER BY (PRIMARY)` do
**not** stop the optimizer from using the vector index for
`ORDER BY DISTANCE(...) LIMIT n` (`Vector index search` still), while the
unscoped `IGNORE INDEX (vk)` and `FOR JOIN` scopes do. This is a bug (the
vector eligibility check consults `keys_in_use_for_query` only; on an ordinary
index the same hint adds a Sort node). MariaDB 11.8.5 honours the scope.
`mysql-test/suite/percona_vector/t/ann_index_hint_order_by_scope.test` is the
red mtr test.

It is now asserted by the framework instead of merely observed (next section).

## Validators for the vector index

All four are opt-in via `--validators=` and are safe to combine.

| Validator | What it asserts | Needs a marker? |
|---|---|---|
| `VectorAnnExplain` | A hand-written plan expectation: `/* ExpectVectorAnn */` or `/* ExpectNoVectorAnn */` | yes |
| `VectorHintHonoured` | For **every** single-table ANN query that carries `USE/IGNORE/FORCE INDEX [FOR JOIN\|ORDER BY\|GROUP BY]`, the plan matches what the hint clauses *imply* for the vector index | no |
| `VectorAnnEquivalence` | The vector-index answer is consistent with an exact scan of the same snapshot, **including every non-vector column** (generated columns too) | no |
| `VectorAnnErrorParity` | The vector-index access path and its `IGNORE INDEX` scan twin give the same **outcome**: success on both, or the same error on both | no |

### `VectorHintHonoured` -- derive the expectation, don't hand-write it

The vector search is an access path (JOIN scope) that provides the ORDER BY
(ORDER BY scope), so it is allowed only if the hints leave `vk` available in
both scopes. Per scope: `USE`/`FORCE` lists restrict to the union of their
names, `IGNORE` removes names (and wins), an unscoped hint applies to every
scope, `GROUP BY` scope is irrelevant. `FORCE INDEX ... FOR ORDER BY` has no
agreed plan and is never asserted. The semantics live in
`GenTest::VectorQuery::expected_vector_use` and are pinned by
`t/vector_validators.t` (the full kind x scope matrix).

Why this exists: the FOR ORDER BY bug above sat in plain sight for a long time
because `VectorAnnExplain` is opt-in -- an untagged query is unasserted, and a
plan-semantics bug returns the same rows, so no result validator can see it.

**Known-bug registry (XFAIL/XPASS).** A check that asserts correct behaviour
fails on every run once a bug is known. Registered bugs (in
`VectorHintHonoured.pm`, `%KNOWN_BUGS`) describe the region of hint space they
affect: a mismatch inside it is an **XFAIL** (logged once per 100, counted, run
continues), and the same query behaving correctly is an **XPASS** ("appears
fixed, remove its marker"). Currently registered: `PS-11626`
(JOIN scope keeps `vk`, ORDER BY scope drops it, plan still uses it).
`VectorAnnExplain` accepts the same convention explicitly:
`... /* ExpectNoVectorAnn */ /* KnownBug=PS-NNNNN */`.

| Environment variable | Effect |
|---|---|
| `VECTOR_KNOWN_BUGS_STRICT=1` | an XFAIL **fails** the run -- proves the check still detects the bug (red-test mode) |
| `VECTOR_XPASS_FAIL=1` | a **streak** of unexpected passes **fails** the run -- CI: stale markers must be removed |
| `VECTOR_XPASS_STREAK=N` | consecutive correct results (no expected failure in between) needed before "appears fixed" is reported or `VECTOR_XPASS_FAIL` fires; default 25 |

A single correct result never counts as evidence that a bug is fixed: it can be a
coincidence (`0 == 0` for a zero row, a plan that did not reach the bug, a filter
that selected the same rows by chance). The streak resets on every expected
failure for that bug id.

`CheckFieldValue` supports the same convention: `/* Validate 1 = 0 for row 1 */
/* KnownBug=PS-11780 witness=2 */` makes a violation an expected failure, and a pass
counts toward the XPASS streak only when field 2 of the same row is > 0 (the
*witness*: rows examined), so a vacuous pass -- nothing selected, cycle lock not
taken -- is neither reported nor counted. `CheckFieldValue` also now skips a
`Validate` query that errored (it used to die dereferencing the missing result
set).

Counts are per worker process and are logged periodically (first occurrence, then every 100th, as `expected failure #N`): RQG workers do not run `END` blocks, so there is no end-of-run summary. A mismatch **outside**
any registered region (for instance an unscoped `IGNORE INDEX (vk)` not
honoured) is a hard failure.

### Oracle trap: an indexed generated column rewrites the "base" predicate

When a generated column is **indexed**, the optimizer rewrites a predicate whose
expression matches the column's definition into the column itself:
`WHERE n * 2 > 14` is planned as `Filter: (gv > 14)`. A check that compares
"`gv > K` vs `n * 2 > K`" therefore compares the column with itself and is
vacuous on exactly the tables where the column is indexed (found 2026-10-06).
The filtered-ANN checks write the base side as `n + n` / `1 + n`, which do not
match the stored expression; confirm with `EXPLAIN FORMAT=TREE` if you change
them. (The plain `gv <=> n * 2` comparison in a scan check is not rewritten.)
Side effect that mattered for PS-11751 (fixed in `c0f76a5ecf7`, 2026-10-20): on a table with an indexed virtual
column, an ANN query filtered on the BASE expression `n * 2 > 14` returned the same
wrong (empty) set as one filtered on `gv`, because it is rewritten to `gv`.

### `VectorAnnErrorParity` -- same outcome on both access paths

The bug class: an error only one path notices. PS-11580 was exactly that: the HNSW
path swallowed a dimension mismatch that `DISTANCE()` raised correctly everywhere
else, so `ORDER BY DISTANCE(...) LIMIT n` returned an **empty set** where the scan
raised `ER_WRONG_ARGUMENTS`. A result-comparing validator cannot see it (an empty
set is a plausible approximate answer) and an error mapper never sees the query that
did *not* error.

For every single-table ANN query the validator runs the scan twin (same statement,
vector index ignored) on the **worker's own connection**, so `sql_mode`,
`optimizer_switch` and `ef_search` are the ones the original ran under, and compares
outcomes: `BOTH_OK`, `MATCH` (same error), `SKIP`, `MISMATCH` (success vs. error, or
different errors; `STATUS_CONTENT_MISMATCH`). The twin is a plain consistent read, so
it takes no locks and cannot deadlock with or roll back the worker's transaction.
A query that errored is always checked; a successful one every
`VECTOR_PARITY_EVERY`-th time (default 5). `SKIP` covers errors that may legitimately
differ: lock wait/deadlock/killed/connection loss, table/column/index gone mid-check
(`ddl_churn`), and data-dependent `DOUBLE` overflow (1690) raised only for a row the
scan visits. Extra numbers: `VECTOR_PARITY_SKIP=1234,5678`. Opt out with
`/* NoVectorParity */`. Views, joins and derived tables are not parseable and are
skipped (the in-statement oracle below covers them). Progress is logged per worker as
`VectorAnnErrorParity progress ... outcomes{BOTH_OK=.., MATCH=..}`.
Negative control (2026-10-07, real server): ANN claimed success while the twin raised
1210 => `MISMATCH` (the PS-11580 pattern); different errors, and an error claimed for a
valid query, are caught too; transient errors are skipped.

### `VectorAnnEquivalence` -- an oracle for approximate search

HNSW is approximate, so exact comparison (`Transformer`,
`ResultsetComparator`) is wrong: the index may legitimately miss a true
neighbour. What it may not do is *contradict the data*. For
`SELECT .. FROM t [WHERE w] ORDER BY DISTANCE(v,q,m) LIMIT n` the validator
runs, on a private helper connection inside one `START TRANSACTION WITH
CONSISTENT SNAPSHOT`, the query as written and an exact twin with all vector
indexes ignored (no LIMIT), then requires of the index answer: at most `n`
rows, no duplicate ids, every id present in the exact result, each reported
distance equal to that id's exact distance (relative tolerance 1e-4),
distances non-decreasing, and **every non-vector column equal to the value the
exact scan reads for the same primary key** (read from `information_schema`, so
it covers whatever the table has, not what the query selected; capped by
`VECTOR_EQUIV_MAX_COLS`, default 24). That last check catches a column that is
only wrong when the row is fetched through the vector index (PS-11751, fixed in
`c0f76a5ecf7`: verified on release and debug, about 600,000 rows, 0 wrong). Since that fix a
mismatching column, virtual or not, is a hard failure; the validator no longer classifies
virtual-column mismatches as a known bug. Recall (|index ∩ true top-k| / k) is logged
(`mean_recall`) but never fails the run. Progress is reported per worker as
`VectorAnnEquivalence progress (pid N): checked=.. mean_recall=.. skipped{reason=count,..}`
on the 1st check and every 50th (grep the run log for `progress`; a worker with
no such line ran fewer than one check -- look at its `skipped{}` reasons). Violations return
`STATUS_CONTENT_MISMATCH` and print both result sets.

This targets the failure class every plan check is blind to: dangling graph
nodes after DML / rollback / online DDL, stale candidates, wrong visibility.

Safe by construction: separate connection (the worker's session variables and
transaction are untouched); skips queries with hints (that is
`VectorHintHonoured`'s territory), `@var`, `RAND/NOW/UUID`, tables without
exactly one vector index or a single-column primary key, tables over
`VECTOR_EQUIV_MAX_ROWS` (default 5000); any helper-side error (concurrent DDL,
lock timeout) is a skip, never a verdict; a violation is re-checked against the
index name so a `ddl_churn` swap is not reported. Throttled by
`VECTOR_EQUIV_EVERY` (default 3). Opt a query out with
`/* NoVectorAnnEquivalence */`.

Recommended default:

```bash
--validators=CheckFieldValue,VectorAnnExplain,VectorHintHonoured,VectorAnnEquivalence,VectorAnnErrorParity
```

Default-mix evidence (2026-10-05): the full default grammar, 4 threads, 300 s,
on both `bld_mvp` (since replaced by `bld_mvp_debug` / `bld_mvp_non_debug`) and `bld_v8optimizer`, with only these two validators
enabled: ~50-60 equivalence checks and ~20 hint decisions per build, 0
violations (DDL churn only produced skips). That is a no-false-positives
check, not a soak -- raise `--duration` for volume. Not validated: hinted
queries with aliases/joins (counted as `skip_not_single_table_ann`).

Tests: `perl t/vector_validators.t` (82 server-less checks incl. negative
cases). Live-verified against both `bld_mvp` (now `bld_mvp_debug` / `bld_mvp_non_debug`) and `bld_v8optimizer`: the whole
hint matrix, 300+ equivalence checks under a concurrent insert / delete /
update / rollback writer (no false positives, mean recall 0.999), and
injected phantom-row / duplicate-id / wrong-distance answers are all caught.

### The FULLTEXT + VECTOR crash family (standalone, not in `query:`)

`ALTER TABLE ... ADD FULLTEXT KEY ft (body), ADD VECTOR KEY vk (v) TYPE hnsw (...)`
in ONE statement is the shape behind PS-11623, a crash (`ddl0loader.cc:273`,
assertion `stage != nullptr` in `ddl::Loader::~Loader()` <-
`ddl::Context::build` <- `ha_innobase::inplace_alter_table_impl`) that is fixed in
9.7.4-4. It was first seen under a 40-table pstress run with a concurrent `MODIFY COLUMN`
on the vector column, and later reduced to a deterministic repro (another table's loaded
graph exhausting `innodb_hnsw_max_memory`), so a crash from these rules is now a regression. Rules (all `_BUG`-suffixed, defined in the main
grammar, selected by `vector_index_hnsw_ftvec_bug.yy`):
`ddl_ftvec_combined_add_ft_first_BUG`, `ddl_ftvec_combined_add_vk_first_BUG` (both
orders, guarded: only act from the no-index state), `ddl_ftvec_combined_add_unguarded_BUG`
(the raw statements, so concurrent callers race each other into duplicate-key
refusals like the original run's "two failed attempts, then the crash"),
`ddl_ftvec_combined_drop_BUG`, `ddl_ftvec_normalize_BUG` (back to the no-index
state), `ddl_ftvec_modify_vec_same_dim_BUG` (the original run's third racer, same
dimension so it does not hit the known widening corruption) — run together with
the `MATCH` / ANN / DML traffic of family 6.

```bash
perl runall-new.pl --mysqld=--sql-mode=ONLY_FULL_GROUP_BY,STRICT_TRANS_TABLES,NO_ZERO_IN_DATE,NO_ZERO_DATE,ERROR_FOR_DIVISION_BY_ZERO,NO_ENGINE_SUBSTITUTION --basedir=<bld> \
  --grammar=conf/vector_index_hnsw/vector_index_hnsw.yy \
  --redefine=conf/vector_index_hnsw/vector_index_hnsw_ftvec_bug.yy \
  --gendata=conf/vector_index_hnsw/vector_index_hnsw.zz \
  --post-gendata-sql=conf/vector_index_hnsw/init_vectors_hnsw.sql \
  --threads=4 --duration=240 --queries=100000000 \
  --validators=CheckFieldValue --reporter=ErrorLog,QueryTimeout --mtr-build-thread=<n>
```

`--threads` must be at least 2. A crash comes back as `STATUS_SERVER_CRASHED`
(101); keep the server's error log (the assertion text is the identification).

**Observed so far** (debug build `bld_v8optimizer`, source commit 4293927119e, `vx_fts_probe` with 100 rows): 8 runs - 3 x 150 s at 4 threads, 3 x 240 s at 8 threads, 2 x 240 s at 16 threads - about 1,200 successful top-level combined `ADD FULLTEXT` + `ADD VECTOR KEY` ALTERs (both orders) plus a few hundred through the guarded procedures, with `MATCH` / ANN / DML traffic and `MODIFY COLUMN` racing them: **0 crashes, 0 reproductions, every run `STATUS_OK`**. The crash is therefore still "confirmed real from the preserved pstress backtrace, not reproducible from SQL here"; what this family adds is a ready-made, cheap way to keep trying it on other builds (the ASan build cannot currently be driven by `runall-new.pl`: its tree has no `lib/plugin`, `mysql` client or `mysqldump`). What is NOT reproduced is the original run's 40-table setup and its concurrent dimension-WIDENING `MODIFY COLUMN` (widening is the known corrupting shape `ddl_alter_widen_dim_BUG`; it would poison the probe table for the other rules in the same run), so a same-dimension `MODIFY` is used instead.


### Checked nothing is not OK

A check that could not judge anything says **no verdict**, never `OK` or `XPASS`: a missing or empty table, a plan that scans, a table so small that the
scan was the only sensible plan, or probes that could not run. A reporter that got no verdict for any table fails the run with `STATUS_TEST_FAILURE` (24),
which ranks below the crash and corruption statuses and so never hides them. This applies to `VectorRecallDrift`, `VectorOwnVectorSweep`,
`VectorRestartCheck` and `VectorMemoryAccounting`; their log-only switches also switch this off (for `VectorMemoryAccounting`, a server without
the variable only fails with `VECTOR_MEM_REQUIRE=1`). Validators run inside the worker threads and have no end-of-run step, so they cannot fail a run for
checking nothing: read the `checked=` / `pass=` counts in their progress lines.

### Checks and the memory cap: `CheckStart` / `ExcuseIfCapped`

`innodb_hnsw_max_memory` is global, and some rules lower it for a moment. While it is down, other threads' loads are refused
(error 3170) and their index reads can fail, so a check on what a thread just built would fail on a healthy server. A rule that
can be hit this way runs `DO 0 /* CheckStart */` before its first load and marks its checks `/* ExcuseIfCapped */`.
`CheckFieldValue` then excuses a failed check only if that thread got error 3170 after the baseline, and logs the first and
every hundredth excuse. A new rule that loads a table and checks it needs both tags.

A check that reads variables filled earlier in its rule (`SELECT ... INTO`, a procedure's results) is tagged
`/* SkipAfterError */`: if any statement after `CheckStart` errored, the values are stale or the procedure's passing
defaults, so the check is skipped (logged) instead of counted as a pass.

## Family 9: optimizer shapes (PS-11212 optimizer)

Tables `vx_opt_a` / `vx_opt_b` (~40 rows, secondary indexes `kk`/`cc`, vector key `vk`) so
`LIMIT` values around 20..60 straddle the table size, where the optimizer's
"`LIMIT` < `table_records`" heuristic flips between the vector index and scan + sort.
Rules (all in `query:`): `dml_opt_dml`; `ann_opt_limit_vs_size` (`LIMIT n`,
`LIMIT n OFFSET m`, `LIMIT m, n`, ref/range/index-merge/IN predicates);
`ann_opt_window` (ROW_NUMBER/RANK/COUNT/SUM/LAG over the ANN rows); `ann_opt_lateral`;
`ann_opt_join_shapes` (STRAIGHT_JOIN with the vector table first and second, LEFT JOIN
with an offset, `SQL_CALC_FOUND_ROWS`); `ann_opt_explain` (TREE, JSON, ANALYZE and
traditional, including `EXPLAIN` of `UPDATE`/`DELETE ... ORDER BY DISTANCE`);
`ann_opt_toggles` (12 `optimizer_switch` flags off -> query -> on, in one physical line);
`ann_opt_view` (per-thread view `v_opt_<pid>`, `CREATE OR REPLACE`); `ann_opt_error_shapes`
(wrong-dimension, empty, non-numeric, NULL and non-vector query vectors, bad metric, and
writes of a too-short vector -- the queries `VectorAnnErrorParity` is for);
`ann_opt_oracle` (see below).

**In-statement oracle** for shapes no validator can parse (joins, LATERAL, derived tables,
views): ONE statement runs the index answer and the `IGNORE INDEX` answer as two CTEs and
returns the size of the symmetric difference of their id sets, validated
`<= 4` of 5 (approximate search: a tolerance, not equality; an empty or badly wrong set
gives 5). The same oracle runs under four toggled switches. Whether it fires on a real
wrong-result bug was argued from construction, not demonstrated on a buggy build.

Verified 2026-10-07 (4 threads, these rules + all four validators): `bld_mvp_non_debug`
240 s and `bld_mvp_debug` (new assertions active) 420 s both `STATUS_OK`; ~8,500 parity
checks on the debug run, 0 mismatches. About 1,500 of the single-table queries per worker
did not use the vector index (`LIMIT` >= table size etc.), which is by design.

## Family 12: `OPTIMIZE TABLE` under test

On this build `OPTIMIZE TABLE` is a full recreate + analyze, so it rebuilds the whole HNSW graph. Before this
family the grammar only *ran* it (`ddl_optimize_table`, `ddl_scale_rebuild_builder`, ...: about 870 a hour
on a release build) and nothing checked what the rebuild produced. Each rule works on its **own private
table** (the name carries the worker's pid), so concurrent DML cannot make a before/after comparison noisy.

| Rule | In default `query:` | What it asserts |
|---|---|---|
| `ddl_optimize_oracle` | yes | Random table with the PS-11623 shape (vector key, then a btree declared after it), churned by DELETE + UPDATE, then rebuilt. Same row count, same content checksum, same exact-scan top-k **distances**, a complete ANN answer (LIMIT rows, or all rows when fewer) and at most one row beyond the exact k-th distance. |
| `ddl_optimize_after_deletes` | yes | The PS-11780 shape (insert a cluster of identical vectors, delete it, insert near-identical rows). The ANN answer before the rebuild is a `KnownBug=PS-11780` XFAIL/XPASS (short in about 55% of trials today); **after** the rebuild it must always be complete (hard assertion). |
| `ddl_optimize_tight_memory` | **no** (`mix_optimize_ceiling.yy` only) | PS-11623 regression: `SET GLOBAL innodb_hnsw_max_memory = 1` while another table's graph is loaded, then `OPTIMIZE` of a vector + btree table. **Crashes the server today** (`ddl0loader.cc:273`, release and debug); a clean run means the fix works. Afterwards the table must be intact and the ANN answer complete. |

Focused mixes: `mix_optimize.yy` (rules 1 and 3 plus background traffic) and `mix_optimize_ceiling.yy`
(adds rule 2 and `mem_ceiling_stress`; the regression test for PS-11623, fixed in 9.7.4-4: a clean run means the fix holds, builds older than 9.7.4-4 crash). Use them with `--redefine`.

**Measured when the rules were written (release, 2026-10-08)**
- `OPTIMIZE` clears the PS-11780 state: 40 trials, 22 short before the rebuild (5 of them with 0 rows),
  **0 short after**. That fits the "dead nodes persist in the old graph" explanation, and makes `OPTIMIZE`
  (or `ALTER TABLE ... FORCE`) a workaround.
- `ddl_optimize_oracle`: 150 of 150 instances pass; negative controls: a rebuild that loses a row, alters one
  vector or alters one label fails it, a no-op passes. Rule 3's hard check fails in 42 of 60 instances when
  `OPTIMIZE` is replaced by a no-op, and in none with the real one.

**Oracle trap (cost 24 failures out of 150 before it was caught)**: the first version of rule 1 set every
churned row to ONE vector (the random vector was generated once in Perl, not per row). That made a cluster of
identical vectors, and comparing the ANN and exact answers **by id** then fails on arbitrary tie-breaking even
though data, checksum and exact answer were unchanged. Compare by DISTANCE, and give each row its own value
with `RAND()` in SQL. Related grammar gotchas found while writing these rules: the grammar parser splits
alternatives on `|` even inside a Perl block (use another separator in `CONCAT`), and a user variable
survives from one rule instance to the next, so reset it first.

## Streaming and drift: the `VectorRecallDrift` reporter (Family 14)

Everything else in this kit checks an answer at one instant. This family watches the index **over time** while other threads stream
inserts, updates and deletes into it, and writes a time series so a slow loss of recall or graph connectivity is visible instead of being
averaged away (the per-worker `mean_recall` in `VectorAnnEquivalence` is cumulative and hides it).

Pieces, all additive (nothing in the default mix changed):
- `conf/vector_index_hnsw/init_stream.sql` -- standalone init (use with `--skip-gendata`): `vx_stream` (4-d, M = 16, 2000 seed rows, cap 4000),
  `vx_stream_m4` (4-d, M = 4), `vx_stream_hd` (128-d, M = 16, 1000 seed rows, cap 2000) and two data shapes: `vx_stream_cl` (20 tight clusters,
  +-2 noise) and `vx_stream_dup` (only 50 distinct points, about 40 identical copies each). Seed rows are labelled `seed` and never touched.
- `conf/vector_index_hnsw/mix_stream.yy` -- `--redefine` mix: `dml_stream_insert` (grows each table from 50% to 100%), `dml_stream_churn`
  (deletes and updates rows labelled `s`), `ann_stream_query`. Vectors are distinct (recall is tie-free) except in the `_dup` and `_cl` tables, where
  everything is compared by DISTANCE and query vectors are taken from the stored data (a stored row plus 1% noise) instead of uniformly at random.
- `lib/GenTest/Reporter/VectorRecallDrift.pm` -- every `VECTOR_DRIFT_INTERVAL` seconds (default 30) per table: rows, recall@10 and @100 (by
  DISTANCE, exact scan in the same statement), completeness, **reachability** (40 `seed` rows each queried at their own vector, the nearest must be
  distance 0; one retry), ANN latency p50/p95 against the exact scan, cumulative DML counts and the **turnover** `(updates + deletes) / rows`.
  Unit tests: `t/vector_reporters.t`.

```
VECTOR_DRIFT_TABLES=vx_stream,vx_stream_hd,vx_stream_m4,vx_stream_cl,vx_stream_dup VECTOR_DRIFT_INTERVAL=20 perl runall-new.pl --mysqld=--sql-mode=ONLY_FULL_GROUP_BY,STRICT_TRANS_TABLES,NO_ZERO_IN_DATE,NO_ZERO_DATE,ERROR_FOR_DIVISION_BY_ZERO,NO_ENGINE_SUBSTITUTION --basedir=<build> \
  --grammar=conf/vector_index_hnsw/vector_index_hnsw.yy --redefine=conf/vector_index_hnsw/mix_stream.yy --skip-gendata \
  --post-gendata-sql=conf/vector_index_hnsw/init_stream.sql --threads=4 --duration=420 \
  --reporter=Backtrace,ErrorLog,QueryTimeout,VectorRecallDrift --validators=VectorAnnEquivalence,VectorAnnErrorParity --mtr-build-thread=<free>
```
Read the `VectorRecallDrift t=... table=... recall@10=... turnover=...x` lines as a curve: recall against turnover is the "when must I rebuild" number.

What fails the run: a persistent reachability miss and a short ANN answer (`VECTOR_DRIFT_ENFORCE`, default `reach,complete`); recall is only logged
(add `recall` to enforce it, floor `VECTOR_DRIFT_RECALL_FLOOR`, default 0.90). `VECTOR_DRIFT_EXPECT_FAIL` lists known failures that are logged as XFAIL
and do not fail the run (default: the 128-d table's reach and rebuild gap, and the duplicate-heavy table's reach, short answers and rebuild gap, and the
clustered table's rebuild gap); set it to `none` to check a fix.

**When the verdict is delivered.** The reporter never returns a failure status while the run is going: RQG stops the periodic reporting
process for good when a periodic reporter returns one above `STATUS_CRITICAL_FAILURE`, which used to end the time series at the first failure
(SIFT and MiniLM soak runs, 2026-10-12: no sample after the first `reach` failure, just as recall started to decay). Every failure and expected
failure is appended to `<vardir>/vector_recall_drift.state`; at the end of the run `report()` prints the tallies (`expected failures (XFAIL) over
the run: ...`, `N unexpected failure(s) over the run (...)`) and returns `STATUS_ENVIRONMENT_FAILURE` if there was an unexpected one.
`VECTOR_DRIFT_FAIL_FAST=1` restores the old stop-at-first-failure behaviour.

Two further checks are **off by default** and cost extra time:
- **Rebuild delta** (`VECTOR_DRIFT_REBUILD_EVERY=N`, every Nth sample of a table, tables up to `VECTOR_DRIFT_REBUILD_MAX_ROWS`, default 6000): copies the
  table to a private `<table>_rb<pid>`, builds a FRESH vector index over the same rows and asks the same 20 queries of both. It logs
  `rebuilt@10=... delta=...` (rebuilt minus live); `rebuild` in `VECTOR_DRIFT_ENFORCE` fails the run when the delta exceeds `VECTOR_DRIFT_REBUILD_MAX_DELTA`
  (default 0.15). This separates "the index is bad in absolute terms" (a hard dataset: delta 0) from "the index is worse than it needs to be" (what churn does).
  The copy is dropped on every path. Checked live: untouched tables delta +0.000; 128-d after 2.4 turnovers +0.140; after `OPTIMIZE` +0.005.
- **Latency** (`latency` in `VECTOR_DRIFT_ENFORCE`): the index p95 above both the exact scan's p50 and 5 ms, for `VECTOR_DRIFT_LATENCY_SAMPLES` (default 3) samples
  in a row, on tables of at least 1000 rows. An index that is no faster than not having one is a defect; a single slow sample is just a loaded machine.

**Known-failure shape: `vx_stream_dup`.** With no churn at all, K = 100 returns exactly 40 rows (one point's worth of identical copies) and a few
never-modified rows are unreachable; a freshly built index is no better (delta <= 0). That is PS-11780's static-duplicate case (missing edges), a different
mechanism from the churn loss (stale nodes, PS-11823), which is why the two are kept apart in the expected-failure list.

**What it found (2026-10-12, release build):** on the 128-d table recall@10 falls from 0.975 to 0.53 over 7 turnovers and some never-modified
rows become unreachable (nearest distance about 8 instead of 0); the 4-d tables stay at 1.000. A controlled single-connection experiment (128-d,
constant 2000 rows, 12 rounds of churn) gives recall@10 0.913 -> 0.647 on Percona at the default `ef_search` and 0.843 -> 0.947 on MariaDB 11.8.5
with the same procedure; update-only and delete+insert-only churn both degrade, insert-only growth does not; `OPTIMIZE` restores about 0.90.
Same family as PS-11780 (dead nodes). Write-up draft: `ps_hnsw_recall_degrades_under_update_delete_churn_JIRA.md` (outside the repo, not posted).

**Before running it on a shared machine:** pick an `--mtr-build-thread` that is not in use (`ss -ltn`; the port is `10000 + 10 * thread`), and
remember the other sessions' sweeps read `conf/vector_index_hnsw/*` from this same working tree at the start of every run.

### `ann_dup_churn_anchor_check`: the PS-11780 wrong-answer regression test (default mix)
A private-table rule: 500 random rows plus one `seed` row at `[100,0,0,0]`, then 150 cycles of churn on copies of one vector, then a query exactly
at the seed row. Assertion 1 (the index returns the seed row) is registered as `KnownBug=PS-11780`: it fails in about 40% of instances today
(XFAIL, logged) and becomes an "appears fixed" XPASS streak once the bug is fixed. Assertion 2 (after `OPTIMIZE TABLE` it finds it) was a hard check ("a rebuild always cures it"). That holds only once the duplicate copies are gone: while MORE THAN 2*M identical
vectors are still in the table (17 for M = 8, 33 for M = 16), `OPTIMIZE` and `ALTER ... ADD VECTOR KEY` build the same disconnected graph again, the copies are an island, and a full index scan returns exactly the
copies (17 of 518 rows). Measured 2026-10-13 on vector-mvp `5c30ac32877` and on the pre-fix `899b549c8d8`; the churn leaves 17+ copies in about 1 instance in 500, which is how the first `combinations.pl` sweep
found it. It is PS-11780's mechanism, so the assertion is now `KnownBug=PS-11780` and the sweep logs it instead of stopping. Costs about one second an instance on a release build. Negative controls: no churn passes 20 of 20; a wrong id fails; with `OPTIMIZE`
replaced by a no-op the second verdict fails as often as the first. Scope: duplicates plus deletes (PS-11780), not the gradual loss under
UPDATE/DELETE on distinct vectors (PS-11823, see the Family 14 reporter).

## Structured data shapes and the own-vector sweep (Family 15)

Every family above feeds the index either uniform noise or, in `init_stream.sql`, 20 tight clusters and 50 duplicated points. None of the
unreachable-node bugs found so far needs noise: PS-11828 needs the regular `RAND(n + i)` pattern, PS-11780 needs clusters or duplicates, and PS-11888
needs a line filled by several threads at once. The oracles that exist also look at answers, not at whether a row can be found at all: the
reporter's reachability probe samples 40 rows once per interval, which cannot see a loss of 0.2%. This family adds the shapes and a full sweep.

Pieces, all additive (nothing in the default mix changed):
- `conf/vector_index_hnsw/init_shapes.sql` -- standalone init (use with `--skip-gendata`): `vx_shape_ticket` (8-d, row n has component i = `RAND(n + i)`,
  exactly the PS-11828 table, M = 16, 2000 seed rows), `vx_shape_line` (4-d, row n = base + n * 0.0007 * direction, evenly spaced points on one line,
  M = 16, 2000 seed rows) and `vx_shape_ctr`, a counter per table. Same columns as `init_stream.sql` (`id`, `label`, `v`), so `VectorRecallDrift` works unchanged.
- `conf/vector_index_hnsw/mix_shapes.yy` -- `--redefine` mix: `shape_insert_line` / `shape_insert_ticket` take a block of 32 consecutive positions from the
  counter table (`UPDATE ... SET n = LAST_INSERT_ID(n + 32)`, then one `INSERT ... SELECT` of those positions), so with `--threads` > 1 neighbouring blocks of
  the same line are written by different threads at the same time (the PS-11888 pattern); `shape_ann_query` is the query traffic. Insert-only: every row of
  both labels (`seed`, `s`) is a stable set, so it can be probed.
- `lib/GenTest/Reporter/VectorOwnVectorSweep.pm` -- at the END of the run, for every row of each table in `VECTOR_OWN_TABLES` (default
  `vx_shape_ticket,vx_shape_line`; `VECTOR_OWN_MAX_ROWS`, default 20000): `ORDER BY DISTANCE(v, <the row's own vector>) LIMIT 1` through the index, the
  nearest must be at distance 0 (a row with the same vector is as good). Each miss is retried at `innodb_hnsw_ef_search = 100000` (found = the default
  width was too narrow; not found = the graph cannot reach the node) and counted per `label`, so a row lost to LATER inserts (`seed`, the PS-11828 mechanism)
  is told from a row lost as it was inserted (`s`, PS-11888). Status: `STATUS_ENVIRONMENT_FAILURE` for a table with misses that is not listed in
  `VECTOR_OWN_EXPECT_MISS` (the known-bug list); a listed table with no misses prints `XPASS` (the bug looks fixed); `VECTOR_OWN_ENFORCE=0` only logs.
  Unit tests: `t/vector_reporters.t`.

```
VECTOR_DRIFT_TABLES=vx_shape_ticket,vx_shape_line VECTOR_DRIFT_REACH_LABEL=s VECTOR_DRIFT_INTERVAL=30 perl runall-new.pl --mysqld=--sql-mode=ONLY_FULL_GROUP_BY,STRICT_TRANS_TABLES,NO_ZERO_IN_DATE,NO_ZERO_DATE,ERROR_FOR_DIVISION_BY_ZERO,NO_ENGINE_SUBSTITUTION --basedir=<build> \
  --grammar=conf/vector_index_hnsw/vector_index_hnsw.yy --redefine=conf/vector_index_hnsw/mix_shapes.yy --skip-gendata \
  --post-gendata-sql=conf/vector_index_hnsw/init_shapes.sql --threads=4 --queries=100000000 --duration=180 \
  --reporter=Backtrace,ErrorLog,QueryTimeout,VectorRecallDrift,VectorOwnVectorSweep --mtr-build-thread=<free thread>
```
Always pass `--queries=100000000`: RQG's default of 1000 per thread ends the run within a minute and `--duration` never applies.

First result (release build of tree 5c30ac32877, 4 threads, 180 s): `vx_shape_ticket` 6000 rows, **10** rows cannot find themselves (ids 512, 513, 514,
515, 1880, 4483, ...; 5 `seed`, 5 `s`), and `vx_shape_line` 7984 rows, **23** rows (all `s`, none found even at `ef_search = 100000`) -- the PS-11828 and
PS-11888 losses. The sampling reporter saw neither (`reach=40/40`, line recall@10 = 1.000).

The same idea in pstress: `--vector-shape-percent N` gives N% of the vector tables a structured shape (`line`, `lattice`, `clusters`, `dups`; normal-range
values only, so the ANN probes can judge them), `--own-vector-probe N` is the per-row check, and the exactness probe's scratch tables are sometimes built
from a shape and made large enough to lose nodes.

## COSINE indexes (PS-11618): `mix_cosine.yy` + `init_cosine.sql`

PS-11618 lets a vector index use the COSINE metric (`VECTOR KEY ... TYPE hnsw (M = 8, metric = cosine)`). Until then every `'COSINE'` in the
kit queried a Euclidean index and only tested the fallback. This family tests the feature itself. Standalone, like the stream and SIFT models:

```
perl runall-new.pl --mysqld=--sql-mode=ONLY_FULL_GROUP_BY,STRICT_TRANS_TABLES,NO_ZERO_IN_DATE,NO_ZERO_DATE,ERROR_FOR_DIVISION_BY_ZERO,NO_ENGINE_SUBSTITUTION --basedir=<build> --grammar=conf/vector_index_hnsw/vector_index_hnsw.yy --redefine=conf/vector_index_hnsw/mix_cosine.yy \
  --skip-gendata --post-gendata-sql=conf/vector_index_hnsw/init_cosine.sql --threads=3 --duration=900 \
  --reporter=Backtrace,ErrorLog,QueryTimeout --validators=CheckFieldValue,VectorAnnExplain,VectorAnnEquivalence,VectorAnnErrorParity,VectorHintHonoured \
  --mtr-build-thread=<free>
```
**`VectorAnnExplain` is required**: it enforces the `/* ExpectVectorAnn */` / `/* ExpectNoVectorAnn */` tags. (None of the 2026-10-13 regression runs of the
default mix had it, so the old `ExpectNoVectorAnn` rule on `'COSINE'` over a Euclidean index was never asserted there.)

| Rule | Asserts |
|---|---|
| `ann_cos_query`, `ann_cos_const_first`, `ann_cos_filtered` | a cosine index serves COSINE (constant in either position, with filters); `VectorAnnEquivalence` compares index and exact scan |
| `ann_cos_mismatch` | the cosine index does NOT serve EUCLIDEAN, EUCLIDEAN_SQUARED, DOT, MANHATTAN; the L2 index does not serve COSINE; control: the L2 index serves EUCLIDEAN |
| `dml_cos_zero_refused` | INSERT and UPDATE of a zero vector are refused (error 7043 raised for my statement, nothing stored, value unchanged) |
| `ddl_cos_add_index_zero` | `ALTER ... ADD VECTOR KEY ... metric = cosine` over a table holding a zero vector is refused on INPLACE and COPY and leaves no index; after the row is removed it builds and serves COSINE |
| `ann_cos_zero_query` | a zero or NULL query vector (all distances NULL) still returns `LIMIT n` rows |
| `ddl_cos_optimize_oracle` | cosine index under delete/update/insert churn + `OPTIMIZE`: every row reachable (full scan, `ef_search` 100000), ANN within the exact 10th distance |
| `ann_cos_sift_check` | the same completeness/recall on a SIFT-128 slice with a cosine index (needs the pools from `build_vector_pools.py`; otherwise a no-op) |
| `dml_cos_insert/update/delete` | churn on `vx_cos` (seed rows are never touched, so the refusal checks can use a fixed seed row) |

Traps found while building it (all cost a false failure or a wrong design once):
- **Refusals cannot be captured in a stored procedure**: error 7043's condition handler never fires (a duplicate key, 1062, is caught). Assert it from
  `performance_schema.events_errors_summary_by_thread_by_error` (per-thread, `PS_CURRENT_THREAD_ID()`) plus a row count or the stored value.
  `CheckFieldValue` reads only the FIRST `Validate` directive of a statement, so combine conditions into one boolean.
- **A churn `UPDATE` must draw a vector PER ROW** (`RAND()` inside the SQL). One Perl-generated literal gives every updated row the same vector, a
  duplicate cluster (PS-11780's shape), and rows go unreachable for that reason alone: it produced a false "6 rows unreachable after OPTIMIZE" in the first
  version of `ddl_cos_optimize_oracle`. Checked with a per-row vector: 0 rows lost after churn or after `OPTIMIZE`, cosine and L2, fixed and pre-fix builds.
- **`VectorAnnExplain` is for focused mixes.** On the default mix it fails when another thread has dropped the vector key it expects (`ddl_churn_small` on
  `vidx_small`) or on a just-truncated table. The small-table case is now skipped (`small_table_skip`: a table scan whose estimate is not above the LIMIT is a
  legitimate plan); the index-churn case is inherent, so use the validator with mixes whose shared tables keep their index (this one, `mix_sift.yy`, `mix_stream.yy`).

Checked live on a release build (2026-10-13, about 6 minutes): 10,404 refusals (error 7043) raised, 23,876 cosine ANN queries with 44,174 `EXPLAIN` plan
checks and 0 failures, plus the private-table oracles.

## Index parameters (PS-11612): `mix_params.yy` + `init_params.sql` + the `VectorIndexParams` validator

PS-11612 makes `CREATE` resolve every HNSW parameter (`M`, `ef_construction`, `metric`) once and store the full set in the data dictionary, defaults included. Before it, an
index created with no option list (or only some options) stored nothing for the rest, so every table open filled them in from the compiled-in defaults, and a later release that
changed a default would silently reopen existing indexes with a different `M` or metric. Nothing in the kit could see this: the only non-debug view of what the DD holds is the
text of `SHOW CREATE TABLE`, and `CheckFieldValue` compares numbers. So there is a validator for it. Standalone, like the cosine, stream and SIFT models:

```
perl runall-new.pl --mysqld=--sql-mode=ONLY_FULL_GROUP_BY,STRICT_TRANS_TABLES,NO_ZERO_IN_DATE,NO_ZERO_DATE,ERROR_FOR_DIVISION_BY_ZERO,NO_ENGINE_SUBSTITUTION --basedir=<build> --grammar=conf/vector_index_hnsw/vector_index_hnsw.yy --redefine=conf/vector_index_hnsw/mix_params.yy \
  --skip-gendata --post-gendata-sql=conf/vector_index_hnsw/init_params.sql --threads=3 --duration=1200 \
  --reporter=Backtrace,ErrorLog,QueryTimeout --validators=CheckFieldValue,VectorIndexParams,VectorAnnEquivalence,VectorAnnErrorParity \
  --mtr-build-thread=<free>
```
**`VectorIndexParams` is required**: it enforces `SHOW CREATE TABLE t /* ExpectVectorParams M=25 ef_construction=200 metric=euclidean */`. The parameters printed for the table's A marked statement that fails or returns no definition is also a failure, unless it was interrupted (shutdown, lock wait, deadlock, killed query or lost connection).
VECTOR KEY must be EXACTLY the listed set. Exact on purpose: a parameter that is shown but not expected means the grammar is stale, and one that is missing is the PS-11612 bug itself.
`/* KnownBug=<id> */` works as in the other vector validators.

**Persistence across a restart needs two phases** (a grammar cannot restart the server): run the command above, stop the server (or `kill -9` the `mysqld` of your own run), then run it
again on the same `--vardir` with `--start-dirty` (that skips gendata and the init file). `params_keep_check` then asserts the stored set of `vx_par_keep` on the restarted server. The same
two-phase pattern is the only way RQG reaches bugs that need a restart before the statement, such as PS-11673 (cross-schema `RENAME` after a restart).

| Rule | Asserts |
|---|---|
| `params_create_check` | a fresh table with a random valid option set (any subset, any order, odd spellings `m = 006`, `ef_construction = 0064`, `metric = COSINE`, boundaries M 2/200 and ef_construction 1/4096) shows the resolved set; for a sane graph (M >= 8, ef_construction >= 32) a 30-row ANN finds row 7 |
| `params_bounds_refused` | M outside 2..200, ef_construction outside 1..4096 or not a number, `ef_runtime`, an unknown or unsupported metric: refused, and no table appears |
| `params_alter_check` | `ALTER ... ADD VECTOR KEY`, `CREATE VECTOR INDEX`, INPLACE replace (resolved from the NEW statement alone, not inherited from the old key), OPTIMIZE / `ENGINE=InnoDB, ALGORITHM=COPY` / `ADD COLUMN` INPLACE / `FORCE`, `RENAME`, `CREATE TABLE ... LIKE` |
| `params_prepared` | a prepared `CREATE TABLE` executed twice shows the same resolved set both times (the parsed key is shared between executions) |
| `params_keep_check`, `_rebuild`, `_dml`, `_ann` | `vx_par_keep` (init file) holds the NON-default set `M=8 ef_construction=48 metric=cosine`, so a fallback to a default is visible; it is checked again and again under DML, ANN, OPTIMIZE and rebuilding ALTER, and across a restart |

Left out on purpose: `(M = 8, M = 16)` is accepted and the last one wins (PS-11588, still open); the rule would only report a known bug.

Traps found while building it:
- **A rule name inside a Perl string is not expanded.** The first version wrote `INSERT INTO $t _par_rows` inside a block and the literal text reached the server. The shared row SQL is now a variable (`$par_rows`, set once in `par_init`); the `$par_gen` option generator is shared the same way (globals persist across blocks in a worker process).
- **Do not run the ANN check on a degenerate graph.** M = 2 or ef_construction = 1 over 30 rows can legitimately leave a row unreachable (PS-11780 / PS-11828 class), which is not what this family tests; those draws check the row count instead.
- **The error log is full of expected failures** (`Illegal index construction parameter value: ...`): the refusals. A run with 10,000 of them is normal.

Checked live (2026-10-13, vector-mvp 5c30ac32877): debug and release, 7 minutes per phase with a restart between them (clean on debug, `kill -9` on release), 0 validator complaints in both
phases; one traced 60-second pass ran 13,535 parameter checks (3,504 of them on `vx_par_keep` after the restarts), 2,781 ANN self-matches, about 700 of each ALTER variant, 2,340 prepared executions and 2,247 refusals, all clean.
Positive control: a copy of the grammar with a wrong expectation (`M=9` for the `M=8` table) is caught at once (`m=8 (expected 9)`, exit status 110). The unit tests (`t/vector_validators.t`) pin the pre-PS-11612 shapes
(an index shown with no list, or with only the `M` the user typed), so the validator is known to fail on the old behaviour without needing an old server.

## Extended runs with `combinations.pl`: `vector_index_hnsw_sweep_{rel,dbg,asan,smoke}.cc`

`combinations.pl` draws random combinations from a config file and runs one `runall-new.pl` per trial. Dimensions (a trial draws one value from each): the model (grammar + redefine + init file + the validators
that model needs: `default` = `mix_default_safe.yy`, `scenarios`, `optimize`, `stream`, `cosine`, `params`, `sift`, `minilm`), threads (1, 3), server options (buffer pool
256M / 32M, server-wide READ-COMMITTED with 64M) and reporters (`CrashRecovery`; release also tries it with `VectorRestartCheck`, debug also tries `VectorFaultInjector` instead). A build is not a dimension: `combinations.pl`
cannot say "only for this build", so there is one file per build, and `vector_index_hnsw_sweep_smoke.cc` runs every model, every server option and `CrashRecovery` once for 45 s
(`--run-all-combinations-once`) before a long sweep.

```
MTR_BUILD_THREAD=2100 perl combinations.pl --config=conf/vector_index_hnsw/vector_index_hnsw_sweep_rel.cc --basedir=<build> \
  --workdir=/dev/shm/rqg_sweep_rel --parallel=3 --trials=24 --force
```

Traps (each cost a wrong conclusion or a failed run once):
- **Do not pass a top-level `--seed`**: it is appended to EVERY trial and overrides the per-trial `--seed=time` in the config, so trials with the same model and thread count see the same
  query stream. Replay a trial from the `# --option` header at the top of its `trialN.log` instead (the statement stream replays from the seed, see "Reproducing a run from its seed" for what is and is not covered).
- Workers take `MTR_BUILD_THREAD + 2 * (worker - 1)`, one vardir per worker (`<workdir>/current<N>_<worker>`). The vardir of a FAILED trial is kept as `<workdir>/vardir1_<trial>`
  (about 1 GB each): good for a post-mortem, delete them when done. Keep the workdir on `/dev/shm`.
- `--innodb-page-size` cannot be varied: RQG reuses a 16k template datadir and the server then refuses to start (the first smoke run showed it), so it is not a dimension.
- RQG turns the general log on. A rule that INSERTs 384-d vectors (the MiniLM check) writes gigabytes of log in minutes and fills `/dev/shm` (the server then aborts on ENOSPC, which looks like
  a crash). Pass `--mysqld=--general-log=OFF` for long single-rule runs.
- A trial's `--mask` randomly prunes grammar alternatives, so a trial does not always exercise every rule of its model.
- Anything that needs a restart in the middle (PS-11673, PS-11591, the PS-11612 persistence check) cannot be a combination: run twice on the same `--vardir`, the second time with
  `--start-dirty` (see "Index parameters (PS-11612)").

## Reproducing a run from its seed

RQG seeds its own generator (`$prng`, `GenTest::Random`) from `--seed` (worker N gets `seed + N`) and never calls `srand()`. Perl's builtin `rand()` inside a grammar `{ }` block is a
different generator, seeded randomly by Perl, so a grammar that uses it is NOT reproducible from `--seed`: measured on 2026-10-26, two runs with the same seed differed on 35-60% of the
generated lines. All vector grammars (`vector_index_hnsw.yy` and every `mix_*.yy`, plus the hypergraph comparison grammar) now draw from `$prng`, so the same `--seed` gives the same statement
stream. Write new rules the same way:

| Perl | seeded replacement |
|---|---|
| `int(rand(N))`, `(a, b, c)[int(rand(3))]` | `$prng->uint16(0, N - 1)`, `(a, b, c)[$prng->uint16(0, 2)]`; or `$prng->arrayElement([a, b, c])` |
| `rand()` (a float in [0, 1)) | `(($prng->uint16(0, 65535) * 65536 + $prng->uint16(0, 65535)) / 4294967296)`; two draws so that coordinates keep their resolution (one 16-bit draw gave 65536 distinct values per coordinate) |
| `int(rand(N))` with N above 65535 | one draw has only 16 bits and can never reach past 65535: `int(<the float above> * N)` |
| Fisher-Yates with `rand($i + 1)` | `$prng->uint16(0, $i)`, or `$prng->shuffleArray(\@a)` |

`t/vector_grammar_seed.t` (no server) enforces it: no `rand(` outside comments, no `srand`, no `uint16(0, N)` with N above 65535, and the same seed in two separate processes gives the identical
stream for all nine grammars (it fails on the old grammars: 18 of 54 checks). The conversion kept the behaviour: over 3000 statements per grammar the statement shapes, and the mean, spread, range
and number of distinct values of the vector coordinates match the old grammars within sampling noise.

**Not covered, so a replay is not byte-identical**: SQL-side `RAND()` (`ORDER BY RAND()`, `ROUND(RAND()*2-1,3)` in generated data) is evaluated by the server with its own seed; table names that carry the
process id (`vxm_<pid>`, `$$`); wall-clock throttles (the pool check in `mix_cosine.yy` uses `time()`); and, with `--threads` above 1, the interleaving of the workers on the server (each worker's own
statement stream is reproducible, the order in which they hit the server is not).

First sweep (2026-10-13, vector-mvp `5c30ac32877`, 54 trials): debug 18/18 and ASan 12/12 passed, release 17/24. All seven release failures were understood: four oracle or reporter
assumptions (fixed), PS-11823 on a churned table (now an expected failure there), and PS-11780 surviving a rebuild (the `ann_dup_churn_anchor_check` assertion 2, now registered).

## Memory accounting — `Innodb_hnsw_memory_used` (PS-11750): `VectorMemoryAccounting` + `mix_memory.yy`

`Innodb_hnsw_memory_used` is the number `innodb_hnsw_max_memory` is compared with: the bytes held by every graph's arena, charged as a graph grows and discharged when it is freed.
It does not count the node map or search scratch space. Two things check it here, at two strengths.

**`VectorMemoryAccounting` (reporter, any mix, any thread count).** A periodic sampler (every `VECTOR_MEM_INTERVAL` = 5 s) writes `vector_memory_accounting.state` in the server vardir; `report()` reads it at
the end. It asserts only what a random multi-thread workload can prove about a server-global counter:
- **WRAP**: a sample >= 2^50 is an unsigned subtraction that went below zero (a graph discharged twice).
- **CAP**: when `innodb_hnsw_max_memory` was the same in every sample, the counter stays within the cap + 5% + 4 MB (the limit asks "is the budget spent", not "will this fit", so a few slabs of overshoot are normal;
  measured +0.2%). A run whose mix changes the cap is not checked here.
- **LEAK**: after the workers stop, every table with a vector index is dropped and the counter must be EXACTLY 0. List the reporter LAST (`--reporters=...,VectorMemoryAccounting`: it drops the vector tables);
  `VECTOR_MEM_FINAL_DROP=0` skips this. On a server without the variable (before PS-11750) it logs and does nothing, unless `VECTOR_MEM_REQUIRE=1`.

**`mix_memory.yy` (standalone grammar, `--threads=1`).** Exact arithmetic needs every other graph in the server to stand still, so this is NOT a `--redefine` and runs one worker. Each rule works relative to a baseline it
reads at its start (`@mb`), builds its own tables (`vxm_<pid>`), restores `innodb_hnsw_max_memory` and drops everything:

| rule | asserts |
|---|---|
| `mem_lifecycle` | insert N rows grows the counter by ~(4*dims + 16*M + 50) * N (band -10% / +10% and two 64 KB slabs, the slab is the step size); `DROP TABLE` returns EXACTLY to the baseline |
| `mem_free_exact` | two tables add up (the second one's growth is in the band); dropping the first leaves EXACTLY the second's share |
| `mem_ddl` | `TRUNCATE`, `ALTER ... DROP KEY`, `DROP TABLE`, `DROP DATABASE` free exactly; `RENAME` (same and cross schema) changes nothing |
| `mem_failing_dml` | 30 failing INSERTs (duplicate key, wrong dimension, NULL) change the counter by exactly 0 |
| `mem_cap_build` | cap at 0.5 of the graph: `ALTER ... ADD VECTOR KEY` is refused (error 3170), no index, nothing left counted; at 1.6 it works |
| `mem_cap_optimize` | cap at 1.5 x the loaded graph: `OPTIMIZE` is refused and EXACTLY the old graph stays counted; at 2.5 x it is accepted |
| `mem_cap_fill` | cap ~0.6 MB above the baseline, ~1.7 MB inserted: the counter stops at the cap, overshoot <= 8 slabs |

```
perl runall-new.pl --mysqld=--sql-mode=ONLY_FULL_GROUP_BY,STRICT_TRANS_TABLES,NO_ZERO_IN_DATE,NO_ZERO_DATE,ERROR_FOR_DIVISION_BY_ZERO,NO_ENGINE_SUBSTITUTION --basedir=<build> --grammar=conf/vector_index_hnsw/mix_memory.yy --skip-gendata --threads=1 --duration=300 --queries=100000000 \
  --reporters=Backtrace,ErrorLog,QueryTimeout,VectorMemoryAccounting --validators=CheckFieldValue --mysqld=--general-log=OFF --mtr-build-thread=<free>
MTR_BUILD_THREAD=2100 perl combinations.pl --config=conf/vector_index_hnsw/vector_index_hnsw_sweep_mem.cc --basedir=<build> --workdir=/dev/shm/rqg_sweep_mem \
  --parallel=4 --run-all-combinations-once --force      # the four server set-ups once (buffer pool 256M / 32M, READ-COMMITTED, parallel read threads 1)
```

Positive controls (2026-10-22, release): a copy of the grammar whose final exact-zero check expects 1 fails at once on `CheckFieldValue`; a table the grammar never drops with
`VECTOR_MEM_KEEP_TABLES=vxm_keep` ends with `LEAK: 131480 bytes are still counted after dropping 1 vector table(s) (1 kept by VECTOR_MEM_KEEP_TABLES)`. Unit tests (no server): `perl t/vector_memory.t`.
First sweep (vector-mvp tip, 5 min per trial): release 4/4, debug 4/4, ASan 4/4 passed. Not covered here (need RSS, a restart or table-cache eviction, so they stay in the standalone scripts
`ps11750_check.py` / `ps11750_scope_check.py`): the node map and search scratch space, restart, eviction.

## Fault injection under load — the `VectorFaultInjector` reporter

`lib/GenTest/Reporter/VectorFaultInjector.pm` arms one of the vector index's
`DBUG_EXECUTE_IF` fault keywords while the grammar's worker threads keep
running, then checks that the table recovered. It needs a debug server.

```bash
perl runall-new.pl --mysqld=--sql-mode=ONLY_FULL_GROUP_BY,STRICT_TRANS_TABLES,NO_ZERO_IN_DATE,NO_ZERO_DATE,ERROR_FOR_DIVISION_BY_ZERO,NO_ENGINE_SUBSTITUTION --basedir=<debug-percona-server-basedir> \
  --grammar=conf/vector_index_hnsw/vector_index_hnsw.yy \
  --gendata=conf/vector_index_hnsw/vector_index_hnsw.zz \
  --post-gendata-sql=conf/vector_index_hnsw/init_vectors_hnsw.sql \
  --threads=4 --duration=300 --queries=100000000 \
  --reporter=Backtrace,ErrorLog,VectorFaultInjector
```

It is a reporter and not a grammar rule because the faulted statement fails
with 1114, 1041, 1712 or 1030, and RQG's executor turns the first two into
failed run statuses. The fault is armed with `SET SESSION debug` on the
reporter's own connection, so only its statements fail, the workers never see
it, and it disappears when the connection closes. Each tick runs one
injection and logs one line (`VectorFaultInjector: <keyword> -> errno N,
retry level L, check=OK, nodes=.. rows=.. dup_ids=.. dup_base_pks=..
aux_delta=..`); a hook the statement did not reach says
`fault NOT reached`.

Each injection uses a private table `vfi.victim`, re-created from scratch
(schema `vfi` keeps its aux tables out of the `test/percona_vec_hnsw_%`
counts), then checks with the fault disarmed: the statement can be retried
(otherwise `FLUSH TABLES`, then an index rebuild, is tried and the level
logged), `CHECK TABLE` is OK, `vec_aux_verify` (a debug-only interpreter
command) shows node count equal to row count and no duplicate ids, and no aux
table leaked. One fault also runs against the shared `test.vidx_small` while
workers are active; there only duplicate ids count, because `UPDATE` leaves
stale nodes with the same base row on purpose.

| Keyword | Reached by | Error seen |
|---|---|---|
| `vec_aux_insert_transient_fail` | `INSERT` (private and shared table) | 1114 |
| `vec_aux_open_fail` | `INSERT` | 1712 |
| `vec_runtime_open_fail`, `vec_graph_alloc_fail` | first `INSERT` into an empty fresh table (graph runtime not yet opened) | 1041 |
| `vec_prepare_fail_after_aux_create` | `ADD VECTOR KEY` on a table with no vector index | 1041 |
| `vec_build_start_key_not_found` | `ADD VECTOR KEY` | 1030 |
| `ddl_read_failure` | `ADD COLUMN ... ALGORITHM=INPLACE` on ~200 rows; reached about 5 times in 6 | 1030 |

Not injected, and why: `vec_aux_node_missing*`, `vec_aux_corrupt_level_len`
and `vec_aux_entry_point_zero` only fire while an existing graph is loaded
from disk, which needs a restart (the mtr tests restart mysqld first);
`vec_aux_drop_force_error` and `vec_aux_dd_drop_force_error` leave an orphaned
aux table that would skew later aux counts; `builder_add_row_trigger_error`
and `builder_insert_direct_trigger_error` were not reached by any ALTER on a
small table with a primary key (their mtr test uses a key-less table of about
11000 rows, which a vector table cannot be).

`verdict()` in the module decides what counts as a failure. It ships strict:
any needed repair, a `CHECK TABLE` problem, a node/row mismatch, a duplicate
id, a leaked aux table or an ANN error after the fault fails the run
(`STATUS_DATABASE_CORRUPTION`). Relax it per keyword if a given outcome is by
design.

## Running it — replication testing

No separate grammar is needed for this. `runall-new.pl`'s `--rpl_mode` only
sends generated queries to the source server — the replica is purely a
target for the post-run comparison — so the same grammar and gendata work
unchanged; the invocation is what changes. This directly fills the design
doc's "Replication: no test runs source and replica" gap:

```bash
perl runall-new.pl --mysqld=--sql-mode=ONLY_FULL_GROUP_BY,STRICT_TRANS_TABLES,NO_ZERO_IN_DATE,NO_ZERO_DATE,ERROR_FOR_DIVISION_BY_ZERO,NO_ENGINE_SUBSTITUTION \
  --basedir=<percona-server-basedir> \
  --vardir1=/tmp/rqg_var_rpl_master \
  --vardir2=/tmp/rqg_var_rpl_slave \
  --rpl_mode=row \
  --grammar=conf/vector_index_hnsw/vector_index_hnsw.yy \
  --gendata=conf/vector_index_hnsw/vector_index_hnsw.zz \
  --post-gendata-sql=conf/vector_index_hnsw/init_vectors_hnsw.sql \
  --threads=4 \
  --duration=300 \
  --validators=ReplicationSlaveStatus,CheckFieldValue,VectorAnnExplain \
  --reporter=Backtrace,ErrorLog,QueryTimeout
```

See `conf/replication/README.md` for the general `--rpl_mode` harness this
reuses (row/statement/mixed, the validators, the manual verification
recipe). What's specific to a vector-indexed table:

**The end-of-run comparison is still the right check, unmodified.** The aux
table that stores the graph is engine-internal and is never replicated —
the binlog carries base-table row events only (design doc section 20) — and
it is not part of a normal dump either (it doesn't appear in `SHOW TABLES`
or `information_schema.TABLES`; it's InnoDB-dictionary-only, section 6). So
`runall-new.pl`'s existing `mysqldump` diff at the end of a run compares
exactly what it always compared — base-table row content — and that is
exactly what should be identical between source and replica. It was never
comparing the graph, so nothing about this table needs the comparison logic
changed.

**Do not expect an ANN query to return the same rows on both servers, and
do not write a validator that checks it.** The replica builds its own graph
independently from the replicated rows, with its own random draws (section
17) — same guarantee as a `DROP INDEX` + re-`ADD` producing a different but
equally valid graph. An `ORDER BY DISTANCE(...) LIMIT n` query can
legitimately return a different row at the tail on the replica than on the
source. This is not a replication bug and no tooling will flag it as one.
If you need a query that must return identical rows on both servers, use
the exact form (drop the index-qualifying shape, e.g. remove the `LIMIT` or
compare via the doc section 8 exact-scan pattern) — that's fully
deterministic and a legitimate thing to assert on.

**`ddl_churn_small` replicates as DDL and is not online.** `ADD VECTOR
INDEX` on the replica means a full rebuild there too (section 13), and
`LOCK=NONE` is refused for any ALTER on a vector-indexed table — so every
`ddl_churn_small` expansion blocks concurrent writers on whichever server
runs it, and its replicated form will visibly stall replication apply while
the replica rebuilds. That's a real, expected characteristic of this
workload under replication, worth watching (e.g. via `SHOW REPLICA STATUS`'s
lag) rather than a bug — but if it dominates a run's wall clock more than
you want, lower `ddl_churn_small`'s weight in `query:` via `--redefine`
rather than editing the shared grammar.

**What to actually check beyond the base-row diff:** run the design doc's
`EXPLAIN ... vector_ann` check (section 8) against *both* servers
independently after the run. Both should show `vector_ann` for the
qualifying query shape — confirming each side built its own working index,
not just that the underlying rows matched.

## Comparison grammars (two-server, `ResultsetComparator*`)

Two sibling grammars in this directory compare query results across two
live server connections rather than fuzzing a single server:

- **Phase 1 — `vector_index_hnsw_hypergraph_compare.yy`**: same product
  (Percona), `hypergraph_optimizer=on` vs `off`, using the plain
  `GenTest::Validator::ResultsetComparator` (exact-equality, same-dialect).
- **Phase 2 — `vector_index_hnsw_crossdb_compare.yy`**: Percona vs MariaDB
  11.8.5, using `GenTest::Validator::ResultsetComparatorCrossDBSimplify`
  (cross-dialect; tolerates different vendor error *codes* for the same
  correct refusal, but still flags a genuine error/success asymmetry).
  Seed data: `init_vectors_hnsw_crossdb.sql` — 50 rows in `vidx_small` (25
  original anchor/well-separated rows + 25 realistic Gaussian-clustered,
  L2-normalized rows synced from `init_vectors_hnsw_compare.sql` on
  2026-09-30, so both comparison grammars exercise the same harder,
  near-duplicate data regime) plus a 384-dim `vidx_scale_xdb` for
  SIMD-precision coverage.

Run the Phase 1 grammar with `--basedir2=<same build> --mysqld2='--optimizer_switch=hypergraph_optimizer=on' --skip-gendata --skip-dump-compare --post-gendata-sql=conf/vector_index_hnsw/init_vectors_hnsw_compare.sql
--validators=ResultsetComparator --threads=1 --queries=1500`. Without `--skip-dump-compare` the run ends with `STATUS_INTERNAL_ERROR` even when the test phase passes: the end-of-test `mysqldump` diff
between the two servers always differs in `GTID_PURGED` (each server has its own UUID), which is unrelated to the grammar (checked 2026-10-26 with both the old and the converted grammar).

Both are read-only, `--threads=1`, restricted to shapes verified live on
both engines beforehand. Each file's own header comment has the full
design-constraint writeup (the crossdb file's err()-code constraint in
particular). Genuinely-expected-to-diverge rules (known bugs, known
product-scope asymmetries, known content divergences) are kept OUT of each
file's main `query:` mix and run individually via `--redefine` instead —
same convention as the single-engine grammar's `_BUG` rules.

### Known, confirmed non-bug divergence: `COSINE` against a zero vector

`vector_index_hnsw_crossdb_compare.yy`'s standalone
`dml_vector_cosine_zero_vector_divergence_check` documents this in full,
but it's worth calling out here too since it looks like a bug at first
glance: cosine distance against a zero-magnitude vector is mathematically
undefined (division by zero in the normalization step). **Percona returns
NULL; MariaDB returns 0.** Confirmed via source this is Percona's
deliberate, documented design (`vector-common/vector_distance.cc:102-104`'s
own comment, and the explicit `std::isinf(dist)` → `null_value = true`
check in `Item_func_vector_distance::val_real`,
`sql/item_strfunc.cc:4391-4397`) — NULL is the correct SQL-idiomatic
answer for an undefined arithmetic result, not an arbitrary or accidental
choice. MariaDB's 0 is the one making an arbitrary call for an undefined
case. **Not JIRA material** — a real, known cross-engine behavioral
difference (portability/migration gotcha), not a Percona defect.

### Asymmetry-rule verification status (as of 2026-09-30)

All 6 standalone asymmetry/divergence rules in the crossdb file are now
harness-verified via `--redefine` (not just tested by hand against each
engine directly). Two failure shapes, both confirmed live:
`ddl_dim_mismatch_asymmetry_check`, `ddl_pk_requirement_asymmetry_check`,
`ddl_unique_key_on_vector_asymmetry_check`, `ddl_generated_column_vector_
asymmetry_check`, and `dml_vector_comparison_operator_asymmetry_check`
each produce `STATUS_ERROR_MISMATCH` with the expected "one server errored
and the other did not" message (`ResultsetComparatorCrossDBSimplify`'s
own `err()`-truthiness check). `dml_vector_cosine_zero_vector_divergence_
check` produces the *other* failure shape, `STATUS_CONTENT_MISMATCH_
SELECT`, with an exact diff (`-NULL` / `+0`) — confirming this validator's
`GenTest::Comparator::compare()` call (both sides succeed, but the values
genuinely differ) independently catches this divergence too, not just a
by-hand comparison. All 6 are correctly excluded from the main `query:`
mix for the same reason: each is *expected* to fail when run, so mixing
any of them into a continuous "must agree" run would turn an already-known
finding into perpetual, uninformative noise.

**These non-`STATUS_OK` exit statuses are only ever seen when a rule is
run deliberately in isolation (via `--redefine`, the way this session
verified each one) — not during a normal run of this grammar**, since none
of the 6 rules below are reachable from the main `query:` production at
all (unlike the single-engine grammar's `_BUG` rules, which are excluded
by *convention*, these are excluded structurally — they simply aren't
listed as an alternative anywhere `query:` can expand to). A normal run
of `vector_index_hnsw_crossdb_compare.yy` — `--threads=1` against the
synced fixture, `--validators=ResultsetComparatorCrossDBSimplify` — stays
`STATUS_OK` unconditionally; confirmed repeatedly, most recently right
after the 2026-09-30 fixture sync (2000 queries, 0 mismatches). Use this
table the same way as the boundary-rules table above — if a standalone
`--redefine` check ever reports something OTHER than the exit status
listed here for that rule, that's the part worth investigating, not the
listed one itself:

| Rule (standalone, not in `query:`) | Expected exit status | Why |
|---|---|---|
| `ddl_dim_mismatch_asymmetry_check` | `STATUS_ERROR_MISMATCH` (31) | Percona silently accepts a too-few-dims INSERT (PS-11578), MariaDB refuses |
| `ddl_pk_requirement_asymmetry_check` | `STATUS_ERROR_MISMATCH` (31) | Percona requires a `BIGINT UNSIGNED` single-column PK for a vector index, MariaDB doesn't |
| `ddl_unique_key_on_vector_asymmetry_check` | `STATUS_ERROR_MISMATCH` (31) | Percona refuses `UNIQUE KEY` directly on a `VECTOR` column (6134), MariaDB allows it |
| `ddl_generated_column_vector_asymmetry_check` | `STATUS_ERROR_MISMATCH` (31) | Percona refuses a generated column referencing a `VECTOR` column (3064), MariaDB allows and computes it correctly |
| `dml_vector_comparison_operator_asymmetry_check` | `STATUS_ERROR_MISMATCH` (31) | Percona refuses `<`/`>` on vector expressions, MariaDB silently does a raw byte comparison |
| `dml_vector_cosine_zero_vector_divergence_check` | `STATUS_CONTENT_MISMATCH_SELECT` (28) | Both succeed; Percona returns NULL (deliberate design, see above), MariaDB returns 0 |

## Confirmed bug: PS-11617 -- same-name DROP+ADD with ALGORITHM=INPLACE silently ignores the new M

`ALTER TABLE t DROP INDEX vk, ADD VECTOR KEY vk (v) TYPE hnsw (M = N2),
ALGORITHM=INPLACE` (same index name reused) succeeds with 0 rows
affected, but `SHOW CREATE TABLE` afterward still shows the OLD `M`
value -- no error, no warning. Filed independently by another engineer
as **PS-11617** about an hour before this session found and root-caused
it separately; both investigations converged on the identical root
cause: `has_index_def_changed()` (`sql/sql_table.cc:13142-13226`)
compares algorithm/flags/columns/key-part-length but never compares the
HNSW option string, so a same-named vector key that only changed its `M`
looks "unchanged" to this generic, pre-vector-feature comparison.

Isolated live: separate `DROP`/`ADD` statements work correctly;
`ALGORITHM=COPY` (even combined in one `ALTER`) works correctly; a
*different* index name works correctly even with `INPLACE` -- only the
combination of same name + combined `DROP`+`ADD` + `INPLACE` reproduces
it. Confirmed NOT a data-correctness issue: concurrent DML during a
same-name `INPLACE` rebuild (a separate question this session checked)
is unaffected -- purely a metadata/DDL-options bug.

`ddl_same_name_inplace_vector_option_change_BUG` (main grammar,
standalone like every other `_BUG` rule) reproduces it -- matches the
established convention from the closely-related `ddl_vector_index_
duplicate_option_BUG` (PS-11588): ends in a `SHOW CREATE TABLE` for
log-based confirmation rather than an automated assertion, since the
bug's own nature (silent success) means there's no error to catch and M
isn't exposed anywhere queryable via `INFORMATION_SCHEMA`.

## Confirmed bug: PS-11614 -- locking reads lock rows outside their result set

A locking read (`SELECT ... FOR UPDATE`/`FOR SHARE`) against a vector-
indexed table takes a row lock on a row that never appears in the
result set, purely as a side effect of the internal HNSW stale-candidate
skip loop in `ha_innobase::vec_read_next()` (`storage/innobase/handler/
ha_innodb.cc:12274-12345`) -- it calls `row_search_for_mysql()` on every
ranked candidate, including ones about to be discarded as stale, and
nothing releases the lock that call takes before moving on. InnoDB's own
`ha_innobase::unlock_row()` exists for exactly this ("release locks held
on non-matching row"); it's simply never called from this loop. Confirmed
on both `vector-persistence-v8` and `vector-persistence-v8-optimizer`
(predates PS-11212), confirmed absent on MariaDB 11.8.5. Filed as
**PS-11614**.

Four confirmed real-world manifestations beyond the base over-locking:
`READ COMMITTED` doesn't mitigate it; two `FOR UPDATE` queries for
genuinely non-overlapping data can deadlock each other; `SKIP LOCKED`
silently returns the wrong (inferior) row instead of the correct one;
`NOWAIT` spuriously fails a query whose real answer was completely
uncontended. Two standalone regression rules cover the base bug
(out of the main `query:` mix, same `_BUG` convention as every other
confirmed-bug rule in this file):

| Rule | Confirms |
|---|---|
| `dml_locking_read_locks_stale_candidate_BUG` | The base bug via a plain `SELECT ... FOR UPDATE` |
| `dml_insert_select_locking_read_locks_stale_candidate_BUG` | Write-side companion: the identical lock leak reproduces for `INSERT ... SELECT ... FOR UPDATE` (a realistic ETL/staging pattern) -- the source table read still locks the stale candidate even though it's never part of what gets inserted into the destination table |

Full root cause, mtr regression tests (`vector_locking_read_locks_stale_
candidate.test`, `vector_locking_read_deadlock_unrelated_queries.test`),
and copy-pasteable plain-SQL reproductions for all manifestations are in
the PS-11614 JIRA ticket and this session's own project memory.

## Custom transformer: `ExecuteAsPreparedAcrossIndexRebuild`

Complements the shipped `ExecuteAsPreparedOnce`/`ExecuteAsPreparedTwice`
transformers (`lib/GenTest/Transform/`), which prepare-and-execute an
ordinary query fresh each time -- neither ever leaves a gap for a DDL
change to land between two executions of the *same* held-open prepared
statement. `ExecuteAsPreparedAcrossIndexRebuild` (new, `lib/GenTest/
Transform/ExecuteAsPreparedAcrossIndexRebuild.pm`) targets exactly that
gap: it looks up a query's table via its `FROM` clause, finds that
table's own vector index via `INFORMATION_SCHEMA.STATISTICS`
(`INDEX_TYPE = 'VECTOR'`), then returns `PREPARE` → `EXECUTE` (baseline)
→ `DROP`+`ADD VECTOR KEY` (a real rebuild, not just a metadata touch) →
`EXECUTE` the same statement again → `DEALLOCATE`, comparing the second
execution against the original query's own result.

Enable with `--validators=Transformer --transformers=
ExecuteAsPreparedAcrossIndexRebuild`.

**Deliberately excludes any `DISTANCE(...)` query** -- confirmed live
2026-09-30 against the real fixture (`vidx_scale`, 384-dim, 3000+ rows):
without this exclusion, a `LIMIT`-bounded ANN query legitimately returned
a different row set after the rebuilt graph ranked candidates
differently, correctly caught by RQG's own generic "`LIMIT` without a
complete `ORDER BY`" false-positive suppression (`STATUS_CONTENT_MISMATCH`
downgraded to `STATUS_OK`) -- but it still cost real wall-clock time in
the shrink/simplify pass that followed before being dismissed. Exact same
precedent already established for `LimitIncrease.pm`/`LimitDecrease.pm`:
an independently-rebuilt HNSW graph is not guaranteed to rank candidates
identically to the one it replaced (this kit's own documented N6,
"approximate and not bit-reproducible", not a defect), so exact-result
comparison is fundamentally the wrong assertion for this shape, at any
`LIMIT`.

That exclusion also means this transformer never exercises the one code
path (`vec_ann_open`/`vec_read_next`) most likely to hold a stale
reference into a torn-down graph -- non-ANN queries on the same table
mostly don't touch it at all. `dml_prepared_ann_reexecute_across_
index_rebuild_check` (main grammar) closes exactly that gap: no content
assertion (a different but equally valid ranking after rebuild is
expected, not a bug, same reasoning as the exclusion above), just
confirms a held-open prepared ANN statement survives a real index
rebuild without crashing or erroring.

Confirmed clean both ways: the transformer fired 51 real
`PREPARE`/rebuild/`EXECUTE` cycles across a full-grammar, full-fixture
run with zero mismatches after the fix; the dedicated rule verified clean
via `--redefine` and within the same full run.
