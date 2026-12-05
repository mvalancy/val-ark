#!/bin/bash
###############################################################################
# Val Ark - Run Service: Git forge (Gitea, #346)
#
# Runs the mirrored Gitea binary on the Val Ark HOST so the LAN gets git hosting,
# issues, pull requests, wikis and the built-in package registries, reverse-proxied
# by server.js at /app/gitea/.
#
#   gitea.sh start                    # write app.ini, start Gitea (idempotent)
#   gitea.sh stop | restart | status
#   gitea.sh config                   # write/repair app.ini only (prints its path)
#   gitea.sh adduser <name> [pass]    # create a login; the FIRST one is the site admin
#   gitea.sh import [--bundles DIR]   # import the mirrored source bundles, read-only (#387)
#
# POSTURE
#   - Always binds 127.0.0.1, whatever VALARK_BIND says (#317): the LAN reaches it only
#     through the Val Ark proxy, which sandboxes user content (raw files, attachments,
#     release downloads, packages) and applies the read-wall. SSH is off (HTTP clone).
#   - ROOT_URL carries the /app/gitea/ sub-path; the proxy strips that prefix before
#     forwarding (Gitea serves at its root and only prefixes the links it generates).
#   - SQLite under STATE_DIR/services/gitea; no database server.
#   - Self-registration is OFF. Logins are made by the host: `gitea.sh adduser`, which
#     the admin-only POST /api/service/adduser (the Community page's "Create a login"
#     form) also runs. The first login created is the site administrator.
#   - Offline: OFFLINE_MODE (no CDN assets; it also turns Gravatar and federated
#     avatars off, settings that now live in the admin panel, not app.ini), no mailer,
#     no update checker, no federation, Actions off (runners need the internet).
#   - app.ini is regenerated on every start from the settings below plus the secrets in
#     secrets.env (generated once, chmod 600), so the enforced keys can't drift.
#
# Knobs (.env): VALARK_GITEA_PORT (3300), VALARK_GITEA_ROOT_URL (the origin people use,
# e.g. http://ark.example:3000; the /app/gitea/ path is always appended; default: the
# box's <name>.local while it is announced, else its LAN IP, on VALARK_WEB_PORT. Pages
# follow the browser's Host; ROOT_URL is what webhooks, push hints and other links made
# outside a browser request use),
# VALARK_GITEA_REQUIRE_SIGNIN (0: anyone on the LAN may browse public repos),
# VALARK_GITEA_EMAIL_DOMAIN (valark.lan: placeholder addresses for adduser).
###############################################################################

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$(dirname "$SELF_DIR")")"
if [ -f "${PROJECT_ROOT}/scripts/lib/valark-env.sh" ]; then
    # shellcheck source=../lib/valark-env.sh
    . "${PROJECT_ROOT}/scripts/lib/valark-env.sh"
fi
TOOLS_DIR="${TOOLS_DIR:-${PROJECT_ROOT}/tools}"
STATE_DIR="${STATE_DIR:-${PROJECT_ROOT}/state}"

# --- Configuration ------------------------------------------------------------
GITEA_PORT="${VALARK_GITEA_PORT:-3300}"     # fixed localhost port for the reverse proxy
WEB_BIND="127.0.0.1"                        # loopback only, never VALARK_BIND (#317)
PUBLIC_PATH="/app/gitea/"                   # reverse-proxy mount point (server.js APP_SERVICES)

DATA_DIR="${STATE_DIR}/services/gitea"
INI="${DATA_DIR}/custom/conf/app.ini"
SECRETS="${DATA_DIR}/secrets.env"
PID_FILE="${DATA_DIR}/gitea.pid"
LOG_FILE="${DATA_DIR}/gitea.log"
ADMIN_MARK="${DATA_DIR}/.admin-created"

_log() { echo "[gitea] $*"; }
_err() { echo "[gitea] ERROR: $*" >&2; }
_truthy() { case "${1:-}" in 1|[Tt]rue|[Yy]es|[Oo]n) return 0 ;; esac; return 1; }

# The origin people browse the Ark at (no path). Anything after the host is dropped:
# Gitea must always live at /app/gitea/ because that is where the proxy mounts it.
# The box's own address, the way server.js boxAddress() picks it: <label>.local while
# state/mdns.json says our name is announced, else the first private LAN IPv4, else
# localhost. Used only when VALARK_GITEA_ROOT_URL is unset.
_box_host() {
    local m="${STATE_DIR}/mdns.json" st label ip
    if [ -f "$m" ]; then
        st=$(sed -n 's/.*"state":"\([a-z]*\)".*/\1/p' "$m" | head -1)
        label=$(sed -n 's/.*"label":"\([A-Za-z0-9-]*\)".*/\1/p' "$m" | head -1)
        case "$st" in published|native) [ -n "$label" ] && { echo "${label}.local"; return; } ;; esac
    fi
    # The default route's source address (no packet is sent) when it leaves through a LAN
    # interface, else the first private address on one. Same exclusions as lib/mdns.sh
    # (SKIP_IFACE_RE) and server.js lanIp(): never a tunnel/VPN/container/bridge address.
    local skip='^(tailscale|ts|utun|wg|tun|zt|docker|br-|veth|virbr|lo)' priv='^(10\.|192\.168\.|172\.(1[6-9]|2[0-9]|3[01])\.)' dev line
    line=$(ip -4 route get 192.0.2.1 2>/dev/null | head -1)
    dev=$(printf '%s' "$line" | sed -n 's/.* dev \([^ ]*\).*/\1/p')
    ip=$(printf '%s' "$line" | sed -n 's/.* src \([0-9.]*\).*/\1/p')
    if [ -z "$ip" ] || [ -z "$dev" ] || printf '%s' "$dev" | grep -qE "$skip" || ! printf '%s' "$ip" | grep -qE "$priv"; then
        ip=$(ip -4 -o addr show scope global 2>/dev/null | awk '{sub(/\/.*/, "", $4); sub(/@.*/, "", $2); print $2, $4}' \
            | while read -r dev a; do
                printf '%s' "$dev" | grep -qE "$skip" && continue
                printf '%s' "$a" | grep -qE "$priv" && { echo "$a"; break; }
              done)
    fi
    echo "${ip:-localhost}"
}
_root_url() {
    local def="http://$(_box_host):${VALARK_WEB_PORT:-3000}"
    local o="${VALARK_GITEA_ROOT_URL:-$def}"
    case "$o" in http://*|https://*) ;; *) o="http://${o}" ;; esac
    o=$(printf '%s' "$o" | head -1 | sed -E 's#^(https?://[^/?#]+).*#\1#')
    # Only a plain scheme://host[:port] may reach app.ini (no spaces, no injected lines).
    printf '%s' "$o" | grep -qE '^https?://([A-Za-z0-9.-]+|\[[0-9A-Fa-f:.]+\])(:[0-9]{1,5})?$' \
        || o="$def"
    printf '%s%s' "$o" "$PUBLIC_PATH"
}
_root_host() { _root_url | sed -E 's#^https?://(\[[^]]*\]|[^:/]+).*#\1#'; }

_gitea_bin() {
    local sub bin="gitea"
    case "$(uname -s)/$(uname -m)" in
        Linux/aarch64|Linux/arm64) sub="linux-arm64" ;;
        Linux/*)                   sub="linux-x86_64" ;;
        Darwin/*)                  sub="macos-arm64" ;;
        *)                         sub="windows-x64"; bin="gitea.exe" ;;
    esac
    echo "${TOOLS_DIR}/${sub}/gitea/${bin}"
}

_rand() {   # _rand N -> N URL-safe random characters
    local n="${1:-32}" s=""
    if command -v openssl >/dev/null 2>&1; then
        s=$(openssl rand -base64 $((n * 2)) 2>/dev/null | tr -dc 'A-Za-z0-9' | head -c "$n")
    fi
    [ "${#s}" -ge "$n" ] || s=$(LC_ALL=C tr -dc 'A-Za-z0-9' < /dev/urandom 2>/dev/null | head -c "$n")
    printf '%s' "$s"
}
_jwt_secret() {   # base64url (no padding) of 32 random bytes: the shape Gitea decodes
    if command -v openssl >/dev/null 2>&1; then
        openssl rand 32 2>/dev/null | openssl base64 -A 2>/dev/null | tr '+/' '-_' | tr -d '='
    else
        head -c 32 /dev/urandom | base64 | tr -d '\n' | tr '+/' '-_' | tr -d '='
    fi
}

_ensure_secrets() {
    mkdir -p "$DATA_DIR" 2>/dev/null || true
    # shellcheck disable=SC1090
    [ -f "$SECRETS" ] && . "$SECRETS"
    if [ -z "${GITEA_SECRET_KEY:-}" ] || [ -z "${GITEA_INTERNAL_TOKEN:-}" ] \
       || [ -z "${GITEA_JWT_SECRET:-}" ] || [ -z "${GITEA_LFS_JWT_SECRET:-}" ]; then
        GITEA_SECRET_KEY="${GITEA_SECRET_KEY:-$(_rand 64)}"
        GITEA_INTERNAL_TOKEN="${GITEA_INTERNAL_TOKEN:-$(_rand 96)}"
        GITEA_JWT_SECRET="${GITEA_JWT_SECRET:-$(_jwt_secret)}"
        GITEA_LFS_JWT_SECRET="${GITEA_LFS_JWT_SECRET:-$(_jwt_secret)}"
        ( umask 077
          { echo "# Val Ark Gitea secrets - generated $(date). Keep private; never NFS-export."
            echo "GITEA_SECRET_KEY='${GITEA_SECRET_KEY}'"
            echo "GITEA_INTERNAL_TOKEN='${GITEA_INTERNAL_TOKEN}'"
            echo "GITEA_JWT_SECRET='${GITEA_JWT_SECRET}'"
            echo "GITEA_LFS_JWT_SECRET='${GITEA_LFS_JWT_SECRET}'"
          } > "$SECRETS" )
    fi
    chmod 600 "$SECRETS" 2>/dev/null || true
    if [ -n "$(find "$SECRETS" -perm /0077 2>/dev/null)" ]; then
        _log "WARNING: ${SECRETS} is world-accessible (this filesystem ignores chmod - likely NTFS/FUSE). Do NOT NFS-export the state tree."
    fi
}

# Write app.ini (atomically, mode 600: it carries the secrets).
write_config() {
    _ensure_secrets
    mkdir -p "$(dirname "$INI")" "${DATA_DIR}/data" "${DATA_DIR}/repositories" "${DATA_DIR}/log" 2>/dev/null || true
    # gitea.db holds the password hashes and sessions; repos may be private.
    chmod 700 "$DATA_DIR" 2>/dev/null || true
    local signin=false; _truthy "${VALARK_GITEA_REQUIRE_SIGNIN:-0}" && signin=true
    local tmp="${INI}.tmp.$$"
    ( umask 077
      cat > "$tmp" <<EOF
; Generated by scripts/services/gitea.sh on every start - edit the script or .env, not this file.
APP_NAME = Val Ark Git
RUN_USER = $(id -un)
RUN_MODE = prod
WORK_PATH = ${DATA_DIR}

[server]
PROTOCOL = http
HTTP_ADDR = ${WEB_BIND}
HTTP_PORT = ${GITEA_PORT}
ROOT_URL = $(_root_url)
; Absolute links follow the Host the browser used (the proxy passes it through).
PUBLIC_URL_DETECTION = auto
DOMAIN = $(_root_host)
DISABLE_SSH = true
START_SSH_SERVER = false
OFFLINE_MODE = true
APP_DATA_PATH = ${DATA_DIR}/data
LFS_START_SERVER = true
LFS_JWT_SECRET = ${GITEA_LFS_JWT_SECRET}
LANDING_PAGE = explore

[database]
DB_TYPE = sqlite3
PATH = ${DATA_DIR}/data/gitea.db

[repository]
ROOT = ${DATA_DIR}/repositories

[security]
INSTALL_LOCK = true
REVERSE_PROXY_TRUSTED_PROXIES = 127.0.0.0/8,::1/128
SECRET_KEY = ${GITEA_SECRET_KEY}
INTERNAL_TOKEN = ${GITEA_INTERNAL_TOKEN}

[oauth2]
JWT_SECRET = ${GITEA_JWT_SECRET}

[service]
DISABLE_REGISTRATION = true
; The Val Ark proxy strips X-WEBAUTH-USER and sets X-Forwarded-For itself; header auth stays off.
ENABLE_REVERSE_PROXY_AUTHENTICATION = false
ENABLE_REVERSE_PROXY_AUTHENTICATION_API = false
ENABLE_REVERSE_PROXY_AUTO_REGISTRATION = false
SHOW_REGISTRATION_BUTTON = false
ALLOW_ONLY_EXTERNAL_REGISTRATION = false
REQUIRE_SIGNIN_VIEW = ${signin}
ENABLE_NOTIFY_MAIL = false
DEFAULT_KEEP_EMAIL_PRIVATE = true
NO_REPLY_ADDRESS = noreply.$(_root_host)

[openid]
ENABLE_OPENID_SIGNIN = false
ENABLE_OPENID_SIGNUP = false

[mailer]
ENABLED = false

[cron.update_checker]
ENABLED = false

[federation]
ENABLED = false

[actions]
ENABLED = false

[packages]
ENABLED = true

[log]
MODE = file
LEVEL = Info
ROOT_PATH = ${DATA_DIR}/log
EOF
    ) || { rm -f "$tmp"; _err "could not write ${INI}"; return 1; }
    mv -f "$tmp" "$INI" && chmod 600 "$INI" 2>/dev/null
    return 0
}

_is_running() {
    [ -f "$PID_FILE" ] || return 1
    local pid; pid="$(cat "$PID_FILE" 2>/dev/null)"
    [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null
}

_need_bin() {
    BIN="$(_gitea_bin)"
    [ -f "$BIN" ] && [ ! -x "$BIN" ] && chmod +x "$BIN" 2>/dev/null
    if [ ! -x "$BIN" ]; then
        _err "Gitea binary not found/executable: $BIN"
        _err "Mirror it first:  scripts/tools/gitea.sh"
        return 1
    fi
    if [ "$(id -u)" = 0 ]; then
        _err "Gitea refuses to run as root; run Val Ark as its normal user."
        return 1
    fi
}

cmd_start() {
    if _is_running; then _log "already running (pid $(cat "$PID_FILE"))"; return 0; fi
    _need_bin || return 1
    command -v git >/dev/null 2>&1 || { _err "Gitea needs git on the host (apt install git)"; return 1; }
    write_config || return 1
    _log "starting Gitea on ${WEB_BIND}:${GITEA_PORT} (proxy ${PUBLIC_PATH}, ROOT_URL $(_root_url))"
    # 8>&-: never inherit the loop's run_locked loop.lock fd (fd 8) into this detached
    # daemon - a shared fd holds the flock forever and deadlocks every later cycle.
    (
        cd "$DATA_DIR" || exit 1
        GITEA_WORK_DIR="$DATA_DIR" GITEA_CUSTOM="${DATA_DIR}/custom" \
            nohup "$BIN" web --config "$INI" --work-path "$DATA_DIR" >>"$LOG_FILE" 2>&1 8>&- &
        echo $! > "$PID_FILE"
    )
    local i
    for i in $(seq 1 30); do
        _is_running || break
        if ! command -v curl >/dev/null 2>&1 \
           || curl -fsS -o /dev/null --max-time 2 "http://${WEB_BIND}:${GITEA_PORT}/api/healthz" 2>/dev/null; then
            _log "started (pid $(cat "$PID_FILE")) - LAN: ${PUBLIC_PATH} on the Val Ark web port"
            [ -f "$ADMIN_MARK" ] || _log "no admin yet: create the first login (it becomes the site admin): $0 adduser <name>"
            return 0
        fi
        sleep 1
    done
    _err "failed to start; see $LOG_FILE"
    return 1
}

cmd_stop() {
    if ! _is_running; then _log "not running"; rm -f "$PID_FILE"; return 0; fi
    local pid; pid="$(cat "$PID_FILE")"
    _log "stopping (pid $pid)"
    kill "$pid" 2>/dev/null
    local i; for i in 1 2 3 4 5 6 7 8 9 10; do kill -0 "$pid" 2>/dev/null || break; sleep 1; done
    kill -0 "$pid" 2>/dev/null && kill -9 "$pid" 2>/dev/null
    rm -f "$PID_FILE"
    _log "stopped"
}

cmd_status() {
    if _is_running; then
        echo "gitea: running (pid $(cat "$PID_FILE")) on ${WEB_BIND}:${GITEA_PORT} (proxied at ${PUBLIC_PATH})"
        echo "  root url: $(_root_url)"
        echo "  data:     ${DATA_DIR}"
        echo "  log:      ${LOG_FILE}"
        return 0
    fi
    echo "gitea: stopped"
    return 1
}

# adduser NAME [PASSWORD]: the first login created becomes the site admin. With no
# password, Gitea generates one (--random-password, so it never sits in an argv) and it is
# printed once; the person must change it at first sign-in. A password the host types is
# passed on Gitea's argv for the moment the command runs, as chat.sh/mail.sh do (Gitea has
# no stdin option for it).
cmd_adduser() {
    local name="${1:-}" pass="${2:-}" must=false admin=() role="user" pwarg out gen=""
    [ -n "$name" ] || { echo "usage: gitea.sh adduser <name> [password]" >&2; return 2; }
    printf '%s' "$name" | grep -qE '^[A-Za-z0-9._-]{1,32}$' || { _err "invalid username"; return 2; }
    _need_bin || return 1
    write_config || return 1
    if [ -n "$pass" ]; then pwarg=(--password "$pass"); else pwarg=(--random-password); must=true; fi
    [ -f "$ADMIN_MARK" ] || { admin=(--admin); role="site admin"; }
    # Create/upgrade the SQLite schema first (idempotent): `admin user create` needs it.
    "$BIN" migrate --config "$INI" --work-path "$DATA_DIR" >>"$LOG_FILE" 2>&1 \
        || { _err "could not initialise the database (see $LOG_FILE)"; return 1; }
    # The output carries a generated password: keep it out of the log file.
    if ! out=$("$BIN" admin user create --config "$INI" --work-path "$DATA_DIR" \
            --username "$name" "${pwarg[@]}" \
            --email "${name}@${VALARK_GITEA_EMAIL_DOMAIN:-valark.lan}" \
            --must-change-password="$must" "${admin[@]}" 2>&1); then
        printf '%s\n' "$out" | grep -vi 'password is' >> "$LOG_FILE"
        _err "could not create '${name}' (already exists? see $LOG_FILE)"
        return 1
    fi
    [ "$role" = "site admin" ] && : > "$ADMIN_MARK"
    if [ "$must" = true ]; then
        gen=$(printf '%s\n' "$out" | sed -n "s/.*generated random password is '\(.*\)'.*/\1/p" | head -1)
        if [ -z "$gen" ]; then
            _err "'${name}' was created but Gitea did not report its password; set one: ${BIN} admin user change-password --config ${INI} -u ${name} -p <new>"
            return 1
        fi
        _log "gitea ${role} '${name}' created - temporary password: ${gen} (change it at first sign-in at ${PUBLIC_PATH})"
    else
        _log "gitea ${role} '${name}' created - sign in at ${PUBLIC_PATH}"
    fi
}

# --- import the mirrored source bundles as read-only repos (#387) ---------------------------
# A dedicated bot account (no password, no web sign-in) owns the `mirror` organisation and the
# repos it holds. Its API token is made once with Gitea's own CLI and kept in import.token
# (mode 600, never printed, never on a command line); scripts/lib/gitea_import.py reads it.
IMPORT_USER="${VALARK_GITEA_IMPORT_USER:-valark-import}"
IMPORT_TOKEN="${DATA_DIR}/import.token"
IMPORT_TOKEN_NAME="valark-bundle-import"

# _import_user_type: 0 the account exists and is a bot, 1 no such account, 2 it exists and is
# NOT a bot (a person's login: never mint a token for it), 3 Gitea could not list accounts.
_import_user_type() {
    local out line
    out=$("$BIN" admin user list --config "$INI" --work-path "$DATA_DIR" 2>>"$LOG_FILE") || return 3
    # Columns (tabwriter, space padded): ID Username Email IsActive IsAdmin 2FA Type
    line=$(printf '%s\n' "$out" | awk -v u="$IMPORT_USER" 'NR > 1 && tolower($2) == tolower(u)')
    [ -n "$line" ] || return 1
    [ "$(printf '%s' "$line" | awk '{print $NF}')" = "Bot" ] && return 0
    return 2
}

# _mint NAME: print a new token for the import account (stdout only; nothing logged).
_mint() {
    "$BIN" admin user generate-access-token --config "$INI" --work-path "$DATA_DIR" \
        --username "$IMPORT_USER" --token-name "$1" \
        --scopes "write:organization,write:repository" --raw 2>"$2" | tail -1 | tr -d '[:space:]'
}

# _import_token [force]: make import.token once (force: again, after Gitea rejected it).
_import_token() {
    [ "${1:-}" != force ] && [ -s "$IMPORT_TOKEN" ] && return 0
    _need_bin || return 1
    write_config || return 1
    printf '%s' "$IMPORT_USER" | grep -qE '^[A-Za-z0-9._-]{1,32}$' || { _err "invalid VALARK_GITEA_IMPORT_USER"; return 1; }
    local out tok name="$IMPORT_TOKEN_NAME" errf="${DATA_DIR}/.mint.err" rc=0
    _import_user_type || rc=$?
    case "$rc" in
        0) ;;
        1) if ! out=$("$BIN" admin user create --config "$INI" --work-path "$DATA_DIR" \
                    --username "$IMPORT_USER" --user-type bot \
                    --email "${IMPORT_USER}@${VALARK_GITEA_EMAIL_DOMAIN:-valark.lan}" 2>&1); then
               printf '%s\n' "$out" >> "$LOG_FILE"
               _err "could not create the import account '${IMPORT_USER}' (see $LOG_FILE)"; return 1
           fi ;;
        2) _err "the Gitea account '${IMPORT_USER}' exists and is not a bot account; no token is made for it."
           _err "Set VALARK_GITEA_IMPORT_USER to another name in .env."; return 1 ;;
        *) _err "could not list the Gitea accounts (see $LOG_FILE)"; return 1 ;;
    esac
    rm -f "$IMPORT_TOKEN"
    # --raw prints only the token: it goes straight into the file, never to the terminal or log.
    tok=$(_mint "$name" "$errf")
    if [ -z "$tok" ] && grep -q 'has been used already' "$errf" 2>/dev/null; then
        # Gitea 28.4 has no command to delete a token, and its API wants a password for that,
        # which a bot does not have: keep the old one, use a dated name, and say how to remove it.
        _log "WARNING: an older token '${name}' of '${IMPORT_USER}' still exists. A site admin can delete it:"
        _log "  curl -u <admin> -X DELETE http://127.0.0.1:${GITEA_PORT}/api/v1/users/${IMPORT_USER}/tokens/${name}"
        name="${IMPORT_TOKEN_NAME}-$(date +%s)"
        tok=$(_mint "$name" "$errf")
    fi
    grep -v '[0-9a-f]\{40\}' "$errf" >> "$LOG_FILE" 2>/dev/null; rm -f "$errf"
    printf '%s' "$tok" | grep -qE '^[0-9a-f]{40}$' || { _err "could not make the import token (see $LOG_FILE)"; return 1; }
    ( umask 077; printf '%s\n' "$tok" > "${IMPORT_TOKEN}.tmp" ) && mv -f "${IMPORT_TOKEN}.tmp" "$IMPORT_TOKEN" \
        && chmod 600 "$IMPORT_TOKEN" 2>/dev/null
    _log "made the import token '${name}' for '${IMPORT_USER}' (kept in ${IMPORT_TOKEN}, mode 600)"
}

# import [--bundles DIR] [--org NAME] [--max N] [--time-budget S]: see scripts/lib/gitea_import.py.
# The Ark's reserve (valark_reserve_bytes) goes along, so an import never eats into it.
_run_import() {   # _IMPORT_TIMEOUT: the time this run may use (less, for the rerun after a re-mint)
    VALARK_STATE_DIR="$STATE_DIR" VALARK_GITEA_PORT="$GITEA_PORT" VALARK_GITEA_IMPORT_TOKEN_FILE="$IMPORT_TOKEN" \
        VALARK_GITEA_IMPORT_USER="$IMPORT_USER" VALARK_GITEA_IMPORT_RESERVE_BYTES="${_RESERVE:-0}" \
        VALARK_GITEA_IMPORT_TIMEOUT="$_IMPORT_TIMEOUT" \
        python3 "${PROJECT_ROOT}/scripts/lib/gitea_import.py" run "$@"
}
cmd_import() {
    if ! _is_running; then _log "import skipped: Gitea is not running ($0 start)"; return 0; fi
    command -v python3 >/dev/null 2>&1 || { _log "import skipped: python3 not found"; return 0; }
    _import_token || return 1
    _RESERVE="${VALARK_GITEA_IMPORT_RESERVE_BYTES:-}"
    if [ -z "$_RESERVE" ] && command -v valark_reserve_bytes >/dev/null 2>&1; then _RESERVE=$(valark_reserve_bytes 2>/dev/null); fi
    local rc=0 limit="${VALARK_GITEA_IMPORT_TIMEOUT:-1800}" t0="$SECONDS" left
    case "$limit" in ''|*[!0-9]*) limit=1800 ;; esac
    _IMPORT_TIMEOUT="$limit"
    _run_import "$@" || rc=$?
    if [ "$rc" = 77 ]; then   # Gitea rejected the token (revoked, or the database was reset)
        _log "Gitea rejected the import token; making a new one"
        _import_token force || return 1
        # The rerun gets only what is left inside the caller's limit (the loop's `timeout`).
        left=$(( limit - (SECONDS - t0) - 5 ))
        if [ "$left" -lt 120 ]; then _log "no time left for a second run; the next cycle imports"; return 3; fi
        _IMPORT_TIMEOUT="$left"
        rc=0; _run_import "$@" || rc=$?
    fi
    return "$rc"
}

case "${1:-status}" in
    start)   cmd_start ;;
    stop)    cmd_stop ;;
    restart) cmd_stop; cmd_start ;;
    status)  cmd_status ;;
    config)  write_config && echo "$INI" ;;
    adduser) shift; cmd_adduser "$@" ;;
    import)  shift; cmd_import "$@" ;;
    *) echo "Usage: $0 {start|stop|restart|status|config|adduser <name> [pass]|import [--bundles DIR]}" >&2; exit 2 ;;
esac
