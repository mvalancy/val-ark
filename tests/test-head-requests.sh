#!/bin/bash
###############################################################################
# Test: HEAD on a large file answers its headers at once, without reading it.
#
# The web UI probes a file with HEAD before offering it (model pages, downloads).
# sendFile() used to treat HEAD like GET: it wrote the 200 headers and then piped
# the WHOLE file into a response that carries no body, so the reply only finished
# once every byte had been read off the disk. On a multi-GB model on a spinning
# disk that is minutes; the probe timed out and the model page never finished
# loading, while Range GETs (which read only their slice) worked.
#
# This serves a big SPARSE file (no real disk use) from the two file paths that
# reach sendFile() — the static tree (/models/...) and the download route
# (/api/archive/models/...) — and checks:
#   * HEAD answers within a couple of seconds, with Content-Length and
#     Accept-Ranges: bytes, and no body;
#   * a HEAD with a Range header gets 206 headers (Content-Range) just as fast;
#   * a plain GET Range still streams the right bytes (the fix must not touch GET).
###############################################################################
PASS=0; FAIL=0
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
. "$ROOT/tests/lib/ports.sh"
pass() { PASS=$((PASS + 1)); }
fail() { echo "FAIL: $1" >&2; FAIL=$((FAIL + 1)); }
NODE="$HOME/.local/node/bin/node"; [ -x "$NODE" ] || NODE="$(command -v node 2>/dev/null)"
. "$ROOT/tests/lib/require-cmd.sh"
[ -n "$NODE" ] || missing_cmd node "head-requests"

T="$(mktemp -d)"
SRV_PID=""
# /models/ is served from ROOT/models (not env-overridable), so the fixture goes under
# the real repo tree (gitignored) and is removed again; ROOT/models is removed only if
# this test created it.
MDIR="__head_$$__"; MADE_MODELS=0
[ -e "$ROOT/models" ] || MADE_MODELS=1
cleanup() {
    stop_pids "$SRV_PID"
    rm -f "$ROOT/models/$MDIR/big.gguf" 2>/dev/null
    rmdir "$ROOT/models/$MDIR" 2>/dev/null
    [ "$MADE_MODELS" = 1 ] && rmdir "$ROOT/models" 2>/dev/null
    rm -rf "$T"
}
trap cleanup EXIT
trap_signals

mkdir -p "$ROOT/models/$MDIR"
BIG="$ROOT/models/$MDIR/big.gguf"
SIZE=$((64 * 1024 * 1024 * 1024))          # 64 GiB, sparse: reading it all takes far longer than the limit
truncate -s "$SIZE" "$BIG" 2>/dev/null || { echo "SKIP: cannot create a sparse file here"; exit 0; }
printf 'GGUF' | dd of="$BIG" conv=notrunc status=none

PORT=$(free_port); B="http://127.0.0.1:$PORT"
env VALARK_TEST_NO_SPAWN=1 VALARK_COMMISSIONED=1 VALARK_BIND=127.0.0.1 VALARK_DISABLE_KIWIX=1 \
  VALARK_WEB_PORT="$PORT" VALARK_HTTPS_PORT="$(free_port)" VALARK_STATE_DIR="$T/state" \
  VALARK_TOOLS_DIR="$T/tools" VALARK_SOURCES_DIR="$T/sources" \
  VALARK_MODELS_DIR="$T/models" VALARK_CONTENT_DIR="$T/content" \
  "$NODE" "$ROOT/scripts/server.js" "$PORT" >"$T/srv.log" 2>&1 &
SRV_PID=$!
up=0; for i in $(seq 1 30); do sleep 0.4; curl -sf --max-time 2 "$B/api/health" >/dev/null 2>&1 && { up=1; break; }; done
[ "$up" = 1 ] && pass || { fail "server did not start on :$PORT"; echo "head-requests: ${PASS} passed, ${FAIL} failed"; exit 1; }

for url in "$B/models/$MDIR/big.gguf" "$B/api/archive/models/$MDIR/big.gguf"; do
    what="${url#"$B"}"
    # curl -I sends HEAD and waits for the whole (empty) response; --max-time bounds it.
    t0=$(date +%s%N)
    curl -s -I --max-time 3 -o "$T/h" -w '%{http_code}' "$url" >"$T/code"; rc=$?
    ms=$(( ($(date +%s%N) - t0) / 1000000 ))
    code=$(cat "$T/code"); tr -d '\r' <"$T/h" >"$T/hdr"
    { [ "$rc" = 0 ] && [ "$code" = 200 ]; } && pass \
        || fail "HEAD $what must answer 200 within 3 s (curl rc=$rc code=$code after ${ms} ms)"
    grep -qi "^content-length: $SIZE$" "$T/hdr" && pass || fail "HEAD $what must give Content-Length: $SIZE"
    grep -qi '^accept-ranges: bytes$' "$T/hdr" && pass || fail "HEAD $what must give Accept-Ranges: bytes"

    curl -s -I --max-time 3 -H 'Range: bytes=0-3' -o "$T/h" -w '%{http_code}' "$url" >"$T/code"; rc=$?
    code=$(cat "$T/code"); tr -d '\r' <"$T/h" >"$T/hdr"
    { [ "$rc" = 0 ] && [ "$code" = 206 ] && grep -qi "^content-range: bytes 0-3/$SIZE$" "$T/hdr"; } && pass \
        || fail "HEAD $what with a Range must answer 206 + Content-Range at once (rc=$rc code=$code)"

    body=$(curl -s --max-time 5 -H 'Range: bytes=0-3' "$url")
    [ "$body" = "GGUF" ] && pass || fail "GET $what with a Range must still stream the bytes (got '$body')"
done

# The server is still healthy (no stuck read streams piling up behind the probes).
curl -sf --max-time 2 "$B/api/health" >/dev/null && pass || fail "server must stay responsive after HEAD probes"

echo "head-requests: ${PASS} passed, ${FAIL} failed"
[ "$FAIL" = 0 ]
