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
# can never be satisfied) forces the HNSW search to exhaust every graph
# candidate rather than stopping early -- established earlier this
# session. Each candidate visited hits the thd_killed() poll at the top of
# vec_read_next()'s loop (storage/innobase/handler/ha_innodb.cc, ~line
# 12291), which is exactly the property under test: does QueryTimeout's
# KILL QUERY actually interrupt this scan, or does it run to completion
# regardless (which would mean the poll is broken/unreachable)? Expected
# pass signal: "Killing query" in the RQG log, never "Killing thread" (the
# escalation that would fire if the first KILL QUERY had no effect).

query:
	SELECT id FROM killtest_tbl ORDER BY DISTANCE(v, STRING_TO_VECTOR('[500,500,500,500]'), 'EUCLIDEAN') LIMIT 999999999 ;
