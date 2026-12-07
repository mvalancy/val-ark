#!/bin/bash
###############################################################################
# Val Ark - the curated container images for the LAN registry (#381, #348)
#
#   scripts/container-images.sh pull [--only <image>] [--max-gb N]
#   scripts/container-images.sh status
#   scripts/container-images.sh seed            (= scripts/services/registry.sh seed)
#
# pull   fetches every image in data/container-images.tsv (highest priority first) for
#        linux/amd64 and linux/arm64 with scripts/lib/oci_pull.py: no Docker needed, every
#        blob checked against its sha256, the manifest digest kept beside each archive, an
#        image already current not fetched again. Into <installers>/containers/<ref>/:
#        linux-amd64.tar, linux-arm64.tar (each `docker load`-able on its own too) and `ref`.
#        It stops before an image that would leave less than VALARK_CONTAINER_RESERVE_GB
#        (default 20) free, and after --max-gb of new downloads.
# status lists each image: pulled (and its digests) or not.
# seed   pushes everything pulled into the Ark's registry (see registry.sh).
# Knobs: VALARK_CONTAINER_LIST (another list), VALARK_CONTAINER_DIR (where archives go),
# VALARK_CONTAINER_UPSTREAM (a registry base URL to pull from instead, e.g. a test stub).
###############################################################################
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"
[ -f "${PROJECT_ROOT}/scripts/lib/valark-env.sh" ] && . "${PROJECT_ROOT}/scripts/lib/valark-env.sh"
INSTALLERS_DIR="${INSTALLERS_DIR:-${PROJECT_ROOT}/installers}"
LIST="${VALARK_CONTAINER_LIST:-${PROJECT_ROOT}/data/container-images.tsv}"
OUT="${VALARK_CONTAINER_DIR:-${INSTALLERS_DIR}/containers}"
RESERVE_GB="${VALARK_CONTAINER_RESERVE_GB:-20}"
PLATFORMS="linux/amd64 linux/arm64"

_log() { echo "[containers] $*"; }
_err() { echo "[containers] ERROR: $*" >&2; }

# Rows as "priority image ref gb", highest priority first; comments and odd rows skipped.
_rows() {
    awk -F'|' '!/^#/ && NF >= 4 && $1 ~ /^[0-9]+$/ {print $1, $2, $3, $4}' "$LIST" | sort -s -k1,1nr
}
_safe_ref() { printf '%s' "$1" | grep -qE '^[a-z0-9][a-z0-9._/-]*:[A-Za-z0-9_][A-Za-z0-9_.-]*$' && ! printf '%s' "$1" | grep -q '\.\.'; }
_free_gb() { df -Pk "$1" 2>/dev/null | awk 'NR==2 {printf "%d", $4/1048576}'; }

cmd_pull() {
    local only="" max_mb=0
    while [ $# -gt 0 ]; do
        case "$1" in
            --only) [ -n "${2:-}" ] || { _err "--only needs an image name"; return 2; }; only="$2"; shift 2 ;;
            --max-gb)
                printf '%s' "${2:-}" | grep -qE '^[0-9]+(\.[0-9]+)?$' || { _err "--max-gb needs a number of GB"; return 2; }
                max_mb=$(awk -v g="$2" 'BEGIN {printf "%d", g * 1024}'); shift 2 ;;
            *) _err "unknown option $1"; return 2 ;;
        esac
    done
    command -v python3 >/dev/null 2>&1 || { _err "python3 is needed"; return 1; }
    mkdir -p "$OUT" || return 1
    local pri image ref gb dir plat arch got=0 bad=0 done_n=0 new_bytes=0 before after
    while read -r pri image ref gb; do
        [ -z "$only" ] || [ "$only" = "$image" ] || continue
        _safe_ref "$ref" || { _err "bad ref '${ref}' for ${image}"; bad=$((bad + 1)); continue; }
        dir="${OUT}/${ref/:/\/}"
        if [ "$max_mb" != 0 ] && [ $((new_bytes / 1048576)) -ge "$max_mb" ]; then _log "stopping: --max-gb reached"; break; fi
        if [ "$(_free_gb "$OUT")" -lt $(( RESERVE_GB + ${gb%%.*} + 1 )) ]; then
            _log "stopping before ${image} (~${gb} GB): it would leave less than ${RESERVE_GB} GB free"; break
        fi
        mkdir -p "$dir" || { bad=$((bad + 1)); continue; }
        # No ref while the archives change: an interrupted re-pull of a moving tag must not
        # leave a new amd64 and an old arm64 for seed to tag together as one image.
        rm -f "${dir}/ref"
        local ok=1
        for plat in $PLATFORMS; do
            arch="${plat#linux/}"
            before=$(stat -c %s "${dir}/linux-${arch}.tar" 2>/dev/null || stat -f %z "${dir}/linux-${arch}.tar" 2>/dev/null || echo 0)
            if python3 -I "${PROJECT_ROOT}/scripts/lib/oci_pull.py" "$image" --platform "$plat" ${VALARK_CONTAINER_UPSTREAM:+--registry "$VALARK_CONTAINER_UPSTREAM"} \
                    --out "${dir}/linux-${arch}.tar" > "${dir}/.pull-${arch}.log" 2>&1; then
                after=$(stat -c %s "${dir}/linux-${arch}.tar" 2>/dev/null || stat -f %z "${dir}/linux-${arch}.tar" 2>/dev/null || echo 0)
                grep -q '"status": "current"' "${dir}/.pull-${arch}.log" || new_bytes=$((new_bytes + after))
            else
                ok=0; _err "${image} ${plat}: $(tail -1 "${dir}/.pull-${arch}.log")"
            fi
        done
        if [ "$ok" = 1 ]; then
            echo "$ref" > "${dir}/ref"; got=$((got + 1)); _log "${image}: ready as ${ref}"
        else
            bad=$((bad + 1))   # no ref: seed skips an image with a platform missing
        fi
        done_n=$((done_n + 1))
    done < <(_rows)
    _log "pulled ${got} image(s), ${bad} failed"
    [ "$bad" -eq 0 ]
}

cmd_status() {
    local pri image ref gb dir
    while read -r pri image ref gb; do
        dir="${OUT}/${ref/:/\/}"
        if [ -f "${dir}/ref" ]; then
            printf '%-40s ready  %s\n' "$ref" "$(for f in "$dir"/linux-*.tar.digest; do [ -f "$f" ] && printf '%s=%s ' "$(basename "$f" .tar.digest)" "$(cut -c1-19 "$f")"; done)"
        else
            printf '%-40s not pulled (~%s GB)\n' "$ref" "$gb"
        fi
    done < <(_rows)
}

case "${1:-status}" in
    pull)   shift; cmd_pull "$@" ;;
    status) cmd_status ;;
    seed)   exec bash "${PROJECT_ROOT}/scripts/services/registry.sh" seed "$OUT" ;;
    *) echo "Usage: $0 {pull [--only <image>] [--max-gb N]|status|seed}" >&2; exit 2 ;;
esac
