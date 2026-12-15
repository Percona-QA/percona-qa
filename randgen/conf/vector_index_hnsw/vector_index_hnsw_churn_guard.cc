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
# Validates the VectorAnnExplain key-absent guard (2026-12-01): mix_default_safe INCLUDING ddl_churn_small + VectorAnnExplain at 3 threads, the
# configuration that failed 6 of 9 trials before the guard (EXPLAIN shows NO on vidx_small while another connection had dropped vk_small).
# 3 server options x 3 seeds = 9 trials.  Expected after the guard: 9/9 STATUS_OK (the validator logs how many verdicts it skipped).
#   MTR_BUILD_THREAD=2400 perl combinations.pl --config=conf/vector_index_hnsw/vector_index_hnsw_churn_guard.cc --basedir=<build> --workdir=<dir> --parallel=3 --run-all-combinations-once --force
$combinations = [
	[
		'--queries=100000000 --querytimeout=180 --mysqld=--mysqlx=OFF --mysqld=--general-log=OFF --duration=420 --threads=3 --grammar=conf/vector_index_hnsw/vector_index_hnsw.yy --redefine=conf/vector_index_hnsw/mix_default_safe.yy --gendata=conf/vector_index_hnsw/vector_index_hnsw.zz --post-gendata-sql=conf/vector_index_hnsw/init_vectors_hnsw.sql --validators=CheckFieldValue,VectorAnnErrorParity,VectorAnnEquivalence,VectorHintHonoured,VectorAnnExplain --reporter=Backtrace,ErrorLog,QueryTimeout',
	],
	[
		'--seed=101', '--seed=202', '--seed=303',
	],
	[
		'--mysqld=--innodb-buffer-pool-size=256M',
		'--mysqld=--innodb-buffer-pool-size=32M',
		'--mysqld=--transaction-isolation=READ-COMMITTED --mysqld=--innodb-buffer-pool-size=64M',
	],
]
