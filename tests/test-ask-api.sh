#!/bin/bash
###############################################################################
# Test: "Ask Val Ark" SERVER endpoints (roadmap Phase 8, slice 1 — the on-box
# assistant; issue #67).
#
# Exercises the live HTTP surface OFFLINE, with NO real model:
#   GET  /api/status/ask   — readiness {ready, runtime, model, reason} (no inference)
#   POST /api/ask          — stream the answer as SSE frames; FAIL-SOFT; gated
#
# The runtime is driven with a STUB `llama-completion` on a fake native-tools tree
# plus a fake assistant .gguf, so the REAL argv-spawn path runs (VALARK_TEST_NO_SPAWN
# is deliberately UNSET here). Invariants asserted:
#   * a question returns the streamed stub answer + a terminal `event: done`
#   * FAIL-SOFT: no model / no binary → 200 with a friendly `event: soft`, never 500
#   * READ-GATE: on a Passworded box a non-admin LAN caller is 401'd (POST + status)
#   * NO SHELL INJECTION: `;`, `$(...)`, backticks in the question reach the stub as
#     LITERAL argv text — no file is created/deleted, no command substitution runs
#   * ADMISSION CAP: over the concurrency cap → 503 {busy:true} (never unbounded)
###############################################################################
PASS=0; FAIL=0
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
. "$ROOT/tests/lib/ports.sh"   # free_port / trap_signals: no fixed ports (parallel runs)
pass() { PASS=$((PASS + 1)); }
fail() { echo "FAIL: $1" >&2; FAIL=$((FAIL + 1)); }
NODE="$HOME/.local/node/bin/node"; [ -x "$NODE" ] || NODE="$(command -v node 2>/dev/null)"
. "$ROOT/tests/lib/require-cmd.sh"
[ -n "$NODE" ] || missing_cmd node "ask-api"

ALL_PIDS=""
T="$(mktemp -d)"
cleanup() { stop_pids $ALL_PIDS; rm -rf "$T"; }
trap cleanup EXIT

trap_signals
# Native-tools platform dir the server resolves (mirrors moderation.sh / server.js).
case "$(uname -s)-$(uname -m)" in
  Darwin-*)                 PLAT=macos-arm64 ;;
  Linux-aarch64|Linux-arm64) PLAT=linux-arm64 ;;
  *)                        PLAT=linux-x86_64 ;;
esac

# --- fixture trees ----------------------------------------------------------------
# (1) tools/ with a stub single-shot llama binary. It echoes the -p PROMPT back as the
#     "answer" (so we can prove the raw question arrived), stalls on SLEEPME (so we can
#     exercise the concurrency cap), and on HOLDME streams a token then stays alive for
#     several seconds (so we can disconnect the client mid-stream and observe the slot).
#     It ignores every other flag.
mkdir -p "$T/tools/$PLAT/llama-cpp"
cat > "$T/tools/$PLAT/llama-cpp/llama-completion" <<'EOF'
#!/bin/bash
prompt=""
while [ $# -gt 0 ]; do
  if [ "$1" = "-p" ]; then prompt="$2"; shift 2; else shift; fi
done
case "$prompt" in
  *SLEEPME*) sleep 4 ;;
  *HOLDME*)  printf 'HOLDTOKEN\n'; sleep 8 ;;   # stream a token, then linger (killed on disconnect)
  *SILENTME*) exit 0 ;;                          # a model the runtime can't run: no output at all
  # llama-completion's end marker, split across two stdout writes (#503)
  *ENDME*)   printf 'ENDANSWER done. [end'; sleep 0.3; printf ' of text]\n'; exit 0 ;;
  *BRACKETME*) printf 'see [end] and [end of chapter]\n'; exit 0 ;;   # look-alikes are kept
esac
printf 'STUBANSWER:%s\n' "$prompt"
EOF
chmod +x "$T/tools/$PLAT/llama-cpp/llama-completion"
# empty tools tree (no binary) for the runtime fail-soft case
mkdir -p "$T/tools-empty/$PLAT/llama-cpp"

# (2) models/ with a fake assistant gguf > 10 MB (the >10M floor is verify.sh's filter)
mkdir -p "$T/models/assistant/qwen2.5-1.5b-instruct"
head -c 11000000 /dev/zero > "$T/models/assistant/qwen2.5-1.5b-instruct/model.gguf"
# Non-chat ggufs SMALLER than the real model but over the 10 MB floor: smallest-first
# selection used to pick the vision projector and every answer came back empty. They
# must all be skipped (projector, embedding, vocab-only, a split gguf's later part).
for f in mmproj-F16.gguf nomic-embed-text-v1.5.Q8_0.gguf ggml-vocab-llama.gguf big-chat-00002-of-00002.gguf; do
  truncate -s 10600000 "$T/models/assistant/qwen2.5-1.5b-instruct/$f"
done
# two candidate chat models in llm/ (no assistant/): the smaller one is picked, and the
# status must name the SAME model the answer runs (#503).
mkdir -p "$T/models-two/llm/qwen2.5-1.5b-instruct-gguf" "$T/models-two/llm/llama-3.2-1b-instruct"
truncate -s 14000000 "$T/models-two/llm/qwen2.5-1.5b-instruct-gguf/qwen2.5-1.5b-instruct-q4_k_m.gguf"
truncate -s 12000000 "$T/models-two/llm/llama-3.2-1b-instruct/Llama-3.2-1B-Instruct-Q8_0.gguf"
# empty models tree for the model fail-soft case
mkdir -p "$T/models-empty"
# a models tree holding ONLY a projector (+ embedding): not ready, reason model — never
# an LLM run against a file that can't chat
mkdir -p "$T/models-mmproj/assistant/some-vlm" "$T/models-mmproj/llm/x"
truncate -s 10600000 "$T/models-mmproj/assistant/some-vlm/mmproj-model-f16.gguf"
truncate -s 10600000 "$T/models-mmproj/llm/x/bge-small-embedding.gguf"

mkdir -p "$T/content/zim"

# --- server boot helper (start in the PARENT, track the PID — never in $() ) ------
# boot <name> <port> <toolsdir> <modelsdir> <statedir> [extra env KEY=VAL ...]
boot() {
  local name="$1" port="$2" tools="$3" models="$4" state="$5"; shift 5
  mkdir -p "$state"
  # VALARK_MDNS_PUBLISH=none: this suite needs real spawns (so no NO_SPAWN); say outright
  # that no mDNS publisher may start (#306), or a real one would announce on the LAN.
  env VALARK_COMMISSIONED=1 VALARK_MDNS_PUBLISH=none VALARK_BIND=127.0.0.1 VALARK_DISABLE_KIWIX=1 \
      VALARK_WEB_PORT="$port" VALARK_HTTPS_PORT="$(free_port)" \
      VALARK_ASK_MAX_CONCURRENT=1 \
      VALARK_TOOLS_DIR="$tools" VALARK_MODELS_DIR="$models" \
      VALARK_STATE_DIR="$state" VALARK_CONTENT_DIR="$T/content" \
      "$@" \
      "$NODE" "$ROOT/scripts/server.js" "$port" >"$T/$name.log" 2>&1 &
  local pid=$!; ALL_PIDS="$ALL_PIDS $pid"
  local up=0 i
  for i in $(seq 1 24); do sleep 0.5; curl -sf --max-time 2 "http://127.0.0.1:$port/api/health" >/dev/null 2>&1 && { up=1; break; }; done
  [ "$up" = 1 ] || { fail "$name server did not start on :$port"; return 1; }
  return 0
}
code() { curl -s -o /dev/null -w '%{http_code}' --max-time 8 "$@"; }

###############################################################################
# Server A — full runtime (stub binary + fake model). Happy path, injection, cap.
###############################################################################
PA=$(free_port); BA="http://127.0.0.1:$PA"
boot A "$PA" "$T/tools" "$T/models" "$T/stateA" && pass || true

# --- 1. readiness: ready:true, names surfaced, reason ok --------------------------
S="$(curl -s --max-time 6 "$BA/api/status/ask")"
echo "$S" | grep -q '"ready":true'       && pass || fail "status/ask ready:true when binary+model present (got: $S)"
echo "$S" | grep -q '"reason":"ok"'       && pass || fail "status/ask reason ok (got: $S)"
echo "$S" | grep -q 'llama-completion'     && pass || fail "status/ask surfaces the resolved runtime name (got: $S)"
echo "$S" | grep -q '"model":"model.gguf"'  && pass || fail "status/ask picks the chat model, not a projector/embedding/vocab/split tail (got: $S)"

# --- 2. happy path: a question streams the stub answer + a terminal done ----------
askpost() { curl -s -N --max-time 15 -X POST -H 'Content-Type: application/json' -d "$1" "$BA/api/ask"; }
OUT="$(askpost '{"question":"how do I add a disk?"}')"
echo "$OUT" | grep -q 'STUBANSWER:'        && pass || fail "ask streams the stub answer (got: $OUT)"
echo "$OUT" | grep -q 'event: token'       && pass || fail "ask emits token events"
echo "$OUT" | grep -q 'event: done'        && pass || fail "ask emits a terminal done event"
echo "$OUT" | grep -q 'how do I add a disk' && pass || fail "the question reached the runtime verbatim (got: $OUT)"

# the runtime exits without a word (a model it can't run) → a clear error, not a bare done
SO="$(askpost '{"question":"SILENTME"}')"
echo "$SO" | grep -q 'event: error'         && pass || fail "a silent runtime exit streams an error event (got: $SO)"
echo "$SO" | grep -q 'produced no answer'   && pass || fail "the error says no answer was produced (got: $SO)"

# llama.cpp's "[end of text]" marker is cut from the answer, even split across chunks
# (#503); bracketed look-alikes in an answer stay.
EO="$(askpost '{"question":"ENDME"}')"
echo "$EO" | grep -q 'ENDANSWER done.'      && pass || fail "end-marker answer text is streamed (got: $EO)"
! echo "$EO" | grep -q 'end of text'        && pass || fail "the [end of text] marker is stripped from the stream (got: $EO)"
! echo "$EO" | grep -q 'event: error'       && pass || fail "a stripped marker is not an error (got: $EO)"
JO="$(echo "$EO" | sed -n 's/^data: {"t":"\(.*\)"}$/\1/p' | tr -d '\n')"
[ "$JO" = 'ENDANSWER done.' ]               && pass || fail "joined tokens are exactly the answer (got: '$JO')"
BO="$(askpost '{"question":"BRACKETME"}')"
echo "$BO" | grep -q 'end of chapter'       && pass || fail "a bracketed look-alike is kept (got: $BO)"

# empty question → soft, never a spawn
E="$(askpost '{"question":"   "}')"
echo "$E" | grep -q '"reason":"empty"'     && pass || fail "empty question → soft empty (got: $E)"

# --- 3. NO SHELL INJECTION: metacharacters in the question are inert argv data -----
# Build the body so THIS shell doesn't expand the payload: an unquoted heredoc expands
# only the canary paths ($C*), while \$(...) and \`...\` are written LITERALLY. If the
# server ever built a shell string, the rm/touch/backticks would fire on the box.
C_KEEP="$T/canary_keep";  : > "$C_KEEP"        # must survive (a bare `rm -rf` target)
C_SUB="$T/canary_subst"                         # must NOT appear ($(touch) must not run)
C_TICK="$T/canary_tick"                         # must NOT appear (`touch` must not run)
cat > "$T/inj.json" <<JSON
{"question":"help me now; rm -rf $C_KEEP \$(touch $C_SUB) \`touch $C_TICK\` end"}
JSON
IOUT="$(curl -s -N --max-time 15 -X POST -H 'Content-Type: application/json' --data @"$T/inj.json" "$BA/api/ask")"
echo "$IOUT" | grep -q 'rm -rf'            && pass || fail "injection text must pass through as literal data (got: $IOUT)"
echo "$IOUT" | grep -q 'touch'             && pass || fail "injection substitution text must appear literally, not execute"
[ -e "$C_KEEP" ]                            && pass || fail "SECURITY: bare 'rm -rf' target was deleted — shell executed the question!"
[ ! -e "$C_SUB" ]                           && pass || fail "SECURITY: \$(touch) ran — command substitution executed!"
[ ! -e "$C_TICK" ]                          && pass || fail "SECURITY: backtick touch ran — command substitution executed!"

# --- 4. ADMISSION CAP: over the concurrency cap (=1) → 503 busy, never unbounded ---
curl -s -N --max-time 12 -X POST -H 'Content-Type: application/json' -d '{"question":"SLEEPME please wait"}' "$BA/api/ask" >/dev/null &
SLOWPID=$!; ALL_PIDS="$ALL_PIDS $SLOWPID"
sleep 1                                          # first ask has spawned the stub (in-flight=1)
curl -s -o "$T/busy.out" -w '%{http_code}' --max-time 6 -X POST -H 'Content-Type: application/json' \
     -d '{"question":"quick one"}' "$BA/api/ask" > "$T/busy.code"
[ "$(cat "$T/busy.code")" = 503 ]           && pass || fail "second concurrent ask over cap → 503 (got $(cat "$T/busy.code"))"
grep -q '"busy":true' "$T/busy.out"         && pass || fail "over-cap response says busy (got: $(cat "$T/busy.out"))"
wait "$SLOWPID" 2>/dev/null

# --- 5. CLIENT DISCONNECT frees the admission slot + SIGKILLs the child NOW --------
# Regression for the resource-exhaustion DoS (issue #67): when a LAN/tailnet client
# aborts mid-stream, the spawned child must be SIGKILLed and the admission slot freed
# IMMEDIATELY — not only when the child would finish generating or the ~120s timeout
# reaps it. The disconnect cleanup MUST bind to res.on('close'): handleAsk runs inside
# readBody(req).then(...), so req's 'close' has ALREADY fired at body-end (dead code) —
# only res 'close' fires on the real client disconnect. Cap is 1, so a leaked slot is
# directly observable as a wrongful 503 on the very next ask.
#   * start an ask whose stub streams a token then lingers (HOLDME, in-flight=1)
#   * abort the client mid-stream (curl --max-time closes the socket = disconnect)
#   * assert the lingering child was killed AND a subsequent ask is NOT 503
# This FAILS against the buggy req.on('close') build (slot pinned → 503 / child alive)
# and PASSES with the res.on('close') fix (slot freed promptly → 200 STUBANSWER).
curl -s -N --max-time 1.5 -X POST -H 'Content-Type: application/json' \
     -d '{"question":"HOLDME hang around while I disconnect"}' "$BA/api/ask" >/dev/null 2>&1 &
DPID=$!; ALL_PIDS="$ALL_PIDS $DPID"
sleep 0.8                                         # ask #1 has spawned the stub child (in-flight=1)
wait "$DPID" 2>/dev/null                           # curl hit --max-time → socket closed = client disconnect
sleep 0.9                                          # let the server observe res 'close' → kill child + release slot
# the disconnected child must be gone (SIGKILLed), not still lingering out its sleep
if command -v pgrep >/dev/null 2>&1; then
  [ -z "$(pgrep -f 'HOLDME' 2>/dev/null)" ]   && pass || fail "SECURITY: child not killed on disconnect — HOLDME stub still running (slot pinned)"
else
  pass                                             # no pgrep → rely on the 503 assertion below
fi
# a subsequent ask must NOT be 503 — the slot freed on disconnect, not at child-exit
DCODE="$(curl -s -o "$T/disc.out" -w '%{http_code}' --max-time 8 -X POST \
         -H 'Content-Type: application/json' -d '{"question":"after a disconnect"}' "$BA/api/ask")"
[ "$DCODE" = 503 ] && fail "slot leaked on client disconnect — next ask got 503 (req.on('close') dead-code bug)" || pass
grep -q 'STUBANSWER' "$T/disc.out"          && pass || fail "post-disconnect ask actually ran (slot was free), got: $(cat "$T/disc.out")"

###############################################################################
# Server M — two candidate models: status and the answer name the SAME model (#503).
###############################################################################
PM=$(free_port); BM="http://127.0.0.1:$PM"
if boot M "$PM" "$T/tools" "$T/models-two" "$T/stateM"; then
    SM="$(curl -s --max-time 6 "$BM/api/status/ask")"
    DM="$(curl -s -N --max-time 15 -X POST -H 'Content-Type: application/json' -d '{"question":"which model?"}' "$BM/api/ask" \
          | grep -A1 '^event: done' | sed -n 's/^data: //p')"
    echo "$SM" | grep -q '"model":"Llama-3.2-1B-Instruct-Q8_0.gguf"' && pass || fail "status names the smaller chat model (got: $SM)"
    echo "$SM" | grep -q '"modelId":"llama-3.2-1b-instruct"' && pass || fail "status modelId is the model in use, not the download target (got: $SM)"
    echo "$SM" | grep -q '"getModelId":"qwen2.5-1.5b-instruct-gguf"' && pass || fail "status keeps the get-the-helper target as getModelId (got: $SM)"
    "$NODE" -e 'const s=JSON.parse(process.argv[1]), d=JSON.parse(process.argv[2]);
                process.exit(s.model===d.model && s.modelId===d.modelId ? 0 : 1)' "$SM" "$DM" \
        && pass || fail "status model/modelId == the model the answer used (status: $SM, done: $DM)"
fi

###############################################################################
# Server B — binary present, NO model → FAIL-SOFT reason:model (200, not 500).
###############################################################################
PB=$(free_port); BB="http://127.0.0.1:$PB"
boot B "$PB" "$T/tools" "$T/models-empty" "$T/stateB" && pass || true
echo "$(curl -s --max-time 6 "$BB/api/status/ask")" | grep -q '"reason":"model"' && pass || fail "no-model → status reason model"
c=$(code -X POST -H 'Content-Type: application/json' -d '{"question":"hi"}' "$BB/api/ask")
[ "$c" = 200 ]                              && pass || fail "no-model ask must be 200 (fail-soft), got $c"
MB="$(curl -s -N --max-time 8 -X POST -H 'Content-Type: application/json' -d '{"question":"hi"}' "$BB/api/ask")"
echo "$MB" | grep -q '"reason":"model"'     && pass || fail "no-model ask streams soft reason model (got: $MB)"
echo "$MB" | grep -qi 'Models tab'          && pass || fail "no-model soft message points at the Models tab"
echo "$MB" | grep -q 'STUBANSWER'           && fail "no-model must NOT run any model" || pass

###############################################################################
# Server D — binary present, ONLY a vision projector + an embedding model → not
# ready (reason model), and an ask is fail-soft instead of running the projector.
###############################################################################
PD=$(free_port); BD="http://127.0.0.1:$PD"
boot D "$PD" "$T/tools" "$T/models-mmproj" "$T/stateD" && pass || true
SD="$(curl -s --max-time 6 "$BD/api/status/ask")"
echo "$SD" | grep -q '"ready":false'        && pass || fail "projector-only box → not ready (got: $SD)"
echo "$SD" | grep -q '"reason":"model"'     && pass || fail "projector-only box → reason model (got: $SD)"
MD="$(curl -s -N --max-time 8 -X POST -H 'Content-Type: application/json' -d '{"question":"hi"}' "$BD/api/ask")"
echo "$MD" | grep -q '"reason":"model"'     && pass || fail "projector-only ask streams soft reason model (got: $MD)"
echo "$MD" | grep -q 'STUBANSWER'           && fail "projector-only box must NOT run the projector as an LLM" || pass

###############################################################################
# Server C — no binary at all → FAIL-SOFT reason:runtime (200, not 500).
###############################################################################
PC=$(free_port); BC="http://127.0.0.1:$PC"
boot C "$PC" "$T/tools-empty" "$T/models" "$T/stateC" && pass || true
echo "$(curl -s --max-time 6 "$BC/api/status/ask")" | grep -q '"reason":"runtime"' && pass || fail "no-binary → status reason runtime"
c=$(code -X POST -H 'Content-Type: application/json' -d '{"question":"hi"}' "$BC/api/ask")
[ "$c" = 200 ]                              && pass || fail "no-binary ask must be 200 (fail-soft), got $c"
RC="$(curl -s -N --max-time 8 -X POST -H 'Content-Type: application/json' -d '{"question":"hi"}' "$BC/api/ask")"
echo "$RC" | grep -q '"reason":"runtime"'   && pass || fail "no-binary ask streams soft reason runtime (got: $RC)"
echo "$RC" | grep -q 'llama.cpp'            && pass || fail "no-binary soft message names the missing runtime in plain words (got: $RC)"

###############################################################################
# BitNet: a ternary (i2_s) gguf can't run on stock llama.cpp — llama-completion prints
# nothing and Ask streamed a bare `done`. Selection must skip it for a mainstream
# instruct model, say not-ready when it's the only model, and use it only when a
# BitNet runtime is built.
###############################################################################
mkdir -p "$T/models-bitnet/llm/bitnet-2b-4t" "$T/models-bitnet/llm/qwen2.5-0.5b-instruct" "$T/models-bitnet/llm/misc"
truncate -s 10600000 "$T/models-bitnet/llm/bitnet-2b-4t/ggml-model-i2_s.gguf"        # smallest
truncate -s 10900000 "$T/models-bitnet/llm/misc/some-base-model.Q4_0.gguf"
truncate -s 12000000 "$T/models-bitnet/llm/qwen2.5-0.5b-instruct/qwen2.5-0.5b-instruct-q4_k_m.gguf"
mkdir -p "$T/models-bitonly/llm/bitnet-2b-4t"
truncate -s 10600000 "$T/models-bitonly/llm/bitnet-2b-4t/ggml-model-i2_s.gguf"
PE=$(free_port); BE="http://127.0.0.1:$PE"
if boot E "$PE" "$T/tools" "$T/models-bitnet" "$T/stateE"; then
    SE="$(curl -s --max-time 6 "$BE/api/status/ask")"
    echo "$SE" | grep -q '"model":"qwen2.5-0.5b-instruct-q4_k_m.gguf"' && pass \
        || fail "Ask prefers a mainstream instruct gguf over a BitNet i2_s file (got: $SE)"
fi
PF=$(free_port); BF="http://127.0.0.1:$PF"
if boot F "$PF" "$T/tools" "$T/models-bitonly" "$T/stateF"; then
    SF="$(curl -s --max-time 6 "$BF/api/status/ask")"
    echo "$SF" | grep -q '"ready":false'    && pass || fail "BitNet-only box with stock llama.cpp → not ready (got: $SF)"
    echo "$SF" | grep -q 'BitNet'           && pass || fail "not-ready status says why in plain words (got: $SF)"
    MF="$(curl -s -N --max-time 8 -X POST -H 'Content-Type: application/json' -d '{"question":"hi"}' "$BF/api/ask")"
    echo "$MF" | grep -q 'event: soft'      && pass || fail "BitNet-only ask is a soft not-ready message (got: $MF)"
    echo "$MF" | grep -q 'STUBANSWER'       && fail "BitNet file must not be run on stock llama.cpp" || pass
fi
# a BUILT BitNet runtime makes the ternary model usable (with that runtime)
mkdir -p "$T/tools-bitnet/$PLAT/llama-cpp" "$T/tools-bitnet/$PLAT/bitnet/build/bin"
cp "$T/tools/$PLAT/llama-cpp/llama-completion" "$T/tools-bitnet/$PLAT/llama-cpp/"
printf '#!/bin/bash\n[ "$1" = --help ] && { echo "-cnv,  --conversation"; exit 0; }\necho BITNETANSWER\n' \
    > "$T/tools-bitnet/$PLAT/bitnet/build/bin/llama-cli"
chmod +x "$T/tools-bitnet/$PLAT/bitnet/build/bin/llama-cli"
PG=$(free_port); BG="http://127.0.0.1:$PG"
if boot G "$PG" "$T/tools-bitnet" "$T/models-bitonly" "$T/stateG"; then
    MG="$(curl -s -N --max-time 8 -X POST -H 'Content-Type: application/json' -d '{"question":"hi"}' "$BG/api/ask")"
    echo "$MG" | grep -q 'BITNETANSWER'     && pass || fail "with a BitNet runtime built, the i2_s model runs on it (got: $MG)"
fi

###############################################################################
# Server D — Passworded + remote client → READ-GATE 401 (POST + status).
###############################################################################
"$NODE" -e 'const a=require(process.argv[1]);const d=process.argv[2];a.setPassword("askpass12","admin",d);a.setUseMode("passworded",d);' \
    "$ROOT/scripts/lib/auth.js" "$T/stateD"
PD=$(free_port); BD="http://127.0.0.1:$PD"
boot D "$PD" "$T/tools" "$T/models" "$T/stateD" VALARK_TEST_FORCE_REMOTE=1 && pass || true
[ "$(code -X POST -H 'Content-Type: application/json' -d '{"question":"hi"}' "$BD/api/ask")" = 401 ] \
    && pass || fail "POST /api/ask must be 401 for a non-admin on a Passworded box"
[ "$(code "$BD/api/status/ask")" = 401 ] \
    && pass || fail "GET /api/status/ask must be 401 (read-gated) on a Passworded box"
# an admin session gets through the gate (proves 401 above is the gate, not a broken route)
curl -s -c "$T/cjD" -X POST -H 'Content-Type: application/json' -d '{"password":"askpass12"}' "$BD/api/auth/login" >/dev/null
[ "$(code -b "$T/cjD" "$BD/api/status/ask")" = 200 ] \
    && pass || fail "signed-in admin can read /api/status/ask on a Passworded box"


###############################################################################
# Server L — the only runtime is a llama-cli as of b12977: a chat-only REPL with no -cnv
# switch, which would stream its screen output as the answer (#465). Ask must not use it:
# not ready, a soft reason, and never its output.
###############################################################################
mkdir -p "$T/tools-cli/$PLAT/llama-cpp"
cat > "$T/tools-cli/$PLAT/llama-cpp/llama-cli" <<'EOF'
#!/bin/bash
[ "$1" = --help ] && { echo "-st,   --single-turn"; exit 0; }
echo "Loading model... REPLSCREEN"
EOF
chmod +x "$T/tools-cli/$PLAT/llama-cpp/llama-cli"
# and an older llama-cli that still has the switch: used, with -no-cnv
mkdir -p "$T/tools-oldcli/$PLAT/llama-cpp"
cat > "$T/tools-oldcli/$PLAT/llama-cpp/llama-cli" <<'EOF'
#!/bin/bash
[ "$1" = --help ] && { echo "-cnv,  --conversation, -no-cnv, --no-conversation"; exit 0; }
case " $* " in *" -no-cnv "*) echo OLDCLIANSWER ;; *) echo "missing -no-cnv" ;; esac
EOF
chmod +x "$T/tools-oldcli/$PLAT/llama-cpp/llama-cli"
PL=$(free_port)
if boot L "$PL" "$T/tools-cli" "$T/models" "$T/stateL"; then
    S="$(curl -s --max-time 6 "http://127.0.0.1:$PL/api/status/ask")"
    echo "$S" | grep -q '"ready":false' && pass || fail "a chat-only llama-cli is not a usable Ask runtime (got: $S)"
    O="$(curl -s -N --max-time 15 -X POST -H 'Content-Type: application/json' -d '{"question":"hello?"}' "http://127.0.0.1:$PL/api/ask")"
    ! echo "$O" | grep -q 'REPLSCREEN' && pass || fail "Ask must never stream a REPL's screen output (got: $O)"
fi
PO=$(free_port)
if boot O "$PO" "$T/tools-oldcli" "$T/models" "$T/stateO"; then
    O="$(curl -s -N --max-time 15 -X POST -H 'Content-Type: application/json' -d '{"question":"hello?"}' "http://127.0.0.1:$PO/api/ask")"
    echo "$O" | grep -q 'OLDCLIANSWER' && pass || fail "an older llama-cli with the switch is used, with -no-cnv (got: $O)"
fi

echo "ask-api: ${PASS} passed, ${FAIL} failed"
[ $FAIL -eq 0 ] && exit 0 || exit 1
