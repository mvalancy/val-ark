#!/usr/bin/env python3
"""Package cooldown check (#497): every pinned dependency must be >= MIN_HOURS old.

Reads tests/screenshots/package-lock.json (npm) and .github/ci/requirements-ci.txt (PyPI) and
asks the registries when each pinned version was published (npm `time`, PyPI
`upload_time_iso_8601`). A version published less than MIN_HOURS (48h) before the REFERENCE time
fails, unless tests/lib/package-age-allowlist.txt carries a live (unexpired) entry for it.
The reference time is the last commit time of the file (a shallow CI checkout gives the merge
commit, which is the same or later, so never more lenient), or --as-of.

Stdlib only. Exit: 0 ok, 1 violation / bad allowlist, 2 registry unreachable (the shell wrapper
turns that into SKIP locally and FAIL under CI).
"""
import argparse, datetime as dt, json, os, re, subprocess, sys, urllib.error, urllib.parse, urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
MIN_HOURS = 48
NPM_REGISTRY = "https://registry.npmjs.org"
PYPI = "https://pypi.org/pypi"
ENTRY_RE = re.compile(r"^(npm|pypi):(\S+)@(\S+)$")
ADVISORY_RE = re.compile(r"^(GHSA(-[23456789cfghjmpqrvwx]{4}){3}|CVE-\d{4}-\d{4,})$", re.I)


class Unreachable(Exception):
    pass


def fetch_json(url, timeout=20):
    try:
        req = urllib.request.Request(url, headers={"User-Agent": "valark-package-age/1"})
        with urllib.request.urlopen(req, timeout=timeout) as r:
            return json.load(r)
    except urllib.error.HTTPError as e:
        if e.code == 404:
            return None
        raise Unreachable(f"{url}: HTTP {e.code}")
    except (urllib.error.URLError, OSError, ValueError) as e:
        raise Unreachable(f"{url}: {e}")


def parse_time(s):
    return dt.datetime.fromisoformat(s.replace("Z", "+00:00")).astimezone(dt.timezone.utc)


def npm_packages(lock_path):
    """[(name, version)] for every registry-resolved package in a lockfile v2/v3."""
    with open(lock_path) as f:
        lock = json.load(f)
    out = set()
    for path, meta in lock.get("packages", {}).items():
        if not path or meta.get("link"):
            continue
        name = meta.get("name") or path.split("node_modules/")[-1]
        if meta.get("version"):
            out.add((name, meta["version"]))
    return sorted(out)


def pypi_packages(req_path):
    out = []
    with open(req_path) as f:
        text = f.read().replace("\\\n", " ")
    for line in text.splitlines():
        line = line.split("#")[0].strip()
        m = re.match(r"^([A-Za-z0-9._-]+)==([A-Za-z0-9.!+_-]+)", line)
        if m:
            out.append((m.group(1).lower(), m.group(2)))
    return out


def npm_published(name, version, registry):
    doc = fetch_json(f"{registry}/{urllib.parse.quote(name, safe='@')}")
    t = (doc or {}).get("time", {}).get(version)
    return parse_time(t) if t else None


def pypi_published(name, version, base):
    doc = fetch_json(f"{base}/{urllib.parse.quote(name)}/{urllib.parse.quote(version)}/json")
    times = [parse_time(u["upload_time_iso_8601"]) for u in (doc or {}).get("urls", []) if u.get("upload_time_iso_8601")]
    return min(times) if times else None


def load_allowlist(path, now):
    """-> (entries {key: row}, errors). Format: key | advisory | reviewer | date | expiry | reason."""
    entries, errors = {}, []
    if not os.path.exists(path):
        return entries, errors
    for n, raw in enumerate(open(path), 1):
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        p = [x.strip() for x in line.split("|")]
        where = f"allowlist line {n}"
        if len(p) != 6 or not all(p):
            errors.append(f"{where}: need 'ecosystem:name@version | advisory | reviewer | date | expiry | reason'")
            continue
        key, adv, reviewer, date, expiry, _ = p
        if not ENTRY_RE.match(key):
            errors.append(f"{where}: bad package '{key}' (npm:name@1.2.3 or pypi:name@1.2.3)")
            continue
        if not ADVISORY_RE.match(adv):
            errors.append(f"{where}: '{adv}' is not a GHSA or CVE id")
            continue
        try:
            dt.date.fromisoformat(date)
            exp = dt.date.fromisoformat(expiry)
        except ValueError:
            errors.append(f"{where}: date/expiry must be YYYY-MM-DD")
            continue
        if exp < now.date():
            errors.append(f"{where}: {key} exception expired {expiry}; remove it (the version is old enough by now) or re-review")
            continue
        if (exp - dt.date.fromisoformat(date)).days > 14:
            errors.append(f"{where}: expiry more than 14 days after review date")
            continue
        entries[key.lower()] = p
    return entries, errors


def reference_time(paths, as_of):
    if as_of:
        return parse_time(as_of)
    best = None
    for p in paths:
        try:
            s = subprocess.run(["git", "-C", ROOT, "log", "-1", "--format=%cI", "--", p],
                               capture_output=True, text=True, timeout=20).stdout.strip()
            if s:
                t = parse_time(s)
                best = t if best is None or t > best else best
        except (OSError, subprocess.SubprocessError, ValueError):
            pass
    return best or dt.datetime.now(dt.timezone.utc)


def check(a):
    lock = os.path.join(ROOT, a.lockfile)
    req = os.path.join(ROOT, a.requirements)
    ref = reference_time([a.lockfile, a.requirements], a.as_of)
    now = ref if a.as_of else dt.datetime.now(dt.timezone.utc)  # allowlist expiry is judged at --as-of too
    allow, errors = load_allowlist(os.path.join(ROOT, a.allowlist), now)
    items = [("npm", n, v) for n, v in npm_packages(lock)] + [("pypi", n, v) for n, v in pypi_packages(req)]
    if not items:
        errors.append("no pinned packages found (parser broke?)")
    cutoff = ref - dt.timedelta(hours=a.min_hours)
    for eco, name, ver in items:
        key = f"{eco}:{name}@{ver}"
        pub = npm_published(name, ver, a.npm_registry) if eco == "npm" else pypi_published(name, ver, a.pypi)
        if pub is None:
            errors.append(f"{key}: not found in the registry (unpublished, or a private/unknown source)")
        elif pub > cutoff:
            age = (ref - pub).total_seconds() / 3600
            if key.lower() in allow:
                print(f"allowed: {key} is {age:.0f}h old (exception {allow[key.lower()][1]}, expires {allow[key.lower()][4]})")
            else:
                errors.append(f"{key}: published {pub:%Y-%m-%d %H:%MZ}, only {age:.0f}h before {ref:%Y-%m-%d %H:%MZ}; "
                              f"policy is >= {a.min_hours}h (SECURITY.md Dependency policy)")
        else:
            print(f"ok: {key} published {pub:%Y-%m-%d}")
    for e in errors:
        print(f"FAIL: {e}", file=sys.stderr)
    print(f"checked {len(items)} pinned packages against a {a.min_hours}h cooldown (reference {ref:%Y-%m-%d %H:%MZ})")
    return 1 if errors else 0


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--lockfile", default="tests/screenshots/package-lock.json")
    ap.add_argument("--requirements", default=".github/ci/requirements-ci.txt")
    ap.add_argument("--allowlist", default="tests/lib/package-age-allowlist.txt")
    ap.add_argument("--min-hours", type=int, default=MIN_HOURS)
    ap.add_argument("--as-of", help="reference time (ISO 8601); default: last commit time of the pin files")
    ap.add_argument("--npm-registry", default=os.environ.get("VALARK_NPM_REGISTRY", NPM_REGISTRY))
    ap.add_argument("--pypi", default=os.environ.get("VALARK_PYPI_JSON", PYPI))
    a = ap.parse_args(argv)
    try:
        return check(a)
    except Unreachable as e:
        print(f"UNREACHABLE: {e}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
