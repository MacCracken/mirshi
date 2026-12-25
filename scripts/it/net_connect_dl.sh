#!/usr/bin/env bash
# scripts/it/net_connect_dl.sh — sock_connect#47's own deadline (v1.14.0, agnos 1.57.18) and what the cyrius
# stdlib builds on it. With SC_TIMED (bit 32 of the third argument) a4 is the caller's timeout in ms: > 0 bounds the
# wait, 0 does not wait at all — the id comes back with the SYN out, and epoll_wait#21 on EP_TCP | id says how it
# ended (EPOLLOUT connected; EPOLLERR | EPOLLHUP refused).
#   (1) by the raw calls, against a listener, a closed port, and a listener whose queue is full, which drops the SYN
#       (a connect that neither succeeds nor fails);
#   (2) by the stdlib: net_connect_nb and fd_wait_ready, which ask power_source#114 first and take the kernel's
#       epoll path only when it answers; sys_chdir, sys_getcwd and sys_fsync, which ask the same. No ENOSYS line.
# Needs python3 + the same-uid ptrace requirement.
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"; cd "$root"
command -v python3 >/dev/null || { echo "SKIP: net_connect_dl — python3 not available"; exit 0; }
cyrius build src/main.cyr build/mirshi >/dev/null
mirshi="$root/build/mirshi"
sbox="$(mktemp -d)"
srv=""
trap 'if [ -n "$srv" ]; then kill "$srv" 2>/dev/null || true; fi; rm -rf "$sbox"' EXIT
fail=0

# Three ports: an echo server; one nothing listens on; one that listens with a full accept queue. Linux drops a SYN
# for a full queue, so a connect to it stays on its way. The server prints them once all are ready.
python3 - "$sbox/ports" <<'PY' &
import os, socket, sys, threading
e = socket.socket(); e.bind(("127.0.0.1", 0)); e.listen(8)
free = socket.socket(); free.bind(("127.0.0.1", 0))          # bound, never listening: refused
full = socket.socket(); full.bind(("127.0.0.1", 0)); full.listen(0)
held = []
while True:                                                  # fill the queue until a connect no longer completes
    c = socket.socket(); c.settimeout(0.5)
    try:
        c.connect(full.getsockname()); held.append(c)
    except OSError:
        break
with open(sys.argv[1] + ".tmp", "w") as f:
    f.write("%d %d %d\n" % tuple(s.getsockname()[1] for s in (e, free, full)))
os.rename(sys.argv[1] + ".tmp", sys.argv[1])
def serve(c):
    while True:
        b = c.recv(64)
        if not b: break
        c.sendall(b)
    c.close()
while True:
    c, _ = e.accept()
    threading.Thread(target=serve, args=(c,), daemon=True).start()
PY
srv=$!
for _ in $(seq 1 150); do [ -f "$sbox/ports" ] && break; sleep 0.1; done
[ -f "$sbox/ports" ] || { echo "FAIL: test server never came up" >&2; exit 1; }
read -r open closed full < "$sbox/ports"

# ---- (1) the raw calls ------------------------------------------------------------------------
cat > "$sbox/raw.cyr" <<EOF
include "lib/syscalls.cyr"
var LO = 0x7F000001;
# one wait of at most ms for conn c's events (interest OUT): the mask, or 0
fn out_ev(ep, c, ms): i64 {
    if (sys_epoll_set(ep, EP_TCP | c, EPOLLOUT) != 0) { return 0 - 1; }
    var ev[16];
    var n = sys_epoll_wait(ep, &ev, 1, ms);
    sys_epoll_set(ep, EP_TCP | c, 0);
    if (n != 1) { return n; }
    return load32(&ev);
}
fn main(): i64 {
    var ep = sys_epoll_create(); if (ep < 0) { return 2; }
    var buf = alloc(16);
    # (a) a listener, not waiting
    var c = sys_sock_connect_dl(LO, $open, 0, 0);
    if (c < 0) { return 3; }
    if (out_ev(ep, c, 20000) != 4) { return 4; }                              # connected: OUT alone
    if (syscall(106, c) != ((LO << 16) | $open)) { return 5; }                # sock_peer
    if (sys_sock_send(c, "ping", 4) != 4) { return 6; }
    if (sys_epoll_set(ep, EP_TCP | c, EPOLLIN) != 0) { return 7; }
    if (sys_epoll_wait(ep, buf, 1, 20000) != 1) { return 8; }
    if (sys_sock_recv(c, buf, 16) != 4) { return 9; }
    if (sys_sock_close(c) != 0) { return 10; }
    if (sys_sock_recv(c, buf, 16) != (0 - 1)) { return 35; }                  # a closed id is no connect on its way
    if (syscall(106, c) != (0 - 1)) { return 36; }
    # (b) a listener, with room to wait; and a connect that is used at once, no epoll between
    c = sys_sock_connect_dl(LO, $open, 0, 5000);
    if (c < 0) { return 11; }
    if (sys_sock_send(c, "ping", 4) != 4) { return 12; }
    if (sys_sock_close(c) != 0) { return 13; }
    # (c) refused: with a wait it is -1; without one the id comes back and epoll says ERR | HUP
    if (sys_sock_connect_dl(LO, $closed, 0, 5000) != (0 - 1)) { return 14; }
    c = sys_sock_connect_dl(LO, $closed, 0, 0);
    if (c < 0) { return 15; }
    if (out_ev(ep, c, 20000) != 24) { return 16; }
    if (sys_sock_send(c, "x", 1) != (0 - 1)) { return 17; }
    if (sys_sock_recv(c, buf, 16) != (0 - 1)) { return 18; }                  # EOF
    if (syscall(106, c) != (0 - 1)) { return 19; }                            # no peer
    if (out_ev(ep, c, 0) != 24) { return 20; }                                # still dead
    if (sys_sock_close(c) != 0) { return 21; }                                # its slot is held until it is closed
    # (d) a connect that goes nowhere: 300 ms are 300 ms, not the ~8 s ceiling, and the slot is released
    var i = 0;
    while (i < 9) {                                                           # one more than the 8 slots
        var t0 = sys_uptime_us();
        if (sys_sock_connect_dl(LO, $full, 0, 300) != (0 - 1)) { return 22; }
        var d = sys_uptime_us() - t0;
        if (d < 300000) { return 23; }
        if (d > 6000000) { return 24; }
        i = i + 1;
    }
    # ...and one that is not waited for: no event, no bytes, nothing to send on, but a peer it dials
    c = sys_sock_connect_dl(LO, $full, 0, 0);
    if (c < 0) { return 25; }
    if (out_ev(ep, c, 100) != 0) { return 26; }
    if (sys_sock_send(c, "x", 1) != (0 - 1)) { return 27; }
    if (sys_sock_recv(c, buf, 16) != 0) { return 28; }                        # nothing yet
    if (syscall(106, c) != ((LO << 16) | $full)) { return 29; }
    if (sys_sock_close(c) != 0) { return 30; }
    if (sys_sock_close(c) != (0 - 1)) { return 31; }
    # (e) the egress policy and the port check come first, as for any connect
    if (sys_sock_connect_dl(0x0A000001, 80, 0, 0) != (0 - 1)) { return 32; }
    if (sys_sock_connect_dl(LO, 0, 0, 0) != (0 - 1)) { return 33; }
    if (sys_sock_connect_dl(LO, 65536, 0, 0) != (0 - 1)) { return 34; }
    var ok = "RAW-OK\n";
    sys_write(1, ok, strlen(ok));
    return 0;
}
var r = main();
syscall(SYS_EXIT, r);
EOF
cyrius build --agnos "$sbox/raw.cyr" "$sbox/raw" >/dev/null 2>&1
set +e; out="$(timeout 120 "$mirshi" --net-allow "127.0.0.1/32" "$sbox/raw" 2>"$sbox/raw.err")"; rc=$?; set -e
if [ "$rc" -eq 0 ] && printf '%s' "$out" | grep -q "RAW-OK" && ! grep -q ENOSYS "$sbox/raw.err"; then
    echo "OK: sock_connect#47 timed — connected / refused / going nowhere, waited for and not; the slot released or held as the kernel does"
else
    echo "FAIL: raw connect rc=$rc out='$out' err='$(grep ENOSYS "$sbox/raw.err")' (3-10,35-36=no wait, 11-13=with a wait, 14-21=refused, 22-31=going nowhere, 32-34=policy / port)" >&2
    fail=1
fi

# ---- (2) the stdlib's own path ----------------------------------------------------------------
mkdir "$sbox/dir"
cat > "$sbox/std.cyr" <<EOF
include "lib/syscalls.cyr"
include "lib/net.cyr"
fn main(): i64 {
    if (sys_power_source() < 0) { return 2; }                                 # 1.57.18 or later: its answers are here
    var lo = INADDR_LOOPBACK();
    var t1, fd = tcp_socket();
    if (is_err_result(t1) == 1) { return 3; }
    if (net_connect_nb(fd, lo, $open, 20000) != 0) { return 4; }
    if (fd_wait_ready(fd, 0, 30) != 0) { return 5; }                          # nothing to read yet
    if (fd_wait_ready(fd, 1, 20000) != 1) { return 6; }                       # room to write
    if (sys_write(fd, "ping", 4) != 4) { return 7; }
    if (fd_wait_ready(fd, 0, 20000) != 1) { return 8; }                       # the echo
    var buf[8];
    if (sys_read(fd, &buf, 8) != 4) { return 9; }
    sys_close(fd);
    var t2, fr = tcp_socket();
    if (net_connect_nb(fr, lo, $closed, 20000) != _NET_CONN_NB_ERR) { return 10; }
    sys_close(fr);
    var t3, ff = tcp_socket();
    if (net_connect_nb(ff, lo, $full, 300) != _NET_CONN_NB_TIMEOUT) { return 11; }   # told apart from a refusal
    sys_close(ff);
    # the working directory, which the stdlib refuses (-38) on a kernel without #114
    var d = "$sbox/dir";
    if (sys_chdir(d) != 0) { return 12; }
    var cwd[256];
    if (sys_getcwd(&cwd, 256) < 1) { return 13; }
    if (streq(&cwd, d) != 1) { return 14; }
    if (sys_fsync(31) != (0 - 1)) { return 15; }                              # no such fd; the older path syncs it all: 0
    var ok = "STDLIB-OK\n";
    sys_write(1, ok, strlen(ok));
    return 0;
}
var r = main();
syscall(SYS_EXIT, r);
EOF
if ! cyrius build --agnos "$sbox/std.cyr" "$sbox/std" >"$sbox/std.log" 2>&1; then cat "$sbox/std.log" >&2; fi
set +e; out="$(timeout 120 "$mirshi" --net-allow "127.0.0.1/32" "$sbox/std" 2>"$sbox/std.err")"; rc=$?; set -e
if [ "$rc" -eq 0 ] && printf '%s' "$out" | grep -q "STDLIB-OK" && ! grep -q ENOSYS "$sbox/std.err"; then
    echo "OK: the stdlib — net_connect_nb (connected, refused, timed out), fd_wait_ready, sys_chdir + sys_getcwd, sys_fsync, no ENOSYS line"
else
    echo "FAIL: stdlib rc=$rc out='$out' err='$(grep ENOSYS "$sbox/std.err")' (2=#114, 3-9=connected, 10=refused, 11=timed out, 12-14=cwd, 15=fsync)" >&2
    fail=1
fi

if [ "$fail" -ne 0 ]; then echo "net_connect_dl: FAILED" >&2; exit 1; fi
echo "OK: net_connect_dl — sock_connect#47's deadline + power_source#114, raw and through the stdlib"
