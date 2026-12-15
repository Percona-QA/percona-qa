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

#
# combinations.pl config: comprehensive coverage sweep combining everything
# built/fixed across this extended HNSW vector-index session -- validator
# and transformer coverage (including the custom
# ExecuteAsPreparedAcrossIndexRebuild transformer built this session) plus
# thread-count/duration diversity for crash/stress fuzzing, all against the
# main grammar (which now carries every _BUG/safe-check rule from this
# session's locking-read, FK-cascade, RENAME TABLE, and prepared-statement-
# across-rebuild investigations, including the PS-11614 and PS-11617
# regression rules). Run with --parallel=2 --run-all-combinations-once
# --force at the combinations.pl invocation level (not embedded here);
# --run-all-combinations-once auto-sets --trials to the total combination
# count, so it doesn't need to be passed separately (confirmed from
# combinations.pl's own source, lines ~156-168).
#
# --duration and --queries are deliberately left OFF combinations.pl's own
# top-level flags and instead embedded per dimension-2 entry below --
# confirmed from source (combinations.pl line ~284,
# `$command .= " --duration=$duration" if $duration ne '';`) that a
# top-level --duration is only injected when explicitly passed, so omitting
# it there and embedding a different value per entry is how "small vs
# large" run durations coexist in one sweep. --queries=100000000 overrides
# runall-new.pl's own default cap of 1000 queries (confirmed from source,
# runall-new.pl line 80), which would otherwise stop several of these
# trials well before their --duration elapses.
#
# Same --seed=time convention as vector_index_hnsw_seedsweep.cc, for the
# same reason: a top-level combinations.pl --seed resolves once for the
# whole sweep (same PRNG seed reused by combinations.pl's own trial
# shuffling), whereas embedding "--seed=time" as a literal string lets each
# trial's own runall-new.pl invocation resolve a fresh timestamp at ITS
# start. --post-gendata-sql is still not in combinations.pl's auto-forwarded
# option whitelist, so it stays folded into the fixed first dimension.
#
# threads and validators/transformers remain correlated into ONE dimension
# (never independent), for the exact reason documented in
# vector_index_hnsw_seedsweep.cc: CheckFieldValue/VectorAnnExplain/
# Transformer all carry hard-assertion checks that are only trustworthy at
# --threads=1 (see README.md's documented ddl_churn_small race caveat at
# --threads>1). The two threads=2/threads=4 entries below carry NO
# validators or transformers -- pure crash/hang/assert discovery via the
# reporters only, which is what higher thread counts are actually good for
# in this kit.
#
# Wall-clock budget (target ~2h, --parallel=2): 5 short trials (threads=1,
# --duration=300 each, ~5min run + ~2.5min gendata/wrap overhead =~ 8min
# each =~ 40min serial) plus 2 long trials (threads=2 --duration=1800 =~
# 33min with overhead; threads=4 --duration=2400 =~ 43min with overhead).
# Even in the worst-case round-robin split across 2 parallel workers (both
# long trials landing on the same worker -- combinations.pl assigns trial
# IDs to workers by simple round-robin modulo, not by known duration, see
# source line ~271), that worker's total is ~33+43+two shorts(~16min) =~
# 92min -- comfortably under the 2h goal with real headroom for setup-
# overhead variance, never over it.
#
$combinations = [
	[
		'--seed=time --post-gendata-sql=conf/vector_index_hnsw/init_vectors_hnsw.sql --reporter=Backtrace,ErrorLog,QueryTimeout --queries=100000000',
	],
	[
		# Short validator/transformer-focused runs, threads=1 (~5-8 min
		# each) -- covers this session's CheckFieldValue/VectorAnnExplain-
		# asserted _BUG/safe-check rules (PS-11614's regression rule, the
		# FK cascade/SET NULL/RENAME safe-checks, ANN prepared-statement-
		# rebuild coverage) plus every custom and shipped transformer this
		# session touched or built.
		'--threads=1 --duration=300 --validators=CheckFieldValue,VectorAnnExplain',
		'--threads=1 --duration=300 --validators=Transformer --transformers=ExecuteAsPreparedAcrossIndexRebuild',
		'--threads=1 --duration=300 --validators=Transformer --transformers=ExecuteAsPreparedOnce,ExecuteAsPreparedTwice',
		'--threads=1 --duration=300 --validators=Transformer --transformers=ExecuteAsView,ExecuteAsDerived',
		'--threads=1 --duration=300 --validators=Transformer --transformers=LimitIncrease,LimitDecrease',
		# Longer, crash/stress-focused runs, no validators -- pure
		# concurrent DML/DDL fuzzing at scale, exercising every DDL-
		# refusal, FK-cascade, RENAME, and locking-read rule under real
		# thread contention.
		'--threads=2 --duration=1800',
		'--threads=4 --duration=2400',
	],
]
