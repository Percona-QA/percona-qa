<!-- Copyright (c) 2026 Percona LLC. GPL-2, see the LICENSE file at the root of randgen/. -->

# HNSW line-coverage gaps on the v8-optimizer build: arm by arm

266 executable lines in the nine vector files were not executed by mtr, RQG or pstress (old and new runs merged). This file lists each one, what triggers it, and the tool to use.

- **Binary:** `bld_v8optimizer_gcov` (counters merged from mtr, RQG and both pstress runs).
- **Source text:** read from branch `vector-persistence-v8-optimizer`, which lines up with that binary. The checkout is now on `vector-mvp`, which does not.
- **Grouping:** consecutive gap lines in one function are one "arm". 68 arms, merged into 59 rows below (the `vector_distance.cc` tier arms are combined), 266 lines.
- **Failpoints that already exist** (all in `storage/innobase`): `vec_runtime_open_fail`, `vec_aux_open_fail`, `vec_graph_alloc_fail`, `vec_aux_entry_point_zero`, `vec_build_start_key_not_found`, `vec_aux_insert_transient_fail`, `vec_aux_node_missing_after_entry`, `vec_aux_corrupt_level_len`, `vec_aux_drop_force_error`, `vec_aux_dd_drop_force_error`, `vec_prepare_fail_after_aux_create`. None of them sits on a gap arm, which is why the arms are still open.

## Summary by class

| Class | Meaning | Rows | Lines |
|---|---|---|---|
| UNIT | Pure function: gunit | 16 | 89 |
| SQL | Plain statement shape | 3 | 11 |
| SQL? | Probably a statement shape, unverified | 2 | 3 |
| CONC | Concurrency, interruption or timing | 7 | 18 |
| FP | Needs a failpoint (DBUG_EXECUTE_IF) plus an mtr test | 15 | 29 |
| ? | Undetermined, read the code first | 1 | 3 |
| DEF | Defensive: an assert fires first or a caller guarantees it | 11 | 26 |
| HW | Hardware tier | 4 | 87 |
| **Total** | | **59** | **266** |

Suggested order: UNIT first (cheapest, no server needed), then SQL and CONC (extend RQG, pstress or mtr), then FP (needs product changes). DEF and HW are write-offs on a debug build on this CPU.

Note: the `vector_distance.cc` UNIT lines are already covered by the gunit test `vector_distance-t.cc`; they only look like gaps because gunit is not part of these coverage runs.

## Verified by running statements against a v8-optimizer server

| Statement | Result | Consequence |
|---|---|---|
| `ADD VECTOR KEY k (v)` with no `TYPE` | syntax error 1064 | `parse_options` missing-type arm is not reachable from SQL |
| `... USING btree / hash / rtree ... TYPE hnsw` (ALTER, CREATE VECTOR INDEX, CREATE TABLE forms) | syntax error 1064 on all 5 | `alg_to_string` and the unsupported-algorithm arm are not reachable from SQL |
| `... TYPE foo` | error 7036 | already-covered refusal |
| `STRING_TO_VECTOR(CONVERT('[1,2,3]' USING utf16))` | returns a vector | non-ASCII-charset arm is reachable |
| `INSERT` of a utf16/utf32 string into a VECTOR column | error 6136 | refused before the conversion code, so not a route |
| `STRING_TO_VECTOR('[1 2 3]')` | error 6138 | candidate for the parser's else-branch |
| `VECTOR_TO_STRING` of 5500, 9999 and 16000 dimensions | full-length output, no `...` | the truncation arm is not reachable from SQL |

An earlier statement of mine that "all 126 lines outside `vector_distance.cc` are fault injection" was wrong: about 22 are unit-test or defensive lines in `vec0vec.cc`, 17 are conversion-function lines, and the rest are a mix of classes.

## Arms


### vec0hnsw.cc

| Function | Lines | n | Class | Tool / trigger | Notes |
|---|---|---|---|---|---|
| `vec_hnsw_dberr` | 177-186 | 9 | UNIT | gunit: call with every HnswResult | Function entry line is a gap: never called in any run. Real triggers are the OOM arms below. |
| `vec_hnsw_dberr` | 191-194 | 3 | DEF | exclude | HNSW_ERROR_CB with no ctx->err; ut_ad/ut_error fire first in a debug build. |
| `vec_index_config` | 329 | 1 | FP | failpoint returning bad WITH() options | Stored index options unparsable: needs a DD that disagrees with the parser. |
| `vec_index_config` | 342 | 1 | DEF | exclude | Indexed column is not VECTOR; DD/parser guarantee it. |
| `vec_index_config` | 347 | 1 | DEF | exclude | dims==0/UINT32_MAX or M==0; parser rejects these first. |
| `vec_runtime_open` | 399-400 | 2 | CONC | pstress/RQG: many threads touch the index right after restart; or mtr + debug_sync | Lost the compare-exchange race installing the runtime; loser frees its copy ('concurrent first open'). |
| `vec_runtime_load` | 489-491 | 3 | FP | new failpoint after the graph object is created | vec_graph_alloc_fail (L468) returns BEFORE the object exists; vec_aux_entry_point_zero (L480) returns success. Neither reaches this. |
| `vec_runtime_load_once` | 619 | 1 | FP | chain: needs corruption flag set by the two vec_ann_next arms | Second access after a corruption was recorded returns DB_INDEX_CORRUPT. |
| `vec_add_node` | 727 | 1 | FP | new failpoint: OOM inside HNSW add | Class-internal failure with no callback error. Mid-statement budget ladder may reach it (unverified). |
| `vec_ann_open` | 837 | 1 | FP | new failpoint: search start fails | Same shape as vec_add_node. |
| `vec_ann_next` | 856-857 | 2 | FP | ARM existing failpoints, then run an ANN SELECT | vec_aux_node_missing_after_entry (vec0dml.cc:590) / vec_aux_corrupt_level_len (:644) make node reads fail. Their tests may only run insert/load, not search. Check first. |
| `vec_ann_next` | 863-865 | 3 | FP | new failpoint: nn_search_next returns an error code | Marks the index corrupt (feeds vec_runtime_load_once). |
| `vec_build_add_row` | 1003-1004 | 2 | SQL? | innodb_hnsw_max_memory ladder during ADD VECTOR INDEX; else failpoint | OOM while the build graph grows. README says mid-build refusal was confirmed by hand, but these lines never ran: the refusal may come from an earlier check. Verify. |
| `vec_build_write_aux` | 1051-1052 | 2 | FP | new failpoint: bulk writer allocation fails |  |
| `vec_build_write_aux` | 1086-1087 | 2 | FP | new failpoint: id-list walk OOM |  |
| `vec_build_write_aux` | 1102-1109 | 8 | DEF | exclude | ut_ad(written == graph size) fires first in a debug build; only meaningful in release. |
| `vec_insert_row` | 1177-1180 | 4 | DEF | exclude | ut_ad(label != 0) fires first in a debug build. |

### vec0dml.cc

| Function | Lines | n | Class | Tool / trigger | Notes |
|---|---|---|---|---|---|
| `vec_aux_bulk_insert` | 197-198 | 2 | CONC | mtr: table >=4096 rows, second connection KILL QUERY on ADD VECTOR INDEX; or a pstress KILL probe | Checked every 4096 rows. Manually confirmed earlier that KILL interrupts cleanly; no suite exercises this line. |
| `vec_aux_insert` | 263 | 1 | DEF | exclude | Level >127 cannot occur with the geometric level distribution. |
| `vec_aux_insert` | 347-349 | 2 | CONC | pstress: 1 vector table, many threads (contention) + low innodb_lock_wait_timeout | Lock-wait retry on aux insert. vec_aux_insert_transient_fail (vec0dml.cc:250) sits in this function; check what it simulates. |
| `vec_aux_update_row` | 429 | 1 | CONC | same contention setup | Part of the lock-wait ladder. |
| `vec_aux_update_row` | 466-469 | 3 | CONC | same, with a lock error that is not a wait (deadlock / timeout) | Returns the lock error to the caller. |
| `vec_aux_update_row` | 530-538 | 7 | CONC | same: lock wait then retry loop |  |
| `vec_aux_copy_field` | 557-559 | 3 | ? | read the writer first | NULL field in an aux row. If the writer can store NULL (empty neighbour list) this is SQL; otherwise corruption (FP). |
| `vec_aux_read_node` | 635-636 | 2 | FP | new failpoint like vec_aux_corrupt_level_len (:644): base-pk length != 8 | Corrupt aux row. |
| `vec_aux_read_node` | 660 | 1 | FP | chain from vec_aux_copy_field | Neighbour/vec copy failed. |

### vec0aux.cc

| Function | Lines | n | Class | Tool / trigger | Notes |
|---|---|---|---|---|---|
| `vec_index_token` | 90 | 1 | DEF | exclude | ut_error after an exhaustive switch. |
| `vec_upd_new_vector` | 267 | 1 | DEF | exclude (unverified) | Caller only reaches this when the update touches the vector column. |
| `vec_upd_row_pk` | 289 | 1 | DEF | exclude (unverified) | Source comment says the cursor is always positioned here. |
| `create_in_mem_vec_aux_table` | 337-338 | 2 | SQL | mtr: CREATE TABLE ... DATA DIRECTORY with a vector index (needs --innodb-directories) | Needs a filesystem path, so mtr not RQG/pstress. |
| `vec_aux_create_one_table` | 403-404 | 2 | FP | new failpoint inside aux create | vec_prepare_fail_after_aux_create (handler0alter.cc:5449) fails AFTER creation, a different point. |
| `vec_aux_lock_all_tables` | 460 | 1 | CONC | mtr: lock_wait_timeout=1 with a competing metadata lock | Exclusive MDL acquire fails. |
| `vec_aux_rename_tables` | 627-630 | 4 | FP | new failpoint: aux rename fails | Name collision is unlikely: aux names embed ids. |
| `vec_aux_rename_tables` | 646-648 | 3 | FP | new failpoint: DD rename of aux fails | Sibling failpoints exist for DROP (vec_aux_drop_force_error, vec_aux_dd_drop_force_error), not RENAME. |

### vec0vec.cc

| Function | Lines | n | Class | Tool / trigger | Notes |
|---|---|---|---|---|---|
| `alg_to_string` | 62-80 | 17 | UNIT | gunit: parse_options with each ha_key_alg | Two lines are ut_ad(0) and cannot be hit in a debug build. No SQL form reaches this (see 'Verified'). |
| `parse_options` | 102-103 | 2 | UNIT | gunit (vec0vec-t.cc exists) | type.str == nullptr. Grammar rejects a missing TYPE (error 1064, verified). |
| `parse_options` | 172-174 | 3 | UNIT | gunit | Algorithm other than SE_SPECIFIC. Grammar rejects USING (error 1064 on 5 forms, verified). |

### vector_conversion.cc

| Function | Lines | n | Class | Tool / trigger | Notes |
|---|---|---|---|---|---|
| `from_string_to_vector` | 46-55 | 8 | SQL | RQG/mtr: STRING_TO_VECTOR(CONVERT('[1,2,3]' USING utf16|utf32)) | Verified returns a vector; the item passes res->charset() straight in (item_strfunc.cc:4210). Error sub-arm (51-53) not reached by the two attempts; likely unreachable. |
| `from_string_to_vector` | 78 | 1 | UNIT | gunit with aliased in/out buffers | SQL callers use separate buffers. |
| `from_string_to_vector` | 111 | 1 | SQL | STRING_TO_VECTOR('[1 2 3]') | Errors 6138 (verified); whether it takes this exact branch was not re-measured. |
| `from_string_to_vector` | 122 | 1 | UNIT | gunit with aliased buffers |  |
| `from_vector_to_string` | 133 | 1 | UNIT | gunit | Null input or <12-byte buffer. Only non-SQL caller: bulk_data_service.cc:237. |
| `from_vector_to_string` | 140 | 1 | UNIT | gunit with aliased buffers |  |
| `from_vector_to_string` | 151-152 | 2 | UNIT | gunit with a small buffer | '...' truncation. NOT reachable from SQL: VECTOR_TO_STRING of a 16000-dim vector returns all 192001 characters (verified). |
| `from_vector_to_string` | 160 | 1 | DEF | exclude | Already marked LCOV_EXCL_LINE in the source. |
| `from_vector_to_string` | 168 | 1 | UNIT | gunit with aliased buffers |  |

### vec0arena.cc

| Function | Lines | n | Class | Tool / trigger | Notes |
|---|---|---|---|---|---|
| `Vec_arena::recount` | 80-81 | 2 | UNIT | gunit (vec0arena-t.cc exists) | recount() with no growth. |

### vec0label.cc

| Function | Lines | n | Class | Tool / trigger | Notes |
|---|---|---|---|---|---|
| `Vec_label_counter::assign` | 87 | 1 | FP | timing: mtr vector_counter_stale_buffer.test parks just before this | Source comment says that test pins this window. Confirm it ran in the mtr pass. |
| `vec_label_from_rec` | 249 | 1 | SQL? | mtr: a very wide table (>~100 columns) so rec_get_offsets allocates a heap | Unverified. |

### vector_distance.cc

| Function | Lines | n | Class | Tool / trigger | Notes |
|---|---|---|---|---|---|
| `euclidean/cosine/dot/manhattan_avx512` | 510-606 | 72 | HW | write off on this CPU (AVX2 only), or gunit on an AVX-512 machine | 16+27+14+15 lines. |
| `apply_wide_tier` | 856-861 | 6 | HW | gunit forcing the Sse42 tier |  |
| `apply_wide_tier` | 868-873 | 6 | HW | gunit forcing the Avx512f tier |  |
| `apply_wide_tier / apply_narrow_tier` | 891-892, 929-930 | 4 | DEF | exclude | default: branches. |
| `init_vector_distance_functions` | 942-946 | 3 | HW | needs a CPU with AVX-512 or SSE4.2-only |  |
| `vector_distance_tier_available` | 965-975, 987-988 | 12 | UNIT | already covered by gunit (vector_distance-t.cc), not measured here | Only gunit calls it. |
| `init_vector_distance_functions_tier` | 992-1010, 1024-1030 | 21 | UNIT | already covered by gunit | Only gunit calls it. |
| `vector_distance_wide_tier / narrow_tier` | 1032, 1034 | 2 | UNIT | already covered by gunit | Only gunit calls it. |
| `vector_distance_tier_label` | 1038-1039, 1044-1051 | 9 | UNIT | already covered by gunit | No caller outside this file's own description function. |
| `vector_distance_dispatch_description` | 1061-1064, 1076-1077 | 5 | UNIT | already covered by gunit | Called at startup (sql/mysqld.cc) but only the active tier's branch runs. |

## Caveats

- Classes are my reading of the code plus the statements above, not measured per arm. Every FP arm should be checked for an existing guard before a failpoint is added.
- Line totals come from per-line gcov counts and can differ by a few lines from gcov's official per-file summary.
- Which new pstress probe produced which of the 98 recently added lines was not traced.
