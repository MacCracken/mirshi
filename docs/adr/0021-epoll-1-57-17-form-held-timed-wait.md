# 0021 — epoll in the agnos 1.57.17 form, a timed wait the loop holds, a connect with its own deadline

**Status**: Accepted (v1.14.0 — epoll_ctl#20 / epoll_wait#21 / sock_connect#47 / power_source#114)
**Date**: 2026-12-24

## Context

agnos 1.57.17 gave epoll an interest per target, targets that are not fds, and a wait with a time; 1.57.18
gave `sock_connect#47` the same kind of deadline. The cyrius 6.7.22+ agnos stdlib is written for that form:
- `sys_epoll_set` is op 3, and `sys_epoll_wait(epfd, events, max, timeout_ms)` passes `EPW_TIMED`;
- `sys_epoll_wait`, `net_connect_nb`, `fd_wait_ready`, `sys_chdir`, `sys_getcwd` and `sys_fsync` first ask
  `power_source#114`, once per process, whether the kernel is 1.57.18 or later, and do without on an older one.

mirshi 1.13.1 answered none of it. Op 3 was -1, a timed wait was one pass of the untimed one, a timed connect
waited the full 8 s, and `#114` was ENOSYS, so the stdlib refused a working directory mirshi has had since
1.13.1 and synced every filesystem where `fsync#115` syncs one file.

A socket was watched by the stdlib's own tagged handle, read as `id & 7`
([ADR 0015](0015-io-mux-emulated-epoll-timerfd-executed-pipe.md), consequence 1). The kernel makes no such
guess: its op 1 takes a fd of the 32-entry table and nothing else.

mirshi is one single-threaded supervisor in a `wait4(-1)` loop. A wait that sleeps in it stops every process,
and readiness (a socket, a deadline) is not something `wait4` reports.

## Decision

**`epoll_ctl#20` and the watch list are the kernel's.** An instance holds up to 128 `{target, interest}`
entries. Op 1 takes a fd 0..31, or one of mirshi's own signalfd / timerfd / epoll ids (which stand for small
fds the kernel would have given), and watches it for input. Op 3 sets a target's whole interest, or deletes it
with 0, and takes only an open signalfd or timerfd or `EP_TCP | id` of a conn or listener the caller owns. A
tagged socket handle is refused by both, so `id & 7` is gone. `EPOLLERR` and `EPOLLHUP` are always reported; a
refused or reset conn is `IN | ERR | HUP` and a peer that has closed is `IN | RDHUP`, as in the kernel's
`tcp_ep_events`.

**A process in a timed wait is held.** The call looks at every watch once. If nothing is ready and the wait is not
over, the child stays stopped at the call with its registers as it made it (`STRAT_HELD`), and the loop answers it
later by running the same handler again (`_epw_pass`). A held process takes no turn of the loop, however many of
them there are. The deadline and the signals posted since the wait began are in the child's record (`C_EPW_DL`,
`C_EPW_SIG`). The deadline is kept in µs and rounded up, so a wait is never short. The caller's buffer is checked
once, before the wait, as the kernel does.

**While a process is held, the loop sleeps in `ppoll` and not in `wait4`** (`_next_stop`). Only five things can
matter to it inside mirshi: another child stops or dies, a watched socket becomes ready, a deadline passes, a
watched timerfd expires, a signal is posted.
- The first is a signalfd for SIGCHLD, which the kernel sends the tracer at every ptrace stop. The supervisor blocks
  SIGCHLD for itself and sets its action back to the default (a launcher that ignored it hands that on, and an ignored
  signal is never queued). If the signalfd cannot be made, mirshi says so and exits 125.
- The sockets are in the same poll set, and the first deadline or timer is its timeout.
- `kill#16` is itself a stop, and asks for a look at once.

A Linux signal sent to a held child from outside is the one thing that wakes nobody: the kernel queues it for a
stopped process and tells neither it nor its tracer. So the loop asks for one at every look (`PTRACE_PEEKSIGINFO`)
and sleeps at most 250 ms. A child that has one makes the same call again (`rip` goes back over the 2-byte `syscall`
instruction). The signal stops it on the way and is handled as any other; if it lives, its wait goes on.

**Every child starts with no Linux signal blocked** (`_child_setup`). It clears its mask before the exec, both of the
supervisor's SIGCHLD and of whatever mirshi's launcher had blocked and handed on. An agnos process starts with nothing
blocked, and a signal that stayed queued would bring a held process back to its call without end. It also closes a
hole older than this release: the exec stops for the tracer by a SIGTRAP, and where a launcher had that blocked the
program ran untraced, with its numbers as Linux calls, past `--root`. A child that cannot be traced, or cannot clear
its mask, is not run (exit 126).

Stops are tried for before each sleep. A look is made when one is due, or once a millisecond while the other
children never let the loop sleep. With no process held the loop blocks in `wait4(-1)` as before.

**`sock_connect#47` with `SC_TIMED`** waits for min(a4, ~8 s). With a4 = 0 the id comes back at once, in a slot of
its own kind (`SLOT_CONNECTING`) until the handshake ends. While it is on its way `#48` / `#109` answer -1, `#49` 0
and `#106` the address it dials; epoll says how it ended.

**`power_source#114` answers 0, "cannot say".** mirshi asks the host nothing about its power. The value matters
less than its sign: -1 is what a kernel before 1.57.18 answers.

**The level is agnos 1.57.18 / 1.57.19.** What agnos 1.58.0 added to op 3, pipe ends and the keyboard, is
refused, as a 1.57.19 kernel refuses it.

## Consequences

- **Positive** — the stdlib's epoll, connect and working-directory paths run under mirshi with no ENOSYS line. A
  program waits for its deadline in one call instead of polling, uses next to no CPU meanwhile, and delays nobody:
  a process that makes 20 calls takes no longer beside 1, 2, 3 or 14 waiting ones than beside none (1 to 22 ms on a
  busy machine). Socket watching is exact. No child-seccomp delta.
- **Negative** — an agnos program that watched the stdlib's tagged handle through op 1 now gets -1, as the kernel
  answers; `EP_TCP | id` by op 3 is the replacement. A UDP id can no longer be watched, because the kernel's
  `EP_TCP` names a TCP id. A Linux signal from outside mirshi can take 250 ms to reach a held process. One parked
  in `waitpid#4` or `execwait#37` still gets it only when that call ends, unless it is SIGKILL. A launcher that shielded
  the program by blocking a signal no longer does; one that ignores the signal still does.
- **Neutral** — a child's death posts no SIGCHLD under mirshi, so it does not end the parent's wait as it does
  on the kernel (filed on the [roadmap](../development/roadmap.md)). mirshi's op 1 still answers 0 for a target
  it already watches and keeps one entry, where the kernel keeps both and reports the fd twice.

## Alternatives considered

- **Have the child issue the call again each time**: skip it, move `rip` back over the `syscall` instruction, idle
  up to 1 ms in each pass. It needs no change to the loop, and it was built first. One waiting process works. Each
  further one is another child that is always ready to be served, and `wait4(-1)` serves the oldest ready child
  first, so a younger one starved: 20 calls took 2.8 s beside two waiting processes and 13.8 s beside three.
  Serving in rotation cures that and leaves the idle, which every other call then waits out.
- **Look at the held processes every millisecond**, with no signalfd and no sockets in the loop's sleep. Simpler, but
  a stop or an event then waits up to a millisecond, and a missed wake-up only shows as lateness, which no test
  catches on a busy machine.
- **Leave the launcher's signal mask to the children, and pass over the blocked signals in `_host_signal`.** It keeps
  what the launcher may have meant. It cannot be kept for SIGTRAP, it makes each look walk the whole queue, and an
  agnos process would start with signals blocked that no agnos program blocked.
- **Wait in the supervisor for the whole time.** Simplest, and it stops every other process for as long as the
  caller asked. A parent waiting without a limit for its child's signal would never get it.
- **Keep reading `id & 7` from a tagged handle.** It was exact only while the stdlib's table and mirshi's agreed,
  and it accepted what the kernel refuses, so a program could pass here and fail there.
- **Answer 1 (mains) from `#114`.** It would be a claim about the machine that nobody measured.
