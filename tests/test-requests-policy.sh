#!/bin/bash
###############################################################################
# Test: "who can start downloads" (requests: anyone | admin).
#
# An Open-mode box lets anyone on the LAN read and download what is already there.
# By default anyone may also start downloads/requests (unchanged for existing boxes).
# When the admin picks requests=admin (Settings → POST /api/setup/requests, saved in
# <state>/settings.json) or the operator sets VALARK_REQUESTS=admin, every POST that
# fetches new bytes or steers the download queue (/api/request, /api/download/*) is
# admin-only, while reads stay open. VALARK_TEST_FORCE_REMOTE=1 simulates a LAN peer.
###############################################################################
PASS=0; FAIL=0
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
. "$ROOT/tests/lib/ports.sh"   # free_port / trap_signals: no fixed ports (parallel runs)
pass() { PASS=$((PASS + 1)); }
fail() { echo "FAIL: $1" >&2; FAIL=$((FAIL + 1)); }
NODE="$HOME/.local/node/bin/node"; [ -x "$NODE" ] || NODE="$(command -v node 2>/dev/null)"
. "$ROOT/tests/lib/require-cmd.sh"
[ -n "$NODE" ] || missing_cmd node "requests-policy"

SRV_PID=""
T="$(mktemp -d)"; trap 'rm -rf "$T"; stop_pids "$SRV_PID"' EXIT
trap_signals

# Unit: the setting's resolution (default anyone, saved value, env override wins + locks).
"$NODE" -e '
const c=require(process.argv[1]); const d=process.argv[2]; require("fs").mkdirSync(d,{recursive:true});
const a=c.getRequests(d,""); const bad=c.setRequests(d,"everyone"); const s=c.setRequests(d,"admin");
const b=c.getRequests(d,""); const e=c.getRequests(d,"anyone"); const junk=c.getRequests(d,"nonsense");
const ok = a.requests==="anyone" && !a.locked && bad.error && s.ok && b.requests==="admin" && !b.locked
        && e.requests==="anyone" && e.locked && junk.requests==="admin" && !junk.locked
        && c.readSettings(d).requests==="admin";
process.exit(ok?0:(console.error({a,bad,s,b,e,junk}),1));
' "$ROOT/scripts/lib/commission.js" "$T/unit" && pass || fail "getRequests/setRequests: default anyone, saved admin, env override locks"

# Seed an admin passcode (Open mode) so a LAN admin can sign in.
mkdir -p "$T/state"
"$NODE" -e 'const a=require(process.argv[1]);a.setPassword("testpass","admin",process.argv[2]);' "$ROOT/scripts/lib/auth.js" "$T/state"

start_srv() {   # start_srv <extra env...>
    PORT=$(free_port); B="http://127.0.0.1:$PORT"
    env "$@" VALARK_TEST_FORCE_REMOTE=1 VALARK_TEST_NO_SPAWN=1 VALARK_COMMISSIONED=1 VALARK_BIND=127.0.0.1 \
      VALARK_DISABLE_KIWIX=1 VALARK_WEB_PORT="$PORT" VALARK_STATE_DIR="$T/state" \
      VALARK_CONTENT_DIR="$T/content" VALARK_MODELS_DIR="$T/models" VALARK_TOOLS_DIR="$T/tools" \
      "$NODE" "$ROOT/scripts/server.js" "$PORT" >>"$T/srv.log" 2>&1 &
    SRV_PID=$!
    for _ in $(seq 1 24); do sleep 0.5; curl -sf --max-time 2 "$B/api/health" >/dev/null 2>&1 && return 0; done
    return 1
}
mkdir -p "$T/content/zim" "$T/models" "$T/tools"
jpost() { curl -s -o /dev/null -w '%{http_code}' --max-time 6 -X POST -H 'Content-Type: application/json' "$@"; }
gcode() { curl -s -o /dev/null -w '%{http_code}' --max-time 6 "$@"; }
REQ='{"kind":"content","id":"wikipedia_en_test"}'

# 1. Default (no setting, no env): an anonymous LAN peer may request (backward compatible).
if start_srv VALARK_REQUESTS=; then
    c=$(jpost -d "$REQ" "$B/api/request"); [ "$c" != "403" ] && [ "$c" != "401" ] && pass || fail "default: anonymous LAN request must not be refused (got $c)"
    curl -s "$B/api/auth/status" | grep -q '"requests":"anyone"' && pass || fail "default: auth/status requests:anyone"
    curl -s "$B/api/auth/status" | grep -q '"canRequest":true' && pass || fail "default: auth/status canRequest:true"
    # 2. Changing it is admin-only.
    c=$(jpost -d '{"requests":"admin"}' "$B/api/setup/requests"); [ "$c" = "401" ] && pass || fail "anonymous POST /api/setup/requests must be 401 (got $c)"
    # 3. The admin sets requests=admin.
    curl -s -c "$T/jar" -o /dev/null -X POST -H 'Content-Type: application/json' -d '{"password":"testpass"}' "$B/api/auth/login"
    c=$(jpost -b "$T/jar" -d '{"requests":"admin"}' "$B/api/setup/requests"); [ "$c" = "200" ] && pass || fail "admin POST /api/setup/requests must be 200 (got $c)"
    grep -q '"requests": "admin"' "$T/state/settings.json" && pass || fail "requests=admin persisted in state/settings.json"
    c=$(jpost -b "$T/jar" -d '{"requests":"bogus"}' "$B/api/setup/requests"); [ "$c" = "400" ] && pass || fail "unknown requests value must be 400 (got $c)"
    # 4. Now anonymous requests/downloads are refused; reads stay open; the admin still may.
    c=$(jpost -d "$REQ" "$B/api/request"); [ "$c" = "403" ] && pass || fail "requests=admin: anonymous /api/request must be 403 (got $c)"
    for ep in download/content download/models download/tools download/update download/retry download/cancel download/dismiss; do
        c=$(jpost -d '{"target":"all","id":"x"}' "$B/api/$ep"); [ "$c" = "403" ] && pass || fail "requests=admin: anonymous /api/$ep must be 403 (got $c)"
    done
    curl -s "$B/api/auth/status" | grep -q '"canRequest":false' && pass || fail "requests=admin: anonymous canRequest:false"
    c=$(gcode "$B/api/status/disk"); [ "$c" = "200" ] && pass || fail "requests=admin: reads stay open (got $c)"
    c=$(jpost -b "$T/jar" -d "$REQ" "$B/api/request"); [ "$c" != "403" ] && [ "$c" != "401" ] && pass || fail "requests=admin: the admin may still request (got $c)"
    curl -s -b "$T/jar" "$B/api/auth/status" | grep -q '"canRequest":true' && pass || fail "requests=admin: admin canRequest:true"
else
    fail "server (default policy) did not start"
fi
stop_pids "$SRV_PID"; SRV_PID=""

# 5. Env override: VALARK_REQUESTS=admin on a box whose saved choice is anyone.
"$NODE" -e 'require(process.argv[1]).setRequests(process.argv[2],"anyone")' "$ROOT/scripts/lib/commission.js" "$T/state"
if start_srv VALARK_REQUESTS=admin; then
    c=$(jpost -d "$REQ" "$B/api/request"); [ "$c" = "403" ] && pass || fail "VALARK_REQUESTS=admin: anonymous request must be 403 (got $c)"
    curl -s "$B/api/auth/status" | grep -q '"requestsLocked":true' && pass || fail "VALARK_REQUESTS=admin: auth/status requestsLocked:true"
    curl -s -c "$T/jar2" -o /dev/null -X POST -H 'Content-Type: application/json' -d '{"password":"testpass"}' "$B/api/auth/login"
    c=$(jpost -b "$T/jar2" -d '{"requests":"anyone"}' "$B/api/setup/requests"); [ "$c" = "409" ] && pass || fail "VALARK_REQUESTS set: the web toggle is refused (got $c)"
else
    fail "server (VALARK_REQUESTS=admin) did not start"
fi
stop_pids "$SRV_PID"; SRV_PID=""

# 6. The UI hides the request buttons for a non-admin when requests are admin-only.
H="$ROOT/web-ui/index.html"
grep -q 'body.req-locked button\[data-kind\]\[data-id\]' "$H" && grep -q 'body.req-locked #askGetBtn' "$H" \
  && grep -q "note.id = 'req-locked-note'" "$H" && grep -q 'function renderRequestsSection' "$H" \
  && pass || fail "web UI: req-locked CSS hides request buttons + note + Settings section"

echo "requests-policy: ${PASS} passed, ${FAIL} failed"
[ "$FAIL" -eq 0 ]
