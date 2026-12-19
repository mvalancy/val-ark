#!/bin/bash
###############################################################################
# Test: the English Wikipedia banner and cards say only what is really on the box.
#
# A QA pass found the Library banner promising "Complete English Wikipedia ... All 6.8
# million articles with images" and the Full card saying Mirrored while the maxi ZIM was
# still a .part file; only the nopic and mini builds were complete. And "Open Wikipedia"
# opened the general Kiwix library, not the Wikipedia book.
#   A) server.js (its real functions, run over a fixture tree): /api/status/content flags a file with an aria2 control file beside it as
#      partial, and kiwix-serve is not handed that .zim.
#   B) the REAL contentPresent / wikipediaOnBox / renderFullWikipediaHero from
#      web-ui/index.html, eval'd in a sandbox: a .part never counts, the banner names the
#      build that is here ("without images") and links to that book in the Kiwix viewer (on the library's own origin, #327).
###############################################################################
PASS=0; FAIL=0
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
pass() { PASS=$((PASS + 1)); }
fail() { echo "FAIL: $1" >&2; FAIL=$((FAIL + 1)); }
NODE="$HOME/.local/node/bin/node"; [ -x "$NODE" ] || NODE="$(command -v node 2>/dev/null)"
. "$ROOT/tests/lib/require-cmd.sh"
[ -n "$NODE" ] || missing_cmd node "wikipedia-banner"

T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT

# --- A) server: an aria2 download in progress is partial ------------------------
mkdir -p "$T/content/zim" "$T/models" "$T/tools" "$T/state"
truncate -s 2000000 "$T/content/zim/wikipedia_en_all_maxi_2026-01.zim"
: > "$T/content/zim/wikipedia_en_all_maxi_2026-01.zim.aria2"
truncate -s 2000000 "$T/content/zim/wikipedia_en_all_nopic_2026-01.zim"
VALARK_ZIM_DIR="$T/content/zim" "$NODE" -e '
  const fs = require("fs"), path = require("path"), vm = require("vm");
  const src = fs.readFileSync(process.argv[1], "utf8");
  const m = src.match(/async function findZimFiles\(\) \{[\s\S]*?\n\}\n/);
  if (!m) { console.error("findZimFiles not found"); process.exit(1); }
  const ctx = { require, process, path, fs, console, Promise, Set,
                realpathWithinAsync: async (t) => t, ZIM_EXPECTED_SIZES: {}, ROOT: "/nonexistent" };
  vm.createContext(ctx);
  vm.runInContext(m[0] + ";this.f = findZimFiles;", ctx);
  ctx.f().then((list) => {
    const names = list.map((p) => path.basename(p));
    const ok = names.includes("wikipedia_en_all_nopic_2026-01.zim") && !names.includes("wikipedia_en_all_maxi_2026-01.zim");
    if (!ok) console.error("served:", names);
    process.exit(ok ? 0 : 1);
  });
' "$ROOT/scripts/server.js" && pass || fail "kiwix-serve must not be handed a .zim that is still downloading (aria2 control file beside it)"
# scanContent flags it (run the real function over the fixture tree).
VALARK_CONTENT_DIR="$T/content" VALARK_ZIM_DIR="$T/content/zim" "$NODE" -e '
  const fs = require("fs"), path = require("path"), vm = require("vm");
  const src = fs.readFileSync(process.argv[1], "utf8");
  const m = src.match(/async function scanContent\(\) \{[\s\S]*?\n\}\n/);
  if (!m) { console.error("scanContent not found"); process.exit(1); }
  const fsp = fs.promises;
  const statAsync = (p) => fsp.stat(p).catch(() => null);
  const ctx = { require, process, path, fs, fsp, statAsync, Promise, Object, ROOT: process.argv[2],
                cfg: () => "", yieldLoop: async () => {}, lastbookExternalFiles: () => ({}) };
  vm.createContext(ctx);
  vm.runInContext(m[0] + ";this.f = scanContent;", ctx);
  ctx.f().then((c) => {
    const maxi = c["zim/wikipedia_en_all_maxi_2026-01.zim"], nopic = c["zim/wikipedia_en_all_nopic_2026-01.zim"];
    const ok = maxi && maxi.partial === true && nopic && !nopic.partial;
    if (!ok) console.error(JSON.stringify(c));
    process.exit(ok ? 0 : 1);
  });
' "$ROOT/scripts/server.js" "$T" && pass || fail "/api/status/content must flag a file with an .aria2 control file beside it as partial"

# --- B) the UI: contentPresent + the banner, eval'd from index.html --------------
cat > "$T/unit.js" <<'JS'
'use strict';
const fs = require('fs'), vm = require('vm');
const html = fs.readFileSync(process.argv[2], 'utf8');
const grab = (re) => { const m = html.match(re); if (!m) throw new Error('not found: ' + re); return m[0]; };
const fn = (name) => grab(new RegExp('function ' + name + '\\([^)]*\\) \\{[\\s\\S]*?\\n\\}\\n'));
let src = "function esc(s){return s?String(s).replace(/&/g,'&amp;').replace(/</g,'&lt;').replace(/>/g,'&gt;'):'';}" + fn('escAttr') + fn('contentIncomplete') + fn('contentPresent') + fn('wikipediaOnBox') + fn('kiwixBookUrl')
        + fn('getKiwixUrl') + fn('renderFullWikipediaHero');
try { src = grab(/const WIKI_EN_VARIANTS = \[[\s\S]*?\n\];\n/).replace('const ', 'var ') + src; } catch (_) { /* old UI: no variants */ }
const FULL = { id: 'wikipedia-full', match: 'wikipedia_en_all_maxi', requestId: 'zim:wikipedia_en_all_maxi_eng', size: '~124 GB', file: 'content/zim/wikipedia_en_all_maxi.zim' };
// The library has its own origin (#327): the book link is absolute, on the library's port.
const LOC = { hostname: 'ark.local', protocol: 'http:' };
function hero(raw, kiwixUp) {
    const ctx = { CONTENT_LIBRARY: [FULL], CONTENT_STATUS: { 'wikipedia-full': contentPresentIn(raw) ? 'installed' : 'missing' },
                  _contentRaw: raw, _apiAvailable: true,
                  _kiwixStatus: kiwixUp ? { running: true, path: '/kiwix/', origin: { httpPort: 3090, httpsPort: 8493 } } : { running: false },
                  location: LOC, window: { location: LOC } };
    vm.createContext(ctx);
    vm.runInContext(src + ';this.out = renderFullWikipediaHero();', ctx);
    return ctx.out;
}
function contentPresentIn(raw) {
    const ctx = {}; vm.createContext(ctx);
    vm.runInContext(src + ';this.out = contentPresent(' + JSON.stringify(FULL) + ',' + JSON.stringify(raw) + ');', ctx);
    return ctx.out;
}
let bad = 0;
const check = (ok, msg, extra) => { if (!ok) { bad++; console.error('FAIL: ' + msg + (extra ? '\n  got: ' + extra : '')); } };
const f = (n) => ({ size: n, lastModified: '2026-01-01T00:00:00Z' });
// 1. the maxi build is a .part; nopic and mini are complete
const qa = { 'zim/wikipedia_en_all_maxi_2026-01.zim.part': f(5e10), 'zim/wikipedia_en_all_nopic_2026-01.zim': f(5e10),
             'zim/wikipedia_en_all_mini_2026-01.zim': f(1e10) };
check(!contentPresentIn(qa), 'a .part maxi must not make the Full card Mirrored');
let h = hero(qa, true);
check(!/with images are here/.test(h), 'banner must not claim the images are here', h);
check(/without images/.test(h), 'banner says the build that is here is without images', h);
check(!/Complete English Wikipedia/.test(h), 'banner title must not say Complete while the image build is missing', h);
check(/still downloading/.test(h), 'banner says the build with images is still downloading', h);
check(/href="http:\/\/ark\.local:3090\/kiwix\/viewer#wikipedia_en_all_nopic_2026-01"/.test(h), 'Open Wikipedia opens the nopic book in the Kiwix viewer, on the library origin', h);
// 2. an aria2 download in progress (server flags partial) is not mirrored either
const ar = { 'zim/wikipedia_en_all_maxi_2026-01.zim': { ...f(5e10), partial: true }, 'zim/wikipedia_en_all_maxi_2026-01.zim.aria2': f(10) };
check(!contentPresentIn(ar), 'a maxi with an aria2 control file beside it is not Mirrored');
h = hero(ar, true);
check(/downloading/i.test(h) && !/Open Wikipedia/.test(h), 'only a partial maxi: banner says downloading, no Open link', h);
// 3. the complete maxi: the full claim, and its own book
const ok = { 'zim/wikipedia_en_all_maxi_2026-01.zim': f(1.2e11), 'zim/wikipedia_en_all_nopic_2026-01.zim': f(5e10) };
check(!!contentPresentIn(ok), 'a complete maxi is Mirrored');
h = hero(ok, true);
check(/Complete English Wikipedia/.test(h) && /with images are here/.test(h), 'complete maxi: the full claim', h);
check(/viewer#wikipedia_en_all_maxi_2026-01"/.test(h), 'complete maxi: Open Wikipedia opens the maxi book', h);
// 4. only the mini build: the short version, said plainly
h = hero({ 'zim/wikipedia_en_all_mini_2026-01.zim': f(1e10) }, false);
check(/short version/.test(h) && !/with images are here/.test(h), 'mini only: says short version, no image claim', h);
process.exit(bad ? 1 : 0);
JS
"$NODE" "$T/unit.js" "$ROOT/web-ui/index.html" && pass || fail "the Wikipedia banner/card must describe only complete files, and open the actual book"

echo "wikipedia-banner: ${PASS} passed, ${FAIL} failed"
[ $FAIL -eq 0 ] && exit 0 || exit 1
