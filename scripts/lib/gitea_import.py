#!/usr/bin/env python3
"""Import the mirrored git bundles into the box's Gitea as read-only repos (#387).

git_bundle_mirror.py keeps <bundles>/<owner>/<repo>.bundle (+ .source.json). This puts each
verified bundle into ONE Gitea organisation (default `mirror`) as an archived repo, so people
on the LAN can browse, search and clone the source from the web UI.

  run     --bundles DIR [--org mirror] [--max N] [--time-budget S]   import / refresh
  names   --bundles DIR                                               show the name mapping
  status                                                              one line from the state file

Per bundle, in name order (one that failed, or was cut off, last time goes to the back):
  - skipped: no valid .source.json (UNVERIFIED: run git_bundle_mirror.py verify --adopt),
    a size or sha256 that differs from it, `git bundle verify` failing, or a bundle git cannot
    read in full (verify alone passes a truncated pack); .part files are never looked at;
  - unchanged: same size, mtime and sha256 as the last import -> no API call at all;
  - deferred: not enough free disk (2 x the bundle + the Ark's reserve), or the per-run bound;
  - imported: create the repo in the org (POST /orgs/{org}/repos), record it, tag it with the
    `valark-bundle-import` topic (PUT /repos/{o}/{r}/topics), push branches + tags from a bare
    temp repo fetched from the bundle, then PATCH default_branch, issues/wiki/PRs/projects off
    and archived=true (read-only);
  - refreshed: a newer bundle for a repo we made: PATCH archived=false, push (--prune), PATCH
    archived=true again. If the bundle no longer has Gitea's default branch (upstream renamed
    master -> main), Gitea refuses to delete it, so: push without --prune, move the default
    branch, then push with --prune. Whatever fails, a repo we un-archived is archived again;
  - failed: anything else. A repo of that name that the importer did not make (no marker
    topic and no record of creating it) is never touched.
At most --max imports/refreshes and --time-budget seconds per run (exit 3 when work is left);
every git command is also held to the hard limit (VALARK_GITEA_IMPORT_TIMEOUT). Gitea not
answering -> a quiet skip (exit 0). One run at a time (flock on state/gitea-import.lock).

Safety: the bundle is only ever `git fetch`ed (fsck on) into a bare temp repo under
STATE_DIR/gitea-import.tmp with hooks off, no checkout, and no user/system git config or
credential helper, so no code from a bundle runs. The token is read from a mode-600 file, sent
in a header (API, no redirects followed) or through GIT_CONFIG_* environment variables (git,
no redirects), never on a command line, and scrubbed from any text we print. The API URL must
be loopback unless it is https.

Environment: VALARK_GITEA_URL (http://127.0.0.1:${VALARK_GITEA_PORT:-3300}),
VALARK_GITEA_IMPORT_TOKEN_FILE (STATE_DIR/services/gitea/import.token),
VALARK_GITEA_IMPORT_ORG (mirror), VALARK_GITEA_IMPORT_USER (valark-import, the token's owner),
VALARK_GITEA_IMPORT_RESERVE_BYTES (the Ark's reserve, passed in by gitea.sh),
VALARK_GITEA_IMPORT_TIMEOUT (1800 s, the hard limit; this stops 60 s short of it),
VALARK_STATE_DIR / STATE_DIR (state file gitea-import.json).

Exit: 0 done (or Gitea not running), 2 any bundle failed (the others still ran),
3 work left for the next run, 64 usage, 77 Gitea rejected the token (gitea.sh re-mints it).
"""
import argparse, base64, fcntl, fnmatch, hashlib, json, os, re, shutil, signal, stat, subprocess, sys, tempfile, time
import urllib.error, urllib.parse, urllib.request
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from git_bundle_mirror import provenance_mismatch, read_provenance, write_atomic  # noqa: E402

MARK_TOPIC = "valark-bundle-import"           # on every repo the importer made; checked before any write
ORG_MARK = "val-ark bundle import"            # in the organisation's description
DESC_SUFFIX = " [read-only copy of a Val Ark source bundle]"
NAME_MAX = 100                                 # Gitea: AlphaDashDot, MaxSize(100)
ORG_RE = re.compile(r"^[A-Za-z0-9](?:[A-Za-z0-9_.-]{0,38}[A-Za-z0-9])?$")
CLEAN_PART = re.compile(r"^[A-Za-z0-9_][A-Za-z0-9_.-]*$")
RESERVED = (".", "..", "-")
RESERVED_PATTERNS = ("*.wiki", "*.git", "*.rss", "*.atom")
REFSPECS = ["+refs/heads/*:refs/heads/*", "+refs/tags/*:refs/tags/*"]
LOOPBACK = ("127.0.0.1", "localhost", "::1")
EXIT_TOKEN = 77


class Skip(Exception):
    """A bundle we will not import (not verified); reported, not a failure of the run."""


class Fail(Exception):
    """A bundle whose import failed this run."""


class OutOfTime(Fail):
    """A git command ran into the hard limit (VALARK_GITEA_IMPORT_TIMEOUT)."""


class TokenRejected(Fail):
    """Gitea answered 401 to an authenticated call: the token is gone or revoked."""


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


def check_bundle(bundle, scratch, deadline):
    """Raise Skip unless the bundle has valid provenance that its bytes match and git verifies it."""
    meta = read_provenance(bundle)
    if meta is None:
        raise Skip("UNVERIFIED: no valid .source.json (git_bundle_mirror.py verify --adopt)")
    why = provenance_mismatch(bundle, meta)
    if why:
        raise Skip(why)
    p = run_git(["-C", str(scratch), "bundle", "verify", "--quiet", str(bundle)], scratch.parent, deadline)
    if p.returncode:
        raise Skip("git bundle verify failed: " + tail(p.stderr, 160))
    return meta


# ------------------------------------------------------------------ Gitea API
class _NoRedirect(urllib.request.HTTPRedirectHandler):
    """urllib keeps the Authorization header on a redirect, even to another host: follow none."""
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


OPENER = urllib.request.build_opener(_NoRedirect)


def url_allowed(url):
    """Only loopback over plain http (the token would cross the LAN in clear text otherwise)."""
    u = urllib.parse.urlsplit(url)
    if u.scheme == "https" and u.hostname:
        return True
    return u.scheme == "http" and (u.hostname or "") in LOOPBACK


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
            with OPENER.open(req, timeout=60) as r:
                raw = r.read()
                code = r.status
        except urllib.error.HTTPError as e:
            code, raw = e.code, e.read()
        except (urllib.error.URLError, OSError) as e:
            raise Fail(f"{method} {path}: {self.scrub(e)}")
        if 300 <= code < 400:
            raise Fail(f"{method} {path}: HTTP {code} redirect refused (the token is never sent on)")
        if code == 401 and self.token:
            raise TokenRejected(f"{method} {path}: HTTP 401, Gitea rejected the import token")
        if code == 404 and missing_ok:
            return None
        if code not in ok:
            raise Fail(f"{method} {path}: HTTP {code} {self.scrub(raw[:200].decode(errors='replace'))}")
        return json.loads(raw) if raw.strip() else {}

    def alive(self):
        """Gitea answers: 200, or 401/403 (VALARK_GITEA_REQUIRE_SIGNIN=1 guards even /version)."""
        req = urllib.request.Request(self.url + "/api/v1/version", headers={"User-Agent": "val-ark-gitea-import"})
        try:
            with OPENER.open(req, timeout=5) as r:
                return r.status == 200
        except urllib.error.HTTPError as e:
            return e.code in (401, 403)
        except Exception:
            return False


# ------------------------------------------------------------------ git
GIT_SAFE = ["-c", "core.hooksPath=/dev/null", "-c", "credential.helper=", "-c", "http.followRedirects=false",
            "-c", "fetch.fsckObjects=true", "-c", "fetch.fsck.zeroPaddedFilemode=ignore",
            "-c", "fetch.fsck.badTimezone=ignore", "-c", "fetch.fsck.missingSpaceBeforeDate=ignore",
            "-c", "protocol.file.allow=always"]


def git_env(home, extra=None):
    """No inherited GIT_* variables, no system / global / XDG config, no prompts."""
    env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
    env.update(GIT_TERMINAL_PROMPT="0", GIT_CONFIG_NOSYSTEM="1", GIT_CONFIG_GLOBAL=os.devnull,
               HOME=str(home), XDG_CONFIG_HOME=str(home), GIT_ASKPASS="/bin/false", SSH_ASKPASS="/bin/false")
    env.update(extra or {})
    return env


def tail(text, n=200):
    """The end of git's stderr on one line (a summary line per bundle, never a multi-line dump)."""
    return " ".join((text or "").split())[-n:]


def run_git(args, cwd, deadline, env=None):
    """git under the run's one deadline (time.monotonic()): each call gets only the time left."""
    left = deadline - time.monotonic()
    what = next((a for a in args if a in ("fetch", "push", "fsck", "bundle", "init", "for-each-ref")), "git")
    if left < 1:
        raise OutOfTime(f"no time left for git {what}")
    try:
        return subprocess.run(["git", *GIT_SAFE, *args], cwd=str(cwd), env=git_env(cwd, env),
                              capture_output=True, text=True, timeout=left)
    except subprocess.TimeoutExpired:
        raise OutOfTime(f"git {what} ran past the time limit")


FSCK = ["-c", "fsck.zeroPaddedFilemode=ignore", "-c", "fsck.badTimezone=ignore",
        "-c", "fsck.missingSpaceBeforeDate=ignore", "fsck", "--strict", "--no-dangling", "--no-progress"]


def load_bundle(bundle, work, deadline):
    """Fetch the bundle's branches + tags into a bare temp repo (no checkout, hooks off), then
    `git fsck --strict` it. The fetch is the full read (`git bundle verify` passes a truncated
    pack; index-pack does not). The fsck is the object check: git before 2.46 ignores
    fetch.fsckObjects for a bundle, and plain fsck only warns about a `.git` tree entry; --strict
    fails it. Raises Skip before any API call. Returns (repo, branches)."""
    repo = work / "repo.git"
    p = run_git(["init", "--quiet", "--bare", str(repo)], work, deadline)
    if p.returncode:
        raise Fail("git init: " + tail(p.stderr, 160))
    p = run_git(["-C", str(repo), "fetch", "--quiet", "--no-tags", str(bundle), *REFSPECS], work, deadline)
    if p.returncode:
        raise Skip("unreadable bundle (git fetch from it failed): " + tail(p.stderr, 160))
    p = run_git(["-C", str(repo), *FSCK], work, deadline)
    if p.returncode:
        raise Skip("git fsck --strict failed: " + tail(p.stderr or p.stdout, 160))
    heads = run_git(["-C", str(repo), "for-each-ref", "--format=%(refname:short)", "refs/heads/"], work, deadline)
    branches = [b for b in heads.stdout.split() if b]
    if not branches:
        raise Skip("the bundle has no branches")
    return repo, branches


def push_repo(gitea, repo, target, work, deadline, prune=True):
    """Push branches + tags (--prune: a branch gone from the bundle goes from Gitea too).
    The credentials travel in GIT_CONFIG_* environment variables, never in argv."""
    env = {}
    if gitea.token:
        cred = base64.b64encode(f"{gitea.user}:{gitea.token}".encode()).decode()
        env = {"GIT_CONFIG_COUNT": "1", "GIT_CONFIG_KEY_0": "http.extraHeader",
               "GIT_CONFIG_VALUE_0": "Authorization: Basic " + cred}
    args = ["-C", str(repo), "push", "--quiet"] + (["--prune"] if prune else []) + [target, *REFSPECS]
    p = run_git(args, work, deadline, env)
    if p.returncode:
        raise Fail("git push: " + tail(gitea.scrub(p.stderr), 200))   # scrub first: a cut could split the token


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


def web_url(meta):
    u = meta.get("url") or ""
    return u if re.match(r"^https?://[^\s]+$", u) else ""


def import_one(gitea, org, source, name, meta, holder, created, loaded, work, deadline, on_create):
    """Returns 'imported' or 'refreshed'; raises Fail. `created` is True when the state file
    records that this run or an earlier one created the repo (trusted like the topic)."""
    local, branches = loaded
    repo = gitea.call("GET", f"/repos/{org}/{name}", missing_ok=True)
    desc = ((meta.get("description") or f"Source of {source}")[:200] + DESC_SUFFIX)
    site = web_url(meta)
    target = f"{gitea.url}/{org}/{name}.git"
    marked = repo is not None and MARK_TOPIC in (repo.get("topics") or [])
    if repo is not None and not (marked or created):
        raise Fail(f"{org}/{name} exists and was not made by the importer (no '{MARK_TOPIC}' topic); left alone")
    if repo is not None and holder:
        raise Fail(f"{org}/{name} holds {holder}; name collision, left alone")
    # Only when the state file has no record that this repo is ours (it was lost): then a repo
    # whose website is another source's URL is not ours to overwrite. With a record, upstream may
    # simply have been renamed or transferred, and the URL changes with it.
    if repo is not None and not created and repo.get("website") and repo.get("website").lower() != site.lower():
        raise Fail(f"{org}/{name} holds {repo.get('website')}, not {site or source}; left alone")
    unarchived, done = False, False
    try:
        if repo is not None:
            kind = "refreshed"
            if repo.get("archived"):
                gitea.call("PATCH", f"/repos/{org}/{name}", dict(archived=False))
                unarchived = True
            current = repo.get("default_branch")
        else:
            kind = "imported"
            gitea.call("POST", f"/orgs/{org}/repos", dict(name=name, description=desc, private=False, auto_init=False))
            on_create()   # recorded before anything else can fail: the next run knows it is ours
            unarchived = True
            current = None
        if not marked:
            gitea.call("PUT", f"/repos/{org}/{name}/topics", dict(topics=[MARK_TOPIC]))
        want = pick_branch(meta, branches)
        if current and current not in branches:
            # Gitea refuses to delete its default branch: land the new branches, move the
            # default, then prune the old one.
            push_repo(gitea, local, target, work, deadline, prune=False)
            gitea.call("PATCH", f"/repos/{org}/{name}", dict(default_branch=want))
        push_repo(gitea, local, target, work, deadline, prune=True)
        body = dict(default_branch=want, description=desc, has_issues=False, has_wiki=False,
                    has_pull_requests=False, has_projects=False, archived=True)
        if site:
            body["website"] = site
        gitea.call("PATCH", f"/repos/{org}/{name}", body)
        done = True
        return kind
    finally:
        if unarchived and not done:   # never leave a repo we opened writable
            try:
                gitea.call("PATCH", f"/repos/{org}/{name}", dict(archived=True))
            except Fail:
                pass


# ------------------------------------------------------------------ run
def state_dir():
    sd = os.environ.get("VALARK_STATE_DIR") or os.environ.get("STATE_DIR")
    return Path(sd) if sd else Path(__file__).resolve().parents[2] / "state"


def state_path():
    return state_dir() / "gitea-import.json"


def load_state(path):
    try:
        s = json.loads(path.read_text())
        return s if isinstance(s, dict) and isinstance(s.get("repos"), dict) else {"repos": {}}
    except (OSError, ValueError):
        return {"repos": {}}


def save_state(path, state):
    path.parent.mkdir(parents=True, exist_ok=True)
    state["updated_utc"] = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())
    write_atomic(path, json.dumps(state, indent=1, sort_keys=True))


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


def _sigterm(_sig, _frm):
    raise SystemExit(143)   # unwinds through every finally: temp dirs go, a repo goes back to archived


def free_bytes(path):
    try:
        return shutil.disk_usage(path).free
    except OSError:
        return 0


def cmd_run(a):
    org = a.org
    if not ORG_RE.match(org):
        print(f"invalid organisation name {org!r}", file=sys.stderr)
        return 64
    root = Path(a.bundles).expanduser().resolve()
    if not root.is_dir():
        print(f"gitea import skipped: bundle folder not found: {a.bundles}")
        return 0
    url = gitea_url()
    if not url_allowed(url):
        print("gitea import refused: VALARK_GITEA_URL must be http to 127.0.0.1/localhost/::1, or https "
              "(the token would cross the network in clear text)", file=sys.stderr)
        return 64
    sd = state_dir()
    sd.mkdir(parents=True, exist_ok=True)
    lockf = open(sd / "gitea-import.lock", "a")
    try:
        fcntl.flock(lockf, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        print("gitea import skipped: another import is running")
        return 0
    signal.signal(signal.SIGTERM, _sigterm)
    gitea = Gitea(url, None, os.environ.get("VALARK_GITEA_IMPORT_USER", "valark-import"))
    if not gitea.alive():
        print("gitea import skipped: Gitea is not running (scripts/services/gitea.sh start)")
        return 0
    tf = os.environ.get("VALARK_GITEA_IMPORT_TOKEN_FILE") or str(sd / "services" / "gitea" / "import.token")
    try:
        gitea.token = read_token(tf)
    except Fail as e:
        print(f"gitea import skipped: {e}", file=sys.stderr)
        return 2
    if not gitea.token:
        print("gitea import skipped: no import token (scripts/services/gitea.sh import makes one)")
        return 0
    # Scratch space lives on the data disk, not in /tmp (a bundle can be many GB). Anything
    # left in it now is from a run that was killed (we hold the lock): remove it.
    tmp_root = sd / "gitea-import.tmp"
    tmp_root.mkdir(exist_ok=True)
    for d in tmp_root.glob("gitea-import-*"):
        shutil.rmtree(d, ignore_errors=True)
    reserve = int(os.environ.get("VALARK_GITEA_IMPORT_RESERVE_BYTES") or 0)
    hard = float(os.environ.get("VALARK_GITEA_IMPORT_TIMEOUT") or 1800) - 60
    sp = state_path()
    state = load_state(sp)
    state["org"] = org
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
        if prev.get("status") == "ok" and prev.get("org") == org and prev.get("name") == names[src] \
                and all(prev.get(k) == v for k, v in fp.items()):
            counts["unchanged"] += 1
            continue
        if prev.get("skip_fp") == fp:   # still the same unverified/bad bundle: no second full read
            counts["skipped"] += 1
            lines.append(f"SKIPPED {src}: {prev.get('skipped') or prev.get('reason')} (unchanged since)")
            continue
        # failed or cut off last time -> after the others, so one bad bundle cannot block the queue
        todo.append((bool(prev.get("error") or prev.get("attempt_started")), src))
    todo.sort()
    start, done, org_ok, rc = time.monotonic(), 0, None, None
    scratch = Path(tempfile.mkdtemp(prefix="gitea-import-", dir=tmp_root))
    try:
        verify_repo = scratch / "verify.git"
        subprocess.run(["git", "init", "--quiet", "--bare", str(verify_repo)], check=True,
                       capture_output=True, env=git_env(scratch))
        for _, src in todo:
            deadline = start + hard
            left = deadline - time.monotonic()
            if org_ok is False or done >= a.max or time.monotonic() - start > a.time_budget or left < min(60, hard / 2):
                counts["deferred"] += 1
                continue
            b, name, prev = bundles[src], names[src], repos.get(src) or {}
            need, free = 2 * b.stat().st_size + reserve, free_bytes(sd)
            if free < need:
                counts["deferred"] += 1
                lines.append(f"DEFERRED {src}: needs {need} bytes free (2 x the bundle + the reserve), {free} free")
                continue
            repos[src] = {**prev, "source": src, "attempt_started": time.time()}
            save_state(sp, state)   # a run killed from here on puts this bundle at the back next time
            try:
                meta = check_bundle(b, verify_repo, deadline)
                work = Path(tempfile.mkdtemp(prefix="push-", dir=scratch))
                try:
                    loaded = load_bundle(b, work, deadline)
                    if org_ok is None:
                        try:
                            ensure_org(gitea, org)
                            org_ok = True
                        except TokenRejected:
                            raise
                        except Fail as e:   # no usable organisation: nothing can be imported this run
                            org_ok = False
                            lines.append(f"FAILED organisation {org}: {gitea.scrub(e)}")
                            counts["failed"] += 1
                    if not org_ok:
                        counts["deferred"] += 1
                        repos[src] = {k: v for k, v in repos[src].items() if k != "attempt_started"}
                        continue
                    done += 1
                    holder = next((k for k, v in repos.items() if k != src and isinstance(v, dict) and v.get("status") == "ok"
                                   and v.get("org") == org and str(v.get("name", "")).lower() == name.lower()), None)
                    created = prev.get("created") == f"{org}/{name}" or (
                        prev.get("status") == "ok" and prev.get("org") == org and prev.get("name") == name)

                    def on_create(src=src, name=name):
                        repos[src] = {**repos[src], "created": f"{org}/{name}"}
                        save_state(sp, state)

                    kind = import_one(gitea, org, src, name, meta, holder, created, loaded, work, deadline, on_create)
                finally:
                    shutil.rmtree(work, ignore_errors=True)
                counts[kind] += 1
                repos[src] = dict(source=src, org=org, name=name, status="ok", created=f"{org}/{name}", **fingerprint(b, meta),
                                  imported_utc=time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()))
                lines.append(f"{kind.upper()} {src} -> {org}/{name}")
            except TokenRejected as e:
                repos[src] = {k: v for k, v in repos[src].items() if k != "attempt_started"}
                lines.append(f"FAILED {src}: {e}")
                counts["failed"] += 1
                rc = EXIT_TOKEN
                break
            except Skip as e:
                counts["skipped"] += 1
                cur = {k: v for k, v in repos[src].items() if k != "attempt_started"}
                cur["skip_fp"] = fingerprint(b, read_provenance(b))
                if cur.get("status") == "ok":   # the repo already in Gitea stays; the new bundle is not used
                    repos[src] = {**cur, "skipped": str(e)}
                else:
                    repos[src] = dict(source=src, name=name, status="skipped", reason=str(e), skip_fp=cur["skip_fp"],
                                      **({"created": cur["created"]} if cur.get("created") else {}))
                lines.append(f"SKIPPED {src}: {e}")
            except (Fail, subprocess.SubprocessError, OSError) as e:
                msg = gitea.scrub(e)
                if isinstance(e, OutOfTime):
                    msg += (f" (bundle {b.stat().st_size / 1e6:.0f} MB); raise VALARK_GITEA_IMPORT_TIMEOUT "
                            "(default 1800 s) for bundles this big")
                counts["failed"] += 1
                cur = {k: v for k, v in repos[src].items() if k != "attempt_started"}
                if cur.get("status") == "ok":   # the last good copy is still browsable; retry the refresh
                    repos[src] = {**cur, "size": None, "error": msg[-300:]}
                else:
                    repos[src] = dict(source=src, name=name, status="failed", error=msg[-300:],
                                      **({"created": cur["created"]} if cur.get("created") else {}))
                lines.append(f"FAILED {src}: {msg}")
            save_state(sp, state)
    finally:
        shutil.rmtree(scratch, ignore_errors=True)
        state["browsable"] = sum(1 for v in repos.values() if v.get("status") == "ok")
        state["last_run"] = counts
        save_state(sp, state)
    for ln in lines:
        print(ln)
    print("summary: " + ", ".join(f"{k} {v}" for k, v in counts.items()) + f" (api writes {gitea.writes})")
    if rc is not None:
        return rc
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
