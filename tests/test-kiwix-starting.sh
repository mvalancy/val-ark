#!/bin/bash
###############################################################################
# Test: Kiwix "starting" status while kiwix-serve is still opening the library.
#
# On a big library (thousands of ZIMs on spinning disks) kiwix-serve takes
# minutes before it binds its port. During that window /api/status/kiwix used
# to say running:false / files:0, /kiwix/ answered with a page about ZIM files
# and the Home banner said "All good". Now:
#
#   A) a kiwix-serve stub that never binds -> /api/status/kiwix is
#      state:"starting", starting:true, loading:<N ZIMs>; /kiwix/ (302 to the
#      library's own origin, #327) is a 503 there with
#      Retry-After and the neighbour-friendly "encyclopedias are starting ...
#      try again in a few minutes" text (no shell commands).
#   B) a stub that binds after a short delay -> state flips to "running" with
#      files:<N>.
#   C) no ZIMs -> state "stopped", and the 503 page says not available (no
#      commands either).
#   D) the web UI wires the state into the Home banner / Health card / Content
#      page (structural).
#
# Uses VALARK_KIWIX_BIN (stub binary) + VALARK_ZIM_DIR (temp ZIM dir) +
# VALARK_KIWIX_PORT (free port): nothing real is touched, no network. CI sets
# VALARK_DISABLE_KIWIX=1 for every other test; this one unsets it for its servers.
###############################################################################
PASS=0; FAIL=0
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
. "$ROOT/tests/lib/ports.sh"
pass() { PASS=$((PASS + 1)); }
fail() { echo "FAIL: $1" >&2; FAIL=$((FAIL + 1)); }
NODE="$HOME/.local/node/bin/node"; [ -x "$NODE" ] || NODE="$(command -v node 2>/dev/null)"
. "$ROOT/tests/lib/require-cmd.sh"
[ -n "$NODE" ] || missing_cmd node "kiwix-starting"
require_python3 "kiwix-starting"

T="$(mktemp -d)"
SRV_PID=""
cleanup() { stop_pids $SRV_PID; pkill -f "$T/" 2>/dev/null; rm -rf "$T"; }
trap cleanup EXIT
trap_signals

mkdir -p "$T/zim" "$T/empty" "$T/bin"
for n in a b c; do head -c 1100000 /dev/zero > "$T/zim/$n.zim"; done

# Never binds: kiwix-serve still opening a big library.
cat > "$T/bin/kiwix-slow" <<'SH'
#!/bin/bash
exec sleep 600
SH
# Binds after a short delay (python's http.server on the --port it was given).
cat > "$T/bin/kiwix-ok" <<'SH'
#!/bin/bash
port=8888
while [ $# -gt 0 ]; do [ "$1" = --port ] && { port="$2"; shift; }; shift; done
sleep 2
exec python3 -m http.server "$port" --bind 127.0.0.1
SH
chmod +x "$T/bin/"*

start_server() {   # $1 = stub, $2 = zim dir
    PORT=$(free_port); KPORT=$(free_port); LPORT=$(free_port); B="http://127.0.0.1:$PORT"; L="http://127.0.0.1:$LPORT"
    env -u VALARK_DISABLE_KIWIX VALARK_TEST_NO_SPAWN=1 VALARK_COMMISSIONED=1 VALARK_BIND=127.0.0.1 \
      VALARK_KIWIX_BIN="$T/bin/$1" VALARK_ZIM_DIR="$2" VALARK_KIWIX_PORT="$KPORT" \
      VALARK_KIWIX_WEB_PORT="$LPORT" VALARK_KIWIX_HTTPS_PORT="$(free_port)" VALARK_DISABLE_TLS=1 \
      VALARK_WEB_PORT="$PORT" VALARK_HTTPS_PORT="$(free_port)" VALARK_STATE_DIR="$T/state-$1" \
      VALARK_TOOLS_DIR="$T/tools" VALARK_MODELS_DIR="$T/models" \
      "$NODE" "$ROOT/scripts/server.js" "$PORT" >"$T/srv-$1.log" 2>&1 &
    SRV_PID=$!
    local i; for i in $(seq 1 40); do sleep 0.25; curl -sf --max-time 2 "$B/api/health" >/dev/null 2>&1 \
        && curl -s -o /dev/null --max-time 2 "$L/kiwix/" && return 0; done
    return 1
}
kfield() { "$NODE" -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{try{const j=JSON.parse(s);console.log(String(j[process.argv[1]]))}catch(_){console.log("")}})' "$1"; }
wait_state() {   # $1 = wanted state, $2 = tries (0.5 s)
    local i st
    for i in $(seq 1 "$2"); do
        st="$(curl -s --max-time 3 "$B/api/status/kiwix" | kfield state)"
        [ "$st" = "$1" ] && return 0
        sleep 0.5
    done
    return 1
}

# --- A) starting ---------------------------------------------------------------
if start_server kiwix-slow "$T/zim"; then pass; else fail "server (slow stub) did not start"; fi
wait_state starting 20 && pass || fail "a kiwix-serve that has not bound yet must report state 'starting' (got: $(curl -s "$B/api/status/kiwix"))"
K="$(curl -s --max-time 3 "$B/api/status/kiwix")"
[ "$(echo "$K" | kfield starting)" = true ] && pass || fail "starting must be true while loading (got $K)"
[ "$(echo "$K" | kfield loading)" = 3 ] && pass || fail "loading must count the ZIMs being opened (got $K)"
[ "$(echo "$K" | kfield running)" = false ] && pass || fail "running must stay false until the port binds (got $K)"
# The library has its own origin (#327): the main /kiwix/ redirects there, and the
# starting page is served from it.
curl -s -D "$T/h0.txt" -o /dev/null --max-time 3 "$B/kiwix/" >/dev/null
head -1 "$T/h0.txt" | grep -q 302 && grep -qi "^location: $L/kiwix/" "$T/h0.txt" && pass || fail "main /kiwix/ must redirect to the library origin while starting"
curl -s -D "$T/h.txt" -o "$T/p.html" --max-time 3 "$L/kiwix/" >/dev/null
head -1 "$T/h.txt" | grep -q 503 && pass || fail "/kiwix/ must be a 503 while starting"
grep -qi '^retry-after:' "$T/h.txt" && pass || fail "/kiwix/ 503 must carry Retry-After"
grep -q 'encyclopedias are starting' "$T/p.html" && pass || fail "503 page must say the encyclopedias are starting"
grep -q 'try again in a few minutes' "$T/p.html" && pass || fail "503 page must tell neighbours to try again in a few minutes"
grep -q '3 collections' "$T/p.html" && pass || fail "503 page must say how many collections are loading"
grep -qE 'download-zims|\.sh|<code>' "$T/p.html" && fail "503 page must not hand neighbours shell commands" || pass
grep -q "href=\"http://127.0.0.1:$PORT/\"" "$T/p.html" && pass || fail "the starting page (library origin) must link back to the Val Ark origin"
stop_pids $SRV_PID; pkill -f "$T/bin/kiwix-slow" 2>/dev/null; SRV_PID=""

# --- B) starting -> running -----------------------------------------------------
if start_server kiwix-ok "$T/zim"; then pass; else fail "server (ok stub) did not start"; fi
wait_state running 40 && pass || fail "state must flip to 'running' once kiwix-serve binds (got: $(curl -s "$B/api/status/kiwix"))"
K="$(curl -s --max-time 3 "$B/api/status/kiwix")"
[ "$(echo "$K" | kfield files)" = 3 ] && pass || fail "running must report the ZIM count (got $K)"
[ "$(echo "$K" | kfield starting)" = false ] && pass || fail "starting must clear once running (got $K)"
stop_pids $SRV_PID; pkill -f "$T/bin/kiwix-ok" 2>/dev/null; SRV_PID=""

# --- C) no ZIMs -> stopped --------------------------------------------------------
if start_server kiwix-slow "$T/empty"; then pass; else fail "server (no ZIMs) did not start"; fi
wait_state stopped 20 && pass || fail "no ZIMs must report state 'stopped' (got: $(curl -s "$B/api/status/kiwix"))"
curl -s -o "$T/p2.html" --max-time 3 "$L/kiwix/" >/dev/null
grep -q 'aren.t available right now' "$T/p2.html" && pass || fail "stopped 503 page must say the encyclopedias aren't available"
grep -qE 'download-zims|\.sh|<code>' "$T/p2.html" && fail "stopped 503 page must not hand neighbours shell commands" || pass
stop_pids $SRV_PID; SRV_PID=""

# --- D) web UI wiring (structural) ----------------------------------------------
UI="$ROOT/web-ui/index.html"
grep -q "_kiwixStatus && _kiwixStatus.starting) return { level: 'working'" "$UI" && pass || fail "Home banner (computeHealth) must report the starting library, not 'All good'"
grep -q "key: 'library', icon: '📚', label: 'Library', level: 'warn',$" "$UI" && grep -q "'Starting' + (_kiwixStatus.loading" "$UI" && pass || fail "Health library card must show 'Starting (N loading)'"
grep -q "_watchKiwixStarting();" "$UI" && pass || fail "the UI must re-check /api/status/kiwix while starting"

echo "kiwix-starting: ${PASS} passed, ${FAIL} failed"
[ "$FAIL" = 0 ]
