#!/usr/bin/env python3
"""Import the mirrored git bundles into the box's Gitea as read-only repos (#387).

git_bundle_mirror.py keeps <bundles>/<owner>/<repo>.bundle (+ .source.json). This puts each
verified bundle into ONE Gitea organisation (default `mirror`) as an archived repo, so people
on the LAN can browse, search and clone the source from the web UI.

  run     --bundles DIR [--org mirror] [--max N] [--time-budget S]   import / refresh
  names   --bundles DIR                                               show the name mapping
  status                                                              one line from the state file

Per bundle, in name order (a bundle that failed last time goes to the back of the queue):
  - skipped: no valid .source.json (UNVERIFIED: run git_bundle_mirror.py verify --adopt),
    a size or sha256 that differs from it, `git bundle verify` failing, or a bundle git cannot
    read in full (verify alone passes a truncated pack); .part files are never looked at;
  - unchanged: same size, mtime and sha256 as the last import -> no API call at all;
  - imported: create the repo in the org (POST /orgs/{org}/repos), tag it with the
    `valark-bundle-import` topic (PUT /repos/{o}/{r}/topics), push branches + tags from a bare
    temp repo fetched from the bundle, then PATCH default_branch, issues/wiki/PRs/projects off
    and archived=true (read-only);
  - refreshed: a newer bundle for a repo we made: PATCH archived=false, push (--prune), PATCH
    archived=true again;
  - failed: anything else (a repo of that name that the importer did not make is never
    touched: no marker topic -> failed, with the reason).
At most --max imports/refreshes and --time-budget seconds per run; the rest waits for the next
run (exit 3). Gitea not answering -> a quiet skip (exit 0).

Safety: the bundle is only ever `git fetch`ed into a bare temp repo with core.hooksPath=/dev/null
and nothing is checked out, so no code from a bundle runs. The token is read from a mode-600
file, sent in a header (API) or through GIT_CONFIG_* environment variables (git), never on a
command line, and scrubbed from any error text we print.

Environment: VALARK_GITEA_URL (http://127.0.0.1:${VALARK_GITEA_PORT:-3300}),
VALARK_GITEA_IMPORT_TOKEN_FILE (STATE_DIR/services/gitea/import.token),
VALARK_GITEA_IMPORT_ORG (mirror), VALARK_GITEA_IMPORT_USER (valark-import, the token's owner),
VALARK_STATE_DIR / STATE_DIR (state file gitea-import.json), and for tests only
VALARK_GITEA_IMPORT_PUSH_BASE (push to <base>/<org>/<name>.git instead of Gitea's HTTP URL).

Exit: 0 done (or Gitea not running), 2 any bundle failed (the others still ran),
3 the per-run bound left work for the next run, 64 usage.
"""
import argparse, base64, fnmatch, hashlib, json, os, re, shutil, stat, subprocess, sys, tempfile, time
import urllib.error, urllib.request
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from git_bundle_mirror import bundle_verify, provenance_mismatch, read_provenance, write_atomic  # noqa: E402

MARK_TOPIC = "valark-bundle-import"           # on every repo the importer made; checked before any write
ORG_MARK = "val-ark bundle import"            # in the organisation's description
DESC_SUFFIX = " [read-only copy of a Val Ark source bundle]"
NAME_MAX = 100                                 # Gitea: AlphaDashDot, MaxSize(100)
ORG_RE = re.compile(r"^[A-Za-z0-9](?:[A-Za-z0-9_.-]{0,38}[A-Za-z0-9])?$")
CLEAN_PART = re.compile(r"^[A-Za-z0-9_][A-Za-z0-9_.-]*$")
RESERVED = (".", "..", "-")
RESERVED_PATTERNS = ("*.wiki", "*.git", "*.rss", "*.atom")
REFSPECS = ["+refs/heads/*:refs/heads/*", "+refs/tags/*:refs/tags/*"]


class Skip(Exception):
    """A bundle we will not import (not verified); reported, not a failure of the run."""


class Fail(Exception):
    """A bundle whose import failed this run."""


# ------------------------------------------------------------------ name mapping
def _usable(name):
    low = name.lower()
    return (bool(re.fullmatch(r"[-.\w]+", name, re.ASCII)) and ".." not in name and low not in RESERVED
            and not any(fnmatch.fnmatchcase(low, p) for p in RESERVED_PATTERNS) and len(name) <= NAME_MAX)


def _hashed(source, stem):
    h = hashlib.sha1(source.encode()).hexdigest()[:8]
    stem = re.sub(r"[^A-Za-z0-9_.-]", "-", stem)
    stem = re.sub(r"\.{2,}", ".", stem).strip(".-") or "repo"
    return f"{stem[:NAME_MAX - 9]}-{h}"


def base_name(source):
    """owner/repo -> `owner--repo` when both parts are plain (no `--` in the owner, only
    [A-Za-z0-9_.-], no `..`) and the result is a usable Gitea repo name; otherwise a cleaned
    stem plus `-<8 hex of sha1(owner/repo)>`, so the mapping stays one-to-one."""
    owner, _, repo = source.partition("/")
    plain = f"{owner}--{repo}"
    if CLEAN_PART.match(owner) and CLEAN_PART.match(repo) and "--" not in owner and _usable(plain):
        return plain
    return _hashed(source, plain)


def map_names(sources, sticky=None):
    """{source: gitea name} for the whole set. Gitea names are unique ignoring case, so when
    two sources land on the same lower-cased name, the first in sorted order keeps it and the
    others get the hash suffix. Deterministic for a given set. `sticky` ({source: name} from the
    state file) keeps a name already in use, so a bundle added later never takes over the name
    of a repo that holds another source."""
    out, taken = {}, {}
    for s, n in sorted((sticky or {}).items()):
        if s in sources and _usable(n) and n.lower() not in taken:
            taken[n.lower()] = s
            out[s] = n
    for s in sorted(sources):
        if s in out:
            continue
        n = base_name(s)
        if n.lower() in taken:
            n = _hashed(s, f"{s.split('/')[0]}--{s.split('/', 1)[1]}")
        taken[n.lower()] = s
        out[s] = n
    return out


# ------------------------------------------------------------------ bundles
def find_bundles(root):
    """<root>/<owner>/<repo>.bundle files (never .part), as {'owner/repo': Path}."""
    out = {}
    for b in sorted(root.glob("*/*.bundle")):
        try:
            if b.parent.is_symlink() or not stat.S_ISREG(b.lstat().st_mode):
                continue
        except OSError:
            continue
        out[f"{b.parent.name}/{b.name[:-len('.bundle')]}"] = b
    return out


def fingerprint(bundle, meta):
    st = bundle.stat()
    return dict(size=st.st_size, mtime_ns=st.st_mtime_ns, sha256=meta["sha256"] if meta else None)


def check_bundle(bundle, scratch):
    """Raise Skip unless the bundle has valid provenance that its bytes match and git verifies it."""
    meta = read_provenance(bundle)
    if meta is None:
        raise Skip("UNVERIFIED: no valid .source.json (git_bundle_mirror.py verify --adopt)")
    why = provenance_mismatch(bundle, meta)
    if why:
        raise Skip(why)
    p = bundle_verify(bundle, scratch)
    if p.returncode:
        raise Skip("git bundle verify failed: " + (p.stderr or "").strip()[-160:])
    return meta


# ------------------------------------------------------------------ Gitea API
class Gitea:
    def __init__(self, url, token, user):
        self.url, self.token, self.user = url.rstrip("/"), token, user
        self.writes = 0

    def scrub(self, s):
        s = str(s)
        if self.token:
            s = s.replace(self.token, "***")
            s = s.replace(base64.b64encode(f"{self.user}:{self.token}".encode()).decode(), "***")
        return s

    def call(self, method, path, body=None, ok=(200, 201, 204), missing_ok=False):
        data = None if body is None else json.dumps(body).encode()
        req = urllib.request.Request(self.url + "/api/v1" + path, data=data, method=method,
                                     headers={"Accept": "application/json", "User-Agent": "val-ark-gitea-import"})
        if data is not None:
            req.add_header("Content-Type", "application/json")
        if self.token:
            req.add_header("Authorization", "token " + self.token)
        if method != "GET":
            self.writes += 1
        try:
            with urllib.request.urlopen(req, timeout=60) as r:
                raw = r.read()
                code = r.status
        except urllib.error.HTTPError as e:
            code, raw = e.code, e.read()
        except (urllib.error.URLError, OSError) as e:
            raise Fail(f"{method} {path}: {self.scrub(e)}")
        if code == 404 and missing_ok:
            return None
        if code not in ok:
            raise Fail(f"{method} {path}: HTTP {code} {self.scrub(raw[:200].decode(errors='replace'))}")
        return json.loads(raw) if raw.strip() else {}

    def alive(self):
        try:
            with urllib.request.urlopen(urllib.request.Request(self.url + "/api/v1/version",
                                        headers={"User-Agent": "val-ark-gitea-import"}), timeout=5) as r:
                return r.status == 200
        except Exception:
            return False


# ------------------------------------------------------------------ git
def run_git(args, cwd, env=None, timeout=6 * 3600):
    base = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
    base.update(GIT_TERMINAL_PROMPT="0", GIT_CONFIG_NOSYSTEM="1", HOME=str(cwd))
    base.update(env or {})
    return subprocess.run(["git", "-c", "core.hooksPath=/dev/null", "-c", "protocol.file.allow=always", *args],
                          cwd=str(cwd), env=base, capture_output=True, text=True, timeout=timeout)


def load_bundle(bundle, work):
    """Fetch the bundle's branches + tags into a bare temp repo (no checkout, hooks off).
    This full read is the real integrity check: `git bundle verify` passes a truncated pack,
    index-pack here does not. Raises Skip before any API call. Returns (repo, branches)."""
    repo = work / "repo.git"
    p = run_git(["init", "--quiet", "--bare", str(repo)], work)
    if p.returncode:
        raise Fail("git init: " + p.stderr.strip()[-160:])
    p = run_git(["-C", str(repo), "fetch", "--quiet", "--no-tags", str(bundle), *REFSPECS], work)
    if p.returncode:
        raise Skip("unreadable bundle (git fetch from it failed): " + p.stderr.strip()[-160:])
    heads = run_git(["-C", str(repo), "for-each-ref", "--format=%(refname:short)", "refs/heads/"], work)
    branches = [b for b in heads.stdout.split() if b]
    if not branches:
        raise Skip("the bundle has no branches")
    return repo, branches


def push_repo(gitea, repo, target, work):
    """Push branches + tags with --prune (a branch gone from the bundle goes from Gitea too).
    The credentials travel in GIT_CONFIG_* environment variables, never in argv."""
    env = {}
    if target.startswith(("http://", "https://")) and gitea.token:
        cred = base64.b64encode(f"{gitea.user}:{gitea.token}".encode()).decode()
        env = {"GIT_CONFIG_COUNT": "1", "GIT_CONFIG_KEY_0": "http.extraHeader",
               "GIT_CONFIG_VALUE_0": "Authorization: Basic " + cred}
    p = run_git(["-C", str(repo), "push", "--quiet", "--prune", target, *REFSPECS], work, env)
    if p.returncode:
        raise Fail("git push: " + gitea.scrub(p.stderr.strip()[-200:]))


def pick_branch(meta, branches):
    for b in (meta.get("default_branch"), "main", "master"):
        if b and b in branches:
            return b
    return sorted(branches)[0]


# ------------------------------------------------------------------ one repo
def ensure_org(gitea, org):
    o = gitea.call("GET", f"/orgs/{org}", missing_ok=True)
    if o is None:
        gitea.call("POST", "/orgs", dict(username=org, visibility="public", full_name="Source mirror",
                                         description=f"Read-only copies of the mirrored source bundles ({ORG_MARK})"))
        return
    if ORG_MARK not in (o.get("description") or ""):
        raise Fail(f"organisation '{org}' exists and was not made by the importer; "
                   "set VALARK_GITEA_IMPORT_ORG to another name")


def push_target(gitea, org, name):
    base = os.environ.get("VALARK_GITEA_IMPORT_PUSH_BASE")
    if base:   # tests: a local bare repo the stub created
        return str(Path(base) / org / (name + ".git"))
    return f"{gitea.url}/{org}/{name}.git"


def import_one(gitea, org, source, name, meta, holder, loaded, work):
    """Returns 'imported' or 'refreshed'; raises Fail."""
    local, branches = loaded
    repo = gitea.call("GET", f"/repos/{org}/{name}", missing_ok=True)
    desc = ((meta.get("description") or f"Source of {source}")[:200] + DESC_SUFFIX)
    if repo is not None:
        if MARK_TOPIC not in (repo.get("topics") or []):
            raise Fail(f"{org}/{name} exists and was not made by the importer (no '{MARK_TOPIC}' topic); left alone")
        if holder:
            raise Fail(f"{org}/{name} holds {holder}; name collision, left alone")
        kind = "refreshed"
        if repo.get("archived"):
            gitea.call("PATCH", f"/repos/{org}/{name}", dict(archived=False))
    else:
        kind = "imported"
        gitea.call("POST", f"/orgs/{org}/repos", dict(name=name, description=desc, private=False, auto_init=False))
        gitea.call("PUT", f"/repos/{org}/{name}/topics", dict(topics=[MARK_TOPIC]))
    push_repo(gitea, local, push_target(gitea, org, name), work)
    gitea.call("PATCH", f"/repos/{org}/{name}", dict(
        default_branch=pick_branch(meta, branches), description=desc, website=meta.get("url") or "",
        has_issues=False, has_wiki=False, has_pull_requests=False, has_projects=False, archived=True))
    return kind


# ------------------------------------------------------------------ run
def state_path():
    sd = os.environ.get("VALARK_STATE_DIR") or os.environ.get("STATE_DIR")
    if not sd:
        sd = str(Path(__file__).resolve().parents[2] / "state")
    return Path(sd) / "gitea-import.json"


def load_state(path):
    try:
        s = json.loads(path.read_text())
        return s if isinstance(s, dict) and isinstance(s.get("repos"), dict) else {"repos": {}}
    except (OSError, ValueError):
        return {"repos": {}}


def read_token(path):
    """The token from a file only the owner can read (chmod 600 is tried first)."""
    p = Path(path)
    try:
        if p.stat().st_mode & 0o077:
            os.chmod(p, 0o600)
        if p.stat().st_mode & 0o077:
            raise Fail(f"{p} is readable by other users (this filesystem ignores chmod); refusing to use it")
        tok = p.read_text().strip()
    except FileNotFoundError:
        return None
    return tok or None


def gitea_url():
    return os.environ.get("VALARK_GITEA_URL") or f"http://127.0.0.1:{os.environ.get('VALARK_GITEA_PORT', '3300')}"


def cmd_run(a):
    org = a.org
    if not ORG_RE.match(org):
        print(f"invalid organisation name {org!r}", file=sys.stderr)
        return 64
    root = Path(a.bundles).expanduser().resolve()
    if not root.is_dir():
        print(f"gitea import skipped: bundle folder not found: {a.bundles}")
        return 0
    gitea = Gitea(gitea_url(), None, os.environ.get("VALARK_GITEA_IMPORT_USER", "valark-import"))
    if not gitea.alive():
        print("gitea import skipped: Gitea is not running (scripts/services/gitea.sh start)")
        return 0
    tf = os.environ.get("VALARK_GITEA_IMPORT_TOKEN_FILE") or str(state_path().parent / "services" / "gitea" / "import.token")
    try:
        gitea.token = read_token(tf)
    except Fail as e:
        print(f"gitea import skipped: {e}", file=sys.stderr)
        return 2
    if not gitea.token:
        print("gitea import skipped: no import token (scripts/services/gitea.sh import makes one)")
        return 0
    sp = state_path()
    state = load_state(sp)
    repos = state["repos"]
    bundles = find_bundles(root)
    for k in list(repos):   # a bundle that left the folder: forget it (its Gitea repo stays)
        if k not in bundles:
            del repos[k]
    names = map_names(bundles, {k: v["name"] for k, v in repos.items()
                                if isinstance(v, dict) and v.get("status") == "ok" and isinstance(v.get("name"), str)})
    counts = dict(imported=0, refreshed=0, unchanged=0, skipped=0, failed=0, deferred=0)
    lines = []
    todo = []
    for src, b in bundles.items():
        prev = repos.get(src) or {}
        meta = read_provenance(b)
        fp = fingerprint(b, meta)
        if prev.get("status") == "ok" and prev.get("name") == names[src] and all(prev.get(k) == v for k, v in fp.items()):
            counts["unchanged"] += 1
            continue
        if prev.get("skip_fp") == fp:   # still the same unverified/bad bundle: no second full read
            counts["skipped"] += 1
            lines.append(f"SKIPPED {src}: {prev.get('skipped') or prev.get('reason')} (unchanged since)")
            continue
        todo.append((bool(prev.get("error")), src))
    todo.sort()
    start, done = time.monotonic(), 0
    scratch = Path(tempfile.mkdtemp(prefix="gitea-import-"))
    try:
        subprocess.run(["git", "init", "--quiet", "--bare", str(scratch / "verify.git")], check=True,
                       capture_output=True)
        org_ok = None
        for _, src in todo:
            if org_ok is False or done >= a.max or time.monotonic() - start > a.time_budget:
                counts["deferred"] += 1
                continue
            b, name, prev = bundles[src], names[src], repos.get(src) or {}
            try:
                meta = check_bundle(b, scratch / "verify.git")
                work = Path(tempfile.mkdtemp(prefix="push-", dir=scratch))
                try:
                    loaded = load_bundle(b, work)
                except BaseException:
                    shutil.rmtree(work, ignore_errors=True)
                    raise
                if org_ok is None:
                    try:
                        ensure_org(gitea, org)
                        org_ok = True
                    except Fail as e:   # no usable organisation: nothing can be imported this run
                        org_ok = False
                        lines.append(f"FAILED organisation {org}: {gitea.scrub(e)}")
                        counts["failed"] += 1
                if not org_ok:
                    shutil.rmtree(work, ignore_errors=True)
                    counts["deferred"] += 1
                    continue
                done += 1
                try:
                    holder = next((k for k, v in repos.items() if k != src and isinstance(v, dict) and v.get("status") == "ok"
                                   and str(v.get("name", "")).lower() == name.lower()), None)
                    kind = import_one(gitea, org, src, name, meta, holder, loaded, work)
                finally:
                    shutil.rmtree(work, ignore_errors=True)
                counts[kind] += 1
                repos[src] = dict(source=src, name=name, status="ok", **fingerprint(b, meta),
                                  imported_utc=time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()))
                lines.append(f"{kind.upper()} {src} -> {org}/{name}")
            except Skip as e:
                counts["skipped"] += 1
                prev = {**prev, "skip_fp": fingerprint(b, read_provenance(b))}
                if prev.get("status") == "ok":   # the repo already in Gitea stays; the new bundle is not used
                    repos[src] = {**prev, "skipped": str(e)}
                else:
                    repos[src] = dict(source=src, name=name, status="skipped", reason=str(e), skip_fp=prev["skip_fp"])
                lines.append(f"SKIPPED {src}: {e}")
            except (Fail, subprocess.SubprocessError, OSError) as e:
                msg = gitea.scrub(e)
                counts["failed"] += 1
                if prev.get("status") == "ok":   # the last good copy is still browsable; retry the refresh
                    repos[src] = {**prev, "size": None, "error": msg[-300:]}
                else:
                    repos[src] = dict(source=src, name=name, status="failed", error=msg[-300:])
                lines.append(f"FAILED {src}: {msg}")
            state["org"] = org
            state["updated_utc"] = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())
            write_atomic(sp, json.dumps(state, indent=1, sort_keys=True))
    finally:
        shutil.rmtree(scratch, ignore_errors=True)
    state["org"] = org
    state["browsable"] = sum(1 for v in repos.values() if v.get("status") == "ok")
    state["last_run"] = counts
    sp.parent.mkdir(parents=True, exist_ok=True)
    write_atomic(sp, json.dumps(state, indent=1, sort_keys=True))
    for ln in lines:
        print(ln)
    print("summary: " + ", ".join(f"{k} {v}" for k, v in counts.items()) + f" (api writes {gitea.writes})")
    if counts["failed"]:
        return 2
    return 3 if counts["deferred"] else 0


def cmd_names(a):
    root = Path(a.bundles).expanduser().resolve()
    for src, n in map_names(find_bundles(root)).items():
        print(f"{src}\t{n}")
    return 0


def cmd_status(_a):
    s = load_state(state_path())
    n = sum(1 for v in s["repos"].values() if v.get("status") == "ok")
    print(f"{n} source repos browsable in Gitea (organisation {s.get('org', 'mirror')})")
    return 0


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("command", choices=["run", "names", "status"])
    ap.add_argument("--bundles", default=os.environ.get("VALARK_GITEA_IMPORT_BUNDLES"))
    ap.add_argument("--org", default=os.environ.get("VALARK_GITEA_IMPORT_ORG", "mirror"))
    ap.add_argument("--max", type=int, default=int(os.environ.get("VALARK_GITEA_IMPORT_MAX", "20")),
                    help="imports + refreshes per run (the rest waits for the next run)")
    ap.add_argument("--time-budget", type=float, default=float(os.environ.get("VALARK_GITEA_IMPORT_BUDGET_S", "900")),
                    help="no new import starts after this many seconds")
    try:
        a = ap.parse_args(argv)
    except SystemExit as e:
        return 0 if e.code == 0 else 64
    if a.command in ("run", "names") and not a.bundles:
        print("--bundles DIR (or VALARK_GITEA_IMPORT_BUNDLES) is required: the folder "
              "git_bundle_mirror.py mirror --dest wrote", file=sys.stderr)
        return 64
    return {"run": cmd_run, "names": cmd_names, "status": cmd_status}[a.command](a)


if __name__ == "__main__":
    sys.exit(main())
