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

# killtest_query.yy
#
# Dedicated single-thread grammar for the KILL QUERY vs. long
# ha_innobase::vec_read_next() scan investigation (parked 2026-09-30,
# resumed) -- NOT part of the main vector_index_hnsw.yy fuzzing mix. Run
# with --threads=1 against init_killtest.sql (via
# --post-gendata-sql=conf/vector_index_hnsw/init_killtest.sql) and
# --reporter=Backtrace,ErrorLog,QueryTimeout with --querytimeout set below
# the scan's expected duration.
#
# The "unsatisfiable LIMIT" (set above killtest_tbl's own row count, so it
# can never be satisfied) makes the HNSW search run until it has no candidate
# left. FORCE INDEX is required: without it the optimizer answers any LIMIT that
# is not below the row count with a table scan and a sort, and vec_read_next()
# is never called. Check with EXPLAIN FORMAT=TREE: it must show "Vector index
# search". Each candidate visited hits the thd_killed() poll at the top of
# vec_read_next()'s loop (storage/innobase/handler/ha_innodb.cc, ~line
# 12291), which is exactly the property under test: does QueryTimeout's
# KILL QUERY actually interrupt this scan, or does it run to completion
# regardless (which would mean the poll is broken/unreachable)? Expected
# pass signal: "Killing query" in the RQG log, never "Killing thread" (the
# escalation that would fire if the first KILL QUERY had no effect).

query:
	SELECT id FROM killtest_tbl FORCE INDEX (vk) ORDER BY DISTANCE(v, STRING_TO_VECTOR('[500,500,500,500]'), 'EUCLIDEAN') LIMIT 999999999 ;
