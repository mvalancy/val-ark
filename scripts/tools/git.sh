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
# Every file is checked before it replaces anything: the Windows ones against the sha256
# digest GitHub publishes for each release asset, the source against kernel.org's
# sha256sums.asc. Each keeps its digest beside it as <file>.sha256, which verify.sh's
# verify_git re-checks every cycle. A bad or missing file never removes the good mirror:
# the Windows pair is downloaded into a staging dir and swapped in only when both check
# out; the source lands under a temp name and moves into place (and prunes the old one)
# only after its check. A newer mirror is never replaced by an older fallback (#443).
#
# Knobs (tests and air-gapped re-mirrors): GIT_GFW_API (the Git for Windows latest-release
# API URL), GIT_GFW_DL_PREFIX (where its assets must live, default
# https://github.com/git-for-windows/git/releases/download/) and GIT_KERNEL_BASE (default
# https://www.kernel.org/pub/software/scm/git).
source "$(dirname "${BASH_SOURCE[0]}")/_common.sh"

TOOL_NAME="git"
GIT_GFW_API="${GIT_GFW_API:-https://api.github.com/repos/git-for-windows/git/releases/latest}"
GIT_GFW_DL_PREFIX="${GIT_GFW_DL_PREFIX:-https://github.com/git-for-windows/git/releases/download/}"
GIT_KERNEL_BASE="${GIT_KERNEL_BASE:-https://www.kernel.org/pub/software/scm/git}"
# The make flags of the minimal build: a C compiler, make and zlib are enough (tested with
# git 2.56.1). Spelled inline in the hints, never through a shell variable: zsh, the macOS
# default, does not word-split "$F", and make would see one argument.
GIT_MIN_FLAGS="NO_RUST=YesPlease NO_OPENSSL=YesPlease NO_CURL=YesPlease NO_EXPAT=YesPlease NO_GETTEXT=YesPlease NO_TCLTK=YesPlease"

_sha256() { if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1"; else shasum -a 256 "$1"; fi | awk '{print $1}'; }
_skipped() { DOWNLOAD_SKIPPED=$((${DOWNLOAD_SKIPPED:-0} + 1)); }
# Does FILE match the digest in FILE.sha256?
_digest_ok() { [ -s "$1" ] && [ -s "$1.sha256" ] && [ "$(_sha256 "$1")" = "$(awk 'NR==1{print $1}' "$1.sha256")" ]; }

# The Git for Windows release as lines: "tag <tag>" then "<name> <url> <sha256>" for the
# 64-bit PortableGit and MinGit. Every field is validated here, because it comes from the
# network: a name of the expected shape only, a URL under GIT_GFW_DL_PREFIX with no spaces
# or control characters, a digest of 64 hex characters. Anything else is left out.
git_gfw_release() {
    command -v python3 >/dev/null 2>&1 || { echo "error python3 is needed to read the GitHub release (JSON)"; return 0; }
    curl -fsS --retry 3 --retry-delay 5 --retry-all-errors --connect-timeout 10 --max-time 60 \
            -H "$(github_api_header)" "$GIT_GFW_API" 2>/dev/null \
        | GIT_GFW_DL_PREFIX="$GIT_GFW_DL_PREFIX" python3 -I -c '
import json, os, re, sys
try:
    r = json.load(sys.stdin)
except Exception:
    sys.exit(0)
pre = os.environ["GIT_GFW_DL_PREFIX"]
tag = r.get("tag_name") or ""
if not re.fullmatch(r"v?[0-9][0-9A-Za-z.]*", tag):
    sys.exit(0)
print("tag", tag)
for a in r.get("assets") or []:
    n, u, d = a.get("name") or "", a.get("browser_download_url") or "", a.get("digest") or ""
    if not re.fullmatch(r"(PortableGit-[0-9.]+-64-bit\.7z\.exe|MinGit-[0-9.]+-64-bit\.zip)", n):
        continue
    if not u.startswith(pre) or not u.endswith("/" + n) or re.search(r"[\s\x00-\x1f\x7f]", u):
        continue
    m = re.fullmatch(r"sha256:([0-9a-fA-F]{64})", d)
    if m:
        print(n, u, m.group(1).lower())
'
}

git_mirror_windows() {
    local rel tag ver dest stage name url sha bad=0 have
    rel="$(git_gfw_release)"
    case "$rel" in error\ *) log_error "git windows-x64: ${rel#error }"; return 1 ;; esac
    tag="$(printf '%s\n' "$rel" | awk '$1=="tag"{print $2}')"; ver="${tag#v}"
    if [ -z "$tag" ] || [ "$(printf '%s\n' "$rel" | grep -c '^PortableGit-')" != 1 ] || [ "$(printf '%s\n' "$rel" | grep -c '^MinGit-')" != 1 ]; then
        log_error "git windows-x64: could not read the Git for Windows release with both files and their sha256 digests (${GIT_GFW_API})"
        return 1
    fi
    dest="${TOOLS_DIR}/windows-x64/git"
    have="$({ cat "${dest}/.version"; } 2>/dev/null)"
    # A newer mirror stays untouched when the lookup returned an older release (#443).
    if [ -n "$have" ] && _version_newer "$have" "$ver"; then
        log_info "git windows-x64: keeping ${have} (newer than ${ver})"; _skipped; return 0
    fi
    # Current and intact: nothing to do.
    if [ "$have" = "$ver" ]; then
        local ok=1
        while read -r name url sha; do
            [ "$name" = tag ] && continue
            _digest_ok "${dest}/${name}" && [ "$(awk 'NR==1{print $1}' "${dest}/${name}.sha256")" = "$sha" ] || ok=0
        done <<< "$rel"
        if [ "$ok" = 1 ]; then log_info "Already exists: git windows-x64 ${ver} - skipping"; _skipped; return 0; fi
    fi
    # Download into a staging dir; the mirror is replaced only when both files check out.
    stage="${TOOLS_DIR}/windows-x64/.git-staging"
    rm -rf "$stage"; ensure_dir "$stage"
    while read -r name url sha; do
        [ "$name" = tag ] && continue
        # A file the current mirror already holds with the same digest is copied, not fetched.
        if [ -s "${dest}/${name}" ] && [ "$(_sha256 "${dest}/${name}")" = "$sha" ]; then
            cp -p "${dest}/${name}" "${stage}/${name}"
        elif ! download_file "$url" "${stage}/${name}" "git windows-x64 ${name%%-*}"; then
            bad=1; continue
        fi
        if [ "$(_sha256 "${stage}/${name}")" != "$sha" ]; then
            log_error "git windows-x64: sha256 mismatch for ${name} against the GitHub release digest - not used"
            bad=1; continue
        fi
        echo "${sha}  ${name}" > "${stage}/${name}.sha256"
    done <<< "$rel"
    if [ "$bad" != 0 ]; then
        rm -rf "$stage"
        [ -n "$have" ] && log_warn "git windows-x64: kept the ${have} mirror (the ${ver} files did not all check out)"
        return 1
    fi
    local pg mg
    pg="$(cd "$stage" && ls PortableGit-*-64-bit.7z.exe | head -1)"
    mg="$(cd "$stage" && ls MinGit-*-64-bit.zip | head -1)"
    write_install_hint "$stage" "git" "Git for Windows ${ver} (windows-x64)
=========================================

Two files, both checked against the sha256 GitHub publishes for them (beside each
as <file>.sha256):

  ${pg}
      The full Git for Windows: git, Git Bash, Git GUI, git-lfs. No installer, no admin.
      Double-click it (or run it from cmd) and pick a folder, e.g. C:\\PortableGit.
      Then start C:\\PortableGit\\git-bash.exe, or use git from cmd/PowerShell:
        set PATH=%PATH%;C:\\PortableGit\\cmd          (this window only)
        git --version
      To keep it on PATH, add C:\\PortableGit\\cmd in Settings > System > About >
      Advanced system settings > Environment Variables (avoid setx PATH: it cuts
      PATH at 1024 characters).

  ${mg}
      Just git.exe and what it needs, for scripts, CI and IDEs (no Bash, no GUI).
      Unzip it anywhere and add its cmd\\ folder to PATH the same way.

Clone from the Ark's Gitea (Library > Software > Git Forge) or from a mirrored bundle:
  git clone <name>.bundle

Source: https://github.com/git-for-windows/git (GPL-2.0)"
    echo "$ver" > "${stage}/.version"
    # Swap: the old mirror goes only now. Keep .dist/ (download history) if present.
    ensure_dir "$dest"
    find "$dest" -mindepth 1 -maxdepth 1 ! -name '.dist' -exec rm -rf {} + 2>/dev/null
    ( cd "$stage" && find . -mindepth 1 -maxdepth 1 -exec mv -f {} "$dest/" \; )
    rm -rf "$stage"
}

# The newest stable release in kernel.org's sha256sums.asc, and its digest.
git_source_release() {
    curl -fsS --retry 3 --retry-delay 5 --retry-all-errors --connect-timeout 10 --max-time 60 "${GIT_KERNEL_BASE}/sha256sums.asc" 2>/dev/null \
        | awk '$2 ~ /^git-[0-9]+\.[0-9]+\.[0-9]+\.tar\.xz$/ && $1 ~ /^[0-9a-f]+$/ && length($1) == 64 {v=$2; sub(/^git-/, "", v); sub(/\.tar\.xz$/, "", v); print v, $1}' \
        | sort -V | tail -1
}

git_mirror_source() {
    local line ver sha dir file tmp
    line="$(git_source_release)"
    ver="${line%% *}"; sha="${line#* }"
    if [ -z "$line" ]; then
        log_error "git source: could not read the release list and sha256 from ${GIT_KERNEL_BASE}/sha256sums.asc"
        return 1
    fi
    dir="${TOOLS_DIR}/sources/git-${ver}-src"; file="${dir}/git-${ver}.tar.xz"
    if [ -s "$file" ] && [ "$(_sha256 "$file")" = "$sha" ]; then
        echo "${sha}  git-${ver}.tar.xz" > "${file}.sha256"
        log_info "Already exists: git ${ver} source - skipping"; _skipped; return 0
    fi
    # Never trade a newer source mirrored earlier for an older fallback.
    local d have
    for d in "${TOOLS_DIR}"/sources/git-[0-9]*-src; do
        [ -d "$d" ] || continue
        have="${d##*/git-}"; have="${have%-src}"
        if _version_newer "$have" "$ver" && _digest_ok "${d}/git-${have}.tar.xz"; then
            log_info "git source: keeping ${have} (newer than ${ver})"; _skipped; return 0
        fi
    done
    # Download beside the mirror under a temp name; it replaces nothing until it checks out.
    tmp="${TOOLS_DIR}/sources/.git-${ver}.tar.xz.tmp"
    ensure_dir "${TOOLS_DIR}/sources"
    download_file "${GIT_KERNEL_BASE}/git-${ver}.tar.xz" "$tmp" "git ${ver} source" || { rm -f "$tmp"; return 1; }
    if [ "$(_sha256 "$tmp")" != "$sha" ]; then
        log_error "git source: sha256 mismatch for git-${ver}.tar.xz against sha256sums.asc - not used"
        rm -f "$tmp"; return 1
    fi
    ensure_dir "$dir"
    mv -f "$tmp" "$file" && echo "${sha}  git-${ver}.tar.xz" > "${file}.sha256"
    _prune_old_sources git "$ver"
}

# The newest source tarball on disk that matches its .sha256 (an absolute path), or nothing.
# git-[0-9]* never matches another tool's sources (git-lfs-...).
git_source_on_disk() {
    ls -d "${TOOLS_DIR}"/sources/git-[0-9]*-src/git-[0-9]*.tar.xz 2>/dev/null | sort -V \
        | while read -r f; do _digest_ok "$f" && echo "$f"; done | tail -1
}

git_hints() {
    local abs src ver plat arch
    abs="$(git_source_on_disk)"
    if [ -n "$abs" ]; then
        src="tools/sources/${abs#"${TOOLS_DIR}"/sources/}"
        ver="${abs##*/git-}"; ver="${ver%.tar.xz}"
    else
        src="tools/sources/git-<version>-src/git-<version>.tar.xz (not mirrored yet: scripts/tools/git.sh)"; ver="<version>"
    fi
    local build="  tar -xJf git-${ver}.tar.xz && cd git-${ver}
  make prefix=\$HOME/.local ${GIT_MIN_FLAGS} -j4 all
  make prefix=\$HOME/.local ${GIT_MIN_FLAGS} install
  \$HOME/.local/bin/git --version
  This minimal build needs only a C compiler, make and zlib headers, and covers local
  repositories, bundles (git clone x.bundle) and ssh or file remotes. For http(s) remotes,
  such as the Ark's Gitea, leave out NO_CURL and NO_EXPAT (needs libcurl and expat headers);
  leave out NO_RUST only with Rust's cargo installed (git 3.0 will require it)."
    for plat in linux-x86_64 linux-arm64; do
        case "$plat" in linux-arm64) arch=arm64 ;; *) arch=amd64 ;; esac
        write_install_hint "${TOOLS_DIR}/${plat}/git" "git" "Git (${plat})
================

Every mainstream Linux distribution packages git; on a box with no internet use one of these:

1. The offline .deb set 'dev-toolchain' (git, git-lfs and the compilers; data/apt-sets.tsv),
   built for the target's Ubuntu release (noble = 24.04, jammy = 22.04 as on Jetson):
     python3 scripts/lib/apt_offline.py build --suite <noble|jammy> --arch ${arch} --set dev-toolchain --dest <dir>
   then on the target box:
     echo 'deb [trusted=yes] file:<dir> ./' | sudo tee /etc/apt/sources.list.d/val-ark.list
     sudo apt-get update && sudo apt-get install git

2. Build the upstream release from source (needs a C compiler, make and zlib headers):
     ${src}
${build}"
    done
    write_install_hint "${TOOLS_DIR}/macos-arm64/git" "git" "Git (macos-arm64)
=================

macOS has no git of its own: /usr/bin/git only offers to install Apple's Command Line
Tools, and that download needs the internet. Apple's standalone installer (a .dmg from
developer.apple.com/download/all) needs an Apple developer sign-in, so the Ark cannot
mirror it. With no internet, then:

1. Any Mac that already has the Command Line Tools (check: xcode-select -p) can build the
   upstream release, which this Ark mirrors:
     ${src}
${build}

2. Without the Command Line Tools there is no compiler, so no offline git on that Mac.
   Install them once while online (xcode-select --install), or download the .dmg once
   from developer.apple.com and keep it: that file installs on other Macs offline.

Either way, a Mac can still read a mirrored repository in a browser: the Ark's Gitea
(Library > Software > Git Forge) browses and downloads source archives."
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
