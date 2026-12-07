#!/bin/bash
###############################################################################
# Test: scripts/tools/git.sh, the git client mirror (#352), against a stub server standing in
# for the GitHub release API (GIT_GFW_API) and kernel.org (GIT_KERNEL_BASE). Invariants:
#   - windows-x64 gets PortableGit + MinGit (64-bit only), each checked against the GitHub
#     asset sha256 digest, stamped with the release version, with an INSTALL.txt
#   - the newest stable source tarball (never an -rc) lands in tools/sources/git-<v>-src/,
#     checked against sha256sums.asc
#   - linux-x86_64, linux-arm64 and macos-arm64 get INSTALL.txt hints naming that tarball
#   - a re-run downloads nothing; a digest mismatch removes the file and is an ERROR; no
#     digests in the API answer is an ERROR and downloads nothing; an older release in the
#     API answer (a fallback) never replaces a newer mirror
#   - scripts/verify.sh verify_git passes the mirror and fails a damaged zip
###############################################################################
PASS=0; FAIL=0
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
pass() { PASS=$((PASS + 1)); }
fail() { echo "FAIL: $1" >&2; FAIL=$((FAIL + 1)); }
. "$ROOT/tests/lib/require-cmd.sh"; require_python3 "git-tool"; require_cmd curl "git-tool"; require_cmd xz "git-tool"
. "$ROOT/tests/lib/ports.sh"

T="$(mktemp -d)"
cleanup() { stop_pids "${DL_PID:-}"; rm -rf "$T"; }
trap cleanup EXIT; trap_signals

export VAL_ARK_DATA="$T/data" VAL_ARK_CONFIG="$T/none.env" VALARK_TOOLS_DIR="$T/tools" \
       VALARK_STATE_DIR="$T/state" FORCE_COLOR=0 VALARK_DL_RETRIES=1 VALARK_DL_RETRY_DELAY=0
: > "$T/none.env"; mkdir -p "$VAL_ARK_DATA" "$T/state"
SH="$ROOT/scripts/tools/git.sh"
bash -n "$SH" && pass || fail "scripts/tools/git.sh must parse"

DL="$T/dl"; mkdir -p "$DL/dl" "$DL/api" "$DL/kernel"
DLP=$(free_port)
BASE="http://127.0.0.1:$DLP"
# mk_gfw TAG [bad-digest-for-mingit] -> the release files and the API answer
mk_gfw() {
    local tag="$1" v="${1#v}" pg mg
    v="${v%.windows.*}.${1##*.windows.}"   # v2.60.0.windows.1 -> 2.60.0.1
    pg="PortableGit-$v-64-bit.7z.exe"; mg="MinGit-$v-64-bit.zip"
    printf 'MZ portable git %s\n' "$v" > "$DL/dl/$pg"
    python3 -I -c 'import sys, zipfile; z = zipfile.ZipFile(sys.argv[1], "w"); z.writestr("cmd/git.exe", "MZ git " + sys.argv[2]); z.close()' "$DL/dl/$mg" "$v"
    printf 'MZ 32-bit\n' > "$DL/dl/PortableGit-$v-32-bit.7z.exe"
    python3 -I - "$DL" "$BASE" "$tag" "$pg" "$mg" "${2:-}" <<'PY'
import hashlib, json, sys
dl, base, tag, pg, mg, bad = sys.argv[1:7]
def a(n, digest=True):
    d = hashlib.sha256(open(f"{dl}/dl/{n}", "rb").read()).hexdigest()
    if bad and n == mg: d = "0" * 64
    r = {"name": n, "browser_download_url": f"{base}/dl/{n}"}
    if digest: r["digest"] = "sha256:" + d
    return r
assets = [a(pg), a(mg), a(pg.replace("64-bit", "32-bit"))]
if bad == "nodigest":
    assets = [a(pg, False), a(mg, False)]
json.dump({"tag_name": tag, "assets": assets}, open(f"{dl}/api/latest.json", "w"))
PY
}
# mk_src VERSION... -> source tarballs + sha256sums.asc (plus an -rc and a .tar.gz decoy)
mk_src() {
    local v
    : > "$DL/kernel/sha256sums.asc"
    echo "-----BEGIN PGP SIGNED MESSAGE-----" >> "$DL/kernel/sha256sums.asc"
    for v in "$@" 2.999.0-rc0; do
        mkdir -p "$T/src/git-$v"; echo "all:" > "$T/src/git-$v/Makefile"
        tar -C "$T/src" -cf - "git-$v" | xz -c > "$DL/kernel/git-$v.tar.xz"
        ( cd "$DL/kernel" && sha256sum "git-$v.tar.xz" ) >> "$DL/kernel/sha256sums.asc"
        echo "0000000000000000000000000000000000000000000000000000000000000000  git-$v.tar.gz" >> "$DL/kernel/sha256sums.asc"
    done
}
mk_gfw v2.60.0.windows.1
mk_src 2.59.0 2.60.0
python3 -I -m http.server --bind 127.0.0.1 --directory "$DL" "$DLP" >"$T/dl.log" 2>&1 &
DL_PID=$!
for i in $(seq 1 20); do curl -sf -o /dev/null "$BASE/api/latest.json" && break; sleep 0.25; done
export GIT_GFW_API="$BASE/api/latest.json" GIT_KERNEL_BASE="$BASE/kernel"
run_tool() { VALARK_STRICT_EXIT=1 bash "$SH" >"$T/tool.out" 2>&1; }
W="$T/tools/windows-x64/git"

run_tool; rc=$?
[ "$rc" = 0 ] && ! grep -q ERROR "$T/tool.out" && pass || fail "a clean mirror must exit 0 with no ERROR (rc=$rc): $(grep -E 'ERROR|WARN' "$T/tool.out")"
cmp -s "$W/PortableGit-2.60.0.1-64-bit.7z.exe" "$DL/dl/PortableGit-2.60.0.1-64-bit.7z.exe" && cmp -s "$W/MinGit-2.60.0.1-64-bit.zip" "$DL/dl/MinGit-2.60.0.1-64-bit.zip" \
    && pass || fail "windows-x64 must hold PortableGit and MinGit: $(ls "$W" 2>/dev/null | tr '\n' ' ')"
[ ! -e "$W/PortableGit-2.60.0.1-32-bit.7z.exe" ] && pass || fail "the 32-bit build must not be mirrored"
[ "$(cat "$W/.version" 2>/dev/null)" = 2.60.0.windows.1 ] && pass || fail "windows-x64 is stamped with the release tag: $(cat "$W/.version" 2>/dev/null)"
grep -q "PortableGit-2.60.0.1-64-bit.7z.exe" "$W/INSTALL.txt" && grep -q "MinGit-2.60.0.1-64-bit.zip" "$W/INSTALL.txt" && pass || fail "the Windows INSTALL.txt names both files"
SRC="$T/tools/sources/git-2.60.0-src/git-2.60.0.tar.xz"
cmp -s "$SRC" "$DL/kernel/git-2.60.0.tar.xz" && pass || fail "the newest stable source (2.60.0, not the -rc) is mirrored: $(ls "$T/tools/sources" 2>/dev/null)"
for p in linux-x86_64 linux-arm64 macos-arm64; do
    grep -q "tools/sources/git-2.60.0-src/git-2.60.0.tar.xz" "$T/tools/$p/git/INSTALL.txt" 2>/dev/null && pass || fail "$p INSTALL.txt must name the mirrored source"
done
grep -q "dev-toolchain" "$T/tools/linux-arm64/git/INSTALL.txt" && grep -q -- "--arch arm64" "$T/tools/linux-arm64/git/INSTALL.txt" && pass || fail "the Linux hint names the dev-toolchain set for its arch"
grep -q "Command Line Tools" "$T/tools/macos-arm64/git/INSTALL.txt" && pass || fail "the macOS hint says the build needs the Command Line Tools"

# Re-run: nothing re-downloaded.
: > "$T/dl.log"
run_tool
grep -qE 'GET /(dl/[PM]|kernel/git-)' "$T/dl.log" && fail "a re-run must not download again: $(grep GET "$T/dl.log" | head -3)" || pass

# verify.sh's verify_git passes this mirror and fails a damaged zip.
vg() { bash -c 'chk(){ echo "PASS $*"; }; bad(){ echo "FAIL $*"; }; skip(){ echo "SKIP $*"; }
    eval "$(sed -n "/^verify_git() {/,/^}/p" "$1")"; verify_git "$2"' _ "$ROOT/scripts/verify.sh" "$T/tools"; }
out=$(vg)
[ "$(printf '%s\n' "$out" | grep -c '^PASS')" = 3 ] && ! printf '%s' "$out" | grep -q '^FAIL' && pass || fail "verify_git passes the mirror: $out"
cp "$W/MinGit-2.60.0.1-64-bit.zip" "$T/mg.keep"; printf 'not a zip' > "$W/MinGit-2.60.0.1-64-bit.zip"
vg | grep -q '^FAIL git mirror: MinGit' && pass || fail "verify_git fails a damaged MinGit zip"
mv "$T/mg.keep" "$W/MinGit-2.60.0.1-64-bit.zip"

# A new release replaces the old one.
mk_gfw v2.61.0.windows.1; mk_src 2.61.0
run_tool
[ "$(cat "$W/.version")" = 2.61.0.windows.1 ] && [ -f "$W/MinGit-2.61.0.1-64-bit.zip" ] && [ ! -e "$W/MinGit-2.60.0.1-64-bit.zip" ] \
    && [ -f "$T/tools/sources/git-2.61.0-src/git-2.61.0.tar.xz" ] && [ ! -e "$T/tools/sources/git-2.60.0-src" ] && pass \
    || fail "a new release replaces the old one: $(ls "$W") / $(ls "$T/tools/sources")"

# An older release in the API answer (a fallback) never replaces the newer mirror.
mk_gfw v2.60.0.windows.1
: > "$T/dl.log"; run_tool
[ "$(cat "$W/.version")" = 2.61.0.windows.1 ] && [ -f "$W/MinGit-2.61.0.1-64-bit.zip" ] && ! grep -q 'GET /dl/MinGit-2.60' "$T/dl.log" \
    && pass || fail "an older release must not replace a newer mirror"

# A digest mismatch: ERROR, the file removed, PARTIAL.
mk_gfw v2.62.0.windows.1 bad
run_tool; rc=$?
grep -q 'ERROR.*sha256 mismatch for MinGit-2.62.0.1' "$T/tool.out" && [ ! -e "$W/MinGit-2.62.0.1-64-bit.zip" ] && [ "$rc" = 0 ] && grep -q PARTIAL "$T/tool.out" \
    && pass || fail "a digest mismatch is an ERROR, the file is removed, the run says PARTIAL (rc=$rc): $(grep -E 'ERROR|PARTIAL' "$T/tool.out")"
[ "$(cat "$W/.version" 2>/dev/null)" != 2.62.0.windows.1 ] && pass || fail "a release with a bad file must not be stamped"

# No digests in the API answer: ERROR, nothing downloaded.
mk_gfw v2.63.0.windows.1 nodigest
: > "$T/dl.log"; run_tool
grep -q 'ERROR.*sha256 digests' "$T/tool.out" && ! grep -q 'GET /dl/' "$T/dl.log" && pass || fail "without digests nothing is downloaded and it is an ERROR"

# A source tarball that does not match sha256sums.asc is removed.
mk_src 2.64.0; printf 'tampered' | xz -c > "$DL/kernel/git-2.64.0.tar.xz"
run_tool
grep -q 'ERROR.*git source: sha256 mismatch' "$T/tool.out" && [ ! -e "$T/tools/sources/git-2.64.0-src/git-2.64.0.tar.xz" ] && pass || fail "a bad source tarball is an ERROR and removed"

echo "git-tool: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
