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
# combinations.pl config: coverage-oriented sweep of the HNSW grammar on an
# instrumented (gcov) debug build.  Goal is MORE EXECUTIONS of the vector
# paths, so the entries differ mainly in duration, thread count and which
# focused mix (--redefine) is layered over the main grammar.
#
#   MTR_BUILD_THREAD=520 VECTOR_COMPLETENESS_OFF=1 perl combinations.pl \
#     --config=conf/vector_index_hnsw/vector_index_hnsw_coverage_combo.cc \
#     --grammar=conf/vector_index_hnsw/vector_index_hnsw.yy \
#     --gendata=conf/vector_index_hnsw/vector_index_hnsw.zz \
#     --basedir=<gcov build> --workdir=<dir on a roomy disk> \
#     --parallel=2 --run-all-combinations-once --no-shuffle --force --clean
#
# Notes
# * Validators are MarkErrorLog for most trials: for coverage a validator that
#   aborts the trial early is a loss, and ResultsetCorruption rejects raw vector
#   output.  One trial runs the full oracle set from the Family 12 README.
# * --parallel=2 assigns trial N to worker ((N-1) mod 2) + 1, so the entries are
#   ordered to balance the two workers (3900 s vs 3300 s of workload).
# * mix_optimize_ceiling.yy and the same-ALTER FULLTEXT+VECTOR _BUG family are
#   left out on purpose: on builds without the PS-11623 fix (older than 9.7.4-4) both crash
#   the server, and a crash loses every gcov counter of that server.
# * VectorFaultInjector needs a debug build (session-scoped debug keywords).
# * Counters are flushed only on a clean server shutdown.
#
$combinations = [
	[
		'--seed=time --post-gendata-sql=conf/vector_index_hnsw/init_vectors_hnsw.sql --reporter=Backtrace,ErrorLog,VectorFaultInjector --queries=100000000',
	],
	[
		# worker 1: trials 1, 3, 5 (3900 s)
		'--threads=4 --duration=2400 --validators=MarkErrorLog',
		# worker 2: trials 2, 4, 6 (3300 s)
		'--threads=4 --duration=1500 --validators=MarkErrorLog',
		# worker 1
		'--threads=4 --duration=900 --redefine=conf/vector_index_hnsw/mix_optimize.yy --validators=MarkErrorLog',
		# worker 2
		'--threads=2 --duration=900 --validators=MarkErrorLog',
		# worker 1
		'--threads=1 --duration=600 --validators=CheckFieldValue,VectorAnnExplain',
		# worker 2: the full oracle set, short, on the OPTIMIZE mix
		'--threads=2 --duration=900 --redefine=conf/vector_index_hnsw/mix_optimize.yy --validators=CheckFieldValue,VectorAnnErrorParity,VectorAnnEquivalence,VectorHintHonoured',
	],
]
