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

# Helper procedures. Source once per test (after any restart they persist;
# drop them with qa_procs_drop.inc at the end).
#
# vq_check_ascending(k): runs the ANN query on test.t1 for the query vector
#   in @vq_q with LIMIT k through a cursor (which keeps the ORDER BY order)
#   and returns rows_returned and order_violations (expected 0).
# vq_fill_random(n, dim, seed): inserts n rows with pseudo-random vectors
#   (components in [0, 100), a fixed hash of row, dimension and seed, so
#   the data is identical on every run) into test.t1 (id, v), ids 1..n.
--disable_query_log
DROP PROCEDURE IF EXISTS vq_check_ascending;
DROP PROCEDURE IF EXISTS vq_fill_random;
DELIMITER |;
CREATE PROCEDURE vq_check_ascending(IN k INT)
BEGIN
  DECLARE done INT DEFAULT 0;
  DECLARE d DOUBLE;
  DECLARE prev DOUBLE DEFAULT NULL;
  DECLARE n INT DEFAULT 0;
  DECLARE bad INT DEFAULT 0;
  DECLARE c CURSOR FOR
    SELECT DISTANCE(v, @vq_q, 'EUCLIDEAN') FROM t1
     ORDER BY DISTANCE(v, @vq_q, 'EUCLIDEAN') LIMIT k;
  DECLARE CONTINUE HANDLER FOR NOT FOUND SET done = 1;
  OPEN c;
  rd: LOOP
    FETCH c INTO d;
    IF done THEN LEAVE rd; END IF;
    SET n = n + 1;
    IF prev IS NOT NULL AND d < prev THEN SET bad = bad + 1; END IF;
    SET prev = d;
  END LOOP;
  CLOSE c;
  SELECT n AS rows_returned, bad AS order_violations;
END|
CREATE PROCEDURE vq_fill_random(IN n INT, IN dim INT, IN seed INT)
BEGIN
  DECLARE i INT DEFAULT 1;
  DECLARE j INT;
  DECLARE s TEXT;
  WHILE i <= n DO
    SET s = '[';
    SET j = 1;
    WHILE j <= dim DO
      SET s = CONCAT(s, IF(j > 1, ',', ''), ROUND(MOD(i * (2654435761 + j * 2246822519) + seed * 97 + j * j * 7919, 100003) / 1000, 3));
      SET j = j + 1;
    END WHILE;
    INSERT INTO t1 (id, v) VALUES (i, STRING_TO_VECTOR(CONCAT(s, ']')));
    SET i = i + 1;
  END WHILE;
END|
DELIMITER ;|
--enable_query_log
