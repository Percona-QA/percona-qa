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
# combinations.pl config: one-factor-at-a-time smoke check for the sweep files (every model once, every server option once, CrashRecovery once), 45 s each.
# Run with --run-all-combinations-once.
#
$combinations = [
	[
		'--seed=time --queries=100000000 --querytimeout=180 --mysqld=--mysqlx=OFF --duration=45 --threads=2 --reporter=Backtrace,ErrorLog,QueryTimeout --grammar=conf/vector_index_hnsw/vector_index_hnsw.yy --redefine=conf/vector_index_hnsw/mix_default_safe.yy --gendata=conf/vector_index_hnsw/vector_index_hnsw.zz --post-gendata-sql=conf/vector_index_hnsw/init_vectors_hnsw.sql --validators=CheckFieldValue,VectorAnnErrorParity,VectorAnnEquivalence,VectorHintHonoured --mysqld=--innodb-buffer-pool-size=256M',
		'--seed=time --queries=100000000 --querytimeout=180 --mysqld=--mysqlx=OFF --duration=45 --threads=2 --reporter=Backtrace,ErrorLog,QueryTimeout --grammar=conf/vector_index_hnsw/vector_index_hnsw.yy --redefine=conf/vector_index_hnsw/mix_scenarios.yy --gendata=conf/vector_index_hnsw/vector_index_hnsw.zz --post-gendata-sql=conf/vector_index_hnsw/init_vectors_hnsw.sql --validators=CheckFieldValue,VectorAnnErrorParity,VectorAnnEquivalence,VectorHintHonoured --mysqld=--innodb-buffer-pool-size=256M',
		'--seed=time --queries=100000000 --querytimeout=180 --mysqld=--mysqlx=OFF --duration=45 --threads=2 --reporter=Backtrace,ErrorLog,QueryTimeout --grammar=conf/vector_index_hnsw/vector_index_hnsw.yy --redefine=conf/vector_index_hnsw/mix_optimize.yy --gendata=conf/vector_index_hnsw/vector_index_hnsw.zz --post-gendata-sql=conf/vector_index_hnsw/init_vectors_hnsw.sql --validators=CheckFieldValue,VectorAnnErrorParity,VectorAnnEquivalence,VectorHintHonoured --mysqld=--innodb-buffer-pool-size=256M',
		'--seed=time --queries=100000000 --querytimeout=180 --mysqld=--mysqlx=OFF --duration=45 --threads=2 --reporter=Backtrace,ErrorLog,QueryTimeout --grammar=conf/vector_index_hnsw/vector_index_hnsw.yy --redefine=conf/vector_index_hnsw/mix_stream.yy --skip-gendata --post-gendata-sql=conf/vector_index_hnsw/init_stream.sql --validators=VectorAnnEquivalence,VectorAnnErrorParity --mysqld=--innodb-buffer-pool-size=256M',
		'--seed=time --queries=100000000 --querytimeout=180 --mysqld=--mysqlx=OFF --duration=45 --threads=2 --reporter=Backtrace,ErrorLog,QueryTimeout --grammar=conf/vector_index_hnsw/vector_index_hnsw.yy --redefine=conf/vector_index_hnsw/mix_cosine.yy --skip-gendata --post-gendata-sql=conf/vector_index_hnsw/init_cosine.sql --validators=CheckFieldValue,VectorAnnExplain,VectorAnnEquivalence,VectorAnnErrorParity,VectorHintHonoured --mysqld=--innodb-buffer-pool-size=256M',
		'--seed=time --queries=100000000 --querytimeout=180 --mysqld=--mysqlx=OFF --duration=45 --threads=2 --reporter=Backtrace,ErrorLog,QueryTimeout --grammar=conf/vector_index_hnsw/vector_index_hnsw.yy --redefine=conf/vector_index_hnsw/mix_params.yy --skip-gendata --post-gendata-sql=conf/vector_index_hnsw/init_params.sql --validators=CheckFieldValue,VectorIndexParams,VectorAnnEquivalence,VectorAnnErrorParity --mysqld=--innodb-buffer-pool-size=256M',
		'--seed=time --queries=100000000 --querytimeout=180 --mysqld=--mysqlx=OFF --duration=45 --threads=2 --reporter=Backtrace,ErrorLog,QueryTimeout --grammar=conf/vector_index_hnsw/vector_index_hnsw.yy --redefine=conf/vector_index_hnsw/mix_sift.yy --skip-gendata --post-gendata-sql=rqg_data/init_sift.sql --validators=CheckFieldValue,VectorAnnEquivalence,VectorAnnErrorParity --mysqld=--innodb-buffer-pool-size=256M',
		'--seed=time --queries=100000000 --querytimeout=180 --mysqld=--mysqlx=OFF --duration=45 --threads=2 --reporter=Backtrace,ErrorLog,QueryTimeout --grammar=conf/vector_index_hnsw/vector_index_hnsw.yy --redefine=conf/vector_index_hnsw/mix_minilm.yy --skip-gendata --post-gendata-sql=rqg_data/init_minilm.sql --validators=CheckFieldValue,VectorAnnEquivalence,VectorAnnErrorParity --mysqld=--innodb-buffer-pool-size=256M',
		'--seed=time --queries=100000000 --querytimeout=180 --mysqld=--mysqlx=OFF --duration=45 --threads=2 --reporter=Backtrace,ErrorLog,QueryTimeout --grammar=conf/vector_index_hnsw/vector_index_hnsw.yy --redefine=conf/vector_index_hnsw/mix_default_safe.yy --gendata=conf/vector_index_hnsw/vector_index_hnsw.zz --post-gendata-sql=conf/vector_index_hnsw/init_vectors_hnsw.sql --validators=CheckFieldValue,VectorAnnErrorParity,VectorAnnEquivalence,VectorHintHonoured --mysqld=--innodb-buffer-pool-size=32M',
		'--seed=time --queries=100000000 --querytimeout=180 --mysqld=--mysqlx=OFF --duration=45 --threads=2 --reporter=Backtrace,ErrorLog,QueryTimeout --grammar=conf/vector_index_hnsw/vector_index_hnsw.yy --redefine=conf/vector_index_hnsw/mix_default_safe.yy --gendata=conf/vector_index_hnsw/vector_index_hnsw.zz --post-gendata-sql=conf/vector_index_hnsw/init_vectors_hnsw.sql --validators=CheckFieldValue,VectorAnnErrorParity,VectorAnnEquivalence,VectorHintHonoured --mysqld=--transaction-isolation=READ-COMMITTED --mysqld=--innodb-buffer-pool-size=64M',
		'--seed=time --queries=100000000 --querytimeout=180 --mysqld=--mysqlx=OFF --duration=45 --threads=2 --reporter=Backtrace,ErrorLog,QueryTimeout,CrashRecovery --grammar=conf/vector_index_hnsw/vector_index_hnsw.yy --redefine=conf/vector_index_hnsw/mix_params.yy --skip-gendata --post-gendata-sql=conf/vector_index_hnsw/init_params.sql --validators=CheckFieldValue,VectorIndexParams,VectorAnnEquivalence,VectorAnnErrorParity --mysqld=--innodb-buffer-pool-size=256M',
	],
]
