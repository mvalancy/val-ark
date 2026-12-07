#!/bin/bash
# Val Ark - Download Docker (static engine + CLI, compose and buildx plugins, #348)
#
# Coolify, n8n, Open WebUI, Milvus and most self-hosting guides assume `docker run`.
# Docker publishes static builds that need no package manager, which is what a box with
# no internet can install.
#
# Layout (one folder per platform; every file keeps its upstream sha256 as <file>.sha256):
#   tools/linux-x86_64/docker/  docker-<v>.tgz   engine + CLI (dockerd, containerd, runc, docker...)
#   tools/linux-arm64/docker/   docker-<v>.tgz
#   tools/macos-arm64/docker/   docker-<v>.tgz   the CLI only (macOS runs no engine; point it at a
#                                                Linux box with DOCKER_HOST, e.g. the Ark)
#   tools/windows-x64/docker/   docker-<v>.zip   the CLI only (DOCKER_HOST the same way)
#   .../docker/cli-plugins/     docker-compose[.exe], docker-buildx[.exe]
#   .../docker/INSTALL.txt      the offline install steps (Linux: binaries, systemd units,
#                               plugins, the docker group)
#
# Checks: the Docker archives against the .sha256 beside each on download.docker.com,
# compose and buildx against their release's checksums.txt, or (buildx for macOS and
# Windows, which that file leaves out) the sha256 digest GitHub publishes per asset. Each platform is assembled in a
# staging dir and swapped in only when every file checks out, so a bad or missing file never
# removes the working mirror. A newer mirror is never replaced by an older fallback (#443).
#
# Knobs (tests, air-gapped re-mirrors): DOCKER_DL_BASE (default https://download.docker.com),
# DOCKER_VERSION, DOCKER_GH_BASE (default https://github.com, release downloads),
# DOCKER_GH_API (default https://api.github.com, the per-asset digests),
# COMPOSE_VERSION and BUILDX_VERSION (skip the GitHub latest-release lookups).
source "$(dirname "${BASH_SOURCE[0]}")/_common.sh"

TOOL_NAME="docker"
DOCKER_DL_BASE="${DOCKER_DL_BASE:-https://download.docker.com}"
DOCKER_GH_BASE="${DOCKER_GH_BASE:-https://github.com}"
DOCKER_GH_API="${DOCKER_GH_API:-https://api.github.com}"
COMPOSE_PIN="v5.8.1"
BUILDX_PIN="v0.39.1"

_sha256() { if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1"; else shasum -a 256 "$1"; fi | awk '{print $1}'; }
_skipped() { DOWNLOAD_SKIPPED=$((${DOWNLOAD_SKIPPED:-0} + 1)); }
_fetch() { curl -fsSL --proto-redir =https,http --retry 3 --retry-delay 5 --retry-all-errors --connect-timeout 10 --max-time 60 "$1" 2>/dev/null; }
_is_hex64() { printf '%s' "$1" | grep -qE '^[0-9a-f]{64}$'; }

# platform -> "static-dir archive-ext docker-file compose-asset buildx-asset plugin-ext"
docker_platform() {
    case "$1" in
        linux-x86_64) echo "linux/static/stable/x86_64 tgz docker-$2.tgz docker-compose-linux-x86_64 buildx-$4.linux-amd64 -" ;;
        linux-arm64)  echo "linux/static/stable/aarch64 tgz docker-$2.tgz docker-compose-linux-aarch64 buildx-$4.linux-arm64 -" ;;
        macos-arm64)  echo "mac/static/stable/aarch64 tgz docker-$2.tgz docker-compose-darwin-aarch64 buildx-$4.darwin-arm64 -" ;;
        windows-x64)  echo "win/static/stable/x86_64 zip docker-$2.zip docker-compose-windows-x86_64.exe buildx-$4.windows-amd64.exe .exe" ;;
        *) return 1 ;;
    esac
}

# The newest Docker release in the linux x86_64 static index (bare version), or nothing.
docker_latest_version() {
    if [ -n "${DOCKER_VERSION:-}" ]; then echo "$DOCKER_VERSION"; return; fi
    _fetch "${DOCKER_DL_BASE}/linux/static/stable/x86_64/" | grep -oE 'docker-[0-9]+\.[0-9]+\.[0-9]+\.tgz"' \
        | sed 's/^docker-//; s/\.tgz"$//' | sort -V | tail -1
}

# sha256 of ASSET in a GitHub release (compose, buildx): its line in checksums.txt, else
# the digest GitHub's API publishes for the asset. (buildx's checksums.txt leaves out the
# macOS and Windows builds.) Prints nothing when neither has it.
gh_release_sha() {   # repo tag asset
    local sha
    sha="$(_fetch "${DOCKER_GH_BASE}/$1/releases/download/$2/checksums.txt" \
        | awk -v a="$3" '{n=$2; sub(/^\*/, "", n)} n==a {print tolower($1); exit}')"
    if ! _is_hex64 "$sha" && command -v python3 >/dev/null 2>&1; then
        sha="$(curl -fsSL --retry 3 --retry-delay 5 --retry-all-errors --connect-timeout 10 --max-time 60 \
                -H "$(github_api_header)" "${DOCKER_GH_API}/repos/$1/releases/tags/$2" 2>/dev/null \
            | python3 -I -c '
import json, re, sys
try:
    r = json.load(sys.stdin)
except Exception:
    sys.exit(0)
for a in r.get("assets") or []:
    if a.get("name") == sys.argv[1]:
        m = re.fullmatch(r"sha256:([0-9a-fA-F]{64})", a.get("digest") or "")
        if m:
            print(m.group(1).lower())
        break
' "$3")"
    fi
    _is_hex64 "$sha" && echo "$sha"
}

# Put URL's file at STAGE/NAME, checked against SHA; reuse the mirror's copy when it matches.
stage_file() {   # url sha stage-dir name current-dir label
    local url="$1" sha="$2" st="$3" name="$4" cur="$5" label="$6"
    _is_hex64 "$sha" || { log_error "docker: no sha256 for ${name} (${label})"; return 1; }
    mkdir -p "$(dirname "${st}/${name}")"
    if [ -s "${cur}/${name}" ] && [ "$(_sha256 "${cur}/${name}")" = "$sha" ]; then
        cp -p "${cur}/${name}" "${st}/${name}"
    elif ! download_file "$url" "${st}/${name}" "$label"; then
        return 1
    fi
    if [ "$(_sha256 "${st}/${name}")" != "$sha" ]; then
        log_error "docker: sha256 mismatch for ${name} (${label}) - not used"; rm -f "${st}/${name}"; return 1
    fi
    echo "${sha}  ${name##*/}" > "${st}/${name}.sha256"
}

docker_hint() {   # plat stage dver cver bver file
    local plat="$1" st="$2" dv="$3" cv="$4" bv="$5" f="$6" text
    case "$plat" in
        linux-*) text="Docker ${dv} for ${plat}: the engine and the CLI, static binaries
$(printf '%*s' 50 '' | tr ' ' '=')

Files (each checked against upstream's sha256, kept beside it as <file>.sha256):
  ${f}                        dockerd, containerd, runc, docker, docker-proxy, ...
  cli-plugins/docker-compose   Compose ${cv}
  cli-plugins/docker-buildx    Buildx ${bv}

Install on a Linux box with no internet (as root; no package manager needed):
  tar -xzf ${f}
  install -m 0755 docker/* /usr/local/bin/
  mkdir -p /usr/local/lib/docker/cli-plugins
  install -m 0755 cli-plugins/docker-compose cli-plugins/docker-buildx /usr/local/lib/docker/cli-plugins/
  groupadd -f docker && usermod -aG docker \"\$SUDO_USER\"      # then log out and in

Start it now:      dockerd &        (or with systemd, below)
Check:             docker version && docker compose version && docker buildx version

systemd: save as /etc/systemd/system/docker.service, then
  systemctl daemon-reload && systemctl enable --now docker
---------------------------------------------------------------------
[Unit]
Description=Docker Application Container Engine
After=network-online.target
Wants=network-online.target

[Service]
Type=notify
ExecStart=/usr/local/bin/dockerd
ExecReload=/bin/kill -s HUP \$MAINPID
TimeoutStartSec=0
Restart=always
RestartSec=2
Delegate=yes
KillMode=process
LimitNOFILE=infinity
TasksMax=infinity

[Install]
WantedBy=multi-user.target
---------------------------------------------------------------------
Needs a kernel with cgroups, overlayfs and iptables (or nftables) support, as every current
Ubuntu, Debian and Jetson Linux has. Ubuntu's own packages (docker.io, docker-compose-v2)
are in the offline .deb set 'containers' (data/apt-sets.tsv) as an alternative.

Images with no internet: docker load -i <image>.tar, or pull from a LAN registry.
Docs: https://docs.docker.com/engine/install/binaries/  (Apache-2.0)" ;;
        macos-arm64) text="Docker ${dv} for macOS (Apple silicon): the CLI only
================================================

macOS cannot run the Docker engine itself (it needs a Linux kernel). This folder holds the
docker CLI and its plugins, to drive an engine on another machine, e.g. the Ark or a
Linux box on the LAN. Each file is checked against upstream's sha256.

  tar -xzf ${f}
  sudo install -m 0755 docker/docker /usr/local/bin/
  mkdir -p ~/.docker/cli-plugins
  install -m 0755 cli-plugins/docker-compose cli-plugins/docker-buildx ~/.docker/cli-plugins/
  xattr -dr com.apple.quarantine /usr/local/bin/docker ~/.docker/cli-plugins   # if Gatekeeper refuses

Point it at a Linux engine over ssh (no daemon port to open):
  export DOCKER_HOST=ssh://<user>@<linux-box>
  docker version

Compose ${cv}, Buildx ${bv}. Docs: https://docs.docker.com/engine/install/binaries/" ;;
        windows-x64) text="Docker ${dv} for Windows: the CLI
================================

The docker CLI (${f}) and its plugins, each checked against upstream's sha256. It drives
an engine elsewhere, e.g. the Ark or a Linux box on the LAN. (Running Linux containers on
Windows itself needs WSL2 or Docker Desktop, which this does not mirror. The zip also holds
dockerd.exe, an engine for Windows containers only, on Windows Server or with the Windows
Containers feature: see docs.docker.com/engine/install/binaries/.)

  1. Unzip ${f}, e.g. to C:\\docker  (docker.exe lands in C:\\docker\\docker\\)
  2. Copy cli-plugins\\docker-compose.exe and cli-plugins\\docker-buildx.exe to
     %USERPROFILE%\\.docker\\cli-plugins\\
  3. In cmd:  set PATH=%PATH%;C:\\docker\\docker
             set DOCKER_HOST=ssh://<user>@<linux-box>
             docker version

Compose ${cv}, Buildx ${bv}. Docs: https://docs.docker.com/engine/install/binaries/" ;;
    esac
    write_install_hint "$st" "docker" "$text"
}

docker_mirror_platform() {   # plat dver cver(tag) bver(tag)
    local plat="$1" dv="$2" ctag="$3" btag="$4" spec dir ext f ca ba pe dest st key have sha bad=0
    spec="$(docker_platform "$plat" "$dv" "$ctag" "$btag")" || { log_error "docker: unknown platform ${plat}"; return 1; }
    read -r dir ext f ca ba pe <<< "$spec"; [ "$pe" = - ] && pe=""
    dest="${TOOLS_DIR}/${plat}/docker"
    key="docker ${dv} compose ${ctag#v} buildx ${btag#v}"
    have="$({ cat "${dest}/.version"; } 2>/dev/null)"
    if [ -n "$have" ] && _version_newer "$have" "$dv"; then
        log_info "docker ${plat}: keeping ${have} (newer than ${dv})"; _skipped; return 0
    fi
    if [ "$({ cat "${dest}/.versions"; } 2>/dev/null)" = "$key" ]; then
        local ok=1 x
        for x in "$f" "cli-plugins/docker-compose${pe}" "cli-plugins/docker-buildx${pe}"; do
            [ -s "${dest}/${x}" ] && [ "$(_sha256 "${dest}/${x}")" = "$(awk 'NR==1{print $1}' "${dest}/${x}.sha256" 2>/dev/null)" ] || ok=0
        done
        if [ "$ok" = 1 ]; then log_info "Already exists: docker ${plat} ${dv} - skipping"; _skipped; return 0; fi
    fi
    st="${TOOLS_DIR}/${plat}/.docker-staging"; rm -rf "$st"; mkdir -p "$st"
    sha="$(_fetch "${DOCKER_DL_BASE}/${dir}/${f}.sha256" | awk 'NR==1{print tolower($1)}')"
    stage_file "${DOCKER_DL_BASE}/${dir}/${f}" "$sha" "$st" "$f" "$dest" "docker ${plat}" || bad=1
    sha="$(gh_release_sha docker/compose "$ctag" "$ca")"
    stage_file "${DOCKER_GH_BASE}/docker/compose/releases/download/${ctag}/${ca}" "$sha" "$st" "cli-plugins/docker-compose${pe}" "$dest" "docker compose ${plat}" || bad=1
    sha="$(gh_release_sha docker/buildx "$btag" "$ba")"
    stage_file "${DOCKER_GH_BASE}/docker/buildx/releases/download/${btag}/${ba}" "$sha" "$st" "cli-plugins/docker-buildx${pe}" "$dest" "docker buildx ${plat}" || bad=1
    if [ "$bad" != 0 ]; then
        rm -rf "$st"
        [ -n "$have" ] && log_warn "docker ${plat}: kept the ${have} mirror (the new files did not all check out)"
        return 1
    fi
    chmod +x "${st}/cli-plugins/"* 2>/dev/null
    docker_hint "$plat" "$st" "$dv" "${ctag#v}" "${btag#v}" "$f"
    echo "$dv" > "${st}/.version"; echo "$key" > "${st}/.versions"
    mkdir -p "$dest"
    find "$dest" -mindepth 1 -maxdepth 1 ! -name '.dist' -exec rm -rf {} + 2>/dev/null
    ( cd "$st" && find . -mindepth 1 -maxdepth 1 -exec mv -f {} "$dest/" \; )
    rm -rf "$st"
}

download_docker() {
    log "Downloading ${TOOL_NAME}..."
    local dv ctag btag plat bad=0
    dv="$(docker_latest_version)"
    if ! printf '%s' "$dv" | grep -qE '^[0-9]+\.[0-9]+\.[0-9]+$'; then
        log_error "docker: could not read the current release from ${DOCKER_DL_BASE}/linux/static/stable/x86_64/"
        return 0
    fi
    ctag="${COMPOSE_VERSION:-$(github_latest_tag docker/compose "$COMPOSE_PIN")}"
    btag="${BUILDX_VERSION:-$(github_latest_tag docker/buildx "$BUILDX_PIN")}"
    case "$ctag" in v*) ;; *) ctag="v${ctag}" ;; esac
    case "$btag" in v*) ;; *) btag="v${btag}" ;; esac
    printf '%s' "$ctag" | grep -qE '^v[0-9]+\.[0-9]+\.[0-9]+$' || { log_error "docker: odd compose release tag '${ctag}'"; return 0; }
    printf '%s' "$btag" | grep -qE '^v[0-9]+\.[0-9]+\.[0-9]+$' || { log_error "docker: odd buildx release tag '${btag}'"; return 0; }
    log_info "docker ${dv}, compose ${ctag}, buildx ${btag}"
    for plat in linux-x86_64 linux-arm64 macos-arm64 windows-x64; do
        docker_mirror_platform "$plat" "$dv" "$ctag" "$btag" || bad=$((bad + 1))
    done
    if [ "$bad" -eq 0 ]; then
        log_success "${TOOL_NAME} ${dv} download complete."
    else
        log_warn "${TOOL_NAME} ${dv}: ${bad} of 4 platforms missing (see errors above)."
    fi
}

[ "${BASH_SOURCE[0]}" = "$0" ] && download_docker
