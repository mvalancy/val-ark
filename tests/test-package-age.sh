#!/bin/bash
###############################################################################
# Test: package cooldown (#497). Every pinned npm/PyPI dependency must be >= 48h old
# (tests/lib/package_age.py), and the checker itself is exercised against a local
# fake registry. The live check needs the network: SKIP locally when the registry is
# unreachable, FAIL under CI (where the network exists).
###############################################################################
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(dirname "${SCRIPT_DIR}")"
. "${SCRIPT_DIR}/lib/require-cmd.sh"
require_python3 "package age check"
PY="${SCRIPT_DIR}/lib/package_age.py"
FAIL=0
fail() { echo "FAIL: $1" >&2; FAIL=$((FAIL + 1)); }

# --- 1. unit-level: fake registry, allowlist rules (offline) ---------------------------
T="$(mktemp -d)"; trap 'rm -rf "${T:?}"' EXIT
python3 -I - "$T" "$PY" <<'PYEOF' || fail "package_age.py unit cases"
import sys, os, io, contextlib, json, threading, datetime as dt, importlib.util, http.server, subprocess
T, PY = sys.argv[1], sys.argv[2]
spec = importlib.util.spec_from_file_location("package_age", PY); m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
now = dt.datetime(2026, 1, 10, 12, tzinfo=dt.timezone.utc)
iso = lambda h: (now - dt.timedelta(hours=h)).strftime("%Y-%m-%dT%H:%M:%S.000Z")
DOCS = {"/oldpkg": {"time": {"1.0.0": iso(100)}}, "/newpkg": {"time": {"2.0.0": iso(10)}},
        "/pypi/pyold/1.0/json": {"urls": [{"upload_time_iso_8601": iso(200)}]},
        "/pypi/pynew/1.0/json": {"urls": [{"upload_time_iso_8601": iso(5)}]}}
class H(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        d = DOCS.get(self.path)
        self.send_response(200 if d else 404); self.end_headers()
        if d: self.wfile.write(json.dumps(d).encode())
    def log_message(self, *a): pass
srv = http.server.HTTPServer(("127.0.0.1", 0), H); threading.Thread(target=srv.serve_forever, daemon=True).start()
base = f"http://127.0.0.1:{srv.server_port}"
def lock(*pk):
    p = os.path.join(T, "lock.json")
    json.dump({"lockfileVersion": 3, "packages": {"": {}, **{f"node_modules/{n}": {"version": v} for n, v in pk}}}, open(p, "w")); return p
def req(*pk):
    p = os.path.join(T, "req.txt"); open(p, "w").write("".join(f"{n}=={v} \\\n    --hash=sha256:abc\n" for n, v in pk)); return p
def run(npm, py, allow=None):
    a = os.path.join(T, "allow.txt"); open(a, "w").write(allow or "")
    with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
      return m.main(["--lockfile", os.path.relpath(npm, m.ROOT), "--requirements", os.path.relpath(py, m.ROOT),
                     "--allowlist", os.path.relpath(a, m.ROOT), "--as-of", now.isoformat(),
                     "--npm-registry", base, "--pypi", base + "/pypi"])
bad = 0
def expect(name, got, want):
    global bad
    if got != want: print(f"FAIL: {name}: got {got}, want {want}", file=sys.stderr); bad += 1
expect("old packages pass", run(lock(("oldpkg", "1.0.0")), req(("pyold", "1.0"))), 0)
expect("young npm fails", run(lock(("newpkg", "2.0.0")), req(("pyold", "1.0"))), 1)
expect("young pypi fails", run(lock(("oldpkg", "1.0.0")), req(("pynew", "1.0"))), 1)
expect("unknown package fails", run(lock(("ghost", "1.0.0")), req(("pyold", "1.0"))), 1)
good = "npm:newpkg@2.0.0 | GHSA-2345-cfgh-jmpq | octocat | 2026-01-09 | 2026-01-11 | fixes RCE"
expect("live allowlist entry permits", run(lock(("newpkg", "2.0.0")), req(("pyold", "1.0")), good), 0)
expect("expired allowlist entry fails", run(lock(("newpkg", "2.0.0")), req(("pyold", "1.0")), good.replace("2026-01-11", "2026-01-09")), 1)
expect("non-advisory reason rejected", run(lock(("newpkg", "2.0.0")), req(("pyold", "1.0")), good.replace("GHSA-2345-cfgh-jmpq", "trust-me")), 1)
expect("long expiry rejected", run(lock(("newpkg", "2.0.0")), req(("pyold", "1.0")), good.replace("2026-01-11", "2026-03-11")), 1)
expect("entry for another version does not permit", run(lock(("newpkg", "2.0.0")), req(("pyold", "1.0")), good.replace("@2.0.0", "@2.0.1")), 1)
srv.shutdown(); srv.server_close()
with contextlib.redirect_stderr(io.StringIO()):
    expect("registry down -> exit 2", m.main(["--as-of", now.isoformat(), "--npm-registry", base]), 2)
sys.exit(1 if bad else 0)
PYEOF

# --- 2. live: the repo's real pins ------------------------------------------------------
out="$(python3 -I "$PY" 2>&1)"; rc=$?
echo "$out" | tail -n 4
case "$rc" in
  0) ;;
  2) if ci_is_set; then fail "package registries unreachable under CI; refusing to skip the cooldown check"
     else echo "SKIP: package registries unreachable — cooldown check of the real pins needs the network (CI has it)"; fi ;;
  *) echo "$out" | grep '^FAIL' >&2; fail "a pinned package is younger than 48h or the allowlist is invalid" ;;
esac
[ "$FAIL" = 0 ] && echo "PASS: package cooldown" && exit 0
exit 1
