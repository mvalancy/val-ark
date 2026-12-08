#!/bin/bash
###############################################################################
# Val Ark - Download llama.cpp
###############################################################################
source "$(dirname "${BASH_SOURCE[0]}")/_common.sh"

TOOL_NAME="llama-cpp"
# The fallback when the lookup fails: b12977 = llama.cpp v1.1.1, which runs Qwen4-35B-A3B
# (the qwen4exp architecture, from 2026-08-27; #433). Moderation's flags were checked against
# it: llama-completion still takes -st -cnv; llama-cli dropped -cnv (moderation.sh adapts).
PINNED_VERSION="b12977"

# The build tag (bNNNN) to mirror. llama.cpp's stable releases are named vX.Y.Z and hold only
# nightly-tag.txt, naming the build they ship; the bNNNN builds themselves are marked
# prereleases, so "latest" is the stable one. Read the build from it; fall back to the pin.
llama_build_tag() {
    local tag build
    tag=$(github_latest_tag "ggml-org/llama.cpp" "$PINNED_VERSION")
    case "$tag" in b[0-9]*) printf '%s' "$tag" | grep -qE '^b[0-9]+$' && { echo "$tag"; return; } ;; esac
    build=$(curl -fsSL --retry 2 --connect-timeout 10 --max-time 30 \
        "${LLAMA_DL_BASE:-https://github.com/ggml-org/llama.cpp/releases/download}/${tag}/nightly-tag.txt" 2>/dev/null | head -1 | tr -d '[:space:]')
    if printf '%s' "$build" | grep -qE '^b[0-9]+$'; then
        log_info "llama.cpp ${tag} ships build ${build}" >&2; echo "$build"; return
    fi
    log_warn "llama.cpp: could not read the build behind ${tag}, using ${PINNED_VERSION}" >&2
    echo "$PINNED_VERSION"
}

download_llama_cpp() {
    log "Downloading ${TOOL_NAME}..."
    local TAG; TAG=$(llama_build_tag)
    local BASE_URL="${LLAMA_DL_BASE:-https://github.com/ggml-org/llama.cpp/releases/download}/${TAG}"

    # Prebuilt archives: version-gated on the build tag, so the weekly refresh moves an
    # existing mirror to a new build (before #465 a folder with files was never replaced,
    # and a b7824 mirror stayed on b7824, unable to run Qwen4).
    llama_prebuilt() {   # PLATFORM ARCHIVE LABEL
        local dest="$TOOLS_DIR/$1/llama-cpp"
        version_gate "$dest" "$TAG"
        download_and_extract "${BASE_URL}/$2" "$dest" "$3" && version_stamp "$dest" "$TAG"
    }
    llama_prebuilt macos-arm64 "llama-${TAG}-bin-macos-arm64.tar.gz" "llama.cpp macOS arm64"
    llama_prebuilt windows-x64 "llama-${TAG}-bin-win-cpu-x64.zip" "llama.cpp Windows x64"
    llama_prebuilt linux-x86_64 "llama-${TAG}-bin-ubuntu-x64.tar.gz" "llama.cpp Linux x86_64"

    # Source clones (arm64 builds from source with CUDA on Jetson/GB10). A clone on an older
    # tag is moved to the new one IN PLACE (fetch + checkout): never cleared, because a CUDA
    # build the owner compiled lives in it (build/, untracked, kept). Rebuild after a move.
    llama_clone() {   # DEST LABEL
        local dest="$1" have
        have="$({ cat "${dest}/.version"; } 2>/dev/null)"
        if [ -d "${dest}/.git" ] && [ "$have" != "$TAG" ] && ! _version_newer "$have" "$TAG"; then
            if git -C "$dest" fetch -q --depth 1 origin "refs/tags/${TAG}:refs/tags/${TAG}" 2>/dev/null \
                && git -C "$dest" checkout -q "$TAG" 2>/dev/null; then
                log_info "$2: moved to ${TAG} (rebuild to use it)"
                echo "$TAG" > "${dest}/.version"
            else
                log_error "$2: could not move the clone to ${TAG}"
            fi
            return 0
        fi
        clone_repo "${LLAMA_GIT_URL:-https://github.com/ggml-org/llama.cpp.git}" "$TAG" "$dest" "$2" \
            && { [ -n "$have" ] || echo "$TAG" > "${dest}/.version"; }
    }
    llama_clone "$TOOLS_DIR/linux-arm64/llama-cpp" "llama.cpp source (linux-arm64)"
    cuda_build_hint "$TOOLS_DIR/linux-arm64/llama-cpp" "llama.cpp" aarch64 "-DGGML_CUDA=ON" \
        "llama-completion, llama-cli, llama-server, llama-mtmd-cli"
    # Clone source to sources dir for web-ui detection
    llama_clone "$PROJECT_ROOT/sources/llama.cpp" "llama.cpp source"

    log_success "llama.cpp download complete"
}

# Run if called directly
[ "${BASH_SOURCE[0]}" = "$0" ] && download_llama_cpp
