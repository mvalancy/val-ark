#!/bin/bash
###############################################################################
# Val Ark - Download FFmpeg
#
# linux + windows: BtbN rolling "master latest" GPL builds -- current by design.
# macos-arm64: native Apple Silicon builds from osxexperts.net. (evermeet.cx
# only ships x86_64 binaries, which would need Rosetta on M-series Macs.)
###############################################################################
source "$(dirname "${BASH_SOURCE[0]}")/_common.sh"

TOOL_NAME="ffmpeg"

# osxexperts.net names its arm64 zips by major.minor with the dot stripped,
# e.g. ffmpeg81arm.zip == FFmpeg 8.1. Fallback tag if the site is unreachable.
MACOS_PINNED_TAG="81"

# Resolve the newest arm64 build tag from the osxexperts.net homepage, falling
# back to the pin. (The site rate-limits bursts, so this is a single fetch.)
resolve_macos_tag() {
    local tag
    tag=$(curl -fsSL --max-time 20 https://www.osxexperts.net/ 2>/dev/null \
        | grep -oE 'ffmpeg[0-9]+arm\.zip' | sed 's/^ffmpeg//; s/arm\.zip$//' | sort -n | tail -1)
    [ -n "$tag" ] && echo "$tag" || echo "$MACOS_PINNED_TAG"
}

FFMPEG_BTBN_API="${FFMPEG_BTBN_API:-https://api.github.com/repos/FFmpeg-Builds/FFmpeg-Builds}"
FFMPEG_BTBN_DL="${FFMPEG_BTBN_DL:-https://github.com/FFmpeg-Builds/FFmpeg-Builds/releases/download/}"

# The newest dated BtbN build as lines: "tag <autobuild-...>" then "<key> <name> <url> <sha256>"
# for linuxarm64, linux64 and win64 (GPL builds). Every field is validated (it comes from the
# network): the tag's shape, an asset name of the expected shape, a URL under FFMPEG_BTBN_DL
# for that tag and name, a 64-hex digest. Nothing is printed when no build qualifies.
btbn_release() {
    command -v python3 >/dev/null 2>&1 || return 0
    curl -fsSL --retry 2 --connect-timeout 10 --max-time 60 -H "$(github_api_header)" \
            "${FFMPEG_BTBN_API}/releases?per_page=15" 2>/dev/null \
        | FFMPEG_BTBN_DL="$FFMPEG_BTBN_DL" python3 -I -c '
import json, os, re, sys
try:
    rels = json.load(sys.stdin)
except Exception:
    sys.exit(0)
pre = os.environ["FFMPEG_BTBN_DL"]
want = {"linuxarm64": r"ffmpeg-N-[0-9]+-g[0-9a-f]+-linuxarm64-gpl\.tar\.xz",
        "linux64": r"ffmpeg-N-[0-9]+-g[0-9a-f]+-linux64-gpl\.tar\.xz",
        "win64": r"ffmpeg-N-[0-9]+-g[0-9a-f]+-win64-gpl\.zip"}
best = None
for r in rels if isinstance(rels, list) else []:
    tag = r.get("tag_name") or ""
    if not re.fullmatch(r"autobuild-[0-9]{4}-[0-9]{2}-[0-9]{2}-[0-9]{2}-[0-9]{2}", tag):
        continue
    found = {}
    for a in r.get("assets") or []:
        n, u, d = a.get("name") or "", a.get("browser_download_url") or "", a.get("digest") or ""
        for k, pat in want.items():
            m = re.fullmatch(r"sha256:([0-9a-fA-F]{64})", d)
            if re.fullmatch(pat, n) and u == pre + tag + "/" + n and m:
                found[k] = (n, u, m.group(1).lower())
    if len(found) == len(want) and (best is None or tag > best[0]):
        best = (tag, found)
if best:
    print("tag", best[0])
    for k, (n, u, d) in sorted(best[1].items()):
        print(k, n, u, d)
'
}

_ffmpeg_sha256() { if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1"; else shasum -a 256 "$1"; fi | awk '{print $1}'; }

# btbn_platform PLAT KEY RELEASE TAG: mirror one platform's build from RELEASE (btbn_release).
btbn_platform() {
    local plat="$1" key="$2" rel="$3" tag="$4" dest have line name url sha st arc
    dest="${TOOLS_DIR}/${plat}/ffmpeg"
    have="$({ cat "${dest}/.version"; } 2>/dev/null)"
    line="$(printf '%s\n' "$rel" | awk -v k="$key" '$1==k')"
    if [ -z "$tag" ] || [ -z "$line" ]; then
        if [ -n "$have" ] && [ -x "${dest}/bin/ffmpeg" -o -f "${dest}/bin/ffmpeg.exe" ]; then
            log "ffmpeg ${plat}: keeping build ${have} (the BtbN release lookup gave nothing usable)"
            DOWNLOAD_SKIPPED=$((DOWNLOAD_SKIPPED + 1)); return 0
        fi
        log_error "ffmpeg ${plat}: could not read the BtbN build list with sha256 digests (${FFMPEG_BTBN_API})"
        return 1
    fi
    read -r _ name url sha <<< "$line"
    if [ "$have" = "$tag" ] && { [ -x "${dest}/bin/ffmpeg" ] || [ -f "${dest}/bin/ffmpeg.exe" ]; }; then
        log_info "Already exists: ffmpeg ${plat} ${tag} - skipping"; DOWNLOAD_SKIPPED=$((DOWNLOAD_SKIPPED + 1)); return 0
    fi
    if [ -n "$have" ] && _version_newer "$have" "$tag"; then
        log "ffmpeg ${plat}: keeping ${have} (newer than ${tag})"; DOWNLOAD_SKIPPED=$((DOWNLOAD_SKIPPED + 1)); return 0
    fi
    st="${TOOLS_DIR}/${plat}/.ffmpeg-staging"; rm -rf "$st"; ensure_dir "$st/x"
    arc="${st}/${name}"
    download_file "$url" "$arc" "FFmpeg ${plat}" || { rm -rf "$st"; return 1; }
    if [ "$(_ffmpeg_sha256 "$arc")" != "$sha" ]; then
        log_error "ffmpeg ${plat}: sha256 mismatch for ${name} against the GitHub release digest - not used"
        rm -rf "$st"; return 1
    fi
    case "$name" in
        *.tar.xz) tar -xJf "$arc" -C "$st/x" --strip-components 1 2>/dev/null ;;
        *.zip)    unzip -qo "$arc" -d "$st/x" >/dev/null 2>&1 && { local nd; nd="$(find "$st/x" -mindepth 1 -maxdepth 1 -type d | head -1)"
                  [ -n "$nd" ] && [ ! -e "$st/x/bin" ] && mv "$nd"/* "$st/x/" 2>/dev/null && rmdir "$nd" 2>/dev/null; true; } ;;
    esac
    if [ ! -x "$st/x/bin/ffmpeg" ] && [ ! -f "$st/x/bin/ffmpeg.exe" ]; then
        log_error "ffmpeg ${plat}: ${name} did not unpack to bin/ffmpeg - not used"; rm -rf "$st"; return 1
    fi
    echo "${sha}  ${name}" > "$st/x/${name}.sha256"
    echo "$tag" > "$st/x/.version"
    mkdir -p "$dest"
    find "$dest" -mindepth 1 -maxdepth 1 ! -name '.dist' -exec rm -rf {} + 2>/dev/null
    ( cd "$st/x" && find . -mindepth 1 -maxdepth 1 -exec mv -f {} "$dest/" \; )
    rm -rf "$st"
    log_success "FFmpeg ${plat} ${tag} mirrored"
    DOWNLOAD_SUCCESS=$((DOWNLOAD_SUCCESS + 1))
}

download_ffmpeg() {
    log "Downloading ${TOOL_NAME}..."

    # Linux and Windows: BtbN's FFmpeg builds (the repository moved to FFmpeg-Builds/FFmpeg-Builds,
    # #460). The rolling "latest" release names no build, so take the newest dated
    # autobuild-YYYY-MM-DD-HH-MM release: its tag is the stamp (dates compare correctly), and
    # its files are fixed and carry a sha256 digest each. Every archive is checked, unpacked
    # into a staging dir and swapped in only when complete. With no answer from the API, a
    # mirrored build is kept and nothing unverified is downloaded.
    local rel btbn_tag
    rel="$(btbn_release)"
    btbn_tag="$(printf '%s\n' "$rel" | awk '$1=="tag"{print $2}')"
    btbn_platform linux-arm64 linuxarm64 "$rel" "$btbn_tag"
    btbn_platform linux-x86_64 linux64 "$rel" "$btbn_tag"
    btbn_platform windows-x64 win64 "$rel" "$btbn_tag"

    # macOS arm64: native Apple Silicon builds from osxexperts.net.
    # Each zip holds a single binary at the zip root (plus __MACOSX metadata).
    # download_and_extract can't be used twice into one dir -- after the first
    # extraction (+.dist archive copies) its ">=2 files" check would skip the
    # second zip -- so download each zip to a distinct .dist name and unzip
    # explicitly, ensuring BOTH binaries land.
    local MACOS_DIR="$TOOLS_DIR/macos-arm64/ffmpeg"
    ensure_dir "$MACOS_DIR"
    local mac_tag
    mac_tag="$(resolve_macos_tag)"
    version_gate "$MACOS_DIR" "$mac_tag"

    local mac_ok=1 mac_bin mac_zip
    for mac_bin in ffmpeg ffprobe; do
        mac_zip="$MACOS_DIR/.dist/${mac_bin}${mac_tag}arm.zip"
        download_file "https://www.osxexperts.net/${mac_bin}${mac_tag}arm.zip" \
            "$mac_zip" "FFmpeg macOS arm64 (${mac_bin} ${mac_tag})"
        if [ -s "$mac_zip" ] && [ ! -f "$MACOS_DIR/$mac_bin" ]; then
            unzip -o -q "$mac_zip" -x "__MACOSX/*" -d "$MACOS_DIR" 2>/dev/null \
                && chmod +x "$MACOS_DIR/$mac_bin" 2>/dev/null
        fi
        [ -f "$MACOS_DIR/$mac_bin" ] || mac_ok=0
    done
    [ "$mac_ok" = "1" ] && version_stamp "$MACOS_DIR" "$mac_tag"

    log_success "FFmpeg download complete"
}

# Run if called directly
[ "${BASH_SOURCE[0]}" = "$0" ] && download_ffmpeg
