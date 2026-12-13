#!/bin/bash
###############################################################################
# Test: scripts/tools/llama-cpp.sh (#433, #465) against a stub download host and a local git
# repository standing in for GitHub. Invariants:
#   - when the latest release is a stable vX.Y.Z, the build mirrored is the bNNNN its
#     nightly-tag.txt names; with no answer, the pin
#   - the prebuilt platforms are version-gated: an existing mirror of an older build (b7824,
#     no stamp) is replaced by the new build and stamped; a re-run fetches nothing
#   - a source clone on an older tag is moved to the new tag in place, keeping an untracked
#     build/ (a CUDA build the owner compiled), and stamped
###############################################################################
PASS=0; FAIL=0
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
pass() { PASS=$((PASS + 1)); }
fail() { echo "FAIL: $1" >&2; FAIL=$((FAIL + 1)); }
. "$ROOT/tests/lib/require-cmd.sh"; require_python3 "llama-cpp-tool"; require_cmd git "llama-cpp-tool"; require_cmd curl "llama-cpp-tool"
. "$ROOT/tests/lib/ports.sh"
T="$(mktemp -d)"
cleanup() { stop_pids $(pgrep -f -- "$T/" 2>/dev/null); rm -rf "$T"; }
trap cleanup EXIT; trap_signals
export VAL_ARK_DATA="$T/data" VAL_ARK_CONFIG="$T/none.env" VALARK_TOOLS_DIR="$T/tools" VALARK_STATE_DIR="$T/state" \
       FORCE_COLOR=0 VALARK_DL_RETRIES=1 VALARK_DL_RETRY_DELAY=0 GIT_TERMINAL_PROMPT=0
: > "$T/none.env"; mkdir -p "$T/data" "$T/state"

mk_build() {   # TAG -> the three prebuilt archives for that build
    local tag="$1" d="$T/srv/$1"
    mkdir -p "$d" "$T/b/$tag/bin"
    printf '#!/bin/sh\necho %s\n' "$tag" > "$T/b/$tag/bin/llama-completion"; echo "$tag" > "$T/b/$tag/bin/README"
    tar -C "$T/b/$tag" -czf "$d/llama-$tag-bin-ubuntu-x64.tar.gz" bin
    tar -C "$T/b/$tag" -czf "$d/llama-$tag-bin-macos-arm64.tar.gz" bin
    ( cd "$T/b/$tag" && python3 -I -c 'import sys, zipfile; z = zipfile.ZipFile(sys.argv[1], "w"); z.write("bin/README"); z.write("bin/llama-completion"); z.close()' "$d/llama-$tag-bin-win-cpu-x64.zip" )
}
mk_build b12977
mkdir -p "$T/srv/v1.1.1"; printf 'b12977\n' > "$T/srv/v1.1.1/nightly-tag.txt"
# the source repository, with both tags
git init -q "$T/repo" && git -C "$T/repo" -c user.email=t@example.invalid -c user.name=t commit -q --allow-empty -m one \
  && git -C "$T/repo" tag b7824 && echo two > "$T/repo/f" && git -C "$T/repo" add f \
  && git -C "$T/repo" -c user.email=t@example.invalid -c user.name=t commit -q -m two && git -C "$T/repo" tag b12977
P=$(free_port)
python3 -I -m http.server --bind 127.0.0.1 --directory "$T/srv" "$P" >"$T/dl.log" 2>&1 &
for _ in $(seq 1 30); do curl -fs -o /dev/null "http://127.0.0.1:$P/v1.1.1/nightly-tag.txt" && break; sleep 0.2; done
export LLAMA_DL_BASE="http://127.0.0.1:$P" LLAMA_GIT_URL="file://$T/repo"

# 1. the build behind a stable release
B=$(bash -c '. "$1/scripts/tools/llama-cpp.sh" >/dev/null 2>&1; github_latest_tag() { echo v1.1.1; }; llama_build_tag 2>/dev/null' _ "$ROOT")
[ "$B" = b12977 ] && pass || fail "a stable v1.1.1 resolves to the build in its nightly-tag.txt (got: $B)"
B=$(bash -c '. "$1/scripts/tools/llama-cpp.sh" >/dev/null 2>&1; github_latest_tag() { echo v9.9.9; }; llama_build_tag 2>/dev/null' _ "$ROOT")
[ "$B" = b12977 ] && pass || fail "no nightly-tag.txt: the pin (got: $B)"

# 2. an existing b7824 mirror (no stamp) and a b7824 clone with a compiled build/
X="$T/tools/linux-x86_64/llama-cpp"; mkdir -p "$X/bin"; echo old > "$X/bin/llama-completion"; echo old > "$X/bin/README"
A="$T/tools/linux-arm64/llama-cpp"; git clone -q --branch b7824 "file://$T/repo" "$A" 2>/dev/null; mkdir -p "$A/build/bin"; echo cuda > "$A/build/bin/llama-cli"
run() { bash -c '. "$1/scripts/tools/llama-cpp.sh"; github_latest_tag() { echo v1.1.1; }; download_llama_cpp' _ "$ROOT" > "$T/out" 2>&1; }
run
grep -q b12977 "$X/bin/llama-completion" && [ "$(cat "$X/.version" 2>/dev/null)" = b12977 ] && pass || fail "an older prebuilt mirror is replaced by b12977 and stamped: $(cat "$X/bin/llama-completion" "$X/.version" 2>&1 | tr '\n' ' ')"
[ "$(cat "$T/tools/windows-x64/llama-cpp/.version" 2>/dev/null)" = b12977 ] && [ "$(cat "$T/tools/macos-arm64/llama-cpp/.version" 2>/dev/null)" = b12977 ] && pass || fail "all prebuilt platforms are stamped"
[ "$(git -C "$A" describe --tags 2>/dev/null)" = b12977 ] && [ -f "$A/f" ] && [ "$(cat "$A/build/bin/llama-cli" 2>/dev/null)" = cuda ] && [ "$(cat "$A/.version")" = b12977 ] \
    && pass || fail "the clone moves to b12977 in place, keeping build/: $(git -C "$A" describe --tags 2>&1) $(ls "$A/build/bin" 2>&1)"
: > "$T/dl.log"; run
! grep -q "GET /b12977/" "$T/dl.log" && pass || fail "a re-run fetches nothing: $(grep GET "$T/dl.log" | head -2)"

bash -n "$ROOT/scripts/tools/llama-cpp.sh" && pass || fail "llama-cpp.sh syntax"
echo "llama-cpp-tool: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
