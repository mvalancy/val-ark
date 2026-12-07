#!/bin/bash
###############################################################################
# Val Ark - croc relay (LAN file transfer with no internet, #360)
#
# croc sends files between two computers: the sender gets a code phrase, the
# receiver types it, and the data is encrypted end to end. The two sides meet
# through a relay, by default a public one on the internet. This runs the relay
# on the Ark, so transfers keep working on a LAN that has no internet.
#
# Subcommands: start | stop | restart | status | creds
#
#   - Not a web app: nothing is proxied at /app/. croc's own TCP ports face the
#     LAN, like mail's and IRC's protocol ports: bound to VALARK_BIND (default
#     0.0.0.0; set VALARK_BIND=127.0.0.1 to keep it host-local).
#   - Bound to every interface by default (0.0.0.0): the LAN, and also Tailscale or a
#     public interface if the box has one; the relay password keeps strangers out.
#   - Ports: VALARK_CROC_PORTS (default 9009,9010,9011,9012,9013). The first is
#     the one clients name; the rest carry the transfers.
#   - A relay password is generated on first start and kept in
#     <state>/services/croc/credentials.txt (chmod 600); clients pass it with
#     --pass. The relay only ever sees end-to-end encrypted data; the password
#     keeps strangers on the LAN from using it as theirs. Override:
#     VALARK_CROC_PASS (letters, digits, '.', '_' and '-' only, so it pastes cleanly).
#   - The binary: VALARK_CROC_BIN, else tools/<platform>/croc/croc, else the
#     newest croc release for this platform in the developer-stack mirror
#     (<data root>/val-ark/dev-stack/.../schollz/croc/<version>/), unpacked once
#     into <state>/services/croc/bin/<version>/. Nothing is fetched.
#   - Enable it with VALARK_SERVICES="... croc" in .env: the loop then starts it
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
TOOLS_DIR="${TOOLS_DIR:-${PROJECT_ROOT}/tools}"
STATE_DIR="${STATE_DIR:-${PROJECT_ROOT}/state}"
DEVSTACK_DIR="${DEVSTACK_DIR:-${PROJECT_ROOT}/dev-stack}"

CROC_HOST="${VALARK_BIND:-0.0.0.0}"
CROC_PORTS="${VALARK_CROC_PORTS:-9009,9010,9011,9012,9013}"
CROC_PORT="${CROC_PORTS%%,*}"

DATA_DIR="${VALARK_CROC_DIR:-${STATE_DIR}/services/croc}"
PID_FILE="${DATA_DIR}/croc.pid"
LOG_FILE="${DATA_DIR}/croc.log"
CRED_FILE="${DATA_DIR}/credentials.txt"
LOCK_FILE="${DATA_DIR}/.lock"
PASS_RE='^[A-Za-z0-9._-]+$'

_log() { echo "[croc] $*"; }
_err() { echo "[croc] ERROR: $*" >&2; }

# The release file name croc uses for this host, and the tools/ platform dir.
_platform() {
    case "$(uname -s)-$(uname -m)" in
        Linux-aarch64|Linux-arm64) echo "linux-arm64 Linux-ARM64" ;;
        Linux-x86_64|Linux-amd64)  echo "linux-x86_64 Linux-64bit" ;;
        Darwin-arm64)              echo "macos-arm64 macOS-ARM64" ;;
        *) return 1 ;;
    esac
}

# Print the croc program to run, unpacking it from the dev-stack mirror if needed.
_croc_bin() {
    if [ -n "${VALARK_CROC_BIN:-}" ]; then echo "$VALARK_CROC_BIN"; return 0; fi
    local plat rel tgz ver out
    read -r plat rel <<< "$(_platform)" || { _err "no croc build for $(uname -s)-$(uname -m)"; return 1; }
    [ -n "$plat" ] || { _err "no croc build for $(uname -s)-$(uname -m)"; return 1; }
    if [ -x "${TOOLS_DIR}/${plat}/croc/croc" ]; then echo "${TOOLS_DIR}/${plat}/croc/croc"; return 0; fi
    tgz=$(find "$DEVSTACK_DIR" -path '*/schollz/croc/*' -name "croc_v*_${rel}.tar.gz" 2>/dev/null | sort -V | tail -1)
    [ -n "$tgz" ] || { _err "croc is not mirrored for ${plat} (developer stack: schollz/croc)"; return 1; }
    ver="${tgz##*/croc_}"; ver="${ver%%_*}"
    out="${DATA_DIR}/bin/${ver}"
    if [ ! -x "${out}/croc" ]; then
        # Unpack beside it, then rename into place: a kill mid-extract never leaves a
        # truncated program that passes -x.
        local tmp="${out}.tmp.$$"
        rm -rf "$tmp"; mkdir -p "$tmp" || return 1
        if tar -xzf "$tgz" -C "$tmp" croc 2>/dev/null && chmod +x "${tmp}/croc" 2>/dev/null; then
            mkdir -p "$out" && mv -f "${tmp}/croc" "${out}/croc"
            rm -rf "$tmp"
        else
            rm -rf "$tmp"; _err "could not unpack ${tgz##*/}"; return 1
        fi
    fi
    echo "${out}/croc"
}

_gen_secret() {
    if command -v openssl >/dev/null 2>&1; then
        openssl rand -base64 18 2>/dev/null | tr -dc 'A-Za-z0-9' | head -c 20
    else
        LC_ALL=C tr -dc 'A-Za-z0-9' < /dev/urandom 2>/dev/null | head -c 20
    fi
}

_ensure_credentials() {
    mkdir -p "$DATA_DIR" 2>/dev/null || true
    local saved=""
    [ -f "$CRED_FILE" ] && saved=$(sed -n "s/^CROC_PASS_SAVED='\([A-Za-z0-9._-]*\)'$/\1/p" "$CRED_FILE" | head -1)
    if [ -n "${VALARK_CROC_PASS:-}" ] && ! printf '%s' "$VALARK_CROC_PASS" | grep -qE "$PASS_RE"; then
        _err "VALARK_CROC_PASS may only use letters, digits, '.', '_' and '-'"; return 1
    fi
    CROC_PASS="${VALARK_CROC_PASS:-${saved:-$(_gen_secret)}}"
    [ -n "$CROC_PASS" ] || { _err "could not make a relay password"; return 1; }
    if [ "$CROC_PASS" != "$saved" ]; then
        ( umask 077
          { echo "# Val Ark croc relay password - clients add: --pass <this>"
            echo "CROC_PASS_SAVED='${CROC_PASS}'"; } > "$CRED_FILE" )
    fi
    chmod 600 "$CRED_FILE" 2>/dev/null || true
    if [ -n "$(find "$CRED_FILE" -perm /0077 2>/dev/null)" ]; then
        _log "WARNING: ${CRED_FILE} is world-accessible (this filesystem ignores chmod); keep the state tree off NFS exports."
    fi
}

# The pid in croc.pid, only if that process is still our relay. The pid file lives on
# the state disk and outlives a reboot, so a bare kill -0 could match (and stop) some
# unrelated process that reused the number.
_our_pid() {
    local pid args
    pid="$({ tr -dc 0-9 < "$PID_FILE"; } 2>/dev/null)"
    [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null || return 1
    args="$(ps -o args= -p "$pid" 2>/dev/null)"
    case " $args " in *croc*" relay "*) echo "$pid" ;; *) return 1 ;; esac
}
_is_running() { _our_pid >/dev/null; }

# Is the first relay port accepting connections? (bash /dev/tcp: no extra tools;
# stock macOS has no `timeout`, and a local connect answers at once without one.)
_port_open() {
    local h="$CROC_HOST"
    case "$h" in 0.0.0.0|::|'') h=127.0.0.1 ;; esac
    if command -v timeout >/dev/null 2>&1; then
        timeout 2 bash -c "exec 3<>/dev/tcp/${h}/${CROC_PORT}" 2>/dev/null
    else
        bash -c "exec 3<>/dev/tcp/${h}/${CROC_PORT}" 2>/dev/null
    fi
}

# The address a LAN client should name (IPv6 in brackets, as croc wants it).
_address() {
    local a
    case "$CROC_HOST" in
        0.0.0.0|::|'') a="$(valark_box_host)"; [ "$a" = localhost ] && a="<this box's address>" ;;
        *) a="$CROC_HOST" ;;
    esac
    case "$a" in *:*) a="[${a}]" ;; esac
    echo "$a"
}

# What clients type (Linux/macOS; on Windows put --pass <password> after --relay).
_client_send() { echo "CROC_PASS=$1 croc --relay $(_address):${CROC_PORT} send <file>"; }

cmd_start() {
    mkdir -p "$DATA_DIR" 2>/dev/null || true
    # One start at a time (the loop and a manual start can overlap): without this both
    # see "not running", both launch, and the loser can overwrite croc.pid. flock is not
    # on stock macOS; there the loop is the only starter in practice.
    if command -v flock >/dev/null 2>&1; then
        exec 9>"$LOCK_FILE"
        flock -w 30 9 || { _err "another start is still running"; return 1; }
    fi
    if _is_running; then _log "already running (pid $(_our_pid))"; return 0; fi
    rm -f "$PID_FILE"
    if _port_open; then
        _err "port ${CROC_PORT} is already in use on ${CROC_HOST}; set VALARK_CROC_PORTS"; return 1
    fi
    local bin; bin="$(_croc_bin)" || return 1
    _ensure_credentials || return 1
    local host="$CROC_HOST"
    _log "starting relay on ${CROC_HOST} ports ${CROC_PORTS}"
    # 8>&- : never hand the loop's lock fd to this detached daemon (see gotchas.md).
    # The password goes in through the environment, not argv, so ps does not show it.
    (
        cd "$DATA_DIR" || exit 1
        CROC_PASS="$CROC_PASS" CROC_NO_UPDATE_CHECK=1 HOME="$DATA_DIR" \
            nohup "$bin" relay --host "$host" --ports "$CROC_PORTS" >>"$LOG_FILE" 2>&1 8>&- 9>&- </dev/null &
        echo $! > "$PID_FILE"
    )
    local i
    for i in 1 2 3 4 5 6 7 8 9 10; do
        _is_running && _port_open && break
        _is_running || break
        sleep 1
    done
    # croc opens its ports one by one and exits if a later one is taken, so look
    # again a moment after the first port answers.
    _is_running && _port_open && sleep 1
    if _is_running && _port_open; then
        _log "started (pid $(_our_pid))"
        _log "send:    $(_client_send '<password>')"
        _log "password: in ${CRED_FILE} (or: $0 creds)"
        return 0
    fi
    _err "failed to start; see $LOG_FILE"
    cmd_stop >/dev/null 2>&1
    return 1
}

cmd_stop() {
    local pid i
    if ! pid="$(_our_pid)"; then _log "not running"; rm -f "$PID_FILE"; return 0; fi
    _log "stopping (pid $pid)"
    kill "$pid" 2>/dev/null
    for i in 1 2 3 4 5; do kill -0 "$pid" 2>/dev/null || break; sleep 1; done
    kill -0 "$pid" 2>/dev/null && kill -9 "$pid" 2>/dev/null
    rm -f "$PID_FILE"
    _log "stopped"
}

cmd_status() {
    if _is_running; then
        echo "croc: running (pid $(_our_pid)) on ${CROC_HOST} ports ${CROC_PORTS}"
        case "$CROC_HOST" in 127.*|::1|localhost) echo "  NOTE: bound to loopback (VALARK_BIND): other computers cannot reach it" ;; esac
        echo "  clients: $(_client_send '<password>')"
        echo "  password: ${CRED_FILE}"
        echo "  log:      ${LOG_FILE}"
        return 0
    fi
    echo "croc: stopped"
    return 1
}

cmd_creds() {
    _ensure_credentials || return 1
    echo "croc relay: $(_address):${CROC_PORT} (ports ${CROC_PORTS})"
    echo "  password: ${CROC_PASS}"
    echo "  send:     $(_client_send "$CROC_PASS")"
    echo "  receive:  CROC_PASS=${CROC_PASS} CROC_SECRET='<code phrase>' croc --relay $(_address):${CROC_PORT}"
    echo "  Windows:  croc --relay $(_address):${CROC_PORT} --pass ${CROC_PASS} send <file>  /  ... --pass ${CROC_PASS} <code phrase>"
}

case "${1:-status}" in
    start)   cmd_start ;;
    stop)    cmd_stop ;;
    restart) cmd_stop; cmd_start ;;
    status)  cmd_status ;;
    creds)   cmd_creds ;;
    *) echo "Usage: $0 {start|stop|restart|status|creds}" >&2; exit 2 ;;
esac
