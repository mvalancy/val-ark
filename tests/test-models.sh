#!/bin/bash
###############################################################################
# Test: Model download script is valid and parseable
###############################################################################

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_ROOT="$(dirname "${SCRIPT_DIR}")"

PASS=0
FAIL=0

check() {
    local desc="$1"
    shift
    if "$@" >/dev/null 2>&1; then
        PASS=$((PASS + 1))
    else
        echo "FAIL: $desc" >&2
        FAIL=$((FAIL + 1))
    fi
}

# Script exists and is executable
check "download-models.sh exists" test -f "${PROJECT_ROOT}/scripts/download-models.sh"
check "download-models.sh executable" test -x "${PROJECT_ROOT}/scripts/download-models.sh"

# Script parses without errors
check "download-models.sh syntax" bash -n "${PROJECT_ROOT}/scripts/download-models.sh"

# start.sh exists and is executable
check "start.sh exists" test -f "${PROJECT_ROOT}/start.sh"
check "start.sh executable" test -x "${PROJECT_ROOT}/start.sh"
check "start.sh syntax" bash -n "${PROJECT_ROOT}/start.sh"

# start.sh find_model never picks a vision projector or a later split part
# (llama-server cannot load either on its own); split models load from part 1.
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
mkdir -p "$T/llm/qwen4"
for f in mmproj-F16.gguf Qwen4-00001-of-00002.gguf Qwen4-00002-of-00002.gguf; do : > "$T/llm/qwen4/$f"; done
FM=$(sed -n '/^model_files()/,/^}/p;/^find_model()/,/^}/p' "${PROJECT_ROOT}/start.sh")
pick() { MODELS_DIR="$T" bash -c "$FM"$'\n''find_model "$1" llm' _ "$1"; }
check "find_model hint picks split part 1" test "$(pick qwen4)" = "$T/llm/qwen4/Qwen4-00001-of-00002.gguf"
check "find_model fallback picks split part 1" test "$(pick '')" = "$T/llm/qwen4/Qwen4-00001-of-00002.gguf"
check "find_model never returns a projector" test "$(pick mmproj)" != "$T/llm/qwen4/mmproj-F16.gguf"

# verify.sh's inference check skips projectors and later split parts too
check "verify.sh skips mmproj in inference pick" grep -q "! -iname '\*mmproj\*' ! -name '\*-0000\[2-9\]-of-\*' -size +10M" "${PROJECT_ROOT}/scripts/verify.sh"

[ $FAIL -eq 0 ] && exit 0 || exit 1
