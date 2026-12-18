#!/bin/bash
###############################################################################
# Test: runtime package cooldown helper scripts/lib/pkg-cooldown.sh (#497).
# A fake `npm` on PATH records its arguments, so nothing touches the network.
# Also lints that the serve-time installers go through the helper.
###############################################################################
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LIB="$ROOT/scripts/lib/pkg-cooldown.sh"
PASS=0; FAIL=0
pass() { PASS=$((PASS + 1)); }
fail() { echo "FAIL: $1" >&2; FAIL=$((FAIL + 1)); }
T="$(mktemp -d)"; trap 'rm -rf "${T:?}"' EXIT
mkdir -p "$T/bin" "$T/w"
cat > "$T/bin/npm" <<'EOF'
#!/bin/bash
echo "$*" >> "$NPM_LOG"
[ "$1" = ci ] && [ -n "${NPM_CI_FAIL:-}" ] && exit 1
exit 0
EOF
chmod +x "$T/bin/npm"
export NPM_LOG="$T/npm.log" PATH="$T/bin:$PATH"

h() { env -u VALARK_PKG_COOLDOWN_HOURS -u VALARK_PKG_COOLDOWN_OPTOUT "$@" bash -c ". '$LIB'; $CMD" 2>"$T/err"; }
CMD=valark_cooldown_hours
[ "$(h)" = 48 ] && pass || fail "default window must be 48h"
[ "$(h VALARK_PKG_COOLDOWN_HOURS=72)" = 72 ] && pass || fail "override to 72h"
[ "$(h VALARK_PKG_COOLDOWN_HOURS=0)" = 48 ] && grep -q needs "$T/err" && pass || fail "0 without opt-out must be refused (48, warns)"
[ "$(h VALARK_PKG_COOLDOWN_HOURS=abc)" = 48 ] && pass || fail "garbage falls back to 48"
[ "$(h VALARK_PKG_COOLDOWN_HOURS=-5)" = 48 ] && pass || fail "negative falls back to 48"
[ "$(h VALARK_PKG_COOLDOWN_HOURS=0 VALARK_PKG_COOLDOWN_OPTOUT=1)" = 0 ] && grep -q DISABLED "$T/err" && pass || fail "explicit opt-out gives 0 and warns loudly"

CMD=valark_cooldown_before
b="$(h)"
[[ "$b" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:]{8}Z$ ]] && pass || fail "before is ISO-8601 UTC, got '$b'"
want=$(( $(date -u +%s) - 48*3600 )); got=$(date -u -d "$b" +%s 2>/dev/null || echo 0)
d=$(( want - got )); [ "${d#-}" -le 5 ] && pass || fail "before must be now-48h (off by ${d}s)"
[ -z "$(h VALARK_PKG_COOLDOWN_HOURS=0 VALARK_PKG_COOLDOWN_OPTOUT=1)" ] && pass || fail "opt-out yields no --before"

run_cmd() { : > "$NPM_LOG"; ( cd "$T/w" && env -u VALARK_PKG_COOLDOWN_HOURS -u VALARK_PKG_COOLDOWN_OPTOUT "$@" bash -c ". '$LIB'; $CMD" ) 2>/dev/null; }
rm -f "$T/w/package-lock.json"
CMD="valark_npm_install --omit=dev"; run_cmd
grep -q '^install --before=20[0-9-]*T[0-9:]*Z --omit=dev$' "$NPM_LOG" && pass || fail "no lockfile -> npm install --before=...: $(cat "$NPM_LOG")"
echo '{}' > "$T/w/package-lock.json"; run_cmd
[ "$(cat "$NPM_LOG")" = "ci --omit=dev" ] && pass || fail "lockfile -> npm ci: $(cat "$NPM_LOG")"
run_cmd NPM_CI_FAIL=1
[ "$(sed -n 1p "$NPM_LOG")" = "ci --omit=dev" ] && sed -n 2p "$NPM_LOG" | grep -q '^install --before=' && pass || fail "failed npm ci falls back to gated install: $(cat "$NPM_LOG")"
CMD="valark_npm_install_new --ignore-scripts sharp"; run_cmd
grep -q '^install --before=.* --ignore-scripts sharp$' "$NPM_LOG" && pass || fail "install_new passes --before and args: $(cat "$NPM_LOG")"
run_cmd VALARK_PKG_COOLDOWN_HOURS=0 VALARK_PKG_COOLDOWN_OPTOUT=1
[ "$(cat "$NPM_LOG")" = "install --ignore-scripts sharp" ] && pass || fail "opt-out installs with no --before: $(cat "$NPM_LOG")"

# --- lint: serve-time installers must use the helper, never a bare registry install -----------
for f in scripts/services/chat.sh scripts/services/forum.sh; do
    grep -q 'lib/pkg-cooldown.sh' "$ROOT/$f" && pass || fail "$f does not source pkg-cooldown.sh"
    grep -nE '^[^#]*(npm install|yarn install)' "$ROOT/$f" | grep -v 'yarn install --frozen-lockfile' | grep -vE '^[0-9]+:\s*(log|err|warn) ' >"$T/bare" \
        && fail "$f has a bare install: $(head -1 "$T/bare")" || pass
done

echo "pkg-cooldown: $PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]
