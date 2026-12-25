# Changelog

Format: [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

## [1.14.0] - 2026-12-24

Toolchain `6.7.18` → `6.7.24`, and epoll and connect as agnos 1.57.17 and 1.57.18 have them. The 6.7.24 agnos
stdlib is written for that kernel, and mirshi answered as an older one
([ADR 0021](docs/adr/0021-epoll-1-57-17-form-held-timed-wait.md)). A minor version, because some answers
change on purpose: see *Changed*.

### Added

- **`epoll_ctl#20` op 3 (SET)**: a target's whole interest (`EPOLLIN` / `EPOLLOUT` / `EPOLLRDHUP`) from a4, or its
  deletion with 0. The target is an open signalfd or timerfd, or `EP_TCP | id` for one of the caller's TCP conns or
  listeners; anything else is -1. It was -1 for everything.
- **`epoll_wait#21`'s timed wait** (`EPW_TIMED`, bit 32 of `max`): a4 ms, never less, no limit when negative, and no
  idle at 0. A signal posted during the wait that is neither blocked nor SIGCONT ends it with -4. mirshi answered such
  a call as a poll, whatever the timeout. The stdlib's `sys_epoll_wait` makes it once `#114` has answered; until now
  it polled and slept in turn.
- **Waiting processes do not slow the others.** A process in a timed wait stays stopped at its call, and the
  supervisor sleeps until another process stops, a watched socket is ready, or a deadline or timer passes. That takes
  no measurable CPU time (0 of 200 ticks in 2 s). A process that makes 20 calls took 1 to 22 ms from its start to its
  end, and no longer beside one, two, three or fourteen waiting ones than beside none (20 runs each, on a busy
  machine). Under 1.13.1, where the same waiting processes poll, it took 2 to 12 ms beside none, 10 to 450 ms beside
  one and 18 ms to 16 s beside two (10 runs each), and had not finished after 60 s beside three.
- **`sock_connect#47`'s own deadline** (`SC_TIMED`, bit 32 of the source port): a4 ms instead of ~8 s. With 0 the id
  comes back at once and epoll says how the connect ended: `EPOLLOUT`, or `EPOLLERR | EPOLLHUP`. It waited ~8 s
  whatever the caller asked.
- **`power_source#114`** → 0, "cannot say". The stdlib (6.7.22 on) asks it once per process and takes -1 for a kernel
  older than 1.57.18. So under mirshi `sys_chdir` and `sys_getcwd` refused (-38) what it has answered since 1.13.1,
  `sys_fsync` synced every filesystem instead of one file, and `net_connect_nb` waited ~8 s whatever its timeout.
  All of them take the 1.57.18 path now, with no `ENOSYS` line.

### Changed

- **epoll reports what happened to a socket**, in the kernel's masks: a refused or reset conn is
  `IN | ERR | HUP` and a closed peer `IN | RDHUP`, to a watch that op 3 set and as far as it asked (`ERR` and `HUP`
  always come). A watch op 1 set still reports `IN`.
- **`epoll_ctl#20` op 1 refuses a tagged socket handle** (bit 30) and any other number that is no fd of the 32-entry
  table, as the kernel does. mirshi read a handle as `id & 7`, a guess that was wrong once the stdlib's table and
  its own differed. A program that relied on it was refused by a kernel; `EP_TCP | id` with op 3 is the way.
- **epoll cannot watch a UDP id** any more: on the kernel an `EP_TCP` target is a TCP id.
- An instance holds 128 watches, the kernel's limit (8 before).
- `epoll_wait#21` checks the whole events buffer before it looks at anything, as the kernel does, so a buffer the
  caller cannot write is -1 even when nothing is ready. An untimed call costs about 3 µs more with it: 20,000 polls of
  a ready signalfd took 765 ms of CPU time where 1.13.1 took 702 ms (best of 25 alternating runs, on a busy machine).
  50,000 calls of `getpid#2` and of `getrandom#45` are unchanged (-0.6 % and -0.4 %).
- `proclist#99` shows a process in a timed `epoll_wait#21` as blocked (6).
- A Linux signal sent from outside mirshi to a process in a timed wait can take up to 250 ms to reach it. SIGKILL is
  immediate.
- mirshi now needs a signalfd for itself, to hear of a stopped process while it sleeps. If it cannot have one it says
  so and exits 125.
- **A Linux signal that mirshi's launcher had blocked is not blocked in the agnos program any more.** A new agnos process
  has none blocked. A SIGTERM or SIGHUP sent to such a program ends it now; it used to stay queued. A signal that the
  launcher ignores is still ignored.
- **Toolchain:** the `6.7.24` pin, `lib/` re-vendored (`cyrius lib sync --full`, 92 files changed and 11 new) and
  `cyrius.lock` regenerated. `SYS_CLOCK_GETTIME`, `SYS_READLINKAT` and `AT_REMOVEDIR` are the stdlib's now. The
  binary is 226,536 bytes (272,088 at 6.7.18).
- CI and the release workflow download the toolchain installer to a file, with retries, and then run it. `sh`
  used to run whatever part of it had arrived.

### Security

- **An agnos program is never run untraced.** Its exec stops for mirshi by a SIGTRAP. Where mirshi's launcher had that
  signal blocked, the program inherited the block, the stop never came, and it ran as a plain Linux process: its
  numbers were Linux calls, and under `--root` it could read files outside the root. The same happened where an outer
  seccomp filter refuses `ptrace`. 1.13.1 does both. Now every child clears its signal mask before the exec, and one
  that cannot be traced, or cannot clear the mask, is not run: mirshi says so and exits 126.

### Tests

- `cyrius test` 743/0 (616): the watch list, the masks, the wait's argument, deadline and verdict, and the
  connect's wait, against the kernel's numbers.
- New gate `scripts/it/net_connect_dl.sh` (in CI): a connect that succeeds, one that is refused and one that goes
  nowhere (a listener whose queue is full), waited for and not; and the stdlib's `net_connect_nb`, `fd_wait_ready`,
  `sys_chdir`, `sys_getcwd` and `sys_fsync`.
- `scripts/it/epoll.sh` and `epoll_wait.sh` cover op 3, the refusals, the timed wait (with signals that do and do not
  end it) and the socket events. Five processes wait at once while a sixth runs, also when mirshi's launcher ignores
  SIGCHLD; an echo server waits without a limit, alone and beside twelve processes that never stop calling; two
  processes wake each other 2400 times; a waiting process gets the signals sent from outside mirshi, also when mirshi's
  launcher blocks every signal; and a wait uses next to no CPU, before such a signal and after it. Eight such signals,
  one after the other, have to arrive within 3 s: they take about 2 s, and about 4 s when the loop looks every 500 ms
  and not every 250. The untimed checks make the 3-argument call by number, because the stdlib's wrapper now takes a
  timeout.
- `scripts/it/supervisor_hardening.sh` runs a program that would read a file outside `--root` by Linux numbers: under a
  launcher that blocks SIGTRAP it is traced as ever, and where `ptrace` or the change of the signal mask is refused it is
  not run.

### Documentation

- The coverage matrix, ADR 0015 and `state.md` said that a pipe read with no writer stops the supervisor. It stops
  the reading process only; the others run. A comment in `scripts/it/pipe.sh` said so too.
- The CLI reference names the new causes of the exit codes 125 and 126, and their messages.
- ADR 0015, `state.md` and a comment in `src/dispatch.cyr` said that a pipe serves one process only. A spawned process
  inherits its ends since 1.13.1.
- The roadmap's planned 1.13.2 to 1.13.4 are 1.14.1 to 1.14.3, and each later line is one minor up.

## [1.13.1] - 2026-11-12

The process environment (agnos 1.57.18): a working directory per process, the kernel's init env, and what a
spawned child is born with, each checked against the kernel at agnos `aef48206`
([ADR 0020](docs/adr/0020-process-environment-lexical-cwd-init-env-inherited-fds.md)).

### Added

- **`chdir#112` / `getcwd#113`** (`src/band_cwd.cyr`). The cwd is a per-process string (`C_CWD_LEN` + a
  4 KiB slot per record). `chdir` stores the cleaned absolute path when it names a directory (a final
  symlink counts and its own path is kept; inside the root under `--root`); -1 changes nothing. `getcwd`
  never cuts: a cap below length + 1 is -1 with nothing written.
- **Relative paths resolve from the caller's cwd**, joined and cleaned lexically as the kernel's
  `path_clean_join` does (ported to `src/translate.cyr`), at every path ingress: the staged executed calls
  (`stage_path`), the supervisor-side ones (`_m2_read_path`, readdir's window, the confined `_cf_*` ops)
  and the program path of `execwait#37` / `spawn_path#43` (at most 255 bytes resolved, else -6).
  `symlink#63`'s target stays text.
- **The init env.** The root child and a #37 / #43 child get `HOME=/` and `PWD=<the creator's cwd>`; a
  #37 / #43 env blob (a3 / a4, validated as `sc_env_blob_ok` does) replaces it, and its first valid `PWD=`
  seeds the child's cwd. A bad blob falls back to the default, or is -6 in #43's flagged forms. The root
  child starts in mirshi's own working directory, or at `/` under `--root`.

### Changed

- **A spawned child inherits its creator's fd table** (fds 0..31, via `pidfd_getfd`), for spawn#3, #37 and
  #43, as on the kernel. Since 1.12.3 children had started with mirshi's fds 0–2 only. `SPAWN_F_CLEANFD`
  (#43) now keeps 0–2 plus the redirect sources.
- **`exec_redirect#62` is the kernel's per-process set**: op 0 replaces it, `REDIR_ADD` (0x100 | src) adds or
  re-points a pair (max 4), `REDIR_CLEAR` (0x200) empties it; src/dst outside [0, 32) and other ops are -1.
  The pairs apply in arm order (`2>&1`), and every #37 / #43 return clears the set, a failed one included.
  It was one global pair, consumed only by a successful spawn.
- **Exec failures are the caller's answer**, learned from a per-spawn status pipe: #43 answers -4 (missing,
  unreadable or not executable) or -5 (not an image Linux will load), #37 and spawn#3 -1. They used to
  answer a pid whose `waitpid` was -1. A fork failure in #37 / #43 is -3.
- `SPAWN_E_*` live in one enum (`src/translate.cyr`); `CHILD_REC_SIZE` is 296.

### Tests

- `cyrius test` 616/0: `path_clean_join`, `env_blob_ok`, `env_first_pwd`, `env_pwd_fits`, `spawn_exec_code`,
  the cwd slots, the redirect set (`_child_redir_op`), names and shapes for #112 / #113.
- New gate `scripts/it/procenv.sh` (in CI): the root child's cwd and env, `chdir` / `getcwd`, every
  relative path call, the #43 env and cwd rules, the exec-failure codes, fd inheritance (CLEANFD, a
  redirect source, spawn#3), the redirect set in arm order and its consumption, and the same under
  `--root`.

## [1.13.0] - 2026-11-12

The agnos ABI re-sync, the cheap band: thirteen agnos numbers that fell to `ENOSYS` (-1 and a stderr line)
now answer as the kernel at agnos `aef48206` (1.57.19) does. Every one is a different Linux call, so each
is emulated in the supervisor or renumbered, never passed through
([ADR 0019](docs/adr/0019-abi-resync-cheap-band-supervisor-side.md)).

### Added

- **Directory listings** (`src/band_resync.cyr`), supervisor-side:
  - `readdir#81(path, buf, max)` reads the NUL-terminated path from its 256-byte window (all of it
    readable, a NUL inside, else -1), then answers 0 for `max` <= 0, -1 above 16777216, -2 when nothing
    is there (the empty path included) and -4 for a non-directory.
  - It writes the kernel's 64-byte records: the name cut to at most 62 bytes on a UTF-8 boundary
    (`rd_name_keep`), a NUL, zeros, and byte 63 = `RD_DIR` | `RD_CUT`. `.` and `..` are skipped; a
    `DT_UNKNOWN` entry is asked with `newfstatat` (no-follow), so a symlink is never `RD_DIR`.
  - `readdir_at#101(path, buf, max, &cursor)` resumes from the cursor: a spent budget parks it on the
    record not taken, the end stores -1, a negative cursor is a no-op. The cursor is the host's `d_off`
    cookie, opaque to the caller; -5 is never answered.
  - Under `--root` the directory opens with `openat2(RESOLVE_IN_ROOT | RESOLVE_NO_MAGICLINKS)` on the
    supervisor's root anchor, so `..`, absolute symlinks and escape links stay inside the root.
- **`lstat#102`**: `stat#33` without following the final symlink — Linux `lstat` (6) unconfined, the
  confined `stat` with `O_NOFOLLOW` under `--root`. The `stat` path is now shared (`_m2_stat_enter`,
  `_cf_stat_how`).
- **`statfs#103`**: the kernel's 32-byte record (bsize from `f_frsize`, else `f_bsize`; blocks; bfree;
  bavail) from Linux `statfs`, or `fstatfs` on the path opened inside the root. The path is read as
  `stat`'s is (`_m2_read_path`, split out of `_cf_read_path`).
- **`mountlist#104`**: one 80-byte record, ext2 `"/"`. The host's mount table is never read.
- **`proclist#99`**: one 64-byte record per process in mirshi's table (pid, state 2/1/6/7, ppid, the name,
  0 at +56). Child records gain a 32-byte name (`C_NAME`, `CHILD_REC_SIZE` 216): the basename of the
  target, and of `execwait#37` / `spawn_path#43`'s path.
- **`sched_yield#44`** (0) and **`sched_yield_to#108`** (0 for self, a live direct child or the live
  direct parent, else -1 — the kernel's `yt_auth_ok`).
- **`klug#36`** (0 bytes: mirshi keeps no agnos log; -1 for `len` < 0) and **`spawn_limits#107`** (-1, the
  kernel's "not supported", until the process band enforces the caps in 1.13.2).
- **`fsync#115`**: -1 for fd outside [0, 32), otherwise Linux `fsync` (74) in the child.
- **Net band** (`src/band_net.cyr`, under `--net`): `icmp_echo_ex#100(dst_ip, timeout_ms)` is `icmp_echo#55`
  with the caller's wait (`icmp_ex_timeout_ms`: <= 0 is the 3 s default, at most 60 s; `_net_icmp` became
  `_net_icmp_t`), and `sock_peer#106(conn_id)` answers `(peer_ip << 16) | peer_port` for one of the
  caller's live connections (`getpeername`), else -1.
- The child seccomp allowlist gains `lstat` (6) and `fsync` (74).
- Names, arities and pointer masks for the thirteen numbers in `src/decode.cyr`.

### Tests

- `cyrius test` 533/0: the new names and shapes, `agnos_to_linux_nr` = -1 for all thirteen, `rd_name_keep`
  (the 62-byte cut never splits a 2-, 3- or 4-byte character), `icmp_ex_timeout_ms`, `_child_set_name`, the
  proclist record (`_child_pl_state` / `_child_pl_fill`) and the yield authority (`_child_yield_ok`).
- New gate `scripts/it/resync.sh` (in CI): agnos fixtures with raw syscall numbers check every answer and
  record layout above, a spawned child seen in `proclist` and by `sched_yield_to` from both sides, the
  same calls under `--root`, and the net pair under `--net` (the ICMP part SKIPs without unprivileged
  ping); no `ENOSYS` line for any of them.

## [1.12.3] - 2026-11-12

The P(-1) sweep: a whole-tree review against the agnos kernel at `aef48206` (1.57.19), with its repairs.
The findings and their dispositions are in [`docs/audit/2026-11-12-audit.md`](docs/audit/2026-11-12-audit.md).

### Security

- **Confined path ops run in the supervisor** (`src/band_fs.cyr`):
  - Under `--root`, `mkdir` / `rmdir` / `unlink` / `rename` / `link` / `stat` / `readlink` resolve their
    parent directory with `openat2(RESOLVE_IN_ROOT)` on a supervisor-held root fd, then act on the fd it
    returns.
  - A symlink inside the rootfs that names an absolute host path now resolves inside the root.
  - `..` clamps at the root, as on the kernel. A final `.` / `..` is refused.
  - The child's seccomp allowlist loses `mkdirat` / `unlinkat` / `renameat2` / `linkat` / `newfstatat` /
    `readlinkat`, and the long-unused `getpid`.
  - ADR 0009 is amended.
- **A child starts with fds 0–2 and its root anchor only** (`src/intercept.cyr`):
  - Every other inherited fd is closed before exec (`close_range`).
  - `close#6` refuses fd ≥ 32, so the anchor (fd 100) cannot be closed.
  - `dup#8` is the kernel's identity.
- **`execwait#37` / `spawn_path#43` paths resolve inside the root** under `--root` (`openat2` +
  `execveat`).
- **Egress reserved blocks** add 0.0.0.0/8, 100.64.0.0/10, 224.0.0.0/4 and 240.0.0.0/4. A broad allow
  does not cover them.
- **`sock_listen#56` decodes its argument** as the kernel does (`sock_listen_decode`):
  - The port must be 1..65535, the class 0 or 1, and the other bits 0.
  - A loopback-class listener stays on 127.0.0.1 under `--net-listen-any`.
- **`udp_bind#51` drops `SO_REUSEADDR`**, so a port that is already bound is refused, as on the kernel.
- **Paths** with a NUL inside their length, or of length 0, are refused.
- **`spawn#3`'s image memfd** is `MFD_CLOEXEC`.

### Fixed

- **Children are cleaned up:**
  - A dead child's host sockets are closed and its slots freed (`_child_release`). Its record slot keeps
    the tables for reuse.
  - Records no one can wait for are freed (`_reap_orphans`). Long runs used to fill the 16-slot table
    with orphans and run out of fds.
- **Trace-loop robustness:**
  - A failed enter-stop `GETREGS` skips the stop.
  - The host-pid lookup ignores exited records.
- **Net receive and accept:**
  - `sock_accept#57` finds a slot before it accepts.
  - TCP and UDP receives peek, then take the data only after the child's buffers were written. A failed
    write lost it.
- **`spawn_path#43`:**
  - The kernel's `len | flags` argument is decoded: `SPAWN_F_ARGV` blobs (validated: 2..1024 bytes, a
    final NUL, 1..16 entries) and `SPAWN_F_CLEANFD`.
  - It answers `-2` (table full) and `-6` (bad arguments), and refuses more than 16 tokens.
  - The stdlib's `exec_*` / `run` used the argv form, which always failed before.
- **Kernel edge answers:**
  - `close#6`: a free fd < 32 closes to 0, and so does a closed signalfd.
  - `open#7`: `AO_MODE` (bits 32..63) sets the create mode; above 07777 is refused.
  - `getdents#29`: records are padded to 8; -1 when no record fits or the size is negative.
  - `mmap#27` / `munmap#28`: a length ≤ 0 is 2 MB.
  - `sleep_ms#41`: a negative value is -1.
  - `lseek#58`: a whence outside 0..2 is -1.
  - `getrandom#45`: a length ≤ 0 is 0, and the flags are ignored.
- **Net arguments:**
  - `sock_connect#47` / `udp_bind#51` take ports 1..65535.
  - `udp_send#52` answers the frame length (payload + 42) and refuses more than 1472 bytes, with
    len ≤ 0 → 0 first.
  - `udp_recv#53` answers 0 for maxlen ≤ 0 first.
  - `net_config#61` fields 4..11 are 0.
- **Signals and epoll:**
  - `kill#16`: signal 0 is the kernel's probe (0).
  - `epoll_ctl#20`: an unknown op is 0, and op 3 is -1 until it is implemented.
  - `epoll_wait#21`: the kernel's argument checks.
- **The ENOSYS diagnostic** is printed once per number.

### Changed

- **Emulated calls get their answer at the enter stop**, which saves two ptrace calls each (getpid
  25.4 → 24.1 µs per call).
- **`src/dispatch.cyr` is split** (2,585 lines; a pure move in the same order) into:
  - `src/emu_core.cyr`;
  - the band files `src/band_{fs,net,signals,iomux,info,kbscan,fdkind,console}.cyr`;
  - `src/dispatch.cyr` itself, which keeps `translate_dispatch`.
- **28 constants** that the stdlib defines with the same value are removed from `src/`.
- **`CHILD_REC_SIZE` is unchanged**, but the record table is zeroed once at creation.
- **The roadmap** is rewritten: the 1.12 line is closed, and the sweep's design items are filed under
  1.13.x–1.16.x and 1.x.

### Tests

- `tests/mirshi.tcyr` 402 → 440:
  - the reserved egress blocks;
  - `sock_listen_decode`;
  - `ao_create_mode`;
  - `path_has_nul`;
  - `spawn_blob_ok` / `spawn_line_tokens`;
  - the getdents padding and the mmap floor;
  - the 1.12.3 freeze labels.
- **New gates:**
  - `scripts/it/churn.sh`: 40 children re-binding one UDP port, and 30 orphaning rounds.
  - `scripts/it/edges.sh`: the kernel edge answers above.
- **Extended gates:**
  - `confine.sh`: path ops through an in-root host symlink, inherited fds, and execwait under `--root`.
  - `net_server.sh`: the listen class.
  - `net_udp.sh`: the UDP contract.
  - `spawn.sh`: the argv form.
- **Updated to the kernel's answers:** `signals.sh`, `epoll.sh`, `net_config.sh`.
- **Regression checks:** `churn.sh` fails against builds with the child release or the orphan reaping
  removed. `confine.sh`'s fd case failed before the fd cleanup landed.
- **Re-verified:** `cyrius test` 440/0 + 2/0; all 31 `scripts/it/*` gates; `docker/smoke.sh`.

## [1.12.2] - 2026-11-12

Quick kernel-fidelity repairs: places where mirshi gave a different answer than the agnos kernel, each
checked against the kernel at agnos `aef48206` (1.57.19).

### Fixed

- **An agnos signalfd never received a signal under mirshi** (`src/dispatch.cyr`, filed 2026-10-12 from
  darshana's 1.1.4 audit). The read now follows the kernel's `vfs_read_signalfd`, and the epoll
  readiness test agrees with it:
  - **The blocked mask is not consulted:** the read takes the lowest signal that is pending *and
    watched*. A signalfd consumer blocks its signals first, so the old `pending & watched & ~blocked`
    made the signal it waited for the one it could never read.
  - **The record is the kernel's:** a 4-byte signal number, answering 4.
  - **Nothing pending answers 0,** not -1, so darshana's `tty_read_signal` read an empty signalfd as
    an error.
  - **A count below 4 is -1.**
  - ADR 0014 is amended.
- **`signalfd#18` makes a new signalfd on every call**, as the kernel's arm does: the fd and flags
  arguments are not consulted. mirshi updated an existing signalfd when given its id. It also stored the
  flags word in the slot's in-use cell, so a flags value of -1 freed the slot. The slot now holds
  `{watched, state}` (`SIGFD_FREE` / `SIGFD_OPEN`).
- **`close#6` on a signalfd frees its slot.** It fell through to a real Linux close of the emulated id,
  which failed and left the slot taken. So the 9th `signalfd#18` in a process was -1, and `fd_kind#111`
  kept answering SIGNALFD for a closed one.
- **`sigprocmask#17` edges:**
  - A NULL `set` is -1 with nothing changed (the kernel's `is_user_range(arg2, 8)`); mirshi took it
    as a query.
  - A `how` other than 0 or 1 stores the set verbatim, where mirshi left the mask unchanged for
    `how >= 3`.
  - mirshi still reads `set` before writing `oldset`, so a `set == oldset` alias (which POSIX allows)
    applies the caller's set. The kernel writes `oldset` first. That is kept, and is on the roadmap to
    report upstream.
- **`flock#59` refuses what the kernel refuses:** an fd that is not a file or a directory (a pipe, a
  terminal, a device), and fd < 0 or >= 32. Linux `flock(2)` locks any of those, so the check runs
  before the EXECUTE. The fd is duplicated with `pidfd_getfd` and `fstat`'d, through
  `_child_fd_dup`, now shared with `fd_kind#111`. hapi's 2026-10-28 finding was about directories;
  the kernel has since started locking those, as mirshi always did.
- **`sock_send#48` answers 0, not -1, when its ~8 s window expires with nothing sent**, the committed
  count as the kernel's D6 rule says (`TCP_PROGRESS_US`). A -1 told the program its connection was dead.
  `sock_send_dl#109` with timeout 0 inherits this. Found in the 1.12.1 review.

### Changed

- **`docs/development/roadmap.md` reorganized.** Shipped work is gone (it is in this file).
  - The filed defects were re-checked against the current kernel. Three of them it has since made right
    on its own side: `readlink#70` truncates, `rename#31` replaces, `flock#59` locks directories.
  - What remains is sequenced:
    - 1.12.3: a P(-1) audit / hardening / security sweep.
    - 1.13.x: the ABI re-sync for agnos #36–#115.
    - 1.14.x: kernel fidelity II.
    - 1.15.x: the signal model.
    - 1.16.x: supervisor concurrency.
    - 1.x: the open decisions.
    - 2.0.0: the direction-2 backlog.
- **`docs/reference/syscall-coverage.md` corrections:**
  - `kbscan#42` was still listed as an undefined gap, though it has been handled since 1.11.0.
  - #36 / #38–39 / #44 are real agnos calls (`klug`, `fbinfo`/`blit`, `sched_yield`), still ENOSYS.
  - `link#32`'s note said agnos has no symlink call, but #63 has existed since 1.10.2.
  - The rows for #17, #18, #48 and #59 and the signal footnote now describe 1.12.2.
- ADR 0018: the closed-signalfd consequence is struck, since it is fixed.

### Tests

- `tests/mirshi.tcyr` 398 → 402: the signalfd slot shape and its `SIGFD_FREE` / `SIGFD_OPEN` values.
- `scripts/it/signals.sh`:
  - The signalfd fixture asserts the kernel's contract: 0 when empty; a 4-byte record with the high
    half of an 8-byte buffer untouched; -1 for a count of 3; a blocked signal still readable; a new
    signalfd per call; flags -1 not freeing the slot; a full table; `close#6` freeing a slot once.
  - The `sigprocmask` fixture adds the NULL-set refusal and `how 3`.
- `scripts/it/epoll_wait.sh`: a blocked signal still makes the signalfd ready.
- `scripts/it/flock.sh`: a directory locks; a pipe, fd -1, fd 40 and a closed fd are -1.
- `scripts/it/send_dl.sh`: plain #48 on the stalled conn waits its window, then answers 0.
- Every updated gate fails against a clean 1.12.1 build. The deeper signalfd checks were also each
  proved against a build with that piece reverted: the blocked mask honoured, the close gate removed,
  readiness honouring the blocked mask, flags stored as the in-use cell.

## [1.12.1] - 2026-11-12

### Added

- **The agnos 1.57.13 band: `sock_send_dl#109`, `console_mode#110`, `fd_kind#111`**
  (`src/dispatch.cyr`, [ADR 0018](docs/adr/0018-agnos-1-57-13-band-fd-kind-console-mode-send-dl.md)).
  The cyrius 6.7.11+ agnos stdlib issues all three. Each probes and falls back on -1, so before this
  they took the ENOSYS path: programs ran with the pre-1.57.13 behaviour and printed a
  `mirshi: ENOSYS agnos#N -> -1` line. All three are now supervisor-EMULATE, with no child-seccomp
  change. ⚠ Linux #109/#110/#111 are `setpgid`/`getppid`/`getpgrp`; the `orig_rax = -1` skip keeps
  them from running in the child.
  - **`sock_send_dl#109`** is `sock_send#48` with a caller ceiling, in the net band (`--net`). It keeps
    the kernel's order: the conn is checked first (-1 even for len <= 0, which the stdlib's
    `#109(conn, buf, 0, 0)` support probe relies on), then len <= 0 → 0. Timeouts:
    - `timeout_us` 0 is exactly mirshi's #48.
    - `timeout_us` < 0 makes one non-blocking attempt.
    - `timeout_us` > 0 waits at most min(ceiling, 8 s, the kernel's D6 window) for send space.
    
    An expired wait answers 0, the committed count. This was on the stdlib's own socket-write path
    (`sys_write` on a tagged fd, `tls_native`), so every agnos program that wrote to a socket printed
    one stray line, and its sends ignored the deadline.
  - **`console_mode#110`** drives the console with the kernel's holder rule. The console is the
    first of mirshi's fds 0/1/2 that is a tty, the same fds `fd_kind` calls CONSOLE. The mode applies
    to whoever reads, and dies with the process that set it, on every death path.
    - `CM_NOECHO` clears `ECHO | ECHONL`, and clearing it puts back what it found.
    - `CM_FLUSH` is `tcflush(TCIFLUSH)`, or `TCSETSF` when the same call changes the echo.
    - `CM_NOSERIAL` (agnos 1.57.18) is a per-process cell (the record's new `C_CON_NOSER`), reported
      back in the previous flags.
    - Unknown bits answer -1 with nothing changed.
    - With no tty on any of the three fds, nothing changes, so scripted input survives. With stdin
      piped and stderr on a terminal, the terminal is the console and the pipe keeps its bytes.
    - mirshi restores the echo at exit, after kbscan's own restore. If mirshi itself is ended by HUP,
      INT, QUIT or TERM while it hides the echo (a Ctrl-C at a hidden prompt), handlers armed by the
      first hide restore the tty and re-raise, so mirshi dies of the same signal.
      - The handlers are installed only over SIG_DFL, and never when mirshi is a container's PID 1.
      - A SIGKILL cannot be caught.
  - **`fd_kind#111`** returns an `FdKind`.
    - mirshi's emulated signalfd/timerfd/epoll ids are answered by slot (7/9/8 while open, else -1),
      before the kernel's 32-fd bound.
    - A real fd is duplicated into the supervisor with `pidfd_getfd`, `fstat`'d and asked `TCGETS`:
      a terminal is CONSOLE, `/dev/null` is DEVICE, and a closed fd, fd < 0 or fd >= 32 is -1.
  - Decode tables name them (`sock_send_dl` arity 4, buf arg1; `console_mode` 2; `fd_kind` 1).

### Changed

- **Toolchain `6.7.9` → `6.7.18`.** `lib/` was re-vendored to match (`cyrius lib sync --full`):
  65 of the 106 top-level files changed, plus `lib/unicode/categories.cyr`. The bundle adds no
  files and removes none. All 113 `.cyr` files are byte-identical to the 6.7.18 bundle, and
  `cyrius.lock` was regenerated to their new hashes. The bump itself needed no source change; the
  band above is what it exposed. The binary is 230,592 B (217,936 B for the bump alone, 213,824 B at
  1.12.0).
- **Checked against cyrius's `ecosystem-migration.md` for 6.7.10–6.7.18.** None of its items changes
  a mirshi result. The ones that come near:
  - 6.7.14 adds `SYS_POLL = 7` to the Linux stdlib. mirshi defines no `SYS_POLL`, so nothing collides.
  - 6.7.12's `args_init()` now returns a byte count or a negative errno. `src/main.cyr:51` discards
    the return value.
  - 6.7.11/6.7.12 tighten the agnos peer's tagged-socket test, so an fd of -1 is no longer read as
    socket slot 7. That fixes the guest side and changes nothing in mirshi.
  - 6.7.16 removes `cyrius tests`, which mirshi never used.
- `CHILD_REC_SIZE` 176 → 184 (`C_CON_NOSER` at 176, cleared by `_child_alloc`).

### Tests

- `tests/mirshi.tcyr` 329 → 398: the `fd-kind`, `console-mode` and `send-dl` groups (the kernel's
  enum values, every `st_mode` type, refused bits, mode and NOSERIAL transitions, the 8 s cap, a fresh
  record's cleared cell), plus #109–#111 in the decode, arity, pointer-mask and frozen-coverage tables.
- New CI gate `scripts/it/fdkind_console.sh`, six sub-tests:
  - Every `FdKind` and -1 case on no-tty stdio (`/dev/null` stdin, piped and file stdout, a file, a
    directory, both pipe ends, the three event fds open and closed).
  - Piped stdin keeps its input through `NOECHO | FLUSH`.
  - On a real pty: CONSOLE, typeahead flushed, a hidden line not echoed and the next one echoed,
    NOSERIAL reported, a spawned holder's death giving the echo back while its parent runs, and the
    echo restored when the root exits holding NOECHO.
  - Stdin piped with stderr on the pty: a line read from stderr's tty stays hidden, and the pipe keeps
    its bytes.
  - mirshi killed by SIGTERM, then SIGINT, while it hides the echo: it dies of that signal, with the
    echo restored.
- New CI gate `scripts/it/send_dl.sh`:
  - The probe, length and dead-conn order.
  - Timeout 0 / > 0 / < 0 sends.
  - Against a peer that stops reading, a 250 ms ceiling answers 0 on time rather than after 8 s.
  - The stdlib's POSIX socket write delivers its bytes with no ENOSYS line.
- Each gate fails against a build with its piece removed: no #109 or #111 arm, the ceiling ignored,
  emulated ids unanswered, no holder-death hook, no exit restore, NOECHO not applied, the console
  limited to fd 0, no signal handlers.
- Re-verified: `cyrius build` (warning-free); `cyrius test` 398/0 + 2/0; all 29 `scripts/it/*`
  gates, with no skips; `docker/smoke.sh`, including the 4-container fan-out.
- `docs/reference/syscall-coverage.md`: rows #109–#111, footnote ⁸, and the band's known divergences.

## [1.12.0] - 2026-11-12

### Changed

- **Toolchain `6.6.20` → `6.7.9`.** `lib/` was re-vendored to match (`cyrius lib sync --full`):
  66 of the 106 top-level files changed, plus `lib/unicode/normalize.cyr`. The bundle adds no
  files and removes none. All 113 `.cyr` files are byte-identical to the 6.7.9 bundle, and
  `cyrius.lock` was regenerated to their new hashes. No mirshi source change was needed.
- **The agnos ABI mirshi translates is unchanged by the bump.** `lib/syscalls_x86_64_agnos.cyr`,
  the stdlib that agnos programs built with 6.7.9 run on, issues no new agnos syscall numbers.
  `SPAWN_ARGV_MAX` / `SPAWN_ENV_MAX` now only report the kernel's limits; the buffers are sized
  from consts (`_SPAWN_ARGV_MAX` / `_SPAWN_ENV_MAX`, 1024). The new agnos peers `sys_ppoll`,
  `sys_ioctl` and `sys_fstatat` return -38 in-process and never trap. So `spawn_path#43`
  (argv and env blobs) and the rest of the coverage matrix need no new arms.
- **Checked against cyrius's `ecosystem-migration.md` for 6.7.0–6.7.9.** None of its items changes
  a mirshi result. Two come near:
  - 6.7.9 adds `SYS_PPOLL = 271` to the x86_64 Linux stdlib. mirshi already defines the same
    constant (`src/dispatch.cyr:293`), and a duplicate with an equal value compiles silently, like
    mirshi's other local syscall numbers.
  - The exec-family child no longer inherits ignored SIGPIPE/SIGXFSZ or the blocked signal mask.
    This doesn't reach mirshi, which forks and execs raw (`sys_fork` + `sys_execve` /
    `sys_execveat`) and never uses `run` / `spawn` / `exec_*`.

### Tests

- Re-verified at the new pin: `cyrius build` (warning-free); `cyrius test` (329/0 in
  `tests/mirshi.tcyr`, 2/0 in `src/test.cyr`); all 27 `scripts/it/*` CI gates, with no skips;
  `docker/smoke.sh`, including the 4-container fan-out.

## [1.11.4] - 2026-11-12

### Changed

- **Toolchain `6.6.2` → `6.6.20`.** The committed `lib/` snapshot was re-vendored to match
  (`cyrius lib sync --full`), so the pin is real, not shadowed by a stale vendored stdlib. 90 of
  the 98 vendored files changed. 6.6.20 adds eight more (`alloc_cx`, `async_macos`, `async_win`,
  `boxed`, `hashseed`, `poison`, `thread_macos`, `tls_hostid`) and the `lib/unicode/` directory
  (seven files). All 113 `.cyr` files are now byte-identical to the 6.6.20 bundle. Under 6.6.20,
  `cyrius deps` also writes `cyrius.lock`, which records a sha256 for each vendored file.
- **`sys_memfd_create` is now the stdlib's** (`src/intercept.cyr`). cyrius 6.6.5 added the same
  wrapper, and `SYS_MEMFD_CREATE = 319`, to `lib/syscalls_linux_common.cyr`. mirshi's own copy
  then became a duplicate definition, and the build warned about it ("last definition wins"). On
  Linux the two bodies are identical (`syscall(SYS_MEMFD_CREATE, name, flags)`), so the local copy
  is removed. `spawn#3`'s memfd staging is unchanged, and the build is warning-free again.
- `docs/development/roadmap.md`: the "Moving the cyrius pin to 6.6.6" item is retired, because this
  bump goes past it. `docs/development/state.md`: the pin and the test count are current again.

### Tests

- Re-verified at the new pin: `cyrius build`; `cyrius test` (329/0 in `tests/mirshi.tcyr`, 2/0 in
  `src/test.cyr`); all 27 `scripts/it/*` CI gates; `docker/smoke.sh`. No source or test change
  beyond the one above.

## [1.11.3] - 2026-09-30

### Fixed

- **`uptime_us#95` fell through to ENOSYS** (`src/dispatch.cyr`). agnos 1.57.x added #95 — a
  microsecond monotonic clock, the only one that works with interrupts disabled — and the cyrius
  stdlib's `clock_now_ns` / `bench` prefer it, latching to the millisecond `uptime_ms#40` only on
  -1. mirshi had no arm, so every agnos program under it lost µs timing and printed one stray
  `mirshi: ENOSYS agnos#95 -> -1` line on stderr per latch. #95 is now supervisor-EMULATE on the
  #40 shape: `CLOCK_MONOTONIC` → `sec*1000000 + nsec/1000` (`us_from_timespec`), the SAME epoch
  as #40 so a program that falls back never sees the clock jump, and never -1 (the host clock
  always works). ⚠ Linux #95 is `umask`; the `orig_rax = -1` skip keeps it from running in the
  child. Decode tables name it (`uptime_us`, arity 0).
- **`sysinfo#35` wrote the 40-byte base for ANY length** (`src/dispatch.cyr`). The kernel tiers its
  write by caller length — 40, then 104 (+ per-core user/kernel ticks at +40, agnos 1.56.59), 200
  (+ per-BLK-tag sectors at +104, 1.56.59), 208 (+ `sched_kicks` at +200, 1.57.9) — so a caller
  asking for 104 or more got rc 0 over an untouched tail. `_do_sysinfo` now computes the kernel's
  tier (`sysinfo_len`) and writes exactly that many bytes: the per-core band from host
  `/proc/stat` (slot k = the k-th CPU in mirshi's affinity mask, the CPUs `cpus` counts; USER_HZ
  100 is agnos's tick; USER = user+nice, KERNEL = system+idle+iowait+irq+softirq, because the
  kernel's field is "system + halted" — `procstat_cpu_ticks`), the BLK-tag band and `sched_kicks`
  zero (mirshi has no agnos block devices or scheduler). A 40-byte caller is byte-identical to
  1.11.2. The info scratch grew 256 → 384 B for the 208-byte struct; the `/proc/stat` image is a
  lazy-once 64 KiB buffer (no per-call allocation).

### Tests

- `tests/mirshi.tcyr` 299 → 329: `xlat-us`, `sysinfo-tiers` (every boundary), `procstat-cpu-ticks`
  (a synthetic `/proc/stat`, multi-digit ids, absent and short lines), and #95 in the decode and
  frozen-coverage tables.
- `scripts/it/info.sh` (the CI "Info" step) now drives the real ptrace path: each tier into a 0xAA
  sentinel buffer (exactly 40/104/200/208 bytes written, nothing past; a between-tier length takes
  the lower tier; >208 still 208), host ticks in slot 0 and zeros past `cpus`, #95 positive,
  monotonic and on #40's epoch, and no `ENOSYS agnos#95` on stderr. It fails against 1.11.2 (rc 20),
  against a build without the #95 arm (rc 30 + the ENOSYS line) and without the band (rc 21).
- `docs/reference/syscall-coverage.md`: the #35 row gains the tiers, and #95 is a row.

## [1.11.2] - 2026-09-14

### Fixed

- **`ao_to_o` dropped `AO_NOFOLLOW` (0x1000) and `AO_EXCL` (0x2000)** — the two security
  bits the agnos kernel added at 1.56.53 / 1.56.56 (ABI §3.3). Under mirshi an agnos
  `open(path, AO_RDWR|AO_NOFOLLOW)` FOLLOWED a symlink at `path` and an
  `AO_CREAT|AO_EXCL` open clobbered an existing file — the opposite of what the same
  binary does on the kernel, and exactly the check-then-write TOCTOU those bits close.
  Surfaced by cyrius 6.6.4, whose `lib/io.cyr` `file_open` now bridges `O_NOFOLLOW` /
  `O_EXCL` to them (patra's WAL open carries `O_NOFOLLOW` on every target). Both map to
  legal `openat2` `how.flags` bits, so the confined path's whitelist stays exact; pinned
  by four new `fs-ao-to-o` rows (including "an unknown AO_* bit is NOT passed through").

## [1.11.1] - 2026-09-11

### Changed

- **Toolchain `6.4.32` → `6.6.2`.** No source change; the value form needed none.
  Build, tests and every bench/fuzz/distlib target re-verified at the new pin.


## [1.11.0] — 2026-07-08

### Added
- **`kbscan#42` — full-screen keyboard input for agnos TUIs** (`src/dispatch.cyr`).
  The real agnos kernel's `kbscan#42` is a non-blocking drain of the raw Set-1
  scancode ring (make + break, `0xE0` extended prefixes) — the per-key channel a
  full-screen editor (cyim ≥ 1.8.0) polls instead of the line-cooked `read#5`. A
  headless mirshi has no keyboard, so it SYNTHESIZES that scancode stream from its
  own stdin: on the first `kbscan`, arm the controlling terminal raw + non-blocking
  (lazily — a pure line program like agnsh, which never calls `kbscan`, keeps
  cooked `read#5`; restored at exit), read whatever bytes are available, and
  reverse-map each to the Set-1 sequence a real keyboard emits — make+break,
  wrapped in Shift make/break for shifted glyphs, `0xE0`-prefixed for the arrows
  (`ESC[A/B/C/D`). This is the exact inverse of the consumer's scancode→byte
  decode, so the round-trip is the identity (the typed byte reaches the editor).
  On a non-tty stdin (`printf keys | mirshi ./cyim`) `TCGETS` fails; mirshi just
  sets `O_NONBLOCK` and maps the piped bytes, so automated tests need no terminal.
  Scancodes are written straight into the child buffer via `pvm_write`; the count
  is the return (0 = no keys). Proven end-to-end: cyim full-screen under mirshi —
  `i`/insert/`ESC`/`:wq` inserts text (incl. Shift-uppercase) and saves; `read#5`
  line programs (cyim `--line`) unaffected.
- **`readlink#70` — EXECUTE-in-child** (`src/dispatch.cyr` → Linux `readlink(89)`, or
  `readlinkat(267)` under `--root`). The symlink-INTROSPECTION peer of `symlink#63`: agnos
  `readlink(path, pathlen, buf, buflen)` stages the path (NUL-terminated, red zone), drops the
  pathlen, and points the Linux call at the child's `buf` — the kernel writes the target text
  straight into child memory, so there is NO exit repack (the exit stop's `linux_ret_to_agnos`
  maps the byte count / `-errno` → `-1`, incl. EINVAL "not a symlink" → agnos's `-1`-on-any-error).
  readlink is inherently no-follow on the final component, matching agnos #70. Under `--root`,
  `_cf_readlink` sanitizes the path to a root-relative form and anchors `readlinkat` at `ROOTFD`
  (same shape as `_cf_stat` → `newfstatat`), so no path string reaches the kernel unconfined. The
  child seccomp allowlist gained **89** (readlink) + **267** (readlinkat) — new Linux syscalls
  mirshi now emits. Decode tables (`agnos_nr_name`/`agnos_argc`/`agnos_ptrmask` for #70) + the
  agnos→Linux map (`agnos_to_linux_nr` 70→89) updated. Behavioral smoke `docker/tools/rltest.cyr`
  (create `./rl_link` via #63, read its target back via #70, byte-check `hello/world.txt`; the
  confined `--root` variant proven against a pre-seeded rootfs link — reads the link text without
  escaping). Freeze suite green (295/0).

## [1.10.2] — 2026-07-07

Completes the exec-band re-sync (execwait#37 in 1.10.0, spawn_path#43 in 1.10.1).

### Added
- **`exec_redirect#62` — EMULATE at the loop level** (`_do_exec_redirect` + `_spawn_from_path`,
  `src/intercept.cyr`). agnos's one-shot fd redirect: the next from-path exec (execwait#37 / spawn_path#43)
  routes the child's `src_fd` (e.g. stdout=1) to the CALLER's `dst_fd` — agnsh's `>` and `|`. agnos copies a
  shared-VFS-table entry; mirshi can't (the grandchild forks from the supervisor, not agnsh), so it **steals
  the caller's `dst_fd` via `pidfd_getfd`** (works for files AND pipes, unlike `/proc`) before the fork and
  `dup3`'s it onto `src_fd` in the grandchild. No restore needed — mirshi's child is a separate process, so
  agnsh's own fds stay untouched. Smoke `docker/tools/rdtest.cyr` (arm stdout→file, execwait `./hello` →
  hello's line lands in the file; rdtest's own stdout stays on the terminal).
- **`symlink#63` — EXECUTE-in-child** (`src/dispatch.cyr` → Linux `symlink(88)`). Two paths staged; the
  target is a **literal string**, the linkpath a real path (same `(path,len,path,len)` shape as `link#32`).
  The child seccomp allowlist gained syscall **88** — a new Linux syscall mirshi now emits; the behavioral
  smoke caught the SIGSYS. Smoke `docker/tools/sltest.cyr` (`./slink → hello`, verified on disk). Under
  `--root` it's deferred (a raw symlink target isn't a confinable path; non-root — the default — works).

The exec-band re-sync to agnos's grown ABI is now **complete**: `execwait#37` + `spawn_path#43` +
`exec_redirect#62` + `symlink#63`. Freeze suite green (295/0).

## [1.10.1] — 2026-07-07

Continues the exec-band re-sync opened in 1.10.0, on the latest toolchain.

### Added
- **`spawn_path#43` — EMULATE at the loop level** (`_do_spawn_path`, `src/intercept.cyr`). agnos's
  NON-blocking from-disk spawn — the cyrius stdlib `exec_*` path (`_agnos_spawn_path` + `sys_waitpid`,
  distinct from agnsh's `execwait#37`). The from-path exec was refactored into a shared `_spawn_from_path`
  core (read cmdline → tokenize argv → fork a traced grandchild that execve's the path → register):
  `execwait#37` = core + **park** (blocking, returns exit code); `spawn_path#43` = core + **inject the
  coined pid** (async, the caller reaps via `waitpid#4`). Behavioral smoke `docker/tools/sptest.cyr`
  (spawn `./hello` async + waitpid → exit 0). Freeze suite green (295/0); execwait#37 regression-verified
  after the refactor.

### Changed
- **Toolchain pin → cyrius 6.4.19** (from 6.3.27). The committed `lib/` snapshot was re-vendored to match
  (`cyrius lib sync --full` → 98 files) so the pin is real, not shadowed by a stale vendored stdlib. Build
  + full freeze suite (295/0) + the `execwait#37` behavioral smoke all green on 6.4.19.

## [1.10.0] — 2026-07-07

Ships two things together — the argv-forwarding fix that was staged but never released (1.9.0 is the last
tag), and the first **exec-band re-sync** to agnos's grown userland ABI.

**exec band — `execwait#37` (agnsh's `run`).** agnos grew a ring-3 blocking-exec primitive past mirshi's
frozen 0–61 surface: `execwait#37` loads a static ELF from a **path** and runs it **to completion**,
returning its exit code — the syscall agnsh binds for `run /bin/x`. It sat in mirshi's `#36–39` gap and
returned ENOSYS, so agnsh couldn't launch programs in a container. This closes it, re-syncing mirshi to
the current agnos userland ABI.

### Added
- **`execwait#37` — EMULATE at the loop level** (`_do_execwait`, `src/intercept.cyr`). The fusion of the
  existing `spawn#3` fork machinery and `waitpid#4` parking: fork a traced grandchild that execve's the
  path token via `_child_exec` (the same path the root child takes — no memfd, since execwait's ELF is a
  real file), register it (caller = parent), then **park the caller** on the coined agnos pid until it
  exits; `_wake_waiters` injects the child's exit code as execwait's return. The cmdline `"PATH args.."`
  is staged NUL-split on the supervisor heap (inherited across the fork) and space-tokenized into the
  argv vector, argv[0]=path. Storm-bounded by `MAX_CHILDREN`; cmdline capped at 127 (matches agnos).
  Dispatched at the demux loop (`enr == 37`) alongside `spawn#3`/`waitpid#4`/`pause#14`/`kill#16`.
- **Behavioral smoke** `docker/tools/ewtest.cyr`: raw `syscall(37,"./hello",…)` runs the agnos `hello`
  ELF to completion under mirshi and confirms control returns with exit code 0. Verified end-to-end
  (`mirshi ./ewtest` → hello's output prints between ewtest's markers).
- Freeze contract + `docs/reference/syscall-coverage.md` updated: `#37` row moved from the undefined
  `#36–39` gap to **execwait / EMULATE**; the loop-level freeze assertion re-messaged. Full suite green
  (295 passed, 0 failed).

_Next in the exec-band re-sync: `spawn_path#43` (the stdlib `exec_*` path — `_agnos_spawn_path` +
`waitpid`), `exec_redirect#62` (agnsh `>` / pipes), `symlink#63`._

---

**argv forwarding — the root child gets its command line.** Before this, mirshi ran the target agnos ELF
with a hard-coded `argv = [path, NULL]` — **every argument past the ELF path was silently dropped**. Any
arg-taking tool (kii `<image>`, descent `serve <port>`, kriya subcommands, dig, cmdrs…) saw no arguments
and fell back to its usage/error path; iam was the only tool unaffected (it takes none). Surfaced by the
agnosticos **mirshi-fanout** vehicle running the ecosystem's real userland tools.

### Fixed
- **Root-child argv is now forwarded.** `main()` collects the trailing command line (`argv(i)…argv(n-1)`,
  where `i` is the target after mirshi's own flags) into a NULL-terminated vector built on the supervisor
  heap **pre-fork** (inherited across the fork like the net allow-list), and `intercept_run` →
  `_child_exec` hands it straight to `sys_execve` — replacing the hard-coded `[path, NULL]`. Verified end
  to end: `kii <image.png>` renders an 8 KB ANSI halfblock frame under mirshi (positional path forwarded);
  `kii --version` / `--width <n>` (flags forwarded). Backward-compatible — an arg-free tool (iam) still
  gets `[path, NULL]`.

### Unchanged (by design)
- **spawn#3 grandchildren stay `argv = [NULL]`** — agnos `spawn#3` passes no argv/envp; `_child_exec_memfd`
  is untouched. Only the root child (`_child_exec`) takes a command line.
- **envp stays `[NULL]`** — agnos userland reads no environment yet; revisit per a real consumer.

### Tests
- 295/0 unit assertions unchanged; the two exec-path integration gates (`scripts/it/m1_run.sh`,
  `scripts/it/m2_fs.sh`) stay green (their tools hardcode paths — arg-free — so they exercise the
  `[path, NULL]` case and confirm no regression).

## [1.9.0] — 2026-07-01

**tty sizing — direction 1 is feature-complete.** agnos `winsize#60` now runs: an agnos TUI sizes to the
real console under mirshi. This is the **entire direction-1 graphics surface** (there is no `fbinfo`/`blit`
in the agnos ABI), and its landing means **every defined, non-kernel-only agnos syscall is now handled** —
the only ENOSYS rows left are the agnos-kernel-only ops + the undefined ABI gaps
([ADR 0017](docs/adr/0017-winsize-emulated-tiocgwinsz.md)).

### Added
- **`winsize#60`** EMULATE: a pure supervisor return (no child buffer, like `uptime_ms#40`) — mirshi reads
  the controlling terminal's size via `TIOCGWINSZ` on its own stdio (the child inherits it) and returns
  `(cols<<16)|rows` (cols high, rows low — matching the kernel's `fb_winsize` packing and darshana's
  `tty_winsize` unpack). No tty → an 80×24 virtual default; **always returns a usable size** (faithful to
  real agnos, whose framebuffer is always up).
- **New gate**: `scripts/it/winsize.sh` — the no-tty default (→ 80×24) and a pty sized to 120×40
  (→ `TIOCGWINSZ` reports 120×40, proving the real read, not just the fallback; SKIPs without python3).
  CI-wired.

### Security
- **No child-seccomp delta** — the `ioctl(TIOCGWINSZ)` runs supervisor-side (the child never runs it);
  `winsize` carries no child buffer/pointer (no TOCTOU surface) and no path (`--root`-orthogonal).
  Adversarially reviewed clean — offsets/constants/packing verified against system headers **and the real
  darshana consumer**.

### Changed
- **Frozen matrix**: row #60 moves ENOSYS → **EMULATE ⁷** (tty sizing). `agnos_to_linux_nr(60)` stays −1
  (EMULATE, dispatcher-intercepted). With this, **direction 1 is feature-complete** — the matrix's only
  remaining ENOSYS rows are the agnos-kernel-only ops (`mount#11`/`umount#24`/`reboot#13`/
  `write_boot_checkpoint#26`) and the undefined gaps (#36–39, #42–44).
- **Toolchain pin → `6.3.27`** (`cyrius.cyml`) — synced to the current wrapper at the release boundary.

## [1.8.0] — 2026-07-01

**Info getters + advisory locks — the ENOSYS long-tail.** agnos `getuid#15` / `uname#34` / `sysinfo#35` /
`flock#59` now run: a general userland can read its identity + system stats and take advisory file locks.
The three info getters are **supervisor-emulated** (synthesized agnos-native structs — mirshi never leaks
host identity in the wrong shape); `flock` is **execute-in-child** (the host kernel's inode-keyed advisory
lock is exactly the agnos semantics) ([ADR 0016](docs/adr/0016-info-getters-emulated-flock-executed.md)).

### Added
- **`getuid#15`** (also `geteuid`, same #15) EMULATE → **0** — the agnos environment is always root.
- **`uname#34`** EMULATE: the agnos-NATIVE 64-byte identity struct (4×16 NUL-padded at 0/16/32/48 =
  `sysname="AGNOS"` / `nodename="agnos"` / `release="mirshi"` / `machine="x86_64"`), **not** Linux
  `utsname`. `len<64` → −1 (no partial fill).
- **`sysinfo#35`** EMULATE: the agnos-NATIVE 40-byte struct (5×u64 at 0/8/16/24/32 = `uptime_secs` /
  `totalram` / `freeram` / `procs` / `cpus`) from **live host values** — host Linux `sysinfo#99` for
  uptime + RAM (×`mem_unit`→bytes), `_child_count` for procs, `sched_getaffinity` popcount for cpus.
  `len<40` → −1.
- **`flock#59`** EXECUTE-in-child → Linux `flock(73)` (op codes bit-identical: `SH`/`EX`/`UN`/`NB`) — a
  real inode-keyed advisory lock on the child's fd.
- **New gates**: `scripts/it/flock.sh` (getuid/geteuid=0 + two-OFD `LOCK_EX` contention/release),
  `scripts/it/info.sh` (uname 4-field layout + sysinfo live-value ranges + both `len`-guards). CI-wired.

### Security
- **Sole child-seccomp delta: `flock(73)`** — the three info getters read supervisor-side, so they add
  **zero** child syscalls. `getuid`→0 never leaks the host uid; `uname`/`sysinfo` synthesize agnos-native
  structs, never the host `utsname`/`sysinfo` shape. Each band adversarially reviewed (getuid/flock:
  clean, incl. `flock` on an emulated id → EBADF→−1; sysinfo: clean, struct offsets probe-verified).

### Changed
- **Frozen matrix**: rows #15/#34/#35 move ENOSYS → **EMULATE ⁶**, #59 ENOSYS → **EXECUTE ⁶** (`flock`).
  The freeze test's `agnos_to_linux_nr` values: #15/#34/#35 stay −1 (dispatcher-intercepted); #59 gains
  `→73` (a real execute-in-child peer).
- **Value assumptions** (ADR 0016, revisit per a real consumer): `uname.release="mirshi"` (vs the kernel's
  `_AGNOS_VERSION`), `sysinfo.procs` = live count (vs the kernel's high-water).
- **Toolchain pin → `6.3.26`** (`cyrius.cyml`) — synced to the current wrapper at the release boundary.

## [1.7.0] — 2026-07-01

**I/O multiplexing — the event loop.** agnos `epoll#19–21` / `timerfd#22–23` / `pipe#25` now run: a server
multiplexes a `timerfd`, a `signalfd`, and a socket on one `epoll` set and wakes on whichever fires. epoll
and timerfd are **supervisor-emulated** (a server epolls sockets + signalfds, which aren't real child fds, so
a real in-child epoll couldn't see them); pipe is **execute-in-child** (a real Linux pipe, the only
agnos-reachable use being intra-process). ([ADR 0015](docs/adr/0015-io-mux-emulated-epoll-timerfd-executed-pipe.md)).

### Added
- **`pipe#25`** (execute-in-child): rewritten to Linux `pipe2(O_CLOEXEC)` run in the child; the exit stop
  widens the two i32 host fds into the agnos `{u64 read; u64 write}` (16 B). The read/write ends are real
  child fds, so `read#5`/`write#1`/`close#6` on them ride the existing execute-in-child path.
- **`timerfd#22`/`#23`** (`src/dispatch.cyr`): a supervisor-side **`CLOCK_MONOTONIC` deadline** (per-child
  8-slot table, no real Linux timerfd). `settime` arms it (seconds; capped at `TIMERFD_SEC_CAP`); `read#5`
  delivers the u64 expiration count (deliver-then-consume, re-arm/disarm) once the deadline passes, else −1.
- **`epoll#19`/`#20`/`#21`**: a per-child epoll instance (4 instances × an 8-watch list of raw agnos ids).
  `epoll_ctl` op 1=ADD (dedup, first-empty, negative-reject, 8-cap) / op 2=CLEAR (whole list). `epoll_wait`
  is a **heterogeneous bounded-yield readiness engine** — `ppoll` the supervisor-held socket host fds +
  mask-test signalfds + clock-test timerfds, merge, write packed 12 B `{u32 EPOLLIN; u64 raw-id}` events.
  Never parks (a readiness event has no `wait4` wake source).
- **Tag ladder + pure helpers** (`src/children.cyr`): `TIMERFD_BASE`/`EPOLL_BASE`/`PIPE_BASE` (bit-30-clear,
  descending below `SIGFD_BASE`) + `MIN_EMU_BASE`; the pure, unit-pinned `_emu_classify` (tier an id by tag)
  and `_timer_ticks`; a `read#5`/`close#6` `>= MIN_EMU_BASE` front gate that sub-routes to each band. The
  per-child record grew to hold `C_EPOLL_TBL` / `C_TIMERFD_TBL` (+ a reserved `C_PIPE_TBL`).
- **New gates**: `scripts/it/pipe.sh`, `timerfd.sh`, `epoll.sh`, `epoll_wait.sh` (the heterogeneous
  timerfd+signalfd wake — the roadmap gate — plus best-effort socket-watching). All CI-wired.

### Security
- **Sole child-seccomp delta: `pipe2` (293)** — epoll + timerfd add **zero** child syscalls (all
  supervisor-side). A bad `pipe#25` `fds_ptr` is **write-probed at the enter stop** so it fails clean with no
  fd leaked (the net band's fail-clean discipline). `timerfd_settime` rejects negative + caps huge seconds so
  `sec·1000` can't overflow into a wrong timer. Each band was adversarially reviewed (pipe: 1 fd-leak MINOR
  found + fixed; timerfd: 1 overflow MINOR found + fixed; epoll create/ctl + epoll_wait: clean).

### Changed
- **Frozen matrix**: rows #19–23 move ENOSYS → **EMULATE ⁵**, #25 ENOSYS → **EXECUTE ⁵** (`pipe2`). The
  freeze test's `agnos_to_linux_nr` values stay pinned (all intercepted before the mapper; `pipe#25` stays −1).
- **Socket-watching is best-effort** — a coordinated agnos-kernel + mirshi-shim fix for the guest/mirshi
  socket-slot divergence lands later (documented, wait-time `SLOT_FREE`-revalidated). ADR 0015.
- **Toolchain pin → `6.3.25`** (`cyrius.cyml`) — synced to the current wrapper at the release boundary.

## [1.6.0] — 2026-07-01

**Signals — the shell's other half.** agnos `pause#14` / `kill#16` / `sigprocmask#17` / `signalfd#18`
now run: a process sends a signal to itself or a direct child, masks signals, and reads deliveries via a
`signalfd` — the notification half of job control that pairs with v1.5.0's `spawn`/`waitpid`. The agnos
signal model is **signalfd-centric with no async `sa_handler`**, so the whole band is supervisor-emulated
over the v1.5.0 record table — no real host signals, no real host fds
([ADR 0014](docs/adr/0014-signal-band-supervisor-emulated-masks-signalfd.md)).

### Added
- **Pending / blocked masks** (`src/children.cyr`): each child record carries a **pending** mask
  (`C_PENDING_SIG`, the field reserved in v1.5.0) and a **blocked** mask (`C_SIG_BLOCKED`), both in the
  agnos `1<<sig` convention (bit N = signal N — **not** libc's `1<<(sig-1)`). Pure, unit-pinned helpers
  `_sig_valid` (1..63) / `_sig_bit` / `_sig_deliverable` (`pending & ~blocked`) / `_sig_lowest` /
  `_sig_clear` (`~x` via the `0-x-1` identity — Cyrius has no unary `~`).
- **`kill#16`** (`_do_kill`, loop-level): OR `1<<sig` into the **target's** pending mask;
  **self-or-direct-child** scope only, pid 0 protected, `sig ∈ 1..63`. Killing an exited-but-unreaped
  child is a harmless no-op.
- **`pause#14`** (`_do_pause`, loop-level): a **bounded yield** — returns 0 immediately if a deliverable
  signal is pending, else idles one supervisor quantum (1 ms) then returns 0. Never blocks forever.
- **`sigprocmask#17`** (`_do_sigprocmask`): `SIG_BLOCK` / `SIG_UNBLOCK` / `SIG_SETMASK` over the caller's
  blocked mask, with the previous mask written to `oldset` (reads `set` first, so `oldset == set` aliasing
  is safe).
- **`signalfd#18`** (`_do_signalfd`) + **`read#5` delivery** (`_sigfd_read`): `signalfd` returns an
  opaque `SIGFD_BASE + slot` fd indexing a per-child 8-slot signalfd table (`{watched_mask, flags}`); a
  `read` on it delivers the lowest `pending & watched & ~blocked` signal as an **8-byte number** (returns
  8), else agnos −1 (non-blocking). `read#5` gains a one-compare `fd >= SIGFD_BASE` branch.
- **New gate**: `scripts/it/signals.sh` — kill scope (self/child 0; pid0/badsig/unknown/cross-tree −1),
  pause bounded yield, sigprocmask oldset round-trip, and the full `kill → signalfd read` delivery chain
  incl. the signal-loss regression. CI-wired after `net_icmp` / the v1.5.0 gates.

### Security
- **`SIGFD_BASE = 0x20000000`, bit 30 clear** — the agnos userland tags its own **socket** fds with
  `AGNOS_SOCK_TAG = 0x40000000` (bit 30) and routes bit-30 fds to the net band **before** the syscall; a
  signalfd id with bit 30 set would be swallowed as a socket and never reach `read#5`. Bit 29 avoids the
  collision (found + fixed during bring-up).
- **Bounded-yield `pause` — anti-wedge**: `_agnos_sock_recv_block` (the TLS/HTTP blocking read) polls a
  non-blocking `sock_recv` and yields via `pause`; a block-forever `pause` would wedge every such read.
  The 1 ms bounded yield protects it and — never parking `CS_BLOCKED` — leaves the v1.5.0 deadlock guard
  untouched.
- **Deliver-then-consume** (`_sigfd_read`): the pending bit is cleared **after** a successful delivery
  write, so a failed child-buffer write never loses the signal (adversarial-review finding + regression
  test). The signal band was reviewed for signal-loss, mask aliasing, and fd-tag collision — all fixed.

### Changed
- **Frozen matrix**: rows #14/#16/#17/#18 move ENOSYS → **EMULATE ⁴** (signals). They are intercepted at
  the loop level / dispatcher **before** `agnos_to_linux_nr`, so the freeze test's values stay pinned
  (still −1, "no peer").
- **Toolchain pin → `6.3.23`** (`cyrius.cyml`) — synced to the current wrapper at the release boundary.

## [1.5.0] — 2026-07-01

**Multi-process — the agnsh crown jewel.** agnos `spawn#3` / `waitpid#4` / `getpid#2` now run: a
parent spawns children from in-memory ELF images and waits their exit codes, to arbitrary depth, all
under one supervisor. mirshi grows from a single-child tracer into a small process tree
([ADR 0013](docs/adr/0013-multiprocess-supervisor-fork-record-table.md)).

### Added
- **Multi-tracee supervisor** (`src/intercept.cyr`): `_trace_run` is now a `wait4(-1, __WALL)` demux —
  it services one ptrace stop per iteration keyed on a per-child record, resumes that child, and
  returns only when the root exits. Single-stop-per-iteration keeps dispatch non-reentrant, so the
  pure staging buffers stay shared; only the enter→exit carry + the net-slot table went per-child.
- **Per-child record table** (`src/children.cyr`): a fixed `MAX_CHILDREN=16` lazy-alloc-once table
  (pid mapping, state, exit code, wait target, `needs_attach`, the carry, the net table).
- **`spawn#3`** (`_do_spawn`): supervisor reads the caller's in-memory ELF (`process_vm_readv`,
  bounds-checked to `SPAWN_ELF_MAX=8 MB`), stages it into a `memfd`, `fork`s a traced grandchild that
  runs the same rlimits/rootfd/seccomp gauntlet then `execveat(memfd, AT_EMPTY_PATH)`, and injects a
  coined agnos pid. **Not** `PTRACE_O_TRACEFORK` (the child never forks); the fork stays
  supervisor-side, so the child seccomp bound grows by **only** `execveat`.
- **`waitpid#4`** (`_do_waitpid`): parks the caller *stopped* (not the supervisor) until the target
  exits, then injects its exit code; an already-exited target is claimed via a zombie fast-path;
  unknown/reaped → −1. The `WIFEXITED` handler wakes parked waiters and frees the slot.
- **`getpid#2`** EXECUTE→EMULATE: returns the caller's coined agnos pid (root=1) instead of host
  `getpid#39`, so each process sees *its* pid (matching what spawn returns).
- **New gates**: `scripts/it/spawn.sh`, `waitpid.sh`, `getpid.sh`, `spawn_storm.sh` (fork-storm cap +
  no-leak + 3-level grandchild depth). All CI-wired.

### Security
- **Process-storm bound**: flipping `spawn#3` to EMULATE reopens the process-exhaustion vector
  ([ADR 0006](docs/adr/0006-host-resource-bounds-child-rlimits.md) had closed it via the child bound +
  spawn=ENOSYS). Re-closed by the `MAX_CHILDREN` cap, checked before each fork (never `RLIMIT_NPROC` —
  per-uid + container-hostile). **Deadlock guard**: a self-wait / wait-cycle can't wedge the
  single-threaded supervisor — parked waiters are failed to −1 rather than blocking `wait4(-1)` forever.
  `spawn#3` + `waitpid#4` were adversarially reviewed (fd/memfd leaks, use-after-free of slots,
  lost-wakeups, privilege — all clean; the deadlock wedge was found and fixed here).

### Changed
- **Frozen matrix**: rows #2/#3/#4 move ENOSYS/EXECUTE → **EMULATE ³** (multi-process). The freeze
  test's `agnos_to_linux_nr` *values* stay pinned (these are intercepted at the loop level / dispatcher,
  before it); `getpid#2` drops its `→39` peer. The `alloc_clean` gate's EXECUTE representative moved
  from getpid#2 to the bufferless `time_unix#46`.
- **Pid model** ([ADR 0013](docs/adr/0013-multiprocess-supervisor-fork-record-table.md)): opaque
  monotonic agnos pids (root=1, never reused), a two-way guest↔host mapping — bidirectional-ready for
  the v2+ swallow. Known limits documented: head-of-line blocking (`sleep`/blocking I/O), 8-bit exit
  truncation, deadlock-break-to-−1.
- **Toolchain pin → `6.3.22`** (`cyrius.cyml`) — synced to the current wrapper at the release boundary.

## [1.4.0] — 2026-06-30

**Net band — ICMP (the arc's finale).** agnos `icmp_echo#55` (yo/ping) now round-trips through
mirshi via an **unprivileged** ping socket, completing the sovereign net band (#47–57, #61).
Supervisor-emulated ([ADR 0012](docs/adr/0012-net-band-supervisor-emulated-conn-table.md)).

### Added
- **`icmp_echo#55`** (`src/dispatch.cyr`, `_net_icmp`): a **pure** supervisor op (no child buffer)
  — egress-check → open an **unprivileged** socket (`SOCK_DGRAM`+`IPPROTO_ICMP`, **never**
  `SOCK_RAW`/`CAP_NET_RAW`) → send one echo request → **bounded `ppoll(POLLIN)`** (~3s) for the
  reply, returning the monotonic-clock RTT in ms (≥0; a sub-ms reply reads 0). Fail-closed to −1 on
  any error (socket denied by `net.ipv4.ping_group_range`, send failure, timeout). New helper
  `_mono_ms` (monotonic ms, reuses the timer scratch). dst_ip is the agnos kernel-ip4 form.
- **New gate**: `scripts/it/net_icmp.sh` — an agnos client pings 127.0.0.1 under mirshi (RTT ≥ 0)
  and proves per-destination egress; **SKIPs gracefully** where the kernel forbids unprivileged
  ICMP (`ping_group_range` / sandbox). CI-wired. (Live-verified: `icmp_echo(1.1.1.1)` = 6 ms vs the
  host's own `ping` = 6.48 ms.)

### Security
- `icmp_echo#55` is **egress-checked** (`--net-allow`, default-deny) before the socket, and uses
  **only** the unprivileged datagram-ICMP path — a privilege a sandbox-class deputy must not hold
  or grant. The handler was adversarially reviewed (no fd leak on any exit path, fail-closed).

### Changed
- **Frozen syscall-coverage contract**: `icmp_echo#55` moves ENOSYS → **EMULATE ²**
  (`docs/reference/syscall-coverage.md`) — the **net band is now complete**, no net-band number
  (#47–57, #61) remains ENOSYS.
- **Toolchain pin** stays `6.3.16` (`cyrius.cyml`) — the wrapper is unchanged at this release
  boundary, so no drift to reconcile.

## [1.3.0] — 2026-06-30

**Net band — UDP + net_config.** agnos UDP tools (dig/DNS-class) can now send + receive datagrams
through mirshi, and `net_config#61` exposes the real container-netns config — so a ring-3 resolver
can target the on-subnet DNS. Supervisor-emulated over the same slot table ([ADR 0012](docs/adr/0012-net-band-supervisor-emulated-conn-table.md)).

### Added
- **UDP** (`src/dispatch.cyr`): `udp_bind#51` (a bound non-blocking DGRAM socket, `SLOT_UDP`, the
  bound port stashed so `udp_send` can find it), `udp_send#52` (**per-datagram egress check** →
  `sendto` from the socket bound to the packed source port), `udp_recv#53` (`recvfrom` + the
  **sender `addr_out` repack** `{ip@0, port@8}`, no EOF inversion — UDP has none), `udp_unbind#54`.
  Ingress loopback-default like TCP listen (`--net-listen-any` binds all interfaces).
- **`net_config#61`** (`src/dispatch.cyr`): a supervisor EMULATE getter that reads the **real
  container-netns config** — field 2 (gateway) from `/proc/net/route`, field 3 (DNS) from
  `/etc/resolv.conf`, field 0 (host IP) via a `getsockname` trick; field 1 (netmask) is 0-unset;
  a bad field → −1; any missing file / parse failure → 0 (unset). `--net`-gated. Minor infoleak
  (the child sees the container's gateway/DNS), accepted.
- **Pure parsers** (`src/translate.cyr`, +7 unit assertions): `net_parse_dotquad` (dotted-quad →
  kernel-ip4) and `net_parse_hex32` (the `/proc/net/route` little-endian gateway hex).
- **New gates**: `scripts/it/net_udp.sh` (an agnos UDP round-trip against a python echo server,
  verifying the payload **and** the `addr_out` `{ip,port}` + per-datagram egress denial) and
  `scripts/it/net_config.sh` (mirshi's gateway/DNS compared against the environment's own files).
  Both CI-wired.

### Security
- UDP `udp_send#52` is **egress-checked per datagram** (`--net-allow`, default-deny) — the dst can
  change every call, so each is re-checked (SSRF-hardened, same policy as TCP connect). The UDP +
  net_config handlers were adversarially reviewed (no fd/slot leak, OOB, buffer over-read, or crash).

### Changed
- **Toolchain pin → `6.3.16`** (`cyrius.cyml`) — synced to the current wrapper at the release boundary.

## [1.2.0] — 2026-06-30

**Net band — TCP server.** agnos server tools can now accept inbound TCP connections through
mirshi: `sock_listen#56` / `sock_accept#57`, supervisor-emulated over the same conn_id slot
table as the client. Safe-by-default ingress posture ([ADR 0012](docs/adr/0012-net-band-supervisor-emulated-conn-table.md)).

### Added
- **Net band TCP server** (`src/dispatch.cyr`): `sock_listen#56` merges bind+listen (a supervisor
  non-blocking listening socket, `SO_REUSEADDR`); `sock_accept#57` `accept4`s the next connection
  into a fresh `SLOT_CONN` whose `parent` is the listener (so `sock_close#50` on a listener **reaps
  its accepted children** — the agnos 1.45.6 semantic). The slot table became a unified 8-slot
  `{fd, kind, parent}` space (conn / listen), so `close#50(id)` is unambiguous; send/recv now
  require a live `SLOT_CONN` (can't operate on a listener).
- **`--net-listen-any`** (`src/main.cyr`): `sock_listen` binds **all interfaces** (the faithful
  agnos behavior, network-exposed); the default binds **loopback only** — the safe ingress default
  (a sandboxed child's server is reachable only from localhost / the same container).
- **New gate** `scripts/it/net_server.sh`: an agnos server (listen/accept/recv/send/close-reap)
  accepts a real python client and replies, verified in **both** bind modes. CI-wired.

### Security
- **Ingress default-loopback** ([ADR 0012](docs/adr/0012-net-band-supervisor-emulated-conn-table.md)):
  a sandboxed child's listening socket is bound to loopback unless `--net-listen-any` is passed,
  so the new inbound surface is not network-exposed by default (mirrors the egress default-deny
  posture). The server + reap-children handlers were adversarially reviewed (no fd/slot leak,
  double-close, cross-close, or OOB; the reap invariant is pinned in a code comment).

## [1.1.0] — 2026-06-30

**Net band — TCP client (the first post-v1 expansion).** agnos net tools can now open TCP
connections through mirshi: a sandboxed agnos child reaches the network via a
**supervisor-emulated** socket layer, egress-confined by a default-deny policy. Architecture +
security fixed in [ADR 0012](docs/adr/0012-net-band-supervisor-emulated-conn-table.md). Scope:
TCP client (`sock_connect#47`/`send#48`/`recv#49`/`close#50`); TCP server, UDP, ICMP, and
`net_config#61` follow in v1.2.0–v1.4.0.

### Added
- **Net band TCP client** (`src/dispatch.cyr`) — **supervisor-EMULATE**: the supervisor owns the
  sockets via an 8-slot `conn_id(0..7) → host fd` table; the child only ever sees the opaque
  conn_id, never a real socket fd; the child seccomp allowlist is **unchanged** (socket syscalls
  run supervisor-side; the emulated `-1` skip-sentinel is already allowed). `connect#47` does
  `socket`+non-blocking-`connect`+bounded `ppoll`/`SO_ERROR`; `send#48` pvm-stages the child buffer
  → `sendto` (**`MSG_NOSIGNAL`** so a closed peer can't SIGPIPE the supervisor); `recv#49`
  `recvfrom MSG_DONTWAIT` → the **inverted-EOF** mapper → pvm-writes the child buffer; `close#50`
  frees the slot. Chosen over execute-in-child to avoid a rip-rewind loop change (ADR 0002's
  rejected pattern) and keep the fd + egress choke point supervisor-side.
- **`--net` / `--net-allow <cidrs>`** (`src/main.cyr`) — opt-in to the net band + the egress policy;
  the policy is **validated fail-closed before fork** (malformed → refuse to run). Pinned by `cli.sh`.
- **Pure, unit-pinned net translation** (`src/translate.cyr`, +~50 assertions): `net_htons`,
  `net_ip4_to_inaddr` (the kernel-ip4 → `sin_addr` byte-swap the agnos side expects), `build_sockaddr_in`,
  the **inverted `recv#49` EOF** mapper `net_recv_to_agnos` (`0`=Linux-EOF→agnos `-1`, `-EAGAIN`→agnos
  `0`=WOULD_BLOCK — a naïve reuse of the fs mapper spins agnos poll-loops forever), and the **egress
  policy** (`net_parse_allow`/`net_in_cidr`/`net_reserved_min_prefix`/`net_egress_ok`).
- **New gates**: `scripts/it/net_client.sh` (connect/close + egress enforcement, incl. connect-failure)
  and `scripts/it/net_io.sh` (an agnos HTTP-GET round-trip proving send/recv + the inverted-EOF
  end-to-end). Both CI-wired.

### Security
- **Default-deny egress** ([ADR 0012](docs/adr/0012-net-band-supervisor-emulated-conn-table.md)):
  `--net-allow` is required to reach any destination; **SSRF-hardened** — a broad `0.0.0.0/0` does
  **not** implicitly expose metadata/RFC1918/loopback (only a sufficiently-specific allow does),
  enforced in the supervisor on the decoded `dst_ip` before the socket, fail-closed to agnos `-1`.
  **Brute-force-verified**: an exhaustive all-2³² sweep of the `0.0.0.0/0` policy — every public IP
  allowed, every reserved IP denied, zero misclassifications. The socket/send/recv handlers were
  adversarially reviewed (no fd/slot leak, OOB, double-close, SIGPIPE-kill, or overflow).

### Changed
- **Toolchain pin → `6.3.15`** (`cyrius.cyml`) — synced to the current wrapper at the release boundary.

## [1.0.0] — 2026-06-30

**The clean cut: AGNOS userland in Docker, no QEMU (direction 1, headless CLI).** A
representative agnos CLI userland runs as native Linux processes under mirshi's syscall
translation in a plain `FROM scratch` Docker container — shared host kernel, no full-system
emulation — fan-out-ready and seccomp-bounded. The v1 definition is met and proven end-to-end.
The 0.6→0.9 quality arc (hardened · audited · confined · optimized · frozen) lands here as a
stable foundation; no translation-logic change in this cut. Registry publishing is a
documented post-v1 ops step (see the fan-out guide), not gated by the v1 definition. Net band
(#47–57), multi-process, graphics, and the Linux→AGNOS swallow remain post-v1.

### Added
- **`docker/tools/cp.cyr`** — a `cp` write-path demo tool: copies `/data/motd.txt` →
  `/data/out.txt` (`open AO_CREAT|AO_WRONLY` + `write`) then reads the copy back to stdout,
  exercising the M2 filesystem **write/create** path end-to-end in-container — the one part
  of the frozen fs surface the read-only tools (`catfile`/`ls`) didn't show.

### Changed
- **`docker/smoke.sh`** now asserts the full representative userland in-container: console
  out (`hello`), stdin echo (`echo`), fs read (`catfile`), dir listing (`ls`, getdents), and
  the fs **write** path (`cp`) — previously only `hello` + `catfile` were asserted (the others
  were built but unproven). Plus the existing no-QEMU proof + 4-container fan-out.
- **Toolchain pin → `6.3.14`** (`cyrius.cyml [package].cyrius`) — synced to the current
  `cycc`/`cyrius` wrapper (proven good: it builds the green smoke + 166-assertion suite),
  clearing the pin-drift warning for the v1 cut.

## [0.9.0] — 2026-06-30

Freeze + docs cleanup — no behavior change. Froze the v1 contracts (the per-number syscall-
coverage matrix + the CLI), promoted the mirshi/QEMU/iron boundary discipline to a cited ADR,
and consolidated the docs before the v1.0.0 cut. No `src/*.cyr` logic changed.

### Docs
- **Frozen translation-table contract** — [`docs/reference/syscall-coverage.md`](docs/reference/syscall-coverage.md):
  the canonical, exhaustive per-number (agnos 0–61) AGNOS→Linux matrix — disposition
  (EXECUTE / EMULATE / EXIT / ENOSYS), the Linux peer, the `--root` re-anchored peers, the
  arg/return notes, the runnable v1 surface, and the carried-forward gaps. Mirrors the code
  and is **pinned by tests** (`tests/mirshi.tcyr` `xlat-coverage`: every agnos# 0–61's
  disposition exhaustively asserted → 166 total). Adversarially audited row-by-row vs the code.
- **Frozen CLI contract** — [`docs/reference/cli.md`](docs/reference/cli.md): the synopsis,
  flags (`--selftest-trace` / `--no-seccomp` / `--root <dir>`), modes, streams, and the
  exit-code map (child code / `128+sig` / `2` usage / `125` wait / `126` bound / `127` execve).
  Pinned by `scripts/it/cli.sh` (usage on misuse + `EXECVE_FAILED`), wired into CI.
- New `docs/reference/` section (frozen contracts); indexed in `CLAUDE.md`.
- **Boundary discipline ADR** — [ADR 0011](docs/adr/0011-mirshi-qemu-iron-boundary-discipline.md):
  the load-bearing rule that mirshi *complements, never replaces* QEMU+KVM (real agnos kernel)
  + iron (hardware truth), with the per-surface bug-class ownership table — promoting the
  discipline from CLAUDE.md/roadmap prose to a cited decision (closes the "boundary-vs-QEMU"
  + "discipline doc" 0.9.0 items). Linked from the roadmap's discipline note.
- **Guides cross-linked** to the frozen contracts: `getting-started.md` gains a "Run an agnos
  binary" section pointing at `reference/cli.md` + `reference/syscall-coverage.md`. (Verified
  current — build/test commands, the ptrace recipe, and `--no-seccomp` are all accurate.)

## [0.8.0] — 2026-06-30

Optimizations — measure-first hot-path work. The per-syscall cost model is dominated by the
two `PTRACE_SYSCALL` stops (irreducible under ptrace); the byte-identical lever is trimming
the register I/O within those stops. Ships the exit-stop single-register I/O (~5–7 % off the
syscall-dense tax), the 0-alloc-per-syscall gate, and the honest cost-model reconciliation —
no transparent pass-through fast-path exists in direction 1, and the seccomp-notify hybrid
stays deferred-by-data, so **ptrace is the documented default** (superseding two aspirational
roadmap lines).

### Performance
- **Exit-stop single-register I/O** ([ADR 0010](docs/adr/0010-ptrace-exit-stop-single-register-io.md)):
  the `PTRACE_SYSCALL` exit stop now reads only `rax` via `PTRACE_PEEKUSER` (8 bytes) and
  writes it back via `PTRACE_POKEUSER` **only when the agnos return differs** from the raw
  kernel return — replacing the old `GETREGS` + unconditional `SETREGS` (two 216-byte
  register copies). The syscall-dense success path costs one 8-byte peek and no write-back at
  all (getpid/read/write/lseek/mmap/getrandom returns pass through unchanged; `stat` success
  stays 0 with its output already repacked into child memory). **Byte-identical** to 0.7.1
  (at a syscall-exit the supervisor only ever wrote `rax`); A/B vs HEAD measured ~5–7 % off
  the per-syscall tax on syscall-dense workloads (getpid −5.4…6.6 %, getrandom −6.9 %),
  negligible on buffer-heavy ones. The enter stop stays full-register (it rewrites
  `orig_rax` + 5–6 arg registers). See [docs/benchmarks.md](docs/benchmarks.md).

### Changed
- **Toolchain pin → `6.3.12`** (`cyrius.cyml [package].cyrius`, the source of truth) — synced
  to the current `cycc`/`cyrius` wrapper, clearing the pin-drift build warning.

### Tests
- **0-alloc-per-syscall gate** (`scripts/it/alloc_clean.sh`, the roadmap's named 0.8.0
  acceptance): asserts the supervisor's per-syscall hot path allocates **nothing** per
  translated call — mirshi's bump allocator never frees, so any per-call `alloc` is linear
  RSS growth under a storm. Storms the EXECUTE pass-through (getpid#2) and fs path-staging
  (stat#33) classes and asserts mirshi's RSS stays flat (delta 0 kB observed), complementing
  `supervisor_hardening.sh`'s emulate-path (uptime#40) heap-bound check. Teeth-verified (a
  materialized per-call `alloc(16)` grows RSS ~2.7 MB and trips the gate). Wired into CI.

## [0.7.1] — 2026-06-30

Supervisor rootfs confinement — the path-escape blocker fix (audit class-(c)), bites
1+2+3. `--root <dir>` confines the child's filesystem kernel-enforced + unprivileged;
the audit's class-(c) blocker tier is closed (confined under `--root` for the bare CLI,
namespace-bounded for the container vehicle).

### Security
- **`--root <dir>` rootfs confinement** ([ADR 0009](docs/adr/0009-rootfs-confinement-openat2-in-child.md)):
  with `--root`, mirshi confines the child's filesystem to `<dir>`, kernel-enforced,
  unprivileged, TOCTOU-safe.
  - **bite 1 (`open`)** — `open#7` → **`openat2` with `RESOLVE_IN_ROOT`** anchored at a
    per-child rootfd (opened `O_PATH|O_DIRECTORY`, `dup3`'d to a fixed fd, fail-closed if
    it won't open), so the kernel **clamps** absolute paths, `..` traversal, and symlink
    targets inside the root. Every fd-based op (`read`/`write`/`lseek`/`dup`/`close`/
    `getdents`) is transitively confined (its fd came from a confined open).
  - **bite 2 (path mutation/metadata)** — `mkdir`/`rmdir`/`unlink`/`rename`/`link`/`stat`
    → the `*at` family anchored at the rootfd, with the path **lexically sanitized**
    (`sanitize_rootrel`: strip leading `/`, reject any `..` component) since `*at` has no
    `RESOLVE_*`. So under `--root` no path string reaches the kernel unconfined.
  - **bite 3 (hardening)** — `RESOLVE_NO_MAGICLINKS` added to the `open` resolve, blocking
    proc magic-links (`/proc/*/root`, `/proc/*/fd/N`) that could jump out of a bare-CLI
    jail containing `/proc`. The Docker vehicle needs no `--root` — its mount namespace
    already confines every path to the container image.
  Without `--root`, transparent pass-through is unchanged (a loud warning prints in run
  mode); the container mount namespace remains the boundary for the v1 vehicle. New gate
  `scripts/it/confine.sh` (self-validating: proves the escape leaks without `--root`,
  then that `--root` clamps open + mutation escapes while in-root ops work); the pure
  `sanitize_rootrel` is unit-tested (16 assertions).

## [0.7.0] — 2026-06-30

Security CVE / 0-day sweep — audit + hardening (phased: the path-escape confinement is
0.7.1). seccomp **proven default-deny**; TOCTOU safe-by-design; the path-escape blocker
tier is bounded by the container mount namespace in the v1 vehicle pending 0.7.1.

### Added
- **Security audit** ([docs/audit/2026-06-30-audit.md](docs/audit/2026-06-30-audit.md)):
  a 32-finding adversarial sandbox-escape sweep across the four escape classes +
  supervisor integrity. **seccomp proven default-deny**; TOCTOU **safe by design**
  (single-threaded ptrace-stopped child); `mmap` synthesis confirmed hardened (no
  PROT_EXEC/MAP_FIXED/file-backed). The **blocker tier is entirely class-(c)
  path-escape** — mirshi has no in-supervisor path confinement, so a bare-CLI child
  reaches arbitrary host paths (confirmed by PoC). Bounded by the container mount
  namespace in the v1 (Docker) vehicle; the supervisor-side **rootfs confinement** fix
  is the next milestone (0.7.1).

### Security
- **Fail-closed bound** (`src/intercept.cyr`, `src/seccomp.cyr`): if the bounding
  seccomp filter cannot be installed in bounded mode, mirshi now **aborts the child**
  (exit 126) instead of running it unconfined; filter `alloc()`s are guarded (audit b1).
- **x32-ABI mask** (`src/seccomp.cyr`): the filter rejects any `nr >= 0x40000000`
  (`__X32_SYSCALL_BIT`, the emulate/ENOSYS skip sentinel excepted), closing the x32
  number-alias gap and completing the default-deny proof (audit b2).
- **Least-privilege create modes** (`src/translate.cyr`): `open#7` 0644 → **0600**,
  `mkdir#9` 0777 → **0700** — a sandboxed child's created files are not world-readable
  by default (audit d).

## [0.6.0] — 2026-06-30

Hardening: the supervisor against a misbehaving / hostile child. Supervisor stable +
host untouched across the fault-injection harness; host-resource bounds enforced;
signal handling and child-hang robustness closed.

### Added
- **Host-resource bounds** (`src/limits.cyr`): kernel-enforced rlimits set on the
  child before `execve` cap the two exhaustion vectors reachable through the
  translated surface — `RLIMIT_AS` = 1 GiB bounds an `mmap#27` storm, `RLIMIT_NOFILE`
  = 256 bounds an `open#7` / `dup#8` storm. A storm degrades to the agnos failure
  sentinel (`mmap#27` → 0, `open#7`/`dup#8` → -1), never a supervisor crash or host
  OOM. Set after `PTRACE_TRACEME`, before the seccomp filter (so `prlimit64` needs no
  allowlist entry and the child can't raise its own limits); always on, independent
  of `--no-seccomp`. The PID/process vector needs no rlimit — the seccomp allowlist
  has no `clone`/`fork` and `spawn#3` is `ENOSYS`, so a process storm is structurally
  impossible. [ADR 0006](docs/adr/0006-host-resource-bounds-child-rlimits.md).
- **Fault-injection harness wired into CI** (`scripts/it/fault_inject.sh`): the 0.6.0
  hardening gate now runs in CI (after the M2 step). Adds a memory-exhaustion
  (`mmap#27` storm) and an fd-exhaustion (`open#7` storm) case to the existing
  bad-pointer / SIGSEGV / unknown-syscall / syscall-storm / spawn cases; all assert
  the supervisor stays stable and the host is untouched.
- **Group-stop signal handling** (`src/intercept.cyr`): both trace loops now
  discriminate a ptrace **group-stop** (a stopping signal — `SIGSTOP`/`SIGTSTP`/
  `SIGTTIN`/`SIGTTOU`) via `PTRACE_GETSIGINFO` and **suppress** it (resume the child
  with no signal) instead of blindly re-injecting the stop — the ptrace-correct
  restart of a group-stopped tracee. Genuine signal-delivery stops are still
  forwarded. This is protocol-correctness + cross-kernel robustness, not a fix for an
  observed hang: on Linux the child runs whether the stop is suppressed or
  re-injected. New regression gate `scripts/it/groupstop.sh` (external `SIGSTOP` →
  child must run to completion, mirshi must not die with it stuck).
  [ADR 0007](docs/adr/0007-group-stop-signal-handling.md).
- **Child-hang robustness** ([ADR 0008](docs/adr/0008-child-hang-supervisor-robustness.md)):
  a hung child (blocked or spinning) was scoped empirically and found **handled by
  design** — correct block-mirroring, `PTRACE_O_EXITKILL` reaping the child on any
  supervisor death (no orphan/zombie, verified even in the `fork`→attach window), and
  no deadlock; **no internal watchdog** is added (it would wrongly kill a legitimately
  long-running tool). The scoping surfaced one real gap, now fixed: the dispatcher
  `alloc()`d a 16-byte timespec **per call** for the emulated timers `uptime_ms#40` /
  `sleep_ms#41`, so a child looping one grew mirshi's heap unbounded (a child-driven
  supervisor-OOM) — hoisted to a one-time static buffer (`_emu_ts_buf`), RSS now flat
  under the storm. New regression gate `scripts/it/supervisor_hardening.sh`
  (heap-bound under an emulate-timer storm + no-orphan/zombie on terminate-mid-hang).

### Changed
- **Fault-harness zombie check** (`scripts/it/fault_inject.sh`): scans all defunct
  processes by fixture command name (anchored) instead of `--ppid $$`, which could
  never see mirshi's agnos child — a *grandchild* of the harness reparented to PID 1
  if orphaned.

## [0.5.0] — 2026-06-29

M4 — seccomp-notify feasibility + benchmark baseline (the full migration reframed).

### Added
- **Benchmark baseline** — `scripts/bench/bench_syscall.sh` (mechanism-agnostic:
  a `seccomp-notify` row slots in unchanged later) + `docs/benchmarks.md`. The
  ptrace path measures **~30 µs per trapped+translated syscall** (~100× native on
  a `getpid` storm, but only ~5× native on a realistic `cat` of a 4 MB file — the
  per-syscall tax dominates only syscall-dense work). Wired as a non-gating CI step.
- [ADR 0005](docs/adr/0005-seccomp-notify-feasibility.md) — the durable finding
  that seccomp-notify **cannot renumber a syscall** (its response is
  `{id,val,error,flags}`) and therefore cannot do `mmap`-in-child, so a *full*
  replacement of the ptrace loop (M4-as-written) is impossible. The realistic M4
  is a **hybrid** (notify for the emulatable hot path, ptrace for the
  `mmap`/renumber residue) — documented and **deferred by data** (realistic
  workloads are ~5× native, so the hybrid's complexity is not yet justified).
  Also records the `FLAG_CONTINUE` TOCTOU rule (emulate every pointer/buffer
  syscall from one supervisor-side copy; never read-decide-then-CONTINUE).

## [0.4.0] — 2026-06-29

M3 — the Docker vehicle. agnos userland runs in a plain container, no QEMU.
This completes the functional v1 surface (direction-1 headless CLI, M0–M3).

### Added
- **M3 — the Docker vehicle + multi-container fan-out** (the v1 vehicle): agnos
  userland runs in a plain container, **no QEMU**.
  - `docker/Dockerfile` — a **`FROM scratch`** image (~58 KB) carrying mirshi +
    agnos-target static ELFs + a tiny rootfs, `ENTRYPOINT ["/mirshi"]`. Static
    no-libc binaries → no base OS, no shell, structurally no QEMU.
  - `docker/{build,fanout,smoke}.sh` + `docker/tools/*.cyr` (hello/catfile/ls/echo)
    — build the image, run agnos tools (`docker run agnos-mirshi /bin/hello`),
    demonstrate N-container fan-out, and a CI smoke gate (proves no qemu in the
    image). Wired into CI after the M2 step.
  - **Bounding seccomp policy** (`src/seccomp.cyr`): mirshi installs a classic-BPF
    allowlist on the child (after `PTRACE_TRACEME`, before `execve`, with
    `PR_SET_NO_NEW_PRIVS`) capping it to the syscalls the translation emits;
    anything else is `SIGSYS`-killed. Default-on in run mode, `--no-seccomp`
    opt-out, off in trace mode. The default-deny completeness proof is 0.7.0.
  - `mirshi` CLI: `mirshi [--selftest-trace] [--no-seccomp] <agnos-elf>`.
  - [ADR 0004](docs/adr/0004-docker-vehicle-bounding-seccomp.md) + the
    [fan-out guide](docs/guides/docker-fanout.md). ADR 0004 records the
    load-bearing finding that **seccomp is evaluated after the ptrace rewrite**
    (so the filter allowlists mirshi's *output* syscalls, not the agnos input).

## [0.3.0] — 2026-06-29

M2 — filesystem syscalls. agnos coreutils-class tools read+write a real fs, no QEMU.

### Added
- **M2 filesystem syscalls** — agnos `cat`/`cp`/`ls`/`stat`-class tools now read+
  write a real fs under mirshi (no QEMU). Adds 13 fs translations:
  `open#7` (`AO_*`→`O_*` flags + synthesized mode), `close#6`, `read#5`/`write#1`
  (M1), `lseek#58`, `dup#8`, `mkdir#9`, `rmdir#10`, `unlink#30`, `rename#31`,
  `link#32` (hardlink), `stat#33`, `getdents#29`.
  - `src/scratch.cyr` — child red-zone path staging: `process_vm_readv`/`writev`
    wrappers + `stage_at` (writes the NUL-terminated path below the stopped
    child's `rsp`, short-transfer-guarded). The fs calls execute in-child so the
    kernel reads the staged path natively.
  - `src/dispatch.cyr` — the fs handlers (single-path, two-path register MOVE for
    `rename`/`link`, and the `stat`/`getdents` exit-stop output repack).
  - `src/translate.cyr` — pure helpers: `ao_to_o`, `dtype_to_agnos`, the
    `stat` 144 B→48 B repack, the `getdents` Linux→agnos dirent repack, + the fs
    number map. Unit-tested (41 new assertions; 105 total).
  - `tests/fixtures` via `scripts/it/m2_fs.sh` — sandboxed fs integration test
    asserting HOST EFFECTS (file created/content, cp `cmp`, dir created, rename/
    hardlink, unlink, stat fields, dir listing). Wired into CI after the M1 step.
  - [ADR 0003](docs/adr/0003-fs-redzone-path-staging.md) — why red-zone path
    staging + exit-stop repack (not injected-mmap, not supervisor-side fs).
- Known gaps (documented): transparent path pass-through (rootfs isolation is M3,
  `..`/symlink-escape hardening is 0.7.0); `getdents` drops records past the agnos
  buffer; `getdents` ino truncated u64→u32.

## [0.2.0] — 2026-06-29

M1 — core translation. agnos binaries run as native Linux processes, no QEMU.

### Added
- **M1 core translation (process + console)** — mirshi's default mode now
  TRANSLATES + EXECUTES agnos syscalls so an agnos-compiled binary runs as a
  native Linux process (no QEMU). `mirshi <agnos-elf>` runs it; `--selftest-trace`
  keeps the M0 trap-log mode. Acceptance met: an agnos `hello` (write+exit) and a
  stdin `cat` run correctly, exit codes propagate, and a heap fixture proves
  `mmap#27` is executed in-child (the M0→M1 segfault gate).
  - `src/translate.cyr` — PURE agnos→Linux translation: the number remap, the
    number-aware return mapping (`-errno`→`-1`, but `mmap#27`/`time_unix#46`
    failure→0), the 2 MB mmap round-up, and the 6-arg mmap register synthesis.
    Unit-tested (39 new assertions; 64 total).
  - `src/dispatch.cyr` — the impure dispatcher: execute-in-child (rewrite
    `orig_rax`+args, kernel runs it in the child) for `write#1`/`read#5`/
    `getpid#2`/`mmap#27`/`munmap#28`/`sync#12`/`getrandom#45`/`time_unix#46`;
    supervisor-emulate (`uptime_ms#40` via shared `clock_gettime`, `sleep_ms#41`)
    via the `orig_rax=-1` skip + injected return; `exit#0`→real `exit_group`.
  - `src/intercept.cyr` — split into `_trace_log` (M0 `PTRACE_SYSEMU`) and
    `_trace_run` (M1 `PTRACE_SYSCALL` enter/exit loop), sharing `_attach`.
  - `tests/fixtures/{hello,cat,exit42,heapuser}.cyr` + `scripts/it/m1_run.sh` —
    the real translate+execute integration gate (wired into CI after the M0 step).
  - [ADR 0002](docs/adr/0002-execute-in-child-translation.md) — why
    execute-in-child via `PTRACE_SYSCALL` register rewrite (not SYSEMU+rip-rewind,
    not pure supervisor-emulate).

## [0.1.0] — 2026-06-29

M0 — scaffold + the trap loop. Interception proven *before* translation.

### Added
- Initial project scaffold (`cyrius init --bin --agent`, pin 6.3.5).
- Project identity: **mirror-shim** — bidirectional AGNOS↔Linux syscall-ABI
  translation (userland pico-process supervisor, NOT kernel emulation / VM).
  Activated from the idea-log ([[project_tools_stable_ideas]]) per the "earns its
  own memory file + planning doc when it activates" note.
- Architecture map in `src/main.cyr` (intercept → translate → emulate) + the
  first-few-cycles roadmap toward **v1 = AGNOS + mirshi runs in a plain Docker
  container, no QEMU** (direction 1, AGNOS→Linux).
- **The trap loop** — mirshi `fork`+`exec`s an agnos-target static ELF and traps
  **every** syscall it makes via `ptrace(PTRACE_SYSEMU)` on x86_64 Linux, decoding
  and logging the agnos syscall number + name + args. The host kernel executes
  none of the child's foreign-ABI syscalls; mirshi acts only on agnos `exit#0`
  (the program-exit that SYSEMU would otherwise suppress) to tear the child down
  and propagate its code.
  - `src/decode.cyr` — pure, side-effect-free decode: x86_64 `user_regs_struct`
    offsets, agnos number→name/arity/pointer-arg tables (all 0–35, 40–41, 45–61),
    and the `format_event` log-line renderer. Pointer args render `<ptr>` so logs
    are hermetic.
  - `src/intercept.cyr` — the fork/`PTRACE_TRACEME`/execve + `PTRACE_SYSEMU` wait
    loop, syscall-stop vs exit/signal classification, single-resume-site signal
    forwarding, and clean teardown. Defines the ptrace ABI the Linux stdlib peer
    lacks (`SYS_PTRACE`, `PTRACE_*`, `WIFSTOPPED`/`WSTOPSIG`). `wait4` is
    EINTR-retried and failure-guarded (a failed wait is never laundered into
    "child exited 0"), and the post-exec handshake is `WIFSTOPPED`-gated.
  - `src/main.cyr` — argv dispatch; `mirshi [--selftest-trace] <agnos-elf>`.
- `tests/fixtures/hi.cyr` (+ `hi.expected.log`) — the minimal agnos fixture
  (`getpid#2`, `write#1 "hi"`, `exit#0`) and its golden trapped stream.
- `tests/mirshi.tcyr` — pure-cyrius unit tests for the decode/format layer
  (hermetic; runs under `cyrius test`, no ptrace dependency).
- `scripts/it/m0_trap.sh` — integration test of the real fork+ptrace path; wired
  as a dedicated CI step after `cyrius test`.
- [ADR 0001](docs/adr/0001-ptrace-sysemu-intercept.md) — why `PTRACE_SYSEMU`
  (not `PTRACE_SYSCALL`, not seccomp-notify, not `LD_PRELOAD`) for M0.

### Changed
- `cyrius.cyml` — added `args` to `[deps].stdlib` (mirshi reads its own argv).
