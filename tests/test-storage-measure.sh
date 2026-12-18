#!/bin/bash
###############################################################################
# Test: the storage breakdown converges on a big, slow library (#510).
#
# GET /api/status/storage sizes each tree with `du -sb` in the background. On a
# library with tens of TB of models on spinning disks one du outran its timeout,
# so "AI Models" was dropped and the total read "at least … measured" for good.
# Now a timed-out tree is split into its parts (loose files + one du per child
# folder), every complete figure is persisted in state/storage-measure.json, and
# a tree the pass cannot re-measure is served from its last complete figure with
# measuredAt/ageS and stale:true. A `du` PATH shim makes chosen trees "slow"
# (it sleeps past the 1 s budget set by VALARK_STORAGE_DU_TIMEOUT_S).
#   1. the models root is too slow for one du -> split -> complete, exact bytes
#   2. the figure is persisted, and served at once after a restart
#   3. every du under models is slow -> last complete figure, stale, not dropped
#   4. a fast pass after a change -> the new figure, stale:false
###############################################################################
PASS=0; FAIL=0
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
. "$ROOT/tests/lib/ports.sh"
pass() { PASS=$((PASS + 1)); }
fail() { echo "FAIL: $1" >&2; FAIL=$((FAIL + 1)); }
NODE="$HOME/.local/node/bin/node"; [ -x "$NODE" ] || NODE="$(command -v node 2>/dev/null)"
. "$ROOT/tests/lib/require-cmd.sh"
[ -n "$NODE" ] || missing_cmd node "storage-measure"
REAL_DU="$(command -v du)"

T="$(mktemp -d)"; SRV_PID=""; ALL_PIDS=""
trap 'stop_pids $ALL_PIDS; rm -rf "$T"' EXIT
trap_signals

# Fixture: models/top.gguf + a tree deeper than the split depth (models/d1/d2/d3/d4).
M="$T/models"
mkdir -p "$M/d1/d2/d3/d4" "$T/state" "$T/devstack" "$T/bin"
head -c 1000 /dev/zero > "$M/top.gguf"
head -c 5000 /dev/zero > "$M/d1/d2/d3/d4/f.bin"
MREAL="$(cd "$M" && pwd -P)"

# du shim: sleep past the budget when the measured path matches $SLOW_DU_RE.
cat > "$T/bin/du" <<EOF
#!/bin/bash
last="\${@: -1}"
if [ -n "\$SLOW_DU_RE" ] && [[ "\$last" =~ \$SLOW_DU_RE ]]; then exec sleep 30; fi
exec "$REAL_DU" "\$@"
EOF
chmod +x "$T/bin/du"

start_srv() {  # start_srv <port> <slow-regex>
    env PATH="$T/bin:$PATH" SLOW_DU_RE="$2" VALARK_STORAGE_DU_TIMEOUT_S=1 \
      VALARK_TEST_NO_SPAWN=1 VALARK_COMMISSIONED=1 VALARK_BIND=127.0.0.1 VALARK_DISABLE_KIWIX=1 \
      VALARK_WEB_PORT="$1" VALARK_HTTPS_PORT="$(free_port)" VALARK_STATE_DIR="$T/state" \
      VALARK_MODELS_DIR="$M" VALARK_DEVSTACK_DIR="$T/devstack" \
      "$NODE" "$ROOT/scripts/server.js" "$1" >>"$T/srv.log" 2>&1 &
    SRV_PID=$!; ALL_PIDS="$ALL_PIDS $SRV_PID"
    local i; for i in $(seq 1 40); do sleep 0.25; curl -sf --max-time 2 "http://127.0.0.1:$1/api/health" >/dev/null 2>&1 && return 0; done
    return 1
}
storage() { curl -s --max-time 5 "http://127.0.0.1:$1/api/status/storage"; }
# models <json> -> "bytes stale ageS measuring incomplete" (or "none …")
models() {
    printf '%s' "$1" | "$NODE" -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{let j={};try{j=JSON.parse(s)}catch(_){}
      const c=(j.categories||[]).find(x=>x.key==="models");
      const inc=(j.incomplete||[]).join("|")||"-";
      console.log(c?[c.bytes,c.stale,c.ageS,!!j.measuring,inc,c.measuredAt].join(" "):["none","-","-",!!j.measuring,inc,"-"].join(" "))})'
}
wait_done() {  # wait_done <port> -> last JSON once the pass has finished
    local i j; for i in $(seq 1 60); do j="$(storage "$1")"; printf '%s' "$j" | grep -q '"measuring":false' && { printf '%s' "$j"; return; }; sleep 0.5; done
    printf '%s' "$j"
}

D1="$("$REAL_DU" -sb "$MREAL/d1" | cut -f1)"
EXPECT=$((1000 + D1))

# --- 1. models root too slow for one du: split, complete, exact bytes --------------
P=$(free_port); start_srv "$P" "^${MREAL}\$" || { fail "server 1 did not start"; cat "$T/srv.log" >&2; }
read -r B1 S1 _ _ I1 AT1 <<<"$(models "$(wait_done "$P")")"
[ "$B1" = "$EXPECT" ] && pass || fail "split pass: models bytes $B1, want $EXPECT (top file + du of d1)"
[ "$S1" = false ] && pass || fail "split pass: a complete figure is not stale (got $S1)"
[ "$I1" = "-" ] && pass || fail "split pass: nothing incomplete (got $I1)"
stop_pids $SRV_PID; SRV_PID=""

# --- 2. persisted ---------------------------------------------------------------
"$NODE" -e 'const j=JSON.parse(require("fs").readFileSync(process.argv[1]));
  process.exit(j.categories.models&&j.categories.models.bytes===+process.argv[2]&&j.units.models.split?0:1)' \
  "$T/state/storage-measure.json" "$EXPECT" && pass || fail "state/storage-measure.json holds the models figure and the split marker"

# --- 3. every du under models slow: last complete figure, stale, not dropped --------
P=$(free_port); start_srv "$P" "^${MREAL}" || fail "server 2 did not start"
read -r B2 _ _ M2 I2 _ <<<"$(models "$(storage "$P")")"
[ "$B2" = "$EXPECT" ] && pass || fail "right after a restart the last figure is served at once (got $B2)"
[ "$M2" = true ] && pass || fail "…while a re-measure runs (measuring:true, got $M2)"
read -r B3 S3 A3 _ I3 AT3 <<<"$(models "$(wait_done "$P")")"
[ "$B3" = "$EXPECT" ] && pass || fail "slow pass: models keeps its last complete figure (got $B3)"
[ "$S3" = true ] && pass || fail "slow pass: the figure is marked stale (got $S3)"
[ "$I3" = "-" ] && pass || fail "slow pass: models is not 'incomplete' (got $I3)"
[ "$AT3" = "$AT1" ] && pass || fail "slow pass: measuredAt stays the old measurement's ($AT3 vs $AT1)"
[[ "$A3" =~ ^[0-9]+$ ]] && pass || fail "ageS is a number of seconds (got $A3)"
stop_pids $SRV_PID; SRV_PID=""

# --- 4. a fast pass after a change: the new figure, fresh ---------------------------
head -c 7000 /dev/zero > "$M/d1/more.bin"
sleep 1.1
P=$(free_port); start_srv "$P" "" || fail "server 3 did not start"
read -r B4 S4 _ _ _ AT4 <<<"$(models "$(wait_done "$P")")"
[ "$B4" = "$((EXPECT + 7000))" ] && pass || fail "fast pass: the new figure ($B4, want $((EXPECT + 7000)))"
[ "$S4" = false ] && pass || fail "fast pass: not stale (got $S4)"
[ "$AT4" != "$AT1" ] && pass || fail "fast pass: measuredAt moved on"
stop_pids $SRV_PID; SRV_PID=""

# --- 5. UI: the age note and the "at least" rule ----------------------------------
check_ui() { grep -q "$1" "$ROOT/web-ui/index.html" && pass || fail "$2"; }
check_ui "function storageAgeNote" "web-ui: storageAgeNote() renders a figure's age"
check_ui "note: storageAgeNote(c)" "web-ui: the breakdown legend carries the age note"

echo "storage-measure: ${PASS} passed, ${FAIL} failed"
[ "$FAIL" -eq 0 ]
