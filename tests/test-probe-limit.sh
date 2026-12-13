#!/bin/bash
###############################################################################
# Test: the web UI's availability probes are rate-limited (Library ▸ Downloads).
#
# A big box lists thousands of packages; the UI used to fire one HEAD request per
# download link all at once, which exhausts the browser's sockets
# (ERR_INSUFFICIENT_RESOURCES) and stalls the page. Now every probe goes through one
# queue (probeLimit / probeHead, at most PROBE_MAX_IN_FLIGHT at a time), off-screen
# links are probed only when they scroll into view, and the Downloads rows, which
# come from /api/packages and so are known to exist, are not probed at all.
#
#   A) The REAL limiter code, extracted from web-ui/index.html and run in node with a
#      fake fetch: 200 probes never exceed 6 in flight, and every one resolves.
#   B) A failing probe frees its slot (the queue never wedges).
#   C) Static: no HEAD fetch bypasses the queue except the user's own download click
#      and the app-frame check; the Downloads rows carry data-known (no probe).
###############################################################################
PASS=0; FAIL=0
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
pass() { PASS=$((PASS + 1)); }
fail() { echo "FAIL: $1" >&2; FAIL=$((FAIL + 1)); }
NODE="$HOME/.local/node/bin/node"; [ -x "$NODE" ] || NODE="$(command -v node 2>/dev/null)"
. "$ROOT/tests/lib/require-cmd.sh"
[ -n "$NODE" ] || missing_cmd node "probe-limit"
UI="$ROOT/web-ui/index.html"

# --- A + B) run the real limiter ---------------------------------------------
"$NODE" - "$UI" <<'JS' && pass || fail "probe queue must cap HEAD probes at 6 in flight and survive failures"
const src = require('fs').readFileSync(process.argv[2], 'utf8');
const a = src.indexOf('const PROBE_MAX_IN_FLIGHT');
const b = src.indexOf('function _probeDownloadLink');
if (a < 0 || b < a) { console.error('limiter block not found'); process.exit(1); }
let inFlight = 0, peak = 0, calls = 0;
const fetch = (url, opts) => {
    calls++;
    if (!opts || opts.method !== 'HEAD') throw new Error('not a HEAD probe');
    inFlight++; peak = Math.max(peak, inFlight);
    return new Promise((res, rej) => setTimeout(() => {
        inFlight--;
        if (url.endsWith('/bad')) rej(new Error('net')); else res({ ok: true });
    }, Math.random() * 5));
};
const api = new Function('fetch', src.slice(a, b) + '; return { probeHead, PROBE_MAX_IN_FLIGHT };')(fetch);
const urls = Array.from({ length: 200 }, (_, i) => i % 17 === 0 ? `/x/${i}/bad` : `/x/${i}`);
Promise.all(urls.map((u) => api.probeHead(u).then(() => 'ok', () => 'err'))).then((r) => {
    const errs = r.filter((x) => x === 'err').length;
    const ok = api.PROBE_MAX_IN_FLIGHT === 6 && peak <= 6 && peak >= 2 && calls === 200
        && errs === urls.filter((u) => u.endsWith('/bad')).length && inFlight === 0;
    if (!ok) console.error(JSON.stringify({ peak, calls, errs, inFlight }));
    process.exit(ok ? 0 : 1);
});
JS

# --- C) static: every bulk HEAD probe goes through the queue ------------------
# The only direct HEAD fetches allowed: the limiter itself, handleDownload (one user
# click) and appFrameCheck (one iframe).
direct="$(grep -nE "fetch\([^)]*method: *'HEAD'" "$UI" | grep -v "probeLimit(() => fetch(url, { method: 'HEAD' }))" | wc -l)"
[ "$direct" -le 2 ] && pass || fail "only handleDownload + appFrameCheck may fetch HEAD directly (found $direct direct HEAD fetches)"
grep -q "fetch(path, {method: 'HEAD'})" "$UI" && grep -q "fetch(src, { method: 'HEAD' })" "$UI" && pass \
    || fail "the two allowed direct HEAD fetches moved; update this test"
# checkDownloads probes via the queue, lazily.
sed -n '/^function checkDownloads() {/,/^}/p' "$UI" | grep -q "IntersectionObserver" && pass \
    || fail "checkDownloads must probe lazily (IntersectionObserver)"
sed -n '/^function _probeDownloadLink(a) {/,/^}/p' "$UI" | grep -q "probeHead(" && pass \
    || fail "_probeDownloadLink must use probeHead"
# Downloads rows come from /api/packages: known to exist, never probed; stale loose copies hidden.
RP="$(sed -n '/^function renderPackages() {/,/^}/p' "$UI")"
grep -q 'class="pkg-dl"[^>]*data-known="1"' <<<"$RP" && pass || fail "Downloads rows must carry data-known (no HEAD probe per package)"
grep -q 'stale-loose-copy' <<<"$RP" && pass || fail "Downloads must hide *.stale-loose-copy-* entries"

echo "probe-limit: ${PASS} passed, ${FAIL} failed"
[ $FAIL -eq 0 ] && exit 0 || exit 1
