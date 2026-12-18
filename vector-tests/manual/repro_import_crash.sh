#!/bin/bash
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

# Reproduce PS-12165 on any MySQL / Percona Server tarball (no vector index needed).
#   ./repro_import_crash.sh ~/mysql-26.10.0.1-linux-glibc2.28-x86_64
# Result: prints the IMPORT and SHOW CREATE TABLE outcome and the crash lines;
# the server log is kept as ~/imp_crash_<version>.err
B=${1:?usage: $0 <unpacked tarball dir>}
[ -x $B/bin/mysqld ] || { echo "no $B/bin/mysqld"; exit 1; }
D=$HOME/imp_crash_up
pkill -f -- "--datadir=$D/data" 2>/dev/null; sleep 2; rm -rf $D; mkdir -p $D
M="$B/bin/mysql -uroot -S $D/mysqld.sock"

$B/bin/mysqld --no-defaults --initialize-insecure --basedir=$B --datadir=$D/data > $D/init.log 2>&1 \
  || { echo "initialize failed, see $D/init.log"; exit 1; }
$B/bin/mysqld --no-defaults --basedir=$B --datadir=$D/data --port=3799 --socket=$D/mysqld.sock \
  --mysqlx=OFF --log-error=$D/mysqld.err --pid-file=$D/mysqld.pid > /dev/null 2>&1 &
SRV=$!
for i in $(seq 1 60); do $M -e "SELECT 1" > /dev/null 2>&1 && break; sleep 1; done
V=$($M -N -e "SELECT CONCAT(@@version, ' (', @@version_comment, ')')") || { echo "server did not start, see $D/mysqld.err"; exit 1; }
echo "== server: $V"

$M <<'SQL'
CREATE DATABASE src; CREATE DATABASE dst;
CREATE TABLE src.t1 (id BIGINT UNSIGNED PRIMARY KEY, v VARBINARY(16) NOT NULL, c INT,
                     extra BIGINT UNSIGNED NOT NULL DEFAULT 7);
SET SESSION cte_max_recursion_depth = 10000;
INSERT INTO src.t1 (id, v, c)
  WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < 2000)
  SELECT i, RANDOM_BYTES(16), i FROM n;
CREATE TABLE dst.t1 (id BIGINT UNSIGNED PRIMARY KEY, v VARBINARY(16) NOT NULL, c INT);
ALTER TABLE dst.t1 DISCARD TABLESPACE;
SQL

# Export: the lock lasts while this session sleeps; copy only the .ibd, then wait for THIS session only
$M -e "FLUSH TABLES src.t1 FOR EXPORT; SELECT SLEEP(10); UNLOCK TABLES" > /dev/null 2>&1 &
HOLD=$!
for i in $(seq 1 20); do [ -f $D/data/src/t1.cfg ] && break; sleep 0.5; done
cp $D/data/src/t1.ibd $D/data/dst/
echo "== copied: $(ls $D/data/dst/)"
wait $HOLD

echo "== connection 1: IMPORT"
$M -e "ALTER TABLE dst.t1 IMPORT TABLESPACE" 2>&1
echo "== connection 2: SHOW CREATE TABLE"
$M -e "SHOW CREATE TABLE dst.t1" 2>&1 | head -3
sleep 2
if kill -0 $SRV 2>/dev/null; then
  echo "== RESULT: no crash on $V"
  $B/bin/mysqladmin -uroot -S $D/mysqld.sock shutdown 2>/dev/null
else
  echo "== RESULT: CRASH on $V"
  grep -E 'Index root in InnoDB|Assertion failure|got signal' $D/mysqld.err
fi
wait $SRV 2>/dev/null
cp $D/mysqld.err $HOME/imp_crash_$(echo "$V" | cut -d' ' -f1).err
echo "== log kept: $HOME/imp_crash_$(echo "$V" | cut -d' ' -f1).err"
rm -rf $D
