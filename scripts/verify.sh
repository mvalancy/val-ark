#!/bin/bash
###############################################################################
# Val Ark - functional verification ("does it actually work?")
#
# A big part of the 24/7 loop is CONFIRMING things work, not just downloading.
# This checks, best-effort and non-destructively:
#   local   - native tool binaries run; kiwix serves a ZIM; a tiny LLM infers;
#             the web API answers; downloaded files pass integrity.
#   fleet   - each configured remote host (VALARK_FLEET in .env) is reachable,
#             sees the shared content, and can run a basic command.
#
# Usage: verify.sh [local|fleet|all]
# Writes a report to STATE_DIR/verify.json and prints a summary.
###############################################################################
set -o pipefail
_LIB="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib"
. "${_LIB}/valark-env.sh"

PASS=0; FAIL=0; SKIP=0
RESULT_LINES=()   # "STATUS|label" per check → serialized into verify.json for the Health page
RED=''; GREEN=''; YELLOW=''; NC=''
if [ -t 1 ] && [ "${FORCE_COLOR:-}" != "0" ]; then RED=$'\033[0;31m'; GREEN=$'\033[0;32m'; YELLOW=$'\033[1;33m'; NC=$'\033[0m'; fi
chk()  { PASS=$((PASS+1)); echo -e "  ${GREEN}PASS${NC} $*"; RESULT_LINES+=("PASS|$*"); }
bad()  { FAIL=$((FAIL+1)); echo -e "  ${RED}FAIL${NC} $*"; RESULT_LINES+=("FAIL|$*"); }
skip() { SKIP=$((SKIP+1)); echo -e "  ${YELLOW}SKIP${NC} $*"; RESULT_LINES+=("SKIP|$*"); }

# JSON-escape a label (guard \, ", and whitespace/control).
# Any other control character (a program's ANSI colour, a stray \x01) is dropped: raw, it
# would make the whole report unparseable.
_json_str() { local s="$1"; s=${s//\\/\\\\}; s=${s//\"/\\\"}; s=${s//$'\t'/ }; s=${s//$'\n'/ }; s=${s//[[:cntrl:]]/}; printf '"%s"' "$s"; }
# Attribute a check to a Health-page component so faults point at the right thing.
_verify_comp() {
    case "$1" in
        *kiwix*|*ZIM*|*zim*)                 echo library ;;
        *"tool runs"*|*"tool present"*|*"native tool"*) echo apps ;;
        *llama*|*inference*|*gguf*)          echo models ;;
        *"web server"*|*"SAFE MODE"*)        echo server ;;
        *integrity*)                         echo integrity ;;
        *fleet*)                             echo mesh ;;
        *) echo other ;;
    esac
}

native_tools_dir() {
    local a; a=$(uname -m)
    case "$(uname -s)/$a" in
        Darwin/*) echo "$TOOLS_DIR/macos-arm64" ;;
        Linux/aarch64) echo "$TOOLS_DIR/linux-arm64" ;;
        Linux/*) echo "$TOOLS_DIR/linux-x86_64" ;;
        *) echo "$TOOLS_DIR/linux-x86_64" ;;
    esac
}

verify_cad_agent() {
    local td="$1" dir="$1/cad-agent" py="" v wheel
    wheel=$(ls "$dir"/wheelhouse/cad_agent-*.whl 2>/dev/null | head -1)
    [ -n "$wheel" ] || return 0              # not mirrored here: nothing to check
    # The wheels target the mirrored python-standalone's CPython (cp312).
    for v in "$td/python-standalone/bin/python3" "$(command -v python3 2>/dev/null)"; do
        [ -n "$v" ] && [ -x "$v" ] || continue
        if "$v" -c 'import sys; sys.exit(0 if sys.version_info[:2] == (3, 12) else 1)' 2>/dev/null; then py="$v"; break; fi
    done
    [ -n "$py" ] || { skip "cad-agent: no CPython 3.12 (python-standalone) to test the wheelhouse with"; return 0; }
    local t; t=$(mktemp -d "${TMPDIR:-/tmp}/valark-verify-cad.XXXXXX") || return 0
    if PYTHONDONTWRITEBYTECODE=1 timeout 300 "$py" -m venv "$t/venv" >/dev/null 2>&1 && \
       timeout 300 "$t/venv/bin/python" -m pip install -q --no-index --disable-pip-version-check \
           --find-links "$dir/wheelhouse" "$wheel" >/dev/null 2>&1 && \
       timeout 60 "$t/venv/bin/cad-agent" --help >/dev/null 2>&1; then
        chk "tool runs: cad-agent (offline wheelhouse install, $(basename "$wheel" | cut -d- -f2))"
    else
        bad "tool present but won't run: cad-agent (offline install from $dir/wheelhouse failed)"
    fi
    rm -rf "${t:?}"
    local img
    for img in "$dir"/openfoam/*.tar; do
        [ -f "$img" ] || continue
        if tar --occurrence=1 -tf "$img" manifest.json >/dev/null 2>&1; then chk "tool present: cad-agent OpenFOAM image $(basename "$img")"
        else bad "tool present but won't run: cad-agent OpenFOAM image is not a docker archive ($(basename "$img"))"; fi
    done
}

verify_cad_agent_references() {
    # The private reference archive (scripts/tools/cad-agent-references.sh): every copy's
    # blob is present at its manifest size with its by-id link, a sample re-hashes to its
    # sha256, and a sample of git bundles passes `git bundle verify`.
    local dir="${1:-${VALARK_REFS_DIR:-${PRIVATE_DIR:-$VALARK_HOME/private}/cad-agent-references}}" out
    [ -s "$dir/manifest.jsonl" ] || return 0     # not mirrored here: nothing to check
    out=$(python3 "${_LIB}/references_mirror.py" verify --store "$dir" \
        --sample "${VALARK_REFS_VERIFY_SAMPLE:-5}" --bundles "${VALARK_REFS_VERIFY_BUNDLES:-2}" 2>&1)
    local rc=$? summary
    summary=$(printf '%s' "$out" | python3 -c 'import json,sys
try: d=json.loads(sys.stdin.read().strip().splitlines()[-1])
except Exception: print("unreadable verify output"); sys.exit()
print("%d copies, %d re-hashed, %d bundle(s) verified" % (d["copies"], d["hashed"], d["bundles_verified"]) if d["ok"]
      else "; ".join(d["failures"][:3]) + (" (+%d more)" % (len(d["failures"]) - 3) if len(d["failures"]) > 3 else ""))' 2>/dev/null)
    if [ "$rc" = 0 ]; then chk "cad-agent references integrity: ${summary}"
    else bad "cad-agent references integrity: ${summary:-verify exited $rc}"; fi
}

verify_gitea() {
    # The mirrored Gitea binary for THIS host runs offline (#346): `gitea --version`
    # must answer with its version line. Not mirrored here: nothing to check.
    local bin="$1/gitea/gitea" out
    [ -f "$bin" ] || return 0
    [ -x "$bin" ] || chmod +x "$bin" 2>/dev/null
    out=$(timeout 30 "$bin" --version 2>&1 </dev/null)
    if [ $? -eq 0 ] && printf '%s' "$out" | grep -qi '^gitea version [0-9]'; then
        chk "tool runs: gitea ($(printf '%s' "$out" | head -1 | awk '{print $3}'))"
    else
        bad "tool present but won't run: gitea ($bin: $(printf '%s' "$out" | head -1 | cut -c1-120))"
    fi
}

verify_git() {
    # The git mirror (#352) is intact. Every mirrored file keeps the upstream sha256 it was
    # checked against as <file>.sha256 (scripts/tools/git.sh); re-check it, which also
    # catches a truncated or damaged file. Then a sanity look at what this host can read:
    # MinGit's zip lists cmd/git.exe, PortableGit starts as a Windows program (MZ), the
    # source tarball holds its Makefile. Listings go to a file first: verify.sh runs with
    # pipefail, and a `tar -t | grep -q` would fail on the SIGPIPE of a good archive.
    # Nothing mirrored: nothing to check.
    local root="$1" w="$1/windows-x64/git" f want got lst
    lst="$(mktemp "${TMPDIR:-/tmp}/verify-git.XXXXXX")" || return 0
    for f in "$w"/MinGit-*-64-bit.zip "$w"/PortableGit-*-64-bit.7z.exe "$root"/sources/git-[0-9]*-src/git-[0-9]*.tar.xz; do
        [ -f "$f" ] || continue
        want="$(awk 'NR==1{print $1}' "$f.sha256" 2>/dev/null)"
        if command -v sha256sum >/dev/null 2>&1; then got="$(sha256sum "$f" | awk '{print $1}')"
        else got="$(shasum -a 256 "$f" 2>/dev/null | awk '{print $1}')"; fi
        if [ -z "$want" ]; then bad "git mirror: ${f##*/} has no .sha256 beside it (re-run scripts/tools/git.sh)"; continue; fi
        if [ "$got" != "$want" ]; then bad "git mirror: ${f##*/} does not match its sha256 (damaged or truncated)"; continue; fi
        case "$f" in
            *.zip)
                : > "$lst"
                if command -v unzip >/dev/null 2>&1; then unzip -l "$f" > "$lst" 2>/dev/null
                elif command -v python3 >/dev/null 2>&1; then python3 -I -c 'import sys, zipfile; print("\n".join(zipfile.ZipFile(sys.argv[1]).namelist()))' "$f" > "$lst" 2>/dev/null
                else chk "git mirror: ${f##*/} matches its sha256 (no unzip to list it)"; continue; fi
                if grep -q 'cmd/git\.exe' "$lst"; then chk "git mirror: ${f##*/} matches its sha256 and holds cmd/git.exe"
                else bad "git mirror: ${f##*/} holds no cmd/git.exe"; fi ;;
            *.exe)
                if [ "$(head -c 2 "$f" 2>/dev/null)" = MZ ]; then chk "git mirror: ${f##*/} matches its sha256 (a Windows program)"
                else bad "git mirror: ${f##*/} is not a Windows program"; fi ;;
            *.tar.xz)
                if ! command -v xz >/dev/null 2>&1; then chk "git mirror: ${f##*/} (source) matches its sha256 (no xz to list it)"; continue; fi
                xz -dc "$f" 2>/dev/null | tar -tf - > "$lst" 2>/dev/null
                if grep -q '^git-[0-9.]*/Makefile$' "$lst"; then chk "git mirror: ${f##*/} (source) matches its sha256 and is intact"
                else bad "git mirror: ${f##*/} (source) does not unpack"; fi ;;
        esac
    done
    rm -f "$lst"
}

# Does BIN still have the -cnv/-no-cnv switch? Its --help is captured first and matched in
# bash: piping it into grep -q dies of SIGPIPE under pipefail when grep stops early on a
# busy CPU (a false "no"); and --help is time-limited (from b12977 it loads the backends).
_llama_has_cnv() {
    local h
    if command -v timeout >/dev/null 2>&1; then h="$(timeout 10 "$1" --help 2>&1)"; else h="$("$1" --help 2>&1)"; fi
    [[ $h =~ (^|$'\n')[[:space:]]*-cnv, ]]
}

verify_docker() {
    # The Docker mirror (#348) for THIS host: every file still matches the upstream sha256
    # it was checked against (<file>.sha256, from scripts/tools/docker.sh), and on Linux the
    # mirrored docker CLI, compose and buildx run offline. They run from copies in a temp dir
    # (only docker/docker is unpacked), so a noexec data disk is no false failure. A file whose
    # size and mtime are unchanged since it last matched is not hashed again (the cache lives
    # in <state>/docker-verify.tsv). Nothing mirrored: nothing to check.
    local d="$1/docker" f want got tmp out size mt cache="" line
    [ -d "$d" ] || return 0
    [ -n "${STATE_DIR:-}" ] && [ -d "${STATE_DIR}" ] && cache="${STATE_DIR}/docker-verify.tsv"
    local newcache=""
    for f in "$d"/docker-*.tgz "$d"/docker-*.zip "$d"/cli-plugins/docker-compose "$d"/cli-plugins/docker-compose.exe "$d"/cli-plugins/docker-buildx "$d"/cli-plugins/docker-buildx.exe; do
        [ -f "$f" ] || continue
        want="$(awk 'NR==1{print $1}' "$f.sha256" 2>/dev/null)"
        if [ -z "$want" ]; then bad "docker mirror: ${f##*/} has no .sha256 beside it (re-run scripts/tools/docker.sh)"; continue; fi
        size="$(wc -c < "$f" 2>/dev/null | tr -d ' ')"
        mt="$(stat -c %Y "$f" 2>/dev/null || stat -f %m "$f" 2>/dev/null)"
        line="${f}	${size}	${mt}	${want}"
        if [ -n "$cache" ] && grep -qxF "$line" "$cache" 2>/dev/null; then
            chk "docker mirror: ${f##*/} matches its sha256 (unchanged since last checked)"; newcache+="${line}"$'\n'; continue
        fi
        if command -v sha256sum >/dev/null 2>&1; then got="$(sha256sum "$f" | awk '{print $1}')"
        else got="$(shasum -a 256 "$f" 2>/dev/null | awk '{print $1}')"; fi
        if [ "$got" != "$want" ]; then bad "docker mirror: ${f##*/} does not match its sha256 (damaged or truncated)"
        else chk "docker mirror: ${f##*/} matches its sha256"; newcache+="${line}"$'\n'; fi
    done
    [ -n "$cache" ] && printf '%s' "$newcache" > "$cache" 2>/dev/null
    case "${1##*/}" in linux-*) ;; *) return 0 ;; esac
    if ! tmp="$(mktemp -d "${TMPDIR:-/tmp}/verify-docker.XXXXXX" 2>/dev/null)"; then
        skip "docker mirror: no temp dir to run the CLI and plugins in"; return 0
    fi
    f="$(ls "$d"/docker-*.tgz 2>/dev/null | head -1)"
    if [ -n "$f" ]; then
        if tar -xzf "$f" -C "$tmp" docker/docker 2>/dev/null && out="$(timeout 30 "$tmp/docker/docker" --version 2>&1 </dev/null)" \
            && printf '%s' "$out" | grep -q '^Docker version [0-9]'; then
            chk "tool runs: docker CLI ($(printf '%s' "$out" | awk '{print $3}' | tr -d ,))"
        else bad "tool present but won't run: docker CLI from ${f##*/} ($(printf '%s' "$out" | head -1 | cut -c1-100))"; fi
    fi
    for f in "$d"/cli-plugins/docker-compose "$d"/cli-plugins/docker-buildx; do
        [ -f "$f" ] || continue
        cp "$f" "$tmp/${f##*/}" 2>/dev/null && chmod +x "$tmp/${f##*/}"
        out="$(timeout 30 "$tmp/${f##*/}" version 2>&1 </dev/null)"
        if [ $? -eq 0 ] && printf '%s' "$out" | grep -qiE '(compose|buildx).*v?[0-9]+\.[0-9]+'; then chk "tool runs: ${f##*/} ($(printf '%s' "$out" | head -1 | cut -c1-60))"
        else bad "tool present but won't run: ${f##*/} ($(printf '%s' "$out" | head -1 | cut -c1-100))"; fi
    done
    rm -rf "$tmp"
}

# Put the program a dev-stack check names into DIR and print its path; on failure print why
# and return 1. Only the named archive members are unpacked, and only as plain files: a name
# that is a folder brings nothing with it ('*' wildcards allowed; the first member is the
# program, any others are files it cannot start without). A bare, .bz2 or .xz file is the
# program itself. No unpacked file may grow past VALARK_DEVSTACK_CHECK_MAX_MB (default 2048):
# the size limit ends a decompression bomb. A missing tool is named ("xz not found"): unzip
# for a .zip, and the compressor GNU tar runs for a .tar.xz / .tar.bz2 (bsdtar, as on macOS,
# reads those itself and needs neither).
_devstack_program() {
    local file="$1" dir="$3" exe bin members tool="" helper=""
    read -ra members <<< "$2"; bin="${members[0]}"
    case "$file" in
        *.tar.gz|*.tgz) tool=tar ;;
        *.tar.xz)  tool=tar; helper=xz ;;
        *.tar.bz2) tool=tar; helper=bzip2 ;;
        *.zip) tool=unzip ;;
        *.bz2) tool=bunzip2 ;;
        *.xz)  tool=xz ;;
    esac
    [ -z "$tool" ] || command -v "$tool" >/dev/null 2>&1 || { echo "$tool not found"; return 1; }
    if [ -n "$helper" ] && ! command -v "$helper" >/dev/null 2>&1 && tar --version 2>/dev/null | grep -q 'GNU tar'; then
        echo "$helper not found"; return 1
    fi
    (
        ulimit -f $(( ${VALARK_DEVSTACK_CHECK_MAX_MB:-2048} * 1024 )) 2>/dev/null
        case "$tool" in
            tar)   # GNU tar needs --wildcards; bsdtar matches patterns as-is and spells --no-recursion -n
                timeout -k 5 300 tar -xf "$file" -C "$dir" --no-recursion --wildcards "${members[@]}" 2>/dev/null || \
                timeout -k 5 300 tar -xf "$file" -C "$dir" -n "${members[@]}" 2>/dev/null ;;
            unzip)   timeout -k 5 300 unzip -qo "$file" "${members[@]}" -d "$dir" 2>/dev/null ;;
            bunzip2) timeout -k 5 300 bunzip2 -c "$file" > "$dir/program" 2>/dev/null ;;
            xz)      timeout -k 5 300 xz -dc "$file" > "$dir/program" 2>/dev/null ;;
            *)       cp "$file" "$dir/program" 2>/dev/null ;;
        esac
    ) 2>/dev/null || { echo "could not be unpacked"; return 1; }
    [ "$bin" = . ] && bin=program
    exe=$(find "$dir" -type f -name "${bin##*/}" 2>/dev/null | head -1)
    [ -n "$exe" ] && chmod +x "$exe" 2>/dev/null && echo "$exe" && return 0
    echo "could not be unpacked"; return 1
}

_DEVSTACK_TMP=""      # verify_devstack's temp dir while it runs
_DEVSTACK_TRAPS=""    # the caller's EXIT / TERM / INT traps, put back when it ends
# Every way out of verify_devstack: remove the temp dir and give the caller its traps back.
_devstack_end() {
    [ -n "$_DEVSTACK_TMP" ] && rm -rf "$_DEVSTACK_TMP"
    _DEVSTACK_TMP=""
    [ -n "$_DEVSTACK_TRAPS" ] && eval "$_DEVSTACK_TRAPS"
    _DEVSTACK_TRAPS=""
}
# The shell is exiting (killed, or the caller exited) mid-run: clean up, then run the EXIT
# trap the caller had set, which ours stood in for.
_devstack_exit() {
    _devstack_end
    eval "set -- $(trap -p EXIT)"
    [ "$#" -ge 3 ] && [ "$3" != _devstack_exit ] && eval "$3"
}
verify_devstack() {
    # The developer stack's run checks (#397): for each data/dev-stack-checks.tsv row whose
    # project is mirrored, lib/devstack.js names the newest version's file for THIS platform.
    # Its program is pulled into a temp dir and run there: a timeout that ends in KILL, a clean
    # environment (minimal PATH, HOME = the temp dir), stdin closed, output to a file (so a
    # child the program leaves behind cannot hold the check open), and, where unshare(1) can
    # give them, an empty network namespace and a PID namespace that dies with the program.
    # PASS / FAIL / SKIP per project.
    # A PASS is remembered per file (path + size + mtime + ctime + the check row) in
    # STATE_DIR/devstack-checks.tsv for VALARK_DEVSTACK_CHECK_DAYS (default 7), so a loop
    # cycle does not unpack every archive again; a FAIL or SKIP is tried again each time.
    # Nothing is installed or fetched, and a tree that is not mirrored has nothing to check.
    # The caller's EXIT / TERM / INT traps are back in place when this returns.
    # Test seam: VALARK_DEVSTACK_CHECKS = another check file.
    local platform="$1" data="${_LIB}/../../data" node t n=0 to plan
    [ -d "$DEVSTACK_DIR" ] || return 0
    node="$HOME/.local/node/bin/node"; [ -x "$node" ] || node="$(command -v node 2>/dev/null)"
    [ -n "$node" ] || { skip "dev-stack run checks: node not found"; return 0; }
    to=$(command -v timeout 2>/dev/null)
    [ -n "$to" ] || { skip "dev-stack run checks: timeout(1) not found"; return 0; }
    t=$(mktemp -d "${TMPDIR:-/tmp}/valark-verify-devstack.XXXXXX") || return 0
    _DEVSTACK_TRAPS="trap - EXIT TERM INT; $(trap -p EXIT TERM INT)"
    _DEVSTACK_TMP="$t"
    trap _devstack_exit EXIT; trap 'exit 143' TERM; trap 'exit 130' INT
    if ! plan=$("$node" "${_LIB}/devstack.js" checks "${VALARK_DEVSTACK_CHECKS:-$data/dev-stack-checks.tsv}" "$data/dev-stack.tsv" "$DEVSTACK_DIR" "$platform" 2>"$t/plan.err"); then
        bad "dev-stack run checks could not be planned ($(head -1 "$t/plan.err" | LC_ALL=C tr -cd '\40-\176' | cut -c1-120))"
        _devstack_end; return 0
    fi
    local jail=(); local us; us=$(command -v unshare 2>/dev/null)
    [ -n "$us" ] && "$us" -rn --pid --fork --kill-child true 2>/dev/null && jail=("$us" -rn --pid --fork --kill-child)
    local cache="${STATE_DIR}/devstack-checks.tsv" secs="${VALARK_DEVSTACK_CHECK_TIMEOUT:-30}" now fresh
    now=$(date +%s); fresh=$(( now - ${VALARK_DEVSTACK_CHECK_DAYS:-7} * 86400 ))
    local status name file bin args expect d exe out rc label st spec at
    : > "$t/cache.new"
    while IFS=$'\x1f' read -r status name file bin args expect; do
        [ -n "$status" ] || continue
        if [ "$status" != run ]; then skip "tool present: dev-stack $name has no $platform build to run"; continue; fi
        label="tool runs: dev-stack $name (${file##*/})"
        # size, mtime, ctime: a file swapped in with its old mtime restored still has a new ctime
        st=$(stat -c $'%s\t%Y\t%Z' "$file" 2>/dev/null || stat -f $'%z\t%m\t%c' "$file" 2>/dev/null); spec="$bin|$args|$expect"
        # a PASS for this exact file and check row, young enough and not from the future: keep it
        at=$(F="$file" ST="$st" SPEC="$spec" MIN="$fresh" NOW="$now" awk -F'\t' \
            '$1==ENVIRON["F"] && ($2 "\t" $3 "\t" $4)==ENVIRON["ST"] && $6==ENVIRON["SPEC"] && $5+0>=ENVIRON["MIN"]+0 && $5+0<=ENVIRON["NOW"]+0 {print $5; exit}' "$cache" 2>/dev/null)
        if [ -n "$at" ] && [ -n "$st" ]; then
            chk "$label"; printf '%s\t%s\t%s\t%s\n' "$file" "$st" "$at" "$spec" >> "$t/cache.new"; continue
        fi
        n=$((n+1)); d="$t/$n"; mkdir -p "$d"
        if exe=$(_devstack_program "$file" "$bin" "$d"); then
            # Output goes to a file, not a pipe: a pipe would be held open by any child the
            # program left running, and the check would wait for it long past the timeout.
            # shellcheck disable=SC2086  # args is a space-separated list from our own TSV
            ( cd "$d" && ulimit -f 65536 2>/dev/null
              env -i PATH=/usr/bin:/bin HOME="$d" TMPDIR="$d" "${jail[@]}" "$to" -k 5 "$secs" "$exe" $args > "$t/out" 2>&1 </dev/null ); rc=$?
            out=$(head -c 65536 "$t/out" 2>/dev/null)
            if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -Eqa -- "$expect"; then
                chk "$label"; [ -n "$st" ] && printf '%s\t%s\t%s\t%s\n' "$file" "$st" "$now" "$spec" >> "$t/cache.new"
            else
                # the program's own words go into the label: printable ASCII only
                bad "tool present but won't run: dev-stack $name (${file##*/}: $(printf '%s' "$out" | head -1 | LC_ALL=C tr -cd '\40-\176' | cut -c1-120))"
            fi
        else
            skip "tool present: dev-stack $name: $exe (${file##*/})"
        fi
        rm -rf "${d:?}"
    done <<< "$plan"
    mkdir -p "$STATE_DIR" 2>/dev/null
    mv -f "$t/cache.new" "$cache" 2>/dev/null
    _devstack_end
}

verify_local() {
    echo "── local functional checks ──"
    local td; td=$(native_tools_dir)

    # 1) native tool binaries answer --version/--help. Binaries install at
    # nested paths (btop/bin/btop, piper/piper/piper, llama-cpp/llama-bNNNN/...),
    # so resolve each by NAME under its tool dir rather than a fixed path.
    local any_tool=0 tool name bin
    for pair in ffmpeg:ffmpeg syncthing:syncthing btop:btop helix:hx kiwix:kiwix-serve \
                llama-cpp:llama-cli sqlite:sqlite3 redis:redis-server tmux:tmux dev-cli:rg dev-cli:jq; do
        tool="${pair%%:*}"; name="${pair##*:}"
        bin=$(find "$td/$tool" -name "$name" -type f \( -perm -u+x -o -perm -g+x -o -perm -o+x \) 2>/dev/null | head -1)
        [ -n "$bin" ] || continue
        any_tool=1
        if "$bin" --version >/dev/null 2>&1 || "$bin" --help >/dev/null 2>&1 || "$bin" -V >/dev/null 2>&1; then
            chk "tool runs: $name"
        else
            bad "tool present but won't run: $name ($bin)"
        fi
    done
    [ "$any_tool" = 0 ] && skip "no native tool binaries in $td yet"
    verify_gitea "$td"
    verify_git "$(dirname "$td")"
    verify_docker "$td"
    verify_devstack "${td##*/}"

    # 1b) cad-agent's mirrored wheelhouse installs OFFLINE (pip --no-index) into a
    # throwaway venv and the CLI runs. Core package only: the full extras set is
    # what install.sh proves; it is too heavy for every loop cycle.
    verify_cad_agent "$td"
    verify_cad_agent_references

    # 2) kiwix serves a real ZIM (start on a test port, curl, stop)
    local kbin="$td/kiwix/kiwix-serve"
    local zim; zim=$(find "$ZIM_DIR" -maxdepth 1 -name '*.zim' 2>/dev/null | head -1)
    if [ -x "$kbin" ] && [ -n "$zim" ]; then
        "$kbin" --port 8899 "$zim" >/dev/null 2>&1 &
        local kp=$!; sleep 2
        if curl -fsS --max-time 8 "http://127.0.0.1:8899/" >/dev/null 2>&1 || \
           curl -fsS --max-time 8 "http://127.0.0.1:8899/ROOT/" >/dev/null 2>&1; then
            chk "kiwix-serve serves $(basename "$zim")"
        else bad "kiwix-serve did not answer on :8899"; fi
        kill "$kp" 2>/dev/null
    else
        [ -x "$kbin" ] || skip "kiwix-serve not installed (native)"
        [ -n "$zim" ] || skip "no ZIM downloaded yet to serve"
    fi

    # 3) tiny LLM inference if a small generative gguf + a llama.cpp program exist.
    # Resolve llama-completion (else llama-cli) at its nested build-tagged path
    # (llama-cpp/llama-bNNNN/...) by NAME, same as the tool check above. Run it
    # single-turn (-st, plus -no-cnv where the program still has that switch) with
    # stdin closed: it generates one turn and exits cleanly instead of waiting on a
    # chat prompt.
    # Pick the smallest *generative* model under models/{assistant,llm} — the
    # curated setup-assistant chat models land in models/assistant (see
    # data/models-extra.tsv), and on footprint-capped or mid-fill boxes an
    # assistant gguf may be the ONLY generative model present, so search both or
    # the check perpetually SKIPs and a corrupt assistant model goes uncaught.
    # Vision projectors (*mmproj*) and the later parts of a split gguf can't be
    # loaded on their own, so they are skipped too.
    # Exclude models/embed — embedding models there are BERT-arch and can't
    # text-generate (false FAIL); the >10M filter also skips zero-byte/stub
    # ggufs. Cold loads off NTFS are slow, hence the generous timeout; the fast
    # inference path is the fleet GPU.
    # llama-completion first (the single-shot program), llama-cli as the fallback, as the
    # server and moderation resolve them. -no-cnv only where --help still lists the switch:
    # llama-cli rejects it from b12977 ("error: invalid argument: -no-cnv", #433).
    local lc="" nocnv="" _n
    for _n in llama-completion llama-cli; do
        lc=$(find "$td/llama-cpp" -name "$_n" -type f \( -perm -u+x -o -perm -g+x -o -perm -o+x \) 2>/dev/null | head -1)
        [ -n "$lc" ] && break
    done
    [ -n "$lc" ] || lc="$td/llama-cli"
    [ -x "$lc" ] && _llama_has_cnv "$lc" && nocnv="-no-cnv"
    local sg; sg=$(find "$MODELS_DIR/assistant" "$MODELS_DIR/llm" -name '*.gguf' ! -iname '*mmproj*' ! -name '*-0000[2-9]-of-*' -size +10M -printf '%s\t%p\n' 2>/dev/null | sort -n | head -1 | cut -f2)
    if [ -x "$lc" ] && [ -n "$sg" ]; then
        if timeout 150 "$lc" -m "$sg" -p "hello" -n 8 -st ${nocnv} --no-warmup </dev/null >/dev/null 2>&1; then
            chk "llama.cpp inference works ($(basename "$sg"))"
        else bad "llama.cpp inference failed on $(basename "$sg")"; fi
    else
        skip "llama.cpp (llama-completion or llama-cli) or a small generative gguf not available for inference check"
    fi

    # 4) web API health — validate it's ACTUALLY the Val Ark server (a bare 200
    # could be a different app squatting the port), on the configured port.
    # Val Ark's /api/health returns {"status":"ok","version":"1.0.0",...}. A
    # different app squatting the port returns something else (no status:ok), so
    # that field alone identifies us. (Retry — the server may be warming caches.)
    local wport="${VALARK_WEB_PORT:-3000}" hb
    hb=$(curl -fsS --retry 3 --retry-delay 1 --max-time 6 "http://127.0.0.1:${wport}/api/health" 2>/dev/null)
    if echo "$hb" | grep -q '"safeMode"[[:space:]]*:[[:space:]]*true'; then
        bad "Val Ark is in SAFE MODE — config corrupt; recover from the box UI or 'valark setpassword' (content is safe)"
    elif echo "$hb" | grep -qE '"status"[[:space:]]*:[[:space:]]*"(ok|safe-mode)"'; then
        chk "Val Ark web server responds (:$wport, $(echo "$hb" | grep -oE '"version":"[^"]*"'))"
    else
        skip "Val Ark web server not running/identified on :$wport"
    fi

    # 5) integrity of a sample of managed files (size)
    if [ -f "${STATE_DIR}/manifest.tsv" ]; then
        local checked=0 okc=0
        while IFS=$'\t' read -r id b c dest bytes value src epoch; do
            [ "$checked" -ge 25 ] && break
            checked=$((checked+1))
            if [ -f "$dest" ]; then
                local sz; sz=$(stat -c%s "$dest" 2>/dev/null || echo 0)
                if [ "$bytes" -gt 0 ] && [ "$sz" -lt $(( bytes * 90 / 100 )) ]; then okc=$okc; else okc=$((okc+1)); fi
            elif [ -d "$dest" ]; then okc=$((okc+1)); fi
        done < <(shuf "${STATE_DIR}/manifest.tsv" 2>/dev/null || cat "${STATE_DIR}/manifest.tsv")
        if [ "$checked" -gt 0 ] && [ "$okc" = "$checked" ]; then chk "integrity sample: $okc/$checked files OK"
        elif [ "$checked" -gt 0 ]; then bad "integrity sample: only $okc/$checked OK"
        else skip "no managed files to integrity-check yet"; fi
    fi
}

verify_fleet() {
    echo "── fleet functional checks (remote mesh nodes) ──"
    local fleet="${VALARK_FLEET:-}"
    [ -n "$fleet" ] || { skip "VALARK_FLEET empty (set it in .env)"; return; }
    local fdata="${VALARK_FLEET_DATA:-$DATA_ROOT}"
    local SSH=(ssh -o BatchMode=yes -o ConnectTimeout=8 -o StrictHostKeyChecking=accept-new)
    local host
    for host in $fleet; do
        if out=$("${SSH[@]}" "$host" "uname -m; df -h '$fdata' 2>/dev/null | tail -1" 2>/dev/null) && [ -n "$out" ]; then
            local arch; arch=$(echo "$out" | head -1)
            chk "fleet node reachable (arch=$arch)"
            if echo "$out" | grep -q "$(basename "$fdata")"; then
                chk "fleet node mounts shared mirror (uses our disk over the network)"
                # Real GPU inference on the node, reading a model straight off the
                # share. Newer llama.cpp builds turned llama-cli into a REPL that
                # hangs on SSH stdin EOF, and some nodes ship only llama-server, so:
                # prefer llama-completion, fall back to a *real* llama-cli with
                # stdin closed; skip cleanly if neither single-shot binary exists.
                local rcmd
                rcmd=$(cat <<EOF
g=\$(find "$fdata/models/assistant" "$fdata/models/llm" "$fdata/models/embed" -name '*.gguf' 2>/dev/null | sort | head -1)
[ -n "\$g" ] || exit 0
bin=""
command -v llama-completion >/dev/null 2>&1 && bin=llama-completion
[ -z "\$bin" ] && command -v llama-cli >/dev/null 2>&1 && [ -x "\$(readlink -f "\$(command -v llama-cli)")" ] && bin=llama-cli
[ -n "\$bin" ] || exit 0
timeout 120 \$bin -m "\$g" -p ping -n 8 -ngl 999 </dev/null 2>&1 | grep -iE 'offload|CUDA|tokens per second|llama_perf' | head -3
EOF
)
                local inf; inf=$("${SSH[@]}" "$host" "$rcmd" 2>/dev/null)
                if [ -n "$inf" ]; then
                    if echo "$inf" | grep -qiE 'offload|CUDA'; then chk "fleet node GPU inference works (model served over NFS)"
                    else chk "fleet node inference ran (CPU path)"; fi
                else
                    skip "fleet node: no llama-cli + reachable model for an inference check"
                fi
            else skip "fleet node: shared content not mounted"; fi
        else
            skip "fleet node unreachable"
        fi
    done
}

write_report() {
    mkdir -p "$STATE_DIR" 2>/dev/null
    local tmp="${STATE_DIR}/verify.json.tmp" checks="" line status label comp first=1
    for line in "${RESULT_LINES[@]}"; do
        status="${line%%|*}"; label="${line#*|}"; comp="$(_verify_comp "$label")"
        [ "$first" = 1 ] && first=0 || checks="${checks},"
        checks="${checks}"$'\n'"    { \"status\": \"${status}\", \"comp\": \"${comp}\", \"label\": $(_json_str "$label") }"
    done
    {
        printf '{ "ts": "%s", "pass": %d, "fail": %d, "skip": %d,\n' \
            "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$PASS" "$FAIL" "$SKIP"
        printf '  "checks": [%s\n  ] }\n' "$checks"
    } > "$tmp" && mv -f "$tmp" "${STATE_DIR}/verify.json"
}

case "${1:-all}" in
    local) verify_local ;;
    fleet) verify_fleet ;;
    all)   verify_local; verify_fleet ;;
esac
echo ""
echo -e "verify: ${GREEN}${PASS} pass${NC}, ${RED}${FAIL} fail${NC}, ${YELLOW}${SKIP} skip${NC}"
write_report
[ "$FAIL" -eq 0 ]
