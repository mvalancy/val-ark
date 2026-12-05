#!/bin/bash
###############################################################################
# Test: importing the mirrored git bundles into Gitea as read-only repos (#387).
# Offline: a STUB Gitea (python, 127.0.0.1, kernel-picked port) that keeps its API state in a
# JSON file and serves git over HTTP through `git http-backend`, with Basic auth by token and
# a pre-receive hook that behaves like Gitea's (no push to an archived repo, never delete the
# default branch). Real small bundles in a temp dir; a `git` wrapper on PATH logs every argv.
#
#  1. name mapping: owner--repo, odd characters, reserved endings, length, case collisions,
#     one-to-one, order-independent, names in use stick.
#  2. refusals and quiet skips: Gitea down; no token; a loose token file is chmod 600; a plain
#     http URL to another host; a second run while one holds the lock; REQUIRE_SIGNIN (401 on
#     /version) still counts as running.
#  3. fresh import over HTTP: org + marker, repos, topic, branches + tags, default branch, units
#     off, archived; unverified / tampered / truncated bundles skipped; .part ignored; a foreign
#     same-name repo untouched.
#  4. second run: no API writes.  5. a newer bundle: un-archive, push (prune), re-archive.
#  6. upstream renamed master -> main: the refresh moves the default branch first.
#  7. a failed push still leaves the repo archived.  8. a created-but-unmarked repo (topics PUT
#     failed) is finished next run.  9. not enough disk -> deferred, exit 3.  10. a redirect is
#     refused (the token is never sent on).  11. a revoked token -> exit 77.
# 12. per-run bound + resume; a run killed mid-bundle (TERM: cleans up; KILL: the next start
#     cleans up) and the cut-off bundle goes to the back of the queue.
# 13. state lost + a repo that holds another source (website differs) is left alone.
# 14. the token never shows in argv, output, state, logs or a temp repo config.
# 15. gitea.sh import: quiet skip when stopped; bot token bootstrap; an account that is not a
#     bot is refused; a rejected token is re-minted (dated name when the fixed one is taken).
# 16. loop step 7d: off by default; on, it runs gitea.sh import --bundles <dir>; log rotation.
###############################################################################
PASS=0; FAIL=0
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
. "$ROOT/tests/lib/ports.sh"
. "$ROOT/tests/lib/require-cmd.sh"
pass() { PASS=$((PASS + 1)); }
fail() { echo "FAIL: $1" >&2; FAIL=$((FAIL + 1)); }
require_python3 "gitea bundle import (stub Gitea)"
require_cmd git "gitea bundle import (real bundles, git http-backend)"
require_cmd curl "gitea bundle import (stub readiness)"
require_cmd flock "gitea bundle import (one run at a time)"

T="$(mktemp -d)"; STUB_PID=""; IMP_PID=""
cleanup() { stop_pids "$STUB_PID" "$IMP_PID" "$(cat "$T/stall.pid" 2>/dev/null)"; rm -rf "${T:?}"; }
trap cleanup EXIT
trap_signals
IMP="$ROOT/scripts/lib/gitea_import.py"
python3 -m py_compile "$IMP" && pass || fail "gitea_import.py must compile"
bash -n "$ROOT/scripts/services/gitea.sh" && pass || fail "gitea.sh must parse"

TOKEN="0123456789abcdef0123456789abcdef01234567"
CRED=$(printf 'valark-import:%s' "$TOKEN" | base64 -w0)
export VALARK_STATE_DIR="$T/state" VALARK_GITEA_IMPORT_TOKEN_FILE="$T/state/import.token" \
       VALARK_GITEA_IMPORT_USER="valark-import"
unset VALARK_GITEA_IMPORT_ORG VALARK_GITEA_IMPORT_MAX VALARK_GITEA_IMPORT_BUDGET_S VALARK_GITEA_IMPORT_BUNDLES \
      VALARK_GITEA_IMPORT_RESERVE_BYTES VALARK_GITEA_IMPORT_TIMEOUT
mkdir -p "$T/state" "$T/repos" "$T/b" "$T/flags" "$T/bin"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.example GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.example
echo "$TOKEN" > "$T/tokens"

# A git wrapper for the importer only: logs argv, can stall one fetch, and checks a pushed-from
# temp repo's config for the token.
REAL_GIT="$(command -v git)"
cat > "$T/bin/git" <<EOF
#!/bin/bash
printf '%s\n' "\$*" >> "$T/argv.log"
echo "\${VALARK_GITEA_IMPORT_TIMEOUT:-}" >> "$T/tlimit.log"
if [ -n "\${STALL_MATCH:-}" ] && [[ "\$*" == *" fetch "*"\$STALL_MATCH"* ]]; then
    echo \$\$ > "$T/stall.pid"; exec sleep 60
fi
"$REAL_GIT" "\$@"; rc=\$?
for a in "\$@"; do [ -f "\$a/config" ] && grep -q "$TOKEN" "\$a/config" && echo "LEAK \$a" >> "$T/leak.log"; done
exit \$rc
EOF
chmod +x "$T/bin/git"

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
assert g.url_allowed("http://127.0.0.1:3300") and g.url_allowed("https://git.example")
assert not g.url_allowed("http://10.0.0.5:3300") and not g.url_allowed("ftp://127.0.0.1")
EOF

# --- bundles -----------------------------------------------------------------------------
mkrepo() {   # mkrepo DIR [branch]: a repo with BRANCH (2 commits), a feature branch and tag v1
    git init -q -b "${2:-main}" "$1" && (cd "$1" && echo one > f && git add f && git commit -qm one \
        && git tag v1 && echo two >> f && git commit -qam two && git branch feature) >/dev/null
}
mkbundle() {   # mkbundle SRC_REPO OWNER/NAME [provenance=yes] [bundle dir]
    local d="${4:-$T/b}"
    mkdir -p "$d/${2%%/*}"
    git -C "$1" bundle create -q "$d/$2.bundle" --branches --tags 2>/dev/null
    [ "${3:-yes}" = yes ] && python3 - "$d/$2.bundle" "$2" <<'EOF'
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

# --- the stub Gitea ----------------------------------------------------------------------
cat > "$T/stub.py" <<'EOF'
import base64, json, os, subprocess, sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
port, db_path, log_path, root, tokfile, flags, user = sys.argv[1:8]
ZERO = "0" * 40
HOOK = """#!/bin/sh
[ -f archived ] && { echo "stub: repo is archived" >&2; exit 1; }
[ -f "$FLAGS/failpush" ] && { echo "stub: push refused" >&2; exit 1; }
head=$(git symbolic-ref -q HEAD)
while read old new ref; do
  if [ "$new" = "%s" ] && [ "$ref" = "$head" ]; then echo "stub: refusing to delete the default branch $ref" >&2; exit 1; fi
done
exit 0
""" % ZERO
def flag(n): return os.path.exists(os.path.join(flags, n))
def tokens(): return set(open(tokfile).read().split())
def load(): return json.load(open(db_path))
def save(d): json.dump(d, open(db_path, "w"))
def bare(full): return os.path.join(root, full + ".git")
def sh(*a, **k): return subprocess.run(list(a), capture_output=True, **k)
class H(BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def log(self, **k):
        with open(log_path, "a") as f: f.write(json.dumps(k) + "\n")
    def reply(self, code, obj=None, headers=()):
        body = b"" if obj is None else (obj if isinstance(obj, bytes) else json.dumps(obj).encode())
        self.send_response(code)
        for k, v in headers: self.send_header(k, v)
        if not any(k.lower() == "content-type" for k, _ in headers): self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers(); self.wfile.write(body)
    def body(self):
        if self.headers.get("Transfer-Encoding", "").lower() == "chunked":
            data = b""
            while True:
                n = int(self.rfile.readline().strip(), 16)
                if n == 0: self.rfile.readline(); return data
                data += self.rfile.read(n); self.rfile.readline()
        return self.rfile.read(int(self.headers.get("Content-Length") or 0))
    def git(self, method, path, qs):
        auth = self.headers.get("Authorization", "")
        ok = any(auth == "Basic " + base64.b64encode(f"{user}:{t}".encode()).decode() for t in tokens())
        self.log(m=method, p=path, git=True, ok=ok)
        if not ok:
            return self.reply(401, b"", [("WWW-Authenticate", 'Basic realm="stub"')])
        data = self.body()
        env = dict(os.environ, GIT_PROJECT_ROOT=root, GIT_HTTP_EXPORT_ALL="1", PATH_INFO=path, QUERY_STRING=qs,
                   REQUEST_METHOD=method, CONTENT_TYPE=self.headers.get("Content-Type", ""), REMOTE_USER=user,
                   REMOTE_ADDR="127.0.0.1", CONTENT_LENGTH=str(len(data)), FLAGS=flags)
        if self.headers.get("Content-Encoding"): env["HTTP_CONTENT_ENCODING"] = self.headers["Content-Encoding"]
        out = sh("git", "http-backend", input=data, env=env).stdout
        head, _, rest = out.partition(b"\r\n\r\n")
        status, hdrs = 200, []
        for line in head.split(b"\r\n"):
            if b":" not in line: continue
            k, v = line.split(b":", 1)
            if k.strip().lower() == b"status": status = int(v.split()[0])
            else: hdrs.append((k.strip().decode(), v.strip().decode()))
        self.reply(status, rest, hdrs)
    def api(self, method, p):
        data = self.body()
        body = json.loads(data or b"null")
        auth = self.headers.get("Authorization") or ""
        ok = auth.startswith("token ") and auth[6:] in tokens()
        self.log(m=method, p=p, ok=ok, body=body)
        if p == "/api/v1/version":
            return self.reply(401, {}) if flag("signin") and not ok else self.reply(200, {"version": "28.4.0"})
        if p == "/api/v1/catch":
            return self.reply(200, {})
        if not ok:
            return self.reply(401, {"message": "token is required"})
        d = load(); parts = p.split("/")[3:]
        if parts == ["orgs", "hop"]:
            return self.reply(302, {}, [("Location", "/api/v1/catch")])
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
            d["repos"][full] = dict(name=body["name"], full_name=full, description=body.get("description"), website="",
                                    topics=[], archived=False, has_issues=True, default_branch="main")
            os.makedirs(os.path.dirname(bare(full)), exist_ok=True)
            sh("git", "init", "-q", "--bare", "-b", "main", bare(full))
            with open(os.path.join(bare(full), "hooks", "pre-receive"), "w") as f: f.write(HOOK)
            os.chmod(os.path.join(bare(full), "hooks", "pre-receive"), 0o755)
            save(d); return self.reply(201, d["repos"][full])
        if parts[0] == "repos" and len(parts) >= 3:
            full = next((k for k in d["repos"] if k.lower() == (parts[1] + "/" + parts[2]).lower()), None)
            if full is None: return self.reply(404, {})
            r = d["repos"][full]
            if len(parts) == 3 and method == "GET": return self.reply(200, r)
            if len(parts) == 3 and method == "PATCH":
                if "default_branch" in body:   # like Gitea: only to a branch that exists (or an empty repo)
                    b = body.pop("default_branch")
                    if sh("git", "-C", bare(full), "rev-parse", "-q", "--verify", "refs/heads/" + b).returncode == 0:
                        sh("git", "-C", bare(full), "symbolic-ref", "HEAD", "refs/heads/" + b); r["default_branch"] = b
                arch = body.pop("archived", None)
                r.update(body)
                if arch is not None:
                    r["archived"] = arch
                    m = os.path.join(bare(full), "archived")
                    open(m, "w").close() if arch else (os.path.exists(m) and os.remove(m))
                save(d); return self.reply(200, r)
            if parts[3:] == ["topics"] and method == "PUT":
                if r["archived"]: return self.reply(423, {"message": "repo is archived"})
                if flag("failtopics"): return self.reply(500, {"message": "stub: topics failed"})
                r["topics"] = body["topics"]; save(d); return self.reply(204)
        return self.reply(405, {})
    def route(self, method):
        p, _, qs = self.path.partition("?")
        if p.startswith("/api/v1/"): return self.api(method, p)
        if ".git/" in p: return self.git(method, p, qs)
        return self.reply(404, {})
    def do_GET(self): self.route("GET")
    def do_POST(self): self.route("POST")
    def do_PUT(self): self.route("PUT")
    def do_PATCH(self): self.route("PATCH")
ThreadingHTTPServer(("127.0.0.1", int(port)), H).serve_forever()
EOF
# A foreign repo of the same name the importer would pick, and an org someone else made.
printf '{"orgs":{"theirs":{"username":"theirs","description":"a team"}},"repos":{"mirror/foreign--repo":{"name":"foreign--repo","full_name":"mirror/foreign--repo","topics":["work"],"archived":false,"website":"","description":"ours, hands off"}}}\n' > "$T/db.json"
SP=$(free_port)
python3 -I "$T/stub.py" "$SP" "$T/db.json" "$T/api.log" "$T/repos" "$T/tokens" "$T/flags" valark-import >"$T/stub.out" 2>&1 &
STUB_PID=$!
for i in $(seq 1 40); do curl -sf -o /dev/null "http://127.0.0.1:$SP/api/v1/version" && break; sleep 0.25; done
export VALARK_GITEA_URL="http://127.0.0.1:$SP"
imp() { PATH="$T/bin:$PATH" python3 "$IMP" run --bundles "$T/b" "$@" >"$T/out" 2>&1; }
writes() { python3 -c 'import json,sys; print(sum(1 for l in open(sys.argv[1]) if json.loads(l)["m"] != "GET" and not json.loads(l).get("git")))' "$T/api.log" 2>/dev/null || echo 0; }
db() { python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print(eval(sys.argv[2]))' "$T/db.json" "$1"; }
refs() { git -C "$T/repos/mirror/$1.git" for-each-ref --format='%(refname)' | sort | tr '\n' ' '; }
head_of() { git -C "$T/repos/mirror/$1.git" symbolic-ref HEAD; }

# --- 2. refusals and quiet skips ---------------------------------------------------------
VALARK_GITEA_URL="http://127.0.0.1:$(free_port)" python3 "$IMP" run --bundles "$T/b" >"$T/out" 2>&1; rc=$?
[ "$rc" = 0 ] && grep -q 'skipped: Gitea is not running' "$T/out" && [ "$(wc -l < "$T/out")" = 1 ] && pass || fail "Gitea down must be a one-line quiet skip (rc=$rc: $(cat "$T/out"))"
imp; rc=$?
[ "$rc" = 0 ] && grep -q 'no import token' "$T/out" && pass || fail "no token must be a quiet skip (rc=$rc)"
[ "$(writes)" = 0 ] && pass || fail "no token: no API writes"
VALARK_GITEA_URL="http://10.0.0.5:3300" python3 "$IMP" run --bundles "$T/b" >"$T/out" 2>&1; rc=$?
[ "$rc" = 64 ] && grep -q 'must be http to 127.0.0.1' "$T/out" && pass || fail "a plain-http URL to another host must be refused (rc=$rc: $(cat "$T/out"))"
printf '%s\n' "$TOKEN" > "$VALARK_GITEA_IMPORT_TOKEN_FILE"; chmod 644 "$VALARK_GITEA_IMPORT_TOKEN_FILE"
exec 9>"$T/state/gitea-import.lock"; flock -n 9
imp; rc=$?
[ "$rc" = 0 ] && grep -q 'another import is running' "$T/out" && pass || fail "a second run must skip while one holds the lock (rc=$rc: $(cat "$T/out"))"
exec 9>&-

# --- 3. fresh import ------------------------------------------------------------------------
: > "$T/api.log"
imp; rc=$?
[ "$rc" = 2 ] && pass || fail "a run with one failure must exit 2 (rc=$rc: $(cat "$T/out"))"
[ "$(stat -c %a "$VALARK_GITEA_IMPORT_TOKEN_FILE")" = 600 ] && pass || fail "a loose token file must be chmod 600"
grep -q '^summary: imported 3, refreshed 0, unchanged 0, skipped 3, failed 1, deferred 0' "$T/out" && pass || fail "fresh summary ($(cat "$T/out"))"
db '"val-ark bundle import" in d["orgs"]["mirror"]["description"]' | grep -qx True && pass || fail "the org must be created with its marker"
db "(lambda r: (r['archived'], r['topics'], r['default_branch'], r['has_issues'], r['has_wiki'], r['has_pull_requests'], r['website']))(d['repos']['mirror/ACME--widget'])" \
  | grep -qx "(True, \['valark-bundle-import'\], 'main', False, False, False, 'https://github.com/ACME/widget')" && pass || fail "ACME--widget must be archived, marked, main, units off ($(db "d['repos']['mirror/ACME--widget']"))"
A=$(python3 -c "import sys;sys.path.insert(0,'$ROOT/scripts/lib');import gitea_import as g;m=g.map_names(['acme/widget','ACME/widget','odd/my.repo.git']);print(m['acme/widget'], m['odd/my.repo.git'])")
read -r AW OD <<<"$A"
for r in "$AW" "$OD"; do db "d['repos']['mirror/$r']['archived']" | grep -qx True && pass || fail "mirror/$r must be imported + archived"; done
[ "$(refs ACME--widget)" = "refs/heads/feature refs/heads/main refs/tags/v1 " ] && pass || fail "branches + tags must be pushed over HTTP ($(refs ACME--widget))"
[ "$(git -C "$T/repos/mirror/ACME--widget.git" rev-parse main)" = "$(git -C "$T/r1" rev-parse main)" ] && pass || fail "main must match the bundle"
python3 -c 'import json,sys; L=[json.loads(l) for l in open(sys.argv[1])]; g=[x for x in L if x.get("git")]; sys.exit(0 if g and all(x["ok"] for x in g) and any("receive-pack" in x["p"] for x in g) else 1)' "$T/api.log" \
  && pass || fail "git must push through http-backend with the Basic token header"
grep -q '^SKIPPED lone/unverified: UNVERIFIED' "$T/out" && pass || fail "a bundle with no provenance must be skipped as UNVERIFIED"
grep -q '^SKIPPED bad/tampered: \(sha256 differs\|size\)' "$T/out" && pass || fail "a tampered bundle must be skipped ($(grep tampered "$T/out"))"
grep -q "^SKIPPED bad/truncated: \(git bundle verify failed\|unreadable bundle\)" "$T/out" && pass || fail "a truncated bundle must be skipped ($(grep truncated "$T/out"))"
grep -q 'x/y' "$T/out" "$T/api.log" && fail "a .part file must be ignored" || pass
grep -q '^FAILED foreign/repo: mirror/foreign--repo exists and was not made by the importer' "$T/out" && pass || fail "a foreign repo must be reported ($(grep foreign "$T/out"))"
grep '"m": "\(PATCH\|PUT\|POST\)"' "$T/api.log" | grep -q 'foreign' && fail "a foreign repo must never be written to" || pass
[ -d "$T/repos/mirror/foreign--repo.git" ] && fail "nothing may be pushed to a foreign repo" || pass
python3 -c 'import json,sys; sys.exit(0 if all(json.loads(l)["ok"] for l in open(sys.argv[1]) if json.loads(l)["p"] != "/api/v1/version") else 1)' "$T/api.log" \
  && pass || fail "every API call must carry the token"
[ -z "$(ls -A "$T/state/gitea-import.tmp" 2>/dev/null)" ] && pass || fail "the scratch copy must be removed ($(ls "$T/state/gitea-import.tmp"))"
grep -q 'fetch.fsckObjects=true' "$T/argv.log" && grep -q 'core.hooksPath=/dev/null' "$T/argv.log" && grep -q 'http.followRedirects=false' "$T/argv.log" \
  && grep -q 'credential.helper=' "$T/argv.log" && pass || fail "git must run with fsck on, hooks off, no redirects, no credential helper"
grep -q ' checkout\| clone ' "$T/argv.log" && fail "a bundle must never be checked out" || pass

# --- 3b. a bundle with a `.git` tree entry: git < 2.46 ignores fetch.fsckObjects for bundles ---
git init -q -b main "$T/r4"
blob=$(echo x | git -C "$T/r4" hash-object -w --stdin)
inner=$(printf '100644 blob %s\tconfig\n' "$blob" | git -C "$T/r4" mktree)
tree=$(printf '040000 tree %s\t.git\n100644 blob %s\tf\n' "$inner" "$blob" | git -C "$T/r4" mktree)
git -C "$T/r4" update-ref refs/heads/main "$(git -C "$T/r4" commit-tree "$tree" -m evil)"
mkbundle "$T/r4" evil/dotgit
imp
# git >= 2.46 already refuses it during the fetch (fetch.fsckObjects now applies to bundles);
# older git accepts the fetch and the importer's own fsck --strict refuses it. Either way: skipped.
grep -Eq '^SKIPPED evil/dotgit: (git fsck --strict failed|unreadable bundle .*hasDotgit)' "$T/out" && pass || fail "a bundle with a .git tree entry must be skipped, by the fetch's fsck (git >= 2.46) or fsck --strict ($(grep evil "$T/out"))"
{ grep -q 'evil' "$T/db.json" || [ -d "$T/repos/mirror/evil--dotgit.git" ]; } && fail "nothing may be created or pushed for it" || pass

# --- 4. second run: nothing changed -> no API writes ----------------------------------------
: > "$T/api.log"
imp; rc=$?
[ "$(writes)" = 0 ] && pass || fail "an unchanged second run must make no API writes ($(writes))"
grep -q '^summary: imported 0, refreshed 0, unchanged 3, skipped 4, failed 1' "$T/out" && pass || fail "second summary ($(grep summary "$T/out"))"
grep -q 'unchanged since' "$T/out" && pass || fail "a skipped bundle that did not change is not re-read"
touch "$T/flags/signin"
imp; grep -q 'unchanged 3' "$T/out" && pass || fail "REQUIRE_SIGNIN (401 on /version) must still count as running ($(cat "$T/out"))"
rm -f "$T/flags/signin"
mv "$T/b/foreign" "$T/foreign-away"   # from here on every run is about our own repos

# --- 5. a newer bundle is refreshed --------------------------------------------------------
(cd "$T/r1" && echo three >> f && git commit -qam three && git branch -D feature -q) >/dev/null
sleep 1; mkbundle "$T/r1" ACME/widget
: > "$T/api.log"
imp; rc=$?
grep -q '^REFRESHED ACME/widget -> mirror/ACME--widget' "$T/out" && pass || fail "a newer bundle must be refreshed ($(cat "$T/out"))"
[ "$(git -C "$T/repos/mirror/ACME--widget.git" rev-parse main)" = "$(git -C "$T/r1" rev-parse main)" ] && pass || fail "the refresh must push the new main"
[ "$(refs ACME--widget)" = "refs/heads/main refs/tags/v1 " ] && pass || fail "a branch gone from the bundle must be pruned ($(refs ACME--widget))"
seq=$(python3 -c 'import json,sys; print(" ".join(str(json.loads(l)["body"].get("archived")) for l in open(sys.argv[1]) if json.loads(l)["m"] == "PATCH"))' "$T/api.log")
[ "$seq" = "False True" ] && pass || fail "a refresh must un-archive, then re-archive ($seq)"

# --- 6. upstream renamed master -> main ----------------------------------------------------
mkrepo "$T/r3" master; mkbundle "$T/r3" ren/proj
imp
[ "$(head_of ren--proj)" = refs/heads/master ] && pass || fail "a master-only bundle must get master as default ($(head_of ren--proj))"
# the stub refuses to delete the default branch, like Gitea (negative control for the hook)
git -C "$T/r3" -c "http.extraHeader=Authorization: Basic $CRED" push -q "$VALARK_GITEA_URL/mirror/ren--proj.git" :refs/heads/master >/dev/null 2>"$T/hook.err"
grep -q 'archived\|refusing to delete' "$T/hook.err" && pass || fail "the stub must refuse a push to an archived repo / deleting the default ($(cat "$T/hook.err"))"
(cd "$T/r3" && git branch -m master main && echo more >> f && git commit -qam more) >/dev/null
sleep 1; mkbundle "$T/r3" ren/proj
: > "$T/api.log"
imp
grep -q '^REFRESHED ren/proj' "$T/out" && pass || fail "a renamed default branch must refresh ($(grep ren/ "$T/out"))"
[ "$(head_of ren--proj)" = refs/heads/main ] && [ "$(refs ren--proj)" = "refs/heads/feature refs/heads/main refs/tags/v1 " ] \
  && pass || fail "the default must move to main and master be pruned ($(head_of ren--proj); $(refs ren--proj))"
db "d['repos']['mirror/ren--proj']['archived']" | grep -qx True && pass || fail "the renamed repo must end archived"

# --- 7. a failed push still leaves the repo archived --------------------------------------
touch "$T/flags/failpush"
(cd "$T/r1" && echo four >> f && git commit -qam four) >/dev/null; sleep 1; mkbundle "$T/r1" ACME/widget
imp; rc=$?
[ "$rc" = 2 ] && grep -q '^FAILED ACME/widget: git push' "$T/out" && pass || fail "a refused push must fail the bundle (rc=$rc: $(grep ACME "$T/out"))"
db "d['repos']['mirror/ACME--widget']['archived']" | grep -qx True && pass || fail "a repo the importer opened must be archived again after a failure"
rm -f "$T/flags/failpush"
imp; grep -q '^REFRESHED ACME/widget' "$T/out" && pass || fail "the failed refresh must be retried next run"

# --- 8. created but not marked (topics PUT failed) -----------------------------------------
touch "$T/flags/failtopics"; mkbundle "$T/r1" orph/x
imp; grep -q '^FAILED orph/x: PUT /repos/mirror/orph--x/topics: HTTP 500' "$T/out" && pass || fail "a failed topics PUT must fail the bundle ($(grep orph "$T/out"))"
db "(d['repos']['mirror/orph--x']['archived'], d['repos']['mirror/orph--x']['topics'])" | grep -qx "(True, \[\])" && pass || fail "the half-made repo must be archived, unmarked"
rm -f "$T/flags/failtopics"
imp; grep -q '^REFRESHED orph/x' "$T/out" && db "d['repos']['mirror/orph--x']['topics']" | grep -q valark-bundle-import \
  && pass || fail "a repo the state file says we created must be finished next run ($(grep orph "$T/out"))"

# --- 9. not enough disk ---------------------------------------------------------------------
mkbundle "$T/r1" disk/full
: > "$T/api.log"
VALARK_GITEA_IMPORT_RESERVE_BYTES=999999999999999999 imp; rc=$?
[ "$rc" = 3 ] && grep -q '^DEFERRED disk/full: needs .* (2 x the bundle + the reserve)' "$T/out" && [ "$(writes)" = 0 ] \
  && pass || fail "too little free disk must defer, exit 3, no writes (rc=$rc: $(grep disk "$T/out"))"
imp; grep -q '^IMPORTED disk/full' "$T/out" && pass || fail "with room again it must import"

# --- 10. a redirect is refused ---------------------------------------------------------------
mkbundle "$T/r1" hop/one
: > "$T/api.log"
imp --org hop; rc=$?
[ "$rc" = 2 ] && grep -q 'FAILED organisation hop: GET /orgs/hop: HTTP 302 redirect refused' "$T/out" && pass || fail "a redirect must be refused (rc=$rc: $(head -3 "$T/out"))"
grep -q '/api/v1/catch' "$T/api.log" && fail "the redirect target must never be requested" || pass
imp --org theirs; rc=$?
[ "$rc" = 2 ] && grep -q "FAILED organisation theirs: organisation 'theirs' exists and was not made by the importer" "$T/out" \
  && pass || fail "a foreign org must stop the import (rc=$rc $(head -2 "$T/out"))"
grep -q '"m": "\(POST\|PUT\|PATCH\)", "p": "/api/v1/\(orgs/theirs\|repos/theirs\)' "$T/api.log" && fail "a foreign org must see no writes" || pass
imp; grep -q '^IMPORTED hop/one' "$T/out" && pass || fail "back on the mirror org it imports"

# --- 11. a revoked token ---------------------------------------------------------------------
mkbundle "$T/r1" tok/one
echo "ffffffffffffffffffffffffffffffffffffffff" > "$T/tokens"
imp; rc=$?
[ "$rc" = 77 ] && grep -q 'Gitea rejected the import token' "$T/out" && pass || fail "a rejected token must exit 77 (rc=$rc: $(tail -2 "$T/out"))"
echo "$TOKEN" > "$T/tokens"
imp; grep -q '^IMPORTED tok/one' "$T/out" && pass || fail "with the token back it imports"

# --- 12. per-run bound, resume, and a run killed mid-bundle ----------------------------------
for n in more/one more/two more/three; do mkbundle "$T/r1" "$n"; done
imp --max 1; rc=$?
[ "$rc" = 3 ] && grep -q 'imported 1,.*deferred 2' "$T/out" && pass || fail "--max 1 must import one, defer two, exit 3 (rc=$rc $(grep summary "$T/out"))"
imp --time-budget 0; rc=$?
[ "$rc" = 3 ] && grep -q 'imported 0,.*deferred 2' "$T/out" && pass || fail "a spent time budget must defer, exit 3 (rc=$rc $(grep summary "$T/out"))"
imp; rc=$?
[ "$rc" = 0 ] && grep -q 'imported 2,' "$T/out" && pass || fail "the next run must resume the deferred ones (rc=$rc $(grep summary "$T/out"))"
python3 "$IMP" status | grep -qx '11 source repos browsable in Gitea (organisation mirror)' && pass || fail "status line ($(python3 "$IMP" status))"
# A later bundle whose plain name clashes (case) with a repo already in use never takes it over.
before=$(git -C "$T/repos/mirror/ACME--widget.git" rev-parse main)
mkdir -p "$T/r2"; mkrepo "$T/r2"; mkbundle "$T/r2" Acme/widget
imp
grep -q '^IMPORTED Acme/widget -> mirror/Acme--widget-[0-9a-f]\{8\}$' "$T/out" && pass || fail "a new case-clashing bundle must get a hashed name ($(grep Acme/ "$T/out"))"
[ "$(git -C "$T/repos/mirror/ACME--widget.git" rev-parse main)" = "$before" ] && pass || fail "a repo in use must not be taken over by a later bundle"

# Killed mid-fetch: TERM cleans up at once; KILL leaves scratch that the next start removes;
# the cut-off bundle goes to the back of the queue.
B2="$T/b2"; S2="$T/state2"; mkdir -p "$S2"; cp "$VALARK_GITEA_IMPORT_TOKEN_FILE" "$S2/import.token"
mkbundle "$T/r1" z1/a yes "$B2"; mkbundle "$T/r1" z1/b yes "$B2"
imp2() { VALARK_STATE_DIR="$S2" VALARK_GITEA_IMPORT_TOKEN_FILE="$S2/import.token" PATH="$T/bin:$PATH" \
         python3 "$IMP" run --bundles "$B2" --org mirror2 "$@"; }
waitstall() { for i in $(seq 1 80); do [ -s "$T/stall.pid" ] && return 0; sleep 0.1; done; return 1; }
rm -f "$T/stall.pid"; STALL_MATCH="z1/a.bundle" VALARK_STATE_DIR="$S2" VALARK_GITEA_IMPORT_TOKEN_FILE="$S2/import.token" PATH="$T/bin:$PATH" \
    python3 "$IMP" run --bundles "$B2" --org mirror2 >"$T/out" 2>&1 &   # not a function: $! must be python itself
IMP_PID=$!
waitstall && pass || fail "the stalled fetch must start"
kill -TERM "$IMP_PID"; wait "$IMP_PID"; rc=$?; IMP_PID=""
stop_pids "$(cat "$T/stall.pid" 2>/dev/null)"
[ "$rc" = 143 ] && pass || fail "TERM must end the run with 143 (rc=$rc)"
[ -z "$(ls -A "$S2/gitea-import.tmp" 2>/dev/null)" ] && pass || fail "a TERMed run must remove its scratch copy ($(ls "$S2/gitea-import.tmp"))"
python3 -c 'import json,sys; sys.exit(0 if json.load(open(sys.argv[1]))["repos"]["z1/a"].get("attempt_started") else 1)' "$S2/gitea-import.json" \
  && pass || fail "the cut-off bundle must be recorded as attempted"
rm -f "$T/stall.pid"; STALL_MATCH="z1/a.bundle" VALARK_STATE_DIR="$S2" VALARK_GITEA_IMPORT_TOKEN_FILE="$S2/import.token" PATH="$T/bin:$PATH" \
    python3 "$IMP" run --bundles "$B2" --org mirror2 >"$T/out" 2>&1 &   # not a function: $! must be python itself
IMP_PID=$!
waitstall && pass || fail "the second stalled fetch must start"
python3 -c 'import json,sys; r=json.load(open(sys.argv[1]))["repos"]; sys.exit(0 if r.get("z1/b", {}).get("status") == "ok" else 1)' "$S2/gitea-import.json" \
  && pass || fail "the cut-off bundle must go after the others (z1/b first)"
kill -KILL "$IMP_PID"; wait "$IMP_PID" 2>/dev/null; IMP_PID=""
stop_pids "$(cat "$T/stall.pid" 2>/dev/null)"
[ -n "$(ls -A "$S2/gitea-import.tmp" 2>/dev/null)" ] && pass || fail "a KILLed run leaves its scratch behind (control)"
imp2 >"$T/out" 2>&1; rc=$?
[ "$rc" = 0 ] && grep -q '^IMPORTED z1/a' "$T/out" && pass || fail "the next run must import the cut-off bundle (rc=$rc: $(cat "$T/out"))"
[ -z "$(ls -A "$S2/gitea-import.tmp" 2>/dev/null)" ] && pass || fail "the next start must remove a killed run's scratch"

# --- 12b. upstream renamed/transferred: our own repo (state record) still refreshes ---------
python3 - "$T/db.json" <<'EOF'
import json, sys
d = json.load(open(sys.argv[1])); d["repos"]["mirror/disk--full"]["website"] = "https://github.com/new-owner/full"
json.dump(d, open(sys.argv[1], "w"))
EOF
(cd "$T/r1" && echo five >> f && git commit -qam five) >/dev/null; sleep 1; mkbundle "$T/r1" disk/full
imp; grep -q '^REFRESHED disk/full' "$T/out" && pass || fail "a repo the state file says is ours must refresh after an upstream rename ($(grep disk/ "$T/out"))"

# --- 12c. a git call cut off by the hard limit says how to fix it ----------------------------
(cd "$T/r1" && echo six >> f && git commit -qam six) >/dev/null; sleep 1; mkbundle "$T/r1" z1/b yes "$B2"
rm -f "$T/stall.pid"
STALL_MATCH="z1/b.bundle" VALARK_GITEA_IMPORT_TIMEOUT=66 imp2 >"$T/out" 2>&1; rc=$?
stop_pids "$(cat "$T/stall.pid" 2>/dev/null)"
[ "$rc" = 2 ] && grep -q '^FAILED z1/b: git fetch ran past the time limit (bundle [0-9]* MB); raise VALARK_GITEA_IMPORT_TIMEOUT' "$T/out" \
  && pass || fail "a git call past the hard limit must fail with the fix in the message (rc=$rc: $(cat "$T/out"))"

# --- 13. state lost + a repo that holds another source --------------------------------------
python3 - "$T/db.json" <<'EOF'
import json, sys
d = json.load(open(sys.argv[1])); d["repos"]["mirror/ACME--widget"]["website"] = "https://github.com/someone/else"
for r in d["repos"].values():   # a case-only difference is the same source
    if r.get("website") == "https://github.com/acme/widget":
        r["website"] = "https://github.com/Acme/Widget"
json.dump(d, open(sys.argv[1], "w"))
EOF
rm -f "$T/state/gitea-import.json"
imp; rc=$?
grep -q '^FAILED ACME/widget: mirror/ACME--widget holds https://github.com/someone/else' "$T/out" && pass || fail "a repo holding another source must be left alone ($(grep 'ACME/' "$T/out"))"
grep -q '^REFRESHED acme/widget' "$T/out" && pass || fail "the others refresh after the state file is lost (a website differing only in case is the same source)"

# --- 14. the token stays secret -------------------------------------------------------------
grep -q "$TOKEN\|$CRED" "$T/argv.log" && fail "the token must never be on a git command line" || pass
[ -e "$T/leak.log" ] && fail "the token must never land in a temp repo config ($(cat "$T/leak.log"))" || pass
grep -rlq "$TOKEN" "$T/out" "$T/state/gitea-import.json" "$S2/gitea-import.json" "$T/stub.out" 2>/dev/null && fail "the token must not be printed or stored in state" || pass
grep -q 'GIT_CONFIG_VALUE_0' "$IMP" && ! grep -q '"-c", "http.extraHeader' "$IMP" && pass || fail "git auth must go through the environment, not argv"

# --- 15. gitea.sh import ---------------------------------------------------------------------
GS="$T/gs"; mkdir -p "$GS/state" "$GS/b"
plat=linux-x86_64; case "$(uname -m)" in aarch64|arm64) plat=linux-arm64 ;; esac
mkdir -p "$GS/tools/$plat/gitea"
NEW="1111111111111111111111111111111111111111"
cat > "$GS/tools/$plat/gitea/gitea" <<EOF
#!/bin/sh
echo "\$*" >> "$GS/argv"
case "\$*" in
  *"admin user list"*) echo "ID   Username   Email   IsActive   IsAdmin   2FA   Type"; cat "$GS/users" 2>/dev/null; exit 0 ;;
  *"admin user create"*) echo "2    valark-import    valark-import@valark.lan    true    false    false    Bot" >> "$GS/users"; exit 0 ;;
  *"generate-access-token"*)
     n=\$(echo "\$*" | sed -n 's/.*--token-name \([^ ]*\).*/\1/p')
     grep -qx "\$n" "$GS/names" 2>/dev/null && { echo "access token name has been used already" >&2; exit 1; }
     echo "\$n" >> "$GS/names"; cat "$GS/next"; exit 0 ;;
esac
exit 0
EOF
chmod +x "$GS/tools/$plat/gitea/gitea"; echo "$TOKEN" > "$GS/next"
gsh() { VAL_ARK_DATA="$GS" VAL_ARK_CONFIG="$GS/none.env" VALARK_TOOLS_DIR="$GS/tools" VALARK_STATE_DIR="$GS/state" \
        VALARK_GITEA_IMPORT_TOKEN_FILE= VALARK_GITEA_IMPORT_RESERVE_BYTES=0 VALARK_GITEA_IMPORT_ORG=gsorg FORCE_COLOR=0 \
        bash "$ROOT/scripts/services/gitea.sh" "$@"; }
TF="$GS/state/services/gitea/import.token"
out=$(gsh import --bundles "$GS/b" 2>&1); rc=$?
[ "$rc" = 0 ] && echo "$out" | grep -q 'import skipped: Gitea is not running' && [ ! -e "$GS/argv" ] && pass || fail "gitea.sh import must skip quietly when stopped (rc=$rc: $out)"
mkdir -p "$GS/state/services/gitea"; echo $$ > "$GS/state/services/gitea/gitea.pid"   # "running": this shell's pid
out=$(VALARK_GITEA_URL="http://127.0.0.1:$(free_port)" gsh import --bundles "$GS/b" 2>&1); rc=$?
[ "$(cat "$TF" 2>/dev/null)" = "$TOKEN" ] && [ "$(stat -c %a "$TF")" = 600 ] && pass || fail "the import token must land in import.token, mode 600 ($out)"
echo "$out" | grep -q "$TOKEN" && fail "gitea.sh import must never print the token" || pass
grep -q 'admin user create .*--username valark-import --user-type bot' "$GS/argv" && pass || fail "the import account must be a bot ($(cat "$GS/argv"))"
grep -q 'generate-access-token .*--token-name valark-bundle-import --scopes write:organization,write:repository --raw' "$GS/argv" && pass || fail "a fixed token name with only org + repo write scopes"
: > "$GS/argv"; VALARK_GITEA_URL="http://127.0.0.1:$(free_port)" gsh import --bundles "$GS/b" >/dev/null 2>&1
grep -q generate-access-token "$GS/argv" && fail "an existing token must be reused, not remade" || pass
# Gitea rejects the token -> re-mint once (the fixed name is taken: a dated one) and run again.
mkbundle "$T/r1" gs/one yes "$GS/b"
echo "$NEW" > "$GS/next"; echo "$NEW" > "$T/tokens"
: > "$T/tlimit.log"
out=$(VALARK_GITEA_URL="$VALARK_GITEA_URL" VALARK_GITEA_IMPORT_TIMEOUT=1800 PATH="$T/bin:$PATH" gsh import --bundles "$GS/b" 2>&1); rc=$?
[ "$rc" = 0 ] && echo "$out" | grep -q 'rejected the import token; making a new one' && echo "$out" | grep -q '^IMPORTED gs/one' \
  && pass || fail "a rejected token must be re-minted and the import re-run (rc=$rc: $out)"
[ "$(cat "$TF")" = "$NEW" ] && pass || fail "the new token must replace the old one"
lim=$(tail -1 "$T/tlimit.log")
[ -n "$lim" ] && [ "$lim" -lt 1800 ] && [ "$lim" -gt 100 ] && pass || fail "the rerun after a re-mint must get only the time left ($lim)"
echo "$out" | grep -q "WARNING: an older token 'valark-bundle-import'" && grep -q 'token-name valark-bundle-import-[0-9]' "$GS/argv" \
  && pass || fail "a taken token name must give a dated name and say how to delete the old one ($out)"
echo "$out" | grep -q "$NEW\|$TOKEN" && fail "the re-mint must never print a token" || pass
grep -rq "$NEW\|$TOKEN" "$GS/state/services/gitea/gitea.log" 2>/dev/null && fail "no token in gitea.log" || pass
# An account of that name that is NOT a bot (a person's login) gets no token.
GS2="$GS/state2"; mkdir -p "$GS2/services/gitea"; echo $$ > "$GS2/services/gitea/gitea.pid"
echo "3    valark-import    someone@valark.lan    true    true    false    Individual" > "$GS/users"; : > "$GS/argv"
out=$(VALARK_STATE_DIR="$GS2" VAL_ARK_DATA="$GS" VAL_ARK_CONFIG="$GS/none.env" VALARK_TOOLS_DIR="$GS/tools" FORCE_COLOR=0 \
      bash "$ROOT/scripts/services/gitea.sh" import --bundles "$GS/b" 2>&1); rc=$?
[ "$rc" != 0 ] && echo "$out" | grep -q 'is not a bot account' && ! grep -q generate-access-token "$GS/argv" && [ ! -e "$GS2/services/gitea/import.token" ] \
  && pass || fail "an account that is not a bot must be refused (rc=$rc: $out)"
echo "$TOKEN" > "$T/tokens"

# --- 16. loop step 7d ----------------------------------------------------------------------
F="$T/fake"; mkdir -p "$F/services"
printf 'echo "gitea.sh $*" >> "%s/loop.trace"; echo "summary: imported 1, refreshed 0"; exit 3\n' "$T" > "$F/services/gitea.sh"
H="$T/loop-harness.sh"
cat > "$H" <<EOF
export VAL_ARK_DATA="$T/ldata" VAL_ARK_CONFIG="$T/empty.env" VALARK_STATE_DIR="$T/lstate"; mkdir -p "$T/ldata"; : > "$T/empty.env"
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
LG="$T/lstate/logs/gitea-import.log"
head -c 1100000 /dev/zero | tr '\0' 'x' > "$LG"
bash -c ". '$H'; VALARK_GITEA_IMPORT=1 VALARK_GITEA_IMPORT_BUNDLES='$T/b'; gitea_import" >/dev/null 2>&1
[ -s "$LG.1" ] && [ "$(stat -c %s "$LG")" -lt 4096 ] && pass || fail "the import log must roll over past 1 MiB"
grep -q 'step "7d\. .*gitea_import$' "$ROOT/scripts/loop.sh" && pass || fail "loop_once must call gitea_import as step 7d"

echo "gitea-import: ${PASS} passed, ${FAIL} failed"
[ $FAIL -eq 0 ] && exit 0 || exit 1
