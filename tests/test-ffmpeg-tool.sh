#!/bin/bash
###############################################################################
# Test: scripts/tools/ffmpeg.sh's Linux and Windows mirror (#460), against a stub GitHub API that
# answers like the moved FFmpeg-Builds repository (a 301 first) and a stub download host.
# Invariants:
#   - the newest dated autobuild-YYYY-MM-DD-HH-MM release with all three GPL builds is used,
#     never the rolling "latest" release; its tag is the stamp
#   - each archive is checked against the GitHub sha256 digest, unpacked with bin/ffmpeg at the
#     top of tools/<plat>/ffmpeg/, and its digest kept as <archive>.sha256
#   - a re-run downloads nothing; a newer build replaces the old one; an older one never does
#   - a digest mismatch or an unusable API answer keeps the mirrored build (an ERROR only when
#     there is nothing mirrored yet), and nothing unverified is ever downloaded
#   - an asset URL outside the release, or a malformed tag, is ignored
###############################################################################
PASS=0; FAIL=0
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
pass() { PASS=$((PASS + 1)); }
fail() { echo "FAIL: $1" >&2; FAIL=$((FAIL + 1)); }
. "$ROOT/tests/lib/require-cmd.sh"; require_python3 "ffmpeg-tool"; require_cmd curl "ffmpeg-tool"; require_cmd xz "ffmpeg-tool"
. "$ROOT/tests/lib/ports.sh"
T="$(mktemp -d)"
cleanup() { stop_pids $(pgrep -f -- "$T/" 2>/dev/null); rm -rf "$T"; }
trap cleanup EXIT; trap_signals
export VAL_ARK_DATA="$T/data" VAL_ARK_CONFIG="$T/none.env" VALARK_TOOLS_DIR="$T/tools" VALARK_STATE_DIR="$T/state" \
       FORCE_COLOR=0 VALARK_DL_RETRIES=1 VALARK_DL_RETRY_DELAY=0
: > "$T/none.env"; mkdir -p "$T/data" "$T/state" "$T/srv/dl"
P=$(free_port); BASE="http://127.0.0.1:$P"

# mk_build TAG N -> the three archives for that build, and the API's release list rewritten
mk_build() {
    local tag="$1" n="$2" k d
    for k in linuxarm64 linux64; do
        d="$T/b/ffmpeg-N-$n-gabc123-$k-gpl"; mkdir -p "$d/bin"
        printf '#!/bin/sh\necho "ffmpeg version N-%s (%s)"\n' "$n" "$k" > "$d/bin/ffmpeg"; chmod +x "$d/bin/ffmpeg"
        mkdir -p "$T/srv/dl/$tag"; tar -C "$T/b" -cJf "$T/srv/dl/$tag/ffmpeg-N-$n-gabc123-$k-gpl.tar.xz" "ffmpeg-N-$n-gabc123-$k-gpl"
    done
    d="$T/b/ffmpeg-N-$n-gabc123-win64-gpl"; mkdir -p "$d/bin"; printf 'MZ %s\n' "$n" > "$d/bin/ffmpeg.exe"
    ( cd "$T/b" && python3 -I -c 'import sys, zipfile, os
z = zipfile.ZipFile(sys.argv[1], "w")
for root, _, files in os.walk(sys.argv[2]):
    for f in files: z.write(os.path.join(root, f))
z.close()' "$T/srv/dl/$tag/ffmpeg-N-$n-gabc123-win64-gpl.zip" "ffmpeg-N-$n-gabc123-win64-gpl" )
}
mk_api() {   # mk_api TAG... [-- bad-digest-key] -> releases JSON, newest first, plus a decoy "latest"
    python3 -I - "$T/srv" "$BASE" "$@" <<'PY'
import hashlib, json, os, sys
srv, base, *args = sys.argv[1:]
bad = args[args.index("--") + 1] if "--" in args else None
tags = args[:args.index("--")] if "--" in args else args
rels = [{"tag_name": "latest", "assets": [{"name": "ffmpeg-master-latest-linux64-gpl.tar.xz",
         "browser_download_url": base + "/dl/latest/x", "digest": "sha256:" + "0" * 64}]}]
for tag in tags:
    assets = []
    for n in sorted(os.listdir(os.path.join(srv, "dl", tag))):
        d = hashlib.sha256(open(os.path.join(srv, "dl", tag, n), "rb").read()).hexdigest()
        if bad and bad in n: d = "f" * 64
        assets.append({"name": n, "browser_download_url": base + "/dl/" + tag + "/" + n, "digest": "sha256:" + d})
    rels.append({"tag_name": tag, "assets": assets})
os.makedirs(os.path.join(srv, "moved", "releases"), exist_ok=True)
json.dump(rels, open(os.path.join(srv, "moved", "releases", "index.html"), "w"))
PY
}
cat > "$T/srv.py" <<'PY'
import functools, http.server, sys
import os, re
class H(http.server.SimpleHTTPRequestHandler):
    def do_GET(self):
        if self.path.startswith("/repos/BtbN/"):   # the moved repository: a 301, as GitHub answers
            self.send_response(301); self.send_header("Location", "/moved/releases/"); self.send_header("Content-Length", "0"); self.end_headers(); return
        m = re.match(r"bytes=(\d+)-$", self.headers.get("Range") or "")
        f = self.translate_path(self.path)
        if m and os.path.isfile(f):   # a resumed download, as GitHub's storage serves it
            data = open(f, "rb").read()[int(m.group(1)):]
            self.log_request(206)
            self.send_response_only(206); self.send_header("Content-Length", str(len(data)))
            self.send_header("Content-Range", "bytes %s-%d/%d" % (m.group(1), int(m.group(1)) + len(data) - 1, os.path.getsize(f)))
            self.end_headers(); self.wfile.write(data); return
        return super().do_GET()
    def log_message(self, f, *a): sys.stderr.write((f % a) + "\n")
http.server.ThreadingHTTPServer(("127.0.0.1", int(sys.argv[2])), functools.partial(H, directory=sys.argv[1])).serve_forever()
PY
# macOS: osxexperts.net, a homepage naming the zips and one zip per binary
mkdir -p "$T/srv/mac" "$T/mb"; printf '<a href="ffmpeg81arm.zip">ffmpeg</a> <a href="ffprobe81arm.zip">ffprobe</a>\n' > "$T/srv/mac/index.html"
for b in ffmpeg ffprobe; do printf '#!/bin/sh\necho %s mac\n' "$b" > "$T/mb/$b"; ( cd "$T/mb" && python3 -I -c 'import sys, zipfile; z = zipfile.ZipFile(sys.argv[1], "w"); z.write(sys.argv[2]); z.close()' "$T/srv/mac/${b}81arm.zip" "$b" ); done
mk_build autobuild-2026-12-05-12-43 100; mk_build autobuild-2026-12-06-12-40 101
mk_api autobuild-2026-12-06-12-40 autobuild-2026-12-05-12-43
python3 -I "$T/srv.py" "$T/srv" "$P" 2>"$T/dl.log" &
for _ in $(seq 1 30); do curl -fs -o /dev/null "$BASE/moved/releases/" && break; sleep 0.2; done
export FFMPEG_BTBN_API="$BASE/repos/BtbN/FFmpeg-Builds" FFMPEG_BTBN_DL="$BASE/dl/" FFMPEG_MACOS_BASE="$BASE/mac"
# The whole script, as download-tools.sh and update.sh run it (no strict-exit mode: the exit
# status must be honest on its own).
run_tool() { bash "$ROOT/scripts/tools/ffmpeg.sh" > "$T/out" 2>&1; RC=$?; }

run_tool
for pair in linux-arm64:linuxarm64 linux-x86_64:linux64; do
    IFS=: read -r plat key <<<"$pair"; D="$T/tools/$plat/ffmpeg"
    [ "$(cat "$D/.version" 2>/dev/null)" = autobuild-2026-12-06-12-40 ] && "$D/bin/ffmpeg" | grep -q "N-101 ($key)" \
        && [ -s "$D/ffmpeg-N-101-gabc123-$key-gpl.tar.xz.sha256" ] && pass || fail "$plat holds build 101 at bin/ffmpeg, stamped: $(ls -a "$D" 2>/dev/null | tr '\n' ' ') $(cat "$T/out")"
done
grep -q "MZ 101" "$T/tools/windows-x64/ffmpeg/bin/ffmpeg.exe" 2>/dev/null && pass || fail "windows-x64: bin/ffmpeg.exe at the top (zip flattened)"
[ "$RC" = 0 ] && grep -q "FFmpeg download complete" "$T/out" && [ -x "$T/tools/macos-arm64/ffmpeg/ffprobe" ] && pass || fail "a clean run (macOS too) exits 0 and says complete (rc=$RC): $(tail -3 "$T/out")"
grep -q "GET /moved/releases/" "$T/dl.log" && pass || fail "the API's redirect for the moved repository is followed"
! grep -q "GET /dl/latest" "$T/dl.log" && ! grep -q "N-100" "$T/dl.log" && pass || fail "the rolling 'latest' release and the older build are never fetched"

: > "$T/dl.log"; run_tool
! grep -q "GET /dl/" "$T/dl.log" && grep -q "Already exists: ffmpeg linux-arm64 autobuild-2026-12-06-12-40" "$T/out" && pass || fail "a re-run downloads nothing"

# An older build in the answer (a stale API cache) never replaces the newer mirror.
mk_api autobuild-2026-12-05-12-43
: > "$T/dl.log"; run_tool
[ "$(cat "$T/tools/linux-x86_64/ffmpeg/.version")" = autobuild-2026-12-06-12-40 ] && ! grep -q "GET /dl/" "$T/dl.log" && pass || fail "an older build must not replace the newer mirror"

# A newer build with a bad digest for linux64: ERROR, linux-x86_64 keeps its build, the others update.
mk_build autobuild-2026-12-07-12-40 102; mk_api autobuild-2026-12-07-12-40 autobuild-2026-12-06-12-40 -- linux64
run_tool
[ "$RC" != 0 ] && ! grep -q "FFmpeg download complete" "$T/out" && grep -q "1 of 4 platforms missing" "$T/out" && pass || fail "a failed platform makes the run fail, never 'complete' (rc=$RC): $(tail -2 "$T/out")"
grep -q "ERROR.*ffmpeg linux-x86_64: sha256 mismatch" "$T/out" && [ "$(cat "$T/tools/linux-x86_64/ffmpeg/.version")" = autobuild-2026-12-06-12-40 ] \
    && "$T/tools/linux-x86_64/ffmpeg/bin/ffmpeg" | grep -q N-101 && ! ls "$T/tools/linux-x86_64/.ffmpeg-staging/"*.tar.xz >/dev/null 2>&1 && pass \
    || fail "a digest mismatch keeps the old build: $(cat "$T/out")"
[ "$(cat "$T/tools/linux-arm64/ffmpeg/.version")" = autobuild-2026-12-07-12-40 ] && "$T/tools/linux-arm64/ffmpeg/bin/ffmpeg" | grep -q N-102 && pass || fail "the platforms that check out update to the newer build"

# A plain file where the mirror's folder belongs (what the old update.sh wrote), and stale
# .dist/ archives from the old layout: the new build replaces both.
mk_api autobuild-2026-12-07-12-40 autobuild-2026-12-06-12-40
rm -rf "$T/tools/linux-x86_64/ffmpeg"; echo "old single ffmpeg file" > "$T/tools/linux-x86_64/ffmpeg"
mkdir -p "$T/tools/linux-arm64/ffmpeg/.dist"; echo corrupt > "$T/tools/linux-arm64/ffmpeg/.dist/ffmpeg-master-latest-linuxarm64-gpl.tar.xz"
echo autobuild-2026-12-06-12-40 > "$T/tools/linux-arm64/ffmpeg/.version"
run_tool
[ -d "$T/tools/linux-x86_64/ffmpeg" ] && "$T/tools/linux-x86_64/ffmpeg/bin/ffmpeg" | grep -q N-102 && [ ! -e "$T/tools/linux-x86_64/ffmpeg.old.$$" ] \
    && pass || fail "a plain file where the folder belongs is replaced by the new build: $(ls -la "$T/tools/linux-x86_64/" | tail -3)"
[ ! -e "$T/tools/linux-arm64/ffmpeg/.dist" ] && "$T/tools/linux-arm64/ffmpeg/bin/ffmpeg" | grep -q N-102 && pass || fail "stale .dist archives from the old layout are dropped"
! ls "$T/tools"/*/ffmpeg.old.* >/dev/null 2>&1 && pass || fail "no old mirror is left beside the new one"
# An interrupted download resumes: a .part of the right archive is kept between runs.
mk_build autobuild-2026-12-08-12-40 103; mk_api autobuild-2026-12-08-12-40
A="$T/srv/dl/autobuild-2026-12-08-12-40/ffmpeg-N-103-gabc123-linux64-gpl.tar.xz"
mkdir -p "$T/tools/linux-x86_64/.ffmpeg-staging"; head -c 100 "$A" > "$T/tools/linux-x86_64/.ffmpeg-staging/$(basename "$A").part"
echo junk > "$T/tools/linux-x86_64/.ffmpeg-staging/other-build.tar.xz"
: > "$T/dl.log"; run_tool
grep -q "linux64-gpl.tar.xz HTTP/1.1\" 206" "$T/dl.log" && pass || fail "the interrupted download is resumed (a 206), not fetched again: $(grep linux64 "$T/dl.log")"
"$T/tools/linux-x86_64/ffmpeg/bin/ffmpeg" | grep -q N-103 && [ ! -e "$T/tools/linux-x86_64/.ffmpeg-staging/other-build.tar.xz" ] && pass || fail "a staged .part resumes into the build; other staged files go"

# The API down: the mirrored builds stay, no error; with nothing mirrored, an ERROR and no download.
FFMPEG_BTBN_API="$BASE/nothing" run_tool
grep -q "keeping build autobuild-2026-12-08-12-40" "$T/out" && ! grep -q ERROR "$T/out" && [ "$RC" = 0 ] && pass || fail "an API outage keeps the mirrored build quietly (rc=$RC): $(cat "$T/out")"
rm -rf "$T/tools"; : > "$T/dl.log"
FFMPEG_BTBN_API="$BASE/nothing" run_tool
grep -q "ERROR.*ffmpeg linux-arm64: could not read the BtbN build list" "$T/out" && ! grep -q "GET /dl/" "$T/dl.log" && [ "$RC" != 0 ] && pass || fail "nothing mirrored and no API: an ERROR and a failed run, nothing unverified downloaded (rc=$RC)"

# Hostile answers: an asset URL outside the release and a malformed tag are ignored.
python3 -I - "$T/srv/moved/releases/index.html" <<'PY'
import json, sys
rels = json.load(open(sys.argv[1]))
for r in rels:
    if r["tag_name"].startswith("autobuild-"):
        for a in r["assets"]: a["browser_download_url"] = "http://elsewhere.example/" + a["name"]
rels.append({"tag_name": "autobuild-2099-01-01-00-00; rm -rf /", "assets": []})
json.dump(rels, open(sys.argv[1], "w"))
PY
: > "$T/dl.log"; run_tool
! grep -q "GET /dl/" "$T/dl.log" && [ ! -e "$T/tools/linux-arm64/ffmpeg/bin/ffmpeg" ] && grep -q "could not read the BtbN build list" "$T/out" && pass || fail "hostile asset URLs or tags must be ignored: $(cat "$T/out")"

bash -n "$ROOT/scripts/tools/ffmpeg.sh" && pass || fail "ffmpeg.sh syntax"
echo "ffmpeg-tool: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
