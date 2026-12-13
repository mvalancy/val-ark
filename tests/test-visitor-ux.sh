#!/bin/bash
###############################################################################
# Test: an anonymous visitor on a box whose downloads are admin-only (auth status
# canRequest:false, authed:false) is not shown controls or operator instructions they
# cannot use. Runs the REAL functions from web-ui/index.html in a sandbox:
#   * a tool's per-platform downloads: no "Use Mirror on this page" hint, and the Download
#     section lists only platforms that are on the box (no 0-file platforms, no
#     "Mirror all platforms" button or wording);
#   * Health: no "Run self-heal" for a non-admin (the server refuses it anyway);
#   * Community: a service that is not enabled/mirrored says "Not offered on this box
#     yet" to a visitor, while the admin still sees the how-to;
#   * the "Add more" catalog sections and the whole-category Mirror buttons are only
#     rendered for someone who can request.
# The admin (authed, canRequest:true) keeps every control.
###############################################################################
PASS=0; FAIL=0
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
pass() { PASS=$((PASS + 1)); }
fail() { echo "FAIL: $1" >&2; FAIL=$((FAIL + 1)); }
NODE="$HOME/.local/node/bin/node"; [ -x "$NODE" ] || NODE="$(command -v node 2>/dev/null)"
. "$ROOT/tests/lib/require-cmd.sh"
[ -n "$NODE" ] || missing_cmd node "visitor-ux"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT

cat > "$T/unit.js" <<'JS'
'use strict';
const fs = require('fs'), vm = require('vm');
const html = fs.readFileSync(process.argv[2], 'utf8');
const grab = (re) => { const m = html.match(re); if (!m) throw new Error('not found: ' + re); return m[0]; };
const fn = (name) => grab(new RegExp('function ' + name + '\\([^)]*\\) \\{[\\s\\S]*?\\n\\}\\n'));
const opt = (name) => { try { return fn(name); } catch (_) { return ''; } };
const base = "function esc(s){return s?String(s).replace(/&/g,'&amp;').replace(/</g,'&lt;').replace(/>/g,'&gt;'):'';}"
    + fn('escAttr') + fn('requestsLocked') + opt('viewerIsAdmin') + opt('platMirrorState') + fn('platDlBtn') + fn('_repairBtn');
const VISITOR = { authed: false, canRequest: false }, ADMIN = { authed: true, canRequest: true };
function run(auth, expr, extra) {
    const ctx = Object.assign({ _authState: auth, _apiAvailable: true, _healthData: {}, COMMUNITY_NAV_LABELS: {},
        _toolsRaw: { demo: { 'linux-x86_64': { contentType: 'binary', files: 3 } } } }, extra || {});
    vm.createContext(ctx);
    vm.runInContext(base + ';this.out = ' + expr + ';', ctx);
    return ctx.out;
}
let bad = 0;
const check = (ok, msg, got) => { if (!ok) { bad++; console.error('FAIL: ' + msg + (got !== undefined ? '\n  got: ' + got : '')); } };

// per-platform download for a platform with 0 files
let h = run(VISITOR, "platDlBtn('demo', 'windows-x64', { canMirror: true })");
check(!/Mirror/.test(h), 'visitor: no "Use Mirror on this page" on a missing platform', h);
h = run(ADMIN, "platDlBtn('demo', 'windows-x64', { canMirror: true })");
check(/Use <b>Mirror<\/b>/.test(h), 'admin: still told to use Mirror', h);
h = run(VISITOR, "typeof platMirrorState === 'function' ? platMirrorState('demo', 'windows-x64') : 'none'");
check(h === 'absent', 'platMirrorState says a platform with no files is absent', h);

// Health self-heal
const heal = "_repairBtn({ repair: { act: 'selfheal', label: 'Run self-heal' } })";
check(!/Run self-heal/.test(run(VISITOR, heal)), 'visitor: no Run self-heal button', run(VISITOR, heal));
check(/Run self-heal/.test(run(ADMIN, heal)), 'admin: Run self-heal button', run(ADMIN, heal));

// structural guards on the render functions (they need the whole page to run)
const body = (name) => fn(name);
const td = body('renderToolDetail');
check(/requestsLocked\(\)/.test(td) && /tool\.downloadTarget && !locked/.test(td) && /platMirrorState\(dlName, PLAT_DIR\[pk\]\)/.test(td),
      'tool detail: visitor sees only present platforms and no Mirror-all');
check(/viewerIsAdmin\(\) \? `<button class="hp-fix-all"/.test(html), 'Health hero: Run self-heal only for the admin');
const comm = body('renderCommunity');
check(/!viewerIsAdmin\(\)[\s\S]{0,500}Not offered on this box yet/.test(comm), 'Community: visitor told "Not offered on this box yet"');
check(/Enable in <code>\.env<\/code>/.test(comm), 'Community: the admin still gets the how-to');
check(/_apiAvailable && !requestsLocked\(\)\) \{\s*html \+= renderCatalogSection\('content', 'Add more to the library'/.test(html),
      'Library: "Add more to the library" only for someone who can request');
check(/_apiAvailable && !requestsLocked\(\)\) \{\s*html \+= renderCatalogSection\('models'/.test(html),
      'Models: "Add more models" only for someone who can request');
check(/const mirrorBtn = \(_apiAvailable && cm && !requestsLocked\(\)\)/.test(html), 'Models: no whole-category Mirror for a visitor');
process.exit(bad ? 1 : 0);
JS
"$NODE" "$T/unit.js" "$ROOT/web-ui/index.html" && pass || fail "anonymous visitors (requests admin-only) see no controls or operator how-tos they can't use"

echo "visitor-ux: ${PASS} passed, ${FAIL} failed"
[ $FAIL -eq 0 ] && exit 0 || exit 1
