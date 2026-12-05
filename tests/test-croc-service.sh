#!/bin/bash
###############################################################################
# Test: scripts/services/croc.sh, the LAN croc relay (#360). Offline: a stub `croc` (a tiny
# Python TCP listener that records its argv and CROC_PASS) is packed as the developer-stack
# release tarball, so nothing is fetched and no real relay runs. Invariants:
#   - the program comes from the newest croc release in the dev-stack mirror for this
#     platform (version-sorted, not name-sorted), unpacked once under the service's state dir
#   - start launches `croc relay --host <VALARK_BIND> --ports <ports>`, waits for the first
#     port, writes a pid file; a second start does not launch another
#   - a relay password is generated, kept in credentials.txt (mode 600), handed over in the
#     environment (never on argv), and survives a restart; VALARK_CROC_PASS overrides it
#   - status says running / stopped (exit 0 / 1) and warns when bound to loopback;
#     creds prints the client command with --relay and --pass
#   - stop ends the process and removes the pid file
#   - no mirrored croc: start fails with a clear message and starts nothing
###############################################################################
PASS=0; FAIL=0
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
pass() { PASS=$((PASS + 1)); }
fail() { echo "FAIL: $1" >&2; FAIL=$((FAIL + 1)); }
. "$ROOT/tests/lib/require-cmd.sh"; require_python3 "croc-service"
. "$ROOT/tests/lib/ports.sh"

case "$(uname -s)-$(uname -m)" in
    Linux-x86_64) REL=Linux-64bit ;; Linux-aarch64) REL=Linux-ARM64 ;; Darwin-arm64) REL=macOS-ARM64 ;;
    *) echo "croc-service: SKIP (no croc build for this platform)"; exit 0 ;;
esac

T="$(mktemp -d)"
cleanup() { [ -f "$T/croc/croc.pid" ] && stop_pids "$(cat "$T/croc/croc.pid")"; rm -rf "$T"; }
trap cleanup EXIT; trap_signals

# The stub: listens on the first --ports port and records how it was started.
mkdir -p "$T/stub"
cat > "$T/stub/croc" <<'STUB'
#!/usr/bin/env python3
import os, socket, sys, time
args = sys.argv[1:]
log = os.environ.get('STUB_LOG')
if log:
    with open(log, 'a') as f:
        f.write('ARGV ' + ' '.join(args) + '\nPASS ' + os.environ.get('CROC_PASS', '') + '\n')
port = int(args[args.index('--ports') + 1].split(',')[0])
host = args[args.index('--host') + 1] or '0.0.0.0'
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind((host, port)); s.listen(8)
while True:
    c, _ = s.accept(); c.close()
STUB
chmod +x "$T/stub/croc"
DS="$T/ds/storage/schollz/croc"
for v in v11.9.0 v11.10.0; do
    mkdir -p "$DS/$v"; tar -czf "$DS/$v/croc_${v}_${REL}.tar.gz" -C "$T/stub" croc
done
echo "not this one" > "$DS/v11.10.0/croc_v11.10.0_Windows-64bit.zip"

P1=$(free_port); PORTS="$P1,$(free_port),$(free_port)"
run() { env VAL_ARK_DATA="$T/data" VALARK_DEVSTACK_DIR="$T/ds" VALARK_CROC_DIR="$T/croc" VALARK_BIND=127.0.0.1 \
            VALARK_CROC_PORTS="$PORTS" STUB_LOG="$T/stub.log" "$@" bash "$ROOT/scripts/services/croc.sh" "${CMD[@]}"; }
c() { CMD=("$@"); run > "$T/out" 2>&1; }

c start; rc=$?
[ "$rc" -eq 0 ] && pass || { fail "start must succeed (rc=$rc)"; cat "$T/out" >&2; }
[ -x "$T/croc/bin/v11.10.0/croc" ] && [ ! -e "$T/croc/bin/v11.9.0" ] && pass || fail "the newest release (v11.10.0, by version not name) is unpacked: $(ls "$T/croc/bin" 2>/dev/null)"
PID=$(cat "$T/croc/croc.pid" 2>/dev/null)
[ -n "$PID" ] && kill -0 "$PID" 2>/dev/null && pass || fail "start must leave a live process in croc.pid"
(exec 3<>"/dev/tcp/127.0.0.1/$P1") 2>/dev/null && pass || fail "the relay's first port must accept connections"
grep -qx "ARGV relay --host 127.0.0.1 --ports $PORTS" "$T/stub.log" && pass || fail "relay argv: $(grep ARGV "$T/stub.log")"
[ "$(stat -c %a "$T/croc/credentials.txt" 2>/dev/null || stat -f %Lp "$T/croc/credentials.txt")" = 600 ] && pass || fail "credentials.txt must be mode 600"
PW=$(sed -n "s/^CROC_PASS_SAVED='\(.*\)'$/\1/p" "$T/croc/credentials.txt")
[ "${#PW}" -ge 16 ] && grep -qx "PASS $PW" "$T/stub.log" && pass || fail "a generated password (>=16 chars) reaches the relay as CROC_PASS"
! grep -q -- "$PW" <(ps -o args= -p "$PID" 2>/dev/null) && ! grep "^ARGV" "$T/stub.log" | grep -q -- "$PW" && pass || fail "the password must not be on the command line"

c start
[ "$(grep -c '^ARGV' "$T/stub.log")" -eq 1 ] && grep -q "already running" "$T/out" && pass || fail "a second start must not launch another relay"
c status; rc=$?
[ "$rc" -eq 0 ] && grep -q "running" "$T/out" && grep -q "loopback" "$T/out" && pass || fail "status: running, with the loopback warning (rc=$rc): $(cat "$T/out")"
c creds
grep -qF -- "--relay " "$T/out" && grep -qF -- ":$P1 --pass $PW send" "$T/out" && pass || fail "creds must print the client command: $(cat "$T/out")"

c restart
NPID=$(cat "$T/croc/croc.pid" 2>/dev/null)
[ -n "$NPID" ] && [ "$NPID" != "$PID" ] && ! kill -0 "$PID" 2>/dev/null && pass || fail "restart must replace the process"
[ "$(sed -n "s/^CROC_PASS_SAVED='\(.*\)'$/\1/p" "$T/croc/credentials.txt")" = "$PW" ] && [ "$(grep '^PASS' "$T/stub.log" | sort -u | wc -l)" -eq 1 ] \
    && pass || fail "the password must survive a restart"

c stop
! kill -0 "$NPID" 2>/dev/null && [ ! -f "$T/croc/croc.pid" ] && pass || fail "stop must end the relay and remove croc.pid"
c status; [ $? -eq 1 ] && grep -q "stopped" "$T/out" && pass || fail "status after stop: stopped, exit 1"

VALARK_CROC_PASS=fromenv123 c start; c stop
[ "$(grep '^PASS' "$T/stub.log" | tail -1)" = "PASS fromenv123" ] && pass || fail "VALARK_CROC_PASS must override the saved password"

# nothing mirrored: a clear failure, nothing started
rm -rf "$T/ds" "$T/croc/bin"; : > "$T/stub.log"
c start; rc=$?
[ "$rc" -ne 0 ] && grep -q "not mirrored" "$T/out" && [ ! -s "$T/stub.log" ] && [ ! -f "$T/croc/croc.pid" ] && pass || fail "no croc mirrored: start must fail clearly and start nothing (rc=$rc): $(cat "$T/out")"

bash -n "$ROOT/scripts/services/croc.sh" && pass || fail "croc.sh syntax"

echo "croc-service: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
