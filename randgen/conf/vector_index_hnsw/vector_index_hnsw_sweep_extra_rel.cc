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
# combinations.pl config: the models the 144-combination sweeps (vector_index_hnsw_sweep_{rel,dbg}.cc) do NOT cover.  Use for release AND debug builds.
#   shapes        mix_shapes + VectorOwnVectorSweep (PS-11828 / PS-11888 data shapes, every row must find itself)
#   fixed         mix_regress_fixed (PS-11615 / PS-11623 rules)
#   locks         mix_regress_locks (PS-11614; fixed table names, so 1 thread)
#   plan_churn    mix_default_safe + VectorAnnExplain at 3 threads  (the configuration that failed on 2026-11-17)
#   plan_nochurn  the same mix without ddl_churn_small  (tests the "ddl_churn_small races the oracle" hypothesis)
# Run:  MTR_BUILD_THREAD=2100 perl combinations.pl --config=conf/vector_index_hnsw/vector_index_hnsw_sweep_extra_rel.cc --basedir=<build> --workdir=<dir> \
#         --parallel=4 --run-all-combinations-once --force
# (the RocksDB plugin path below is for bld_974; the debug build has the same layout, <basedir> is substituted by the driver script's sed.)
#
$combinations = [
	[
		'--seed=time --queries=100000000 --querytimeout=180 --mysqld=--mysqlx=OFF --mysqld=--general-log=OFF --duration=420',
	],
	[
		'--threads=4 --grammar=conf/vector_index_hnsw/vector_index_hnsw.yy --redefine=conf/vector_index_hnsw/mix_shapes.yy --skip-gendata --post-gendata-sql=conf/vector_index_hnsw/init_shapes.sql --validators=CheckFieldValue --reporter=Backtrace,ErrorLog,QueryTimeout,VectorOwnVectorSweep',
		'--threads=4 --grammar=conf/vector_index_hnsw/vector_index_hnsw.yy --redefine=conf/vector_index_hnsw/mix_regress_fixed.yy --gendata=conf/vector_index_hnsw/vector_index_hnsw.zz --post-gendata-sql=conf/vector_index_hnsw/init_vectors_hnsw.sql --validators=CheckFieldValue,VectorAnnErrorParity,VectorAnnEquivalence,VectorHintHonoured --reporter=Backtrace,ErrorLog,QueryTimeout',
		'--threads=1 --grammar=conf/vector_index_hnsw/vector_index_hnsw.yy --redefine=conf/vector_index_hnsw/mix_regress_locks.yy --gendata=conf/vector_index_hnsw/vector_index_hnsw.zz --post-gendata-sql=conf/vector_index_hnsw/init_vectors_hnsw.sql --validators=CheckFieldValue,VectorAnnErrorParity,VectorAnnEquivalence,VectorHintHonoured --reporter=Backtrace,ErrorLog,QueryTimeout',
		'--threads=3 --grammar=conf/vector_index_hnsw/vector_index_hnsw.yy --redefine=conf/vector_index_hnsw/mix_default_safe.yy --gendata=conf/vector_index_hnsw/vector_index_hnsw.zz --post-gendata-sql=conf/vector_index_hnsw/init_vectors_hnsw.sql --validators=CheckFieldValue,VectorAnnErrorParity,VectorAnnEquivalence,VectorHintHonoured,VectorAnnExplain --reporter=Backtrace,ErrorLog,QueryTimeout',
		'--threads=3 --grammar=conf/vector_index_hnsw/vector_index_hnsw.yy --redefine=conf/vector_index_hnsw/mix_default_safe_nochurn.yy --gendata=conf/vector_index_hnsw/vector_index_hnsw.zz --post-gendata-sql=conf/vector_index_hnsw/init_vectors_hnsw.sql --validators=CheckFieldValue,VectorAnnErrorParity,VectorAnnEquivalence,VectorHintHonoured,VectorAnnExplain --reporter=Backtrace,ErrorLog,QueryTimeout',
	],
	[
		'--mysqld=--innodb-buffer-pool-size=256M',
		'--mysqld=--innodb-buffer-pool-size=32M',
		'--mysqld=--transaction-isolation=READ-COMMITTED --mysqld=--innodb-buffer-pool-size=64M',
	],
]
