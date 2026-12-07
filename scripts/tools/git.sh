#!/bin/bash
# Val Ark - Download Git (a git client for fresh Windows and macOS machines, #352)
#
# Gitea, every "build it from source" guide and the mirrored git bundles all need a git
# client, and a fresh Windows or macOS machine has none offline.
#
# Layout:
#   tools/windows-x64/git/PortableGit-<v>-64-bit.7z.exe   full Git for Windows (Git Bash, GUI),
#                                                         self-extracting, no install, no admin
#   tools/windows-x64/git/MinGit-<v>-64-bit.zip           git.exe only (for scripts and IDEs)
#   tools/sources/git-<v>-src/git-<v>.tar.xz              upstream source (kernel.org)
#   tools/{linux-x86_64,linux-arm64,macos-arm64}/git/INSTALL.txt
#                                                         Linux: the dev-toolchain .deb set or
#                                                         the source; macOS: the source, which
#                                                         needs Apple's Command Line Tools
#
# Every file is checked: the Windows ones against the sha256 digest GitHub publishes for
# each release asset, the source against kernel.org's sha256sums.asc. A mismatch deletes
# the file and logs an error. Version-gated, so the weekly refresh replaces old releases.
#
# Knobs (tests and air-gapped re-mirrors): GIT_GFW_API (the Git for Windows latest-release
# API URL) and GIT_KERNEL_BASE (default https://www.kernel.org/pub/software/scm/git).
source "$(dirname "${BASH_SOURCE[0]}")/_common.sh"

TOOL_NAME="git"
GIT_GFW_API="${GIT_GFW_API:-https://api.github.com/repos/git-for-windows/git/releases/latest}"
GIT_KERNEL_BASE="${GIT_KERNEL_BASE:-https://www.kernel.org/pub/software/scm/git}"

_sha256() { if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1"; else shasum -a 256 "$1"; fi | awk '{print $1}'; }

# The Git for Windows release as lines: "tag <tag>" then "<name> <url> <sha256>" for the
# 64-bit PortableGit and MinGit. Empty when the API cannot be read.
git_gfw_release() {
    curl -fsS --retry 3 --retry-delay 5 --retry-all-errors --connect-timeout 10 --max-time 60 -H "$(github_api_header)" "$GIT_GFW_API" 2>/dev/null | python3 -I -c '
import json, re, sys
try:
    r = json.load(sys.stdin)
except Exception:
    sys.exit(0)
print("tag", r.get("tag_name", ""))
for a in r.get("assets", []):
    n, d = a.get("name", ""), a.get("digest") or ""
    if re.fullmatch(r"(PortableGit-[0-9.]+-64-bit\.7z\.exe|MinGit-[0-9.]+-64-bit\.zip)", n) and d.startswith("sha256:"):
        print(n, a.get("browser_download_url", ""), d[7:].lower())
'
}

git_mirror_windows() {
    local rel tag dest bad=0 name url sha
    rel="$(git_gfw_release)"
    tag="$(printf '%s\n' "$rel" | awk '$1=="tag"{print $2}')"
    if [ -z "$tag" ] || [ "$(printf '%s\n' "$rel" | grep -vc '^tag ')" -lt 2 ]; then
        log_error "git windows-x64: could not read the Git for Windows release and its sha256 digests (${GIT_GFW_API})"
        return 1
    fi
    dest="${TOOLS_DIR}/windows-x64/git"
    version_gate "$dest" "${tag#v}"
    local have; have="$({ cat "${dest}/.version"; } 2>/dev/null)"
    # A newer mirror kept by version_gate stays untouched (see #443).
    if [ -n "$have" ] && _version_newer "$have" "${tag#v}"; then return 0; fi
    ensure_dir "$dest"
    while read -r name url sha; do
        [ -n "$name" ] && [ "$name" != tag ] || continue
        if ! download_file "$url" "${dest}/${name}" "git windows-x64 ${name%%-*}"; then bad=1; continue; fi
        if [ "$(_sha256 "${dest}/${name}")" != "$sha" ]; then
            log_error "git windows-x64: sha256 mismatch for ${name} against the GitHub release digest - removed the file"
            rm -f "${dest:?}/${name}"; bad=1
        fi
    done <<< "$rel"
    [ "$bad" = 0 ] || return 1
    local pg mg
    pg="$(cd "$dest" && ls PortableGit-*-64-bit.7z.exe 2>/dev/null | head -1)"
    mg="$(cd "$dest" && ls MinGit-*-64-bit.zip 2>/dev/null | head -1)"
    write_install_hint "$dest" "git" "Git for Windows ${tag#v} (windows-x64)
=========================================

Two files, both checked against the sha256 GitHub publishes for them:

  ${pg}
      The full Git for Windows: git, Git Bash, Git GUI, git-lfs. No installer, no admin.
      Double-click it (or run it from cmd) and pick a folder, e.g. C:\\PortableGit.
      Then run C:\\PortableGit\\git-bash.exe, or add C:\\PortableGit\\cmd to PATH:
        setx PATH \"%PATH%;C:\\PortableGit\\cmd\"
        git --version

  ${mg}
      Just git.exe and what it needs, for scripts, CI and IDEs (no Bash, no GUI).
      Unzip it anywhere and add its cmd\\ folder to PATH.

Clone from the Ark's Gitea (Library > Software > Git Forge) or from a mirrored bundle:
  git clone <name>.bundle

Source: https://github.com/git-for-windows/git (GPL-2.0)"
    version_stamp "$dest" "${tag#v}"
}

# The newest stable release in kernel.org's sha256sums.asc, and its digest.
git_source_release() {
    curl -fsS --retry 3 --retry-delay 5 --retry-all-errors --connect-timeout 10 --max-time 60 "${GIT_KERNEL_BASE}/sha256sums.asc" 2>/dev/null \
        | awk '$2 ~ /^git-[0-9]+\.[0-9]+\.[0-9]+\.tar\.xz$/ {v=$2; sub(/^git-/, "", v); sub(/\.tar\.xz$/, "", v); print v, $1}' \
        | sort -V | tail -1
}

git_mirror_source() {
    local line ver sha rel file
    line="$(git_source_release)"
    ver="${line%% *}"; sha="${line#* }"
    if [ -z "$line" ] || ! printf '%s' "$sha" | grep -qE '^[0-9a-f]{64}$'; then
        log_error "git source: could not read the release list and sha256 from ${GIT_KERNEL_BASE}/sha256sums.asc"
        return 1
    fi
    # Not $(...): the download counters _common.sh keeps would be lost in a subshell, and the
    # run would end "nothing was mirrored" after a good download.
    local out; out="$(mktemp "${TMPDIR:-/tmp}/git-src.XXXXXX")" || return 1
    mirror_source_tarball git "$ver" "${GIT_KERNEL_BASE}/git-${ver}.tar.xz" > "$out" || { rm -f "$out"; return 1; }
    rel="$(cat "$out")"; rm -f "$out"
    file="${TOOLS_DIR}/${rel#tools/}"
    if [ "$(_sha256 "$file")" != "$sha" ]; then
        log_error "git source: sha256 mismatch for git-${ver}.tar.xz against sha256sums.asc - removed the file"
        rm -f "$file"; return 1
    fi
    GIT_SRC_REL="$rel"; GIT_SRC_VER="$ver"
}

git_hints() {
    local src="${GIT_SRC_REL:-tools/sources/git-<version>-src/git-<version>.tar.xz}" plat arch
    local build="  tar -xJf git-${GIT_SRC_VER:-<version>}.tar.xz && cd git-${GIT_SRC_VER:-<version>}
  F=\"NO_RUST=YesPlease NO_OPENSSL=YesPlease NO_CURL=YesPlease NO_EXPAT=YesPlease NO_GETTEXT=YesPlease NO_TCLTK=YesPlease\"
  make prefix=\$HOME/.local \$F -j4 all && make prefix=\$HOME/.local \$F install
  \$HOME/.local/bin/git --version
  This minimal build needs only a C compiler, make and zlib headers, and covers local
  repositories, bundles (git clone x.bundle) and ssh or file remotes. For http(s) remotes,
  such as the Ark's Gitea, drop NO_CURL and NO_EXPAT (needs libcurl and expat headers);
  drop NO_RUST only with Rust's cargo installed (git 3.0 will require it)."
    for plat in linux-x86_64 linux-arm64; do
        case "$plat" in linux-arm64) arch=arm64 ;; *) arch=amd64 ;; esac
        write_install_hint "${TOOLS_DIR}/${plat}/git" "git" "Git (${plat})
================

Every Linux distribution packages git; on a box with no internet use one of these:

1. The offline .deb set 'dev-toolchain' (git, git-lfs and the compilers; data/apt-sets.tsv):
     python3 scripts/lib/apt_offline.py build --suite noble --arch ${arch} --set dev-toolchain --dest <dir>
   then on the target box:
     echo 'deb [trusted=yes] file:<dir> ./' | sudo tee /etc/apt/sources.list.d/val-ark.list
     sudo apt-get update && sudo apt-get install git

2. Build the upstream release from source (needs a C compiler, make and zlib headers):
     ${src}
${build}"
    done
    write_install_hint "${TOOLS_DIR}/macos-arm64/git" "git" "Git (macos-arm64)
=================

macOS has no git of its own: /usr/bin/git only asks to install Apple's Command Line Tools,
which needs the internet (or an Apple developer download, which needs a sign-in, so the Ark
cannot mirror it). With no internet, then:

1. Any Mac that already has the Command Line Tools (run: xcode-select -p) can build the
   upstream release, which this Ark mirrors:
     ${src}
${build}

2. Without the Command Line Tools there is no compiler, so no offline git on that Mac.
   Install them once while online (xcode-select --install) and keep the installer:
   Apple's .dmg from developer.apple.com/download/all can be copied to other Macs.

Either way, a Mac can still read a mirrored repository over the web: the Ark's Gitea
(Library > Software > Git Forge) browses and downloads source archives in a browser."
}

download_git() {
    log "Downloading ${TOOL_NAME}..."
    local bad=0
    git_mirror_windows || bad=$((bad + 1))
    git_mirror_source || bad=$((bad + 1))
    git_hints
    if [ "$bad" -eq 0 ]; then
        log_success "${TOOL_NAME} download complete."
    else
        log_warn "${TOOL_NAME}: ${bad} of 2 parts missing (see errors above)."
    fi
}

[ "${BASH_SOURCE[0]}" = "$0" ] && download_git
