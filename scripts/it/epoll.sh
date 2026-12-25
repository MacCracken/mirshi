#!/usr/bin/env bash
# scripts/it/epoll.sh — epoll create / ctl / close gate (v1.7.0; the agnos 1.57.17 form since 1.14.0). agnos
# epoll#19/#20 are supervisor-emulated: epoll_create#19 hands out an opaque EPOLL_BASE+slot id backed by a
# per-child instance slot; epoll_ctl#20 edits its watch list — op 1 = watch for input (a fd of the 32-entry
# table or one of mirshi's event ids), op 2 = clear everything, op 3 = SET one target's whole interest, 0
# deleting it; close#6 frees the instance slot. This gate is the answers of those calls; readiness is
# epoll_wait.sh's. Needs the same-uid ptrace req.
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"; cd "$root"
cyrius build src/main.cyr build/mirshi >/dev/null
mirshi="$root/build/mirshi"
sbox="$(mktemp -d)"; trap 'rm -rf "$sbox"' EXIT
fail=0

cat > "$sbox/ep.cyr" <<'EOF'
include "lib/syscalls.cyr"
fn main(): i64 {
    # (1) create an epoll instance
    var ep = sys_epoll_create();
    if (ep < 0) { return 2; }
    if (sys_epoll_ctl(ep + 4, 1, 1) != (0 - 1)) { return 28; }     # one past the last instance
    # (2) op 1 takes every fd of the kernel's 32-entry table, open or not, and nothing past it: not a number that
    # is no fd, not the cyrius stdlib's own socket handle (bit 30), not EP_TCP | id (that is op 3's)
    var i = 0;
    while (i < 32) {
        if (sys_epoll_ctl(ep, 1, i) != 0) { return 3; }
        i = i + 1;
    }
    if (sys_epoll_ctl(ep, 1, 32) != (0 - 1)) { return 4; }
    if (sys_epoll_ctl(ep, 1, 100) != (0 - 1)) { return 5; }
    if (sys_epoll_ctl(ep, 1, 0 - 1) != (0 - 1)) { return 6; }
    if (sys_epoll_ctl(ep, 1, 0x40000000) != (0 - 1)) { return 7; }
    if (sys_epoll_ctl(ep, 1, EP_TCP) != (0 - 1)) { return 8; }
    if (sys_epoll_ctl(ep, 1, 5) != 0) { return 9; }                # again -> 0
    # (3) op 3 deletes one target, and -1 says there was nothing to delete
    if (sys_epoll_set(ep, 5, 0) != 0) { return 10; }
    if (sys_epoll_set(ep, 5, 0) != (0 - 1)) { return 11; }         # fd 5 had one entry, not two
    if (sys_epoll_set(ep, 6, 0) != 0) { return 12; }               # the others are untouched
    # (4) op 2 (target ignored) clears all of them
    if (sys_epoll_ctl(ep, 2, 0) != 0) { return 13; }
    if (sys_epoll_set(ep, 7, 0) != (0 - 1)) { return 14; }
    # (5) op 3 watches only what the kernel can: an open signalfd or timerfd, or a conn the caller owns
    var m = sigset_new(); sigset_add(m, 10);
    var sfd = sys_signalfd(0 - 1, m, 0); if (sfd < 0) { return 15; }
    var tfd = sys_timerfd_create(); if (tfd < 0) { return 16; }
    if (sys_epoll_set(ep, sfd, EPOLLIN) != 0) { return 17; }
    if (sys_epoll_set(ep, tfd, EPOLLIN) != 0) { return 18; }
    if (sys_epoll_set(ep, sfd + 1, EPOLLIN) != (0 - 1)) { return 19; }    # a signalfd id that is not open
    if (sys_epoll_set(ep, tfd + 1, EPOLLIN) != (0 - 1)) { return 20; }    # a timerfd id that is not open
    if (sys_epoll_set(ep, 0, EPOLLIN) != (0 - 1)) { return 21; }          # the console / a file: its read blocks
    if (sys_epoll_set(ep, ep, EPOLLIN) != (0 - 1)) { return 22; }         # an epoll instance
    if (sys_epoll_set(ep, EP_TCP, EPOLLIN) != (0 - 1)) { return 23; }     # no conn 0 (and no --net)
    if (sys_epoll_set(ep, EP_TCP | 8, EPOLLIN) != (0 - 1)) { return 24; }
    if (sys_epoll_set(ep, 0 - 1, EPOLLIN) != (0 - 1)) { return 25; }
    if (sys_epoll_set(ep, 0 - 1, 0) != (0 - 1)) { return 26; }
    # (6) an unknown op is 0, as the kernel falls through; a bad epfd is -1 for every op
    if (sys_epoll_ctl(ep, 9, 1) != 0) { return 27; }
    if (sys_epoll_ctl(999, 1, 1) != (0 - 1)) { return 28; }
    if (sys_epoll_set(999, sfd, EPOLLIN) != (0 - 1)) { return 29; }
    # (7) instance cap: EPOLL_SLOTS=4. We hold 1 (ep); 3 more -> OK; the 5th -> -1.
    var e2 = sys_epoll_create(); if (e2 < 0) { return 30; }
    var e3 = sys_epoll_create(); if (e3 < 0) { return 31; }
    var e4 = sys_epoll_create(); if (e4 < 0) { return 32; }
    if (sys_epoll_create() >= 0) { return 33; }                    # 5th instance -> full -> -1
    # (8) close frees an instance slot -> a new create succeeds (slot recycled, no leak), with no watches in it
    if (sys_epoll_set(e2, sfd, EPOLLIN) != 0) { return 34; }
    if (sys_close(e2) != 0) { return 35; }
    if (sys_epoll_ctl(e2, 1, 1) != (0 - 1)) { return 36; }         # closed
    var e5 = sys_epoll_create(); if (e5 < 0) { return 37; }
    if (sys_epoll_set(e5, sfd, 0) != (0 - 1)) { return 38; }
    if (sys_epoll_set(e5, 0, 0) != (0 - 1)) { return 38; }
    var ok = "EPOLL-OK\n";
    sys_write(1, ok, strlen(ok));
    return 0;
}
var r = main();
syscall(SYS_EXIT, r);
EOF
cyrius build --agnos "$sbox/ep.cyr" "$sbox/ep" >/dev/null 2>&1

set +e; out="$(timeout 25 "$mirshi" "$sbox/ep" 2>/dev/null </dev/null)"; rc=$?; set -e
if [ "$rc" -eq 0 ] && printf '%s' "$out" | grep -q "EPOLL-OK"; then
    echo "OK: epoll#19/#20 — op 1 on the 32-entry fd table, op 2 clear, op 3 SET / delete, unknown op 0 / bad epfd -1, instance cap, close recycle"
else
    echo "FAIL: epoll rc=$rc out='$(printf '%s' "$out" | tr '\n' '|')' (3-9=op 1, 10-14=delete / clear, 15-26=op 3's targets, 27-29=op / epfd, 30-33=inst-cap, 34-38=close-recycle)" >&2
    fail=1
fi

if [ "$fail" -ne 0 ]; then echo "epoll: FAILED" >&2; exit 1; fi
echo "OK: epoll — epoll_create#19 + epoll_ctl#20 + close#6 divert"
