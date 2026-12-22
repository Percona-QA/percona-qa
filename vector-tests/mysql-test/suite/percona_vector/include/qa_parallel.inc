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

# Run "$vq_par_call(<n>)" on $vq_par_n new connections at once (n = 1..N),
# then reap them all (each must succeed) and disconnect.
--let $vq_par_i = 1
while ($vq_par_i <= $vq_par_n)
{
  --connect (vq_par$vq_par_i, localhost, root,,test)
  --send_eval $vq_par_call($vq_par_i)
  --inc $vq_par_i
}
--let $vq_par_i = 1
while ($vq_par_i <= $vq_par_n)
{
  --connection vq_par$vq_par_i
  --reap
  --disconnect vq_par$vq_par_i
  --inc $vq_par_i
}
--connection default
