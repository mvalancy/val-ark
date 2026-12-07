#!/bin/bash
###############################################################################
# Test: scripts/tools/docker.sh, the static Docker mirror (#348), against a stub server
# standing in for download.docker.com (DOCKER_DL_BASE, with its directory index and .sha256
# files) and GitHub release downloads (DOCKER_GH_BASE, checksums.txt). Invariants:
#   - every platform folder gets the Docker archive (Linux: engine + CLI; macOS, Windows:
#     the CLI) and the compose + buildx CLI plugins, each with its upstream sha256 beside it,
#     an INSTALL.txt and .version; the newest release in the index wins (version sort)
#   - a re-run downloads nothing; a new release replaces the old one
#   - a sha256 mismatch, or a plugin missing from checksums.txt, is an ERROR and the good
#     mirror stays exactly as it was; an older requested release never replaces a newer one
#   - an unreachable index is an ERROR and touches nothing
#   - scripts/verify.sh verify_docker (under pipefail) passes the mirror, runs the CLI and
#     plugins, and fails a damaged file
###############################################################################
PASS=0; FAIL=0
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
pass() { PASS=$((PASS + 1)); }
fail() { echo "FAIL: $1" >&2; FAIL=$((FAIL + 1)); }
. "$ROOT/tests/lib/require-cmd.sh"; require_python3 "docker-tool"; require_cmd curl "docker-tool"
. "$ROOT/tests/lib/ports.sh"
command -v sha256sum >/dev/null 2>&1 || sha256sum() { shasum -a 256 "$@"; }

T="$(mktemp -d)"
cleanup() { stop_pids "${DL_PID:-}"; rm -rf "$T"; }
trap cleanup EXIT; trap_signals

export VAL_ARK_DATA="$T/data" VAL_ARK_CONFIG="$T/none.env" VALARK_TOOLS_DIR="$T/tools" \
       VALARK_STATE_DIR="$T/state" FORCE_COLOR=0 VALARK_DL_RETRIES=1 VALARK_DL_RETRY_DELAY=0
: > "$T/none.env"; mkdir -p "$VAL_ARK_DATA" "$T/state"
SH="$ROOT/scripts/tools/docker.sh"
bash -n "$SH" && pass || fail "scripts/tools/docker.sh must parse"

DL="$T/dl"; GH="$T/gh"
# Stub programs that answer like the real ones (verify_docker runs them).
stub() { printf '#!/bin/sh\necho "%s"\n' "$1"; }
mk_docker() {   # VERSION -> archives + .sha256 for all four static dirs
    local v="$1" d
    mkdir -p "$T/build/docker"
    stub "Docker version $v, build stub" > "$T/build/docker/docker"; chmod +x "$T/build/docker/docker"
    for d in linux/static/stable/x86_64 linux/static/stable/aarch64 mac/static/stable/aarch64; do
        mkdir -p "$DL/$d"; tar -C "$T/build" -czf "$DL/$d/docker-$v.tgz" docker
        ( cd "$DL/$d" && sha256sum "docker-$v.tgz" | sed 's/  / */' > "docker-$v.tgz.sha256" )
        echo "decoy" > "$DL/$d/docker-rootless-extras-$v.tgz"
    done
    d=win/static/stable/x86_64; mkdir -p "$DL/$d"
    python3 -I -c 'import sys, zipfile; z = zipfile.ZipFile(sys.argv[1], "w"); z.writestr("docker/docker.exe", "MZ"); z.close()' "$DL/$d/docker-$v.zip"
    ( cd "$DL/$d" && sha256sum "docker-$v.zip" | sed 's/  / */' > "docker-$v.zip.sha256" )
}
mk_plugins() {   # COMPOSE_TAG BUILDX_TAG [drop-compose-arm64-from-checksums]
    local c="$1" b="$2" a
    mkdir -p "$GH/docker/compose/releases/download/$c" "$GH/docker/buildx/releases/download/$b"
    for a in linux-x86_64 linux-aarch64 darwin-aarch64 windows-x86_64.exe; do
        stub "Docker Compose version $c" > "$GH/docker/compose/releases/download/$c/docker-compose-$a"
    done
    for a in linux-amd64 linux-arm64 darwin-arm64 windows-amd64.exe; do
        stub "github.com/docker/buildx $b stub" > "$GH/docker/buildx/releases/download/$b/buildx-$b.$a"
    done
    ( cd "$GH/docker/compose/releases/download/$c" && sha256sum docker-compose-* | sed 's/  / */' > checksums.txt )
    # Like upstream: buildx's checksums.txt leaves out the macOS and Windows builds; their
    # sha256 comes from the GitHub API's per-asset digest.
    ( cd "$GH/docker/buildx/releases/download/$b" && sha256sum buildx-*linux* | sed 's/  / */' > checksums.txt )
    mkdir -p "$T/api/repos/docker/buildx/releases/tags"
    python3 -I - "$GH/docker/buildx/releases/download/$b" "$b" "$T/api/repos/docker/buildx/releases/tags/$b" <<'PY'
import hashlib, json, os, sys
d, tag, out = sys.argv[1:4]
json.dump({"tag_name": tag, "assets": [{"name": n, "digest": "sha256:" + hashlib.sha256(open(os.path.join(d, n), "rb").read()).hexdigest()}
                                       for n in sorted(os.listdir(d)) if n.startswith("buildx-")]}, open(out, "w"))
PY
    [ "${3:-}" = drop ] && sed -i '/linux-aarch64/d' "$GH/docker/compose/releases/download/$c/checksums.txt"
    return 0
}
mk_docker 29.9.0; mk_docker 29.10.1; mk_plugins v5.8.1 v0.39.1
DLP=$(free_port); BASE="http://127.0.0.1:$DLP"
mkdir -p "$T/srv" "$T/api"; ln -s "$DL" "$T/srv/dl"; ln -s "$GH" "$T/srv/ghfiles"; ln -s "$T/api" "$T/srv/api"
# Like github.com, release downloads answer with a redirect (to its storage host).
cat > "$T/srv.py" <<'PY'
import functools, http.server, sys
class H(http.server.SimpleHTTPRequestHandler):
    def do_GET(self):
        if self.headers.get("Authorization"):
            with open(sys.argv[1] + "/../auth.log", "a") as f: f.write(self.path + "\n")
        if self.path.startswith("/gh/"):
            self.send_response(302); self.send_header("Location", "/ghfiles/" + self.path[4:]); self.end_headers(); return
        return super().do_GET()
    do_HEAD = do_GET
http.server.ThreadingHTTPServer(("127.0.0.1", int(sys.argv[2])), functools.partial(H, directory=sys.argv[1])).serve_forever()
PY
python3 -I "$T/srv.py" "$T/srv" "$DLP" >"$T/dl.log" 2>&1 &
DL_PID=$!
for i in $(seq 1 20); do curl -sf -o /dev/null "$BASE/dl/linux/static/stable/x86_64/" && break; sleep 0.25; done
export DOCKER_DL_BASE="$BASE/dl" DOCKER_GH_BASE="$BASE/gh" DOCKER_GH_API="$BASE/api" COMPOSE_VERSION=v5.8.1 BUILDX_VERSION=v0.39.1
run_tool() { VALARK_STRICT_EXIT=1 bash "$SH" >"$T/tool.out" 2>&1; }

run_tool; rc=$?
[ "$rc" = 0 ] && ! grep -q ERROR "$T/tool.out" && pass || fail "a clean mirror must exit 0 with no ERROR (rc=$rc): $(grep -E 'ERROR|WARN' "$T/tool.out")"
for pair in linux-x86_64:tgz: linux-arm64:tgz: macos-arm64:tgz: windows-x64:zip:.exe; do
    IFS=: read -r p ext pe <<<"$pair"; D="$T/tools/$p/docker"
    [ -f "$D/docker-29.10.1.$ext" ] && [ -s "$D/docker-29.10.1.$ext.sha256" ] && pass || fail "$p holds docker-29.10.1.$ext (newest by version) with its sha256: $(ls "$D" 2>/dev/null | tr '\n' ' ')"
    [ -x "$D/cli-plugins/docker-compose$pe" ] && [ -x "$D/cli-plugins/docker-buildx$pe" ] && [ -s "$D/cli-plugins/docker-buildx$pe.sha256" ] && pass || fail "$p holds the compose and buildx plugins"
    [ "$(cat "$D/.version" 2>/dev/null)" = 29.10.1 ] && grep -q "Docker 29.10.1" "$D/INSTALL.txt" 2>/dev/null && pass || fail "$p has .version and INSTALL.txt"
done
grep -q "docker.service" "$T/tools/linux-arm64/docker/INSTALL.txt" && grep -q "/usr/local/lib/docker/cli-plugins" "$T/tools/linux-arm64/docker/INSTALL.txt" && pass || fail "the Linux hint has the systemd unit and the plugin dir"
grep -q "DOCKER_HOST=ssh://" "$T/tools/macos-arm64/docker/INSTALL.txt" && grep -q "DOCKER_HOST=ssh://" "$T/tools/windows-x64/docker/INSTALL.txt" && pass || fail "the macOS and Windows hints say the CLI drives a Linux engine"
grep -q 'rootless-extras' "$T/dl.log" && fail "the rootless extras must not be fetched" || pass
grep -q 'GET /dl/linux/static/stable/x86_64/docker-29.9.0.tgz ' "$T/dl.log" && fail "an older release must not be fetched" || pass

# Re-run: nothing re-downloaded.
: > "$T/dl.log"; run_tool
grep -aE 'GET /(dl|ghfiles)/' "$T/dl.log" | grep -avE '\.sha256 |checksums\.txt |/ HTTP' | grep -aq . && fail "a re-run must not download again: $(grep GET "$T/dl.log" | grep -vE 'sha256|checksums|/ HTTP' | head -2)" || pass

# verify.sh verify_docker, under pipefail as verify.sh runs it, on the host's folder.
case "$(uname -s)-$(uname -m)" in Linux-x86_64) HP=linux-x86_64 ;; Linux-aarch64) HP=linux-arm64 ;; Darwin-arm64) HP=macos-arm64 ;; *) HP="" ;; esac
mkdir -p "$T/vstate"
vd() { STATE_DIR="$T/vstate" bash -c 'set -o pipefail; chk(){ echo "PASS $*"; }; bad(){ echo "FAIL $*"; }; skip(){ echo "SKIP $*"; }
    eval "$(sed -n "/^verify_docker() {/,/^}/p" "$1")"; verify_docker "$2"' _ "$ROOT/scripts/verify.sh" "$T/tools/$HP"; }
if [ -n "$HP" ]; then
    out=$(vd)
    ! printf '%s' "$out" | grep -q '^FAIL' && [ "$(printf '%s\n' "$out" | grep -c 'matches its sha256')" = 3 ] && pass || fail "verify_docker passes the mirror: $out"
    case "$HP" in linux-*)
        printf '%s' "$out" | grep -q 'tool runs: docker CLI (29.10.1)' && printf '%s' "$out" | grep -q 'tool runs: docker-compose' \
            && printf '%s' "$out" | grep -q 'tool runs: docker-buildx' && pass || fail "verify_docker runs the CLI and both plugins: $out" ;;
    esac
    vd | grep -q 'matches its sha256 (unchanged since last checked)' && pass || fail "a second verify does not hash unchanged files again"
    D="$T/tools/$HP/docker"; cp "$D/cli-plugins/docker-buildx" "$T/bx.keep"; echo damaged >> "$D/cli-plugins/docker-buildx"
    vd | grep -q '^FAIL docker mirror: docker-buildx does not match its sha256' && pass || fail "verify_docker fails a damaged plugin"
    cp "$T/bx.keep" "$D/cli-plugins/docker-buildx"
fi

# A new release replaces the old one.
mk_docker 29.11.0; mk_plugins v5.9.0 v0.40.0
COMPOSE_VERSION=v5.9.0 BUILDX_VERSION=v0.40.0 run_tool
D="$T/tools/linux-x86_64/docker"
[ "$(cat "$D/.version")" = 29.11.0 ] && [ -f "$D/docker-29.11.0.tgz" ] && [ ! -e "$D/docker-29.10.1.tgz" ] && grep -q 'compose 5.9.0' "$D/.versions" \
    && pass || fail "a new release replaces the old one: $(ls "$D" | tr '\n' ' ') $(cat "$D/.versions")"

# A rate-limited lookup falls back to the older plugin pins: the newer plugins stay.
: > "$T/dl.log"; DOCKER_VERSION=29.11.0 COMPOSE_VERSION=v5.8.1 BUILDX_VERSION=v0.39.1 run_tool
grep -q 'compose 5.9.0 buildx 0.40.0' "$D/.versions" && ! grep -aqE 'GET /ghfiles/.*(v5\.8\.1|v0\.39\.1)/(docker-compose|buildx)' "$T/dl.log" \
    && pass || fail "older compose/buildx pins must not replace newer plugins: $(cat "$D/.versions")"
# INSTALL.txt is refreshed on a mirror that is already current.
echo "stale text" > "$D/INSTALL.txt"
DOCKER_VERSION=29.11.0 COMPOSE_VERSION=v5.9.0 BUILDX_VERSION=v0.40.0 run_tool
grep -q "Docker 29.11.0" "$D/INSTALL.txt" && pass || fail "INSTALL.txt must be rewritten on an already-current mirror"
# The GitHub token goes to api.github.com only, never to another DOCKER_GH_API host.
rm -f "$T/auth.log"; rm -rf "$T/tools/macos-arm64/docker"
GITHUB_TOKEN=fake-token-for-test DOCKER_VERSION=29.11.0 COMPOSE_VERSION=v5.9.0 BUILDX_VERSION=v0.40.0 run_tool
[ -x "$T/tools/macos-arm64/docker/cli-plugins/docker-buildx" ] && [ ! -s "$T/auth.log" ] && pass \
    || fail "the API digest is used, and no token is sent to a non-GitHub API host: $(cat "$T/auth.log" 2>/dev/null | head -2)"

# An older requested release never replaces the newer mirror.
: > "$T/dl.log"; DOCKER_VERSION=29.10.1 COMPOSE_VERSION=v5.9.0 BUILDX_VERSION=v0.40.0 run_tool
[ "$(cat "$D/.version")" = 29.11.0 ] && [ -f "$D/docker-29.11.0.tgz" ] && ! grep -q 'GET /dl/.*docker-29.10.1.tgz ' "$T/dl.log" \
    && pass || fail "an older requested release must not replace the newer mirror"

# A sha256 mismatch (linux-arm64 engine) and a plugin with no sha256 anywhere (compose
# linux-aarch64: not in checksums.txt, and the stub API has no compose release): ERRORs,
# PARTIAL, and those platforms keep their good mirror.
mk_docker 29.12.0; mk_plugins v5.10.0 v0.40.0 drop
printf 'tampered' > "$DL/linux/static/stable/aarch64/docker-29.12.0.tgz"
COMPOSE_VERSION=v5.10.0 BUILDX_VERSION=v0.40.0 run_tool; rc=$?
A="$T/tools/linux-arm64/docker"
grep -q 'ERROR.*sha256 mismatch for docker-29.12.0.tgz' "$T/tool.out" && grep -q 'ERROR.*no sha256 for cli-plugins/docker-compose' "$T/tool.out" \
    && [ "$rc" = 0 ] && grep -q PARTIAL "$T/tool.out" && pass || fail "a bad engine and an unlisted plugin are ERRORs, PARTIAL (rc=$rc): $(grep -E 'ERROR|PARTIAL' "$T/tool.out")"
[ "$(cat "$A/.version")" = 29.11.0 ] && [ -f "$A/docker-29.11.0.tgz" ] && [ ! -e "$A/docker-29.12.0.tgz" ] && [ ! -e "$T/tools/linux-arm64/.docker-staging" ] \
    && pass || fail "linux-arm64 keeps its good 29.11.0 mirror: $(ls -a "$A" | tr '\n' ' ')"
[ "$(cat "$T/tools/linux-x86_64/docker/.version")" = 29.12.0 ] && pass || fail "the platforms that checked out still update"

# The index unreachable: an ERROR, nothing touched.
DOCKER_DL_BASE="$BASE/nothing" run_tool; rc=$?
grep -q 'ERROR.*could not read the current release' "$T/tool.out" && [ "$(cat "$T/tools/linux-x86_64/docker/.version")" = 29.12.0 ] \
    && pass || fail "an unreachable index is an ERROR and touches nothing (rc=$rc)"

echo "docker-tool: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
