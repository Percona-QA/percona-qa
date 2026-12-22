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
# combinations.pl config: extended sweep, release build.
# Run (see the README, "Extended runs with combinations.pl"):
#   MTR_BUILD_THREAD=<free base> perl combinations.pl --config=conf/vector_index_hnsw/vector_index_hnsw_sweep_rel.cc --basedir=<build> \
#       --workdir=/dev/shm/<dir> --parallel=3 --trials=<N> --seed=<fixed, so a failing trial can be replayed> --force
# Dimensions (a trial draws one value from each; combinations.pl cannot express "only for", so debug-only reporters live in the debug file):
#   1 fixed: seed=time (resolved per trial), query cap, query timeout, mysqlx off, run length
#   2 model: grammar + redefine + init + the validators that model needs (kept together: some validators are only valid with their own tables)
#   3 threads, 4 server options (buffer pool pressure, server-wide READ COMMITTED; page size cannot be varied: RQG reuses a 16k template datadir), 5 reporters
# VectorRecallDrift is not in the cross-product: it needs per-model environment variables, which combinations.pl cannot set per trial.
#
$combinations = [
	[
		'--seed=time --queries=100000000 --querytimeout=180 --mysqld=--mysqlx=OFF --mysqld=--sql-mode=ONLY_FULL_GROUP_BY,STRICT_TRANS_TABLES,NO_ZERO_IN_DATE,NO_ZERO_DATE,ERROR_FOR_DIVISION_BY_ZERO,NO_ENGINE_SUBSTITUTION --duration=480',
	],
	[
		'--grammar=conf/vector_index_hnsw/vector_index_hnsw.yy --redefine=conf/vector_index_hnsw/mix_default_safe.yy --gendata=conf/vector_index_hnsw/vector_index_hnsw.zz --post-gendata-sql=conf/vector_index_hnsw/init_vectors_hnsw.sql --validators=CheckFieldValue,VectorAnnErrorParity,VectorAnnEquivalence,VectorHintHonoured',
		'--grammar=conf/vector_index_hnsw/vector_index_hnsw.yy --redefine=conf/vector_index_hnsw/mix_scenarios.yy --gendata=conf/vector_index_hnsw/vector_index_hnsw.zz --post-gendata-sql=conf/vector_index_hnsw/init_vectors_hnsw.sql --validators=CheckFieldValue,VectorAnnErrorParity,VectorAnnEquivalence,VectorHintHonoured',
		'--grammar=conf/vector_index_hnsw/vector_index_hnsw.yy --redefine=conf/vector_index_hnsw/mix_optimize.yy --gendata=conf/vector_index_hnsw/vector_index_hnsw.zz --post-gendata-sql=conf/vector_index_hnsw/init_vectors_hnsw.sql --validators=CheckFieldValue,VectorAnnErrorParity,VectorAnnEquivalence,VectorHintHonoured',
		'--grammar=conf/vector_index_hnsw/vector_index_hnsw.yy --redefine=conf/vector_index_hnsw/mix_stream.yy --skip-gendata --post-gendata-sql=conf/vector_index_hnsw/init_stream.sql --validators=VectorAnnEquivalence,VectorAnnErrorParity',
		'--grammar=conf/vector_index_hnsw/vector_index_hnsw.yy --redefine=conf/vector_index_hnsw/mix_cosine.yy --skip-gendata --post-gendata-sql=conf/vector_index_hnsw/init_cosine.sql --validators=CheckFieldValue,VectorAnnExplain,VectorAnnEquivalence,VectorAnnErrorParity,VectorHintHonoured',
		'--grammar=conf/vector_index_hnsw/vector_index_hnsw.yy --redefine=conf/vector_index_hnsw/mix_params.yy --skip-gendata --post-gendata-sql=conf/vector_index_hnsw/init_params.sql --validators=CheckFieldValue,VectorIndexParams,VectorAnnEquivalence,VectorAnnErrorParity',
		'--grammar=conf/vector_index_hnsw/vector_index_hnsw.yy --redefine=conf/vector_index_hnsw/mix_sift.yy --skip-gendata --post-gendata-sql=rqg_data/init_sift.sql --validators=CheckFieldValue,VectorAnnEquivalence,VectorAnnErrorParity',
		'--grammar=conf/vector_index_hnsw/vector_index_hnsw.yy --redefine=conf/vector_index_hnsw/mix_minilm.yy --skip-gendata --post-gendata-sql=rqg_data/init_minilm.sql --validators=CheckFieldValue,VectorAnnEquivalence,VectorAnnErrorParity',
	],
	[
		'--threads=1',
		'--threads=3',
	],
	[
		'--mysqld=--innodb-buffer-pool-size=256M',
		'--mysqld=--innodb-buffer-pool-size=32M',
		'--mysqld=--transaction-isolation=READ-COMMITTED --mysqld=--innodb-buffer-pool-size=64M',
	],
	[
		'--reporter=Backtrace,ErrorLog,QueryTimeout,CrashRecovery',
		'--reporter=Backtrace,ErrorLog,QueryTimeout,CrashRecovery,VectorRestartCheck',
	],
]
