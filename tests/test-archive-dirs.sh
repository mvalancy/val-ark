#!/bin/bash
###############################################################################
# Test: /api/archive/<top>/… serves every library folder, and nothing else.
#
# The archive download route used to know only tools/models/content/sources/
# assets/installers/dev-stack, so the other library sections (software,
# datasets, papers, 3d-printing — the browse site's sections) answered 404.
# They are now served from the repo-root link or <VALARK_HOME>/<name>, and a box
# can name more in VALARK_ARCHIVE_EXTRA_DIRS. This checks, LIVE and offline:
#   * a file under a library section and under a configured extra dir → 200
#   * HEAD on it answers headers (Content-Length) → 200
#   * an in-tree symlink escaping the section → 404, secret never streamed
#   * state/, private/, scripts/, web-ui/, docs/, .env, a dotted name → 404,
#     even when VALARK_ARCHIVE_EXTRA_DIRS names them
# Fixtures live in an isolated mktemp VALARK_HOME; nothing in the repo is touched.
###############################################################################
PASS=0; FAIL=0
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
. "$ROOT/tests/lib/ports.sh"
pass() { PASS=$((PASS + 1)); }
fail() { echo "FAIL: $1" >&2; FAIL=$((FAIL + 1)); }
NODE="$HOME/.local/node/bin/node"; [ -x "$NODE" ] || NODE="$(command -v node 2>/dev/null)"
. "$ROOT/tests/lib/require-cmd.sh"
[ -n "$NODE" ] || missing_cmd node "archive-dirs"

T="$(mktemp -d)"; SRV_PID=""
cleanup() { stop_pids "$SRV_PID"; rm -rf "$T"; }
trap cleanup EXIT
trap_signals

H="$T/home"            # VALARK_HOME: the library folders without a repo-root link
XD="fixture-weights-$$"   # an extra library folder named by VALARK_ARCHIVE_EXTRA_DIRS
mkdir -p "$H/state" "$H/private" "$H/$XD/org" "$T/outside"
printf 'STATE-SECRET\n'   > "$H/state/admin.json"
printf 'PRIVATE-SECRET\n' > "$H/private/key.txt"
printf 'TOPSECRET\n'      > "$T/outside/secret.txt"
printf 'EXTRA-WEIGHTS\n'  > "$H/$XD/org/model.safetensors"
# Library sections: only those the repo root does NOT already link (a dev box may).
SECTIONS=""
for s in software datasets papers 3d-printing; do
    [ -e "$ROOT/$s" ] && continue
    mkdir -p "$H/$s/sub"
    printf 'LIB-%s\n' "$s" > "$H/$s/sub/item.bin"
    SECTIONS="$SECTIONS $s"
done
ln -s "$T/outside/secret.txt" "$H/$XD/org/evil"

PORT=$(free_port); B="http://127.0.0.1:$PORT"
env VALARK_TEST_NO_SPAWN=1 VALARK_COMMISSIONED=1 VALARK_BIND=127.0.0.1 VALARK_DISABLE_KIWIX=1 \
  VALARK_WEB_PORT="$PORT" VALARK_HTTPS_PORT="$(free_port)" VALARK_HOME="$H" VALARK_STATE_DIR="$H/state" \
  VALARK_ARCHIVE_EXTRA_DIRS="$XD,state,private,scripts,web-ui,docs,.git,../outside" \
  VALARK_TOOLS_DIR="$T/tools" VALARK_SOURCES_DIR="$T/sources" \
  VALARK_MODELS_DIR="$T/models" VALARK_CONTENT_DIR="$T/content" \
  "$NODE" "$ROOT/scripts/server.js" "$PORT" >"$T/srv.log" 2>&1 &
SRV_PID=$!
up=0; for i in $(seq 1 30); do sleep 0.4; curl -sf --max-time 2 "$B/api/health" >/dev/null 2>&1 && { up=1; break; }; done
[ "$up" = 1 ] && pass || { fail "server did not start on :$PORT"; cat "$T/srv.log" >&2; echo "archive-dirs: ${PASS} passed, ${FAIL} failed"; exit 1; }

code() { curl -s -o "$T/out" -w '%{http_code}' --max-time 6 "$@"; }

# Library sections serve.
for s in $SECTIONS; do
    c="$(code "$B/api/archive/$s/sub/item.bin")"
    { [ "$c" = 200 ] && grep -q "LIB-$s" "$T/out"; } && pass || fail "/api/archive/$s/… must serve 200 (got $c)"
done
# A configured extra folder serves, GET and HEAD.
c="$(code "$B/api/archive/$XD/org/model.safetensors")"
{ [ "$c" = 200 ] && grep -q EXTRA-WEIGHTS "$T/out"; } && pass || fail "a VALARK_ARCHIVE_EXTRA_DIRS folder must serve 200 (got $c)"
hd="$(curl -sI --max-time 6 "$B/api/archive/$XD/org/model.safetensors")"
{ echo "$hd" | grep -q '^HTTP/1.1 200' && echo "$hd" | grep -qi '^content-length: 14'; } && pass \
    || fail "HEAD on an extra folder file must answer 200 + Content-Length"
# An escaping symlink inside an extra folder is refused.
c="$(code "$B/api/archive/$XD/org/evil")"
[ "$c" = 404 ] && pass || fail "an escaping symlink in a library folder must 404 (got $c)"
grep -q TOPSECRET "$T/out" && fail "the out-of-tree secret must never be streamed" || pass

# Never served, even when configured as extras.
for p in state/admin.json private/key.txt scripts/server.js web-ui/index.html docs/README.md \
         .env .git/HEAD outside/secret.txt data/essentials.tsv tests/test-archive-dirs.sh; do
    c="$(code "$B/api/archive/$p")"
    [ "$c" = 404 ] && pass || fail "/api/archive/$p must 404 (got $c)"
    grep -qE 'STATE-SECRET|PRIVATE-SECRET|TOPSECRET' "$T/out" && fail "/api/archive/$p leaked a secret" || pass
done

echo "archive-dirs: ${PASS} passed, ${FAIL} failed"
[ $FAIL -eq 0 ] && exit 0 || exit 1
