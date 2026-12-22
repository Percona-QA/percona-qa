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

# Count error-log messages containing the text $vq_log_pattern that were
# logged at or after $vq_log_t0 (set it once near the top of the test:
#   --let $vq_log_t0 = `SELECT NOW(6)`
# ). Prints "errlog_matches[<label>]: N" with $vq_log_label as the label.
# Reads performance_schema.error_log, so no perl and no environment
# variables are needed (neither "let VAR =" exports nor --write_file
# expansion work in this mysqltest build). Messages suppressed with
# mtr.add_suppression() are still in the table.
if ($vq_log_pattern == '')
{
  --die qa_errlog_count.inc: set \$vq_log_pattern
}
if ($vq_log_t0 == '')
{
  --die qa_errlog_count.inc: set \$vq_log_t0
}
--let $vq_log_n = `SELECT COUNT(*) FROM performance_schema.error_log WHERE logged >= '$vq_log_t0' AND data LIKE CONCAT('%', '$vq_log_pattern', '%')`
--echo errlog_matches[$vq_log_label]: $vq_log_n
