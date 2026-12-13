#!/bin/bash
###############################################################################
# Test: the UI's run commands default to the box's own platform.
#
# The web UI used to default every visitor to the Jetson (linux-arm64) profile,
# so an x86_64 box showed `./tools/linux-arm64/...` run commands. The server now
# reports its tools/<platform> folder in /api/setup/state .platform and the UI
# adopts the matching profile until the visitor picks one. Offline checks:
#   A) /api/setup/state .platform matches this host (node's os.arch/platform)
#   B) the REAL applyHostPlatform() from web-ui/index.html, eval'd in a sandbox:
#      no stored choice → host profile; a stored choice always wins; unknown → kept
###############################################################################
PASS=0; FAIL=0
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
. "$ROOT/tests/lib/ports.sh"
pass() { PASS=$((PASS + 1)); }
fail() { echo "FAIL: $1" >&2; FAIL=$((FAIL + 1)); }
NODE="$HOME/.local/node/bin/node"; [ -x "$NODE" ] || NODE="$(command -v node 2>/dev/null)"
. "$ROOT/tests/lib/require-cmd.sh"
[ -n "$NODE" ] || missing_cmd node "host-platform"

T="$(mktemp -d)"; SRV_PID=""
cleanup() { stop_pids "$SRV_PID"; rm -rf "$T"; }
trap cleanup EXIT
trap_signals

# --- A) the server reports its platform ---------------------------------------
WANT="$("$NODE" -e 'const os=require("os");console.log(os.platform()==="darwin"?"macos-arm64":(["arm64","aarch64"].includes(os.arch())?"linux-arm64":"linux-x86_64"))')"
PORT=$(free_port); B="http://127.0.0.1:$PORT"
env VALARK_TEST_NO_SPAWN=1 VALARK_COMMISSIONED=1 VALARK_BIND=127.0.0.1 VALARK_DISABLE_KIWIX=1 \
  VALARK_WEB_PORT="$PORT" VALARK_HTTPS_PORT="$(free_port)" VALARK_STATE_DIR="$T/state" \
  VALARK_TOOLS_DIR="$T/tools" VALARK_MODELS_DIR="$T/models" VALARK_CONTENT_DIR="$T/content" \
  "$NODE" "$ROOT/scripts/server.js" "$PORT" >"$T/srv.log" 2>&1 &
SRV_PID=$!
up=0; for i in $(seq 1 30); do sleep 0.4; curl -sf --max-time 2 "$B/api/health" >/dev/null 2>&1 && { up=1; break; }; done
if [ "$up" = 1 ]; then
    ST="$(curl -s --max-time 5 "$B/api/setup/state")"
    echo "$ST" | grep -q "\"platform\":\"$WANT\"" && pass || fail "/api/setup/state .platform must be $WANT (got: $ST)"
else
    fail "server did not start on :$PORT"
fi

# --- B) the UI adopts it, unless the visitor chose ------------------------------
cat > "$T/unit.js" <<'JS'
'use strict';
const fs = require('fs'), vm = require('vm');
const html = fs.readFileSync(process.argv[2], 'utf8');
const grab = (re) => { const m = html.match(re); if (!m) throw new Error('not found: ' + re); return m[0]; };
const src = grab(/const HOST_PLATFORM_PROFILE = [^\n]*\n/) + grab(/function applyHostPlatform\(hostDir\) \{[\s\S]*?\n\}\n/);
function run(stored, hostDir) {
    const store = stored ? { 'ark-platform': stored } : {};
    const ctx = { localStorage: { getItem: (k) => store[k] || null },
                  PLATFORMS: { jetson: {}, ubuntu: {}, mac: {}, windows: {} }, currentPlatform: stored || 'jetson' };
    vm.createContext(ctx);
    vm.runInContext(src.replace('const HOST_PLATFORM_PROFILE', 'var HOST_PLATFORM_PROFILE') +
        `;var changed = applyHostPlatform(${JSON.stringify(hostDir)});`, ctx);
    return { changed: ctx.changed, platform: ctx.currentPlatform };
}
const cases = [
    [null, 'linux-x86_64', true, 'ubuntu'],
    [null, 'linux-arm64', false, 'jetson'],
    [null, 'macos-arm64', true, 'mac'],
    ['jetson', 'linux-x86_64', false, 'jetson'],   // the visitor's pick wins
    [null, undefined, false, 'jetson'],           // older server: no field
    [null, 'plan9-mips', false, 'jetson'],
];
let bad = 0;
for (const [stored, host, ch, plat] of cases) {
    const r = run(stored, host);
    if (r.changed !== ch || r.platform !== plat) { bad++; console.error(`case ${stored}/${host}: got ${JSON.stringify(r)}`); }
}
process.exit(bad ? 1 : 0);
JS
"$NODE" "$T/unit.js" "$ROOT/web-ui/index.html" && pass || fail "applyHostPlatform must follow the host unless the visitor chose a platform"
grep -q 'applyHostPlatform(_setupState.platform)' "$ROOT/web-ui/index.html" && pass \
    || fail "checkSetup must apply the server's platform"

echo "host-platform: ${PASS} passed, ${FAIL} failed"
[ $FAIL -eq 0 ] && exit 0 || exit 1
