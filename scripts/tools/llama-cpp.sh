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

    # macOS arm64: prebuilt binary
    download_and_extract "${BASE_URL}/llama-${TAG}-bin-macos-arm64.tar.gz" \
        "$TOOLS_DIR/macos-arm64/llama-cpp" "llama.cpp macOS arm64"

    # Windows x64: prebuilt CPU binary
    download_and_extract "${BASE_URL}/llama-${TAG}-bin-win-cpu-x64.zip" \
        "$TOOLS_DIR/windows-x64/llama-cpp" "llama.cpp Windows x64"

    # Linux x86_64: prebuilt binary
    download_and_extract "${BASE_URL}/llama-${TAG}-bin-ubuntu-x64.tar.gz" \
        "$TOOLS_DIR/linux-x86_64/llama-cpp" "llama.cpp Linux x86_64"

    # Linux arm64: clone source (build from source on Jetson)
    clone_repo "https://github.com/ggml-org/llama.cpp.git" "$TAG" \
        "$TOOLS_DIR/linux-arm64/llama-cpp" "llama.cpp source (linux-arm64)"
    cuda_build_hint "$TOOLS_DIR/linux-arm64/llama-cpp" "llama.cpp" aarch64 "-DGGML_CUDA=ON" \
        "llama-cli, llama-server, llama-mtmd-cli"

    # Clone source to sources dir for web-ui detection
    clone_repo "https://github.com/ggml-org/llama.cpp.git" "$TAG" \
        "$PROJECT_ROOT/sources/llama.cpp" "llama.cpp source"

    log_success "llama.cpp download complete"
}

# Run if called directly
[ "${BASH_SOURCE[0]}" = "$0" ] && download_llama_cpp
