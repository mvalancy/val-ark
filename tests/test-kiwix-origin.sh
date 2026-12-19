#!/bin/bash
###############################################################################
# Test: the offline library is served from its own origin (#327).
#
# Third-party content should not share an origin with the admin UI, so kiwix-serve
# is reached on separate listeners (VALARK_KIWIX_WEB_PORT / VALARK_KIWIX_HTTPS_PORT)
# that serve nothing but /kiwix/. This test proves:
#   1. the library origin serves kiwix content (HTTP and HTTPS), lets the Val Ark UI
#      frame it (CSP frame-ancestors) and never forwards the session cookie;
#   2. the library listener refuses /api/*, /app/*, the UI, the data trees, other
#      methods and foreign Host names;
#   3. the Val Ark API refuses requests made from the library origin (403), reads and
#      writes alike, even with a valid admin cookie, and sends no permissive CORS;
#   4. old /kiwix/... links on the main origin redirect (302) to the library origin;
#   5. the session cookie is HttpOnly + SameSite=Lax (+ Secure over TLS), and a second,
#      planted varksid can't shadow the real session;
#   6. the read-wall (Passworded mode) applies on the library origin too.
#   7. (optional) a REAL kiwix-serve + a small ZIM: viewer, catalog, an article and
#      full-text search through the library origin. Set VALARK_TEST_KIWIX_SERVE=<kiwix-serve>
#      and VALARK_TEST_ZIM=<a .zim> (e.g. libkiwix's test/data/zimfile.zim, with
#      VALARK_TEST_ZIM_QUERY=Charles); otherwise this part SKIPs (CI has no kiwix binary).
#
# A small Python stand-in for kiwix-serve listens on VALARK_KIWIX_PORT and the server
# adopts it (as it adopts a surviving kiwix-serve), so no binary is needed for 1-6.
###############################################################################
PASS=0; FAIL=0; SKIP=0
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
. "$ROOT/tests/lib/ports.sh"
. "$ROOT/tests/lib/require-cmd.sh"
pass() { PASS=$((PASS + 1)); }
fail() { echo "FAIL: $1" >&2; FAIL=$((FAIL + 1)); }
# ci-skip-ok: only section 7 skips (a real kiwix-serve + ZIM, which CI has no way to get); sections 1-6 always run
skip() { echo "SKIP: $1"; SKIP=$((SKIP + 1)); }
NODE="$HOME/.local/node/bin/node"; [ -x "$NODE" ] || NODE="$(command -v node 2>/dev/null)"
[ -n "$NODE" ] || missing_cmd node "kiwix origin"
require_python3 "kiwix origin (stub kiwix-serve)"
require_cmd openssl "kiwix origin (the HTTPS listeners need the local-CA cert)"

T="$(mktemp -d)"; SRV_PID=""; STUB_PID=""; REAL_PID=""; RSRV_PID=""
trap 'stop_pids "$SRV_PID" "$STUB_PID" "$RSRV_PID" "$REAL_PID"; rm -rf "$T"' EXIT
trap_signals
mkdir -p "$T/state" "$T/zim" "$T/models" "$T/tools"

# Stand-in for kiwix-serve: HTML with a script under /kiwix/..., echoing path + cookies.
cat > "$T/stub.py" <<'PY'
import sys
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
class H(BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_GET(self):
        body = ("<!doctype html><title>stub library</title><script>window.zimScript=1</script>KIWIX-STUB %s" % self.path).encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("X-Stub-Cookie", self.headers.get("Cookie", ""))
        self.send_header("X-Frame-Options", "DENY")
        self.send_header("Content-Security-Policy", "frame-ancestors 'none'")
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)
    do_HEAD = do_GET
ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1])), H).serve_forever()
PY
KIWIX_INT=$(free_port)
python3 -I "$T/stub.py" "$KIWIX_INT" >"$T/stub.log" 2>&1 &
STUB_PID=$!

"$NODE" -e 'const a=require(process.argv[1]);const d=process.argv[2];a.setPassword("testpass","admin",d);a.setUseMode("open",d);' \
    "$ROOT/scripts/lib/auth.js" "$T/state"

PORT=$(free_port); HPORT=$(free_port); KPORT=$(free_port); KHPORT=$(free_port)
B="http://127.0.0.1:$PORT"; BS="https://127.0.0.1:$HPORT"
K="http://127.0.0.1:$KPORT"; KS="https://127.0.0.1:$KHPORT"
# VALARK_TEST_FORCE_REMOTE: 127.0.0.1 is a LAN visitor here, not the Admin, so the admin
# checks below rest on the session cookie alone.
env -u VALARK_DISABLE_KIWIX VALARK_TEST_FORCE_REMOTE=1 VALARK_TEST_NO_SPAWN=1 VALARK_COMMISSIONED=1 VALARK_BIND=127.0.0.1 \
  VALARK_WEB_PORT="$PORT" VALARK_HTTPS_PORT="$HPORT" VALARK_TLS_DIR="$T/tls" \
  VALARK_KIWIX_PORT="$KIWIX_INT" VALARK_KIWIX_WEB_PORT="$KPORT" VALARK_KIWIX_HTTPS_PORT="$KHPORT" \
  VALARK_KIWIX_BIN="$T/none" VALARK_ZIM_DIR="$T/zim" VALARK_STATE_DIR="$T/state" \
  VALARK_TOOLS_DIR="$T/tools" VALARK_MODELS_DIR="$T/models" \
  "$NODE" "$ROOT/scripts/server.js" "$PORT" >"$T/srv.log" 2>&1 &
SRV_PID=$!
up=0; for i in $(seq 1 40); do
    sleep 0.25
    curl -sf --max-time 2 "$K/kiwix/" >/dev/null 2>&1 \
      && curl -s --max-time 2 "$B/api/status/kiwix" | grep -q '"running":true' && { up=1; break; }
done
if [ "$up" != 1 ]; then
    fail "server + library origin did not come up"; tail -8 "$T/srv.log" "$T/stub.log" >&2
    echo "kiwix-origin: ${PASS} passed, ${FAIL} failed"; exit 1
fi
pass
TLS_UP=0
for i in $(seq 1 20); do curl -skf --max-time 2 "$KS/kiwix/" >/dev/null 2>&1 && { TLS_UP=1; break; }; sleep 0.25; done
[ "$TLS_UP" = 1 ] && pass || fail "the library's HTTPS listener must come up with the local-CA cert ($(grep -i library "$T/srv.log" | tail -2))"

hdrs() { curl -sk -D - -o /dev/null --max-time 6 "$@" | tr -d '\r' | tr 'A-Z' 'a-z'; }
code() { curl -sk --path-as-is -o /dev/null -w '%{http_code}' --max-time 6 "$@"; }

# --- 1. the library origin serves kiwix ------------------------------------------------
curl -s --max-time 5 "$K/kiwix/content/wiki/A/Page" | grep -q 'KIWIX-STUB /kiwix/content/wiki/A/Page' \
  && pass || fail "the library origin must serve kiwix content"
h="$(hdrs "$K/kiwix/content/wiki/A/Page" -H 'Cookie: varksid=secret.token; other=1')"
echo "$h" | grep -q "^content-security-policy: frame-ancestors 'self' http://127.0.0.1:$PORT .*https://127.0.0.1:$HPORT" \
  || { [ "$TLS_UP" = 0 ] && echo "$h" | grep -q "^content-security-policy: frame-ancestors 'self' http://127.0.0.1:$PORT"; } \
  && pass || fail "library responses must let only itself and the Val Ark UI frame them ($(echo "$h" | grep '^content-security'))"
[ "$(echo "$h" | grep -c '^content-security-policy:')" = 1 ] && pass || fail "the upstream's CSP must be replaced, not added to"
echo "$h" | grep -q '^x-frame-options' && fail "X-Frame-Options must be dropped (it would block the Val Ark frame)" || pass
echo "$h" | grep -q '^access-control-' && fail "no CORS header may pass through from the library" || pass
echo "$h" | grep -q '^x-stub-cookie: other=1$' && pass || fail "varksid must never reach kiwix-serve ($(echo "$h" | grep '^x-stub-cookie'))"
h="$(hdrs "$K/")"; echo "$h" | head -1 | grep -q ' 302' && echo "$h" | grep -q '^location: /kiwix/$' \
  && pass || fail "the library origin's / must redirect to /kiwix/"
if [ "$TLS_UP" = 1 ]; then
    curl -sk --max-time 5 "$KS/kiwix/viewer" | grep -q 'KIWIX-STUB /kiwix/viewer' && pass || fail "the library must be served over HTTPS too"
fi
"$NODE" -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{const o=JSON.parse(s).origin||{};process.exit(o.httpPort==+process.argv[1]?0:1)})' "$KPORT" \
  < <(curl -s "$B/api/status/kiwix") && pass || fail "/api/status/kiwix must name the library's HTTP port ($(curl -s "$B/api/status/kiwix"))"

# --- 2. the library listener serves nothing else ---------------------------------------
for u in /api/health /api/status/kiwix /api/auth/status /api/status/health /app/chat/ /index.html /styles.css \
         /ca.crt /bootstrap.sh /tools/ /content/ /models/ /docs/ /sources/ /LICENSE /%6biwix/ //api/health /kiwixx \
         /Kiwix/ /app/../kiwix/; do
    c=$(code "$K$u"); [ "$c" = 404 ] && pass || fail "library origin $u must be 404 (got $c)"
done
curl -s --max-time 5 "$K/index.html" | grep -qiE '<html|nav-logo' && fail "the library origin must not serve the Val Ark UI" || pass
c=$(code -X POST -H 'Content-Type: application/json' --data '{}' "$K/api/maintenance/repair")
[ "$c" = 405 ] || [ "$c" = 404 ] && pass || fail "POST on the library origin must be refused (got $c)"
c=$(code -X POST "$K/kiwix/search"); [ "$c" = 405 ] && pass || fail "the library is read-only: POST /kiwix/ must be 405 (got $c)"
c=$(code -H 'Host: rebind.example.com' "$K/kiwix/"); [ "$c" = 421 ] && pass || fail "a foreign Host on the library origin must be 421 (got $c)"
c=$(code -H "Host: valark.local:$KPORT" "$K/kiwix/"); [ "$c" = 200 ] && pass || fail "a box name on the library origin must be served (got $c)"

# --- 5a. session cookie flags (and log in as the admin for 3) -------------------------
ck="$(curl -s -D - -o /dev/null -c "$T/jar" -X POST -H 'Content-Type: application/json' --data '{"password":"testpass"}' "$B/api/auth/login" | tr -d '\r' | grep -i '^set-cookie: varksid=')"
echo "$ck" | grep -qi 'HttpOnly' && echo "$ck" | grep -qi 'SameSite=Lax' && echo "$ck" | grep -qi 'Path=/' \
  && pass || fail "session cookie must be HttpOnly; SameSite=Lax; Path=/ (got: $ck)"
echo "$ck" | grep -qi 'secure' && fail "a cookie set over plain HTTP must not be Secure (the browser would drop it)" || pass
TOKEN="$(echo "$ck" | sed -E 's/^[^=]*: varksid=([^;]*).*/\1/I')"
[ -n "$TOKEN" ] && pass || fail "login must set a session cookie"
CK="Cookie: varksid=$TOKEN"
if [ "$TLS_UP" = 1 ]; then
    cks="$(curl -sk -D - -o /dev/null -X POST -H 'Content-Type: application/json' --data '{"password":"testpass"}' "$BS/api/auth/login" | tr -d '\r' | grep -i '^set-cookie: varksid=')"
    echo "$cks" | grep -qi '; Secure' && echo "$cks" | grep -qi 'HttpOnly' && pass || fail "over HTTPS the session cookie must be Secure + HttpOnly (got: $cks)"
fi
authed() { curl -sk --max-time 5 "$@" "$B/api/auth/status" | grep -q '"authed":true'; }
authed -H "$CK" && pass || fail "the admin cookie must authenticate (control)"
authed -H "Cookie: varksid=planted.value; varksid=$TOKEN" && pass || fail "a planted varksid sent first must not shadow the real session"
authed -H "Cookie: varksid=planted.value" && fail "a bogus varksid must not authenticate" || pass

# --- 3. the Val Ark API refuses the library origin -------------------------------------
KO="Origin: $K"
for u in /api/auth/status /api/status/health /api/status/kiwix /api/status/all /api/setup/state /api/packages /api/status/notifications; do
    c=$(code -H "$CK" -H "$KO" "$B$u"); [ "$c" = 403 ] && pass || fail "GET $u from the library origin must be 403 even as admin (got $c)"
    c=$(code -H "$CK" -H 'Sec-Fetch-Site: same-site' -H 'Sec-Fetch-Mode: cors' -H 'Sec-Fetch-Dest: empty' "$B$u")
    [ "$c" = 403 ] && pass || fail "GET $u marked same-site (no Origin) must be 403 (got $c)"
    c=$(code -H "$CK" "$B$u"); [ "$c" = 200 ] && pass || fail "GET $u from the UI itself must still be 200 (got $c)"
done
for u in /api/maintenance/repair /api/setup/usemode /api/setup/requests /api/service/adduser /api/request /api/auth/logout /api/auth/login; do
    c=$(code -X POST -H "$CK" -H "$KO" -H 'Content-Type: application/json' --data '{}' "$B$u")
    [ "$c" = 403 ] && pass || fail "POST $u from the library origin must be 403 even as admin (got $c)"
    c=$(code -X POST -H "$CK" -H "$KO" -H 'Content-Type: text/plain' --data 'x' "$B$u")
    [ "$c" = 403 ] && pass || fail "a form-style POST $u from the library origin must be 403 (got $c)"
done
if [ "$TLS_UP" = 1 ]; then
    c=$(code -H "$CK" -H "Origin: $KS" "$BS/api/auth/status"); [ "$c" = 403 ] && pass || fail "HTTPS API from the HTTPS library origin must be 403 (got $c)"
fi
h="$(hdrs -X OPTIONS -H "$KO" -H 'Access-Control-Request-Method: POST' "$B/api/maintenance/repair")"
echo "$h" | head -1 | grep -q ' 403' && pass || fail "a CORS preflight from the library origin must be 403 ($(echo "$h" | head -1))"
h="$(hdrs -H "$CK" -H "$KO" "$B/api/status/health")"
echo "$h" | grep -q '^access-control-allow' && fail "the API must not send CORS headers to the library origin" || pass
authed -H "$CK" && pass || fail "the refused calls must not have signed the admin out"
# A typed URL or a link (top-level navigation) to the API still works.
c=$(code -H "$CK" -H 'Sec-Fetch-Site: same-site' -H 'Sec-Fetch-Mode: navigate' -H 'Sec-Fetch-Dest: document' "$B/api/health")
[ "$c" = 200 ] && pass || fail "a top-level navigation to the API must still work (got $c)"

# --- 4. old /kiwix/... links redirect to the library origin -----------------------------
h="$(hdrs "$B/kiwix/viewer?lang=en")"
echo "$h" | head -1 | grep -q ' 302' && echo "$h" | grep -q "^location: http://127.0.0.1:$KPORT/kiwix/viewer?lang=en$" \
  && pass || fail "main /kiwix/viewer must 302 to the library origin, path + query kept ($(echo "$h" | grep -E '^(http|location)' | tr '\n' ' '))"
h="$(hdrs -H "Host: valark.local:$PORT" "$B/kiwix")"
echo "$h" | grep -q "^location: http://valark.local:$KPORT/kiwix$" && pass || fail "the redirect must keep the host name the browser used ($(echo "$h" | grep '^location'))"
h="$(hdrs -H "Host: [::1]:$PORT" "$B/kiwix/")"
echo "$h" | grep -q "^location: http://\[::1\]:$KPORT/kiwix/$" && pass || fail "an IPv6 host must keep its brackets ($(echo "$h" | grep '^location'))"
if [ "$TLS_UP" = 1 ]; then
    h="$(hdrs "$BS/kiwix/content/wiki/A/Page")"
    echo "$h" | grep -q "^location: https://127.0.0.1:$KHPORT/kiwix/content/wiki/a/page$" && pass || fail "HTTPS /kiwix/ must redirect to the HTTPS library origin ($(echo "$h" | grep '^location'))"
fi
for u in /kiwixx /%6biwix/ /kiwix%2fviewer; do
    h="$(hdrs "$B$u")"; echo "$h" | grep -q '^location:' && fail "$u must not redirect to the library" || pass
done
curl -s -L --max-time 5 "$B/kiwix/content/wiki/A/X" | grep -q 'KIWIX-STUB /kiwix/content/wiki/A/X' && pass || fail "following the redirect must land on the content"

# --- 6. read-wall on the library origin (Passworded) ----------------------------------
"$NODE" -e 'require(process.argv[1]).setUseMode("passworded",process.argv[2])' "$ROOT/scripts/lib/auth.js" "$T/state"
sleep 0.2
c=$(code "$K/kiwix/content/wiki/A/Page"); [ "$c" = 401 ] && pass || fail "Passworded: the library origin must ask for a sign-in (got $c)"
curl -s "$K/kiwix/" | grep -q "href=\"http://127.0.0.1:$PORT/\"" && pass || fail "the sign-in page must link back to the Val Ark origin"
c=$(code -H "$CK" "$K/kiwix/content/wiki/A/Page"); [ "$c" = 200 ] && pass || fail "Passworded: a signed-in reader must get the library (got $c)"
c=$(code "$B/kiwix/"); [ "$c" = 401 ] && pass || fail "Passworded: the main /kiwix/ is still behind the read-wall (got $c)"
"$NODE" -e 'require(process.argv[1]).setUseMode("open",process.argv[2])' "$ROOT/scripts/lib/auth.js" "$T/state"

# Starting/unavailable page on the library origin links home to the Val Ark origin.
stop_pids "$STUB_PID"; STUB_PID=""
for i in $(seq 1 80); do curl -s "$B/api/status/kiwix" | grep -q '"running":false' && break; sleep 0.5; done
p="$(curl -s --max-time 5 "$K/kiwix/")"
echo "$p" | grep -q "aren.t available right now" && echo "$p" | grep -q "href=\"http://127.0.0.1:$PORT/\"" \
  && pass || fail "the library-down page must say so and link back to the Val Ark origin (got: $(echo "$p" | head -c 300))"
stop_pids "$SRV_PID"; SRV_PID=""

# --- 7. a real kiwix-serve + ZIM (optional) --------------------------------------------
KS_BIN="${VALARK_TEST_KIWIX_SERVE:-}"; ZIM="${VALARK_TEST_ZIM:-}"
if [ -n "$KS_BIN" ] && [ -x "$KS_BIN" ] && [ -f "$ZIM" ]; then
    # kiwix-serve started the way server.js starts it (loopback, --urlRootLocation /kiwix);
    # the server adopts it, so any size of test ZIM works (the server's own scan skips <1 MB).
    RP=$(free_port); RK=$(free_port); RKI=$(free_port); RH=$(free_port); RKH=$(free_port)
    "$KS_BIN" --port "$RKI" --address 127.0.0.1 --urlRootLocation /kiwix "$ZIM" >"$T/kiwix.log" 2>&1 &
    REAL_PID=$!
    for i in $(seq 1 40); do curl -sf --max-time 2 "http://127.0.0.1:$RKI/kiwix/" >/dev/null 2>&1 && break; sleep 0.25; done
    env -u VALARK_DISABLE_KIWIX VALARK_TEST_NO_SPAWN=1 VALARK_COMMISSIONED=1 VALARK_BIND=127.0.0.1 \
      VALARK_WEB_PORT="$RP" VALARK_HTTPS_PORT="$RH" VALARK_DISABLE_TLS=1 \
      VALARK_KIWIX_PORT="$RKI" VALARK_KIWIX_WEB_PORT="$RK" VALARK_KIWIX_HTTPS_PORT="$RKH" \
      VALARK_KIWIX_BIN="$T/none" VALARK_ZIM_DIR="$T/zim" VALARK_STATE_DIR="$T/state2" \
      VALARK_TOOLS_DIR="$T/tools" VALARK_MODELS_DIR="$T/models" \
      "$NODE" "$ROOT/scripts/server.js" "$RP" >"$T/real.log" 2>&1 &
    RSRV_PID=$!
    RB="http://127.0.0.1:$RK"; ok=0
    for i in $(seq 1 60); do curl -s "http://127.0.0.1:$RP/api/status/kiwix" | grep -q '"running":true' && { ok=1; break; }; sleep 0.5; done
    if [ "$ok" = 1 ]; then
        pass
        curl -sf --max-time 10 "$RB/kiwix/viewer" | grep -qi '<html' && pass || fail "real kiwix: the viewer must load on the library origin"
        book="$(curl -s --max-time 10 "$RB/kiwix/catalog/v2/entries" | grep -o '/kiwix/content/[^"/]*' | head -1)"
        [ -n "$book" ] && pass || fail "real kiwix: the catalog must list the test book"
        c=$(code -L "$RB$book/"); [ "$c" = 200 ] && pass || fail "real kiwix: the book's main page must load ($RB$book/ -> $c)"
        bn="${book##*/}"
        s="$(curl -s --max-time 15 "$RB/kiwix/search?books.name=$bn&pattern=${VALARK_TEST_ZIM_QUERY:-a}")"
        echo "$s" | grep -q "/kiwix/content/$bn/" && pass || fail "real kiwix: full-text search must return article links ($(echo "$s" | head -c 200))"
        h="$(hdrs "$RB$book/")"
        echo "$h" | grep -q "^content-security-policy: frame-ancestors 'self' http://127.0.0.1:$RP" && pass || fail "real kiwix: content must carry the frame-ancestors policy"
        h="$(hdrs "http://127.0.0.1:$RP/kiwix/viewer")"
        echo "$h" | grep -q "^location: $RB/kiwix/viewer$" && pass || fail "real kiwix: the main /kiwix/viewer must redirect to the library origin"
    else
        fail "the server did not adopt the real kiwix-serve ($(tail -3 "$T/real.log" "$T/kiwix.log"))"
    fi
    stop_pids "$RSRV_PID" "$REAL_PID"; RSRV_PID=""; REAL_PID=""
else
    skip "real kiwix-serve check (set VALARK_TEST_KIWIX_SERVE + VALARK_TEST_ZIM to run it)"
fi

echo "kiwix-origin: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "$FAIL" = 0 ]
