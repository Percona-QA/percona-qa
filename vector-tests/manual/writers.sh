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

# writers.sh: concurrent writer streams for CR-07 and CC-12 (sourced).
# shellcheck shell=bash
# gen_stream <writer> <first id> <count> <dims> <mix> -> SQL on stdout.
# Every statement that succeeds prints an ack line ("I <id>", "U <id>",
# "D <id>", "R <n>", "A <n>"); mysql -B stops at the first error, so the
# acks are exactly the statements that committed.
#   mix "dml":  80 % INSERT, 15 % UPDATE of an earlier own row, 5 % DELETE
#   mix "soak": 40 % INSERT, 20 % UPDATE, 10 % DELETE, 20 % ANN, 10 % rolled-back trx of 5 inserts
gen_stream() {
  awk -v w=$1 -v base=$2 -v n=$3 -v dim=$4 -v mix=$5 -v tbl=${6:-test.t} -v seed=$RANDOM$RANDOM '
  function vec(   s, j) { s = "["; for (j = 1; j <= dim; j++) s = s (j > 1 ? "," : "") sprintf("%.5f", rand() * 2 - 1); return s "]" }
  BEGIN { srand(seed); k = 0; rb = 0
    for (i = 1; i <= n; i++) {
      r = rand()
      if (mix == "dml") { ins = 0.80; upd = 0.95; del = 1.00; ann = 1.00 } else { ins = 0.40; upd = 0.60; del = 0.70; ann = 0.90 }
      if (r < ins || k < 5) {
        id = base + k; k++
        printf "INSERT INTO %s (id, v, w) VALUES (%d, STRING_TO_VECTOR(\x27%s\x27), %d); SELECT \x27I\x27, %d;\n", tbl, id, vec(), w, id, id
      } else if (r < upd) {
        id = base + int(rand() * k)
        printf "UPDATE %s SET v = STRING_TO_VECTOR(\x27%s\x27) WHERE id = %d; SELECT \x27U\x27, %d;\n", tbl, vec(), id, id
      } else if (r < del) {
        id = base + int(rand() * k)
        printf "DELETE FROM %s WHERE id = %d; SELECT \x27D\x27, %d;\n", tbl, id, id
      } else if (r < ann) {
        printf "SELECT \x27A\x27, COUNT(*) FROM (SELECT id FROM %s FORCE INDEX (vk) ORDER BY DISTANCE(v, STRING_TO_VECTOR(\x27%s\x27), \x27EUCLIDEAN\x27) LIMIT 10) x;\n", tbl, vec()
      } else {
        printf "BEGIN;"; for (j = 0; j < 5; j++) printf " INSERT INTO %s (id, v, w) VALUES (%d, STRING_TO_VECTOR(\x27%s\x27), %d);", tbl, 900000000000 + w * 100000000 + rb++, vec(), w
        printf " ROLLBACK; SELECT \x27R\x27, 5;\n"
      }
    } }'
}
