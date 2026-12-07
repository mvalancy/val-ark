#!/bin/bash
###############################################################################
# Val Ark - container registry on the LAN (CNCF distribution, #348)
#
# `docker pull` needs a registry, normally Docker Hub on the internet. This runs the
# open-source registry (distribution) on the Ark, so machines on a LAN with no internet
# can `docker pull <ark>:5000/<image>`.
#
# Subcommands: start | stop | restart | status | config | seed [DIR]
#
#   - Not a web app: nothing is proxied at /app/. HTTPS on VALARK_REGISTRY_PORT (default
#     5000), bound to VALARK_REGISTRY_BIND (default VALARK_BIND, default 0.0.0.0, every
#     interface), with the certificate from the Ark's local CA (scripts/lib/tls.sh). Docker
#     trusts it once the CA is placed at /etc/docker/certs.d/<ark>:5000/ca.crt on each client
#     (status prints the steps and the CA's fingerprint to check it against).
#   - Read-only by default: anyone who can reach it can pull, no one can push. The registry
#     has no accounts here, so VALARK_REGISTRY_WRITABLE=1 (set in .env) opens pushes only on
#     a loopback bind (VALARK_REGISTRY_BIND=127.0.0.1): push from the Ark itself, then turn
#     it off. Writes from the LAN need VALARK_REGISTRY_WRITABLE_LAN=1 as well, knowingly:
#     anyone who reaches the port could then push, and fill the disk. start applies a mode
#     change by restarting, so the loop turns writes off as soon as .env says so.
#   - Images live in <state>/services/registry/data (VALARK_REGISTRY_DATA to move them,
#     e.g. to a bigger disk). Deleting is off; abandoned uploads are purged after 24h. The
#     librarian's VALARK_MAX_GB does not count this directory.
#   - The binary: VALARK_REGISTRY_BIN, else the newest registry release for this platform
#     in the developer-stack mirror (<data root>/val-ark/dev-stack/.../distribution/
#     distribution/<version>/) that is already unpacked or whose .sha256 beside it matches
#     (a check against corruption: the sha256 comes from the same mirror), unpacked once
#     into <state>/services/registry/bin/<version>/. Nothing is fetched. Linux only:
#     upstream publishes no macOS build.
#   - seed [DIR] fills it from the image archives scripts/container-images.sh pulled
#     (default <installers>/containers): it holds the start lock throughout, restarts the
#     registry writable on 127.0.0.1 only, pushes every image (scripts/lib/oci_push.py: all
#     platforms under one tag, blobs it already has skipped), then puts it back as configured
#     (running if it was, on its own address and mode), also after a failure or a signal.
#     LAN pulls pause while it runs. A loop start meanwhile waits 30 s for the lock and then
#     gives up for that cycle (the loop logs "not started"); stop waits 10 s.
#   - Enable it with VALARK_SERVICES="... registry" in .env: the loop then starts it and
#     respawns it each cycle.
###############################################################################

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$(dirname "$SCRIPT_DIR")")"
if [ -f "${PROJECT_ROOT}/scripts/lib/valark-env.sh" ]; then
    # shellcheck source=../lib/valark-env.sh
    . "${PROJECT_ROOT}/scripts/lib/valark-env.sh"
fi
# shellcheck source=../lib/box-host.sh
. "${PROJECT_ROOT}/scripts/lib/box-host.sh"
# shellcheck source=../lib/tls.sh
. "${PROJECT_ROOT}/scripts/lib/tls.sh"
STATE_DIR="${STATE_DIR:-${PROJECT_ROOT}/state}"
DEVSTACK_DIR="${DEVSTACK_DIR:-${PROJECT_ROOT}/dev-stack}"

REG_BIND="${VALARK_REGISTRY_BIND:-${VALARK_BIND:-0.0.0.0}}"
REG_PORT="${VALARK_REGISTRY_PORT:-5000}"
DATA_DIR="${VALARK_REGISTRY_DIR:-${STATE_DIR}/services/registry}"
STORE="${VALARK_REGISTRY_DATA:-${DATA_DIR}/data}"
PID_FILE="${DATA_DIR}/registry.pid"
LOG_FILE="${DATA_DIR}/registry.log"
CONFIG="${DATA_DIR}/config.yml"
SECRET_FILE="${DATA_DIR}/http.secret"
LOCK_FILE="${DATA_DIR}/.lock"

_log() { echo "[registry] $*"; }
_err() { echo "[registry] ERROR: $*" >&2; }
_truthy() { case "${1:-}" in 1|[Tt]rue|[Yy]es|[Oo]n) return 0 ;; esac; return 1; }
_sha256() { if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1"; else shasum -a 256 "$1"; fi | awk '{print $1}'; }
_writable() { [ "${_REG_SEEDING:-0}" = 1 ] || _truthy "${VALARK_REGISTRY_WRITABLE:-0}"; }
_loopback() { case "$REG_BIND" in 127.*|::1|localhost) return 0 ;; esac; return 1; }
# The mode the running registry was started with (from its config), or nothing.
_running_mode() { sed -n '/readonly:/{n;s/^ *enabled: *//p;}' "$CONFIG" 2>/dev/null | head -1; }
# The address the running registry listens on (from its config), e.g. 127.0.0.1:5000.
_running_addr() { sed -n 's/^  addr: *"\{0,1\}\([^"]*\)"\{0,1\}$/\1/p' "$CONFIG" 2>/dev/null | head -1; }

_arch() {   # upstream publishes Linux builds only
    case "$(uname -s)-$(uname -m)" in
        Linux-x86_64|Linux-amd64) echo linux_amd64 ;;
        Linux-aarch64|Linux-arm64) echo linux_arm64 ;;
        Linux-armv7l) echo linux_armv7 ;;
        *) return 1 ;;
    esac
}

# Print the registry program: the newest mirrored release that is already unpacked or whose
# .sha256 matches (unpacked once). A newer release that cannot be checked (its .sha256 missing
# or wrong) is skipped with a warning, so it never blocks the version that runs today.
_reg_bin() {
    if [ -n "${VALARK_REGISTRY_BIN:-}" ]; then echo "$VALARK_REGISTRY_BIN"; return 0; fi
    local arch tgz ver out want tmp found=0
    arch="$(_arch)" || { _err "no registry build for $(uname -s)-$(uname -m) (upstream publishes Linux builds only)"; return 1; }
    while read -r tgz; do
        [ -n "$tgz" ] || continue
        found=1
        ver="${tgz##*/registry_}"; ver="${ver%%_*}"
        printf '%s' "$ver" | grep -qE '^[0-9][0-9A-Za-z.+-]*$' || continue
        out="${DATA_DIR}/bin/${ver}"
        if [ -x "${out}/registry" ]; then echo "${out}/registry"; return 0; fi
        want="$(awk 'NR==1{print tolower($1)}' "${tgz}.sha256" 2>/dev/null)"
        if ! printf '%s' "$want" | grep -qE '^[0-9a-f]{64}$'; then _err "no sha256 beside ${tgz##*/}; not using it"; continue; fi
        if [ "$(_sha256 "$tgz")" != "$want" ]; then _err "${tgz##*/} does not match its sha256; not using it"; continue; fi
        mkdir -p "$out" || return 1
        tmp="$(mktemp -d "${out}/.unpack.XXXXXX")" || return 1
        # A plain file only (never a symlink in the archive).
        if tar -xzf "$tgz" -C "$tmp" registry 2>/dev/null && [ -f "$tmp/registry" ] && [ ! -L "$tmp/registry" ] && [ -s "$tmp/registry" ] \
            && chmod +x "$tmp/registry" && mv -f "$tmp/registry" "${out}/registry"; then rm -rf "$tmp"
        else rm -rf "$tmp"; _err "could not unpack ${tgz##*/}"; continue; fi
        if ! "${out}/registry" --version >/dev/null 2>&1; then
            rm -rf "${out:?}"; _err "the unpacked registry does not run (is the state disk mounted noexec?)"; return 1
        fi
        echo "${out}/registry"; return 0
    done <<< "$(find "$DEVSTACK_DIR" -path '*/distribution/distribution/*' -name "registry_*_${arch}.tar.gz" 2>/dev/null | sort -rV)"
    [ "$found" = 1 ] || _err "the registry is not mirrored for ${arch} (developer stack: distribution/distribution)"
    return 1
}

_hostport() { case "$1" in *:*) echo "[$1]:$2" ;; *) echo "$1:$2" ;; esac; }

# The name clients use: the LAN IP (always in the local CA's certificate; a .local name is
# not), or the bind address. With no LAN IP, the placeholder ARK (no shell metacharacters,
# so a pasted command stays safe).
_address() {
    local h="$REG_BIND"
    case "$h" in 0.0.0.0|::|'') h="$(valark_lan_ip)"; [ -n "$h" ] || h="ARK" ;; esac
    _hostport "$h" "$REG_PORT"
}

# Write config.yml (mode 600), regenerated every start from env + TLS state.
write_config() {
    ( umask 077; mkdir -p "$DATA_DIR" ) || return 1
    chmod 700 "$DATA_DIR" 2>/dev/null
    mkdir -p "$STORE" || { _err "cannot create ${STORE}"; return 1; }
    ensure_valark_tls >/dev/null 2>&1 || { _err "could not make the local TLS certificate (scripts/lib/tls.sh)"; return 1; }
    local ro=true tmp="${CONFIG}.tmp.$$" secret
    _writable && ro=false
    # A stable secret, so an upload in flight survives a restart.
    if [ ! -s "$SECRET_FILE" ]; then
        ( umask 077; { openssl rand -hex 32 2>/dev/null || LC_ALL=C tr -dc 'a-f0-9' < /dev/urandom | head -c 64; } > "$SECRET_FILE" )
    fi
    secret="$(tr -dc 'a-f0-9' < "$SECRET_FILE")"
    [ "${#secret}" -ge 32 ] || { _err "could not make ${SECRET_FILE}"; return 1; }
    ( umask 077
      cat > "$tmp" <<EOF
# Written by scripts/services/registry.sh on every start: edit .env, not this file.
version: 0.1
log:
  level: warn
  accesslog:
    disabled: true
storage:
  filesystem:
    rootdirectory: ${STORE}
  delete:
    enabled: false
  maintenance:
    readonly:
      enabled: ${ro}
    uploadpurging:
      enabled: true
      age: 24h
      interval: 6h
      dryrun: false
http:
  addr: "$(_hostport "$REG_BIND" "$REG_PORT")"
  secret: ${secret}
  tls:
    certificate: ${VALARK_TLS_CERT}
    key: ${VALARK_TLS_KEY}
  headers:
    X-Content-Type-Options: [nosniff]
EOF
    ) && mv -f "$tmp" "$CONFIG" || { rm -f "$tmp"; _err "could not write ${CONFIG}"; return 1; }
}

# The pid in registry.pid, only while that process is still our registry serve.
_our_pid() {
    local pid args
    pid="$({ tr -dc 0-9 < "$PID_FILE"; } 2>/dev/null)"
    [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null || return 1
    args="$(ps -o args= -p "$pid" 2>/dev/null)"
    case " $args " in *registry*" serve "*) echo "$pid" ;; *) return 1 ;; esac
}
_is_running() { _our_pid >/dev/null; }

# Does /v2/ answer over TLS verified against the local CA?
_healthy() {
    local h="$REG_BIND"
    case "$h" in 0.0.0.0|::|'') h=127.0.0.1 ;; esac
    case "$h" in *:*) h="[${h}]" ;; esac
    curl -fsS -o /dev/null --max-time 3 --cacert "$(valark_tls_dir)/ca.crt" "https://${h}:${REG_PORT}/v2/" 2>/dev/null
}

_port_taken() {
    local h="$REG_BIND"
    case "$h" in 0.0.0.0|::|'') h=127.0.0.1 ;; esac
    bash -c "exec 3<>/dev/tcp/${h}/${REG_PORT}" 2>/dev/null
}

_lock() {
    ( umask 077; mkdir -p "$DATA_DIR" ) 2>/dev/null || true
    if command -v flock >/dev/null 2>&1; then
        exec 9>"$LOCK_FILE"
        flock -w "${1:-30}" 9 || { _err "another start or seed is still running"; return 1; }
    fi
}

cmd_start() { _lock || return 1; _start_locked; }

_start_locked() {
    if _writable && ! _loopback && ! _truthy "${VALARK_REGISTRY_WRITABLE_LAN:-0}"; then
        _err "VALARK_REGISTRY_WRITABLE=1 opens pushes only on a loopback bind (VALARK_REGISTRY_BIND=127.0.0.1);"
        _err "to take pushes from the LAN (anyone who reaches the port, no accounts) also set VALARK_REGISTRY_WRITABLE_LAN=1"
        return 1
    fi
    if _is_running; then
        local want=true; _writable && want=false
        [ "${_REG_SEEDING:-0}" = 1 ] && want=seed
        # Same mode AND same address: a seed interrupted mid-run (writable on 127.0.0.1) is
        # put right by the next start even when the configured mode is writable too.
        if [ "$want" != seed ] && [ "$(_running_mode)" = "$want" ] && [ "$(_running_addr)" = "$(_hostport "$REG_BIND" "$REG_PORT")" ]; then
            _log "already running (pid $(_our_pid))"; return 0
        fi
        _log "mode or address changed ($([ "$want" = true ] && echo 'read-only' || echo writable) on $(_hostport "$REG_BIND" "$REG_PORT")): restarting"
        _stop_unlocked >/dev/null
    fi
    rm -f "$PID_FILE"
    command -v curl >/dev/null 2>&1 || { _err "curl is needed for the health check"; return 1; }
    if _port_taken; then _err "port ${REG_PORT} is already in use; set VALARK_REGISTRY_PORT"; return 1; fi
    local bin; bin="$(_reg_bin)" || return 1
    write_config || return 1
    if _writable; then
        if _loopback; then _log "WARNING: VALARK_REGISTRY_WRITABLE=1: pushes open on ${REG_BIND}; turn it off in .env when the registry is filled"
        else _log "WARNING: VALARK_REGISTRY_WRITABLE=1 + VALARK_REGISTRY_WRITABLE_LAN=1: anyone who reaches port ${REG_PORT} can push (no accounts) and fill the disk"; fi
    fi
    # Keep the log bounded: one rotation past 10 MiB.
    if [ -f "$LOG_FILE" ] && [ "$(wc -c < "$LOG_FILE" 2>/dev/null)" -gt 10485760 ]; then mv -f "$LOG_FILE" "${LOG_FILE}.1"; fi
    _log "starting on https://$(_address) ($(_writable && echo writable || echo read-only))"
    (
        cd "$DATA_DIR" || exit 1
        # 8>&- 9>&- : never hand the loop's lock (or ours) to this detached daemon.
        OTEL_TRACES_EXPORTER=none HOME="$DATA_DIR" nohup "$bin" serve "$CONFIG" >>"$LOG_FILE" 2>&1 8>&- 9>&- </dev/null &
        echo $! > "$PID_FILE"
    )
    local i
    for i in $(seq 1 20); do
        _is_running || break
        _healthy && break
        sleep 1
    done
    _healthy && sleep 2
    if _is_running && _healthy; then
        _log "started (pid $(_our_pid))"
        _log "clients: $0 status   (prints the docker setup)"
        return 0
    fi
    _err "failed to start; see $LOG_FILE"
    tail -5 "$LOG_FILE" 2>/dev/null | sed 's/^/    /' >&2
    _stop_unlocked >/dev/null 2>&1
    return 1
}

# stop takes the lock (briefly), so it never kills a seed in the middle of its pushes.
cmd_stop() { _lock 10 || { _err "a seed (or start) holds the lock; try again when it ends"; return 1; }; _stop_unlocked; }

_stop_unlocked() {
    local pid i
    if ! pid="$(_our_pid)"; then _log "not running"; rm -f "$PID_FILE"; return 0; fi
    _log "stopping (pid $pid)"
    kill "$pid" 2>/dev/null
    for i in 1 2 3 4 5 6 7 8 9 10; do kill -0 "$pid" 2>/dev/null || break; sleep 1; done
    kill -0 "$pid" 2>/dev/null && kill -9 "$pid" 2>/dev/null
    rm -f "$PID_FILE"
    _log "stopped"
}

cmd_status() {
    if _is_running; then
        local a mode want=true fp; a="$(_address)"; mode="$(_running_mode)"; _writable && want=false
        echo "registry: running (pid $(_our_pid)) at https://${a} ($([ "$mode" = false ] && echo 'WRITABLE: pushes open' || echo read-only))"
        [ "$mode" = "$want" ] || echo "  NOTE: .env now asks for $([ "$want" = true ] && echo read-only || echo writable); the next start (or the loop) applies it"
        _loopback && echo "  NOTE: bound to loopback (VALARK_REGISTRY_BIND / VALARK_BIND): other computers cannot reach it"
        _healthy || echo "  WARNING: the process is up but /v2/ does not answer"
        fp="$(openssl x509 -noout -fingerprint -sha256 -in "$(valark_tls_dir)/ca.crt" 2>/dev/null | sed 's/^.*=//')"
        echo "  On each machine with Docker, trust the Ark's CA for this registry once:"
        echo "    sudo mkdir -p /etc/docker/certs.d/${a}"
        echo "    sudo cp ca.crt /etc/docker/certs.d/${a}/ca.crt"
        echo "  ca.crt: from the Ark's web page (/ca.crt) or a USB stick; before trusting it, check:"
        echo "    openssl x509 -noout -fingerprint -sha256 -in ca.crt"
        echo "    must print ${fp:-<run scripts/lib/tls.sh info on the Ark>}"
        echo "  then:  docker pull ${a}/<image>"
        echo "  images: ${STORE}"
        echo "  log:    ${LOG_FILE}"
        return 0
    fi
    echo "registry: stopped"
    return 1
}

# seed [DIR]: push every pulled image into the registry (see the header). Whatever happens
# (a push fails, a start fails, Ctrl-C, SIGTERM), the registry is put back as configured:
# running on its own address and mode if it was running before, stopped if it was not.
_seed_restore() {
    [ "${_SEED_ACTIVE:-0}" = 1 ] || return 0
    _SEED_ACTIVE=0
    # Finish the restore whatever arrives meanwhile: a second signal mid-restart would
    # otherwise leave the registry stopped.
    trap '' INT TERM
    _stop_unlocked >/dev/null 2>&1
    _REG_SEEDING=0; REG_BIND="$_SEED_KEEP_BIND"
    if [ "${_SEED_WAS_RUNNING:-0}" = 1 ]; then
        _start_locked >/dev/null || _err "could not restart the registry after seeding; see $LOG_FILE"
    fi
}

cmd_seed() {
    local dir="${1:-${INSTALLERS_DIR:-${PROJECT_ROOT}/installers}/containers}" ref imgdir n=0 bad=0 out
    [ -d "$dir" ] || { _err "no image archives in ${dir} (scripts/container-images.sh pull)"; return 1; }
    command -v python3 >/dev/null 2>&1 || { _err "python3 is needed to push images"; return 1; }
    _lock 120 || return 1
    _SEED_WAS_RUNNING=0; _is_running && _SEED_WAS_RUNNING=1
    _SEED_KEEP_BIND="$REG_BIND"; _SEED_ACTIVE=1
    trap '_seed_restore' EXIT
    trap '_seed_restore; exit 130' INT
    trap '_seed_restore; exit 143' TERM
    _stop_unlocked >/dev/null
    REG_BIND=127.0.0.1; _REG_SEEDING=1
    if ! _start_locked >/dev/null; then
        _err "could not start the registry for seeding (is 127.0.0.1:${REG_PORT} taken?)"
        _seed_restore; return 1
    fi
    _log "seeding from ${dir} (writable on 127.0.0.1 only while it runs)"
    while IFS= read -r -d '' imgdir; do
        imgdir="${imgdir%/ref}"
        ref="$(head -1 "${imgdir}/ref" 2>/dev/null | tr -d '[:space:]')"
        printf '%s' "$ref" | grep -qE '^[a-z0-9][a-z0-9._/-]*:[A-Za-z0-9_][A-Za-z0-9_.-]*$' || { _err "bad or missing ref in ${imgdir}"; bad=$((bad + 1)); continue; }
        set -- "$imgdir"/linux-*.tar
        [ -f "$1" ] || { _err "no archives in ${imgdir}"; bad=$((bad + 1)); continue; }
        if out="$(python3 -I "${PROJECT_ROOT}/scripts/lib/oci_push.py" --registry "https://127.0.0.1:${REG_PORT}" \
                --ca "$(valark_tls_dir)/ca.crt" --ref "$ref" "$@" 2>&1)"; then
            n=$((n + 1)); _log "pushed ${ref}: $(printf '%s' "$out" | tail -1 | sed -n 's/.*"platforms": \[\([^]]*\)\].*"uploaded": \([0-9]*\).*/\1; \2 new blob(s)/p')"
        else
            bad=$((bad + 1)); _err "${ref}: $(printf '%s' "$out" | tail -1)"
        fi
    done < <(find "$dir" -name ref -type f -print0 2>/dev/null | sort -z)
    _seed_restore
    trap - EXIT INT TERM
    _log "seeded ${n} image(s), ${bad} failed"
    [ "$n" -gt 0 ] || [ "$bad" -gt 0 ] || _log "nothing to seed in ${dir}"
    [ "$bad" -eq 0 ]
}

case "${1:-status}" in
    start)   cmd_start ;;
    stop)    cmd_stop ;;
    restart) cmd_stop && cmd_start ;;
    status)  cmd_status ;;
    config)  write_config && echo "$CONFIG" ;;
    seed)    cmd_seed "${2:-}" ;;
    *) echo "Usage: $0 {start|stop|restart|status|config|seed [DIR]}" >&2; exit 2 ;;
esac
