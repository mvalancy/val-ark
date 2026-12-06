#!/bin/bash
###############################################################################
# Val Ark - Headscale: the Tailscale control server, on the Ark (#350)
#
# Tailscale clients find each other through a control server, normally Tailscale's
# own on the internet; with no internet they cannot log in. Headscale is that server,
# self-hosted. With it running here, the Tailscale clients the Ark mirrors form a
# private mesh VPN on a LAN with no internet at all.
#
# Subcommands: start | stop | restart | status | config | authkey [user] | nodes
#
#   - Not a web app: nothing is proxied at /app/. Headscale serves HTTPS itself on
#     VALARK_HEADSCALE_PORT (default 8444; 8443 is the Ark's own HTTPS) and its
#     built-in DERP relay's STUN on UDP VALARK_HEADSCALE_STUN_PORT (default 3478),
#     both bound to VALARK_BIND (default 0.0.0.0, every interface). Metrics and gRPC
#     stay on 127.0.0.1.
#   - TLS from the Ark's local CA (scripts/lib/tls.sh): clients must trust that CA
#     (the web UI offers it at /ca.crt). The certificate covers the box's IPs,
#     valark.lan and its hostname, so the default server URL uses the LAN IP; set
#     VALARK_HEADSCALE_URL (https://...) to use a name your clients resolve. Changing
#     it later means every client logs in again.
#   - Offline by design: the built-in DERP relay is on, no public DERP map is
#     fetched (derp.urls is empty), update checks and log upload are off.
#   - The binary: VALARK_HEADSCALE_BIN, else tools/<platform>/headscale/headscale,
#     else the newest headscale for this platform in the developer-stack mirror
#     (<data root>/val-ark/dev-stack/.../juanfont/headscale/<version>/), copied once
#     into <state>/services/headscale/bin/<version>/. Nothing is fetched.
#   - State (SQLite database, noise and DERP keys, config) lives in
#     <state>/services/headscale (VALARK_HEADSCALE_DIR); keep it on a local disk.
#   - Enable it with VALARK_SERVICES="... headscale" in .env: the loop then starts it
#     and respawns it each cycle.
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
TOOLS_DIR="${TOOLS_DIR:-${PROJECT_ROOT}/tools}"
STATE_DIR="${STATE_DIR:-${PROJECT_ROOT}/state}"
DEVSTACK_DIR="${DEVSTACK_DIR:-${PROJECT_ROOT}/dev-stack}"

HS_BIND="${VALARK_BIND:-0.0.0.0}"
HS_PORT="${VALARK_HEADSCALE_PORT:-8444}"
HS_STUN_PORT="${VALARK_HEADSCALE_STUN_PORT:-3478}"
HS_METRICS_PORT="${VALARK_HEADSCALE_METRICS_PORT:-9098}"
HS_GRPC_PORT="${VALARK_HEADSCALE_GRPC_PORT:-50443}"
HS_DOMAIN="${VALARK_HEADSCALE_DOMAIN:-ark.internal}"   # MagicDNS: <machine>.<this>
HS_USER="${VALARK_HEADSCALE_USER:-ark}"
HS_KEY_TTL="${VALARK_HEADSCALE_KEY_TTL:-24h}"

DATA_DIR="${VALARK_HEADSCALE_DIR:-${STATE_DIR}/services/headscale}"
PID_FILE="${DATA_DIR}/headscale.pid"
LOG_FILE="${DATA_DIR}/headscale.log"
CONFIG="${DATA_DIR}/config.yaml"
LOCK_FILE="${DATA_DIR}/.lock"

_log() { echo "[headscale] $*"; }
_err() { echo "[headscale] ERROR: $*" >&2; }

# The control socket. A unix socket path is capped near 104 bytes, so a deep state
# dir falls back to a per-user path under the runtime dir.
_socket() {
    local s="${DATA_DIR}/headscale.sock"
    [ "${#s}" -lt 100 ] || s="${XDG_RUNTIME_DIR:-/tmp}/valark-headscale-$(id -u).sock"
    echo "$s"
}

# The release file suffix for this host, and the tools/ platform dir.
_platform() {
    case "$(uname -s)-$(uname -m)" in
        Linux-aarch64|Linux-arm64) echo "linux-arm64 linux_arm64" ;;
        Linux-x86_64|Linux-amd64)  echo "linux-x86_64 linux_amd64" ;;
        Darwin-arm64)              echo "macos-arm64 darwin_arm64" ;;
        *) return 1 ;;
    esac
}

# Print the headscale program to run, copying it from the dev-stack mirror if needed.
_hs_bin() {
    if [ -n "${VALARK_HEADSCALE_BIN:-}" ]; then echo "$VALARK_HEADSCALE_BIN"; return 0; fi
    local plat rel src ver out tmp
    read -r plat rel <<< "$(_platform)" || true
    [ -n "$plat" ] || { _err "no headscale build for $(uname -s)-$(uname -m)"; return 1; }
    if [ -x "${TOOLS_DIR}/${plat}/headscale/headscale" ]; then echo "${TOOLS_DIR}/${plat}/headscale/headscale"; return 0; fi
    src=$(find "$DEVSTACK_DIR" -path '*/juanfont/headscale/*' -name "headscale_*_${rel}" 2>/dev/null | sort -V | tail -1)
    [ -n "$src" ] || { _err "headscale is not mirrored for ${plat} (developer stack: juanfont/headscale)"; return 1; }
    ver="${src##*/headscale_}"; ver="${ver%%_*}"
    out="${DATA_DIR}/bin/${ver}"
    if [ ! -x "${out}/headscale" ]; then
        # Copy beside it, then rename into place: never a truncated program that passes -x.
        mkdir -p "$out" || return 1
        tmp="${out}/.headscale.$$"
        if cp "$src" "$tmp" 2>/dev/null && chmod +x "$tmp" && mv -f "$tmp" "${out}/headscale"; then :; else
            rm -f "$tmp"; _err "could not copy ${src##*/}"; return 1
        fi
    fi
    echo "${out}/headscale"
}

# The URL clients log in to. Defaults to the LAN IP (always in the local CA's cert),
# or the bind address when bound to one address.
_server_url() {
    if [ -n "${VALARK_HEADSCALE_URL:-}" ]; then echo "${VALARK_HEADSCALE_URL%/}"; return; fi
    local h="$HS_BIND"
    case "$h" in 0.0.0.0|::|'') h="$(valark_lan_ip)"; [ -n "$h" ] || h=127.0.0.1 ;; esac
    case "$h" in *:*) h="[${h}]" ;; esac
    echo "https://${h}:${HS_PORT}"
}

_hostport() { case "$1" in *:*) echo "[$1]:$2" ;; *) echo "$1:$2" ;; esac; }

# Write config.yaml (atomically, mode 600). Regenerated every start, from env + TLS state.
write_config() {
    mkdir -p "$DATA_DIR" || return 1
    ensure_valark_tls >/dev/null 2>&1 || { _err "could not make the local TLS certificate (scripts/lib/tls.sh)"; return 1; }
    local url tmp derp_ip
    url="$(_server_url)"
    case "$url" in https://*) ;; *) _err "VALARK_HEADSCALE_URL must start with https:// (the built-in DERP relay needs TLS)"; return 1 ;; esac
    # The address clients reach the built-in DERP relay at: the LAN IP when bound to
    # every interface, else the bound IPv4 itself (none for an IPv6 bind).
    case "$HS_BIND" in
        0.0.0.0|::|'') derp_ip="$(valark_lan_ip)" ;;
        *:*) derp_ip="" ;;
        *) derp_ip="$HS_BIND" ;;
    esac
    tmp="${CONFIG}.tmp.$$"
    ( umask 077
      cat > "$tmp" <<EOF
# Written by scripts/services/headscale.sh on every start: edit .env, not this file.
server_url: ${url}
listen_addr: $(_hostport "$HS_BIND" "$HS_PORT")
metrics_listen_addr: 127.0.0.1:${HS_METRICS_PORT}
grpc_listen_addr: 127.0.0.1:${HS_GRPC_PORT}
grpc_allow_insecure: false
tls_cert_path: ${VALARK_TLS_CERT}
tls_key_path: ${VALARK_TLS_KEY}
noise:
  private_key_path: ${DATA_DIR}/noise_private.key
prefixes:
  v4: 100.64.0.0/10
  v6: fd7a:115c:a1e0::/48
  allocation: sequential
derp:
  server:
    enabled: true
    region_id: 999
    region_code: ark
    region_name: Val Ark
    verify_clients: true
    stun_listen_addr: $(_hostport "$HS_BIND" "$HS_STUN_PORT")
    private_key_path: ${DATA_DIR}/derp_server_private.key
    automatically_add_embedded_derp_region: true
$( [ -n "$derp_ip" ] && echo "    ipv4: ${derp_ip}" )
  urls: []
  paths: []
  auto_update_enabled: false
disable_check_updates: true
database:
  type: sqlite
  sqlite:
    path: ${DATA_DIR}/db.sqlite
    write_ahead_log: true
log:
  level: info
  format: text
policy:
  mode: database
dns:
  magic_dns: true
  base_domain: ${HS_DOMAIN}
  override_local_dns: false
  nameservers:
    global: []
unix_socket: $(_socket)
unix_socket_permission: "0700"
logtail:
  enabled: false
EOF
    ) && mv -f "$tmp" "$CONFIG" || { rm -f "$tmp"; _err "could not write ${CONFIG}"; return 1; }
}

_hs() { "$(_hs_bin)" -c "$CONFIG" "$@"; }

# The pid in headscale.pid, only while that process is still our headscale serve
# (the pid file outlives a reboot; a reused pid must never be stopped).
_our_pid() {
    local pid args
    pid="$({ tr -dc 0-9 < "$PID_FILE"; } 2>/dev/null)"
    [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null || return 1
    args="$(ps -o args= -p "$pid" 2>/dev/null)"
    case " $args " in *headscale*" serve "*) echo "$pid" ;; *) return 1 ;; esac
}
_is_running() { _our_pid >/dev/null; }

# Does the HTTPS port answer /health with a pass?
_healthy() {
    local h="$HS_BIND"
    case "$h" in 0.0.0.0|::|'') h=127.0.0.1 ;; esac
    case "$h" in *:*) h="[${h}]" ;; esac
    curl -fsS --max-time 3 --cacert "$(valark_tls_dir)/ca.crt" "https://${h}:${HS_PORT}/health" 2>/dev/null | grep -q '"pass"'
}

_port_taken() {
    local h="$HS_BIND"
    case "$h" in 0.0.0.0|::|'') h=127.0.0.1 ;; esac
    bash -c "exec 3<>/dev/tcp/${h}/${HS_PORT}" 2>/dev/null
}

cmd_start() {
    mkdir -p "$DATA_DIR" 2>/dev/null || true
    if command -v flock >/dev/null 2>&1; then
        exec 9>"$LOCK_FILE"
        flock -w 30 9 || { _err "another start is still running"; return 1; }
    fi
    if _is_running; then _log "already running (pid $(_our_pid))"; return 0; fi
    rm -f "$PID_FILE"
    command -v curl >/dev/null 2>&1 || { _err "curl is needed for the health check"; return 1; }
    if _port_taken; then _err "port ${HS_PORT} is already in use; set VALARK_HEADSCALE_PORT"; return 1; fi
    local bin; bin="$(_hs_bin)" || return 1
    write_config || return 1
    _log "starting on $(_server_url) (STUN udp ${HS_STUN_PORT})"
    (
        cd "$DATA_DIR" || exit 1
        # 8>&- 9>&- : never hand the loop's lock (or ours) to this detached daemon.
        HOME="$DATA_DIR" nohup "$bin" -c "$CONFIG" serve >>"$LOG_FILE" 2>&1 8>&- 9>&- </dev/null &
        echo $! > "$PID_FILE"
    )
    local i
    for i in $(seq 1 20); do
        _is_running || break
        _healthy && break
        sleep 1
    done
    _healthy && sleep 1
    if _is_running && _healthy; then
        _log "started (pid $(_our_pid))"
        _log "join a machine: $0 authkey   (prints the tailscale up command)"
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
        echo "headscale: running (pid $(_our_pid)) at $(_server_url)"
        case "$HS_BIND" in 127.*|::1|localhost) echo "  NOTE: bound to loopback (VALARK_BIND): other computers cannot reach it" ;; esac
        _healthy || echo "  WARNING: the process is up but /health does not answer"
        echo "  join:   $0 authkey"
        echo "  config: ${CONFIG}"
        echo "  log:    ${LOG_FILE}"
        return 0
    fi
    echo "headscale: stopped"
    return 1
}

# The numeric id of a user, creating the user if needed (headscale 0.26+ keys by id).
_user_id() {
    local name="$1" id
    id=$(_hs users list -o json 2>/dev/null | tr -d ' \n\t' | grep -o "{\"id\":[0-9]*,\"name\":\"${name}\"" | grep -o '[0-9][0-9]*' | head -1)
    if [ -z "$id" ]; then
        _hs users create "$name" >/dev/null 2>&1 || { _err "could not create user ${name}"; return 1; }
        id=$(_hs users list -o json 2>/dev/null | tr -d ' \n\t' | grep -o "{\"id\":[0-9]*,\"name\":\"${name}\"" | grep -o '[0-9][0-9]*' | head -1)
    fi
    [ -n "$id" ] || { _err "no id for user ${name}"; return 1; }
    echo "$id"
}

cmd_authkey() {
    _is_running || { _err "not running (start it first)"; return 1; }
    local user="${1:-$HS_USER}" id key
    printf '%s' "$user" | grep -qE '^[a-z0-9][a-z0-9._-]*$' || { _err "user names: lowercase letters, digits, . _ -"; return 1; }
    id="$(_user_id "$user")" || return 1
    key=$(_hs preauthkeys create --user "$id" --reusable --expiration "$HS_KEY_TTL" 2>/dev/null | tail -1 | tr -d '[:space:]')
    [ -n "$key" ] || { _err "could not create a key"; return 1; }
    echo "headscale: a reusable key for user '${user}', valid ${HS_KEY_TTL}:"
    echo "  ${key}"
    echo "On each machine, with the Ark's CA trusted (https://<ark>:${VALARK_HTTPS_PORT:-8443}/ca.crt) and the mirrored Tailscale installed:"
    echo "  sudo tailscale up --login-server $(_server_url) --auth-key ${key}"
}

case "${1:-status}" in
    start)   cmd_start ;;
    stop)    cmd_stop ;;
    restart) cmd_stop; cmd_start ;;
    status)  cmd_status ;;
    config)  write_config && echo "$CONFIG" ;;
    authkey) cmd_authkey "${2:-}" ;;
    nodes)   _is_running || { _err "not running"; exit 1; }; _hs nodes list ;;
    *) echo "Usage: $0 {start|stop|restart|status|config|authkey [user]|nodes}" >&2; exit 2 ;;
esac
