#!/bin/bash
###############################################################################
# Val Ark - container registry on the LAN (CNCF distribution, #348)
#
# `docker pull` needs a registry, normally Docker Hub on the internet. This runs the
# open-source registry (distribution) on the Ark, so machines on a LAN with no internet
# can `docker pull <ark>:5000/<image>`.
#
# Subcommands: start | stop | restart | status | config
#
#   - Not a web app: nothing is proxied at /app/. HTTPS on VALARK_REGISTRY_PORT (default
#     5000), bound to VALARK_BIND (default 0.0.0.0, every interface), with the certificate
#     from the Ark's local CA (scripts/lib/tls.sh). Docker trusts it once the CA is placed
#     at /etc/docker/certs.d/<ark>:5000/ca.crt on each client (status prints the steps).
#   - Read-only by default: anyone who can reach it can pull, no one can push. The registry
#     has no accounts here, so VALARK_REGISTRY_WRITABLE=1 (pushes from anywhere that
#     reaches the port) is for filling it, ideally with VALARK_BIND=127.0.0.1 meanwhile.
#   - Images live in <state>/services/registry/data (VALARK_REGISTRY_DATA to move them,
#     e.g. to a bigger disk). Deleting is off; nothing in it ever expires.
#   - The binary: VALARK_REGISTRY_BIN, else the newest registry release for this platform
#     in the developer-stack mirror (<data root>/val-ark/dev-stack/.../distribution/
#     distribution/<version>/), checked against the .sha256 beside it and unpacked once into
#     <state>/services/registry/bin/<version>/. Nothing is fetched.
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

REG_BIND="${VALARK_BIND:-0.0.0.0}"
REG_PORT="${VALARK_REGISTRY_PORT:-5000}"
DATA_DIR="${VALARK_REGISTRY_DIR:-${STATE_DIR}/services/registry}"
STORE="${VALARK_REGISTRY_DATA:-${DATA_DIR}/data}"
PID_FILE="${DATA_DIR}/registry.pid"
LOG_FILE="${DATA_DIR}/registry.log"
CONFIG="${DATA_DIR}/config.yml"
LOCK_FILE="${DATA_DIR}/.lock"

_log() { echo "[registry] $*"; }
_err() { echo "[registry] ERROR: $*" >&2; }
_truthy() { case "${1:-}" in 1|[Tt]rue|[Yy]es|[Oo]n) return 0 ;; esac; return 1; }
_sha256() { if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1"; else shasum -a 256 "$1"; fi | awk '{print $1}'; }
_writable() { _truthy "${VALARK_REGISTRY_WRITABLE:-0}"; }

_arch() {
    case "$(uname -s)-$(uname -m)" in
        Linux-x86_64|Linux-amd64) echo linux_amd64 ;;
        Linux-aarch64|Linux-arm64) echo linux_arm64 ;;
        Darwin-arm64) echo darwin_arm64 ;;
        *) return 1 ;;
    esac
}

# Print the registry program, unpacking the newest mirrored release (sha256-checked) once.
_reg_bin() {
    if [ -n "${VALARK_REGISTRY_BIN:-}" ]; then echo "$VALARK_REGISTRY_BIN"; return 0; fi
    local arch tgz ver out want tmp
    arch="$(_arch)" || { _err "no registry build for $(uname -s)-$(uname -m)"; return 1; }
    tgz=$(find "$DEVSTACK_DIR" -path '*/distribution/distribution/*' -name "registry_*_${arch}.tar.gz" 2>/dev/null | sort -V | tail -1)
    [ -n "$tgz" ] || { _err "the registry is not mirrored for ${arch} (developer stack: distribution/distribution)"; return 1; }
    ver="${tgz##*/registry_}"; ver="${ver%%_*}"
    printf '%s' "$ver" | grep -qE '^[0-9][0-9A-Za-z.+-]*$' || { _err "odd registry version '${ver}'"; return 1; }
    out="${DATA_DIR}/bin/${ver}"
    if [ ! -x "${out}/registry" ]; then
        want="$(awk 'NR==1{print tolower($1)}' "${tgz}.sha256" 2>/dev/null)"
        printf '%s' "$want" | grep -qE '^[0-9a-f]{64}$' || { _err "no sha256 beside ${tgz##*/}; not using it"; return 1; }
        [ "$(_sha256 "$tgz")" = "$want" ] || { _err "${tgz##*/} does not match its sha256; not using it"; return 1; }
        mkdir -p "$out" || return 1
        tmp="$(mktemp -d "${out}/.unpack.XXXXXX")" || return 1
        if tar -xzf "$tgz" -C "$tmp" registry 2>/dev/null && [ -s "$tmp/registry" ] && chmod +x "$tmp/registry" \
            && mv -f "$tmp/registry" "${out}/registry"; then rm -rf "$tmp"
        else rm -rf "$tmp"; _err "could not unpack ${tgz##*/}"; return 1; fi
        "${out}/registry" --version >/dev/null 2>&1 || { rm -rf "${out:?}"; _err "the unpacked registry does not run (is the state disk mounted noexec?)"; return 1; }
    fi
    echo "${out}/registry"
}

_hostport() { case "$1" in *:*) echo "[$1]:$2" ;; *) echo "$1:$2" ;; esac; }

# The name clients use: the LAN IP (always in the local CA's certificate), or the bind address.
_address() {
    local h="$REG_BIND"
    case "$h" in 0.0.0.0|::|'') h="$(valark_lan_ip)"; [ -n "$h" ] || h="<this box's address>" ;; esac
    _hostport "$h" "$REG_PORT"
}

# Write config.yml (mode 600), regenerated every start from env + TLS state.
write_config() {
    ( umask 077; mkdir -p "$DATA_DIR" ) || return 1
    chmod 700 "$DATA_DIR" 2>/dev/null
    mkdir -p "$STORE" || { _err "cannot create ${STORE}"; return 1; }
    ensure_valark_tls >/dev/null 2>&1 || { _err "could not make the local TLS certificate (scripts/lib/tls.sh)"; return 1; }
    local ro=true tmp="${CONFIG}.tmp.$$"
    _writable && ro=false
    ( umask 077
      cat > "$tmp" <<EOF
# Written by scripts/services/registry.sh on every start: edit .env, not this file.
version: 0.1
log:
  level: info
  accesslog:
    disabled: false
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
      age: 168h
      interval: 24h
      dryrun: false
http:
  addr: $(_hostport "$REG_BIND" "$REG_PORT")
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

cmd_start() {
    ( umask 077; mkdir -p "$DATA_DIR" ) 2>/dev/null || true
    if command -v flock >/dev/null 2>&1; then
        exec 9>"$LOCK_FILE"
        flock -w 30 9 || { _err "another start is still running"; return 1; }
    fi
    if _is_running; then _log "already running (pid $(_our_pid))"; return 0; fi
    rm -f "$PID_FILE"
    command -v curl >/dev/null 2>&1 || { _err "curl is needed for the health check"; return 1; }
    if _port_taken; then _err "port ${REG_PORT} is already in use; set VALARK_REGISTRY_PORT"; return 1; fi
    local bin; bin="$(_reg_bin)" || return 1
    write_config || return 1
    if _writable; then
        _log "WARNING: VALARK_REGISTRY_WRITABLE=1: anyone who reaches port ${REG_PORT} can push (the registry has no accounts)"
        case "$REG_BIND" in 127.*|::1|localhost) ;; *) _log "         set VALARK_BIND=127.0.0.1 while filling it, then turn writes off again" ;; esac
    fi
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
    cmd_stop >/dev/null 2>&1
    return 1
}

cmd_stop() {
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
        local a; a="$(_address)"
        echo "registry: running (pid $(_our_pid)) at https://${a} ($(_writable && echo 'WRITABLE: anyone who reaches it can push' || echo read-only))"
        case "$REG_BIND" in 127.*|::1|localhost) echo "  NOTE: bound to loopback (VALARK_BIND): other computers cannot reach it" ;; esac
        _healthy || echo "  WARNING: the process is up but /v2/ does not answer"
        echo "  On each machine with Docker, trust the Ark's CA for this registry once:"
        echo "    sudo mkdir -p /etc/docker/certs.d/${a}"
        echo "    # copy the Ark's ca.crt there: from its web page (https://<ark>:${VALARK_HTTPS_PORT:-8443}/ca.crt),"
        echo "    # checking its fingerprint against 'scripts/lib/tls.sh info' on the Ark, or by USB stick"
        echo "    sudo cp ca.crt /etc/docker/certs.d/${a}/ca.crt"
        echo "  then:  docker pull ${a}/<image>"
        echo "  images: ${STORE}"
        echo "  log:    ${LOG_FILE}"
        return 0
    fi
    echo "registry: stopped"
    return 1
}

case "${1:-status}" in
    start)   cmd_start ;;
    stop)    cmd_stop ;;
    restart) cmd_stop; cmd_start ;;
    status)  cmd_status ;;
    config)  write_config && echo "$CONFIG" ;;
    *) echo "Usage: $0 {start|stop|restart|status|config}" >&2; exit 2 ;;
esac
