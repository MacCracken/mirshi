# Architecture Decision Records

Decisions about mirshi — what we chose, the context, and the consequences we accept. Use these when a future reader would reasonably ask *"why did we do it this way?"*

## Conventions

- **Filename**: `NNNN-kebab-case-title.md`, zero-padded to four digits. Never renumber.
- **One decision per ADR.** If a decision supersedes a prior one, add a new ADR and set the old one's status to `Superseded by NNNN`.
- **Status lifecycle**: `Proposed` → `Accepted` → (optionally) `Superseded` or `Deprecated`.
- Use [`template.md`](template.md) as the starting point.

## ADR vs. architecture note vs. guide

| Kind | Lives in | Answers |
|---|---|---|
| ADR | `docs/adr/` | *Why did we choose X over Y?* |
| Architecture note | `docs/architecture/` | *What non-obvious constraint is true about the code?* |
| Guide | `docs/guides/` | *How do I do X?* |

## Index

- [0001 — ptrace(PTRACE_SYSEMU) as the M0 syscall-intercept mechanism](0001-ptrace-sysemu-intercept.md) — *Accepted*
- [0002 — Execute-in-child translation via PTRACE_SYSCALL register rewrite](0002-execute-in-child-translation.md) — *Accepted*
- [0003 — Filesystem translation: red-zone path staging + exit-stop repack](0003-fs-redzone-path-staging.md) — *Accepted*
- [0004 — The Docker vehicle (FROM scratch) + child bounding seccomp](0004-docker-vehicle-bounding-seccomp.md) — *Accepted*
- [0005 — seccomp-notify cannot replace the ptrace renumber loop; M4 is a hybrid](0005-seccomp-notify-feasibility.md) — *Accepted*
- [0006 — Host-resource bounds via kernel-enforced child rlimits](0006-host-resource-bounds-child-rlimits.md) — *Accepted*
- [0007 — Group-stop signal handling: discriminate and suppress, don't re-inject](0007-group-stop-signal-handling.md) — *Accepted*
- [0008 — Child-hang robustness: no watchdog; fix the supervisor-emulate heap leak](0008-child-hang-supervisor-robustness.md) — *Accepted*
- [0009 — Rootfs confinement via openat2 RESOLVE_IN_ROOT in the child](0009-rootfs-confinement-openat2-in-child.md) — *Accepted*
- [0010 — ptrace exit-stop single-register I/O (the ptrace optimization ceiling)](0010-ptrace-exit-stop-single-register-io.md) — *Accepted*
- [0011 — The mirshi / QEMU / iron boundary discipline](0011-mirshi-qemu-iron-boundary-discipline.md) — *Accepted*
- [0012 — Net band: supervisor-emulated conn_id table + recv-EOF inversion + default-deny egress](0012-net-band-supervisor-emulated-conn-table.md) — *Accepted*
- [0013 — Multi-process: supervisor-driven fork + memfd/execveat, a per-child record table, opaque-monotonic pids](0013-multiprocess-supervisor-fork-record-table.md) — *Accepted*
- [0014 — Signal band: supervisor-emulated pending/blocked masks + an opaque-tagged signalfd](0014-signal-band-supervisor-emulated-masks-signalfd.md) — *Accepted*
- [0015 — I/O multiplexing: supervisor-emulated epoll + timerfd, execute-in-child pipe](0015-io-mux-emulated-epoll-timerfd-executed-pipe.md) — *Accepted*
- [0016 — Info getters supervisor-emulated (getuid / uname / sysinfo), flock execute-in-child](0016-info-getters-emulated-flock-executed.md) — *Accepted*
- [0017 — winsize supervisor-emulated from TIOCGWINSZ (the whole direction-1 graphics surface)](0017-winsize-emulated-tiocgwinsz.md) — *Accepted*
- [0018 — The agnos 1.57.13 band: fd_kind, console_mode and sock_send_dl, supervisor-emulated](0018-agnos-1-57-13-band-fd-kind-console-mode-send-dl.md) — *Accepted*
- [0019 — The 1.13.0 re-sync band: supervisor-side listings, an opaque readdir cursor, synthesized tables](0019-abi-resync-cheap-band-supervisor-side.md) — *Accepted*
- [0020 — The process environment: a lexical cwd per process, the kernel's init env, inherited fd tables, an exec-status pipe](0020-process-environment-lexical-cwd-init-env-inherited-fds.md) — *Accepted*
- [0021 — epoll in the agnos 1.57.17 form, a timed wait the loop holds, a connect with its own deadline](0021-epoll-1-57-17-form-held-timed-wait.md) — *Accepted*
