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

# DDL-31: aux metadata in INFORMATION_SCHEMA on a release build.
# qa_ddl_31 uses no debug-only command, so the same MTR test runs on both
# builds and must give the same (recorded) result: aux tables listed in
# INNODB_TABLES / INNODB_INDEXES / INNODB_TABLESPACES with the right parent,
# after CREATE, a replace, RENAME, a cross-schema move and a restart; nothing
# left after DROP; no error or warning in the log.
# The test files are copied from ../mysql-test (this kit) into each build's
# mysql-test directory.
#
#   ./t_ddl31_release.sh > ddl31.out 2>&1
#
# Needs REL, DBG. About 5 minutes. Result: ~/ddl31.zip
W=${W:-$HOME/qa_ddl31}; PORT=${PORT:-3740}
. "$(dirname "$0")/lib.sh"
MTSRC=$(cd "$KIT/../mysql-test" && pwd) || { echo "no ../mysql-test next to this script"; exit 1; }
report_head "DDL-31: aux metadata in I_S, release vs debug" $REL $DBG
for B in $REL $DBG; do
  bn=$(bname $B)
  if [ ! -x $B/mysql-test/mtr ] && [ ! -x $B/mysql-test/mysql-test-run.pl ]; then
    row DDL-31 "$bn: MTR present in $B/mysql-test" FAIL "install the build with its mysql-test directory"; continue; fi
  cp -r "$MTSRC/." $B/mysql-test/
  ( cd $B/mysql-test && ./mtr --suite=percona_vector --force --retry=0 --vardir=$W/var_$bn qa_ddl_31 ) > $OUT/mtr_$bn.log 2>&1
  res=$(grep -E 'percona_vector.qa_ddl_31' $OUT/mtr_$bn.log | grep -oE '\[ (pass|fail|skipped)[^]]*\]' | head -1)
  row DDL-31 "$bn: qa_ddl_31 matches the recorded result" "$(echo "$res" | grep -q pass && echo PASS || echo FAIL)" "$res"
  cp $W/var_$bn/log/qa_ddl_31.reject $OUT/qa_ddl_31_$bn.reject 2>/dev/null
  w=$(grep -hE '\[(Warning|ERROR)\].*(percona_vec|vector|aux)' $W/var_$bn/log/mysqld.1.err 2>/dev/null | wc -l)
  row DDL-31 "$bn: no aux-related warning or error in the server log" "$(pf $w 0)" "$(grep -hE '\[(Warning|ERROR)\].*(percona_vec|vector|aux)' $W/var_$bn/log/mysqld.1.err 2>/dev/null | head -2 | cut -c1-150 | tr '\n' ' ')"
done
report_end ddl31
