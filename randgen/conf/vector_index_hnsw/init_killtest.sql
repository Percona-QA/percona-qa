-- Copyright (c) 2026 Percona LLC
--
-- This program is free software; you can redistribute it and/or modify
-- it under the terms of the GNU General Public License as published by
-- the Free Software Foundation; version 2 of the License.
--
-- This program is distributed in the hope that it will be useful, but
-- WITHOUT ANY WARRANTY; without even the implied warranty of
-- MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the GNU
-- General Public License for more details.
--
-- You should have received a copy of the GNU General Public License
-- along with this program; if not, write to the Free Software
-- Foundation, Inc., 51 Franklin St, Fifth Floor, Boston, MA 02110-1301
-- USA

-- init_killtest.sql
-- Fixture for the KILL QUERY vs. long ha_innobase::vec_read_next() scan
-- investigation (parked 2026-09-30, resumed).
--
-- Design history (why this ended up a single big visible table, not the
-- two-thread "invisible batch" mechanism originally planned): the poll
-- being tested, `thd_killed(m_user_thd)` in
-- storage/innobase/handler/ha_innodb.cc's vec_read_next()
-- (~line 12291), sits at the TOP of that function's `for (;;)` loop --
-- checked on EVERY candidate the graph traversal visits, unconditionally,
-- before it's even determined whether that candidate is stale/invisible or
-- perfectly valid. A two-connection MVCC setup (one connection holding a
-- REPEATABLE READ snapshot from before a second connection's bulk insert,
-- so the new rows are graph-reachable but not returnable) was originally
-- built to force many candidates down the "stale/invisible, skip via
-- continue" path specifically -- but since the poll fires on every
-- iteration regardless of which path a candidate takes afterward, it does
-- not need that scenario to be exercised: a single big, fully-visible
-- table with an "unsatisfiable LIMIT" (LIMIT set above the table's own row
-- count, so it can never be satisfied and the search must exhaust every
-- candidate -- established earlier this session, confirmed again here:
-- an 8-dim/10001-node full-graph scan took 0.566s this way) drives the
-- exact same loop, the exact same number of times, hitting the exact same
-- poll. Simpler, no coordination, no lock-contention risk -- see git
-- history of this file for the two-connection version and the several
-- real bugs it took to get that design working correctly, if a genuinely
-- stale/invisible-specific scenario is ever needed later.

DROP PROCEDURE IF EXISTS killtest_bulk_insert;
DROP TABLE IF EXISTS killtest_tbl;

CREATE TABLE killtest_tbl (
  id BIGINT UNSIGNED PRIMARY KEY,
  v VECTOR(4) NOT NULL,
  VECTOR KEY vk (v) TYPE hnsw (M = 8)
);

DELIMITER $$

-- One row at a time -- confirmed in this session's calibration that
-- multi-row bulk INSERT gives no real speedup over this (HNSW insert is
-- CPU/graph-construction bound, not per-statement-overhead bound), so the
-- simpler form is used here. Called directly (CALL killtest_bulk_insert(1,
-- N)), NOT through RQG -- this is a one-time fixture build, not a fuzzing
-- query, so it must not be subject to RQG's own QueryTimeout reporter
-- (confirmed live: with a low --querytimeout, the reporter kills whatever
-- single top-level statement has been running longest, and for a build
-- that takes 80-110 minutes at ~75-80 rows/sec, that is this INSERT loop
-- itself, well before it can ever finish).
CREATE PROCEDURE killtest_bulk_insert(IN start_id BIGINT, IN n_rows INT)
BEGIN
  DECLARE i INT DEFAULT 0;
  WHILE i < n_rows DO
    INSERT INTO killtest_tbl (id, v) VALUES (
      start_id + i,
      STRING_TO_VECTOR(CONCAT('[', RAND() * 1000, ',', RAND() * 1000, ',', RAND() * 1000, ',', RAND() * 1000, ']'))
    );
    SET i = i + 1;
  END WHILE;
  COMMIT;
END$$

DELIMITER ;

-- Row count: ~2000 for calibrating the wiring quickly; bump to
-- ~400000-500000 for the real timed run (per this session's calibration:
-- ~57-60us/candidate, ~75-80 rows/sec insert throughput -- so ~80-110
-- minutes to build, ~20-30s for the resulting scan). This runs as part of
-- --post-gendata-sql, which completes before RQG's periodic reporters
-- (including QueryTimeout) start, so it is never at risk of being killed
-- mid-build regardless of --querytimeout.
CALL killtest_bulk_insert(1, 450000);
