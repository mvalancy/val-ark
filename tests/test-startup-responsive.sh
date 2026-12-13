#!/bin/bash
###############################################################################
# Test: the server answers /api/health right after it starts listening, even
# with a big library on disk.
#
# The cache warmers that run once the port binds (getToolsStatus /
# getContentStatus / getModelsStatus) and the kiwix feeder (findZimFiles) used
# to walk the library with readdirSync/statSync. On a NAS with thousands of
# ZIMs on spinning disks that held the event loop for most of a minute, so the
# self-heal loop's liveness probe (/api/health) timed out right after every
# restart. The scans are async now (they yield between entries, share one
# in-flight walk and serve stale data while refreshing).
#
#   A) a large fixture tree (tens of thousands of entries) under content/ and
#      models/: the first /api/health after the port opens answers fast.
#   B) the async scans still return the real data (content + models listed).
#   C) structural guard: the startup scanners contain no fs.*Sync calls.
###############################################################################
PASS=0; FAIL=0
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
. "$ROOT/tests/lib/ports.sh"
pass() { PASS=$((PASS + 1)); }
fail() { echo "FAIL: $1" >&2; FAIL=$((FAIL + 1)); }
NODE="$HOME/.local/node/bin/node"; [ -x "$NODE" ] || NODE="$(command -v node 2>/dev/null)"
. "$ROOT/tests/lib/require-cmd.sh"
[ -n "$NODE" ] || missing_cmd node "startup-responsive"
command -v python3 >/dev/null || missing_cmd python3 "startup-responsive"

T="$(mktemp -d)"
SRV_PID=""
# getContentStatus reads ROOT/content (not env-overridable): the fixture goes under the
# real tree (gitignored) and is removed afterwards; only what we made is removed.
ADIR="__startup_$$__"; MADE_CONTENT=0
[ -e "$ROOT/content" ] || MADE_CONTENT=1
cleanup() {
    stop_pids "$SRV_PID"
    rm -rf "$ROOT/content/$ADIR" 2>/dev/null
    [ "$MADE_CONTENT" = 1 ] && rmdir "$ROOT/content" 2>/dev/null
    rm -rf "$T"
}
trap cleanup EXIT
trap_signals

N="${STARTUP_FIXTURE_FILES:-120000}"
mkdir -p "$ROOT/content/$ADIR" "$T/models/llm" "$T/tools" "$T/state"
python3 - "$ROOT/content/$ADIR" "$T/models/llm" "$N" <<'PY'
import os, sys
content, models, n = sys.argv[1], sys.argv[2], int(sys.argv[3])
for d in range(n // 500):
    sub = os.path.join(content, "d%04d" % d)
    os.makedirs(sub)
    for i in range(500):
        open(os.path.join(sub, "f%04d.txt" % i), "w").close()
open(os.path.join(content, "marker-file.zim"), "w").close()
for i in range(2000):
    open(os.path.join(models, "m%04d.gguf" % i), "w").close()
PY

PORT=$(free_port); B="http://127.0.0.1:$PORT"
env VALARK_TEST_NO_SPAWN=1 VALARK_COMMISSIONED=1 VALARK_BIND=127.0.0.1 VALARK_DISABLE_KIWIX=1 \
  VALARK_WEB_PORT="$PORT" VALARK_HTTPS_PORT="$(free_port)" VALARK_STATE_DIR="$T/state" \
  VALARK_TOOLS_DIR="$T/tools" VALARK_MODELS_DIR="$T/models" \
  "$NODE" "$ROOT/scripts/server.js" "$PORT" >"$T/srv.log" 2>&1 &
SRV_PID=$!

# Wait for the port to accept connections (the kernel accepts once listen() ran,
# whether or not the event loop is free), then time the very first health request.
open=0
for i in $(seq 1 100); do
    (exec 3<>"/dev/tcp/127.0.0.1/$PORT") 2>/dev/null && { open=1; break; }
    sleep 0.1
done
[ "$open" = 1 ] && pass || { fail "server never opened :$PORT"; cat "$T/srv.log" >&2; echo "startup-responsive: ${PASS} passed, ${FAIL} failed"; exit 1; }
sleep 0.3   # the listen callback (cache warmers) has run by now
T0=$(date +%s%N)
CODE="$(curl -s -o /dev/null -w '%{http_code}' --max-time 15 "$B/api/health")"
MS=$(( ($(date +%s%N) - T0) / 1000000 ))
[ "$CODE" = 200 ] && pass || fail "/api/health must answer right after startup (code=$CODE)"
[ "$MS" -lt 1000 ] && pass || fail "/api/health took ${MS} ms right after startup with ${N} library files (must be < 1000 ms: a startup scan is blocking the event loop)"
# Several more probes while the background walk is still running.
SLOW=0
for i in 1 2 3 4 5; do
    T0=$(date +%s%N); curl -s -o /dev/null --max-time 15 "$B/api/health"
    [ $(( ($(date +%s%N) - T0) / 1000000 )) -lt 1000 ] || SLOW=1
done
[ "$SLOW" = 0 ] && pass || fail "/api/health stalled (>1 s) while the library scan was running"

# B) the async scans still deliver the real inventory.
TC=$(date +%s); C="$(curl -s --max-time 120 "$B/api/status/content")"; echo "content scan wait: $(( $(date +%s) - TC ))s" >&2
echo "$C" | grep -q "$ADIR/marker-file.zim" && pass || fail "/api/status/content must list the fixture files"
echo "$C" | grep -q "$ADIR/d0000/f0000.txt" && pass || fail "/api/status/content must walk nested dirs"
M="$(curl -s --max-time 60 "$B/api/status/models")"
echo "$M" | grep -q '"m0000.gguf"' && pass || fail "/api/status/models must list models"
A="$(curl -s --max-time 60 "$B/api/status/all")"
echo "$A" | "$NODE" -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{const j=JSON.parse(s);process.exit(j.content&&j.models&&j.tools&&j.disk&&j.kiwix?0:1)})' \
    && pass || fail "/api/status/all must keep its shape (disk/tools/content/models/kiwix)"

# C) structural guard: the startup scanners stay asynchronous.
"$NODE" - "$ROOT/scripts/server.js" <<'JS' && pass || fail "a startup scanner uses a synchronous fs call again (see above)"
const src = require('fs').readFileSync(process.argv[2], 'utf8');
let bad = [];
for (const name of ['scanTools', 'scanContent', 'scanModels', 'findZimFiles', 'realpathWithinAsync']) {
    const m = src.match(new RegExp('^(?:async )?function ' + name + '\\b[\\s\\S]*?\\n}', 'm'));
    if (!m) { bad.push(name + ' (missing)'); continue; }
    if (/\b(?:fs\.)?\w+Sync\(/.test(m[0])) bad.push(name);
}
if (bad.length) { console.error('sync calls in: ' + bad.join(', ')); process.exit(1); }
JS

echo "startup-responsive: ${PASS} passed, ${FAIL} failed"
[ "$FAIL" = 0 ]
