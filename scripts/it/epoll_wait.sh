#!/usr/bin/env bash
# scripts/it/epoll_wait.sh — epoll_wait#21 gate (v1.7.0; the timed wait and the socket events since 1.14.0). The
# heterogeneous readiness engine: one epoll set watching a TIMERFD (supervisor deadline) AND a SIGNALFD (supervisor
# mask) wakes on whichever fires, returning the RAW watched id in the packed 12 B event {u32 mask; u64 target}.
#   (1) the untimed call (three arguments): a bounded yield, never a park — nothing ready is 0, the caller re-polls;
#   (2) the timed one (EPW_TIMED + a4, agnos 1.57.17, what the stdlib's sys_epoll_wait makes): never early, ended by
#       an event, a signal posted during it (-4) or its deadline (0), and other processes run while one waits;
#   (3) several processes that wait at once cost another one nothing: it starts, runs and waits as if it were alone.
#       Also beside processes that never stop calling. Signals from outside reach it at the loop's next look, also when
#       mirshi's launcher blocks them. A wait uses next to no CPU;
#   (4) sockets by EP_TCP | id: a listener, a conn's input / output / peer-closed events, and an echo server whose every
#       wait has no limit, alone and beside processes that never stop calling (--net).
# Same-uid ptrace req.
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"; cd "$root"
cyrius build src/main.cyr build/mirshi >/dev/null
mirshi="$root/build/mirshi"
sbox="$(mktemp -d)"; trap 'rm -rf "$sbox"' EXIT
fail=0

# ---- (1) heterogeneous timerfd + signalfd wake (fully correct, no --net) ----------------------
cat > "$sbox/ew.cyr" <<'EOF'
include "lib/syscalls.cyr"
# the untimed epoll_wait#21: three arguments, no wait (the stdlib's wrapper makes the timed one)
fn ep_poll(ep, evs, max): i64 { return syscall(SYS_EPOLL_WAIT, ep, evs, max); }
fn main(): i64 {
    var ep = sys_epoll_create();
    if (ep < 0) { return 2; }
    var tfd = sys_timerfd_create(); if (tfd < 0) { return 3; }
    var m = sigset_new(); sigset_add(m, 10);              # watch SIGUSR1 (10)
    var sfd = sys_signalfd(0 - 1, m, 0); if (sfd < 0) { return 4; }
    if (sys_epoll_ctl(ep, 1, tfd) != 0) { return 5; }
    if (sys_epoll_ctl(ep, 1, sfd) != 0) { return 6; }
    var evbuf = alloc(192);                                # up to 16 events x 12 B
    # (A) nothing armed/pending -> epoll_wait returns 0 (bounded yield, non-blocking)
    if (ep_poll(ep, evbuf, 16) != 0) { return 7; }
    # (B) arm the timerfd (initial=1s, one-shot); poll until epoll reports IT ready, by its raw id
    var val = alloc(24); store64(val + 0, 0); store64(val + 8, 0); store64(val + 16, 1);
    if (sys_timerfd_settime(tfd, 0, val) != 0) { return 8; }
    var iters = 0;
    var gotT = 0;
    while (gotT == 0) {
        var n = ep_poll(ep, evbuf, 16);
        var i = 0;
        while (i < n) {
            if (load32(evbuf + i * 12) != 1) { return 20; }         # event mask must be EPOLLIN=1
            if (load64(evbuf + i * 12 + 4) == tfd) { gotT = 1; }
            i = i + 1;
        }
        if (gotT == 0) { iters = iters + 1; if (iters > 5000) { return 9; } }   # ~5s ceiling (fires ~1s)
    }
    var tb[8]; sys_read(tfd, &tb, 8);                     # consume (disarms the one-shot)
    # (C) kill self with SIGUSR1 -> epoll reports the SIGNALFD ready (and the timerfd is now quiet)
    if (sys_kill(1, 10) != 0) { return 10; }
    var n2 = ep_poll(ep, evbuf, 16);
    if (n2 < 1) { return 11; }
    var gotS = 0;
    var j = 0;
    while (j < n2) { if (load64(evbuf + j * 12 + 4) == sfd) { gotS = 1; } j = j + 1; }
    if (gotS == 0) { return 12; }
    # (D) 1.12.2: readiness ignores the blocked mask, as the kernel's does — consume, block, post again
    var sb[8]; if (sys_read(sfd, &sb, 8) != 4) { return 13; }
    var blk = sigset_new(); sigset_add(blk, 10);
    if (sys_sigprocmask(0, blk, 0) != 0) { return 14; }
    if (sys_kill(1, 10) != 0) { return 15; }
    var n3 = ep_poll(ep, evbuf, 16);
    var gotB = 0;
    var q = 0;
    while (q < n3) { if (load64(evbuf + q * 12 + 4) == sfd) { gotB = 1; } q = q + 1; }
    if (gotB == 0) { return 16; }
    # (E) the kernel's argument checks: a buffer it cannot write is -1 before anything is looked at; `max` caps the records
    if (ep_poll(ep, 0, 16) != (0 - 1)) { return 17; }
    if (ep_poll(ep, 0, 0) != (0 - 1)) { return 23; }
    var none = sys_epoll_create();                                 # an instance that never has anything to report
    if (ep_poll(none, &main, 1) != (0 - 1)) { return 24; }         # the program's code: it can be read, not written
    if (ep_poll(ep, evbuf, 0 - 1) != (0 - 1)) { return 18; }
    if (ep_poll(ep, evbuf, 0) != 0) { return 19; }
    if (ep_poll(ep, evbuf, 0x200000001) != (0 - 1)) { return 21; }
    if (ep_poll(999, evbuf, 16) != (0 - 1)) { return 22; }
    # (F) a call that reports nothing leaves the whole buffer as it was
    var pat[48];
    j = 0;
    while (j < 48) { store8(&pat + j, 0xC0 + j); j = j + 1; }
    if (ep_poll(none, &pat, 4) != 0) { return 25; }
    j = 0;
    while (j < 48) { if (load8(&pat + j) != 0xC0 + j) { return 26; } j = j + 1; }
    var ok = "EPOLLWAIT-OK\n";
    sys_write(1, ok, strlen(ok));
    return 0;
}
var r = main();
syscall(SYS_EXIT, r);
EOF
cyrius build --agnos "$sbox/ew.cyr" "$sbox/ew" >/dev/null 2>&1
set +e; out="$(timeout 40 "$mirshi" "$sbox/ew" 2>/dev/null)"; rc=$?; set -e
if [ "$rc" -eq 0 ] && printf '%s' "$out" | grep -q "EPOLLWAIT-OK"; then
    echo "OK: epoll_wait#21 untimed — heterogeneous timerfd + signalfd wake, EPOLLIN + raw id, bounded yield"
else
    echo "FAIL: epoll_wait rc=$rc out='$(printf '%s' "$out" | tr '\n' '|')' (7=nonzero-when-idle, 9=timer-never-woke, 12=signal-not-woke, 17-24=argument checks, 25-26=the buffer kept, 20=bad-mask)" >&2
    fail=1
fi

# ---- (2) the timed wait ----------------------------------------------------------------------
# The loop looks at a waiting process at least every 250 ms, so a wake-up it misses is late and not lost. The tests
# below make many that depend on each other: each one missed adds its 250 ms, and the sum is over the time limit.
# The child: waits without a limit. SIGTERM (15) is blocked, SIGCONT (18) never ends a wait; SIGUSR1 (10) does. It
# watches a timerfd that expires after a second for output alone, and one that expires in 1000 s: neither ends the
# wait or keeps the loop awake.
cat > "$sbox/tw_child.cyr" <<'EOF'
include "lib/syscalls.cyr"
fn main(): i64 {
    var ep = sys_epoll_create(); if (ep < 0) { return 1; }
    var blk = sigset_new(); sigset_add(blk, 15);
    if (sys_sigprocmask(0, blk, 0) != 0) { return 2; }
    var tfd = sys_timerfd_create(); if (tfd < 0) { return 4; }
    var val = alloc(24); store64(val, 0); store64(val + 8, 0); store64(val + 16, 1);
    if (sys_timerfd_settime(tfd, 0, val) != 0) { return 5; }
    if (sys_epoll_set(ep, tfd, EPOLLOUT) != 0) { return 6; }
    tfd = sys_timerfd_create(); if (tfd < 0) { return 7; }
    store64(val + 16, 1000);
    if (sys_timerfd_settime(tfd, 0, val) != 0) { return 8; }
    if (sys_epoll_set(ep, tfd, EPOLLIN) != 0) { return 9; }
    var ev = alloc(12);
    if (sys_epoll_wait(ep, ev, 1, 0 - 1) != (0 - 4)) { return 3; }
    return 77;
}
var r = main();
syscall(SYS_EXIT, r);
EOF
cyrius build --agnos "$sbox/tw_child.cyr" "$sbox/tw_child" >/dev/null 2>&1

cat > "$sbox/tw.cyr" <<EOF
include "lib/syscalls.cyr"
# proclist#99's state for pid (6 = blocked), or 0
fn pstate(pid): i64 {
    var buf = alloc(1024);
    var n = syscall(99, buf, 16);
    var i = 0;
    while (i < n) { if (load64(buf + i * 64) == pid) { return load64(buf + i * 64 + 8); } i = i + 1; }
    return 0;
}
# the least time, in us, that 200 calls which each report want records take. It stops trying below 200 ms: calls that
# idle never get there, however often they try, and calls that do not may need more than one try on a busy machine.
fn poll_us(ep, ev, timed, want, tries): i64 {
    var best = 0x7FFFFFFFFFFFFFFF;
    var t = 0;
    while (t < tries) {
        if (best < 200000) { break; }
        var t0 = sys_uptime_us();
        var i = 0;
        while (i < 200) {
            if (timed == 1) { if (sys_epoll_wait(ep, ev, 1, 0) != want) { return 0 - 1; } }
            if (timed == 0) { if (syscall(SYS_EPOLL_WAIT, ep, ev, 1) != want) { return 0 - 1; } }
            i = i + 1;
        }
        var d = sys_uptime_us() - t0;
        if (d < best) { best = d; }
        t = t + 1;
    }
    return best;
}
# the least time, in us over at most 10 tries, from arming tfd for one second to the end of a wait for it; one below
# 1.1 s will do. The wait begins 125 ms later, so that the loop's own 250 ms do not end where the second does: a loop
# that only looks then is never below 1.125 s.
fn timer_us(ep, ev, tfd, val): i64 {
    var best = 0x7FFFFFFFFFFFFFFF;
    var t = 0;
    while (t < 10) {
        if (best < 1100000) { break; }
        var t0 = sys_uptime_us();
        if (sys_timerfd_settime(tfd, 0, val) != 0) { return 0 - 1; }
        sys_sleep_ms(125);
        if (sys_epoll_wait(ep, ev, 1, 0 - 1) != 1) { return 0 - 1; }
        var d = sys_uptime_us() - t0;
        if (d < best) { best = d; }
        t = t + 1;
    }
    return best;
}
fn main(): i64 {
    var ep = sys_epoll_create(); if (ep < 0) { return 2; }
    var ev = alloc(64);
    # a timeout is never early, whatever is watched
    var t0 = sys_uptime_us();
    if (sys_epoll_wait(ep, ev, 1, 60) != 0) { return 3; }
    if (sys_uptime_us() - t0 < 60000) { return 4; }
    # nor late: 40 of 5 ms one after the other
    t0 = sys_uptime_us();
    var k = 0;
    while (k < 40) { if (sys_epoll_wait(ep, ev, 1, 5) != 0) { return 3; } k = k + 1; }
    if (sys_uptime_us() - t0 > 6000000) { return 38; }
    # 0 ms does not idle: 200 calls take less than the 200 ms that 200 untimed calls idle at least
    var fast = poll_us(ep, ev, 1, 0, 50);
    if (fast < 0) { return 5; }
    if (fast >= 200000) { return 6; }
    if (poll_us(ep, ev, 0, 0, 5) < 200000) { return 7; }
    # the refusals are immediate, in a wait without a limit too
    if (syscall(SYS_EPOLL_WAIT, ep, ev, EPW_TIMED, 0 - 1) != (0 - 1)) { return 8; }
    if (syscall(SYS_EPOLL_WAIT, ep, ev, 0x300000001, 0 - 1) != (0 - 1)) { return 9; }
    if (sys_epoll_wait(ep, 0, 1, 0 - 1) != (0 - 1)) { return 10; }
    if (sys_epoll_wait(999, ev, 1, 0 - 1) != (0 - 1)) { return 11; }
    # one call, no limit, ended by a timerfd a second away; the record fits max 1 and nothing past it is written
    var tfd = sys_timerfd_create(); if (tfd < 0) { return 12; }
    if (sys_epoll_set(ep, tfd, EPOLLIN) != 0) { return 13; }
    var val = alloc(24); store64(val, 0); store64(val + 8, 0); store64(val + 16, 1);
    if (sys_timerfd_settime(tfd, 0, val) != 0) { return 14; }
    store64(ev + 12, 0x5A5A5A5A5A5A5A5A);
    t0 = sys_uptime_us();
    if (sys_epoll_wait(ep, ev, 1, 0 - 1) != 1) { return 15; }
    if (sys_uptime_us() - t0 < 900000) { return 16; }
    if (load32(ev) != 1) { return 17; }
    if (load64(ev + 4) != tfd) { return 18; }
    if (load64(ev + 12) != 0x5A5A5A5A5A5A5A5A) { return 19; }
    # the timerfd ends the wait when it expires, not at the loop's next look
    var late = timer_us(ep, ev, tfd, val);
    if (late < 900000) { return 36; }
    if (late >= 1100000) { return 37; }
    # nor does an untimed call idle when something is ready
    if (syscall(SYS_EPOLL_CTL, ep, 1, tfd) != 0) { return 34; }
    fast = poll_us(ep, ev, 0, 1, 50);
    if (fast < 0) { return 34; }
    if (fast >= 200000) { return 35; }
    # an expired timerfd asked for output alone is not ready (no idle, no record), nor is it after its delete
    if (sys_epoll_set(ep, tfd, EPOLLOUT) != 0) { return 20; }
    if (sys_epoll_wait(ep, ev, 1, 5) != 0) { return 21; }
    if (sys_epoll_set(ep, tfd, 0) != 0) { return 22; }
    if (sys_epoll_wait(ep, ev, 1, 0) != 0) { return 23; }
    # a signal that was pending before the wait does not end it
    if (sys_kill(sys_getpid(), 12) != 0) { return 24; }
    if (sys_epoll_wait(ep, ev, 1, 20) != 0) { return 25; }
    # another process waits without a limit while this one runs; proclist#99 lists it as blocked (6)
    var p = "$sbox/tw_child";
    var pid = sys_spawn_path(p, strlen(p));
    if (pid < 0) { return 26; }
    var i = 0;
    while (pstate(pid) != 6) { sys_sleep_ms(5); i = i + 1; if (i > 2000) { return 27; } }
    sys_sleep_ms(50);
    if (pstate(pid) != 6) { return 28; }                    # still in it
    if (sys_kill(pid, 15) != 0) { return 29; }              # a signal it blocks
    if (sys_kill(pid, 18) != 0) { return 30; }              # SIGCONT
    sys_sleep_ms(50);
    if (pstate(pid) != 6) { return 31; }                    # neither ended it
    if (sys_kill(pid, 10) != 0) { return 32; }
    if (sys_waitpid(pid) != 77) { return 33; }              # -4
    var ok = "EPOLLTIMED-OK\n";
    sys_write(1, ok, strlen(ok));
    return 0;
}
var r = main();
syscall(SYS_EXIT, r);
EOF
cyrius build --agnos "$sbox/tw.cyr" "$sbox/tw" >/dev/null 2>&1
set +e; out="$(timeout 120 "$mirshi" "$sbox/tw" 2>"$sbox/tw.err")"; rc=$?; set -e
if [ "$rc" -eq 0 ] && printf '%s' "$out" | grep -q "EPOLLTIMED-OK" && ! grep -q ENOSYS "$sbox/tw.err"; then
    echo "OK: epoll_wait#21 timed — never early, 0 ms does not idle, no limit until an event or a signal (-4), the others run meanwhile"
else
    echo "FAIL: timed epoll_wait rc=$rc out='$(printf '%s' "$out" | tr '\n' '|')' err='$(grep ENOSYS "$sbox/tw.err")' (3-4,38=timeout, 5-7,34-35=0 ms / idle, 8-11=refusals, 12-23,36-37=timerfd, 24-25=old signal, 26-33=the waiting child)" >&2
    fail=1
fi

# ---- (3) several processes that wait at once ---------------------------------------------------
# Makes 100 calls and works for a while before each, so that nothing but its own next stop can wake the loop.
cat > "$sbox/tm_work.cyr" <<'EOF'
include "lib/syscalls.cyr"
fn main(): i64 {
    var i = 0;
    while (i < 100) {
        var j = 0;
        while (j < 500000) { j = j + 1; }
        sys_getpid();
        i = i + 1;
    }
    return 5;
}
var r = main();
syscall(SYS_EXIT, r);
EOF
cyrius build --agnos "$sbox/tm_work.cyr" "$sbox/tm_work" >/dev/null 2>&1
# makes calls without a pause for one second
cat > "$sbox/tm_spin.cyr" <<'EOF'
include "lib/syscalls.cyr"
fn main(): i64 { var t0 = sys_uptime_us(); while (sys_uptime_us() - t0 < 1000000) { sys_getpid(); } return 6; }
var r = main();
syscall(SYS_EXIT, r);
EOF
cyrius build --agnos "$sbox/tm_spin.cyr" "$sbox/tm_spin" >/dev/null 2>&1

cat > "$sbox/tm_lib.cyr" <<EOF
include "lib/syscalls.cyr"
fn pstate(pid): i64 {
    var buf = alloc(1024);
    var n = syscall(99, buf, 16);
    var i = 0;
    while (i < n) { if (load64(buf + i * 64) == pid) { return load64(buf + i * 64 + 8); } i = i + 1; }
    return 0;
}
fn spawn(p): i64 { return sys_spawn_path(p, strlen(p)); }
# a child that waits without a limit; its pid once it does, or -1
fn waiter(): i64 {
    var pid = spawn("$sbox/tw_child");
    if (pid < 0) { return 0 - 1; }
    var i = 0;
    while (pstate(pid) != 6) { sys_sleep_ms(5); i = i + 1; if (i > 2000) { return 0 - 1; } }
    return pid;
}
EOF
cat "$sbox/tm_lib.cyr" - > "$sbox/tm.cyr" <<EOF
fn main(): i64 {
    var w = alloc(40);
    var i = 0;
    while (i < 5) { store64(w + i * 8, waiter()); if (load64(w + i * 8) < 0) { return 2; } i = i + 1; }
    # a sixth process starts, works, makes 100 calls and ends
    var t0 = sys_uptime_us();
    var pid = spawn("$sbox/tm_work");
    if (pid < 0) { return 3; }
    if (sys_waitpid(pid) != 5) { return 4; }
    if (sys_uptime_us() - t0 > 5000000) { return 5; }
    # this one's own wait beside theirs: its deadline, not early and not lost
    var ep = sys_epoll_create();
    var ev = alloc(16);
    t0 = sys_uptime_us();
    if (sys_epoll_wait(ep, ev, 1, 60) != 0) { return 6; }
    if (sys_uptime_us() - t0 < 60000) { return 7; }
    if (sys_uptime_us() - t0 > 5000000) { return 8; }
    # a signal ends the wait of the process it names, and no other
    if (sys_kill(load64(w + 16), 10) != 0) { return 10; }
    if (sys_waitpid(load64(w + 16)) != 77) { return 11; }
    i = 0;
    while (i < 5) { if (i != 2) { if (pstate(load64(w + i * 8)) != 6) { return 12; } } i = i + 1; }
    i = 0;
    while (i < 5) { if (i != 2) { sys_kill(load64(w + i * 8), 10); } i = i + 1; }
    i = 0;
    while (i < 5) { if (i != 2) { if (sys_waitpid(load64(w + i * 8)) != 77) { return 13; } } i = i + 1; }
    # a wait of 100 ms beside four processes that never stop calling ends long before they do
    i = 0;
    while (i < 4) { store64(w + i * 8, spawn("$sbox/tm_spin")); if (load64(w + i * 8) < 0) { return 14; } i = i + 1; }
    t0 = sys_uptime_us();
    if (sys_epoll_wait(ep, ev, 1, 100) != 0) { return 15; }
    if (sys_uptime_us() - t0 > 700000) { return 16; }
    i = 0;
    while (i < 4) { if (sys_waitpid(load64(w + i * 8)) != 6) { return 17; } i = i + 1; }
    var ok = "EPOLLMANY-OK\n";
    sys_write(1, ok, strlen(ok));
    return 0;
}
var r = main();
syscall(SYS_EXIT, r);
EOF
cyrius build --agnos "$sbox/tm.cyr" "$sbox/tm" >/dev/null 2>&1
many() {   # many <what> <command...>
    local what="$1" out rc; shift
    set +e; out="$(timeout 120 "$@" 2>/dev/null)"; rc=$?; set -e
    if [ "$rc" -eq 0 ] && printf '%s' "$out" | grep -q "EPOLLMANY-OK"; then
        echo "OK: epoll_wait#21 with five processes waiting$what — a sixth runs and keeps its own deadline"
    else
        echo "FAIL: five waiting processes$what rc=$rc (2=a waiter was starved before its wait, 3-5=the sixth was starved, 6-8=deadline, 10-13=signals, 14-17=beside busy processes, 124=hung)" >&2
        fail=1
    fi
}
many "" "$mirshi" "$sbox/tm"

# the loop learns of a stop from SIGCHLD; a launcher that ignores that signal hands the setting on
many " (the launcher ignores SIGCHLD)" bash -c 'trap "" CHLD; exec "$@"' - "$mirshi" "$sbox/tm"

# two processes that wake each other 2400 times: the parent by a signal, which the child waits for without a limit on
# a signalfd, and the child by a byte in a pipe, whose read blocks the parent alone. It takes seconds, and minutes if
# the loop misses the signals.
cat > "$sbox/tb_child.cyr" <<'EOF'
include "lib/syscalls.cyr"
fn main(): i64 {
    var set = sigset_new(); sigset_add(set, 10);
    if (sys_sigprocmask(0, set, 0) != 0) { return 1; }
    var sfd = sys_signalfd(0 - 1, set, 0); if (sfd < 0) { return 2; }
    var ep = sys_epoll_create();
    if (sys_epoll_set(ep, sfd, EPOLLIN) != 0) { return 3; }
    var ev = alloc(16);
    var i = 0;
    while (i < 2400) {
        if (sys_epoll_wait(ep, ev, 1, 0 - 1) != 1) { return 4; }
        if (sys_read(sfd, ev, 4) != 4) { return 5; }
        if (sys_write(1, "x", 1) != 1) { return 6; }
        i = i + 1;
    }
    return 9;
}
var r = main();
syscall(SYS_EXIT, r);
EOF
cyrius build --agnos "$sbox/tb_child.cyr" "$sbox/tb_child" >/dev/null 2>&1
cat "$sbox/tm_lib.cyr" - > "$sbox/tb.cyr" <<EOF
fn main(): i64 {
    var fds = alloc(16);
    if (sys_pipe(fds) != 0) { return 11; }
    if (sys_exec_redirect(1, load64(fds + 8)) != 0) { return 12; }      # the child's stdout is the write end
    var pid = spawn("$sbox/tb_child"); if (pid < 0) { return 13; }
    var b = alloc(8);
    var i = 0;
    while (i < 2400) {
        if (sys_kill(pid, 10) != 0) { return 14; }
        if (sys_read(load64(fds), b, 1) != 1) { return 15; }
        i = i + 1;
    }
    return sys_waitpid(pid);
}
var r = main();
syscall(SYS_EXIT, r);
EOF
cyrius build --agnos "$sbox/tb.cyr" "$sbox/tb" >/dev/null 2>&1
set +e; timeout 60 "$mirshi" "$sbox/tb" >/dev/null 2>&1; rc=$?; set -e
if [ "$rc" -eq 9 ]; then
    echo "OK: a signal from another process ends a wait at once, 2400 times in a row"
else
    echo "FAIL: 2400 signals to a waiting process rc=$rc (want 9; 1-6=the child, 11-15=the parent, 124=late or lost)" >&2; fail=1
fi

# signals from outside mirshi to a waiting process. It is stopped, so the kernel delivers none but SIGKILL until the
# loop has asked for them: one that does nothing leaves the wait as it is, one that kills ends the process, and its
# parent learns of either death
cat "$sbox/tm_lib.cyr" - > "$sbox/tk.cyr" <<EOF
fn main(): i64 {
    var i = 0;
    while (i < 2) {
        var pid = waiter();
        if (pid < 0) { return 2; }
        sys_write(1, "UP\n", 3);
        if (sys_waitpid(pid) != (0 - 1)) { return 3; }
        i = i + 1;
    }
    var ep = sys_epoll_create();
    var ev = alloc(16);
    if (sys_epoll_wait(ep, ev, 1, 20) != 0) { return 4; }
    return 0;
}
var r = main();
syscall(SYS_EXIT, r);
EOF
cyrius build --agnos "$sbox/tk.cyr" "$sbox/tk" >/dev/null 2>&1
up() {   # wait for the $1th UP, or for the end of the run
    while [ "$(grep -c UP "$sbox/tk.out")" -lt "$1" ]; do kill -0 "$mp" 2>/dev/null || return 0; sleep 0.05; done
}
ticks() {   # the CPU time the supervisor $1 uses in 2 s, in ticks of 10 ms
    local a b
    a="$(awk '{print $14 + $15}' "/proc/$1/stat" 2>/dev/null || echo 0)"; sleep 2
    b="$(awk '{print $14 + $15}' "/proc/$1/stat" 2>/dev/null || echo 0)"; echo $(( b - a ))
}
outside() {   # outside <what> <command...>
    local what="$1" mp spid cpid cpid2 rc blk="" pend="" before=none after=none late=none t0 ms; shift
    : >"$sbox/tk.out"
    timeout -k 5 60 "$@" >"$sbox/tk.out" 2>/dev/null &                  # -k: SIGTERM may be blocked too
    mp=$!
    up 1
    spid="$(pgrep -P "$mp" || echo 0)"                                  # timeout -> mirshi -> the waiter
    cpid="$(pgrep -P "$spid" -x tw_child || true)"
    if [ -n "$cpid" ]; then
        out() { kill "$1" "$cpid" 2>/dev/null || true; }     # a waiter that is gone already is the check's to report
        delivered() {   # nothing is queued for the process or for its one thread
            for _ in $(seq 1 200); do
                pend="$(awk '/^(SigPnd|ShdPnd):/{printf "%s", $2}' "/proc/$cpid/status" 2>/dev/null || echo gone)"
                [ "$pend" = 00000000000000000000000000000000 ] && return
                sleep 0.05
            done
        }
        blk="$(awk '/^SigBlk:/{print $2}' "/proc/$cpid/status" 2>/dev/null || true)"
        before="$(ticks "$spid")"
        out -STOP; out -CONT; out -WINCH
        delivered
        if command -v python3 >/dev/null 2>&1; then     # tgkill (234): to the thread, which has a queue of its own
            python3 -c 'import ctypes, sys; p = int(sys.argv[1]); ctypes.CDLL(None).syscall(234, p, p, 28)' "$cpid"
            delivered
        fi
        after="$(ticks "$spid")"
        # The loop asks for such a signal when it looks, at least every 250 ms. After a delivery the process makes its
        # call again, which is a look, so a signal sent then waits for the next one: eight in a row take eight of those
        # times, 2 s. A busy machine may need more than one try. A loop that looks every 500 ms takes about 4 s.
        for _ in 1 2 3 4 5; do
            out -WINCH; delivered
            t0=$(date +%s%N)
            for _ in 1 2 3 4 5 6 7 8; do
                out -WINCH; delivered
                [ "$pend" = 00000000000000000000000000000000 ] || break 2       # lost: the first check reports it
            done
            ms=$(( ($(date +%s%N) - t0) / 1000000 ))
            if [ "$late" = none ] || [ "$ms" -lt "$late" ]; then late="$ms"; fi
            if [ "$late" -lt 3000 ]; then break; fi
        done
        out -TERM
    fi
    up 2
    cpid2="$(pgrep -P "$spid" -x tw_child || true)"
    if [ -n "$cpid2" ]; then kill -9 "$cpid2" 2>/dev/null || true; fi
    set +e; wait "$mp"; rc=$?; set -e
    if [ -n "$cpid" ] && [ -n "$cpid2" ] && [ "$cpid" != "$cpid2" ] && [ "$pend" = 00000000000000000000000000000000 ] && [ "$rc" -eq 0 ]; then
        echo "OK: a waiting process gets the signals from outside$what: one is ignored, SIGTERM and SIGKILL reach its parent"
    else
        echo "FAIL: signals from outside$what — children='${cpid:-}' '${cpid2:-}' pending='$pend' rc=$rc (2=no waiter, 3=not reported or the wait was ended, 4=the parent's own wait, 124 / 137=hung)" >&2; fail=1
    fi
    if [ "$late" != none ] && [ "$late" -lt 3000 ]; then
        echo "OK: signals from outside reach a waiting process at the loop's next look$what (8 in a row: $late ms, 250 each)"
    else
        echo "FAIL: 8 signals from outside, one after the other, took $late ms$what (want < 3000: 250 each; none=lost)" >&2; fail=1
    fi
    # while a process waits and nothing happens, the supervisor sleeps: also once a signal has been dealt with
    if [ "$before" != none ] && [ "$before" -lt 20 ] && [ "$after" -lt 20 ]; then
        echo "OK: a wait uses next to no CPU$what ($before and $after ticks of 200, before and after the signals)"
    else
        echo "FAIL: the supervisor used $before and $after of 200 ticks while one process waited$what (want < 20)" >&2; fail=1
    fi
    # a new process has no signal blocked, as on the kernel
    if [ "$blk" = 0000000000000000 ]; then
        echo "OK: a spawned process starts with no signal blocked$what"
    else
        echo "FAIL: signal mask of a spawned process$what: SigBlk='$blk'" >&2; fail=1
    fi
}
outside "" "$mirshi" "$sbox/tk"
# a launcher that blocks signals hands its mask on too. mirshi blocks SIGCHLD for itself in any case
if command -v python3 >/dev/null 2>&1; then
    cat > "$sbox/block.py" <<'PY'
import os, signal, sys
signal.pthread_sigmask(signal.SIG_BLOCK, signal.valid_signals())
os.execv(sys.argv[1], sys.argv[1:])
PY
    outside " (the launcher blocks every signal)" python3 "$sbox/block.py" "$mirshi" "$sbox/tk"
else
    echo "SKIP: a launcher that blocks every signal — python3 not available"
fi
# no fd left for the signalfd that tells the loop of a stop: refused, not run without it
set +e; err="$(timeout 30 bash -c 'ulimit -n 3; exec "$@"' - "$mirshi" "$sbox/tm_work" 2>&1)"; rc=$?; set -e
if [ "$rc" -eq 125 ] && printf '%s' "$err" | grep -q "signalfd failed"; then
    echo "OK: mirshi refuses to run without its signalfd"
else
    echo "FAIL: without a fd for the signalfd rc=$rc (want 125) '$(printf '%s' "$err" | tail -1)'" >&2; fail=1
fi

# ---- (4) sockets: a server that waits in epoll for its listener, then for the conn's events -------------
# Needs --net + python3. The client connects, waits for a byte, answers, and closes.
if command -v python3 >/dev/null; then
    cat > "$sbox/client.py" <<'PY'
import socket, sys, time
port = int(sys.argv[1]); out = sys.argv[2]
deadline = time.time() + 30; data = b""
while time.time() < deadline:
    try:
        c = socket.create_connection(("127.0.0.1", port), timeout=2)
        c.settimeout(20)
        data = c.recv(64)
        c.sendall(b"PONG")
        c.recv(1)                      # the server's "go"
        c.close(); break
    except OSError:
        time.sleep(0.1)
open(out, "wb").write(data)
PY
    port="$(python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1]); s.close()')"
    cat > "$sbox/ews.cyr" <<EOF
include "lib/syscalls.cyr"
# one wait of at most 20 s for one record: its mask when it names target, else -1
fn ev1(ep, target): i64 {
    var ev[16];
    if (sys_epoll_wait(ep, &ev, 1, 20000) != 1) { return 0 - 1; }
    if (load64(&ev + 4) != target) { return 0 - 1; }
    return load32(&ev);
}
fn main(): i64 {
    var lid = sys_sock_listen($port);
    if (lid < 0) { return 1; }
    var ep = sys_epoll_create();
    if (ep < 0) { return 2; }
    if (sys_epoll_ctl(ep, 1, 0x40000000 | lid) != (0 - 1)) { return 3; }   # the stdlib's handle is no epoll target
    if (sys_epoll_set(ep, EP_TCP | lid, EPOLLIN | EPOLLOUT) != 0) { return 4; }
    if (ev1(ep, EP_TCP | lid) != 1) { return 5; }         # a connection is waiting: IN, and never OUT
    var c = sys_sock_accept(lid);                         # epoll said readable -> the accept must succeed
    if (c < 0) { return 6; }
    if (sys_epoll_set(ep, EP_TCP | lid, 0) != 0) { return 7; }
    if (sys_epoll_set(ep, EP_TCP | c, EPOLLIN | EPOLLOUT | EPOLLRDHUP) != 0) { return 8; }
    if (ev1(ep, EP_TCP | c) != 4) { return 9; }           # the client says nothing first: OUT alone
    var resp = "EPOLL-SOCK-OK";
    if (sys_sock_send(c, resp, strlen(resp)) != strlen(resp)) { return 10; }
    if (sys_epoll_set(ep, EP_TCP | c, EPOLLIN) != 0) { return 11; }
    if (ev1(ep, EP_TCP | c) != 1) { return 12; }          # its answer
    var buf = alloc(16);
    if (sys_sock_recv(c, buf, 16) != 4) { return 13; }
    if (sys_epoll_set(ep, EP_TCP | c, EPOLLRDHUP) != 0) { return 14; }
    var ev = alloc(16);
    if (sys_epoll_wait(ep, ev, 1, 30) != 0) { return 15; }        # it is still there
    var t0 = sys_uptime_us();                             # room to send, which nobody asked for, ends no idle
    var i = 0;
    while (i < 50) { if (syscall(SYS_EPOLL_WAIT, ep, ev, 1) != 0) { return 24; } i = i + 1; }
    if (sys_uptime_us() - t0 < 50000) { return 25; }
    if (sys_sock_send(c, "G", 1) != 1) { return 16; }
    if (ev1(ep, EP_TCP | c) != 0x2000) { return 17; }     # its FIN
    if (sys_sock_recv(c, buf, 16) != (0 - 1)) { return 18; }      # EOF
    if (sys_sock_close(c) != 0) { return 19; }
    if (sys_epoll_wait(ep, ev, 1, 0) != 0) { return 20; }         # a closed id reports nothing
    if (sys_epoll_set(ep, EP_TCP | c, EPOLLIN) != (0 - 1)) { return 21; }   # nor can it be watched
    var u = sys_udp_bind($port);
    if (u < 0) { return 22; }
    if (sys_epoll_set(ep, EP_TCP | u, EPOLLIN) != (0 - 1)) { return 23; }   # a UDP id is no TCP conn
    sys_sock_close(lid);
    return 0;
}
var r = main();
syscall(SYS_EXIT, r);
EOF
    cyrius build --agnos "$sbox/ews.cyr" "$sbox/ews" >/dev/null 2>&1
    timeout 90 "$mirshi" --net "$sbox/ews" >/dev/null 2>"$sbox/ews.err" &
    mp=$!
    rm -f "$sbox/got"
    set +e; timeout 60 python3 "$sbox/client.py" "$port" "$sbox/got"; wait "$mp"; src=$?; set -e
    if grep -q "EPOLL-SOCK-OK" "$sbox/got" 2>/dev/null && [ "$src" -eq 0 ] && ! grep -q ENOSYS "$sbox/ews.err"; then
        echo "OK: epoll_wait#21 sockets — EP_TCP | id: a waiting connection, output, input, the peer's FIN; a closed id and a UDP id are refused"
    else
        echo "FAIL: epoll_wait socket — got='$(head -c 40 "$sbox/got" 2>/dev/null)' srv_exit=$src err='$(grep ENOSYS "$sbox/ews.err")' (3-7=listener, 8-13=output / input, 14-18=FIN, 19-23=closed / UDP, 24-25=idle)" >&2
        fail=1
    fi

    # an echo server that waits without a limit for each byte: 400 round trips. Then 60 beside twelve processes that
    # never stop calling, which leave the loop no idle in which it would hear of a socket: they are done long before
    # those processes are (measured: under a second, and 15 s when the loop does not look while it is busy).
    sed 's/1000000/8000000/' "$sbox/tm_spin.cyr" > "$sbox/tm_spin8.cyr"
    cyrius build --agnos "$sbox/tm_spin8.cyr" "$sbox/tm_spin8" >/dev/null 2>&1
    cat > "$sbox/ping.py" <<'PY'
import socket, sys, time
port = int(sys.argv[1]); deadline = time.time() + 30
while time.time() < deadline:
    try:
        c = socket.create_connection(("127.0.0.1", port), timeout=2); break
    except OSError:
        time.sleep(0.1)
c.settimeout(20)
for i in range(int(sys.argv[2])):
    time.sleep(0.002)       # the server waits by now, so the byte has to end its wait
    c.sendall(b"x")
    if c.recv(1) != b"x": sys.exit(1)
    if i == 0: t0 = time.time()
if time.time() - t0 > float(sys.argv[3]): sys.exit(2)
c.close()
PY
    echoes() {   # echoes <spinners> <round trips> <seconds at most>
        local port mp src crc
        port="$(python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1]); s.close()')"
        cat > "$sbox/echo.cyr" <<EOF
include "lib/syscalls.cyr"
fn main(): i64 {
    var lid = sys_sock_listen($port); if (lid < 0) { return 1; }
    var ep = sys_epoll_create();
    var ev = alloc(16);
    if (sys_epoll_set(ep, EP_TCP | lid, EPOLLIN) != 0) { return 2; }
    if (sys_epoll_wait(ep, ev, 1, 0 - 1) != 1) { return 3; }
    var c = sys_sock_accept(lid); if (c < 0) { return 4; }
    if (sys_epoll_set(ep, EP_TCP | lid, 0) != 0) { return 5; }
    if (sys_epoll_set(ep, EP_TCP | c, EPOLLIN) != 0) { return 6; }
    var p = "$sbox/tm_spin8";
    var i = 0;
    while (i < $1) { if (sys_spawn_path(p, strlen(p)) < 0) { return 7; } i = i + 1; }
    var n = 0;
    while (1 == 1) {
        if (sys_epoll_wait(ep, ev, 1, 0 - 1) != 1) { return 8; }
        if (sys_sock_recv(c, ev, 1) != 1) { break; }
        if (sys_sock_send(c, ev, 1) != 1) { return 9; }
        n = n + 1;
    }
    if (n != $2) { return 10; }
    return 0;
}
var r = main();
syscall(SYS_EXIT, r);
EOF
        cyrius build --agnos "$sbox/echo.cyr" "$sbox/echo" >/dev/null 2>&1
        timeout 60 "$mirshi" --net "$sbox/echo" >/dev/null 2>&1 &
        mp=$!
        set +e; timeout 60 python3 "$sbox/ping.py" "$port" "$2" "$3"; crc=$?; wait "$mp"; src=$?; set -e
        if [ "$src" -eq 0 ] && [ "$crc" -eq 0 ]; then
            echo "OK: epoll_wait#21 sockets — an echo server, $2 waits without a limit, $1 busy processes beside it"
        else
            echo "FAIL: echo server beside $1 busy processes — srv_exit=$src client=$crc (2=too slow, 124=hung)" >&2; fail=1
        fi
    }
    echoes 0 400 50
    echoes 12 60 5
else
    echo "SKIP: epoll_wait socket sub-tests — python3 not available"
fi

if [ "$fail" -ne 0 ]; then echo "epoll_wait: FAILED" >&2; exit 1; fi
echo "OK: epoll_wait — timerfd + signalfd + socket readiness, untimed and timed"
