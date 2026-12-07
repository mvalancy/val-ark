#!/bin/bash
###############################################################################
# Test: scripts/services/headscale.sh, the Tailscale control server on the Ark (#350).
# Offline: a stub `headscale` (Python: serves HTTPS /health with the config's cert, and
# answers `users list/create` and `preauthkeys create` from a small JSON file) stands in
# for the dev-stack mirror. VALARK_TEST_HEADSCALE_BIN=<real binary> runs the same checks
# against real headscale. Invariants:
#   - the program comes from the newest mirrored release for this platform (version-sorted)
#   - config.yaml (mode 600) is offline by design: built-in DERP on, no public DERP map,
#     update checks off, TLS from the local CA; server_url is https on the LAN address,
#     or VALARK_HEADSCALE_URL (which must be https)
#   - start waits for /health over TLS verified against the local CA, writes a pid file;
#     a second start launches nothing
#   - authkey makes the user once and prints `tailscale up --login-server <url> --auth-key`
#   - a stale pid is never reported as running or killed; a taken port and a server that
#     dies right after answering both fail start
#   - stop ends it; status says running/stopped (exit 0/1)
#   - the default bind (all interfaces) takes the LAN IP, also on macOS (no `ip`), keeps it
#     across a DHCP change, and refuses to start with no LAN address rather than use loopback
#   - the version is pinned on first start; `upgrade` moves it and backs up the database
#   - the state dir is 700, the socket is in a private /tmp dir, one per state dir
#   - nothing from the repo's .env leaks in (VAL_ARK_CONFIG points at an empty file)
###############################################################################
PASS=0; FAIL=0
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
pass() { PASS=$((PASS + 1)); }
fail() { echo "FAIL: $1" >&2; FAIL=$((FAIL + 1)); }
. "$ROOT/tests/lib/require-cmd.sh"; require_python3 "headscale-service"
. "$ROOT/tests/lib/ports.sh"
require_cmd openssl "headscale-service"; require_cmd curl "headscale-service"

case "$(uname -s)-$(uname -m)" in
    Linux-x86_64) REL=linux_amd64 ;; Linux-aarch64) REL=linux_arm64 ;; Darwin-arm64) REL=darwin_arm64 ;;
    *) echo "headscale-service: SKIP (no headscale build for this platform)"; exit 0 ;;
esac

T="$(mktemp -d)"
# Stop anything started from this test's tree, whatever the pid file says by then.
cleanup() { stop_pids $(pgrep -f -- "$T/" 2>/dev/null); rm -rf "$T"; }
trap cleanup EXIT; trap_signals

mkdir -p "$T/stub"
cat > "$T/stub/headscale" <<'STUB'
#!/usr/bin/env python3
import json, os, re, ssl, sys, time
from http.server import BaseHTTPRequestHandler, HTTPServer
a = sys.argv[1:]
cfg = a[a.index('-c') + 1] if '-c' in a else ''
rest = [x for i, x in enumerate(a) if x != '-c' and (i == 0 or a[i - 1] != '-c')]
conf = open(cfg).read() if cfg else ''
def key(k): m = re.search(r'^\s*' + k + r':\s*(\S+)', conf, re.M); return m.group(1).strip('"') if m else ''
db = os.path.join(os.path.dirname(cfg) or '.', 'stub-db.json')
st = json.load(open(db)) if os.path.exists(db) else {'users': [], 'creates': 0}
log = os.environ.get('STUB_LOG')
if log:
    with open(log, 'a') as f: f.write('ARGV ' + ' '.join(rest) + '\n')
if rest[:1] == ['version']:
    # A private copy lives in bin/<version>/; STUB_SAYS overrides (a mislabelled mirror).
    m = re.search(r'/bin/([0-9][0-9.]*)/headscale$', os.path.abspath(sys.argv[0]))
    print('headscale version v' + os.environ.get('STUB_SAYS', m.group(1) if m else '0.29.7')); sys.exit(0)
if rest[:1] == ['serve']:
    host, port = key('listen_addr').rsplit(':', 1)
    class H(BaseHTTPRequestHandler):
        def do_GET(self):
            b = b'{"status":"pass"}' if self.path == '/health' else b'{}'
            # Content-Length, as real headscale sends (curl + OpenSSL 3.5 fail on a body that ends
            # with the connection and no TLS close_notify).
            self.send_response(200); self.send_header('Content-Length', str(len(b))); self.end_headers(); self.wfile.write(b)
        def log_message(self, *x): pass
    s = HTTPServer((host.strip('[]'), int(port)), H)
    c = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER); c.load_cert_chain(key('tls_cert_path'), key('tls_key_path'))
    s.socket = c.wrap_socket(s.socket, server_side=True)
    if os.environ.get('STUB_DIE'):
        s.timeout = 0.2; t = time.time()
        while time.time() - t < 1.2: s.handle_request()
        sys.exit(1)
    s.serve_forever()
if rest[:2] == ['users', 'list']:
    print(json.dumps([{'id': i + 1, 'name': n} for i, n in enumerate(st['users'])], indent=2)); sys.exit(0)
if rest[:2] == ['users', 'create']:
    st['users'].append(rest[2]); st['creates'] += 1; json.dump(st, open(db, 'w')); print('User created'); sys.exit(0)
if rest[:2] == ['preauthkeys', 'create']:
    print('hskey-auth-user%s-0123456789abcdef' % rest[rest.index('--user') + 1]); sys.exit(0)
sys.exit(2)
STUB
chmod +x "$T/stub/headscale"
DS="$T/ds/cloud/juanfont/headscale"
for v in 0.9.0 0.29.7; do
    mkdir -p "$DS/v$v"; cp "$T/stub/headscale" "$DS/v$v/headscale_${v}_${REL}"
done
cp "$T/stub/headscale" "$DS/v0.29.7/headscale_0.29.7_windows_amd64.exe"
[ -n "${VALARK_TEST_HEADSCALE_BIN:-}" ] && REALBIN="$VALARK_TEST_HEADSCALE_BIN" || REALBIN=""

free_udp_port() { python3 -c "import socket; s=socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.bind(('127.0.0.1', 0)); print(s.getsockname()[1])"; }
PORT=$(free_port); STUN=$(free_udp_port); MET=$(free_port); GRPC=$(free_port)
: > "$T/none.env"
run() { env VAL_ARK_CONFIG="$T/none.env" VAL_ARK_DATA="$T/data" VALARK_TOOLS_DIR="$T/tools" VALARK_DEVSTACK_DIR="$T/ds" VALARK_HEADSCALE_DIR="$T/hs" VALARK_TLS_DIR="$T/tls" \
            VALARK_BIND=127.0.0.1 VALARK_HEADSCALE_PORT="$PORT" VALARK_HEADSCALE_STUN_PORT="$STUN" \
            VALARK_HEADSCALE_METRICS_PORT="$MET" VALARK_HEADSCALE_GRPC_PORT="$GRPC" STUB_LOG="$T/stub.log" \
            ${REALBIN:+VALARK_HEADSCALE_BIN="$REALBIN"} "$@" bash "$ROOT/scripts/services/headscale.sh" "${CMD[@]}"; }
c() { CMD=("$@"); run > "$T/out" 2>&1; }
y() { sed -n "s/^ *$1: *//p" "$T/hs/config.yaml" | head -1 | tr -d '"'; }

c start; rc=$?
! grep -q "No such file" "$T/out" && pass || fail "a first start must print no stray errors: $(cat "$T/out")"
[ "$rc" -eq 0 ] && pass || { fail "start must succeed (rc=$rc)"; cat "$T/out" "$T/hs/headscale.log" >&2; }
if [ -z "$REALBIN" ]; then
    [ -x "$T/hs/bin/0.29.7/headscale" ] && [ ! -e "$T/hs/bin/0.9.0" ] && pass || fail "the newest release (0.29.7, by version) is copied in: $(ls "$T/hs/bin" 2>/dev/null)"
fi
PID=$(cat "$T/hs/headscale.pid" 2>/dev/null)
[ -n "$PID" ] && kill -0 "$PID" 2>/dev/null && pass || fail "start must leave a live process in headscale.pid"
curl -fsS --cacert "$T/tls/ca.crt" "https://127.0.0.1:$PORT/health" 2>/dev/null | grep -q pass && pass || fail "/health must answer over TLS signed by the local CA"
[ "$(stat -c %a "$T/hs/config.yaml" 2>/dev/null || stat -f %Lp "$T/hs/config.yaml")" = 600 ] && pass || fail "config.yaml must be mode 600"
[ "$(y server_url)" = "https://127.0.0.1:$PORT" ] && [ "$(y listen_addr)" = "127.0.0.1:$PORT" ] && pass || fail "server_url / listen_addr: $(y server_url) $(y listen_addr)"
grep -q '^  urls: \[\]$' "$T/hs/config.yaml" && grep -q '^    enabled: true$' "$T/hs/config.yaml" \
    && [ "$(y disable_check_updates)" = true ] && [ "$(y auto_update_enabled)" = false ] && pass \
    || fail "offline: built-in DERP on, no public DERP map, no update checks"
[ "$(y tls_cert_path)" = "$T/tls/server.crt" ] && [ "$(y stun_listen_addr)" = "127.0.0.1:$STUN" ] \
    && [ "$(y metrics_listen_addr)" = "127.0.0.1:$MET" ] && pass || fail "TLS from the local CA; STUN on the bind; metrics on loopback"
grep -q "^    ipv4: 127.0.0.1$" "$T/hs/config.yaml" && pass || fail "bound to one address, the DERP relay advertises that address"
grep -q "^    path: $T/hs/db.sqlite$" "$T/hs/config.yaml" && pass || fail "the database lives in the service's state dir"

c start
[ "$(cat "$T/hs/headscale.pid" 2>/dev/null)" = "$PID" ] && grep -q "already running" "$T/out" \
    && { [ -n "$REALBIN" ] || [ "$(grep -c '^ARGV serve' "$T/stub.log")" -eq 1 ]; } && pass || fail "a second start must not launch another"
c status; rc=$?
[ "$rc" -eq 0 ] && grep -q "running" "$T/out" && grep -q loopback "$T/out" && pass || fail "status: running + loopback note (rc=$rc): $(cat "$T/out")"

c authkey; rc=$?
KEY=$(sed -n '2s/^  \([^ ]*\)$/\1/p' "$T/out")   # the key line, on its own
[ "$rc" -eq 0 ] && [ -n "$KEY" ] && grep -qF -- "tailscale up --login-server https://127.0.0.1:$PORT --auth-key $KEY" "$T/out" && pass \
    || fail "authkey must print the tailscale up command (rc=$rc): $(cat "$T/out")"
c authkey
if [ -z "$REALBIN" ]; then
    [ "$(python3 -c "import json;print(json.load(open('$T/hs/stub-db.json'))['creates'])")" = 1 ] && pass || fail "authkey must create the user only once"
fi
c authkey 'Bad User'; [ $? -ne 0 ] && grep -q "user names" "$T/out" && pass || fail "a bad user name must be refused"
cp "$T/hs/server_url" "$T/url.keep"; echo "https://10.0.0.9:$PORT" > "$T/hs/server_url"
c status
grep -q "10.0.0.9 is no longer this box's address" "$T/out" && pass || fail "status must warn when the saved login URL's IP is not this box's: $(cat "$T/out")"
mv "$T/url.keep" "$T/hs/server_url"; c status
! grep -q "no longer this box" "$T/out" && pass || fail "no warning for the box's own address"
c authkey 'a.b'; [ $? -ne 0 ] && grep -q "user names" "$T/out" && pass || fail "a user name with a dot must be refused"
[ "$(stat -c %a "$T/hs" 2>/dev/null || stat -f %Lp "$T/hs")" = 700 ] && pass || fail "the state dir must be mode 700"
SOCK=$(y unix_socket)
case "$SOCK" in /tmp/valark-headscale-"$(id -u)"/*.sock) pass ;; *) fail "the socket must be in the private /tmp dir: $SOCK" ;; esac
[ "$(stat -c %a "$(dirname "$SOCK")" 2>/dev/null || stat -f %Lp "$(dirname "$SOCK")")" = 700 ] && pass || fail "the socket dir must be mode 700"
grep -A1 '^logtail:' "$T/hs/config.yaml" | grep -q 'enabled: false' && pass || fail "log upload (logtail) must be off"

if [ -z "$REALBIN" ]; then
    [ "$(cat "$T/hs/version")" = 0.29.7 ] && pass || fail "the first version used is pinned"
    mkdir -p "$DS/v0.30.0"; cp "$T/stub/headscale" "$DS/v0.30.0/headscale_0.30.0_${REL}"
    c restart
    [ ! -e "$T/hs/bin/0.30.0" ] && [ "$(cat "$T/hs/version")" = 0.29.7 ] && pass || fail "a newer mirrored release must not be used without upgrade"
    echo db > "$T/hs/db.sqlite"
    c upgrade; rc=$?
    PID=$(cat "$T/hs/headscale.pid" 2>/dev/null)
    [ "$rc" -eq 0 ] && [ "$(cat "$T/hs/version")" = 0.30.0 ] && [ -x "$T/hs/bin/0.30.0/headscale" ] && [ -f "$T/hs/db.sqlite.before-0.30.0" ] \
        && [ -n "$PID" ] && kill -0 "$PID" 2>/dev/null && pass || fail "upgrade pins the newest, backs up the database and restarts (rc=$rc): $(cat "$T/out")"
    rm -f "$T/hs/db.sqlite"
fi

c stop
! kill -0 "$PID" 2>/dev/null && [ ! -f "$T/hs/headscale.pid" ] && pass || fail "stop must end it and remove the pid file"
c status; [ $? -eq 1 ] && grep -q stopped "$T/out" && pass || fail "status after stop: stopped, exit 1"

VALARK_HEADSCALE_URL=http://ark.example:8444 c start; rc=$?
[ "$rc" -ne 0 ] && grep -q "https://" "$T/out" && [ ! -f "$T/hs/headscale.pid" ] && pass || fail "an http:// VALARK_HEADSCALE_URL must be refused (rc=$rc)"
VALARK_HEADSCALE_URL=https://ark.example:8444/ c config >/dev/null
[ "$(y server_url)" = "https://ark.example:8444" ] && pass || fail "VALARK_HEADSCALE_URL sets server_url: $(y server_url)"

# a stale pid naming some other live process: not running, never killed
sleep 300 & SPID=$!; echo "$SPID" > "$T/hs/headscale.pid"
c status; [ $? -eq 1 ] && pass || fail "status must not call an unrelated pid headscale"
c stop; kill -0 "$SPID" 2>/dev/null && pass || fail "stop must never kill an unrelated process"
kill "$SPID" 2>/dev/null; wait "$SPID" 2>/dev/null

# the port already taken
python3 -c "import socket,sys,time; s=socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', int(sys.argv[1]))); s.listen(1); time.sleep(60)" "$PORT" &
HOG=$!; for _ in 1 2 3 4 5 6 7 8 9 10; do (exec 3<>"/dev/tcp/127.0.0.1/$PORT") 2>/dev/null && break; sleep 0.3; done
c start; rc=$?
[ "$rc" -ne 0 ] && grep -q "port $PORT is already in use" "$T/out" && pass || fail "a taken port must fail start (rc=$rc): $(cat "$T/out")"
kill "$HOG" 2>/dev/null; wait "$HOG" 2>/dev/null

if [ -z "$REALBIN" ]; then
    STUB_DIE=1 c start; rc=$?
    [ "$rc" -ne 0 ] && grep -q "failed to start" "$T/out" && [ ! -f "$T/hs/headscale.pid" ] && pass || fail "a server that dies after answering must fail start (rc=$rc): $(cat "$T/out")"
    rm -rf "$T/ds" "$T/hs/bin"
    c start; rc=$?
    [ "$rc" -ne 0 ] && grep -q "not mirrored" "$T/out" && pass || fail "nothing mirrored: a clear failure (rc=$rc): $(cat "$T/out")"
fi

# The tools/ mirror (scripts/tools/headscale.sh) goes through the same pin: a private copy
# under the state dir, never the mirror itself, and a refresh of the mirror moves nothing.
if [ -z "$REALBIN" ]; then
    case "$REL" in linux_amd64) TP=linux-x86_64 ;; linux_arm64) TP=linux-arm64 ;; *) TP=macos-arm64 ;; esac
    mkdir -p "$T/tools/$TP/headscale"; cp "$T/stub/headscale" "$T/tools/$TP/headscale/headscale"; echo 0.40.0 > "$T/tools/$TP/headscale/.version"
    CMD=(start); run VALARK_HEADSCALE_DIR="$T/hs3" > "$T/out" 2>&1; rc=$?
    P3=$(cat "$T/hs3/headscale.pid" 2>/dev/null)
    [ "$rc" -eq 0 ] && [ "$(cat "$T/hs3/version" 2>/dev/null)" = 0.40.0 ] && [ -x "$T/hs3/bin/0.40.0/headscale" ] \
        && ps -o args= -p "$P3" | grep -qF "$T/hs3/bin/0.40.0/headscale" && pass \
        || fail "the tools/ mirror runs as a pinned private copy (rc=$rc): $(cat "$T/out"; ps -o args= -p "$P3")"
    echo 0.41.0 > "$T/tools/$TP/headscale/.version"
    CMD=(restart); run VALARK_HEADSCALE_DIR="$T/hs3" > "$T/out" 2>&1
    [ "$(cat "$T/hs3/version")" = 0.40.0 ] && [ ! -e "$T/hs3/bin/0.41.0" ] && pass || fail "a refreshed tools/ mirror must not be used without upgrade"
    CMD=(upgrade); run VALARK_HEADSCALE_DIR="$T/hs3" > "$T/out" 2>&1
    [ "$(cat "$T/hs3/version")" = 0.41.0 ] && [ -x "$T/hs3/bin/0.41.0/headscale" ] && pass || fail "upgrade moves to the refreshed tools/ copy: $(cat "$T/out")"
    CMD=(stop); run VALARK_HEADSCALE_DIR="$T/hs3" > "$T/out" 2>&1
    # upgrade never goes back: only an older release left in the mirrors
    rm -rf "$T/tools"; mkdir -p "$T/ds/cloud/juanfont/headscale/v0.39.0"; cp "$T/stub/headscale" "$T/ds/cloud/juanfont/headscale/v0.39.0/headscale_0.39.0_${REL}"
    CMD=(upgrade); run VALARK_HEADSCALE_DIR="$T/hs3" > "$T/out" 2>&1; rc=$?
    [ "$rc" -ne 0 ] && grep -q "not downgrading" "$T/out" && [ "$(cat "$T/hs3/version")" = 0.41.0 ] && pass || fail "upgrade must refuse an older release (rc=$rc): $(cat "$T/out")"
    # both mirrors at once: the newest of the two is pinned on a first start
    mkdir -p "$T/tools/$TP/headscale"; cp "$T/stub/headscale" "$T/tools/$TP/headscale/headscale"; echo 0.38.0 > "$T/tools/$TP/headscale/.version"
    CMD=(config); run VALARK_HEADSCALE_DIR="$T/hs4" > "$T/out" 2>&1
    CMD=(start); run VALARK_HEADSCALE_DIR="$T/hs4" > "$T/out" 2>&1
    [ "$(cat "$T/hs4/version" 2>/dev/null)" = 0.39.0 ] && pass || fail "with both mirrors, the newest (dev-stack 0.39.0 over tools 0.38.0) is pinned: $(cat "$T/hs4/version" 2>/dev/null) $(cat "$T/out")"
    CMD=(stop); run VALARK_HEADSCALE_DIR="$T/hs4" > "$T/out" 2>&1
    # a mirror whose label disagrees with the program is never pinned
    rm -rf "$T/ds/cloud/juanfont/headscale/v0.39.0"; echo 0.45.0 > "$T/tools/$TP/headscale/.version"
    CMD=(start); STUB_SAYS=0.29.7 run VALARK_HEADSCALE_DIR="$T/hs5" > "$T/out" 2>&1; rc=$?
    [ "$rc" -ne 0 ] && grep -q "labelled 0.45.0" "$T/out" && [ ! -f "$T/hs5/version" ] && [ ! -e "$T/hs5/bin/0.45.0" ] && pass \
        || fail "a mislabelled mirror must be refused, not pinned (rc=$rc): $(cat "$T/out")"
    rm -rf "$T/tools" "$T/ds/cloud/juanfont/headscale/v0.39.0"
fi

# The default bind (all interfaces): the LAN IP, kept across a DHCP change (own state dir).
cb() { CMD=("$@"); run VALARK_BIND=0.0.0.0 VALARK_HEADSCALE_DIR="$T/hs2" > "$T/out" 2>&1; }
VALARK_LAN_IP=10.0.0.5 cb config
z() { sed -n "s/^ *$1: *//p" "$T/hs2/config.yaml" | head -1 | tr -d '"'; }
[ "$(z server_url)" = "https://10.0.0.5:$PORT" ] && [ "$(z ipv4)" = 10.0.0.5 ] && [ "$(z listen_addr)" = "0.0.0.0:$PORT" ] && pass \
    || fail "all interfaces: server_url and DERP on the LAN IP: $(z server_url) $(z ipv4) $(z listen_addr)"
[ "$(z unix_socket)" != "$SOCK" ] && pass || fail "two state dirs must get two sockets"
VALARK_LAN_IP=10.0.0.9 cb config
[ "$(z server_url)" = "https://10.0.0.5:$PORT" ] && pass || fail "the login URL must survive a LAN IP change: $(z server_url)"
rm -rf "$T/hs2"

# macOS: no `ip`; route + ipconfig give the address. And no address at all: refuse, never loopback.
farm() {   # farm DIR: every command on PATH except ip, plus the given stubs
    mkdir -p "$1"
    for d in /usr/local/bin /usr/bin /bin /usr/sbin /sbin; do
        for f in "$d"/*; do b=${f##*/}; case "$b" in ip|route|ipconfig|ifconfig|hostname) continue ;; esac
            [ -e "$1/$b" ] || ln -s "$f" "$1/$b" 2>/dev/null; done
    done
}
farm "$T/mac"
printf '#!/bin/sh\necho "   interface: en0"\n' > "$T/mac/route"
printf '#!/bin/sh\n[ "$2" = en0 ] && echo 10.0.0.20\n' > "$T/mac/ipconfig"
printf '#!/bin/sh\nexit 1\n' > "$T/mac/hostname"; chmod +x "$T/mac/route" "$T/mac/ipconfig" "$T/mac/hostname"
PATH="$T/mac" cb config
[ "$(z server_url)" = "https://10.0.0.20:$PORT" ] && pass || fail "macOS (no ip): the LAN IP from route + ipconfig: $(z server_url) $(cat "$T/out")"
rm -rf "$T/hs2"
farm "$T/none"
printf '#!/bin/sh\nexit 1\n' > "$T/none/route"; cp "$T/none/route" "$T/none/ipconfig"; cp "$T/none/route" "$T/none/ifconfig"; cp "$T/none/route" "$T/none/hostname"
chmod +x "$T/none/"{route,ipconfig,ifconfig,hostname}
CMD=(start); PATH="$T/none" run VALARK_BIND=0.0.0.0 VALARK_HEADSCALE_DIR="$T/hs2" VALARK_HEADSCALE_BIN="$T/stub/headscale" > "$T/out" 2>&1; rc=$?
[ "$rc" -ne 0 ] && grep -q "VALARK_HEADSCALE_URL" "$T/out" && [ ! -f "$T/hs2/headscale.pid" ] && pass \
    || fail "no LAN address on an all-interfaces bind: refuse to start, never use loopback (rc=$rc): $(cat "$T/out")"

bash -n "$ROOT/scripts/services/headscale.sh" && pass || fail "headscale.sh syntax"
echo "headscale-service: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
