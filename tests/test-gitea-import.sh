#!/bin/bash
###############################################################################
# Test: importing the mirrored git bundles into Gitea as read-only repos (#387).
# Offline: a STUB Gitea API (python, 127.0.0.1, kernel-picked port) that keeps its repos in
# a JSON file and makes a local bare repo per created repo; the importer pushes there
# (VALARK_GITEA_IMPORT_PUSH_BASE), so no real Gitea is needed. Real small bundles in a temp dir.
#
#  1. name mapping: owner--repo, odd characters, reserved endings, length, case collisions,
#     one-to-one and order-independent.
#  2. Gitea down -> quiet skip (exit 0); no token -> quiet skip; a world-readable token file
#     is chmod 600 before use.
#  3. fresh import: org created with its marker, repos created, marker topic, branches + tags
#     pushed, default branch, issues/wiki/PRs off, archived; unverified / tampered / truncated
#     bundles skipped with a reason; .part ignored; a foreign same-name repo left untouched.
#  4. second run: no API writes at all.
#  5. a newer bundle: un-archive, push (pruning a deleted branch), re-archive.
#  6. per-run bound (--max, --time-budget) -> exit 3, the next run resumes.
#  7. an organisation the importer did not make -> nothing written, exit 2.
#  8. the token never appears in output, logs or the state file; every API call carried it.
#  9. gitea.sh import: quiet skip when Gitea is stopped; the bot token bootstrap (stub binary)
#     writes import.token mode 600 and never prints it.
# 10. loop step 7d: off by default; on, it runs gitea.sh import --bundles <dir>.
###############################################################################
PASS=0; FAIL=0
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
. "$ROOT/tests/lib/ports.sh"
. "$ROOT/tests/lib/require-cmd.sh"
pass() { PASS=$((PASS + 1)); }
fail() { echo "FAIL: $1" >&2; FAIL=$((FAIL + 1)); }
require_python3 "gitea bundle import (stub Gitea API)"
require_cmd git "gitea bundle import (real bundles)"
require_cmd curl "gitea bundle import (stub readiness)"

T="$(mktemp -d)"; STUB_PID=""
cleanup() { stop_pids "$STUB_PID"; rm -rf "${T:?}"; }
trap cleanup EXIT
trap_signals
IMP="$ROOT/scripts/lib/gitea_import.py"
python3 -m py_compile "$IMP" && pass || fail "gitea_import.py must compile"
bash -n "$ROOT/scripts/services/gitea.sh" && pass || fail "gitea.sh must parse"

TOKEN="0123456789abcdef0123456789abcdef01234567"
export VALARK_STATE_DIR="$T/state" VALARK_GITEA_IMPORT_TOKEN_FILE="$T/state/import.token" \
       VALARK_GITEA_IMPORT_PUSH_BASE="$T/pushed" VALARK_GITEA_IMPORT_USER="valark-import"
unset VALARK_GITEA_IMPORT_ORG VALARK_GITEA_IMPORT_MAX VALARK_GITEA_IMPORT_BUDGET_S VALARK_GITEA_IMPORT_BUNDLES
mkdir -p "$T/state" "$T/pushed" "$T/b"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.example GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.example

# --- 1. name mapping ---------------------------------------------------------------------
python3 - "$ROOT/scripts/lib" <<'EOF' && pass || fail "name mapping"
import random, re, sys
sys.path.insert(0, sys.argv[1])
import gitea_import as g
assert g.base_name("acme/widget") == "acme--widget"
assert g.base_name("a-b/c.d_e") == "a-b--c.d_e"
odd = ["odd/my.repo.git", "x/y.wiki", "we/ird..name", "a--b/c", "sp ace/re po", "uni/cödé", "o/" + "r" * 120]
for s in odd:
    n = g.base_name(s)
    assert re.fullmatch(r".+-[0-9a-f]{8}", n), (s, n)
srcs = ["acme/widget", "ACME/widget", "Acme/Widget", "a/b--c", "a--b/c"] + odd
m = g.map_names(srcs)
low = [v.lower() for v in m.values()]
assert len(set(low)) == len(low), m                       # one-to-one, ignoring case
assert all(g._usable(v) and len(v) <= 100 for v in m.values()), m
assert m["ACME/widget"] == "ACME--widget"                  # first in sorted order keeps the plain name
assert m["acme/widget"].startswith("acme--widget-")
assert m["a/b--c"] == "a--b--c" and m["a--b/c"] != "a--b--c"
sh = srcs[:]; random.Random(4).shuffle(sh)
assert g.map_names(sh) == m                                # order-independent
st = g.map_names(["a/x", "A/x"], sticky={"a/x": "a--x", "gone/y": "gone--y"})
assert st["a/x"] == "a--x" and st["A/x"].startswith("A--x-") and "gone/y" not in st, st   # a name in use sticks
EOF

# --- bundles -----------------------------------------------------------------------------
mkrepo() {   # mkrepo DIR: a repo with main (2 commits), a feature branch and tag v1
    git init -q -b main "$1" && (cd "$1" && echo one > f && git add f && git commit -qm one \
        && git tag v1 && echo two >> f && git commit -qam two && git branch feature) >/dev/null
}
mkbundle() {   # mkbundle SRC_REPO OWNER/NAME [provenance=yes]
    mkdir -p "$T/b/${2%%/*}"
    git -C "$1" bundle create -q "$T/b/$2.bundle" --branches --tags 2>/dev/null
    [ "${3:-yes}" = yes ] && python3 - "$T/b/$2.bundle" "$2" <<'EOF'
import hashlib, json, os, sys
b = sys.argv[1]
d = hashlib.sha256(open(b, "rb").read()).hexdigest()
json.dump(dict(repository=sys.argv[2], default_branch="main", bytes=os.path.getsize(b), sha256=d,
               url="https://github.com/" + sys.argv[2], description="A test repo"), open(b + ".source.json", "w"))
EOF
}
mkrepo "$T/r1"
for n in acme/widget ACME/widget odd/my.repo.git foreign/repo; do mkbundle "$T/r1" "$n"; done
mkbundle "$T/r1" lone/unverified no
mkbundle "$T/r1" bad/tampered; printf 'x' >> "$T/b/bad/tampered.bundle"
mkbundle "$T/r1" bad/truncated
head -c 200 "$T/b/bad/truncated.bundle" > "$T/trunc" && mv "$T/trunc" "$T/b/bad/truncated.bundle"
python3 - "$T/b/bad/truncated.bundle" <<'EOF'
import hashlib, json, os, sys
b = sys.argv[1]; j = json.load(open(b + ".source.json"))
j.update(bytes=os.path.getsize(b), sha256=hashlib.sha256(open(b, "rb").read()).hexdigest())
json.dump(j, open(b + ".source.json", "w"))
EOF
mkdir -p "$T/b/x"; cp "$T/b/acme/widget.bundle" "$T/b/x/y.bundle.part"

# --- the stub Gitea API ------------------------------------------------------------------
cat > "$T/stub.py" <<'EOF'
import json, os, subprocess, sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
port, db_path, log_path, push_base, token = sys.argv[1:6]
def load():
    return json.load(open(db_path))
def save(d):
    json.dump(d, open(db_path, "w"))
class H(BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass
    def reply(self, code, obj=None):
        body = b"" if obj is None else json.dumps(obj).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)
    def handle_any(self, method):
        n = int(self.headers.get("Content-Length") or 0)
        body = json.loads(self.rfile.read(n) or b"null")
        p = self.path.split("?")[0]
        auth = self.headers.get("Authorization") or ""
        with open(log_path, "a") as f:
            f.write(json.dumps(dict(m=method, p=p, ok=auth == "token " + token, body=body)) + "\n")
        if p == "/api/v1/version":
            return self.reply(200, {"version": "28.4.0"})
        if auth != "token " + token:
            return self.reply(401, {"message": "token is required"})
        d = load(); parts = p.split("/")[3:]
        if parts[0] == "orgs" and len(parts) == 2 and method == "GET":
            o = d["orgs"].get(parts[1])
            return self.reply(200, o) if o else self.reply(404, {})
        if parts == ["orgs"] and method == "POST":
            d["orgs"][body["username"]] = dict(username=body["username"], description=body.get("description", ""))
            save(d); return self.reply(201, d["orgs"][body["username"]])
        if parts[0] == "orgs" and len(parts) == 3 and parts[2] == "repos" and method == "POST":
            full = parts[1] + "/" + body["name"]
            if any(k.lower() == full.lower() for k in d["repos"]):
                return self.reply(409, {"message": "repository already exists"})
            d["repos"][full] = dict(name=body["name"], full_name=full, description=body.get("description"),
                                    topics=[], archived=False, has_issues=True, default_branch="main")
            os.makedirs(os.path.join(push_base, parts[1]), exist_ok=True)
            subprocess.run(["git", "init", "-q", "--bare", os.path.join(push_base, full + ".git")], check=True)
            save(d); return self.reply(201, d["repos"][full])
        if parts[0] == "repos" and len(parts) >= 3:
            full = parts[1] + "/" + parts[2]
            r = next((v for k, v in d["repos"].items() if k.lower() == full.lower()), None)
            if r is None:
                return self.reply(404, {})
            if len(parts) == 3 and method == "GET":
                return self.reply(200, r)
            if len(parts) == 3 and method == "PATCH":
                r.update(body); save(d); return self.reply(200, r)
            if parts[3:] == ["topics"] and method == "PUT":
                if r["archived"]:
                    return self.reply(423, {"message": "repo is archived"})
                r["topics"] = body["topics"]; save(d); return self.reply(204)
        return self.reply(405, {})
    def do_GET(self): self.handle_any("GET")
    def do_POST(self): self.handle_any("POST")
    def do_PUT(self): self.handle_any("PUT")
    def do_PATCH(self): self.handle_any("PATCH")
ThreadingHTTPServer(("127.0.0.1", int(port)), H).serve_forever()
EOF
# A foreign repo of the same name the importer would pick, and an org someone else made.
printf '{"orgs":{"theirs":{"username":"theirs","description":"a team"}},"repos":{"mirror/foreign--repo":{"name":"foreign--repo","full_name":"mirror/foreign--repo","topics":["work"],"archived":false,"description":"ours, hands off"}}}\n' > "$T/db.json"
SP=$(free_port)
python3 -I "$T/stub.py" "$SP" "$T/db.json" "$T/api.log" "$T/pushed" "$TOKEN" >"$T/stub.out" 2>&1 &
STUB_PID=$!
for i in $(seq 1 40); do curl -sf -o /dev/null "http://127.0.0.1:$SP/api/v1/version" && break; sleep 0.25; done
export VALARK_GITEA_URL="http://127.0.0.1:$SP"
imp() { python3 "$IMP" run --bundles "$T/b" "$@" >"$T/out" 2>&1; }
writes() { python3 -c 'import json,sys; print(sum(1 for l in open(sys.argv[1]) if json.loads(l)["m"] != "GET"))' "$T/api.log" 2>/dev/null || echo 0; }
db() { python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print(eval(sys.argv[2]))' "$T/db.json" "$1"; }

# --- 2. Gitea down / no token / loose token file ------------------------------------------
VALARK_GITEA_URL="http://127.0.0.1:$(free_port)" python3 "$IMP" run --bundles "$T/b" >"$T/out" 2>&1; rc=$?
[ "$rc" = 0 ] && grep -q 'skipped: Gitea is not running' "$T/out" && pass || fail "Gitea down must be a quiet skip (rc=$rc: $(cat "$T/out"))"
[ "$(wc -l < "$T/out")" = 1 ] && pass || fail "Gitea down must print one line"
imp; rc=$?
[ "$rc" = 0 ] && grep -q 'no import token' "$T/out" && pass || fail "no token must be a quiet skip (rc=$rc)"
[ -s "$T/api.log" ] && [ "$(writes)" = 0 ] && pass || fail "no token: no API writes"
printf '%s\n' "$TOKEN" > "$VALARK_GITEA_IMPORT_TOKEN_FILE"; chmod 644 "$VALARK_GITEA_IMPORT_TOKEN_FILE"

# --- 3. fresh import -----------------------------------------------------------------------
: > "$T/api.log"
imp; rc=$?
[ "$rc" = 2 ] && pass || fail "a run with one failure must exit 2 (rc=$rc: $(cat "$T/out"))"
[ "$(stat -c %a "$VALARK_GITEA_IMPORT_TOKEN_FILE")" = 600 ] && pass || fail "a loose token file must be chmod 600"
grep -q '^summary: imported 3, refreshed 0, unchanged 0, skipped 3, failed 1, deferred 0' "$T/out" && pass || fail "fresh summary ($(grep summary "$T/out"))"
[ "$(db 'd["orgs"]["mirror"]["description"]')" != "" ] && db '"val-ark bundle import" in d["orgs"]["mirror"]["description"]' | grep -q True \
  && pass || fail "the org must be created with its marker"
for r in ACME--widget; do
    db "(lambda r: (r['archived'], r['topics'], r['default_branch'], r['has_issues'], r['has_wiki'], r['has_pull_requests']))(d['repos']['mirror/$r'])" \
      | grep -qx "(True, \['valark-bundle-import'\], 'main', False, False, False)" && pass || fail "$r must be archived, marked, main, units off ($(db "d['repos']['mirror/$r']"))"
done
A=$(python3 -c "import sys;sys.path.insert(0,'$ROOT/scripts/lib');import gitea_import as g;m=g.map_names(['acme/widget','ACME/widget','odd/my.repo.git']);print(m['acme/widget'], m['odd/my.repo.git'])")
read -r AW OD <<<"$A"
for r in "$AW" "$OD"; do db "d['repos']['mirror/$r']['archived']" | grep -qx True && pass || fail "mirror/$r must be imported + archived"; done
refs=$(git -C "$T/pushed/mirror/ACME--widget.git" for-each-ref --format='%(refname)' | sort | tr '\n' ' ')
[ "$refs" = "refs/heads/feature refs/heads/main refs/tags/v1 " ] && pass || fail "branches + tags must be pushed ($refs)"
[ "$(git -C "$T/pushed/mirror/ACME--widget.git" rev-parse main)" = "$(git -C "$T/r1" rev-parse main)" ] && pass || fail "main must match the bundle"
grep -q '^SKIPPED lone/unverified: UNVERIFIED' "$T/out" && pass || fail "a bundle with no provenance must be skipped as UNVERIFIED"
grep -q '^SKIPPED bad/tampered: sha256 differs\|^SKIPPED bad/tampered: size' "$T/out" && pass || fail "a tampered bundle must be skipped ($(grep tampered "$T/out"))"
grep -q "^SKIPPED bad/truncated: \(git bundle verify failed\|unreadable bundle\)" "$T/out" && pass || fail "a truncated bundle must be skipped (git bundle verify alone passes it) ($(grep truncated "$T/out"))"
grep -q 'x/y' "$T/out" "$T/api.log" && fail "a .part file must be ignored" || pass
grep -q '^FAILED foreign/repo: mirror/foreign--repo exists and was not made by the importer' "$T/out" && pass || fail "a foreign repo must be reported ($(grep foreign "$T/out"))"
grep '"m": "\(PATCH\|PUT\|POST\)"' "$T/api.log" | grep -q 'foreign' && fail "a foreign repo must never be written to" || pass
db "d['repos']['mirror/foreign--repo']" | grep -q "'archived': False" && pass || fail "the foreign repo must be unchanged"
[ -d "$T/pushed/mirror/foreign--repo.git" ] && fail "nothing may be pushed to a foreign repo" || pass
python3 -c 'import json,sys; sys.exit(0 if all(json.loads(l)["ok"] for l in open(sys.argv[1]) if json.loads(l)["p"] != "/api/v1/version") else 1)' "$T/api.log" \
  && pass || fail "every API call must carry the token"
ls -d /tmp/gitea-import-* "${TMPDIR:-/tmp}"/gitea-import-* 2>/dev/null | grep -q . && fail "temp work dirs must be removed" || pass
grep -q 'core.hooksPath=/dev/null' "$IMP" && grep -q '"fetch", "--quiet", "--no-tags", str(bundle)' "$IMP" && pass || fail "bundles must only be fetched into a bare repo with hooks off"

# --- 4. second run: nothing changed -> no API writes ----------------------------------------
: > "$T/api.log"
imp; rc=$?
[ "$(writes)" = 0 ] && pass || fail "an unchanged second run must make no API writes ($(writes): $(grep -v GET "$T/api.log" | head -3))"
grep -q '^summary: imported 0, refreshed 0, unchanged 3, skipped 3, failed 1' "$T/out" && pass || fail "second summary ($(grep summary "$T/out"))"
grep -q 'unchanged since' "$T/out" && pass || fail "a skipped bundle that did not change is not re-read"

# --- 5. a newer bundle is refreshed --------------------------------------------------------
(cd "$T/r1" && echo three >> f && git commit -qam three && git branch -D feature -q) >/dev/null
sleep 1; mkbundle "$T/r1" ACME/widget
: > "$T/api.log"
imp; rc=$?
grep -q '^REFRESHED ACME/widget -> mirror/ACME--widget' "$T/out" && pass || fail "a newer bundle must be refreshed ($(cat "$T/out"))"
[ "$(git -C "$T/pushed/mirror/ACME--widget.git" rev-parse main)" = "$(git -C "$T/r1" rev-parse main)" ] && pass || fail "the refresh must push the new main"
git -C "$T/pushed/mirror/ACME--widget.git" rev-parse -q --verify refs/heads/feature >/dev/null && fail "a branch gone from the bundle must be pruned" || pass
seq=$(python3 -c 'import json,sys; print(" ".join(str(json.loads(l)["body"].get("archived")) for l in open(sys.argv[1]) if json.loads(l)["m"] == "PATCH"))' "$T/api.log")
[ "$seq" = "False True" ] && pass || fail "a refresh must un-archive, then re-archive ($seq)"
db "d['repos']['mirror/ACME--widget']['archived']" | grep -qx True && pass || fail "refreshed repo must end archived"

# --- 6. per-run bound and resume ----------------------------------------------------------
for n in more/one more/two more/three; do mkbundle "$T/r1" "$n"; done
mv "$T/b/foreign" "$T/foreign-away"
imp --max 1; rc=$?
[ "$rc" = 3 ] && grep -q 'imported 1,.*deferred 2' "$T/out" && pass || fail "--max 1 must import one, defer two, exit 3 (rc=$rc $(grep summary "$T/out"))"
imp --time-budget 0; rc=$?
[ "$rc" = 3 ] && grep -q 'imported 0,.*deferred 2' "$T/out" && pass || fail "a spent time budget must defer, exit 3 (rc=$rc $(grep summary "$T/out"))"
imp; rc=$?
[ "$rc" = 0 ] && grep -q 'imported 2,' "$T/out" && pass || fail "the next run must resume the deferred ones (rc=$rc $(grep summary "$T/out"))"
python3 "$IMP" status | grep -qx '6 source repos browsable in Gitea (organisation mirror)' && pass || fail "status line ($(python3 "$IMP" status))"
# A later bundle whose plain name clashes (case) with a repo already in use never takes it over.
before=$(git -C "$T/pushed/mirror/ACME--widget.git" rev-parse main)
mkdir -p "$T/r2"; mkrepo "$T/r2"; mkbundle "$T/r2" Acme/widget
imp; rc=$?
grep -q '^IMPORTED Acme/widget -> mirror/Acme--widget-[0-9a-f]\{8\}$' "$T/out" && pass || fail "a new case-clashing bundle must get a hashed name ($(grep Acme/ "$T/out"))"
[ "$(git -C "$T/pushed/mirror/ACME--widget.git" rev-parse main)" = "$before" ] && pass || fail "a repo in use must not be taken over by a later bundle"

# --- 7. an organisation the importer did not make ----------------------------------------
: > "$T/api.log"
rm -f "$T/state/gitea-import.json"
python3 "$IMP" run --bundles "$T/b" --org theirs >"$T/out" 2>&1; rc=$?
[ "$rc" = 2 ] && grep -q "FAILED organisation theirs: organisation 'theirs' exists and was not made by the importer" "$T/out" \
  && pass || fail "a foreign org must stop the import (rc=$rc $(head -2 "$T/out"))"
[ "$(writes)" = 0 ] && pass || fail "a foreign org must see no writes"
python3 "$IMP" run --bundles "$T/b" --org 'bad/org' >"$T/out" 2>&1; [ $? = 64 ] && pass || fail "an invalid org name is a usage error"

# --- 8. the token stays secret --------------------------------------------------------------
grep -rq "$TOKEN" "$T/out" "$T/state/gitea-import.json" "$T/stub.out" 2>/dev/null && fail "the token must not be printed or stored in state" || pass
grep -q 'GIT_CONFIG_VALUE_0' "$IMP" && ! grep -q '"-c", "http.extraHeader' "$IMP" && pass || fail "git auth must go through the environment, not argv"
python3 - "$ROOT/scripts/lib" "$TOKEN" <<'EOF' && pass || fail "error text must be scrubbed of the token"
import base64, sys
sys.path.insert(0, sys.argv[1]); import gitea_import as g
x = g.Gitea("http://h.example", sys.argv[2], "valark-import")
cred = base64.b64encode(f"valark-import:{sys.argv[2]}".encode()).decode()
s = x.scrub(f"fatal: auth {sys.argv[2]} / Basic {cred}")
assert sys.argv[2] not in s and cred not in s, s
EOF

# --- 9. gitea.sh import ---------------------------------------------------------------------
GS="$T/gs"; mkdir -p "$GS/state"
plat=linux-x86_64; case "$(uname -m)" in aarch64|arm64) plat=linux-arm64 ;; esac
mkdir -p "$GS/tools/$plat/gitea"
cat > "$GS/tools/$plat/gitea/gitea" <<EOF
#!/bin/sh
echo "\$*" >> "$GS/argv"
case "\$*" in
  *"admin user create"*) exit 0 ;;
  *"generate-access-token"*) echo "$TOKEN"; exit 0 ;;
esac
exit 0
EOF
chmod +x "$GS/tools/$plat/gitea/gitea"
gsh() { VAL_ARK_DATA="$GS" VAL_ARK_CONFIG="$GS/none.env" VALARK_TOOLS_DIR="$GS/tools" VALARK_STATE_DIR="$GS/state" \
        VALARK_GITEA_IMPORT_TOKEN_FILE= VALARK_GITEA_URL="http://127.0.0.1:$(free_port)" FORCE_COLOR=0 \
        bash "$ROOT/scripts/services/gitea.sh" "$@"; }
out=$(gsh import --bundles "$T/b" 2>&1); rc=$?
[ "$rc" = 0 ] && echo "$out" | grep -q 'import skipped: Gitea is not running' && pass || fail "gitea.sh import must skip quietly when stopped (rc=$rc: $out)"
[ -e "$GS/argv" ] && fail "a stopped Gitea must not make a token" || pass
mkdir -p "$GS/state/services/gitea"; echo $$ > "$GS/state/services/gitea/gitea.pid"   # "running": this shell's pid
out=$(gsh import --bundles "$T/b" 2>&1); rc=$?
TF="$GS/state/services/gitea/import.token"
[ "$(cat "$TF" 2>/dev/null)" = "$TOKEN" ] && [ "$(stat -c %a "$TF")" = 600 ] && pass || fail "the import token must land in import.token, mode 600 ($out)"
echo "$out" | grep -q "$TOKEN" && fail "gitea.sh import must never print the token" || pass
grep -q 'admin user create .*--username valark-import --user-type bot' "$GS/argv" && pass || fail "the import account must be a bot ($(cat "$GS/argv"))"
grep -q 'generate-access-token .*--scopes write:organization,write:repository --raw' "$GS/argv" && pass || fail "the token needs only org + repo write scopes"
echo "$out" | grep -q 'gitea import skipped: Gitea is not running' && pass || fail "the importer then probes the API (stub URL here is down: $out)"
: > "$GS/argv"; gsh import --bundles "$T/b" >/dev/null 2>&1
[ -s "$GS/argv" ] && fail "an existing token must be reused, not remade" || pass

# --- 10. loop step 7d ----------------------------------------------------------------------
F="$T/fake"; mkdir -p "$F/services"
printf 'echo "gitea.sh $*" >> "%s/loop.trace"; echo "summary: imported 1, refreshed 0"; exit 3\n' "$T" > "$F/services/gitea.sh"
H="$T/loop-harness.sh"
cat > "$H" <<EOF
export VAL_ARK_DATA="$T/ldata" VAL_ARK_CONFIG="$T/empty.env"; mkdir -p "$T/ldata"; : > "$T/empty.env"
unset VALARK_GITEA_IMPORT VALARK_GITEA_IMPORT_BUNDLES _VALARK_ENV_LOADED
. "$ROOT/scripts/loop.sh"
_DIR="$F"
EOF
out=$(bash -c ". '$H'; gitea_import" 2>&1)
echo "$out" | grep -q 'gitea bundle import off' && [ ! -e "$T/loop.trace" ] && pass || fail "7d must be off by default ($out)"
out=$(bash -c ". '$H'; VALARK_GITEA_IMPORT=1; gitea_import" 2>&1)
echo "$out" | grep -q 'set VALARK_GITEA_IMPORT_BUNDLES' && pass || fail "7d without a bundle folder must say why"
out=$(bash -c ". '$H'; VALARK_GITEA_IMPORT=1 VALARK_GITEA_IMPORT_BUNDLES='$T/b'; gitea_import; echo rc=\$?" 2>&1)
grep -qx "gitea.sh import --bundles $T/b" "$T/loop.trace" 2>/dev/null && pass || fail "7d must run gitea.sh import --bundles ($(cat "$T/loop.trace" 2>/dev/null))"
echo "$out" | grep -q 'summary: imported 1' && echo "$out" | grep -q 'wait for the next cycle' && echo "$out" | grep -q 'rc=0' \
  && pass || fail "7d must show the summary, note deferred work and never fail the cycle ($out)"
grep -q 'step "7d\. .*gitea_import$' "$ROOT/scripts/loop.sh" && pass || fail "loop_once must call gitea_import as step 7d"

echo "gitea-import: ${PASS} passed, ${FAIL} failed"
[ $FAIL -eq 0 ] && exit 0 || exit 1
