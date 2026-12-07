#!/bin/bash
# Val Ark - Download Headscale (the self-hosted Tailscale control server, #350)
#
# Headscale is one static Go binary. Upstream publishes a plain executable per
# platform on the GitHub release, with every file's sha256 in checksums.txt.
# There is no Windows server build: Windows machines join as Tailscale clients.
#
# Layout (one runnable file per platform, no archive to unpack):
#   tools/linux-x86_64/headscale/headscale   <- headscale_<v>_linux_amd64
#   tools/linux-arm64/headscale/headscale    <- headscale_<v>_linux_arm64
#   tools/macos-arm64/headscale/headscale    <- headscale_<v>_darwin_arm64
#
# Every file is sha256-checked against upstream's checksums.txt; a mismatch deletes
# the file and logs an error. Version-gated, so the weekly loop refresh replaces an
# old release in place. scripts/services/headscale.sh runs it on the Ark: the newest
# of this mirror and the developer-stack one, as a pinned private copy.
#
# Knobs (tests and air-gapped re-mirrors): HEADSCALE_DL_BASE (default
# https://github.com/juanfont/headscale/releases/download) and HEADSCALE_VERSION
# (skip the GitHub latest-release lookup).
source "$(dirname "${BASH_SOURCE[0]}")/_common.sh"

TOOL_NAME="headscale"
PINNED_VERSION="0.29.7"
HEADSCALE_DL_BASE="${HEADSCALE_DL_BASE:-https://github.com/juanfont/headscale/releases/download}"

# Latest release version (bare, no leading v), falling back to the pin offline.
headscale_latest_version() {
    if [ -n "${HEADSCALE_VERSION:-}" ]; then echo "${HEADSCALE_VERSION#v}"; return 0; fi
    local t; t=$(github_latest_tag "juanfont/headscale" "v${PINNED_VERSION}")
    echo "${t#v}"
}

# headscale_asset PLATFORM VERSION -> upstream file name for that Val Ark platform dir.
headscale_asset() {
    case "$1" in
        linux-x86_64) echo "headscale_$2_linux_amd64" ;;
        linux-arm64)  echo "headscale_$2_linux_arm64" ;;
        macos-arm64)  echo "headscale_$2_darwin_arm64" ;;
        *) return 1 ;;
    esac
}

# headscale_sha256_ok FILE SUMS ASSET -> true when FILE's sha256 is ASSET's line in SUMS.
headscale_sha256_ok() {
    local want got
    want=$(awk -v a="$3" '$2==a || $2=="*"a {print tolower($1); exit}' "$2" 2>/dev/null)
    printf '%s' "$want" | grep -qE '^[0-9a-f]{64}$' || return 1
    if command -v sha256sum >/dev/null 2>&1; then got=$(sha256sum "$1" | awk '{print $1}')
    else got=$(shasum -a 256 "$1" | awk '{print $1}'); fi
    [ "$got" = "$want" ]
}

# headscale_mirror_platform PLATFORM VERSION SUMS -> 0 when present and verified.
headscale_mirror_platform() {
    local plat="$1" ver="$2" sums="$3" asset dest url
    asset=$(headscale_asset "$plat" "$ver") || { log_error "headscale: unknown platform ${plat}"; return 1; }
    dest="${TOOLS_DIR}/${plat}/headscale"
    url="${HEADSCALE_DL_BASE}/v${ver}/${asset}"

    version_gate "$dest" "$ver"
    # version_gate keeps a NEWER mirror when the lookup fell back to the pin (rate limit,
    # offline). Stop here too: downloading the older release over it would leave the
    # newer .version label on an older binary (version_stamp never downgrades).
    local have; have="$({ cat "${dest}/.version"; } 2>/dev/null)"
    if [ -n "$have" ] && [ -s "${dest}/headscale" ] && _version_newer "$have" "$ver"; then
        return 0
    fi
    ensure_dir "$dest"
    # download_file logs its own error (with the URL and the reason) when a fetch fails.
    download_file "$url" "${dest}/headscale" "headscale ${plat}" || return 1
    if ! headscale_sha256_ok "${dest}/headscale" "$sums" "$asset"; then
        log_error "headscale ${plat}: sha256 mismatch against checksums.txt (${asset}) - removed the file"
        rm -f "${dest:?}/headscale"
        return 1
    fi
    chmod +x "${dest}/headscale" 2>/dev/null || true
    write_install_hint "$dest" "headscale" "Headscale ${ver} (${plat})
==============================

The self-hosted control server for Tailscale clients: with it, the Tailscale
apps the Ark mirrors form a private mesh VPN with no internet.
Checksum: from upstream's checksums.txt, verified when mirrored.

On the Val Ark host, run it as a LAN service (HTTPS 8444 with the local CA,
built-in DERP relay, no public relay map):
  add headscale to VALARK_SERVICES in .env, or: scripts/services/headscale.sh start
  scripts/services/headscale.sh authkey     # a join key + the tailscale up command

On another machine: chmod +x headscale; ./headscale version
Then follow the Developer stack guide (Library > Developer stack > headscale)
for a minimal offline config.

Docs: https://headscale.net  -  Source: https://github.com/juanfont/headscale (BSD-3-Clause)"
    version_stamp "$dest" "$ver"
    return 0
}

download_headscale() {
    log "Downloading ${TOOL_NAME}..."
    local ver plat bad=0 sums
    ver=$(headscale_latest_version)
    sums="$(mktemp "${TMPDIR:-/tmp}/headscale-sums.XXXXXX")" || return 1
    if ! download_file "${HEADSCALE_DL_BASE}/v${ver}/checksums.txt" "$sums" "headscale ${ver} checksums"; then
        rm -f "$sums"
        log_warn "${TOOL_NAME} ${ver}: no checksums.txt, nothing mirrored (PARTIAL)."
        return 0
    fi
    for plat in linux-x86_64 linux-arm64 macos-arm64; do
        headscale_mirror_platform "$plat" "$ver" "$sums" || bad=$((bad + 1))
    done
    rm -f "$sums"
    if [ "$bad" -eq 0 ]; then
        log_success "${TOOL_NAME} ${ver} download complete."
    else
        log_warn "${TOOL_NAME} ${ver}: ${bad} of 3 platforms missing (see errors above)."
    fi
}

[ "${BASH_SOURCE[0]}" = "$0" ] && download_headscale
