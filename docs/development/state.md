# mirshi — Current State

> Refreshed every release. CLAUDE.md is preferences/process/procedures
> (durable); this file is **state** (volatile).

## Version

**1.14.0** — 2026-12-24. **Toolchain `6.7.18` → `6.7.24`, and epoll and connect as agnos 1.57.17 / 1.57.18 have
them** ([ADR 0021](../adr/0021-epoll-1-57-17-form-held-timed-wait.md)). The 6.7.24 stdlib is written for that
kernel, and mirshi answered as an older one.
- **epoll:** op 3 sets one target's interest or deletes it, `EP_TCP | id` names a conn or listener, 128 watches,
  and `epoll_wait#21` waits for its caller's time (never early; a signal ends it with -4). Op 1 refuses a tagged
  socket handle, as the kernel does.
- **The loop:** a process in a timed wait is held stopped and takes no turn. While one is, the loop sleeps in a
  `ppoll` over a SIGCHLD signalfd and the held processes' sockets, until the first deadline or timer, and at most
  250 ms, because a signal from outside mirshi wakes nobody.
- **Traced or not run:** every child clears its Linux signal mask before the exec, whatever the launcher blocked, and
  one that cannot be traced is refused (126). A blocked SIGTRAP let a program run untraced, past `--root`.
- **`sock_connect#47`** takes its caller's deadline, or none: then epoll says how the connect ended.
- **`power_source#114`** answers 0. The stdlib asks it for the kernel's age, so `chdir`, `getcwd` and `fsync` now
  run through the stdlib too.

`cyrius test` 743/0; 34 `scripts/it/*` gates (new: `net_connect_dl.sh`) and `docker/smoke.sh` green.
**1.13.1** — 2026-11-12. **The process environment** (agnos 1.57.18,
[ADR 0020](../adr/0020-process-environment-lexical-cwd-init-env-inherited-fds.md)):
- **The working directory:** `chdir#112` / `getcwd#113`, a per-process string; every relative path is joined to
  it and cleaned lexically (the kernel's `path_clean_join`). The root child starts in mirshi's directory (`/`
  under `--root`).
- **The init env:** `HOME=/` + `PWD=<cwd>`, or a #37 / #43 env blob, whose `PWD=` seeds the child's cwd.
- **What a child is born with:** its creator's fds 0..31 (spawn#3 too), the creator's `exec_redirect#62` set
  (the kernel's per-process pairs, consumed by every #37 / #43 return), `CLEANFD`; a failed exec is #43's -4 /
  -5 (#37 / #3: -1) through a status pipe.

`cyrius test` 616/0; 33 `scripts/it/*` gates (new: `procenv.sh`) and `docker/smoke.sh` green.
**1.13.0** — 2026-11-12. **The agnos ABI re-sync, the cheap band** ([ADR 0019](../adr/0019-abi-resync-cheap-band-supervisor-side.md)):
thirteen numbers that fell to ENOSYS now answer as the kernel at agnos `aef48206` (1.57.19) does.
- **Filesystem:** `readdir#81` / `readdir_at#101` (supervisor-side `getdents64` into the kernel's 64-byte
  records; the cursor is the host's opaque `d_off` cookie), `lstat#102`, `statfs#103`, `mountlist#104` (one
  ext2 `"/"`), `fsync#115` (Linux `fsync` in the child).
- **Processes:** `proclist#99` (mirshi's record table; records now carry a 32-byte name), `sched_yield#44`,
  `sched_yield_to#108` (the kernel's authority rule), `spawn_limits#107` (-1 until the caps are enforced).
- **The log:** `klug#36` answers 0 bytes.
- **Net (`--net`):** `icmp_echo_ex#100` (#55 with the caller's timeout) and `sock_peer#106`.
- Under `--root` the path calls resolve inside the root. The child-seccomp delta is `lstat` (6) and `fsync` (74).

`cyrius test` 533/0; 32 `scripts/it/*` gates (new: `resync.sh`) and `docker/smoke.sh` green.
**1.12.3** — 2026-11-12. **The P(-1) sweep** ([audit](../audit/2026-11-12-audit.md)): four parallel reviews against the
kernel at agnos `aef48206`, and their repairs.
- **Hardening:**
  - `--root` path ops run in the supervisor on `RESOLVE_IN_ROOT`-resolved parents.
  - Children start with fds 0–2 and ROOTFD only.
  - `#37`/`#43` paths resolve inside the root.
  - More reserved egress blocks.
  - `sock_listen`'s class is decoded.
  - UDP bind has no `SO_REUSEADDR`.
- **Robustness:** a dead child's sockets and slots are released, orphaned records are reaped, and receives
  peek before they take.
- **Fidelity:** `spawn_path`'s argv form plus about 20 kernel edge answers.
- **Speed and structure:** emulated calls answer at the enter stop (−2 ptrace calls), and `dispatch.cyr` is
  split into band files.

`cyrius test` 440/0; 31 `scripts/it/*` gates (new: `churn.sh`, `edges.sh`) and `docker/smoke.sh` green.
**1.12.2** — 2026-11-12. **Quick kernel-fidelity repairs**, each checked against the kernel at agnos
`aef48206` (1.57.19):
- The signalfd follows `vfs_read_signalfd`: `pending & watched` with the blocked mask not consulted, a
  4-byte record answering 4, 0 when nothing is pending, a new signalfd per call, `close#6` freeing its
  slot. Under 1.12.1 an agnos signalfd never received a signal. ADR 0014 is amended.
- `sigprocmask#17` refuses a NULL set and stores the set verbatim for `how` >= 2.
- `flock#59` refuses an fd that is not a file or a directory.
- `sock_send#48` answers 0 when its 8 s window expires.

The roadmap is reorganized (1.12.3 sweep → 1.13.x ABI re-sync → … → the 2.0.0 backlog). `cyrius test`
402/0; all 29 `scripts/it/*` gates and `docker/smoke.sh` green.
**1.12.1** — 2026-11-12. **Toolchain `6.7.9` → `6.7.18`, with `lib/` re-vendored to the 6.7.18 bundle**
(`cyrius lib sync --full`: 113 `.cyr` files, all byte-identical to the bundle; `cyrius.lock` regenerated).
**Plus the agnos 1.57.13 band the 6.7.11+ stdlib issues**, all supervisor-EMULATE
([ADR 0018](../adr/0018-agnos-1-57-13-band-fd-kind-console-mode-send-dl.md)):
- `sock_send_dl#109`: #48 with a caller ceiling, in the net band. It is on the stdlib's own socket-write
  path, so it was a stray ENOSYS line in every socket writer.
- `console_mode#110`: echo off/on and typeahead flush on the console tty (the first tty among fds 0/1/2).
  The mode dies with its holder, and the echo is restored at exit and when HUP/INT/QUIT/TERM ends mirshi.
- `fd_kind#111`: an `FdKind` for a child fd, via `pidfd_getfd` + `fstat` + `TCGETS`, and by slot for
  mirshi's emulated event fds.

Build warning-free; `cyrius test` 398/0; all 29 `scripts/it/*` gates (new: `fdkind_console.sh`,
`send_dl.sh`) and `docker/smoke.sh` green.
**1.12.0** — 2026-11-12. **Toolchain `6.6.20` → `6.7.9`, with `lib/` re-vendored to the 6.7.9 bundle**
(`cyrius lib sync --full`: 113 `.cyr` files, all byte-identical to the bundle; `cyrius.lock` regenerated).
No mirshi source change. The 6.7.9 agnos stdlib issues no new agnos syscall numbers, so the coverage matrix
is unchanged. Build warning-free; `cyrius test` 329/0; all 27 `scripts/it/*` gates and `docker/smoke.sh`
green at the new pin.
**1.11.4** — 2026-11-12. **Toolchain `6.6.2` → `6.6.20`, with `lib/` re-vendored to the 6.6.20 bundle**
(`cyrius lib sync --full`: 113 `.cyr` files, all byte-identical to the bundle, sha256-locked in the new
`cyrius.lock`). The one source change: mirshi's local `sys_memfd_create` is gone, because cyrius 6.6.5's
stdlib grew the identical wrapper and the duplicate made the build warn. Build is warning-free; `cyrius
test` 329/0; all 27 `scripts/it/*` gates and `docker/smoke.sh` green at the new pin.
**1.11.3** — 2026-09-30. `uptime_us#95` emulated (µs `CLOCK_MONOTONIC`, the #40 epoch), so the stdlib clock
stops latching to ms and printing an ENOSYS line; `sysinfo#35` writes the kernel's length tier (40/104/200/208:
the per-core tick band from host `/proc/stat`).
**1.11.2** — 2026-09-14. `ao_to_o` maps `AO_NOFOLLOW` / `AO_EXCL`, so an agnos `open` no longer follows a symlink
or clobbers a file the same call refuses on the kernel.
**1.11.1** — 2026-09-11. Toolchain `6.4.32` → `6.6.2`, no source change.
**1.11.0** — 2026-07-08. `kbscan#42` (raw Set-1 scancodes synthesized from mirshi's stdin, for full-screen agnos
TUIs such as cyim) and `readlink#70`.
**1.10.2** — 2026-07-07. `exec_redirect#62` (agnsh's `>` and pipes, by stealing the caller's fd with
`pidfd_getfd`) and `symlink#63`, completing the exec-band re-sync.
**1.10.1** — 2026-07-07. `spawn_path#43`, the non-blocking from-path spawn behind the stdlib's `exec_*`.
Per-release detail for all of these is in [`../../CHANGELOG.md`](../../CHANGELOG.md).
**1.10.0** — 2026-07-02. **argv forwarding — the root child gets its command line.** Before this the target
agnos ELF ran with a hard-coded `argv = [path, NULL]` and every argument past the ELF path was **silently
dropped** — any arg-taking tool (kii `<image>`, descent `serve <port>`, kriya/dig/cmdrs…) saw none; iam
(arg-free) was the sole tool unaffected. `main()` now collects the trailing command line (`argv(i)…argv(n-1)`,
`i` = the target after mirshi's own flags) into a NULL-terminated vector built on the supervisor heap
**pre-fork** (inherited across the fork like the net allow-list), threaded `intercept_run` → `_child_exec` →
`sys_execve` in place of the fixed `[path, NULL]`. spawn#3 grandchildren stay `[NULL]` (agnos `spawn` passes
no argv; `_child_exec_memfd` untouched); envp stays `[NULL]` (no consumer yet). Verified: `kii <image.png>`
renders an 8 KB ANSI halfblock frame under mirshi (positional forwarded) + `--version`/`--width` (flags
forwarded); the m1_run + m2_fs exec-path gates stay green (295/0 unit unchanged). **Surfaced by the agnosticos
`mirshi-fanout` vehicle** running the ecosystem's real userland tools — the first consumer past the toy set.
Pin → `6.3.27` (unchanged — sync deferred to the tag). VERSION file bump + tag are the user's step.
**1.9.0** — 2026-07-01. **tty sizing — direction 1 is feature-complete** ([ADR 0017](../adr/0017-winsize-emulated-tiocgwinsz.md)).
agnos `winsize#60` now runs — the **entire direction-1 graphics surface** (there is no `fbinfo`/`blit` in the
agnos ABI). EMULATE, a pure supervisor return (no child buffer, like `uptime_ms#40`): mirshi reads the
controlling terminal's size via `TIOCGWINSZ` on its own stdio (the child inherits it) and returns
`(cols<<16)|rows` (cols high, rows low — matching the kernel's `fb_winsize` packing and darshana's
`tty_winsize` unpack); no tty → an **80×24 virtual default**, and it **always returns a usable size** (never
−1 — faithful to real agnos, whose framebuffer is always up). Supervisor-side `ioctl` → no child-seccomp delta;
no child buffer/path → no TOCTOU, `--root`-orthogonal. Proven by `scripts/it/winsize.sh` (no-tty→80×24 + a
pty(120×40)→120×40, proving the real `TIOCGWINSZ` read); adversarially reviewed clean (offsets/constants/
packing verified against system headers + the real darshana consumer). **With this, direction 1 is
feature-complete**: every defined, non-kernel-only agnos syscall is handled — the only ENOSYS rows left are the
agnos-kernel-only ops (`mount#11`/`umount#24`/`reboot#13`/`write_boot_checkpoint#26`) + the undefined ABI gaps.
The one remaining milestone is the v2.0.0 direction-2 "swallow". Pin → `6.3.27`.
**1.8.0** — 2026-07-01. **Info getters + advisory locks — the ENOSYS long-tail** ([ADR 0016](../adr/0016-info-getters-emulated-flock-executed.md)).
agnos `getuid#15` / `uname#34` / `sysinfo#35` / `flock#59` now run. The three info getters are **supervisor-
emulated** (synthesized agnos-native structs — mirshi never leaks host identity in the wrong shape); `flock` is
**execute-in-child** (the host kernel's inode-keyed advisory lock is exactly the agnos semantics). `getuid`
(also `geteuid`, same #15) → **0** (always root). `uname#34` writes the agnos-NATIVE 64 B struct (4×16 NUL-
padded: `sysname="AGNOS"`/`nodename="agnos"`/`release="mirshi"`/`machine="x86_64"`, NOT Linux `utsname`);
`sysinfo#35` writes the agnos-NATIVE 40 B struct (5×u64: uptime/totalram/freeram/procs/cpus) from **live host
values** (host `sysinfo#99` for uptime + RAM×`mem_unit`; `_child_count` for procs; `sched_getaffinity` popcount
for cpus) — both **hard-reject −1 if `len` < the struct size** (no partial fill). `flock#59` renumbers to Linux
`flock(73)` (op codes identical) — a real advisory lock on the child's fd; the sole child-seccomp delta. The
info getters add **zero** child syscalls (all supervisor-side). Layouts verified against the sibling `agnos`
repo (`docs/development/agnos-userland-abi.md` §4.3/§4.4 + `kernel/core/syscall.cyr` writers). Proven by
`scripts/it/flock.sh` (getuid=0 + two-OFD `LOCK_EX` contention/release) + `scripts/it/info.sh` (uname 4-field
layout + sysinfo live-value ranges + both `len`-guards); adversarially reviewed (flock-on-emulated-id→EBADF→−1;
sysinfo struct offsets probe-verified). **Value assumptions** (revisit per a real consumer): `release="mirshi"`
marks the shim (kernel writes `_AGNOS_VERSION`); `sysinfo.procs` = live count vs the kernel's high-water. Pin
→ `6.3.26`.
**1.7.0** — 2026-07-01. **I/O multiplexing — the event loop** ([ADR 0015](../adr/0015-io-mux-emulated-epoll-timerfd-executed-pipe.md)).
agnos `epoll#19–21` / `timerfd#22–23` / `pipe#25` now run: a server multiplexes a timerfd + a signalfd + a
socket on one epoll set. **epoll + timerfd are supervisor-emulated** (a server epolls sockets + signalfds,
which aren't real child fds — a real in-child epoll couldn't see them); **pipe is execute-in-child** (real
Linux `pipe2(O_CLOEXEC)`, whose ends a spawned child inherits since 1.13.1, with a
2×i32→2×u64 exit repack + an enter-stop output-probe, the sole child-seccomp delta `pipe2=293`). **timerfd** is
a supervisor-side `CLOCK_MONOTONIC` deadline (per-child 8-slot table, no real Linux timerfd; seconds capped at
`TIMERFD_SEC_CAP` + negative-reject); `read#5` delivers the u64 expiration count (deliver-then-consume).
**epoll** is a per-child instance (4 × an 8-watch list of raw ids); `epoll_wait#21` is a **heterogeneous
bounded-yield** pass (the `pause#14` model, **never** a park) — `ppoll` the supervisor-held socket host fds +
mask-test signalfds + clock-test timerfds, merge, write packed 12 B `{u32 EPOLLIN; u64 raw-id}` events (0 =
nothing ready, valid). A bit-30-clear descending tag ladder (SIGFD>TIMERFD>EPOLL>PIPE) + the pure unit-pinned
`_emu_classify` drives a `read#5`/`close#6` `>= MIN_EMU_BASE` front gate. **Socket-watching is best-effort**
(strip `id & 7` → conn slot; exact for sequential server flows, divergent under connect-failure churn — a
coordinated agnos-kernel + mirshi-shim fix lands later, wait-time `SLOT_FREE`-revalidated). Proven by
`scripts/it/pipe.sh` / `timerfd.sh` / `epoll.sh` / `epoll_wait.sh` (the heterogeneous wake — the roadmap gate —
+ best-effort socket); each band adversarially reviewed (pipe fd-leak + timerfd overflow MINORs found + fixed;
epoll clean). **Known limits**: real child fds (stdin/pipe) not epoll-watchable; a pipe read with no writer blocks
its own process, and no other; `epoll_wait`'s ≤1 ms `ppoll` head-of-line-blocks (the `pause#14`
class); the ABI-ambiguity defaults await a real consumer (ADR 0015). Pin → `6.3.25`.
**1.6.0** — 2026-07-01. **Signals — the shell's other half** ([ADR 0014](../adr/0014-signal-band-supervisor-emulated-masks-signalfd.md)).
agnos `pause#14` / `kill#16` / `sigprocmask#17` / `signalfd#18` now run — the notification half of job control
pairing with v1.5.0's `spawn`/`waitpid`. The agnos signal model is **signalfd-centric, no async `sa_handler`**,
so the whole band is **supervisor-emulated** over the v1.5.0 record table (no real host signals, no real host
fds). Each child record carries a **pending** mask (`kill#16` ORs `1<<sig`; self/direct-child scope, pid 0
protected, sig 1..63) and a **blocked** mask (`sigprocmask#17`); a signal is deliverable iff `pending &
~blocked` (agnos `1<<sig` convention — bit N = signal N, **not** libc's `1<<(sig-1)`). `signalfd#18` returns an
opaque `SIGFD_BASE + slot` fd (per-child 8-slot table); a `read#5` on it delivers the lowest watched-and-
deliverable signal as an **8-byte number** (returns 8), clearing the pending bit **after** the write
(deliver-then-consume — a failed write never loses the signal), else agnos −1 (non-blocking). `pause#14` is a
**bounded yield** (returns 0; idles a 1 ms supervisor quantum if nothing pending) — never a wedge, protecting
`_agnos_sock_recv_block`'s TLS/HTTP poll loop and leaving the v1.5.0 deadlock guard untouched. `SIGFD_BASE =
0x20000000` keeps **bit 30 clear** so it never collides with the agnos userland's own socket-fd tag
`AGNOS_SOCK_TAG = 0x40000000`. The pure mask helpers are unit-pinned; the band was adversarially reviewed
(signal-loss, mask aliasing, fd-tag collision — all found + fixed). Proven by `scripts/it/signals.sh` (kill
scope + pause yield + sigprocmask oldset round-trip + the full `kill → signalfd read` delivery chain incl. the
signal-loss regression). **Known limits**: `pause` head-of-line-blocks for the 1 ms quantum; the signalfd is
**non-blocking-only**; a signalfd `close` doesn't free its mirshi slot (bounded 8/proc, freed on exit) — all
documented (ADR 0014). Pin → `6.3.23`.
**1.5.0** — 2026-07-01. **Multi-process — the agnsh crown jewel** ([ADR 0013](../adr/0013-multiprocess-supervisor-fork-record-table.md)).
agnos `spawn#3` / `waitpid#4` / `getpid#2` now run: a parent spawns children from **in-memory ELF images** and
waits their exit codes, to arbitrary depth, under one supervisor. `_trace_run` is now a `wait4(-1, __WALL)`
demux over a fixed 16-slot **per-child record table**; `spawn#3` supervisor-forks a traced grandchild
(`process_vm_readv` the ELF → `memfd` → `execveat AT_EMPTY_PATH`; the child seccomp bound gains only
`execveat`); `waitpid#4` **parks** the caller (stopped, not the supervisor) until the target exits; `getpid#2`
returns the caller's **coined agnos pid** (root=1, opaque monotonic, never reused — bidirectional-ready).
A `MAX_CHILDREN=16` cap re-closes the process-storm vector (ADR 0006); a deadlock guard stops a self-wait/
cycle from wedging the single-threaded supervisor. Proven by `scripts/it/spawn.sh` / `waitpid.sh` / `getpid.sh`
/ `spawn_storm.sh` (cap + no-leak + 3-level grandchild depth); `spawn#3` + `waitpid#4` adversarially reviewed
(the deadlock wedge was found + fixed). **Known limits**: head-of-line blocking (`sleep`/blocking I/O in the
supervisor), 8-bit exit truncation, deadlock-break-to-−1 — all documented (ADR 0013). Pin → `6.3.22`.
**1.4.0** — Net band ICMP (the arc's finale): agnos `icmp_echo#55` round-trips via an **unprivileged**
`SOCK_DGRAM`+`IPPROTO_ICMP` ping socket (never `SOCK_RAW`/`CAP_NET_RAW`); egress-checked; RTT ms; fail-closed.
**The sovereign net band (#47–57, #61) is complete.**
**1.3.0** — Net band UDP + net_config: `udp_bind#51`/`send#52`/`recv#53`/`unbind#54` supervisor-emulated (a
`SLOT_UDP` in the unified slot table; per-datagram egress on send; the sender `addr_out` repack on recv);
`net_config#61` reads the **real container-netns config** (gateway from `/proc/net/route`, DNS from
`/etc/resolv.conf`, host-IP via a getsockname trick; netmask 0-unset). **1.2.0** — Net band TCP server: `sock_listen#56`/`accept#57`
supervisor-emulated; `close#50` on a listener reaps its children; ingress loopback-default (`--net-listen-any`
to expose). **1.1.0** — Net band TCP client (the first post-v1
expansion): `sock_connect#47`/`send#48`/`recv#49`/`close#50` supervisor-emulated (the conn_id slot table;
child never holds a socket fd; seccomp allowlist unchanged); egress **default-deny** (`--net`/`--net-allow`,
SSRF-hardened, brute-force-verified over all 2³²); proven by an agnos HTTP-GET round-trip. **1.0.0** — the
clean cut: AGNOS userland in Docker, no QEMU — a representative agnos CLI
userland (`hello`/`echo`/`catfile`/`ls`/`cp`) runs under mirshi in a plain `FROM scratch` container,
fan-out-ready, seccomp-bounded (`docker/smoke.sh`); the v1 definition met, capping the 0.6→0.9 quality
arc. 0.9.0 = freeze + docs cleanup: froze the v1 contracts — the per-number **syscall-coverage
matrix** ([`../reference/syscall-coverage.md`](../reference/syscall-coverage.md), test-pinned for
agnos# 0–61) + the **CLI contract** ([`../reference/cli.md`](../reference/cli.md)) + the
**boundary-discipline ADR** ([ADR 0011](../adr/0011-mirshi-qemu-iron-boundary-discipline.md)).
0.8.0 = optimizations: **exit-stop single-register I/O** ([ADR 0010](../adr/0010-ptrace-exit-stop-single-register-io.md),
~5–7 % off the syscall-dense tax, byte-identical) + a 0-alloc gate; ptrace stays the documented default.
0.7.1 = rootfs confinement
(`--root`, audit class-(c), [ADR 0009](../adr/0009-rootfs-confinement-openat2-in-child.md)):
`--root <dir>` confines the child's filesystem via `openat2 RESOLVE_IN_ROOT` (open) +
the `*at` family with lexical `sanitize_rootrel` (mutation/metadata) + `RESOLVE_NO_MAGICLINKS`;
the container vehicle stays namespace-confined. 0.7.0 = security sweep (audit + hardening:
seccomp proven default-deny, x32 mask, fail-closed install); 0.6.0 = hardening (rlimits /
group-stop / child-hang, ADRs 0006-0008); 0.5.0 = M4 seccomp-notify feasibility + benchmark
([ADR 0005](../adr/0005-seccomp-notify-feasibility.md)); 0.4.0 = M3 Docker vehicle
(functional v1 surface complete); 0.3.0 = M2 fs; 0.2.0 = M1 translation; 0.1.0 = M0 trap loop.

## Toolchain

- **Cyrius pin**: `6.7.24` (in `cyrius.cyml [package].cyrius`); `lib/` is the full 6.7.24 snapshot,
  sha256-locked in `cyrius.lock`

## Source

**M0 trap loop** (0.1.0) + **M1 core translation** (0.2.0). x86_64 Linux only.
`mirshi <agnos-elf>` runs (translates+executes); `--selftest-trace` is the M0
trap-log mode.

- `src/main.cyr` — supervisor entry: argv dispatch. `mirshi [--selftest-trace] <agnos-elf> [args…]`.
  v1.10.0: after consuming mirshi's own leading flags, forwards the child's trailing command line
  (`argv(i)…argv(n-1)`) as a NULL-terminated heap vector into `intercept_run` → `_child_exec` → `execve`.
- `src/intercept.cyr` — the impure core: `fork`/`PTRACE_TRACEME`/`execve`, `_attach`,
  and the two loops — `_trace_log` (M0 `PTRACE_SYSEMU`, trap+log) and `_trace_run`
  (M1 `PTRACE_SYSCALL` enter/exit, translate+execute). Defines the ptrace ABI the
  Linux stdlib peer lacks (`SYS_PTRACE=101`, `PTRACE_*`, `WIFSTOPPED`/`WSTOPSIG`).
  0.8.0: the EXIT stop does single-register I/O — `PTRACE_PEEKUSER` reads only `rax`,
  `PTRACE_POKEUSER` writes it back only when the agnos return changed
  ([ADR 0010](../adr/0010-ptrace-exit-stop-single-register-io.md)).
- `src/decode.cyr` — pure decode (no syscalls): x86_64 `user_regs_struct` offsets,
  the agnos number→name/arity/pointer-arg tables, and `format_event`.
- `src/translate.cyr` — PURE agnos→Linux translation (unit-tested): number remap,
  return mapping, 2 MB mmap round-up + 6-arg synthesis, and the M2 fs helpers
  (`ao_to_o`, `dtype_to_agnos`, the stat 144→48 + getdents dirent repacks).
- `src/scratch.cyr` — M2 child-memory staging: `process_vm_readv`/`writev` + the
  red-zone `stage_at` (NUL-terminated paths / Linux structs into the stopped child).
- `src/dispatch.cyr` — `translate_dispatch`, the per-number router (execute-in-child / emulate /
  ENOSYS). Since 1.12.3 its handlers live in `src/emu_core.cyr` (shared enums, globals, the emulate
  helper) and the band files, included in this order by `src/intercept.cyr`:
  - `src/band_fs.cyr`: the fs handlers, the supervisor-side confined ops, the exit-stop repacks;
  - `src/band_net.cyr`, `src/band_signals.cyr`, `src/band_iomux.cyr`, `src/band_info.cyr`;
  - `src/band_kbscan.cyr`, `src/band_fdkind.cyr`, `src/band_console.cyr`;
  - `src/band_resync.cyr` (1.13.0): klug, sched_yield / sched_yield_to, readdir / readdir_at, proclist,
    statfs, mountlist, spawn_limits, fsync (`lstat` sits with `stat` in `band_fs.cyr`, `icmp_echo_ex` /
    `sock_peer` in `band_net.cyr`);
  - `src/band_cwd.cyr` (1.13.1): the working directory — `_path_resolve` (every relative path's join),
    chdir#112, getcwd#113, the root child's starting directory. The spawn-side environment (init env, fd
    inheritance, redirects, the exec-status pipe) is in `src/intercept.cyr`.
- `src/seccomp.cyr` — M3 bounding seccomp: a classic-BPF allowlist of the
  translation's output syscalls, installed on the child (default-on in run mode).
- `src/limits.cyr` — 0.6.0 host-resource bounds: kernel-enforced child rlimits
  (`RLIMIT_AS` 1 GiB / `RLIMIT_NOFILE` 256) set before the seccomp filter, capping
  the `mmap#27` / `open#7` exhaustion vectors ([ADR 0006](../adr/0006-host-resource-bounds-child-rlimits.md)).
- `docker/` — the v1 vehicle: a `FROM scratch` image (mirshi + agnos tools, no
  QEMU), `build.sh`/`fanout.sh`/`smoke.sh`, and `tools/*.cyr`.

Translation model: execute-in-child via `PTRACE_SYSCALL` register rewrite
([`../adr/0002`](../adr/0002-execute-in-child-translation.md)); fs calls stage
paths in the child red zone + repack output structs at the exit stop
([`../adr/0003`](../adr/0003-fs-redzone-path-staging.md)).
- M1 set: `exit#0`, `write#1`, `read#5`, `getpid#2`, `mmap#27`/`munmap#28`, `sync#12`,
  `getrandom#45`, `time_unix#46`, `uptime_ms#40`, `sleep_ms#41`.
- M2 set: `open#7`, `close#6`, `lseek#58`, `dup#8`, `mkdir#9`, `rmdir#10`, `unlink#30`,
  `rename#31`, `link#32`, `stat#33`, `getdents#29`. Path policy = transparent pass-through by
  default; under `--root` the path surface is kernel-confined (0.7.1, [ADR 0009](../adr/0009-rootfs-confinement-openat2-in-child.md)).
  The full per-number contract is frozen in [`../reference/syscall-coverage.md`](../reference/syscall-coverage.md).
- Net band (1.1.0 client + 1.2.0 server + 1.3.0 UDP/net_config + 1.4.0 ICMP,
  [ADR 0012](../adr/0012-net-band-supervisor-emulated-conn-table.md)): `sock_*#47–50/56/57` + `udp_*#51–54`
  supervisor-emulated over a unified 8-slot `{fd, kind, parent}` table (TCP conn / TCP listen / UDP;
  `close#50` reaps a listener's children). `net_config#61` reads the real netns gateway/DNS/host-IP.
  `icmp_echo#55` opens a transient unprivileged `SOCK_DGRAM`+`IPPROTO_ICMP` ping socket, round-trips one echo
  under a bounded ~3s `ppoll`, and returns the RTT ms (no slot). `sock_connect#47` waits ~8 s, or as long as its
  caller says, or not at all (1.14.0, a `SLOT_CONNECTING` slot until the handshake ends). Egress default-deny (`--net`/`--net-allow`,
  per-datagram on UDP, per-destination on ICMP); ingress loopback-default (`--net-listen-any`). **The net band
  is complete** — no net-band number (#47–57, #61) remains ENOSYS.
- Multi-process (1.5.0, [ADR 0013](../adr/0013-multiprocess-supervisor-fork-record-table.md)):
  `spawn#3`/`waitpid#4`/`getpid#2` supervisor-emulated over a `wait4(-1, __WALL)` demux loop + a fixed
  16-slot per-child record table. `spawn#3` supervisor-forks a traced grandchild from the in-memory ELF
  (`process_vm_readv` → `memfd` → `execveat`; child bound gains only `execveat`); `waitpid#4` parks the caller
  (stopped, not the supervisor) until the target exits; `getpid#2` returns the caller's coined agnos pid
  (root=1, opaque monotonic, never reused — bidirectional-ready). `MAX_CHILDREN=16` storm bound + a deadlock
  guard. Known limits: head-of-line blocking (`sleep`, the net band's waits), 8-bit exit truncation (ADR 0013).
- Signals (1.6.0, [ADR 0014](../adr/0014-signal-band-supervisor-emulated-masks-signalfd.md)):
  `pause#14`/`kill#16`/`sigprocmask#17`/`signalfd#18` supervisor-emulated over the v1.5.0 record table — no
  real host signals/fds. Per-child **pending** (`C_PENDING_SIG`) + **blocked** (`C_SIG_BLOCKED`) masks in the
  agnos `1<<sig` convention; pure helpers `_sig_valid`/`_sig_bit`/`_sig_deliverable`/`_sig_lowest`/`_sig_clear`
  in `src/children.cyr`. `kill#16` sets `1<<sig` on the target (self/direct-child scope); `pause#14` bounded-
  yields; `signalfd#18` returns an opaque `SIGFD_BASE+slot` fd (per-child 8-slot table, `SIGFD_BASE=0x20000000`
  bit-30-clear to dodge `AGNOS_SOCK_TAG`), and `read#5` delivers the lowest watched pending signal as a
  4-byte number (deliver-then-consume; the kernel's contract since 1.12.2). Known limits: `pause` head-of-line
  blocking, non-blocking-only signalfd (ADR 0014).
- I/O multiplexing (1.7.0, [ADR 0015](../adr/0015-io-mux-emulated-epoll-timerfd-executed-pipe.md)):
  `epoll#19–21`/`timerfd#22–23` supervisor-emulated, `pipe#25` execute-in-child. Per-child `C_EPOLL_TBL`
  (4 instances × a list of up to 128 `{target, interest}` watches) + `C_TIMERFD_TBL` (8-slot `CLOCK_MONOTONIC`
  deadlines) + reserved `C_PIPE_TBL`. An untimed `epoll_wait#21` is a heterogeneous **bounded-yield** pass (`ppoll`
  socket host fds + read-only mask/clock probes for signalfds/timerfds, merged into packed 12 B events).
  Since 1.14.0 ([ADR 0021](../adr/0021-epoll-1-57-17-form-held-timed-wait.md)) the list and the calls are
  agnos 1.57.17's (op 3 SET, `EP_TCP | id`, the pure `_ep_*` / `_epw_*` helpers in `src/children.cyr`), and a
  process in a timed wait is held at the call (`STRAT_HELD`, state in `C_EPW_DL` / `C_EPW_SIG`) until the loop
  (`_next_stop` / `_epw_pass` in `src/intercept.cyr`) finds its deadline, an event or a signal. A
  bit-30-clear descending tag ladder (`TIMERFD_BASE`/`EPOLL_BASE`/`PIPE_BASE` below `SIGFD_BASE`, guard
  `MIN_EMU_BASE`) + the pure `_emu_classify`/`_timer_ticks` (in `src/children.cyr`) drive a `read#5`/`close#6`
  front gate. `pipe#25` → Linux `pipe2(O_CLOEXEC)` in the child (2×i32→2×u64 exit repack, enter-stop probe;
  seccomp `pipe2=293`). Known limits: real child fds not epoll-watchable, no SIGCHLD at a child's death, the
  untimed `epoll_wait`'s ≤1 ms HOL (ADR 0015, ADR 0021).
- Info getters + locks (1.8.0, [ADR 0016](../adr/0016-info-getters-emulated-flock-executed.md)):
  `getuid#15`/`uname#34`/`sysinfo#35` supervisor-emulated (synthesized), `flock#59` execute-in-child.
  `getuid`/`geteuid`→0; `uname#34` writes the agnos-native 4×16 struct (`_put_field16` in `src/dispatch.cyr`;
  sysname=AGNOS/nodename=agnos/release=mirshi/machine=x86_64); `sysinfo#35` writes the agnos-native 5×u64
  struct from live host values (host `sysinfo#99` uptime+RAM×`mem_unit`, `_child_count` procs,
  `sched_getaffinity` popcount cpus) via `_info_scratch`; both hard-reject −1 if `len` < the struct size.
  `flock#59` renumbers to Linux `flock(73)` (op codes identical) — sole child-seccomp delta. Value
  assumptions (ADR 0016): `release="mirshi"`, `sysinfo.procs` = live count.
- tty sizing (1.9.0, [ADR 0017](../adr/0017-winsize-emulated-tiocgwinsz.md)): `winsize#60` EMULATE — a pure
  supervisor return (`_do_winsize` in `src/dispatch.cyr`, no child buffer). Reads `TIOCGWINSZ` on the
  controlling terminal (stdio 0/1/2, inherited by the child), packs `(cols<<16)|rows` (matching `fb_winsize`
  + darshana's unpack), 80×24 default if no tty; always a usable size. The whole direction-1 graphics surface
  (no `fbinfo`/`blit`). No child-seccomp delta (supervisor-side `ioctl`).

## Tests

- `tests/mirshi.tcyr` — primary suite (smoke + the pure M0 decode/format layer + the M1/M2
  translation contract + the **frozen syscall-coverage** pin (`xlat-coverage`: every agnos#
  0–61's disposition) + the pure net helpers/egress policy (1.1.0) + net_config parsers (1.3.0) +
  the multi-process record table / storm bound / ELF-size bounds (1.5.0) + the pure signal mask helpers
  (`signal-mask`, 1.6.0) + the I/O-mux tag ladder / `_emu_classify` / `_timer_ticks` (`iomux-tags`, 1.7.0);
  the 1.13.0 re-sync helpers (`resync-1.13.0`: `rd_name_keep`, `icmp_ex_timeout_ms`, the process name, the
  proclist record, the yield authority) + the 1.13.1 process environment (`procenv-1.13.1`: `path_clean_join`,
  the env-blob rules, the exec-failure codes, the cwd slots, the redirect set) + epoll in the 1.57.17 form, the
  timed wait's and the timed connect's rules (`epoll-*`, `connect-wait`, 1.14.0); **743 assertions**, hermetic)
- `scripts/it/m0_trap.sh` — M0 integration test: the real fork+ptrace trap path over
  `tests/fixtures/hi.cyr` vs the golden `tests/fixtures/hi.expected.log`.
- `scripts/it/m1_run.sh` — M1 integration test: agnos `hello`/`cat`/`exit42`/`heapuser`
  run under real translation (`heapuser` is the mmap-in-child regression gate).
- `scripts/it/m2_fs.sh` — M2 fs integration test: agnos open/read/write/close/cp/
  mkdir/rename/link/unlink/stat/getdents against a sandboxed temp rootfs (HOST EFFECTS).
- `docker/smoke.sh` — the **v1 docker gate**: build the `FROM scratch` `agnos-mirshi` image
  and run the representative userland (`hello`/`echo`/`catfile`/`ls`/`cp` — console + fs
  read/list/write) in plain containers (correct output, no qemu in image), plus a 4-container
  fan-out. The `scripts/it/*` gates + `docker/smoke.sh` are CI steps after `cyrius test`; the
  ptrace ITs need a same-uid child (no extra privilege on ubuntu-latest;
  `--cap-add=SYS_PTRACE --security-opt seccomp=unconfined` in a container).
- `scripts/it/fault_inject.sh` — 0.6.0 hardening gate (CI step, after M2): throws
  misbehaving/hostile children (bad pointers, SIGSEGV, unknown syscalls, syscall
  storm, spawn fork-bomb, and `mmap#27` / `open#7` resource-exhaustion storms) and
  asserts the supervisor stays stable + the host is untouched (9 cases).
- `scripts/it/groupstop.sh` — 0.6.0 hardening gate (CI step, after fault_inject): an
  external `SIGSTOP` to the agnos child (a ptrace group-stop) must leave the child
  runnable — mirshi resumes it and it runs to completion, no hang.
- `scripts/it/supervisor_hardening.sh` — 0.6.0 hardening gate (CI step, after
  groupstop): the supervisor's own robustness — mirshi's RSS stays flat under an
  emulated-timer (`uptime_ms#40`) storm (no per-call heap leak), and terminating
  mirshi mid-hang leaves no orphan / no zombie (`PTRACE_O_EXITKILL`). Since 1.14.0 also that a program is traced
  under a launcher that blocks SIGTRAP, and is not run where `ptrace` or the clearing of its signal mask is refused
  (python3, SKIPs without).
- `scripts/it/alloc_clean.sh` — 0.8.0 optimization gate (CI step, after supervisor): the
  per-syscall hot path allocates NOTHING per translated call — storms the EXECUTE
  pass-through (`getpid#2`) and fs path-staging (`stat#33`) classes and asserts mirshi's
  RSS stays flat (the bump allocator never frees, so a per-call alloc is linear growth).
  Teeth-verified; complements supervisor_hardening's emulate-path (`uptime#40`) check.
- `scripts/it/confine.sh` — 0.7.1 path-confinement gate (CI step, after supervisor):
  under `--root`, `open#7` escapes (abs / `..` / symlink) are clamped to the root and
  path-mutation ops denied; self-validating (proves the escape leaks without `--root`).
- `scripts/it/cli.sh` — 0.9.0 CLI-freeze gate (CI step, after confine): pins the frozen CLI
  contract ([`../reference/cli.md`](../reference/cli.md)) — usage on misuse (no args / `--root`
  without a dir → exit 2) + the `EXECVE_FAILED` (127) exit code + the fail-closed `--net-allow`.
- `scripts/it/net_client.sh` — 1.1.0 net-band TCP-client gate (CI step, after cli): mirshi's
  emulated `sock_connect#47`/`close#50` establish + tear down a real TCP connection to a local
  server, and `--net-allow` egress is enforced (un-allowed dst → agnos -1). Needs python3.
- `scripts/it/net_io.sh` — 1.1.0 net-band send/recv gate (CI step, after net_client): an agnos
  HTTP-GET round-trip (`connect`/`send`/`recv`-loop-to-EOF/`close`) proving `send#48`/`recv#49` +
  the inverted-EOF end-to-end against a local server. Needs python3.
- `scripts/it/net_server.sh` — 1.2.0 net-band TCP-server gate (CI step, after net_io): an agnos
  server (`sock_listen#56`/`accept#57`/recv/send/`close#50`-reap) accepts a real python client and
  replies, in both bind modes (loopback default + `--net-listen-any`). Needs python3.
- `scripts/it/net_udp.sh` — 1.3.0 net-band UDP gate (CI step, after net_server): an agnos UDP client
  (`udp_bind#51`/`send#52`/`recv#53`/`unbind#54`) round-trips against a python echo server — the reply
  + the sender `addr_out` {ip,port} + per-datagram egress denial. Needs python3.
- `scripts/it/net_config.sh` — 1.3.0 net_config#61 gate (CI step, after net_udp): mirshi's netns
  gateway/DNS (from `/proc/net/route` + `/etc/resolv.conf`) match the environment's own files; netmask
  0-unset, bad field -1, `--net` gating. Needs python3.
- `scripts/it/net_icmp.sh` — 1.4.0 net-band ICMP gate (CI step, after net_config): an agnos client
  pings 127.0.0.1 under mirshi via the unprivileged `SOCK_DGRAM`+`IPPROTO_ICMP` path (RTT ≥ 0) and
  per-destination egress is enforced; SKIPs gracefully where `net.ipv4.ping_group_range` / the sandbox
  forbids unprivileged ICMP. Needs python3.
- `scripts/it/spawn.sh` — 1.5.0 spawn#3 gate (CI step, after net_icmp): an agnos parent reads a child
  ELF and `sys_spawn#3`s it (memfd + execveat of the in-memory ELF); both run under one supervisor.
- `scripts/it/waitpid.sh` — 1.5.0 waitpid#4 gate (after spawn): parent spawns + `waitpid#4`s the exact
  exit code via both park+wake (live child) and the zombie fast-path; reaped-pid + self-wait → −1.
- `scripts/it/getpid.sh` — 1.5.0 getpid#2 gate (after waitpid): the root sees agnos pid 1, a spawned
  child sees its own coined pid 2 (per-child pid model).
- `scripts/it/spawn_storm.sh` — 1.5.0 fork-storm/depth gate (after getpid): spawn past `MAX_CHILDREN=16`
  returns −1 (no host process leak), and a 3-level root→child→grandchild tree proves the flat table.
- `scripts/it/signals.sh` — 1.6.0 signal-band gate (after spawn_storm): `kill#16` scope (self/child 0;
  pid0/badsig/unknown/cross-tree −1) + `pause#14` bounded yield; `sigprocmask#17` BLOCK/UNBLOCK/SETMASK
  oldset round-trip; the full `signalfd#18`+`read#5` `kill → observe` delivery chain (raw signal number,
  watch-filtered) incl. the signal-loss regression (a failed delivery must not consume the pending bit).
- `scripts/it/pipe.sh` — 1.7.0 pipe#25 gate (after signals): an agnos intra-process pipe round-trip (write
  8 → read 8, bytes match) + a create/close loop that recycles fds (no leak) + a bad-`fds_ptr` fail-clean.
- `scripts/it/timerfd.sh` — 1.7.0 timerfd#22/#23 gate (after pipe): a disarmed read → −1; a one-shot fires
  ~1s (count ≥ 1) then disarms; a periodic re-arms (two fires); negative-seconds rejected; close no leak.
- `scripts/it/epoll.sh` — 1.7.0 epoll#19/#20 gate (after timerfd), in the 1.57.17 form since 1.14.0: op 1 over the
  32-entry fd table and what it refuses, op 2 CLEAR, op 3's targets and its delete, unknown op 0 / bad epfd −1,
  the instance cap (`EPOLL_SLOTS=4`), close-recycle with no watches left (epoll_wait not exercised here).
- `scripts/it/epoll_wait.sh` — 1.7.0 epoll_wait#21 keystone (after epoll):
  - The heterogeneous wake: one epoll set watching a timerfd + a signalfd wakes on whichever fires (EPOLLIN + the
    raw id; bounded-yield 0 when idle).
  - The timed wait (1.14.0): never early, 0 ms never idles, no limit until a timerfd or a signal ends it, and a
    parent that runs while its child waits. Five processes wait at once while a sixth runs, also under a launcher
    that ignores SIGCHLD; two wake each other 2400 times by a signal and a pipe.
  - The loop meanwhile (1.14.0): signals from outside reach a waiting process, eight in a row within 3 s (a look every
    250 ms makes that 2 s), a wait uses next to no CPU and a child starts with no signal blocked, each also under a
    launcher that blocks every signal (python3); mirshi exits 125 without its signalfd.
  - Sockets by `EP_TCP | id` (1.14.0; `--net` + python3, SKIPs without python3): a waiting connection, output,
    input, the peer's FIN, the ids epoll refuses, and an echo server that waits without a limit, alone and beside twelve
    processes that never stop calling.
- `scripts/it/flock.sh` — 1.8.0 getuid#15 + flock#59 gate (after epoll_wait): `getuid`/`geteuid`→0 (always
  root) + a real two-OFD `LOCK_EX` contention (`LOCK_EX` then `LOCK_EX|NB`→−1) and release→retry succeeds.
- `scripts/it/info.sh` — 1.8.0 uname#34 + sysinfo#35 gate (after flock): the exact 4×16 uname field layout +
  values (AGNOS/agnos/mirshi/x86_64) and `len<64`→−1; sysinfo live-value ranges (uptime≥0, 0<freeram≤totalram,
  procs≥1, cpus≥1) and `len<40`→−1.
- `scripts/it/winsize.sh` — 1.9.0 winsize#60 gate (after info): the no-tty default (`(cols<<16)|rows` == 80×24)
  + a pty sized to 120×40 → `TIOCGWINSZ` reports 120×40 (proves the real read, not just the fallback; the pty
  sub-test needs python3, SKIPs without).
- `scripts/it/fdkind_console.sh` — 1.12.1 fd_kind#111 + console_mode#110 gate (after winsize):
  - Every `FdKind` and -1 case on no-tty stdio.
  - Piped stdin keeps its input.
  - On a pty: refusals, FLUSH, NOECHO hide/show, NOSERIAL, a spawned holder's mode dying with it, and the
    echo restored at exit.
  - Stdin piped with the console on stderr.
  - mirshi killed by SIGTERM / SIGINT while hiding the echo.
  - The pty sub-tests need python3 and SKIP without it.
- `scripts/it/send_dl.sh` — 1.12.1 sock_send_dl#109 gate (net band):
  - The probe, length and dead-conn order.
  - A 250 ms ceiling answering 0 on time against a peer that stops reading.
  - The stdlib's own socket write delivering with no ENOSYS line.
- `scripts/it/net_connect_dl.sh` — 1.14.0 gate for sock_connect#47's deadline and power_source#114 (net band):
  - Raw: connected, refused, and going nowhere (a listener with a full queue), waited for and not.
  - Through the stdlib: `net_connect_nb`, `fd_wait_ready`, `sys_chdir` / `sys_getcwd`, `sys_fsync`, with no ENOSYS line.
- `scripts/it/resync.sh` — 1.13.0 re-sync gate (after edges):
  - Unconfined: every answer and record layout of klug / sched_yield / readdir / readdir_at / proclist /
    sched_yield_to / lstat / statfs / mountlist / spawn_limits / fsync, with a spawned child seen in
    `proclist` and by `sched_yield_to` from both sides; no ENOSYS line.
  - Under `--root`: `..`, an absolute symlink and an escape link clamped for the listings, `lstat` / `stat`
    and `statfs`.
  - Under `--net`: `sock_peer`, and `icmp_echo_ex` (SKIPs without unprivileged ICMP).
- `scripts/it/procenv.sh` — 1.13.1 process-environment gate (after resync):
  - The root child's cwd and env; `chdir` / `getcwd`; every relative path call from the cwd.
  - spawn_path#43's env and cwd rules; the exec-failure codes (-4 / -5 / -6, -1 from #37 and #3).
  - The inherited fd table (CLEANFD, a redirect source, spawn#3); the redirect set in arm order, consumed by
    every #43 return.
  - The same cwd rules under `--root`.
- `tests/mirshi.bcyr` — benchmark stub (no-op)
- `tests/mirshi.fcyr` — fuzz stub

## Dependencies

Direct (declared in `cyrius.cyml`):

- stdlib — string, fmt, alloc, io, vec, str, syscalls, assert, bench, args

## Consumers

Intended: the **agnos CI/test fleet** (multi-container userland-concurrency fan-out),
**cloud deployment** (agnos-as-a-Linux-container), and later the **Linux-on-agnos
swallow** layer. None wired yet (scaffold).

## Target & boundary

- mirshi itself is a **Linux-target** Cyrius binary; it supervises **agnos-target** ELFs.
- v1 scope = direction 1 (AGNOS→Linux), headless CLI, no QEMU. The net band (v1.1–v1.4), multi-process
  (v1.5.0), signals (v1.6.0), I/O multiplexing (v1.7.0), info-getters + locks (v1.8.0), and tty sizing
  (v1.9.0) shipped post-v1 — **direction 1 is now feature-complete**; the Linux→AGNOS swallow (v2.0.0) is
  the one remaining milestone (see the [roadmap](roadmap.md)).
- Complements QEMU+KVM (real kernel) + iron (hardware truth); does not replace them.

## Next

See [`roadmap.md`](roadmap.md) — M0–M3 (functional v1 surface) + M4 (seccomp-notify
feasibility + benchmark) done. Now the **pure-quality closing arc** toward v1.0:
**0.6.0 hardening** — ✅ shipped 2026-06-30:
- **Host-resource bounds** ([ADR 0006](../adr/0006-host-resource-bounds-child-rlimits.md))
  — kernel-enforced child rlimits cap the `mmap#27` / `open#7` exhaustion vectors;
  PID vector already closed by the seccomp allowlist. Verified firing on an unlimited
  host (mmap storm bounds at ~1 GiB, open storm at 253 fds).
- **Fault-injection harness** wired into CI as the hardening gate (9 cases), with the
  zombie check rewritten to find mirshi's grandchild agnos zombies (not `--ppid $$`).
- **Group-stop signal handling** ([ADR 0007](../adr/0007-group-stop-signal-handling.md))
  — both trace loops discriminate a ptrace group-stop via `PTRACE_GETSIGINFO` and
  suppress it (resume with no signal). Correctness/robustness, not a hang fix.
- **Child-hang robustness** ([ADR 0008](../adr/0008-child-hang-supervisor-robustness.md))
  — a hung child is handled by design (block-mirror + `PTRACE_O_EXITKILL` + `waitpid`
  status), no watchdog; the scoping fixed a real supervisor-emulate heap leak
  (`uptime_ms#40` / `sleep_ms#41` per-call alloc → one-time static).

**0.7.0 security sweep** — ✅ shipped 2026-06-30 (phased: *harden now, confine next*).
The [audit](../audit/2026-06-30-audit.md) (32 findings; **seccomp proven default-deny**;
TOCTOU safe-by-design; `mmap` synth hardened) + the cheap hardening — fail-**closed**
seccomp install, x32-bit mask, 0600/0700 create modes. The **blocker tier is class-(c)
path-escape** (no in-supervisor path confinement; bare-CLI child reaches arbitrary host
paths, PoC-confirmed) — bounded by the container mount NS in the v1 vehicle, fixed
properly by the **0.7.1** supervisor rootfs confinement.

**0.7.1 rootfs confinement** — ✅ shipped 2026-06-30:
`--root <dir>` confines the full path surface ([ADR 0009](../adr/0009-rootfs-confinement-openat2-in-child.md)),
kernel-enforced + unprivileged. Bite 1: `open#7` → `openat2 RESOLVE_IN_ROOT` (abs/traversal/
symlink clamped; all fd-based ops transitively confined). Bite 2: `mkdir`/`rmdir`/`unlink`/
`rename`/`link`/`stat` → the `*at` family with the path lexically sanitized
(`sanitize_rootrel`: strip `/`, reject `..` — unit-tested; brute-force-verified no bypass).
Bite 3: `RESOLVE_NO_MAGICLINKS` (block proc magic-link escapes). Gate `scripts/it/confine.sh`.
The Docker vehicle stays namespace-confined (no `--root` needed). The audit's class-(c)
blocker tier is closed.

**0.8.0 optimizations** — ✅ shipped 2026-06-30: measure-first hot-path work. The ~30 µs
per-syscall tax is dominated by the two `PTRACE_SYSCALL` stops (irreducible under ptrace); the
byte-identical lever is trimming the register I/O within them. **Exit-stop single-register I/O**
([ADR 0010](../adr/0010-ptrace-exit-stop-single-register-io.md)) — `PTRACE_PEEKUSER` reads only
`rax`, `PTRACE_POKEUSER` writes it back only when it changed (~5–7 % off the syscall-dense tax,
byte-identical). **0-alloc-per-syscall gate** `scripts/it/alloc_clean.sh` (teeth-verified).
Reconciled two unachievable roadmap premises: no transparent pass-through fast-path exists in
direction 1 (even `write#1` needs the `-errno`→`-1` remap), and the seccomp-notify hybrid stays
deferred-by-data → **ptrace is the documented default**
(see [ADR 0005](../adr/0005-seccomp-notify-feasibility.md)).

**0.9.0 freeze + docs cleanup** — ✅ shipped 2026-06-30 (no behavior change): froze the v1
contracts. The per-number AGNOS→Linux **syscall-coverage matrix** ([`../reference/syscall-coverage.md`](../reference/syscall-coverage.md))
— exhaustively test-pinned for agnos# 0–61 (`xlat-coverage`, 166 assertions) and adversarially
audited row-by-row vs the code. The **CLI contract** ([`../reference/cli.md`](../reference/cli.md))
— flags, modes, exit-code map — pinned by `scripts/it/cli.sh`. The **boundary discipline**
([ADR 0011](../adr/0011-mirshi-qemu-iron-boundary-discipline.md)): mirshi *complements, never
replaces* QEMU+KVM + iron, promoted from prose to a cited decision. Guides cross-linked; ADR
index complete (0001–0011); CHANGELOG complete from 0.1.0.

**1.0.0 — the clean cut** — ✅ shipped 2026-06-30: **AGNOS userland in Docker, no QEMU**
(direction 1, headless CLI). A representative agnos CLI userland (`hello`/`echo`/`catfile`/`ls`/`cp`
— console + fs read/list/write) runs as native Linux processes under mirshi in a plain `FROM scratch`
container, fan-out-ready + seccomp-bounded — proven end-to-end by `docker/smoke.sh` (5 tools + no-QEMU
+ 4-container fan-out). The **v1 definition is met**; the 0.6→0.9 quality arc (hardened · audited ·
confined · optimized · frozen) is the foundation. Registry publishing is a documented post-v1 ops step
([`../guides/docker-fanout.md`](../guides/docker-fanout.md)), not gated by the v1 definition.

**1.1.0 — net band, TCP client** — ✅ shipped 2026-06-30: the **first post-v1 expansion**
([ADR 0012](../adr/0012-net-band-supervisor-emulated-conn-table.md)). A sandboxed agnos child can open TCP
connections through mirshi — `sock_connect#47`/`send#48`/`recv#49`/`close#50` **supervisor-emulated** (an
8-slot `conn_id→host fd` table; the child never holds a socket fd; the seccomp allowlist unchanged). Egress
is **default-deny** (`--net`/`--net-allow`, SSRF-hardened, brute-force-verified over all 2³²). Proven by an
agnos HTTP-GET round-trip (`scripts/it/net_io.sh`) — the inverted `recv#49` EOF validated live; the
socket/send/recv handlers adversarially reviewed (no fd/slot leak, OOB, SIGPIPE-kill, or overflow).

**1.2.0 — net band, TCP server** — ✅ shipped 2026-06-30: agnos server tools accept inbound TCP through
mirshi — `sock_listen#56` (bind+listen) / `sock_accept#57`, supervisor-emulated over a unified 8-slot
`{fd, kind, parent}` table (conn / listen); `sock_close#50` on a listener **reaps its accepted children**.
Ingress is **loopback-only by default** (`--net-listen-any` binds all interfaces) — the safe posture, so a
sandboxed child's server isn't network-reachable unless asked. Proven by an agnos server accepting a real
client (`scripts/it/net_server.sh`, both bind modes); the server + reap handlers adversarially reviewed (no
fd/slot leak, double/cross-close, or OOB; the reap invariant pinned in a comment).

**1.3.0 — net band, UDP + net_config** — ✅ shipped 2026-06-30: agnos UDP tools (dig/DNS-class) send +
receive datagrams — `udp_bind#51`/`send#52`/`recv#53`/`unbind#54` supervisor-emulated (a `SLOT_UDP` in the
unified table; **per-datagram egress** on send; the sender `addr_out` {ip,port} repack on recv; no EOF).
`net_config#61` reads the **real container-netns config** (gateway from `/proc/net/route`, DNS from
`/etc/resolv.conf`, host-IP via a getsockname trick; netmask 0-unset; bad field -1). Proven by an agnos UDP
round-trip + net_config matching the environment's files (`scripts/it/net_udp.sh` + `net_config.sh`); the UDP
+ net_config handlers adversarially reviewed (no leak/OOB/over-read/crash).

**1.4.0 — net band, ICMP (the arc's finale)** — ✅ shipped 2026-06-30: agnos `icmp_echo#55` (yo/ping) RTTs a
host through mirshi via an **unprivileged** `SOCK_DGRAM`+`IPPROTO_ICMP` ping socket (**never** `SOCK_RAW`/
`CAP_NET_RAW` — a privilege a sandbox deputy must not hold). A **pure** supervisor op (no child buffer):
egress-check → one echo request → bounded ~3s `ppoll(POLLIN)` → the monotonic-clock RTT ms (≥0; sub-ms=0);
fail-closed to −1 on any error (`ping_group_range` denial / send fail / timeout). Proven live
(`scripts/it/net_icmp.sh`; `icmp_echo(1.1.1.1)`=6 ms vs host `ping`=6.48 ms; SKIPs where the kernel forbids
unprivileged ICMP); the handler adversarially reviewed (**CLEAN** — no fd leak on any exit, fail-closed). **The
sovereign net band (#47–57, #61) is now COMPLETE.**

**Post-v1** (see [`roadmap.md`](roadmap.md) planned minors): the **sovereign net band** #47–57/#61
(TCP client + server + UDP + net_config + ICMP, 1.1–1.4), **multi-process** (`spawn#3`/`waitpid#4`/
`getpid#2` — the agnsh crown jewel, v1.5.0), **signals** (`pause#14`/`kill#16`/`sigprocmask#17`/
`signalfd#18` — the shell's other half, v1.6.0, [ADR 0014](../adr/0014-signal-band-supervisor-emulated-masks-signalfd.md)),
**I/O multiplexing** (`epoll#19–21`/`timerfd#22–23`/`pipe#25` — the event loop, v1.7.0,
[ADR 0015](../adr/0015-io-mux-emulated-epoll-timerfd-executed-pipe.md)), **info getters + locks**
(`getuid#15`/`uname#34`/`sysinfo#35`/`flock#59` — the ENOSYS long-tail, v1.8.0,
[ADR 0016](../adr/0016-info-getters-emulated-flock-executed.md)), **and tty sizing** (`winsize#60` — the whole
direction-1 graphics surface, v1.9.0, [ADR 0017](../adr/0017-winsize-emulated-tiocgwinsz.md)) are **complete**.
**Direction 1 (AGNOS→Linux) is feature-complete** — every defined, non-kernel-only agnos syscall is handled.
The one remaining milestone is **direction 2** — the Linux→AGNOS "swallow" (run Linux binaries on the agnos
kernel — the permanent compat layer), v2.0.0. Each direction is
its own validation surface; the translation core built here runs from both
sides. The mirshi/QEMU/iron discipline ([ADR 0011](../adr/0011-mirshi-qemu-iron-boundary-discipline.md))
holds: mirshi owns userland + Linux-compat-at-scale, never the agnos kernel or hardware truth.
