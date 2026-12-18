#!/bin/bash
###############################################################################
# Test: the home page's size figure is what the box really holds.
#
# A QA pass found "~416 GB mirrored" on the home page of a box holding ~45 TB: the
# figure was the static catalog estimate (the sum of STORAGE_DATA), shown whenever the
# live storage walk hadn't finished, and a walk that timed out silently dropped its
# tree from the total. Now (the REAL homeLibrarySize from web-ui/index.html, eval'd):
#   * a complete storage walk → "<total> mirrored";
#   * no walk yet, or one that couldn't size every tree → the data disk's used space,
#     labelled "on the data disk";
#   * nothing known → no figure at all (never the catalog estimate as "mirrored");
# and computeStorage reports trees it couldn't size as `incomplete`.
###############################################################################
PASS=0; FAIL=0
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
pass() { PASS=$((PASS + 1)); }
fail() { echo "FAIL: $1" >&2; FAIL=$((FAIL + 1)); }
NODE="$HOME/.local/node/bin/node"; [ -x "$NODE" ] || NODE="$(command -v node 2>/dev/null)"
. "$ROOT/tests/lib/require-cmd.sh"
[ -n "$NODE" ] || missing_cmd node "home-size"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT

cat > "$T/unit.js" <<'JS'
'use strict';
const fs = require('fs'), vm = require('vm');
const html = fs.readFileSync(process.argv[2], 'utf8');
const grab = (re) => { const m = html.match(re); if (!m) throw new Error('not found: ' + re); return m[0]; };
const fn = (name) => grab(new RegExp('function ' + name + '\\([^)]*\\) \\{[\\s\\S]*?\\n\\}\\n'));
const src = fn('formatBytes') + fn('homeLibrarySize');
const TB = 1024 ** 4, GB = 1024 ** 3;
function size(storage, disk) {
    const ctx = { _storageData: storage, _diskData: disk }; vm.createContext(ctx);
    vm.runInContext(src + ';this.out = homeLibrarySize();', ctx);
    return ctx.out;
}
let bad = 0;
const check = (ok, msg, got) => { if (!ok) { bad++; console.error('FAIL: ' + msg + '\n  got: ' + JSON.stringify(got)); } };
let s = size({ categories: [{ bytes: 45 * TB }], total: 45 * TB, incomplete: [] }, { used: 46 * TB, total: 80 * TB });
check(s === '45.0 TB mirrored', 'a complete walk: the measured total, mirrored', s);
s = size({ categories: [], total: 0, computing: true, disk: { used: 46 * TB } }, { used: 46 * TB, total: 80 * TB });
check(s === '46.0 TB on the data disk', 'walk still running: the data disk used space', s);
s = size({ categories: [{ bytes: 416 * GB }], total: 416 * GB, incomplete: ['Wikipedia & ZIM Content'] }, { used: 46 * TB });
check(s === '46.0 TB on the data disk', 'a walk that could not size a tree is not the library size', s);
s = size(null, null);
check(s === '', 'nothing known: no figure, never the catalog estimate', s);
check(!/\$\{totalStorageLabel\} mirrored/.test(html) && /homeLibrarySize\(\)/.test(fn('renderHome')),
      'renderHome uses homeLibrarySize, not the static estimate');
process.exit(bad ? 1 : 0);
JS
"$NODE" "$T/unit.js" "$ROOT/web-ui/index.html" && pass || fail "the home size figure reflects what is on the box"

# computeStorage: a tree never fully sized is reported, not dropped silently (a tree with an
# earlier complete figure keeps it, stale: tests/test-storage-measure.sh, #510)
grep -q 'if (!r) { incomplete.push(d.label); continue; }' "$ROOT/scripts/server.js" \
    && grep -q 'if (err) return resolve(null);' "$ROOT/scripts/server.js" \
    && pass || fail "computeStorage must report trees it could not size as incomplete"

echo "home-size: ${PASS} passed, ${FAIL} failed"
[ $FAIL -eq 0 ] && exit 0 || exit 1
