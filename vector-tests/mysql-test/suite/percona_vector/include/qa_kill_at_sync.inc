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

# Run $vq_stmt on a new connection, park it at DEBUG_SYNC point $vq_sync,
# kill -9 the server and restart it. The statement's connection is reaped
# (lost) and closed. Needs have_debug_sync.
# If the point is never reached, the wait times out after 60 s with a
# warning in the result and the statement completes before the kill: the
# recorded result then shows the post-statement state (REVIEW it).
--connect (vq_kcon, localhost, root,,)
eval SET DEBUG_SYNC = '$vq_sync SIGNAL vq_at_crash WAIT_FOR vq_never_comes';
--send_eval $vq_stmt
--connection default
SET DEBUG_SYNC = 'now WAIT_FOR vq_at_crash TIMEOUT 60';
--source include/kill_and_restart_mysqld.inc
--connection vq_kcon
--error 0,2013,2006
--reap
--disconnect vq_kcon
--connection default
