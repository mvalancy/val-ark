#!/bin/bash
###############################################################################
# Test: status reads don't hand an anonymous LAN visitor host-identifying details.
#
# On an Open box anyone on the LAN can read /api/status/*. A QA pass found them
# exposing the machine's host name and kernel release (/api/status/metrics), every
# certificate address incl. internal and link-local IPs (/api/status/tls), kiwix-serve's
# internal URL (/api/status/kiwix, /api/status/all) and the LAN IP (/api/status/health).
# For a non-admin those are dropped or coarsened; the admin (a signed-in session or the
# box itself) still gets full detail, and what the UI needs stays.
# VALARK_TEST_FORCE_REMOTE=1 makes every request look like a LAN peer.
###############################################################################
PASS=0; FAIL=0
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
. "$ROOT/tests/lib/ports.sh"
pass() { PASS=$((PASS + 1)); }
fail() { echo "FAIL: $1" >&2; FAIL=$((FAIL + 1)); }
NODE="$HOME/.local/node/bin/node"; [ -x "$NODE" ] || NODE="$(command -v node 2>/dev/null)"
. "$ROOT/tests/lib/require-cmd.sh"
[ -n "$NODE" ] || missing_cmd node "visitor-exposure"

SRV_PID=""
T="$(mktemp -d)"; trap 'rm -rf "$T"; stop_pids "$SRV_PID"' EXIT
trap_signals

mkdir -p "$T/state" "$T/content/zim" "$T/models" "$T/tools"
"$NODE" -e 'const a=require(process.argv[1]);a.setPassword("testpass","admin",process.argv[2]);' "$ROOT/scripts/lib/auth.js" "$T/state"
PORT=$(free_port); B="http://127.0.0.1:$PORT"
env VALARK_TEST_FORCE_REMOTE=1 VALARK_TEST_NO_SPAWN=1 VALARK_COMMISSIONED=1 VALARK_MDNS_PUBLISH=none VALARK_BIND=127.0.0.1 \
    VALARK_DISABLE_KIWIX=1 VALARK_WEB_PORT="$PORT" VALARK_HTTPS_PORT="$(free_port)" VALARK_STATE_DIR="$T/state" \
    VALARK_CONTENT_DIR="$T/content" VALARK_MODELS_DIR="$T/models" VALARK_TOOLS_DIR="$T/tools" \
    "$NODE" "$ROOT/scripts/server.js" "$PORT" >"$T/srv.log" 2>&1 &
SRV_PID=$!
up=0; for _ in $(seq 1 24); do sleep 0.5; curl -sf --max-time 2 "$B/api/health" >/dev/null 2>&1 && { up=1; break; }; done
[ "$up" = 1 ] || { fail "server did not start"; echo "visitor-exposure: ${PASS} passed, ${FAIL} failed"; exit 1; }
curl -s -c "$T/jar" -o /dev/null -X POST -H 'Content-Type: application/json' -d '{"password":"testpass"}' "$B/api/auth/login"

HN="$(hostname)"
KR="$(uname -r)"
get() { curl -s --max-time 20 "$@"; }

# metrics
V="$(get "$B/api/status/metrics")"; A="$(get -b "$T/jar" "$B/api/status/metrics")"
echo "$V" | grep -q '"uptime"' && pass || fail "visitor metrics keep uptime for the Health tile (got: $V)"
echo "$V" | grep -q '"hostname"\|"release"' && fail "visitor metrics must not carry hostname/release (got: $V)" || pass
echo "$V" | grep -qF "\"$HN\"" && fail "visitor metrics must not contain the host name" || pass
echo "$A" | grep -q '"hostname"' && echo "$A" | grep -qF "\"$KR\"" && pass || fail "admin metrics keep hostname + kernel release (got: $A)"

# tls
V="$(get "$B/api/status/tls")"; A="$(get -b "$T/jar" "$B/api/status/tls")"
echo "$V" | grep -q '"enabled"' && echo "$V" | grep -q '"caDownload"' && pass || fail "visitor tls keeps enabled/caDownload (got: $V)"
echo "$V" | grep -q '"sans"\|"domain"' && fail "visitor tls must not list the certificate's addresses (got: $V)" || pass
echo "$A" | grep -q '"sans"' && pass || fail "admin tls keeps sans (got: $A)"

# kiwix (and the copy inside /api/status/all)
V="$(get "$B/api/status/kiwix")"; A="$(get -b "$T/jar" "$B/api/status/kiwix")"
echo "$V" | grep -q '"path":"/kiwix/"' && pass || fail "visitor kiwix keeps the same-origin path (got: $V)"
echo "$V" | grep -q '"url"\|localhost' && fail "visitor kiwix must not carry the internal URL (got: $V)" || pass
echo "$A" | grep -q '"url"' && pass || fail "admin kiwix keeps url (got: $A)"
V="$(get "$B/api/status/all")"
echo "$V" | grep -q '"kiwix":{[^}]*"url"' && fail "visitor /api/status/all kiwix must not carry url" || pass

# health: no LAN IP / machine host name for a visitor; the address they used instead
V="$(get "$B/api/status/health")"; A="$(get -b "$T/jar" "$B/api/status/health")"
"$NODE" -e '
  const v = JSON.parse(process.argv[1]).access || {}, a = JSON.parse(process.argv[2]).access || {};
  const bad = [];
  if (v.ip || v.ipUrl || v.altUrl || v.hostLabel) bad.push("visitor access carries ip/ipUrl/altUrl/hostLabel: " + JSON.stringify(v));
  if (!v.url) bad.push("visitor access lost its url");
  if (!("ip" in a)) bad.push("admin access lost ip");
  if (bad.length) { console.error(bad.join("\n")); process.exit(1); }
' "$V" "$A" && pass || fail "/api/status/health access is coarsened for visitors, full for the admin"

echo "visitor-exposure: ${PASS} passed, ${FAIL} failed"
[ $FAIL -eq 0 ] && exit 0 || exit 1
