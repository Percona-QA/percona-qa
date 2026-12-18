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

# Run the vector QA MTR tests.
#   run_vector_qa.sh <mysql-test dir> [--record] [--all] [--parallel=N]
# <mysql-test dir>: the mysql-test directory of a debug build (source tree
# or install tree) into which vector-tests/mysql-test/ has been copied.
# --all also runs the tests listed in known_failures.txt.
# Logs: output_vector_{percona_vector,rpl,gr}.log in <mysql-test dir>.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
MT=${1:?usage: $0 <mysql-test dir> [--record] [--all] [--parallel=N]}
shift
RECORD=""; ALL=0; PAR=4
for a in "$@"; do
  case "$a" in
    --record) RECORD="--record" ;;
    --all) ALL=1 ;;
    --parallel=*) PAR=${a#--parallel=} ;;
    *) echo "unknown option $a"; exit 1 ;;
  esac
done
SKIP=""
if [ $ALL -eq 0 ]; then
  SKIP=$(grep -v '^#' "$HERE/known_failures.txt" | awk 'NF {printf "%s%s$", sep, $1; sep="|"}')
fi
cd "$MT" || exit 1
C="--force --max-test-fail=0 --retry=0 --big-test $RECORD"
S=()
[ -n "$SKIP" ] && S=(--skip-test="$SKIP")
./mtr $C --suite=percona_vector --do-test=qa_ --parallel=$PAR --testcase-timeout=60 \
  --vardir="$MT/var_vector_pv" "${S[@]}" > output_vector_percona_vector.log 2>&1
./mtr $C --suite=rpl --do-test=rpl_vector_qa_ --parallel=$PAR --testcase-timeout=180 \
  --vardir="$MT/var_vector_rpl" "${S[@]}" > output_vector_rpl.log 2>&1
./mtr $C --suite=group_replication --do-test=gr_vector_qa_ --testcase-timeout=60 \
  --vardir="$MT/var_vector_gr" "${S[@]}" > output_vector_gr.log 2>&1
grep -h "Completed:\|Failing test(s):\|^The servers were restarted" output_vector_percona_vector.log output_vector_rpl.log output_vector_gr.log
