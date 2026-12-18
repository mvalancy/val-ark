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
#   * operator how-tos (#482 leftovers): box scripts in a tool's CLI examples, the
#     Community sign-up commands, the whisper.cpp model script, the Home fill card's
#     loop.sh install, the Settings .env/VALARK_* notes and Activity's "one-click repairs"
#     are shown to the admin only; a visitor gets a plain-language line or nothing.
#   * round-4 leftovers: Settings ▸ About & Rescue's scripts/valark reset/setpassword, the
#     Health tile's "One-click repairs", and the quick start's "Request … or
#     ./scripts/librarian.sh fill" (dropped for a visitor who cannot request).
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

// #482 leftovers: operator how-tos (box scripts, .env, VALARK_*) are the admin's, never a visitor's.
const opFn = opt('showOpHowTo') + opt('isOperatorCmd') + opt('_ago') + opt('renderFillCard');
function runOp(auth, expr, extra) {
    const ctx = Object.assign({ _authState: auth, _apiAvailable: true }, extra || {});
    vm.createContext(ctx);
    vm.runInContext(base + opFn + ';this.out = ' + expr + ';', ctx);
    return ctx.out;
}
check(runOp(VISITOR, 'showOpHowTo()') === false && runOp(ADMIN, 'showOpHowTo()') === true
      && runOp(VISITOR, 'showOpHowTo()', { _apiAvailable: false }) === true,
      'showOpHowTo: admin yes, live visitor no, static preview (no API) yes');
check(typeof runOp(ADMIN, "typeof isOperatorCmd") === 'string' && runOp(ADMIN, "isOperatorCmd('scripts/services/chat.sh start')")
      && runOp(ADMIN, "isOperatorCmd('./scripts/loop.sh install 30')") && !runOp(ADMIN, "isOperatorCmd('llama-cli -m model.gguf')"),
      'isOperatorCmd tells box-side scripts from commands a visitor runs on their own copy');
const fillCtx = { _setupState: { commissioned: true, fill: { startedAt: new Date().toISOString(), started: true, loopInstalled: false } } };
let fc = runOp(VISITOR, 'renderFillCard()', fillCtx);
check(fc && !/loop\.sh install/.test(fc), 'Home fill card: no "./scripts/loop.sh install 30" for a visitor', fc);
check(/loop\.sh install 30/.test(runOp(ADMIN, 'renderFillCard()', fillCtx)), 'Home fill card: the admin keeps the command');
// Strings a visitor must not get, each gated behind showOpHowTo() / op in its render function.
const gated = [
    ['renderToolDetail', /cliRows = \(d\.cli \|\| \[\]\)\.filter\(c => showOpHowTo\(\) \|\| !isOperatorCmd\(c\.cmd\)\)/, 'tool CLI: box scripts (chat.sh start/stop, Mirror ngIRCd…) admin-only'],
    ['renderToolDetail', /showOpHowTo\(\) \? pathInfo\.env : \(pathInfo\.visitorEnv/, 'whisper.cpp: visitor gets the plain model hint, not download-ggml-model.sh'],
    ['renderCommunity', /\$\{opCmd\('scripts\/services\/mail\.sh adduser/, 'Community: mail.sh adduser admin-only'],
    ['renderCommunity', /\$\{opCmd\('scripts\/services\/paste\.sh creds'\)\}/, 'Community: paste.sh creds admin-only'],
    ['renderCommunity', /\$\{opCmd\('scripts\/services\/gitea\.sh adduser/, 'Community: gitea.sh adduser admin-only'],
    ['renderRequestsSection', /showOpHowTo\(\) \? 'Fixed on the box by <code>VALARK_REQUESTS/, 'Settings: "Fixed on the box by VALARK_REQUESTS" admin-only'],
];
for (const [f, re, msg] of gated) check(re.test(fn(f)), msg);
check(/showOpHowTo\(\) \? 'Change the cap in <code>\.env<\/code> \(<code>VALARK_MAX_GB/.test(html), 'Settings: "Change the cap in .env (VALARK_MAX_GB)" admin-only');
check(/showOpHowTo\(\) \? 'See what it checked and fixed — with one-click repairs/.test(html), 'Activity: "with one-click repairs" admin-only');
check(/detail: showOpHowTo\(\) \? 'The maintenance loop hasn’t run in a while\. Run it now, or check the timer \(loop\.sh install\)/.test(html), 'Health: loop.sh install hint admin-only');
// No ungated copy of these how-tos is left anywhere in the page.
for (const [s, re] of [['mail.sh adduser', /<span class="copy-hint">copy<\/span>scripts\/services\/mail\.sh adduser/],
                       ['paste.sh creds', /<span class="copy-hint">copy<\/span>scripts\/services\/paste\.sh creds/],
                       ['gitea.sh adduser', /<span class="copy-hint">copy<\/span>scripts\/services\/gitea\.sh adduser/],
                       ['one-click repairs', /fixed — with one-click repairs — on the <a href="#\/health">Health &amp; Repairs<\/a> page\. Raw logs live under <code>&lt;data&gt;\/val-ark\/state\/logs<\/code>\.<\/p>/]])
    check(!re.test(html), 'no ungated copy of "' + s + '" left');
// Round-4 leftovers: Settings ▸ About & Rescue box commands, the Health tile's "One-click
// repairs", the Use Mode passcode hint, and the quick start's request/fill line.
const qs = opFn + opt('quickstartAssistantHint');
function runQs(auth, extra) {
    const ctx = Object.assign({ _authState: auth, _apiAvailable: true }, extra || {});
    vm.createContext(ctx);
    vm.runInContext(base + qs + ';this.out = quickstartAssistantHint();', ctx);
    return ctx.out;
}
let q = runQs(VISITOR);
check(typeof q === 'string' && !/Request|librarian\.sh|scripts\//.test(q), 'quick start: a visitor who cannot request gets no request/fill line', q);
q = runQs(ADMIN);
check(/Request the assistant model/.test(q) && /\.\/scripts\/librarian\.sh fill/.test(q), 'quick start: the admin keeps request + librarian.sh fill', q);
q = runQs({ authed: false, canRequest: true });
check(/Request the assistant model/.test(q) && !/librarian\.sh/.test(q), 'quick start: a visitor who may request is told to request, without the box script', q);
check(!/<div class="code-label">Request the assistant model[^<]*<code>\.\/scripts\/librarian\.sh fill/.test(html), 'no ungated quick-start request/fill line left');
const st = fn('renderSettings');
check(/\$\{showOpHowTo\(\) \? `<p>Or from the box itself:<\/p>\s*<div class="code-block"[^\n]*scripts\/valark reset --tier1[^\n]*\n[^\n]*scripts\/valark setpassword[^`]*` : ''\}/.test(st),
      'Settings About & Rescue: valark reset --tier1 / setpassword admin-only');
check(/showOpHowTo\(\) \|\| !s\.visitorPurpose \? s\.purpose : s\.visitorPurpose/.test(st)
      && /purpose: 'Is everything running\? Any alerts\? One-click repairs', visitorPurpose: 'Is everything running\? Any alerts\?'/.test(html),
      'Settings Health tile: "One-click repairs" admin-only');
check(/Set an admin passcode first\$\{showOpHowTo\(\) \? ' \(<code>scripts\/valark setpassword<\/code> on the box\)' : ''\}/.test(fn('renderUseModeSection')),
      'Settings Use Mode: "scripts/valark setpassword" hint admin-only');
// Every remaining copy of the valark commands sits behind showOpHowTo().
for (const m of html.matchAll(/scripts\/valark (?:reset --tier1|setpassword)/g)) {
    const before = html.slice(Math.max(0, m.index - 400), m.index);
    check(/showOpHowTo\(\)/.test(before), 'ungated "' + m[0] + '" at offset ' + m.index);
}
process.exit(bad ? 1 : 0);
JS
"$NODE" "$T/unit.js" "$ROOT/web-ui/index.html" && pass || fail "anonymous visitors (requests admin-only) see no controls or operator how-tos they can't use"

echo "visitor-ux: ${PASS} passed, ${FAIL} failed"
[ $FAIL -eq 0 ] && exit 0 || exit 1
