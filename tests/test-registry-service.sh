#!/bin/bash
###############################################################################
# Test: scripts/services/registry.sh, the LAN container registry (#348). Offline: a stub
# `registry` (Python: serves HTTPS /v2/ with the config's certificate) is packed as the
# developer-stack release with its .sha256, so nothing is fetched. VALARK_TEST_REGISTRY_BIN=
# <real registry binary> also runs a real push / read-only / pull round trip through the
# registry API (tests/lib/registry_client.py; no docker needed). Invariants:
#   - the program comes from the newest mirrored release (version-sorted), only after its
#     sha256 matches the .sha256 beside it; a mismatch is refused and nothing starts
#   - config.yml (mode 600): read-only unless VALARK_REGISTRY_WRITABLE=1, deletes off, TLS
#     from the local CA, the bind address and port, the image store
#   - start waits for /v2/ over TLS verified against the local CA; a second start launches
#     nothing; status prints the docker setup (certs.d) and stop ends it
#   - a stale pid is never reported as running or killed; a taken port and a registry that
#     dies right after answering both fail start
#   - nothing from the repo's .env leaks in (VAL_ARK_CONFIG points at an empty file)
###############################################################################
PASS=0; FAIL=0
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
pass() { PASS=$((PASS + 1)); }
fail() { echo "FAIL: $1" >&2; FAIL=$((FAIL + 1)); }
. "$ROOT/tests/lib/require-cmd.sh"; require_python3 "registry-service"; require_cmd openssl "registry-service"; require_cmd curl "registry-service"
. "$ROOT/tests/lib/ports.sh"
command -v sha256sum >/dev/null 2>&1 || sha256sum() { shasum -a 256 "$@"; }

case "$(uname -s)-$(uname -m)" in
    Linux-x86_64) ARCH=linux_amd64 ;; Linux-aarch64) ARCH=linux_arm64 ;;
    *) echo "registry-service: SKIP (upstream publishes Linux builds only)"; exit 0 ;;
esac

T="$(mktemp -d)"
cleanup() { stop_pids $(pgrep -f -- "$T/" 2>/dev/null); rm -rf "$T"; }
trap cleanup EXIT; trap_signals
: > "$T/none.env"

mkdir -p "$T/stub"
cat > "$T/stub/registry" <<'STUB'
#!/usr/bin/env python3
import os, re, ssl, sys, time
from http.server import BaseHTTPRequestHandler, HTTPServer
a = sys.argv[1:]
if a[:1] == ['--version']:
    print('registry github.com/distribution/distribution/v3 3.1.2'); sys.exit(0)
conf = open(a[1]).read()
def key(k): m = re.search(r'^\s*' + k + r':\s*(\S+)', conf, re.M); return m.group(1).strip('"') if m else ''
host, port = key('addr').rsplit(':', 1)
class H(BaseHTTPRequestHandler):
    def do_GET(self):
        # Content-Length, as the real registry sends: a newer OpenSSL (3.5) makes curl fail on a
        # body that ends with the connection and no TLS close_notify ("unexpected eof").
        self.send_response(200 if self.path == '/v2/' else 404); self.send_header('Content-Length', '2'); self.end_headers(); self.wfile.write(b'{}')
    def log_message(self, *x): pass
s = HTTPServer((host.strip('[]'), int(port)), H)
c = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER); c.load_cert_chain(key('certificate'), key('key'))
s.socket = c.wrap_socket(s.socket, server_side=True)
if os.environ.get('STUB_DIE'):
    s.timeout = 0.2; t = time.time()
    while time.time() - t < 1.2: s.handle_request()
    sys.exit(1)
s.serve_forever()
STUB
chmod +x "$T/stub/registry"
DS="$T/ds/containers/distribution/distribution"
for v in 3.0.9 3.1.2; do
    mkdir -p "$DS/v$v"; tar -C "$T/stub" -czf "$DS/v$v/registry_${v}_${ARCH}.tar.gz" registry
    ( cd "$DS/v$v" && sha256sum "registry_${v}_${ARCH}.tar.gz" > "registry_${v}_${ARCH}.tar.gz.sha256" )
done
REAL="${VALARK_TEST_REGISTRY_BIN:-}"

PORT=$(free_port)
run() { env VAL_ARK_CONFIG="$T/none.env" VAL_ARK_DATA="$T/data" VALARK_DEVSTACK_DIR="$T/ds" VALARK_REGISTRY_DIR="$T/reg" \
            VALARK_TLS_DIR="$T/tls" VALARK_BIND=127.0.0.1 VALARK_REGISTRY_PORT="$PORT" ${REAL:+VALARK_REGISTRY_BIN="$REAL"} \
            "$@" bash "$ROOT/scripts/services/registry.sh" "${CMD[@]}"; }
c() { CMD=("$@"); run > "$T/out" 2>&1; }
y() { grep -A2 "^ *$1:" "$T/reg/config.yml" | sed -n "s/^ *$2: *//p" | head -1; }

c start; rc=$?
if [ "$rc" -eq 0 ]; then pass; else
    # Diagnose: the config, the stub run by hand, and what curl sees.
    c config
    B=$(ls "$T"/reg/bin/*/registry 2>/dev/null | head -1)
    ( "$B" serve "$T/reg/config.yml" > "$T/diag.out" 2>&1 & echo $! > "$T/diag.pid" ); sleep 3
    D=$(curl -sS -o /dev/null -w '%{http_code}' --cacert "$T/tls/ca.crt" "https://127.0.0.1:$PORT/v2/" 2>&1)
    kill "$(cat "$T/diag.pid")" 2>/dev/null
    fail "start must succeed (rc=$rc): $(tr '\n' '|' < "$T/out") bin=$B; stub: $(head -c 600 "$T/diag.out" | tr '\n' '|'); curl: $D; addr: $(grep -E 'addr|certificate' "$T/reg/config.yml" | tr '\n' '|')"
fi
[ -n "$REAL" ] || { [ -x "$T/reg/bin/3.1.2/registry" ] && [ ! -e "$T/reg/bin/3.0.9" ] && pass || fail "the newest release (3.1.2) is unpacked: $(ls "$T/reg/bin" 2>/dev/null)"; }
PID=$(cat "$T/reg/registry.pid" 2>/dev/null)
[ -n "$PID" ] && kill -0 "$PID" 2>/dev/null && pass || fail "start must leave a live process in registry.pid"
curl -fsS -o /dev/null --cacert "$T/tls/ca.crt" "https://127.0.0.1:$PORT/v2/" && pass || fail "/v2/ must answer over TLS signed by the local CA"
[ "$(stat -c %a "$T/reg/config.yml" 2>/dev/null || stat -f %Lp "$T/reg/config.yml")" = 600 ] && [ "$(stat -c %a "$T/reg" 2>/dev/null || stat -f %Lp "$T/reg")" = 700 ] \
    && pass || fail "config.yml 600 and the service dir 700"
[ "$(y readonly enabled)" = true ] && [ "$(y delete enabled)" = false ] && pass || fail "read-only and no deletes by default"
grep -q "^  addr: \"127.0.0.1:$PORT\"$" "$T/reg/config.yml" && grep -q "^    certificate: $T/tls/server.crt$" "$T/reg/config.yml" \
    && grep -q "^    rootdirectory: $T/reg/data$" "$T/reg/config.yml" && pass || fail "addr, TLS from the local CA, the image store"

c start
[ "$(cat "$T/reg/registry.pid" 2>/dev/null)" = "$PID" ] && grep -q "already running" "$T/out" && pass || fail "a second start must not launch another"
c status; rc=$?
[ "$rc" -eq 0 ] && grep -q "read-only" "$T/out" && grep -q "/etc/docker/certs.d/127.0.0.1:$PORT" "$T/out" && grep -q "docker pull 127.0.0.1:$PORT/" "$T/out" \
    && grep -q loopback "$T/out" && pass || fail "status: read-only, the certs.d step, the pull command, the loopback note: $(cat "$T/out")"
FP=$(openssl x509 -noout -fingerprint -sha256 -in "$T/tls/ca.crt" | sed 's/^.*=//')
grep -qF "must print $FP" "$T/out" && pass || fail "status prints the CA's sha256 fingerprint to check"
[ "$(stat -c %a "$T/reg/http.secret" 2>/dev/null || stat -f %Lp "$T/reg/http.secret")" = 600 ] && SEC=$(cat "$T/reg/http.secret") && [ "${#SEC}" -ge 32 ] \
    && grep -q "^  secret: $SEC$" "$T/reg/config.yml" && pass || fail "a stable http.secret (600) is in the config"

# Writes only on loopback unless asked for the LAN too.
VALARK_REGISTRY_WRITABLE=1 VALARK_REGISTRY_BIND=0.0.0.0 c config >/dev/null
CMD=(start); run VALARK_REGISTRY_WRITABLE=1 VALARK_REGISTRY_BIND=0.0.0.0 > "$T/out" 2>&1; rc=$?
[ "$rc" -ne 0 ] && grep -q "only on a loopback bind" "$T/out" && pass || fail "writable on a LAN bind needs VALARK_REGISTRY_WRITABLE_LAN=1 (rc=$rc): $(cat "$T/out")"
c config >/dev/null

# A mode change in .env is applied by start (the loop's call): writable now, then back.
VALARK_REGISTRY_WRITABLE=1 c start
NP=$(cat "$T/reg/registry.pid" 2>/dev/null)
grep -q "mode or address changed (writable on 127.0.0.1:$PORT): restarting" "$T/out" && [ -n "$NP" ] && [ "$NP" != "$PID" ] && pass || fail "start applies writable by restarting: $(cat "$T/out")"
c status
grep -q "WRITABLE: pushes open" "$T/out" && grep -q "now asks for read-only" "$T/out" && pass || fail "status reports the running mode, and the pending change: $(cat "$T/out")"
c start
grep -q "mode or address changed (read-only on 127.0.0.1:$PORT): restarting" "$T/out" && pass || fail "start turns writes off again as soon as .env says so: $(cat "$T/out")"
PID=$(cat "$T/reg/registry.pid" 2>/dev/null)
[ "$(cat "$T/reg/http.secret")" = "$SEC" ] && pass || fail "the http.secret survives restarts"

if [ -n "$REAL" ]; then
    # The real registry: read-only refuses a push; writable accepts it; read-only again serves it.
    python3 "$ROOT/tests/lib/registry_client.py" push "https://127.0.0.1:$PORT" "$T/tls/ca.crt" ark/hello:1 > "$T/cl" 2>&1 \
        && fail "a read-only registry must refuse a push" || { grep -q 'upload start: 405' "$T/cl" && pass || fail "read-only push answer: $(cat "$T/cl")"; }
    VALARK_REGISTRY_WRITABLE=1 c start
    grep -q "WARNING: VALARK_REGISTRY_WRITABLE=1" "$T/out" && pass || fail "writable start warns"
    python3 "$ROOT/tests/lib/registry_client.py" push "https://127.0.0.1:$PORT" "$T/tls/ca.crt" ark/hello:1 > "$T/cl" 2>&1 && pass || fail "a writable registry takes a push: $(cat "$T/cl")"
    c start   # .env back to read-only: the loop's start applies it
    python3 "$ROOT/tests/lib/registry_client.py" push "https://127.0.0.1:$PORT" "$T/tls/ca.crt" ark/hello:2 > "$T/cl" 2>&1 \
        && fail "after writes are turned off a push must be refused" || pass
    python3 "$ROOT/tests/lib/registry_client.py" pull "https://127.0.0.1:$PORT" "$T/tls/ca.crt" ark/hello:1 > "$T/cl" 2>&1 && pass || fail "the image is served read-only, digests checked: $(cat "$T/cl")"
    PID=$(cat "$T/reg/registry.pid" 2>/dev/null)
else
    VALARK_REGISTRY_WRITABLE=1 c config
    [ "$(y readonly enabled)" = false ] && pass || fail "VALARK_REGISTRY_WRITABLE=1 turns read-only off"
    c config
fi

c stop
! kill -0 "$PID" 2>/dev/null && [ ! -f "$T/reg/registry.pid" ] && pass || fail "stop must end it and remove the pid file"
c status; [ $? -eq 1 ] && grep -q stopped "$T/out" && pass || fail "status after stop: stopped, exit 1"

# a stale pid naming some other live process: not running, never killed
sleep 300 & SPID=$!; echo "$SPID" > "$T/reg/registry.pid"
c status; [ $? -eq 1 ] && pass || fail "status must not call an unrelated pid the registry"
c stop; kill -0 "$SPID" 2>/dev/null && pass || fail "stop must never kill an unrelated process"
kill "$SPID" 2>/dev/null; wait "$SPID" 2>/dev/null

# the port already taken
python3 -c "import socket,sys,time; s=socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', int(sys.argv[1]))); s.listen(1); time.sleep(60)" "$PORT" &
HOG=$!; for _ in 1 2 3 4 5 6 7 8 9 10; do (exec 3<>"/dev/tcp/127.0.0.1/$PORT") 2>/dev/null && break; sleep 0.3; done
c start; rc=$?
[ "$rc" -ne 0 ] && grep -q "port $PORT is already in use" "$T/out" && pass || fail "a taken port must fail start (rc=$rc): $(cat "$T/out")"
kill "$HOG" 2>/dev/null; wait "$HOG" 2>/dev/null

if [ -z "$REAL" ]; then
    STUB_DIE=1 c start; rc=$?
    [ "$rc" -ne 0 ] && grep -q "failed to start" "$T/out" && [ ! -f "$T/reg/registry.pid" ] && pass || fail "a registry that dies after answering must fail start (rc=$rc): $(cat "$T/out")"
    # a newer release that cannot be checked never blocks the one already unpacked
    mkdir -p "$DS/v3.2.0"; tar -C "$T/stub" -czf "$DS/v3.2.0/registry_3.2.0_${ARCH}.tar.gz" registry   # no .sha256
    c start; rc=$?
    [ "$rc" -eq 0 ] && grep -q "no sha256 beside registry_3.2.0" "$T/out" && ps -o args= -p "$(cat "$T/reg/registry.pid")" | grep -q "bin/3.1.2/registry" \
        && pass || fail "an unchecked newer release falls back to 3.1.2 (rc=$rc): $(cat "$T/out")"
    c stop; rm -rf "$DS/v3.2.0"
    # a release whose sha256 does not match is refused, and nothing starts
    rm -rf "$T/reg/bin" "$DS/v3.0.9"; echo tampered >> "$DS/v3.1.2/registry_3.1.2_${ARCH}.tar.gz"
    c start; rc=$?
    [ "$rc" -ne 0 ] && grep -q "does not match its sha256" "$T/out" && [ ! -e "$T/reg/bin/3.1.2/registry" ] && pass || fail "a tampered release must be refused (rc=$rc): $(cat "$T/out")"
    rm -f "$DS/v3.1.2/registry_3.1.2_${ARCH}.tar.gz.sha256"; tar -C "$T/stub" -czf "$DS/v3.1.2/registry_3.1.2_${ARCH}.tar.gz" registry
    c start; rc=$?
    [ "$rc" -ne 0 ] && grep -q "no sha256 beside" "$T/out" && pass || fail "a release with no .sha256 must be refused (rc=$rc)"
    rm -rf "$T/ds"
    c start; rc=$?
    [ "$rc" -ne 0 ] && grep -q "not mirrored" "$T/out" && pass || fail "nothing mirrored: a clear failure (rc=$rc)"
fi

# An IPv6 loopback bind starts (the address is quoted in the YAML).
c stop
if python3 -c "import socket; s=socket.socket(socket.AF_INET6); s.bind(('::1', 0))" 2>/dev/null && [ -d "$T/ds" -o -n "$REAL" ]; then
    CMD=(start); run VALARK_REGISTRY_BIND=::1 > "$T/out" 2>&1; rc=$?
    [ "$rc" -eq 0 ] && grep -q '^  addr: "\[::1\]:' "$T/reg/config.yml" && pass || fail "an IPv6 bind must start (rc=$rc): $(cat "$T/out"; tail -3 "$T/reg/registry.log")"
    CMD=(stop); run VALARK_REGISTRY_BIND=::1 > /dev/null 2>&1
fi

bash -n "$ROOT/scripts/services/registry.sh" && pass || fail "registry.sh syntax"
echo "registry-service: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
