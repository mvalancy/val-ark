#!/bin/bash
###############################################################################
# Test: served packages manifest — GET /api/packages (#89 slice 1).
#
# The manifest lists what THIS box can hand out RIGHT NOW (present inventory):
# app/tool archives, the self-replication source bundle/tarball/node runtimes,
# on-disk models, and complete ZIMs — as relative URLs + metadata only. This
# exercises the assembly logic against a populated fake mirror (sizes, ids,
# versions from .version markers, sha256 from a precomputed SHA256SUMS), the
# empty-box tolerance (never a crash), and the read-gate (401 on a Passworded
# LAN). Distinct from /api/catalog/* (the upstream not-yet-downloaded feed).
###############################################################################
PASS=0; FAIL=0
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
. "$ROOT/tests/lib/ports.sh"   # free_port / trap_signals: no fixed ports (parallel runs)
pass() { PASS=$((PASS + 1)); }
fail() { echo "FAIL: $1" >&2; FAIL=$((FAIL + 1)); }
NODE="$HOME/.local/node/bin/node"; [ -x "$NODE" ] || NODE="$(command -v node 2>/dev/null)"
. "$ROOT/tests/lib/require-cmd.sh"
[ -n "$NODE" ] || missing_cmd node "packages"

T="$(mktemp -d)"; SRV_PID=""; ALL_PIDS=""
trap 'stop_pids $ALL_PIDS; rm -rf "$T"' EXIT

trap_signals
# --- Build a populated fake mirror (all four package kinds) -------------------
mkdir -p "$T/tools/linux-x86_64/helix" "$T/models/llm/qwen2.5" \
         "$T/content/zim" "$T/sources/val-ark" "$T/state"
# App: a tool dir with a binary + a .version marker.
head -c 400000 /dev/zero > "$T/tools/linux-x86_64/helix/hx"
printf 'v25.01\n' > "$T/tools/linux-x86_64/helix/.version"
# App in a WRAPPER dir (piper/onnxruntime/vosk style: tools/<plat>/<tool>/<tool>/<files>) — the old
# shallow size read 0 B for it (and the status scan called it "empty": the piper-tts bug).
mkdir -p "$T/tools/linux-arm64/wrapped/wrapped/bin"
head -c 300000 /dev/zero > "$T/tools/linux-arm64/wrapped/wrapped/bin/wrapped"
# A platform that holds only an INSTALL.txt guide is not a downloadable app.
mkdir -p "$T/tools/macos-arm64/guideonly"
echo "install it yourself" > "$T/tools/macos-arm64/guideonly/INSTALL.txt"
# Model: a multi-file dir AND a single .gguf file.
head -c 1200000 /dev/zero > "$T/models/llm/qwen2.5/model.gguf"
head -c 500000  /dev/zero > "$T/models/llm/tiny.gguf"
# Content: one complete ZIM + one still-downloading .part that must NOT be listed.
head -c 3000000 /dev/zero > "$T/content/zim/wikipedia_en_all_mini.zim"
head -c 111     /dev/zero > "$T/content/zim/incomplete.zim.part"
# In-progress app/model entries that must NEVER be advertised as ready (#89):
#  - a partial single-file model download (*.part) inside a category dir
head -c 222 /dev/zero > "$T/models/llm/downloading.gguf.part"
#  - a tool dir mid-extraction: holds only download_and_extract's .tmp_* archive temp
mkdir -p "$T/tools/linux-x86_64/half-extracted"
head -c 333 /dev/zero > "$T/tools/linux-x86_64/half-extracted/.tmp_half.tar.gz"
#  - a model dir mid-extraction (same .tmp_* discipline)
mkdir -p "$T/models/llm/half-model"
head -c 444 /dev/zero > "$T/models/llm/half-model/.tmp_half.gguf.tar.gz"
# Top-level single .gguf directly under the model root (flat layout, #89) — IS a
# package; a top-level *.gguf.part partial stays excluded by the .gguf suffix test.
head -c 800000 /dev/zero > "$T/models/toplevel.gguf"
head -c 555    /dev/zero > "$T/models/incomplete-top.gguf.part"
# A disk tidy-up leaves `<name>.stale-loose-copy-<stamp>` duplicates beside the real copy:
# never a package (app, model dir, model file or ZIM), never listed.
mkdir -p "$T/tools/linux-x86_64/helix.stale-loose-copy-20260101" "$T/models/llm/qwen2.5.stale-loose-copy-1"
head -c 4096 /dev/zero > "$T/tools/linux-x86_64/helix.stale-loose-copy-20260101/hx"
head -c 4096 /dev/zero > "$T/models/llm/qwen2.5.stale-loose-copy-1/model.gguf"
head -c 4096 /dev/zero > "$T/models/llm/tiny.gguf.stale-loose-copy-2"
head -c 4096 /dev/zero > "$T/models/old.stale-loose-copy-3.gguf"
head -c 4096 /dev/zero > "$T/content/zim/wiki.stale-loose-copy-4.zim"
# Source: the self-replication bundle + tarball + a node runtime + real SHA256SUMS.
head -c 900000  /dev/zero > "$T/sources/val-ark/val-ark.bundle"
head -c 700000  /dev/zero > "$T/sources/val-ark/val-ark-latest.tar.gz"
head -c 600000  /dev/zero > "$T/sources/val-ark/node-linux-x86_64.tar.gz"
printf 'ref=1.2.3\ncommit=deadbee\n' > "$T/sources/val-ark/VERSION"
( cd "$T/sources/val-ark" && sha256sum val-ark.bundle val-ark-latest.tar.gz node-linux-x86_64.tar.gz > SHA256SUMS )
BUNDLE_SHA="$(awk '/val-ark.bundle$/{print $1}' "$T/sources/val-ark/SHA256SUMS")"

# Start the server in the PARENT shell (never in $(...) — a command-substitution
# subshell would strip $! and leak the background server), tracking its PID.
start_srv() {  # start_srv <port> <state-dir>  (mirror dirs come from TOOLS/SOURCES/MODELS/CONTENT)
    local port="$1" sd="$2"
    # Unique HTTPS port per server so the throwaway TLS listener never collides
    # with a live Ark's 8443 (or another test server) on the same box.
    # `env` (not a bare assignment prefix) so the conditional ${FORCE_REMOTE:+…}
    # expansion is parsed as a VAR=val arg at runtime — an expansion that produces
    # `VAR=val` is NOT recognized as a shell assignment prefix and would otherwise
    # be run as a command ("VALARK_TEST_FORCE_REMOTE=1: command not found").
    env VALARK_TEST_NO_SPAWN=1 VALARK_COMMISSIONED=1 VALARK_BIND=127.0.0.1 VALARK_DISABLE_KIWIX=1 \
      VALARK_WEB_PORT="$port" VALARK_HTTPS_PORT="$(free_port)" VALARK_STATE_DIR="$sd" \
      VALARK_TOOLS_DIR="$TOOLS" VALARK_SOURCES_DIR="$SOURCES" \
      VALARK_MODELS_DIR="$MODELS" VALARK_CONTENT_DIR="$CONTENT" \
      ${FORCE_REMOTE:+VALARK_TEST_FORCE_REMOTE=1} \
      "$NODE" "$ROOT/scripts/server.js" "$port" >"$sd/srv.log" 2>&1 &
    SRV_PID=$!; ALL_PIDS="$ALL_PIDS $SRV_PID"
}
# Poll /api/health (never read-gated) until the server answers; echoes 1/0.
wait_up() {
    local b="http://127.0.0.1:$1" up=0 i
    for i in $(seq 1 30); do sleep 0.4; curl -sf --max-time 2 "$b/api/health" >/dev/null 2>&1 && { up=1; break; }; done
    echo "$up"
}

# --- 1. Populated mirror: manifest shape + all four kinds ---------------------
TOOLS="$T/tools" SOURCES="$T/sources" MODELS="$T/models" CONTENT="$T/content"
PORT=$(free_port); B="http://127.0.0.1:$PORT"
start_srv "$PORT" "$T/state"; [ "$(wait_up "$PORT")" = 1 ] && pass || { fail "server did not start on :$PORT"; echo "packages: ${PASS} passed, ${FAIL} failed"; exit 1; }

PK="$(curl -s --max-time 6 "$B/api/packages")"
echo "$PK" | "$NODE" -e '
  let s=""; process.stdin.on("data",d=>s+=d).on("end",()=>{
    const j=JSON.parse(s);
    const ok = j && typeof j.generatedAt==="string" && typeof j.count==="number"
            && Array.isArray(j.packages) && j.count===j.packages.length
            && j.packages.every(p=>p.id&&p.name&&p.kind&&typeof p.size==="number"
                                 && typeof p.url==="string" && p.url.startsWith("/"));
    process.exit(ok?0:1);
  });' && pass || fail "manifest must be {generatedAt,count,packages[]} with id/name/kind/size/relative-url per row"

# Per-kind assertions (kind, size, url, version, sha256) via one node pass.
echo "$PK" | BUNDLE_SHA="$BUNDLE_SHA" "$NODE" -e '
  let s=""; process.stdin.on("data",d=>s+=d).on("end",()=>{
    const j=JSON.parse(s); const P=j.packages;
    const by=id=>P.find(p=>p.id===id);
    const app=by("app:linux-x86_64:helix");
    const modDir=by("model:llm:qwen2.5"), modFile=by("model:llm:tiny.gguf");
    const zim=by("content:wikipedia_en_all_mini.zim");
    const bundle=by("source:val-ark.bundle"), tar=by("source:val-ark-latest.tar.gz");
    const node=by("source:node-linux-x86_64.tar.gz");
    const topModel=by("model:toplevel.gguf");
    const checks = {
      app:        app && app.kind==="app" && app.platform==="linux-x86_64" && app.version==="v25.01"
                    && app.size===400000 && app.url==="/api/archive/tools/linux-x86_64/helix",
      modelDir:   modDir && modDir.kind==="model" && modDir.size===1200000
                    && modDir.url==="/api/archive/models/llm/qwen2.5",
      modelFile:  modFile && modFile.kind==="model" && modFile.size===500000,
      zim:        zim && zim.kind==="content" && zim.size===3000000
                    && zim.url==="/api/archive/content/zim/wikipedia_en_all_mini.zim",
      // #89: a top-level single .gguf under the model root IS surfaced (flat layout).
      topLevelGguf: topModel && topModel.kind==="model" && topModel.size===800000
                    && topModel.url==="/api/archive/models/toplevel.gguf",
      wrapped:    by("app:linux-arm64:wrapped") && by("app:linux-arm64:wrapped").size>=300000,
      noGuideOnly: !by("app:macos-arm64:guideonly"),
      noPart:     !P.some(p=>String(p.name).includes(".part")),
      // #89: no in-progress entry is advertised — no *.part row (partial single-file),
      // no .tmp_* leak, and neither mid-extraction dir (holding only a .tmp_* temp).
      noInProgress: !by("model:llm:downloading.gguf.part") && !by("model:incomplete-top.gguf.part")
                    && !by("app:linux-x86_64:half-extracted") && !by("model:llm:half-model")
                    && !P.some(p=>String(p.name).endsWith(".part") || String(p.name).includes(".tmp_")),
      bundle:     bundle && bundle.kind==="source" && bundle.version==="1.2.3"
                    && bundle.sha256===process.env.BUNDLE_SHA && bundle.url==="/sources/val-ark/val-ark.bundle",
      tarball:    tar && tar.kind==="source" && typeof tar.sha256==="string",
      nodeRt:     node && node.kind==="source" && node.platform==="linux-x86_64",
      noStaleLooseCopy: !P.some(p=>String(p.name).includes(".stale-loose-copy-")),
    };
    const bad = Object.entries(checks).filter(([k,v])=>!v).map(([k])=>k);
    if (bad.length) { console.error("failing checks: "+bad.join(",")); process.exit(1); }
    process.exit(0);
  });' && pass || fail "manifest rows must carry correct kind/size/url/version and sha256 (from SHA256SUMS), surface top-level .gguf, and exclude .part/in-progress/stale-loose-copy entries"

# No host filesystem paths or absolute host URLs may leak into the manifest.
echo "$PK" | grep -qE '"/home/|'"$T"'|http://127|http://localhost|/tmp/' && fail "manifest must not leak filesystem paths / absolute host URLs" || pass
stop_pids "$SRV_PID"; SRV_PID=""

# --- 2. Bare box (empty trees): partial/empty list, never a crash ------------
mkdir -p "$T/empty/tools" "$T/empty/sources" "$T/empty/models" "$T/empty/content/zim" "$T/state2"
TOOLS="$T/empty/tools" SOURCES="$T/empty/sources" MODELS="$T/empty/models" CONTENT="$T/empty/content"
PORT=$(free_port); B="http://127.0.0.1:$PORT"
start_srv "$PORT" "$T/state2"; [ "$(wait_up "$PORT")" = 1 ] && pass || fail "server did not start on :$PORT (empty box)"
E="$(curl -s --max-time 6 "$B/api/packages")"
echo "$E" | "$NODE" -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{const j=JSON.parse(s);process.exit(j.count===0&&Array.isArray(j.packages)&&j.packages.length===0?0:1)})' \
    && pass || fail "an empty box must return {count:0,packages:[]} (never a crash)"
stop_pids "$SRV_PID"; SRV_PID=""

# --- 3. Read-gate: 401 for an un-authed LAN visitor on a Passworded box -------
mkdir -p "$T/s3"
"$NODE" -e 'const a=require(process.argv[1]);const d=process.argv[2];a.setPassword("packpass","admin",d);a.setUseMode("passworded",d);' \
    "$ROOT/scripts/lib/auth.js" "$T/s3"
TOOLS="$T/tools" SOURCES="$T/sources" MODELS="$T/models" CONTENT="$T/content"
PORT=$(free_port); B="http://127.0.0.1:$PORT"; FORCE_REMOTE=1
start_srv "$PORT" "$T/s3"; [ "$(wait_up "$PORT")" = 1 ] && pass || fail "server did not start on :$PORT (passworded)"
CODE="$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 "$B/api/packages")"
[ "$CODE" = "401" ] && pass || fail "/api/packages must be read-gated (401) on a Passworded LAN, got $CODE"
unset FORCE_REMOTE
stop_pids "$SRV_PID"; SRV_PID=""

# --- 4. A tools OVERLAY over a library (#502) --------------------------------
# A box can point VALARK_TOOLS_DIR at an overlay: real (writable) copies of the community
# service sources, every other platform dir and tool a SYMLINK into the library's tools/,
# which is what ROOT/tools (and so /api/archive/tools) serves. Containing each entry against
# the overlay alone dropped every symlinked tool: Downloads showed only the service sources.
# The models tree carries a huggingface/<org>/<repo> namespace and an Ollama store, which
# must not turn into "<org>, 0 B" / "blobs" / "manifests" rows. Runs a COPY of scripts/ so
# ROOT/tools can be a symlink without touching this checkout.
R4="$T/r4"; L4="$T/lib4"; O4="$T/overlay4"
mkdir -p "$R4/scripts" "$L4/tools/linux-x86_64/audacity" "$L4/tools/linux-x86_64/llama-cpp" \
         "$L4/tools/linux-arm64/whisper-cpp" "$L4/tools/linux-x86_64/chat" "$O4/linux-x86_64/chat" \
         "$T/m4/huggingface/0rg/repo-a" "$T/m4/huggingface/0rg/repo-b/sub" "$T/m4/huggingface/emptyorg/emptyrepo" \
         "$T/m4/ollama/blobs" "$T/m4/ollama/manifests/registry.example/library/m" "$T/m4/llm/qwen" \
         "$T/s4/sources" "$T/s4/content/zim" "$T/s4/state"
cp -r "$ROOT/scripts/." "$R4/scripts/"; cp "$ROOT/VERSION" "$R4/VERSION" 2>/dev/null
rm -rf "${R4:?}/scripts/node_modules" 2>/dev/null
ln -s "$L4/tools" "$R4/tools"; ln -s "$T/m4" "$R4/models"   # the served roots, as valark_ensure_layout links them
head -c 410000 /dev/zero > "$L4/tools/linux-x86_64/audacity/audacity"
head -c 420000 /dev/zero > "$L4/tools/linux-x86_64/llama-cpp/llama-cli"
head -c 430000 /dev/zero > "$L4/tools/linux-arm64/whisper-cpp/whisper-cli"
head -c 1000   /dev/zero > "$L4/tools/linux-x86_64/chat/run.sh"
head -c 2000   /dev/zero > "$O4/linux-x86_64/chat/run.sh"                       # the overlay's own copy
ln -s "$L4/tools/linux-x86_64/audacity"  "$O4/linux-x86_64/audacity"           # entry symlinks into the library
ln -s "$L4/tools/linux-x86_64/llama-cpp" "$O4/linux-x86_64/llama-cpp"
ln -s "$L4/tools/linux-arm64"            "$O4/linux-arm64"                     # a whole platform symlinked
mkdir -p "$T/outside4"; head -c 999 /dev/zero > "$T/outside4/x"; ln -sfn "$T/outside4" "$O4/linux-x86_64/evil"
head -c 510000 /dev/zero > "$T/m4/huggingface/0rg/repo-a/model.safetensors"
head -c 100    /dev/zero > "$T/m4/huggingface/0rg/repo-b/README.md"
head -c 520000 /dev/zero > "$T/m4/ollama/blobs/sha256-aaa"
head -c 50     /dev/zero > "$T/m4/ollama/manifests/registry.example/library/m/latest"
head -c 530000 /dev/zero > "$T/m4/llm/qwen/model.gguf"
PORT=$(free_port); B="http://127.0.0.1:$PORT"
env VALARK_TEST_NO_SPAWN=1 VALARK_COMMISSIONED=1 VALARK_BIND=127.0.0.1 VALARK_DISABLE_KIWIX=1 \
  VAL_ARK_DATA="$R4" VALARK_WEB_PORT="$PORT" VALARK_HTTPS_PORT="$(free_port)" VALARK_STATE_DIR="$T/s4/state" \
  VALARK_TOOLS_DIR="$O4" VALARK_SOURCES_DIR="$T/s4/sources" VALARK_MODELS_DIR="$T/m4" VALARK_CONTENT_DIR="$T/s4/content" \
  "$NODE" "$R4/scripts/server.js" "$PORT" >"$T/s4/srv.log" 2>&1 &
SRV_PID=$!; ALL_PIDS="$ALL_PIDS $SRV_PID"
[ "$(wait_up "$PORT")" = 1 ] && pass || fail "server did not start on :$PORT (overlay)"
P4="$(curl -s --max-time 10 "$B/api/packages")"
echo "$P4" | "$NODE" -e '
  let s=""; process.stdin.on("data",d=>s+=d).on("end",()=>{
    const P=JSON.parse(s).packages; const by=id=>P.find(p=>p.id===id);
    const ids=P.map(p=>p.id);
    const checks = {
      symlinkedEntry:   by("app:linux-x86_64:audacity") && by("app:linux-x86_64:audacity").size===410000,
      symlinkedEntry2:  !!by("app:linux-x86_64:llama-cpp"),
      symlinkedPlatform: by("app:linux-arm64:whisper-cpp") && by("app:linux-arm64:whisper-cpp").url==="/api/archive/tools/linux-arm64/whisper-cpp",
      overlayCopy:      !!by("app:linux-x86_64:chat"),
      noDuplicates:     new Set(ids).size===ids.length,
      noEscape:         !by("app:linux-x86_64:evil"),
      hfRepo:           by("model:huggingface:0rg/repo-a") && by("model:huggingface:0rg/repo-a").size===510000
                          && by("model:huggingface:0rg/repo-a").url==="/api/archive/models/huggingface/0rg/repo-a",
      hfRepoSmall:      !!by("model:huggingface:0rg/repo-b"),
      noHfOrgRow:       !by("model:huggingface:0rg") && !by("model:huggingface:emptyorg"),
      noEmptyRepo:      !by("model:huggingface:emptyorg/emptyrepo"),
      ollamaOneRow:     by("model:ollama") && by("model:ollama").size===520000
                          && !P.some(p=>/^model:ollama:/.test(p.id)),
      plainModel:       !!by("model:llm:qwen"),
    };
    const bad = Object.entries(checks).filter(([k,v])=>!v).map(([k])=>k);
    if (bad.length) { console.error("failing checks: "+bad.join(",")+"\n"+ids.join(" ")); process.exit(1); }
  });' && pass || fail "#502: tools behind an overlay of symlinks and huggingface/<org>/<repo> models must be listed correctly"
# Every listed app URL downloads (HEAD) from the served root: the manifest and the archive agree.
for u in $(echo "$P4" | "$NODE" -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{for(const p of JSON.parse(s).packages) if(p.kind==="app"||p.id.startsWith("model:huggingface")) console.log(p.url)})'); do
    c="$(curl -s -o /dev/null -I -w '%{http_code}' --max-time 5 "$B$u")"
    [ "$c" = 200 ] && pass || fail "#502: listed $u must download (HEAD 200), got $c"
done
stop_pids "$SRV_PID"; SRV_PID=""

# --- 5. First call after a restart answers fast (a slow library walk) ----------
# On a big library the inventory walk took ~50 s while the storage measurement ran, and the
# first GET /api/packages waited for all of it. Now: no saved inventory → what the build has
# found so far after a short wait, building: true; the finished list is saved to
# state/packages.json; after a restart that saved list is answered at once (stale: true,
# building: true) while the rebuild runs. VALARK_TEST_PACKAGES_DELAY_MS stalls the walk
# before its ZIM step, so the partial answer has the apps but not the ZIM yet.
TOOLS="$T/tools" SOURCES="$T/sources" MODELS="$T/models" CONTENT="$T/content"
mkdir -p "$T/s5"
SLOW_MS=5000   # the stalled walk (ms); not a port, so kept out of the VAR=NNNN form port-hygiene flags
jq_node() { "$NODE" -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{const j=JSON.parse(s);const f=new Function("j",process.argv[1]);process.exit(f(j)?0:1)})' "$1"; }
PORT=$(free_port); B="http://127.0.0.1:$PORT"
VALARK_TEST_PACKAGES_DELAY_MS=$SLOW_MS VALARK_PACKAGES_FIRST_WAIT_MS=800 start_srv "$PORT" "$T/s5"
[ "$(wait_up "$PORT")" = 1 ] && pass || fail "server did not start on :$PORT (slow walk)"
t0=$(date +%s%N); P5="$(curl -s --max-time 10 "$B/api/packages")"; ms=$(( ($(date +%s%N) - t0) / 1000000 ))
[ "$ms" -lt 3000 ] && pass || fail "first /api/packages on a slow walk must answer in under 3 s (took ${ms} ms)"
echo "$P5" | jq_node 'return j.building===true && j.count===j.packages.length
    && j.packages.some(p=>p.id==="app:linux-x86_64:helix") && !j.packages.some(p=>p.kind==="content")' \
  && pass || fail "first call: partial list (apps, no ZIM yet) with building:true — got: $(echo "$P5" | head -c 300)"
done5=""
for i in $(seq 1 40); do
    P5="$(curl -s --max-time 10 "$B/api/packages")"
    echo "$P5" | jq_node 'return !j.building && j.packages.some(p=>p.kind==="content")' && { done5=1; break; }
    sleep 0.5
done
[ -n "$done5" ] && pass || fail "the background build must land: full list, building gone"
[ -s "$T/s5/packages.json" ] && jq_node 'return j.packages.some(p=>p.id==="content:wikipedia_en_all_mini.zim")' < "$T/s5/packages.json" \
  && pass || fail "the finished inventory must be saved to state/packages.json"
stop_pids "$SRV_PID"; SRV_PID=""
# Restart: the saved inventory answers at once, flagged, while the rebuild runs.
PORT=$(free_port); B="http://127.0.0.1:$PORT"
VALARK_TEST_PACKAGES_DELAY_MS=$SLOW_MS VALARK_PACKAGES_FIRST_WAIT_MS=$SLOW_MS start_srv "$PORT" "$T/s5"
[ "$(wait_up "$PORT")" = 1 ] && pass || fail "server did not restart on :$PORT"
t0=$(date +%s%N); P5="$(curl -s --max-time 10 "$B/api/packages")"; ms=$(( ($(date +%s%N) - t0) / 1000000 ))
[ "$ms" -lt 2000 ] && pass || fail "after a restart the saved inventory must answer at once (took ${ms} ms)"
echo "$P5" | jq_node 'return j.building===true && j.stale===true && j.packages.some(p=>p.kind==="content")' \
  && pass || fail "after a restart: the saved full list with building:true, stale:true — got: $(echo "$P5" | head -c 300)"
P5b="$(curl -s --max-time 10 "$B/api/packages")"
echo "$P5b" | jq_node 'return j.building===true && j.stale===true' && pass || fail "a second call during the rebuild is still flagged building"
done5=""
for i in $(seq 1 40); do
    P5="$(curl -s --max-time 10 "$B/api/packages")"
    echo "$P5" | jq_node 'return !j.building && !j.stale && j.packages.some(p=>p.kind==="content")' && { done5=1; break; }
    sleep 0.5
done
[ -n "$done5" ] && pass || fail "after a restart the rebuild must replace the saved list (no building/stale)"
stop_pids "$SRV_PID"; SRV_PID=""

echo "packages: ${PASS} passed, ${FAIL} failed"
[ $FAIL -eq 0 ] && exit 0 || exit 1
