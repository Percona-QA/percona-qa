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

# gdb_hold.py: hold one thread inside the server with a lock taken, while every
# other thread keeps running. Used by t_cc02_aux_lockwait.sh.
#
# Breaks on the first call of HOLD_FN for which HOLD_COND is true, lets that
# call return (so the row lock it took is held: the sub-transaction commits
# only later, in vec_ctx_step_commit), then runs sleep(HOLD_SECS) in that
# thread. During an inferior call gdb resumes all other threads, so the rest
# of the server works normally while this one waits. Then the server runs on.
#   HOLD_FN (vec_aux_update_row)  HOLD_COND (id != 0)  HOLD_SECS (30)
#   HOLD_MARK: file written when the hold starts, HOLD_DONE: when it ends
import gdb, os

FN = os.environ.get("HOLD_FN", "vec_aux_update_row")
COND = os.environ.get("HOLD_COND", "id != 0")
SECS = int(os.environ.get("HOLD_SECS", "30"))
MARK = os.environ.get("HOLD_MARK", "/dev/null")
DONE = os.environ.get("HOLD_DONE", "/dev/null")

for c in ("set pagination off", "set confirm off", "set unwindonsignal on",
          "set breakpoint pending off",
          "handle SIGUSR1 SIGUSR2 SIGPIPE SIGALRM SIGHUP SIGTERM nostop noprint pass"):
    gdb.execute(c)

state = {"fin": None}


class Fin(gdb.FinishBreakpoint):
    def stop(self):
        return True

    def out_of_scope(self):
        pass


class Hold(gdb.Breakpoint):
    def stop(self):
        try:
            ok = bool(gdb.parse_and_eval(COND))
        except gdb.error:
            ok = True
        if not ok:
            return False
        self.enabled = False
        state["fin"] = Fin(gdb.newest_frame(), internal=True)
        return False


Hold(FN)
gdb.execute("run")
if state["fin"] is not None:
    t = gdb.selected_thread()
    print("HOLD: %s returned in thread %d (LWP %d); holding %d s" % (FN, t.num, t.ptid[1], SECS), flush=True)
    gdb.execute("bt 8")
    open(MARK, "w").write("held\n")
    gdb.execute("call (unsigned int) sleep(%d)" % SECS)
    open(DONE, "w").write("released\n")
    print("HOLD: released", flush=True)
    gdb.execute("continue")
