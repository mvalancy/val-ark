#!/bin/bash
###############################################################################
# Val Ark - package cooldown for installs done at serve time (#497).
#
# Policy: never install a package version younger than 48h (SECURITY.md "Dependency policy").
# Sourced by scripts/services/{chat,forum}.sh. Pure bash + date; no network.
#
#   . scripts/lib/pkg-cooldown.sh
#   valark_cooldown_hours            -> effective hours (48 unless overridden)
#   valark_cooldown_before           -> ISO timestamp now-48h, "" when opted out
#   valark_npm_install [npm args..]  -> run in the cwd: `npm ci` when package-lock.json (or
#                                       npm-shrinkwrap.json) exists and in sync, else
#                                       `npm install --before=<48h ago> args..`
#   valark_npm_install_new [args..]  -> `npm install --before=.. args..` (adds/updates a package)
#
# Overrides: VALARK_PKG_COOLDOWN_HOURS=<n> raises or lowers the window (default 48). 0 is
# refused (the 48h default is used, with a warning) unless VALARK_PKG_COOLDOWN_OPTOUT=1 is also
# set, so a typo or stray 0 can never switch the gate off. The opt-out is logged loudly.
# A lockfile pins exact versions published by the project; `npm ci` honours it. `--before` only
# governs what npm RESOLVES, so with a lockfile the cooldown is the publisher's responsibility
# (tests/test-package-age.sh enforces it for this repo's own lockfile).
###############################################################################

_valark_pkg_warn() { echo "pkg-cooldown: $*" >&2; }

valark_cooldown_hours() {
    local h="${VALARK_PKG_COOLDOWN_HOURS:-48}"
    case "$h" in ''|*[!0-9]*) _valark_pkg_warn "VALARK_PKG_COOLDOWN_HOURS='$h' is not a whole number; using 48"; h=48 ;; esac
    if [ "$h" -eq 0 ] 2>/dev/null; then
        if [ "${VALARK_PKG_COOLDOWN_OPTOUT:-}" = 1 ]; then
            _valark_pkg_warn "WARNING: cooldown DISABLED by VALARK_PKG_COOLDOWN_OPTOUT=1; installing packages of any age"
        else
            _valark_pkg_warn "VALARK_PKG_COOLDOWN_HOURS=0 needs VALARK_PKG_COOLDOWN_OPTOUT=1; using 48"
            h=48
        fi
    fi
    echo "$h"
}

# ISO-8601 UTC time N hours ago. GNU date first, BSD date second, python last.
valark_cooldown_before() {
    local h; h="$(valark_cooldown_hours)"
    [ "$h" -eq 0 ] && return 0
    date -u -d "${h} hours ago" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null \
        || date -u -v-"${h}"H +%Y-%m-%dT%H:%M:%SZ 2>/dev/null \
        || python3 -c "import datetime,sys;print((datetime.datetime.now(datetime.timezone.utc)-datetime.timedelta(hours=int(sys.argv[1]))).strftime('%Y-%m-%dT%H:%M:%SZ'))" "$h" 2>/dev/null
}

valark_npm_install_new() {
    local before; before="$(valark_cooldown_before)"
    if [ -z "$before" ] && [ "$(valark_cooldown_hours)" -ne 0 ]; then
        _valark_pkg_warn "cannot compute the cooldown date; refusing to install without it"; return 1
    fi
    if [ -n "$before" ]; then npm install --before="$before" "$@"; else npm install "$@"; fi
}

valark_npm_install() {
    if [ -f package-lock.json ] || [ -f npm-shrinkwrap.json ]; then
        # --ignore-scripts is the caller's choice (passed in "$@"); ci never rewrites the lock
        if npm ci "$@"; then return 0; fi
        _valark_pkg_warn "npm ci failed (lockfile out of sync?); falling back to a cooldown-gated npm install"
    fi
    valark_npm_install_new "$@"
}
