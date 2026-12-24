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
# combinations.pl config for the memory-accounting family (PS-11750, Innodb_hnsw_memory_used): mix_memory.yy is a STANDALONE, SINGLE-THREAD grammar, so the only
# dimension is the server set-up.  VectorMemoryAccounting is listed last: its end-of-run check drops every vector table and asserts the counter is exactly 0.
#
#   MTR_BUILD_THREAD=2100 perl combinations.pl --config=conf/vector_index_hnsw/vector_index_hnsw_sweep_mem.cc --basedir=<build> \
#     --workers=3 --trials=12 --duration=300 --run-all-combinations-once --force
#   (debug and ASan are slower: add --mysqld=--innodb-buffer-pool-size=256M as here and expect ~1/3 of the statements per minute)
#
$combinations = [
	[
		'--seed=time --queries=100000000 --querytimeout=180 --mysqld=--mysqlx=OFF --mysqld=--sql-mode=ONLY_FULL_GROUP_BY,STRICT_TRANS_TABLES,NO_ZERO_IN_DATE,NO_ZERO_DATE,ERROR_FOR_DIVISION_BY_ZERO,NO_ENGINE_SUBSTITUTION --duration=300 --threads=1 --grammar=conf/vector_index_hnsw/mix_memory.yy --skip-gendata --validators=CheckFieldValue --reporters=Backtrace,ErrorLog,QueryTimeout,VectorMemoryAccounting --mysqld=--general-log=OFF',
	],
	[
		'--mysqld=--innodb-buffer-pool-size=256M',
		'--mysqld=--innodb-buffer-pool-size=32M',
		'--mysqld=--transaction-isolation=READ-COMMITTED --mysqld=--innodb-buffer-pool-size=64M',
		'--mysqld=--innodb-buffer-pool-size=256M --mysqld=--innodb-parallel-read-threads=1',
	],
]
