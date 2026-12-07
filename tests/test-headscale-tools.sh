#!/bin/bash
###############################################################################
# Test: scripts/tools/headscale.sh, the Headscale mirror (#350), against a stub GitHub
# release download (python http.server on a free port, HEADSCALE_DL_BASE). Invariants:
#   - each Val Ark platform gets its executable as tools/<plat>/headscale/headscale,
#     sha256-checked against checksums.txt, version-stamped, with an INSTALL.txt
#   - platforms Val Ark does not use (freebsd, darwin_amd64, .deb) are never fetched
#   - a re-run downloads nothing; a new release replaces the old in place
#   - a checksum mismatch or a missing platform is a logged ERROR, the bad file is
#     removed, the rest are still mirrored, and the run says PARTIAL
#   - no checksums.txt: nothing is mirrored (never an unverified binary)
###############################################################################
PASS=0; FAIL=0
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
pass() { PASS=$((PASS + 1)); }
fail() { echo "FAIL: $1" >&2; FAIL=$((FAIL + 1)); }
. "$ROOT/tests/lib/require-cmd.sh"; require_python3 "headscale-tools"; require_cmd curl "headscale-tools"
. "$ROOT/tests/lib/ports.sh"
command -v sha256sum >/dev/null 2>&1 || sha256sum() { shasum -a 256 "$@"; }

T="$(mktemp -d)"
cleanup() { stop_pids "${DL_PID:-}"; rm -rf "$T"; }
trap cleanup EXIT; trap_signals

export VAL_ARK_DATA="$T/data" VAL_ARK_CONFIG="$T/none.env" VALARK_TOOLS_DIR="$T/tools" \
       VALARK_STATE_DIR="$T/state" FORCE_COLOR=0 VALARK_DL_RETRIES=1 VALARK_DL_RETRY_DELAY=0
: > "$T/none.env"; mkdir -p "$VAL_ARK_DATA" "$T/state"
SH="$ROOT/scripts/tools/headscale.sh"
bash -n "$SH" && pass || fail "scripts/tools/headscale.sh must parse"

DL="$T/dl"
mk_release() {   # mk_release VERSION -> every upstream file + checksums.txt
    local v="$1" f
    mkdir -p "$DL/v$v"
    for f in linux_amd64 linux_arm64 darwin_arm64 darwin_amd64 freebsd_amd64 linux_amd64.deb; do
        printf 'headscale %s %s binary\n' "$v" "$f" > "$DL/v$v/headscale_${v}_$f"
    done
    ( cd "$DL/v$v" && sha256sum headscale_* > checksums.txt )
}
mk_release 0.30.0
DLP=$(free_port)
python3 -I -m http.server --bind 127.0.0.1 --directory "$DL" "$DLP" >"$T/dl.log" 2>&1 &
DL_PID=$!
for i in $(seq 1 20); do curl -sf -o /dev/null "http://127.0.0.1:$DLP/v0.30.0/checksums.txt" && break; sleep 0.25; done
export HEADSCALE_DL_BASE="http://127.0.0.1:$DLP"
run_tool() { VALARK_STRICT_EXIT=1 HEADSCALE_VERSION="$1" bash "$SH" >"$T/tool.out" 2>&1; }

run_tool 0.30.0; rc=$?
[ "$rc" = 0 ] && pass || fail "a clean mirror must exit 0 (rc=$rc; $(tail -3 "$T/tool.out"))"
grep -q 'ERROR' "$T/tool.out" && fail "a clean mirror must log no ERROR ($(grep ERROR "$T/tool.out"))" || pass
for pair in linux-x86_64:linux_amd64 linux-arm64:linux_arm64 macos-arm64:darwin_arm64; do
    IFS=: read -r plat up <<<"$pair"
    f="$T/tools/$plat/headscale/headscale"
    cmp -s "$f" "$DL/v0.30.0/headscale_0.30.0_$up" && pass || fail "$plat must hold headscale_0.30.0_$up"
    [ -x "$f" ] && pass || fail "$plat/headscale must be executable"
    [ "$(cat "$T/tools/$plat/headscale/.version" 2>/dev/null)" = "0.30.0" ] && pass || fail "$plat must be stamped 0.30.0"
    grep -q "Headscale 0.30.0" "$T/tools/$plat/headscale/INSTALL.txt" 2>/dev/null && grep -q "services/headscale.sh" "$T/tools/$plat/headscale/INSTALL.txt" \
        && pass || fail "$plat must carry an INSTALL.txt naming the Ark service"
done
for f in darwin_amd64 freebsd_amd64 linux_amd64.deb; do
    grep -q "headscale_0.30.0_$f " "$T/dl.log" && fail "no Val Ark platform uses $f; it must not be fetched" || pass
done
ls "$T"/tools/*/headscale/*.part >/dev/null 2>&1 && fail "no .part file may be left behind" || pass
[ -e "$T/tools/windows-x64/headscale" ] && fail "there is no Windows server build to mirror" || pass

# Re-run: nothing re-downloaded.
: > "$T/dl.log"
run_tool 0.30.0
grep -q 'GET /v0.30.0/headscale_0.30.0_linux_amd64 ' "$T/dl.log" && fail "a re-run must not download a current binary again" || pass

# A new release replaces the old one in place.
mk_release 0.31.0
run_tool 0.31.0
cmp -s "$T/tools/linux-arm64/headscale/headscale" "$DL/v0.31.0/headscale_0.31.0_linux_arm64" \
  && [ "$(cat "$T/tools/linux-arm64/headscale/.version")" = "0.31.0" ] && pass || fail "a new release must replace the mirrored one"

# Checksum mismatch on one platform, another missing upstream.
mk_release 0.32.0
printf 'tampered\n' > "$DL/v0.32.0/headscale_0.32.0_linux_arm64"
rm -f "$DL/v0.32.0/headscale_0.32.0_darwin_arm64"
run_tool 0.32.0; rc=$?
grep -q 'ERROR.*headscale linux-arm64: sha256 mismatch' "$T/tool.out" && pass || fail "a checksum mismatch must be a logged ERROR ($(grep -i arm64 "$T/tool.out" | tail -2))"
[ -e "$T/tools/linux-arm64/headscale/headscale" ] && fail "a binary that fails its checksum must be removed" || pass
grep -q 'ERROR.*headscale macos-arm64' "$T/tool.out" && pass || fail "a platform missing upstream must be a logged ERROR"
cmp -s "$T/tools/linux-x86_64/headscale/headscale" "$DL/v0.32.0/headscale_0.32.0_linux_amd64" && pass || fail "the good platforms must still be mirrored"
grep -q 'complete' "$T/tool.out" && fail "a partial mirror must not claim complete" || pass
[ "$rc" = 0 ] && grep -q 'PARTIAL' "$T/tool.out" && pass || fail "a partial mirror must exit 0 and say PARTIAL (rc=$rc)"

# No checksums.txt: nothing unverified is mirrored.
mk_release 0.33.0; rm -f "$DL/v0.33.0/checksums.txt"
run_tool 0.33.0; rc=$?
[ "$rc" -ne 0 ] && grep -q 'ERROR' "$T/tool.out" && pass || fail "no checksums.txt must be a logged ERROR and a failed run (rc=$rc)"
[ "$(cat "$T/tools/linux-x86_64/headscale/.version")" = "0.32.0" ] && ! grep -q 'GET /v0.33.0/headscale_0.33.0_linux_amd64 ' "$T/dl.log" \
    && pass || fail "with no checksums.txt nothing may be downloaded or replaced"

# The lookup fell back to an older pin (rate limit): the newer mirror stays, untouched.
: > "$T/dl.log"
run_tool 0.30.0; rc=$?
[ "$rc" = 0 ] && cmp -s "$T/tools/linux-x86_64/headscale/headscale" "$DL/v0.32.0/headscale_0.32.0_linux_amd64" \
    && [ "$(cat "$T/tools/linux-x86_64/headscale/.version")" = 0.32.0 ] && ! grep -q 'GET /v0.30.0/headscale_0.30.0_linux_amd64 ' "$T/dl.log" \
    && pass || fail "an older requested version must never replace a newer mirror (rc=$rc): $(grep -c GET "$T/dl.log") GETs"

echo "headscale-tools: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
