#!/bin/bash
###############################################################################
# Val Ark - Shared Download Library
# Sourced by individual tool download scripts
#
# FUNCTION INDEX (grep a name to jump; see scripts/tools/AGENTS.md for shapes)
#   Logging / util
#     log / log_success / log_error / log_info / log_warn  timestamped output
#     elapsed_since <epoch>            human-readable elapsed time
#     ensure_dir <dir>                 mkdir -p (moves a file aside if one blocks)
#   GitHub release lookup
#     github_api_header                auth header if GITHUB_TOKEN set
#     github_latest_tag REPO FALLBACK  latest release tag (falls back offline)
#     github_asset_url REPO TAG PAT    first asset URL matching a grep pattern
#   Download / extract
#     download_file URL DEST           idempotent, size-verified, .part-resume,
#                                      atomic-rename single-file download (retries)
#     download_and_extract URL DEST LABEL STRIP  skip-if-extracted; tar/zip/AppImage
#   Refresh gating (opt-in self-update via the weekly loop)
#     version_gate  DIR VERSION        keep current-or-newer mirror, else clear stale
#     version_stamp DIR VERSION        record VERSION in DIR/.version (never downgrades)
#     _version_newer A B               true only if both version-shaped and A > B
#   Source builds / hints
#     clone_repo URL REF DEST [LABEL] [submodules]  shallow clone (then create_source_tarball)
#     create_source_tarball SRC LABEL VER  pack a checkout (excludes .git)
#     write_install_hint DIR TOOL TEXT     INSTALL.txt for no-binary platforms
#     cuda_build_hint DIR NAME ARCH FLAG BINS [EXTRA]  INSTALL.txt to build a source clone with
#                                      the mirrored CMake + Ninja (llama.cpp / whisper.cpp / sd.cpp)
###############################################################################

# Don't re-source if already loaded
[ -n "$_COMMON_LOADED" ] && return 0
_COMMON_LOADED=1

# Resolve project root from this file's location
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$(dirname "$SCRIPT_DIR")")"

# Honour the unified data-root layout (.env / VAL_ARK_DATA) when available.
# Falls back to the classic repo-relative layout otherwise.
if [ -f "${PROJECT_ROOT}/scripts/lib/valark-env.sh" ]; then
    # shellcheck source=../lib/valark-env.sh
    . "${PROJECT_ROOT}/scripts/lib/valark-env.sh"
fi
TOOLS_DIR="${TOOLS_DIR:-${PROJECT_ROOT}/tools}"
LOG_DIR="${LOG_DIR:-${TOOLS_DIR}/.logs}"
MAX_RETRIES="${VALARK_DL_RETRIES:-5}"
RETRY_DELAY="${VALARK_DL_RETRY_DELAY:-15}"

# Fresh CA bundle: some appliances (e.g. the UT2/RK3588 NAS) ship a stale system
# CA store that fails TLS to newer download hosts (download.kde.org, curl.se, ...).
# If Val Ark has fetched a current bundle (setup.sh does this), point curl at it so
# every download here trusts modern certs. curl honours $CURL_CA_BUNDLE natively.
if [ -z "${CURL_CA_BUNDLE:-}" ]; then
    for _va_ca in "${STATE_DIR:-}/cacert.pem" "${ASSETS_DIR:-}/cacert.pem"; do
        if [ -n "$_va_ca" ] && [ -s "$_va_ca" ]; then export CURL_CA_BUNDLE="$_va_ca"; break; fi
    done
fi

# Optional GitHub token for higher API rate limits
GITHUB_TOKEN="${GITHUB_TOKEN:-}"

# Counters (shared across tool scripts when orchestrated)
DOWNLOAD_SUCCESS="${DOWNLOAD_SUCCESS:-0}"
DOWNLOAD_FAILED="${DOWNLOAD_FAILED:-0}"
DOWNLOAD_SKIPPED="${DOWNLOAD_SKIPPED:-0}"

# Colors (disabled when FORCE_COLOR=0 or non-interactive)
if [ "${FORCE_COLOR:-}" = "0" ] || [ ! -t 1 ]; then
    RED='' GREEN='' YELLOW='' BLUE='' CYAN='' NC=''
else
    RED='\033[0;31m'
    GREEN='\033[0;32m'
    YELLOW='\033[1;33m'
    BLUE='\033[0;34m'
    CYAN='\033[0;36m'
    NC='\033[0m'
fi

###############################################################################
# Logging
###############################################################################

log() {
    local msg="[$(date '+%H:%M:%S')] $*"
    echo -e "$msg"
    [ -n "$LOG_FILE" ] && echo -e "$msg" >> "$LOG_FILE" 2>/dev/null
    return 0   # a script whose last line is log_success must not exit 1 when LOG_FILE is unset
}
log_success() { log "${GREEN}OK${NC}: $*"; }
_VA_ERRORS=0
# log_error is often called inside $(...) (github_asset_url): a plain counter would die with the
# subshell, so every error also appends one byte to a per-run file that the exit trap reads.
_VA_ERR_FILE="$(mktemp "${TMPDIR:-/tmp}/valark-errs.XXXXXX" 2>/dev/null || true)"
log_error()   { _VA_ERRORS=$((_VA_ERRORS + 1)); [ -n "$_VA_ERR_FILE" ] && printf x >> "$_VA_ERR_FILE" 2>/dev/null; log "${RED}ERROR${NC}: $*"; }
log_info()    { log "${BLUE}INFO${NC}: $*"; }
log_warn()    { log "${YELLOW}WARN${NC}: $*"; }

# Truthful exit status for a tool script (opt-in: download-tools.sh run_tool sets
# VALARK_STRICT_EXIT=1). The scripts end with `log_success "... download complete"` whatever
# happened, so a run where EVERY fetch failed (GitHub rate limit, 404, no network, wrong
# arch) exited 0 and the web UI reported "complete". Now: errors were logged and NOTHING
# was downloaded/extracted/skipped-as-present => exit 1. A partial result (some platforms
# fine, some without an upstream asset) stays exit 0 — the job verifier lists what is
# missing per platform — but is announced here so the log says it.
_va_strict_exit() {
    local rc=$?
    local nerr="${_VA_ERRORS:-0}" fcount=0
    if [ -n "${_VA_ERR_FILE:-}" ] && [ -f "$_VA_ERR_FILE" ]; then
        fcount=$(wc -c < "$_VA_ERR_FILE" 2>/dev/null | tr -d ' ')
        [ "${fcount:-0}" -gt "$nerr" ] 2>/dev/null && nerr="$fcount"
        rm -f "${_VA_ERR_FILE:?}" 2>/dev/null
    fi
    [ "${VALARK_STRICT_EXIT:-0}" = "1" ] || return $rc
    if [ "$rc" -eq 0 ] && [ "$nerr" -gt 0 ]; then
        if [ $(( ${DOWNLOAD_SUCCESS:-0} + ${DOWNLOAD_SKIPPED:-0} )) -eq 0 ]; then
            echo "FAILED: ${nerr} error(s) and nothing was mirrored" >&2
            exit 1
        fi
        echo "WARN: PARTIAL: ${nerr} error(s); ${DOWNLOAD_SUCCESS:-0} item(s) mirrored, ${DOWNLOAD_SKIPPED:-0} already present" >&2
    fi
    return $rc
}
trap _va_strict_exit EXIT

# Human-readable elapsed time since an epoch start (used by orchestrators).
elapsed_since() {
    local start="${1:-0}" now diff h m s
    now=$(date +%s); diff=$(( now - start ))
    [ "$diff" -lt 0 ] && diff=0
    h=$(( diff / 3600 )); m=$(( (diff % 3600) / 60 )); s=$(( diff % 60 ))
    if [ "$h" -gt 0 ]; then echo "${h}h ${m}m ${s}s"
    elif [ "$m" -gt 0 ]; then echo "${m}m ${s}s"
    else echo "${s}s"; fi
}

ensure_dir() {
    if [ -f "$1" ]; then
        # File exists at directory path - move it aside
        mv "$1" "${1}.bak" 2>/dev/null
        mkdir -p "$1" 2>/dev/null
        mv "${1}.bak" "$1/$(basename "$1")" 2>/dev/null
    else
        mkdir -p "$1" 2>/dev/null || true
    fi
}

###############################################################################
# GitHub API Helpers
###############################################################################

github_api_header() {
    if [ -n "$GITHUB_TOKEN" ]; then
        echo "Authorization: token ${GITHUB_TOKEN}"
    else
        echo "X-No-Auth: true"
    fi
}

# Resolve latest release tag for a GitHub repo
# Usage: github_latest_tag "owner/repo" "fallback-tag"
github_latest_tag() {
    local repo="$1"
    local fallback="$2"
    local api_url="https://api.github.com/repos/${repo}/releases/latest"

    local tag
    # -L: a moved or renamed repository answers 301 (BtbN/FFmpeg-Builds did, #460).
    tag=$(curl -sSL --connect-timeout 5 --max-time 10 -H "$(github_api_header)" "$api_url" 2>/dev/null \
        | grep '"tag_name"' | head -1 | sed 's/.*"tag_name": *"\([^"]*\)".*/\1/')

    if [ -z "$tag" ]; then
        log_warn "Could not resolve latest for ${repo}, using: ${fallback}" >&2
        echo "$fallback"
    else
        log_info "Resolved ${repo} -> ${tag}" >&2
        echo "$tag"
    fi
}

# Turn a GitHub API JSON error body into one human sentence (empty = not an API error).
# The body is what GitHub sends with a 403/404/401: {"message":"API rate limit exceeded..."}.
_github_api_error() {
    local body="$1" msg
    case "$body" in *'"assets"'*|*'"tag_name"'*) return 0 ;; esac
    msg=$(printf '%s' "$body" | grep -o '"message": *"[^"]*"' | head -1 | sed 's/"message": *"\(.*\)"/\1/')
    [ -n "$msg" ] || return 0
    case "$msg" in
        *"rate limit"*) echo "GitHub API rate limit exceeded (unauthenticated: 60 requests/hour per IP). Set GITHUB_TOKEN in .env to raise it to 5000/hour, or retry later." ;;
        "Bad credentials"*) echo "GitHub rejected the configured GITHUB_TOKEN (Bad credentials) - fix or remove it." ;;
        "Not Found"*) echo "GitHub: release or repository not found (HTTP 404)." ;;
        *) echo "GitHub API error: ${msg:0:160}" ;;
    esac
}

# Find asset download URL matching a pattern in a release
# Usage: github_asset_url "repo" "tag" "grep-pattern"
# Prints the URL (or nothing). A failure is never silent: an API error (rate limit,
# bad token, 404, unreachable) is logged as an ERROR with the reason, and "the release
# exists but has no asset matching this pattern" (e.g. no aarch64 build) is logged as a
# WARN - both to stderr, since stdout is the captured URL.
github_asset_url() {
    local repo="$1"
    local tag="$2"
    local pattern="$3"
    local api_url="https://api.github.com/repos/${repo}/releases/tags/${tag}"

    local body rc
    body=$(curl -sSL --connect-timeout 5 --max-time 10 -H "$(github_api_header)" "$api_url" 2>/dev/null)
    rc=$?
    if [ -z "$body" ]; then
        log_error "GitHub API unreachable for ${repo} (network/DNS/timeout, curl exit ${rc}) - cannot look up '${pattern}'" >&2
        return 0
    fi
    local apierr; apierr=$(_github_api_error "$body")
    if [ -n "$apierr" ]; then
        log_error "${apierr} (${repo} ${tag})" >&2
        return 0
    fi
    local url
    url=$(printf '%s' "$body" | grep "browser_download_url" | grep -i "$pattern" | head -1 \
        | sed 's/.*"browser_download_url": *"\([^"]*\)".*/\1/')
    if [ -z "$url" ]; then
        log_warn "${repo} ${tag} has no release asset matching '${pattern}' (no build published for this platform/arch)" >&2
    fi
    echo "$url"
}

###############################################################################
# Download Helpers
###############################################################################

# Download a file with retries (never aborts script)
download_file() {
    local url="$1"
    local dest_path="$2"
    local label="${3:-$(basename "$dest_path")}"
    local attempt=1

    # A version_gate that kept a NEWER mirror in this dir (the release lookup fell back to an
    # older pin) means this URL is the older release: never write it over the newer one, or
    # the file would be the old binary under the newer .version label (#443).
    if _vg_kept_newer "$dest_path"; then
        log_info "Keeping the newer mirror: ${label} - skipping"
        DOWNLOAD_SKIPPED=$((DOWNLOAD_SKIPPED + 1))
        return 0
    fi

    ensure_dir "$(dirname "$dest_path")"

    # Expected size from the server (best-effort; empty when it won't say, e.g.
    # chunked responses or offline). Used to detect partials at the final name
    # left by older versions of this function, and to verify completions.
    local expected=""
    if command -v curl >/dev/null 2>&1; then
        expected=$(curl -fsIL --connect-timeout 20 --max-time 60 "$url" 2>/dev/null | tr -d '\r' \
                   | awk 'tolower($1)=="content-length:"{n=$2} END{print n}')
    fi

    if [ -f "$dest_path" ] && [ -s "$dest_path" ]; then
        local have
        have=$(stat -c%s "$dest_path" 2>/dev/null || echo 0)
        if [ -z "$expected" ] || [ "$have" = "$expected" ]; then
            log_info "Already exists: ${label} - skipping"
            DOWNLOAD_SKIPPED=$((DOWNLOAD_SKIPPED + 1))
            return 0
        fi
        log_warn "Existing ${label} is ${have}B but upstream says ${expected}B - re-downloading"
        rm -f "$dest_path" 2>/dev/null
    fi

    [ -f "$dest_path" ] && [ ! -s "$dest_path" ] && rm -f "$dest_path" 2>/dev/null

    # Download to a .part temp and rename into place only when complete (and
    # size-verified when possible), so an interrupted run can never leave a
    # partial that later looks like the real artifact. The .part resumes across
    # retries and runs. Stall detection (<1KB/s for 2min) instead of a hard
    # --max-time, which killed legitimate multi-GB downloads on slow links.
    local part="${dest_path}.part"
    local why="network error or timeout"
    while [ $attempt -le $MAX_RETRIES ]; do
        log_info "Downloading ${label} (attempt ${attempt}/${MAX_RETRIES})"
        # Tell the web UI which file is being written (and how big it should end up) so its
        # progress bar is the REAL bytes of this file - never a guessed percent. Only emitted
        # when the web server spawned us (VALARK_JOB_MARKERS=1); tab-separated:
        #   @@valark-dl <total-bytes|0> <part-path> <sparse 0|1> <label>
        [ "${VALARK_JOB_MARKERS:-}" = "1" ] && printf '@@valark-dl\t%s\t%s\t0\t%s\n' "${expected:-0}" "$part" "$label"

        local status=1
        if command -v curl >/dev/null 2>&1; then
            curl -fL --progress-bar --connect-timeout 30 \
                --speed-limit 1024 --speed-time "${VALARK_DL_SPEED_TIME:-120}" \
                -C - -o "$part" "$url" 2>&1
            status=$?
            # 33: server can't resume this URL - restart the transfer fresh
            [ $status -eq 33 ] && rm -f "${part:?}" 2>/dev/null
        elif command -v wget >/dev/null 2>&1; then
            wget --progress=dot:mega --timeout=60 --tries=1 -c \
                "$url" -O "$part" 2>&1
            status=$?
        fi

        if [ $status -eq 0 ] && [ -f "$part" ] && [ -s "$part" ]; then
            local got
            got=$(stat -c%s "$part" 2>/dev/null || echo 0)
            if [ -n "$expected" ] && [ "$got" != "$expected" ]; then
                why="size mismatch: got ${got} bytes, upstream says ${expected}"
                log_warn "${label}: ${why} - retrying"
                rm -f "${part:?}" 2>/dev/null
            else
                mv -f "$part" "$dest_path"
                local size=$(du -h "$dest_path" 2>/dev/null | cut -f1)
                log_success "Downloaded: ${label} (${size})"
                DOWNLOAD_SUCCESS=$((DOWNLOAD_SUCCESS + 1))
                return 0
            fi
        elif [ $status -eq 0 ]; then
            why="zero-byte response (the server returned an empty file)"
            log_warn "${label}: ${why}"
            rm -f "${part:?}" 2>/dev/null
        else
            why="download failed (curl exit ${status})"
            # A 4xx will not fix itself: don't burn 5 attempts x minutes of back-off on it.
            local code
            code=$(_http_probe "$url")
            case "$code" in
                404|410) why="HTTP ${code} - not found upstream (the file was moved or removed)"; break ;;
                401|403) why="HTTP ${code} - access denied / authentication required for this source"; break ;;
                429)     why="HTTP 429 - rate limited by the source"; break ;;
                408)     why="HTTP 408 - the source timed out" ;;
                4??)     why="HTTP ${code} from the source"; break ;;
                5??)     why="HTTP ${code} - the source is having trouble" ;;
            esac
        fi
        attempt=$((attempt + 1))
        if [ $attempt -le $MAX_RETRIES ]; then
            local delay=$((RETRY_DELAY * attempt))
            log_info "Retrying in ${delay}s..."
            sleep $delay
        fi
    done

    log_error "FAILED: ${label}: ${why} (${url})"
    DOWNLOAD_FAILED=$((DOWNLOAD_FAILED + 1))
    return 1
}

# HTTP status of a URL without downloading it (1-byte range GET: some CDNs reject HEAD).
# "000" = no HTTP response at all (DNS/connect/timeout).
_http_probe() {
    local c; c=$(curl -sL -o /dev/null -w '%{http_code}' --connect-timeout 10 --max-time 20 -r 0-0 "$1" 2>/dev/null)
    echo "${c:-000}"     # curl itself prints 000 when there was no response (and exits non-zero)
}

# --- Version gating (shared convention — use these, don't hand-roll) ----------
# A tool's platform dir records its mirrored version in <dir>/.version. Before
# downloading, gate the dir on the version you are about to mirror; after ALL
# of that platform's downloads succeeded, stamp it.
#
#   version_gate  DIR VERSION   # clears stale/mislabeled content so the
#                                # download actually runs (keeps .dist history)
#   version_stamp DIR VERSION   # record success
#
# version_gate treats a dir as CURRENT only when the marker matches AND real
# content exists (a marker over an empty dir self-heals). A missing marker
# with legacy content counts as stale — one re-mirror migrates it. Only files
# under DIR are ever touched.
# True when both strings look like versions AND the first is strictly newer.
# Non-version-shaped strings (rolling build ids etc.) never compare "newer".
_version_newer() {
    # Tags that carry a name before the version (Audacity-3.7.6, server-2.7.11+cli-2.7.5)
    # compare by the version after it, when both carry the SAME name (#455). A tag with no
    # digits at all (master-latest) is never newer or older than anything.
    # (A combined stamp such as influxdb's server-X+cli-Y ranks by the server first: a run
    # whose CLI lookup fell back can keep or step back the CLI once; the next run with both
    # lookups working puts it right.)
    local pa="" pb="" a b
    [[ $1 =~ ^([A-Za-z][A-Za-z_]*-) ]] && pa="${BASH_REMATCH[1]}"   # no subprocess: called often
    [[ $2 =~ ^([A-Za-z][A-Za-z_]*-) ]] && pb="${BASH_REMATCH[1]}"
    [ "$pa" = "$pb" ] || return 1
    a="${1#"$pa"}"; b="${2#"$pb"}"
    case "$a" in v[0-9]*|[0-9]*) : ;; *) return 1 ;; esac
    case "$b" in v[0-9]*|[0-9]*) : ;; *) return 1 ;; esac
    # Compare without a leading v (sort -V ranks "v1.3" above "1.4"), and a release above its
    # own pre-release or packaging suffix (sort -V ranks "1.0.0-rc1" and "2.7.12-1" above
    # "1.0.0" and "2.7.12"): a wrong "newer" would keep a mirror stuck (#443).
    a="${a#v}"; b="${b#v}"
    [ "$a" != "$b" ] || return 1
    case "$a" in "$b"-*) return 1 ;; esac
    case "$b" in "$a"-*) return 0 ;; esac
    [ "$(printf '%s\n%s\n' "$a" "$b" | sort -V | tail -1)" = "$a" ]
}
# Dirs where version_gate kept a newer mirror during this run, one per line (#443).
_VG_KEPT_NEWER=""
# Is PATH inside a dir whose newer mirror version_gate kept? (A path with /../ is never
# treated as inside: it could point anywhere.)
_vg_kept_newer() {
    local d
    [ -n "$_VG_KEPT_NEWER" ] || return 1
    case "$1" in */../*|*/..) return 1 ;; esac
    while IFS= read -r d; do
        [ -n "$d" ] || continue
        case "$1" in "$d"/*) return 0 ;; esac
    done <<< "$_VG_KEPT_NEWER"
    return 1
}

# version_kept_newer DIR: true when version_gate kept a NEWER mirror in DIR this run. A
# script with work after its downloads (checksum checks, an INSTALL.txt naming the version)
# should return early on it: the downloads were refused, and that work would describe or
# judge the older release (#443).
version_kept_newer() { _vg_kept_newer "${1%/}/x"; }

version_gate() {
    local dir="$1" ver="$2"
    while [ "${dir%/}" != "$dir" ]; do dir="${dir%/}"; done
    [ -n "$dir" ] || return 0
    # A new decision for this dir replaces any earlier one.
    _VG_KEPT_NEWER="$(printf '%s\n' "$_VG_KEPT_NEWER" | grep -vxF -- "$dir" || true)"
    [ -n "$ver" ] || return 0
    [ -d "$dir" ] || return 0
    local have="" content=""
    [ -f "${dir}/.version" ] && have=$(cat "${dir}/.version" 2>/dev/null)
    content=$(find "$dir" -type f ! -name '.tmp_*' ! -name '*.part' \
                   ! -name '.version' -not -path '*/.dist/*' -print -quit 2>/dev/null)
    if [ "$have" = "$ver" ] && [ -n "$content" ]; then
        return 0    # already current
    fi
    # Downgrade protection: when the mirrored version is NEWER than the one
    # requested, keep it. This is what a pin fallback looks like when the live
    # version lookup failed (rate limit / offline) — never trade a newer mirror
    # for an older pin on a flaky network.
    if [ -n "$content" ] && _version_newer "$have" "$ver"; then
        log_info "$(basename "$dir"): keeping ${have} (newer than requested ${ver})"
        _VG_KEPT_NEWER="${_VG_KEPT_NEWER:+${_VG_KEPT_NEWER}
}${dir}"
        return 0
    fi
    if [ -n "$content" ] || [ -f "${dir}/.version" ]; then
        [ -n "$have" ] && log_info "$(basename "$dir"): ${have} -> ${ver} (clearing old artifacts)"
        find "$dir" -mindepth 1 -maxdepth 1 ! -name '.dist' -exec rm -rf {} + 2>/dev/null
    fi
    return 0
}
version_stamp() {
    [ -n "$1" ] && [ -n "$2" ] || return 0
    mkdir -p "$1" 2>/dev/null
    # Never downgrade the recorded version (see version_gate): if the dir kept
    # its newer content, a skipped re-download must not relabel it older.
    local have=""
    [ -f "$1/.version" ] && have=$(cat "$1/.version" 2>/dev/null)
    _version_newer "$have" "$2" && return 0
    printf '%s\n' "$2" > "$1/.version"
}

# Download and extract an archive
# Usage: download_and_extract URL DEST_DIR LABEL [STRIP_COMPONENTS]
download_and_extract() {
    local url="$1"
    local dest_dir="$2"
    local label="${3:-$(basename "$url")}"
    local strip="${4:-0}"

    # A dir whose newer mirror version_gate kept: leave it (the download would be refused
    # anyway, and a single-file archive would then look like a failed extract).
    if version_kept_newer "$dest_dir"; then
        log_info "Keeping the newer mirror: ${label} - skipping"
        DOWNLOAD_SKIPPED=$((DOWNLOAD_SKIPPED + 1))
        return 0
    fi

    ensure_dir "$dest_dir"

    # Check if already extracted — count only REAL content: exclude temp/partial
    # files, the .version marker, and the .dist/ archive-history dir. Counting
    # .dist would make a version-gated re-mirror skip its own re-extraction and
    # strand a binary-less dir behind a fresh marker.
    local existing=0
    while IFS= read -r _; do
        existing=$((existing + 1))
        [ $existing -ge 2 ] && break
    done < <(find "$dest_dir" -type f ! -name '.tmp_*' ! -name '*.part' \
                  ! -name '.version' -not -path '*/.dist/*' 2>/dev/null)
    if [ "$existing" -ge 2 ]; then
        log_info "Already extracted: ${label} - skipping"
        DOWNLOAD_SKIPPED=$((DOWNLOAD_SKIPPED + 1))
        return 0
    fi

    local archive_name=$(basename "$url" | sed 's/?.*//')
    local tmp_file="${dest_dir}/.tmp_${archive_name}"

    download_file "$url" "$tmp_file" "$label"

    if [ ! -f "$tmp_file" ] || [ ! -s "$tmp_file" ]; then
        return 1
    fi

    log_info "Extracting: ${label}"

    local extract_status=0
    case "$archive_name" in
        *.tar.gz|*.tgz)
            if [ "$strip" -gt 0 ]; then
                tar -xzf "$tmp_file" -C "$dest_dir" --strip-components="$strip" 2>/dev/null || extract_status=$?
            else
                tar -xzf "$tmp_file" -C "$dest_dir" 2>/dev/null || extract_status=$?
            fi
            ;;
        *.tar.xz|*.txz)
            if [ "$strip" -gt 0 ]; then
                tar -xJf "$tmp_file" -C "$dest_dir" --strip-components="$strip" 2>/dev/null || extract_status=$?
            else
                tar -xJf "$tmp_file" -C "$dest_dir" 2>/dev/null || extract_status=$?
            fi
            ;;
        *.tar.zst|*.tar.zstd)
            if command -v zstd >/dev/null 2>&1; then
                if [ "$strip" -gt 0 ]; then
                    zstd -d "$tmp_file" --stdout | tar -x -C "$dest_dir" --strip-components="$strip" 2>/dev/null || extract_status=$?
                else
                    zstd -d "$tmp_file" --stdout | tar -x -C "$dest_dir" 2>/dev/null || extract_status=$?
                fi
            else
                log_error "zstd not installed, cannot extract ${archive_name}"
                extract_status=1
            fi
            ;;
        *.zip)
            unzip -o -q "$tmp_file" -d "$dest_dir" 2>/dev/null || extract_status=$?
            ;;
        *.AppImage)
            cp "$tmp_file" "${dest_dir}/$(basename "$url" | sed 's/?.*//')"
            chmod +x "${dest_dir}/$(basename "$url" | sed 's/?.*//')"
            ;;
        *)
            # Treat as raw binary
            local bin_name=$(echo "$archive_name" | sed 's/\.[^.]*$//')
            cp "$tmp_file" "${dest_dir}/${bin_name}"
            chmod +x "${dest_dir}/${bin_name}"
            ;;
    esac

    if [ $extract_status -ne 0 ]; then
        log_error "Extraction failed for ${label}"
        rm -f "$tmp_file" 2>/dev/null || true
        return $extract_status
    fi

    log_success "Extracted: ${label}"

    # Archive preservation: keep initial + previous + latest
    local dist_dir="${dest_dir}/.dist"
    ensure_dir "$dist_dir"
    local initial_file="${dist_dir}/initial-${archive_name}"
    local latest_file="${dist_dir}/${archive_name}"
    local prev_file="${dist_dir}/prev-${archive_name}"

    if [ ! -f "$initial_file" ]; then
        # First ever download - save as initial
        cp "$tmp_file" "$initial_file" 2>/dev/null
        log_info "Saved initial archive: ${archive_name}"
    fi

    if [ -f "$latest_file" ] && [ -s "$latest_file" ]; then
        # Rotate latest → previous (overwrite any existing prev)
        mv -f "$latest_file" "$prev_file" 2>/dev/null || true
    fi

    # Save as latest
    mv -f "$tmp_file" "$latest_file" 2>/dev/null || rm -f "$tmp_file" 2>/dev/null

    return 0
}

# Clone a git repo at a specific tag/branch
# Also creates a downloadable tarball for offline distribution
clone_repo() {
    local url="$1"
    local ref="$2"
    local dest="$3"
    local label="${4:-$(basename "$url" .git)}"
    # 5th arg "submodules": also fetch the git submodules (shallow). A project whose build needs
    # them (stable-diffusion.cpp: ggml, CUTLASS) cannot be built offline from a bare clone.
    local subs=()
    [ "${5:-}" = submodules ] && subs=(--recurse-submodules --shallow-submodules)

    if [ -d "$dest/.git" ]; then
        log_info "Already cloned: ${label} - skipping"
        # an older clone made without its submodules: fetch them now (the folder is kept)
        if [ ${#subs[@]} -gt 0 ] && git -C "$dest" submodule status 2>/dev/null | grep -q '^-'; then
            local sout
            if sout=$(GIT_TERMINAL_PROMPT=0 git -C "$dest" submodule update --init --recursive --depth 1 2>&1); then
                log_success "Fetched submodules: ${label}"
                rm -f "${dest}.tar.gz"   # the old tarball lacks them
            else
                log_error "Submodules failed: ${label}: $(printf '%s' "$sout" | grep -iE 'fatal|error' | tail -1)"
                DOWNLOAD_FAILED=$((DOWNLOAD_FAILED + 1))
                return 1
            fi
        fi
        DOWNLOAD_SKIPPED=$((DOWNLOAD_SKIPPED + 1))
        # Ensure tarball exists even if clone was skipped
        create_source_tarball "$dest" "$label" "$ref"
        return 0
    fi

    ensure_dir "$(dirname "$dest")"
    log_info "Cloning ${label} (ref: ${ref})"

    # GIT_TERMINAL_PROMPT=0: a repo that wants credentials must FAIL (and say so), never sit
    # forever at an invisible username prompt - that is a stalled job with no error.
    # stderr is captured so the failure reason (auth required / not found / network) reaches
    # the log, and so the web UI, instead of being thrown away.
    local gout
    if gout=$(GIT_TERMINAL_PROMPT=0 git clone --depth 1 "${subs[@]}" --branch "$ref" "$url" "$dest" 2>&1); then
        log_success "Cloned: ${label}"
        DOWNLOAD_SUCCESS=$((DOWNLOAD_SUCCESS + 1))
        create_source_tarball "$dest" "$label" "$ref"
    else
        # Try without --branch for default branch
        if gout=$(GIT_TERMINAL_PROMPT=0 git clone --depth 1 "${subs[@]}" "$url" "$dest" 2>&1); then
            log_success "Cloned: ${label} (default branch)"
            DOWNLOAD_SUCCESS=$((DOWNLOAD_SUCCESS + 1))
            create_source_tarball "$dest" "$label" "$ref"
        else
            local why; why=$(printf '%s' "$gout" | grep -iE 'fatal|error|denied|not found|could not' | tail -1)
            case "$why" in
                *"terminal prompts disabled"*|*"Authentication failed"*|*"could not read Username"*) why="authentication required for ${url}" ;;
                *"not found"*) why="repository not found (HTTP 404): ${url}" ;;
            esac
            log_error "Clone failed: ${label}: ${why:-git clone failed} "
            DOWNLOAD_FAILED=$((DOWNLOAD_FAILED + 1))
            return 1
        fi
    fi
}

# Create a tarball from a source directory for offline download
create_source_tarball() {
    local src_dir="$1"
    local label="$2"
    local version="${3:-source}"

    local dir_name=$(basename "$src_dir")
    local tarball="${src_dir}.tar.gz"

    # Skip if tarball already exists and is recent (within 24 hours)
    if [ -f "$tarball" ]; then
        local tarball_age=$(($(date +%s) - $(stat -c %Y "$tarball" 2>/dev/null || stat -f %m "$tarball" 2>/dev/null || echo 0)))
        if [ $tarball_age -lt 86400 ]; then
            log_info "Tarball exists: ${dir_name}.tar.gz"
            return 0
        fi
    fi

    log_info "Creating tarball: ${dir_name}.tar.gz"
    local parent_dir=$(dirname "$src_dir")

    # Create tarball excluding .git directory to save space
    if tar -czf "$tarball" -C "$parent_dir" --exclude='.git' "$dir_name" 2>/dev/null; then
        local size=$(du -h "$tarball" 2>/dev/null | cut -f1)
        log_success "Created: ${dir_name}.tar.gz (${size})"
    else
        log_warn "Could not create tarball for ${dir_name}"
    fi
}

# --- Source fallbacks for platforms with no upstream binary --------------------
# Mirror an upstream RELEASE source tarball to ${TOOLS_DIR}/sources/<tool>-<version>-src/.
# Release tarballs usually include git submodules / vendored third-party code, which a bare
# git clone lacks, so an offline box can build from them. URLs are tried in order (the first
# one that answers is downloaded); every URL failing is an honest log_error.
#   mirror_source_tarball TOOL VERSION URL [URL...]   -> echoes the file's archive path
mirror_source_tarball() {
    local tool="$1" ver="$2"; shift 2
    local dest="${TOOLS_DIR}/sources/${tool}-${ver}-src" u name code
    local urls=() last
    for u in "$@"; do [ -n "$u" ] && urls+=("$u"); done
    [ ${#urls[@]} -gt 0 ] || { log_error "${tool}: no source URL for ${ver}" >&2; return 1; }
    last="${urls[${#urls[@]}-1]}"
    for u in "${urls[@]}"; do
        name="$(basename "${u%%\?*}")"
        if [ -s "${dest}/${name}" ]; then echo "tools/sources/${tool}-${ver}-src/${name}"; return 0; fi
        if [ "$u" != "$last" ]; then
            # Earlier mirrors: a quiet attempt, so a mirror that is down or slow (but recovered
            # by the next one) is not counted as a failure. A definite 4xx skips it at once.
            code=$(_http_probe "$u")
            case "$code" in 4??) log_info "${tool} source: ${u} answered ${code}; trying the next mirror" >&2; continue ;; esac
            ensure_dir "$dest"
            if curl -fsSL --retry 2 --connect-timeout 30 --max-time 7200 -o "${dest}/${name}.part" "$u" 2>/dev/null \
                && [ -s "${dest}/${name}.part" ] && mv -f "${dest}/${name}.part" "${dest}/${name}"; then
                log_success "Downloaded: ${tool} ${ver} source" >&2
                _prune_old_sources "$tool" "$ver"
                echo "tools/sources/${tool}-${ver}-src/${name}"; return 0
            fi
            rm -f "${dest}/${name}.part" 2>/dev/null
            log_info "${tool} source: ${u} failed; trying the next mirror" >&2
            continue
        fi
        # The last mirror: download_file (retries, resume, size check) logs an honest error.
        if download_file "$u" "${dest}/${name}" "${tool} ${ver} source" >&2; then
            _prune_old_sources "$tool" "$ver"
            echo "tools/sources/${tool}-${ver}-src/${name}"; return 0
        fi
        return 1
    done
    log_error "${tool}: no mirror answered for the ${ver} source tarball ($*)" >&2
    return 1
}

# After a new version's source is mirrored, drop older <tool>-<version>-src dirs (the newest
# one is kept). Only dirs named exactly <tool>-<digit…>-src match, so "kicad" never touches
# "kicad-libs-…".
_prune_old_sources() {
    local tool="$1" ver="$2" d have
    for d in "${TOOLS_DIR}/sources/${tool}-"[0-9]*-src; do
        [ -d "$d" ] || continue
        have="${d##*/${tool}-}"; have="${have%-src}"
        # Only OLDER versions go (version_gate's downgrade rule): if this run fell back to an
        # older pin, a newer source mirrored earlier is kept.
        _version_newer "$ver" "$have" || continue
        rm -rf -- "$d" && log_info "Removed superseded source: $(basename "$d")" >&2
    done
}

# The standard hint for a platform with no upstream binary: install from the offline .deb
# set, or build from source with everything the build needs mirrored too. Sections are
# numbered as they are included.
#   build_from_source_hint TOOL TITLE PLATFORM APT_PKG UBUNTU_SRC SRC_PATH BUNDLE BUILD_STEPS [SRC_KIND]
#     APT_PKG     package(s) in the desktop-apps .deb set ('' = none)
#     UBUNTU_SRC  source package in the desktop-src set ('' = none)
#     SRC_PATH    archive path of the upstream source tarball ('' = not mirrored)
#     BUNDLE      owner/repo of the full-history git bundle (data/source-repos.tsv; '' = none)
#     BUILD_STEPS upstream build commands (shown verbatim)
#     SRC_KIND    release (default: a maintainer-made release tarball, usually with its
#                 submodules / vendored code) | archive (a forge's auto-generated tag archive:
#                 NO submodules)
build_from_source_hint() {
    local tool="$1" title="$2" plat="$3" apt="$4" usrc="$5" src="$6" bundle="$7" steps="$8" kind="${9:-release}"
    local arch; case "$plat" in linux-arm64) arch=arm64 ;; *) arch=amd64 ;; esac
    local n=0 sets="--set desktop-apps"
    [ -n "$usrc" ] && sets="--set desktop-apps --set desktop-src"
    local text="${title} - ${plat}
$(printf '%*s' "$(( ${#title} + ${#plat} + 3 ))" '' | tr ' ' '=')

Upstream publishes no ${plat} build, so this mirror keeps the offline ways to get it:
"
    if [ -n "$apt" ] || [ -n "$usrc" ]; then
        n=$((n + 1)); text+="
${n}. Install from the offline .deb sets (data/apt-sets.tsv; see docs/LIBRARIAN.md):
     python3 scripts/lib/apt_offline.py build --suite noble --arch ${arch} ${sets} --dest <dir>
   then on the target box (no internet needed):
     echo 'deb [trusted=yes] file:<dir> ./' | sudo tee /etc/apt/sources.list.d/val-ark.list
     sudo apt-get update${apt:+ && sudo apt-get install ${apt}}
"
    fi
    if [ -n "$usrc" ]; then
        n=$((n + 1)); text+="
${n}. Rebuild Ubuntu's package with no internet: the 'desktop-src' set put the source package in
   <dir>/source/${usrc}/ and EVERY build dependency in the flat repo. The repo has no deb-src
   index, so install the build deps from the .dsc file (not by package name):
     cd <dir>/source/${usrc} && D=\$(ls -v ${usrc}_*.dsc | tail -1)     # the newest .dsc
     sudo apt-get build-dep ./\$D
     rm -rf build-${usrc} && dpkg-source -x \$D build-${usrc} && cd build-${usrc}
     dpkg-buildpackage -us -uc -b
     sudo apt-get install ../*.deb
   This is Ubuntu noble's version of ${title}, which can be older than upstream's.
"
    fi
    if [ -n "$src" ]; then
        n=$((n + 1))
        local what="release tarball (a maintainer-made release usually bundles its submodules / vendored code)"
        [ "$kind" = archive ] && what="tag archive (auto-generated by the forge: it does NOT include git submodules)"
        text+="
${n}. Upstream source, ${what}:
     ${src}
"
        [ -n "$usrc" ] && text+="   Build dependencies: the 'desktop-src' set (the build-dep step above) covers
   Ubuntu's version; a newer upstream release may need newer or extra libraries.
"
        text+="   Build:
${steps}
"
    fi
    if [ -n "$bundle" ]; then
        n=$((n + 1)); text+="
${n}. Full-history git: the ${bundle} bundle from scripts/lib/git_bundle_mirror.py
   (<bundle-dest>/${bundle}.bundle):  git clone ${bundle##*/}.bundle
   A bundle has no submodules either: prefer a release tarball to build.
"
    fi
    text+="
Online fallback: flatpak install flathub <app>, or the upstream download page."
    write_install_hint "${TOOLS_DIR}/${plat}/${tool}" "${tool} (${plat})" "$text"
}

# cuda_build_hint DIR NAME ARCH CUDA_FLAG BINARIES [EXTRA_FLAGS]: the INSTALL.txt beside a source
# clone that must be compiled on the box (no upstream CUDA build for arm64), naming the CMake +
# Ninja the Ark mirrors in its developer stack (#353), so a box with no internet and no cmake can
# still build. ARCH is aarch64 or x86_64 (the CMake / Ninja file names); CUDA_FLAG the project's
# own switch; EXTRA_FLAGS what an offline build of it always needs. Written only once DIR holds a
# clone: a hint alone in an empty folder would block the next clone and read as "Install guide".
cuda_build_hint() {
    local dir="$1" name="$2" arch="$3" flag="$4" bins="$5" extra="${6:+ $6}" ninja_zip="ninja-linux.zip"
    [ -d "$dir/.git" ] || { log_warn "${name}: no source clone in ${dir}, so no build guide written"; return 0; }
    [ "$arch" = aarch64 ] && ninja_zip="ninja-linux-aarch64.zip"
    write_install_hint "$dir" "$name" "${name} (Linux ${arch}): build it from the source in this folder.
There is no upstream ${arch} CUDA build, so it is compiled on the box. Nothing below needs the internet.

1. CMake and Ninja. Skip this if 'cmake --version' and 'ninja --version' already work.
   Otherwise take them from the Ark: Library > Developer stack > CMake and Ninja, or on its disk
   (the version folders are release tags such as v4.5.1):
     <data root>/val-ark/dev-stack/toolchains/Kitware/CMake/<tag>/cmake-<version>-linux-${arch}.tar.gz
     <data root>/val-ark/dev-stack/toolchains/ninja-build/ninja/<tag>/${ninja_zip}
   Copy those two files into your home folder, then unpack them and put them on the PATH:
     cd ~ && mkdir -p ~/opt/bin
     tar -xzf cmake-*-linux-${arch}.tar.gz -C ~/opt
     unzip -o ${ninja_zip} -d ~/opt/bin
     export PATH=\"\$(ls -d ~/opt/cmake-*/bin | sort -V | tail -1):\$HOME/opt/bin:\$PATH\"
   (On Ubuntu the Ark's offline 'dev-toolchain' APT set has cmake and ninja-build too.)

2. Configure and build, from this folder:
     cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release ${flag} -DCMAKE_CUDA_ARCHITECTURES=<arch>${extra}
     cmake --build build -j\$(nproc)
   <arch>: 87 for Jetson Orin, 110 for Jetson Thor, 121 for GB10, native for the GPU in this box.
   CUDA needs nvcc on the PATH (JetPack / the CUDA toolkit: /usr/local/cuda/bin). For a
   CPU-only build leave out ${flag} and -DCMAKE_CUDA_ARCHITECTURES.

3. The programs land in build/bin/: ${bins}"
    # the clone's tarball was packed before this guide existed: pack it again so it carries it
    if [ -f "${dir}.tar.gz" ] && [ "${dir}/INSTALL.txt" -nt "${dir}.tar.gz" ]; then
        rm -f "${dir}.tar.gz"; create_source_tarball "$dir" "$name" source
    fi
}

# Create an install instructions file for package-managed tools
write_install_hint() {
    local dest_dir="$1"
    local tool_name="$2"
    local instructions="$3"

    ensure_dir "$dest_dir"
    # Always (re)write when the text changed — hints are generated content, and
    # skipping existing files left updated instructions (new PPA names, fixed
    # URLs) stranded on every deployed mirror forever.
    if [ ! -f "${dest_dir}/INSTALL.txt" ] || [ "$(cat "${dest_dir}/INSTALL.txt" 2>/dev/null)" != "$instructions" ]; then
        echo "$instructions" > "${dest_dir}/INSTALL.txt"
        log_info "Created install instructions for ${tool_name}"
    fi
}
