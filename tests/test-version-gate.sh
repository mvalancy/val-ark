#!/bin/bash
###############################################################################
# Test: scripts/tools/_common.sh version helpers (#443). Invariants:
#   - _version_newer ignores a leading v, and ranks a release above its own pre-release or
#     suffixed build (1.0.0 > 1.0.0-rc1), so a wrong "newer" never freezes a mirror; tags with
#     the same name before the version (Audacity-, server-...) compare by that version (#455)
#   - version_gate records a dir where it kept a newer mirror; download_file and
#     download_and_extract then refuse to write into it and count it as already present
#   - the record matches by path prefix only (/a/b never covers /a/bc), survives trailing
#     slashes, is replaced by a later decision for the same dir, and ignores /../ paths
###############################################################################
PASS=0; FAIL=0
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
pass() { PASS=$((PASS + 1)); }
fail() { echo "FAIL: $1" >&2; FAIL=$((FAIL + 1)); }
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
export VAL_ARK_DATA="$T/data" VAL_ARK_CONFIG="$T/none.env" VALARK_TOOLS_DIR="$T/tools" VALARK_STATE_DIR="$T/state" FORCE_COLOR=0
: > "$T/none.env"; mkdir -p "$T/data" "$T/state"

out=$(bash -c '
. "$1/scripts/tools/_common.sh" >/dev/null 2>&1
n() { _version_newer "$1" "$2" && echo "$1>$2" || echo "$1!>$2"; }
n v1.3 1.4; n 1.4 v1.3; n 1.0.0-rc1 1.0.0; n 1.0.0 1.0.0-rc1; n 29.11.0 29.10.1; n v0.30.0 0.29.7; n 1.0 1.0; n master-latest 1.0
n Audacity-3.7.6 Audacity-3.7.5; n Audacity-3.7.5 Audacity-3.7.6; n Audacity-3.7.6 3.7.5; n server-2.7.12+cli-2.7.5 server-2.7.11+cli-2.7.5; n master-latest autobuild-2026
D="$VALARK_TOOLS_DIR/linux-x86_64/x"; mkdir -p "$D" "$D-c"; echo bin > "$D/x"; echo 2.0 > "$D/.version"
version_gate "$D/" 1.0
version_kept_newer "$D" && echo kept || echo notkept
_vg_kept_newer "$D/sub/file" && echo sub-kept || echo sub-not
_vg_kept_newer "$D-c/x" && echo sibling-kept || echo sibling-not
_vg_kept_newer "$D/../y/x" && echo dotdot-kept || echo dotdot-not
DOWNLOAD_SKIPPED=0; download_file "http://127.0.0.1:9/never" "$D/x" "x" >/dev/null 2>&1; echo "df=$? skipped=$DOWNLOAD_SKIPPED bin=$(cat "$D/x")"
download_and_extract "http://127.0.0.1:9/never.zip" "$D" "x" 1 >/dev/null 2>&1; echo "dae=$? skipped=$DOWNLOAD_SKIPPED"
version_gate "$D" 3.0
version_kept_newer "$D" && echo still-kept || echo released
A="$VALARK_TOOLS_DIR/linux-x86_64/audacity"; mkdir -p "$A"; echo app > "$A/audacity.AppImage"; echo Audacity-3.7.6 > "$A/.version"
version_gate "$A" Audacity-3.7.5
version_kept_newer "$A" && [ -s "$A/audacity.AppImage" ] && echo audacity-kept || echo audacity-cleared
' _ "$ROOT")
for w in "v1.3!>1.4" "1.4>v1.3" "1.0.0-rc1!>1.0.0" "1.0.0>1.0.0-rc1" "29.11.0>29.10.1" "v0.30.0>0.29.7" "1.0!>1.0" "master-latest!>1.0" "Audacity-3.7.6>Audacity-3.7.5" "Audacity-3.7.5!>Audacity-3.7.6" "Audacity-3.7.6!>3.7.5" \
         "server-2.7.12+cli-2.7.5>server-2.7.11+cli-2.7.5" "master-latest!>autobuild-2026" \
         kept sub-kept sibling-not dotdot-not "df=0 skipped=1 bin=bin" "dae=0 skipped=2" released audacity-kept; do
    grep -qxF -- "$w" <<<"$out" && pass || fail "expected '$w' in: $(tr '\n' ' ' <<<"$out")"
done
echo "version-gate: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
