#!/bin/bash
###############################################################################
# Test: a model's download link is shown only when its file is on the box.
#
# A QA pass found the Models pages linking every catalog variant (models/<cat>/<dir>/
# <file>.gguf) whether or not the file was mirrored, so most links were 404s. Now:
#   A) /api/status/all lists each model folder's finished files (`files`; a .part,
#      an .aria2 control file and the file it controls are left out);
#   B) the REAL modelFilePresent / modelDownloadLink from web-ui/index.html, eval'd in
#      a sandbox, link a present file and say "not on this box" for an absent one
#      (and keep the plain link when the server gave no listing).
###############################################################################
PASS=0; FAIL=0
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
. "$ROOT/tests/lib/ports.sh"
pass() { PASS=$((PASS + 1)); }
fail() { echo "FAIL: $1" >&2; FAIL=$((FAIL + 1)); }
NODE="$HOME/.local/node/bin/node"; [ -x "$NODE" ] || NODE="$(command -v node 2>/dev/null)"
. "$ROOT/tests/lib/require-cmd.sh"
[ -n "$NODE" ] || missing_cmd node "model-links"

SRV_PID=""
T="$(mktemp -d)"; trap 'rm -rf "$T"; stop_pids "$SRV_PID"' EXIT
trap_signals

# --- A) the server lists each model folder's finished files ----------------------
mkdir -p "$T/models/llm/qwen-test" "$T/models/llm/half" "$T/content/zim" "$T/tools" "$T/state"
truncate -s 2000 "$T/models/llm/qwen-test/qwen-test-Q4_K_M.gguf"
truncate -s 2000 "$T/models/llm/half/half-Q8_0.gguf.part"
truncate -s 2000 "$T/models/llm/half/half-Q4_0.gguf"
: > "$T/models/llm/half/half-Q4_0.gguf.aria2"
PORT=$(free_port); B="http://127.0.0.1:$PORT"
env VALARK_TEST_NO_SPAWN=1 VALARK_COMMISSIONED=1 VALARK_MDNS_PUBLISH=none VALARK_BIND=127.0.0.1 VALARK_DISABLE_KIWIX=1 \
    VALARK_WEB_PORT="$PORT" VALARK_HTTPS_PORT="$(free_port)" VALARK_STATE_DIR="$T/state" \
    VALARK_CONTENT_DIR="$T/content" VALARK_MODELS_DIR="$T/models" VALARK_TOOLS_DIR="$T/tools" \
    "$NODE" "$ROOT/scripts/server.js" "$PORT" >"$T/srv.log" 2>&1 &
SRV_PID=$!
up=0; for _ in $(seq 1 24); do sleep 0.5; curl -sf --max-time 2 "$B/api/health" >/dev/null 2>&1 && { up=1; break; }; done
if [ "$up" = 1 ]; then
    curl -s --max-time 60 "$B/api/status/all" > "$T/all.json"
    "$NODE" -e '
      const d = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8")).models || {};
      const q = (d.llm || {})["qwen-test"] || {}, h = (d.llm || {}).half || {};
      const ok = Array.isArray(q.files) && q.files.includes("qwen-test-Q4_K_M.gguf")
              && Array.isArray(h.files) && h.files.length === 0;
      if (!ok) console.error(JSON.stringify(d));
      process.exit(ok ? 0 : 1);
    ' "$T/all.json" && pass || fail "/api/status/all must list finished model files (no .part, no file still being written by aria2)"
else
    fail "server did not start"
fi
stop_pids "$SRV_PID"; SRV_PID=""

# --- B) the UI links only a present file -----------------------------------------
cat > "$T/unit.js" <<'JS'
'use strict';
const fs = require('fs'), vm = require('vm');
const html = fs.readFileSync(process.argv[2], 'utf8');
const grab = (re) => { const m = html.match(re); if (!m) throw new Error('not found: ' + re); return m[0]; };
const fn = (name) => grab(new RegExp('function ' + name + '\\([^)]*\\) \\{[\\s\\S]*?\\n\\}\\n'));
const src = fn('escAttr') + fn('modelFilePresent') + fn('modelDownloadLink');
function link(raw, file) {
    const ctx = { _modelsRaw: raw }; vm.createContext(ctx);
    vm.runInContext(src + ';this.out = modelDownloadLink(' + JSON.stringify(file) + ', "x.gguf", "download-btn-sm");', ctx);
    return ctx.out;
}
const raw = { llm: { 'qwen-test': { size: 2000, files: ['qwen-test-Q4_K_M.gguf'] } } };
let bad = 0;
const check = (ok, msg, got) => { if (!ok) { bad++; console.error('FAIL: ' + msg + '\n  got: ' + got); } };
let h = link(raw, 'llm/qwen-test/qwen-test-Q4_K_M.gguf');
check(/<a href="models\/llm\/qwen-test\/qwen-test-Q4_K_M.gguf" download/.test(h), 'a present file gets a download link', h);
h = link(raw, 'llm/qwen-test/qwen-test-Q8_0.gguf');
check(!/<a /.test(h) && /not on this box/.test(h), 'another quant in the same folder: not on this box', h);
h = link(raw, 'llm/nemotron-nano-9b/Nemotron-Nano-9B-v2-Q8_0.gguf');
check(!/<a /.test(h) && /not on this box/.test(h), 'a folder that is not there: not on this box', h);
h = link(null, 'llm/nemotron-nano-9b/Nemotron-Nano-9B-v2-Q8_0.gguf');
check(/<a /.test(h), 'no server listing (static share): keep the plain link', h);
process.exit(bad ? 1 : 0);
JS
"$NODE" "$T/unit.js" "$ROOT/web-ui/index.html" && pass || fail "model download links only for files that are on the box"
grep -q 'if (data.models) _modelsRaw = data.models;' "$ROOT/web-ui/index.html" && pass \
    || fail "the UI keeps the models scan from /api/status/all"

echo "model-links: ${PASS} passed, ${FAIL} failed"
[ $FAIL -eq 0 ] && exit 0 || exit 1
