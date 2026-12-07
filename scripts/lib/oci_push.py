#!/usr/bin/env python3
"""Push image archives written by oci_pull.py into a registry, one tag for all platforms.

Val Ark - zero-dependency (stdlib only) companion of oci_pull.py (#381, #348). No Docker or
skopeo is needed:

    oci_push.py --registry https://127.0.0.1:5000 --ca ca.crt --ref library/postgres:16 \\
        postgres-16-linux-amd64.tar postgres-16-linux-arm64.tar

Each archive holds one platform's image as an OCI layout (index.json + blobs/sha256/...).
Every blob is checked against its digest while it is read from the archive, uploaded only
when the registry does not have it yet (HEAD first), and each platform's manifest is pushed
by digest. With more than one archive an OCI image index naming every platform is pushed
under the tag, so `docker pull <registry>/<name>:<tag>` picks the right one; with one, the
manifest itself is tagged. Exit status 0 when the tag is in place, 1 on any failure. One
JSON summary line is printed on success.
"""
import argparse
import hashlib
import json
import re
import ssl
import sys
import tarfile
import urllib.error
import urllib.parse
import urllib.request

INDEX_TYPE = "application/vnd.oci.image.index.v1+json"
MANIFEST_TYPES = ("application/vnd.oci.image.manifest.v1+json",
                  "application/vnd.docker.distribution.manifest.v2+json")
DIGEST = re.compile(r"^sha256:[0-9a-f]{64}$")
# The distribution spec's repository name grammar (separators ., _, __ and runs of -).
REPO = re.compile(r"^[a-z0-9]+(?:(?:\.|_|__|-+)[a-z0-9]+)*(?:/[a-z0-9]+(?:(?:\.|_|__|-+)[a-z0-9]+)*)*$")
TAG = re.compile(r"^[A-Za-z0-9_][A-Za-z0-9_.-]{0,127}$")


class Registry:
    def __init__(self, base, ca=None, timeout=600):
        self.base = base.rstrip("/")
        ctx = ssl.create_default_context(cafile=ca) if base.startswith("https://") else None
        # No proxy, ever: this talks to the Ark's own registry (127.0.0.1 or the LAN), and an
        # http(s)_proxy set for the internet would send the pushes there.
        handlers = [urllib.request.ProxyHandler({})]
        if ctx:
            handlers.append(urllib.request.HTTPSHandler(context=ctx))
        self.opener = urllib.request.build_opener(*handlers)
        self.timeout = timeout

    def req(self, method, path_or_url, data=None, headers=None):
        url = path_or_url if path_or_url.startswith(("http://", "https://")) else self.base + path_or_url
        if not url.startswith(self.base + "/"):   # a Location must stay on this registry
            raise RuntimeError("registry sent us elsewhere: %s" % url)
        r = urllib.request.Request(url, data=data, method=method, headers=headers or {})
        try:
            with self.opener.open(r, timeout=self.timeout) as resp:
                return resp.status, dict(resp.headers), resp.read()
        except urllib.error.HTTPError as e:
            return e.code, dict(e.headers), e.read()


class Verifying:
    """A file-like reader that hashes what passes through, for a streamed upload."""
    def __init__(self, f):
        self.f, self.h, self.n = f, hashlib.sha256(), 0

    def read(self, size=-1):
        b = self.f.read(size)
        self.h.update(b)
        self.n += len(b)
        return b


def load_archive(path):
    """-> (tarfile, manifest bytes, manifest dict, manifest digest, media type, platform dict)."""
    t = tarfile.open(path, "r:*")
    idx = json.load(t.extractfile("index.json"))
    ms = idx.get("manifests") or []
    if len(ms) != 1:
        raise RuntimeError("%s: expected one image in index.json, found %d" % (path, len(ms)))
    m = ms[0]
    d = m.get("digest", "")
    if not DIGEST.match(d):
        raise RuntimeError("%s: bad manifest digest %r" % (path, d))
    raw = t.extractfile("blobs/sha256/" + d[7:]).read()
    if "sha256:" + hashlib.sha256(raw).hexdigest() != d:
        raise RuntimeError("%s: manifest does not match its digest" % path)
    doc = json.loads(raw)
    if not isinstance(doc, dict) or not isinstance(doc.get("config"), dict) or not isinstance(doc.get("layers", []), list):
        raise RuntimeError("%s: not an image manifest" % path)
    mt = doc.get("mediaType") or m.get("mediaType") or MANIFEST_TYPES[0]
    if mt not in MANIFEST_TYPES:
        raise RuntimeError("%s: unsupported manifest type %s" % (path, mt))
    plat = m.get("platform") or {}
    if not plat.get("os") or not plat.get("architecture"):
        raise RuntimeError("%s: index.json names no platform" % path)
    return t, raw, doc, d, mt, plat


HAVE = {}   # digest -> a repository this run already pushed it to (for a cross-repo mount)


def push_blob(reg, repo, t, desc, path):
    if not isinstance(desc, dict):
        raise RuntimeError("%s: bad blob descriptor %r" % (path, desc))
    d, size = desc.get("digest", ""), int(desc.get("size", -1))
    if not DIGEST.match(d) or size < 0:
        raise RuntimeError("%s: bad blob descriptor %r" % (path, desc))
    st, _, _ = reg.req("HEAD", "/v2/%s/blobs/%s" % (repo, d))
    if st == 200:
        return "present"
    # A blob pushed to another repository this run (a shared base layer): ask the registry
    # to mount it instead of uploading it again. 201 = mounted; 202 = it starts an upload.
    if d in HAVE and HAVE[d] != repo:
        st, _, _ = reg.req("POST", "/v2/%s/blobs/uploads/?mount=%s&from=%s" % (repo, urllib.parse.quote(d), HAVE[d]))
        if st == 201:
            HAVE.setdefault(d, repo)
            return "present"
    member = t.getmember("blobs/sha256/" + d[7:])
    if member.size != size:
        raise RuntimeError("%s: blob %s is %d bytes, the manifest says %d" % (path, d[:19], member.size, size))
    st, h, body = reg.req("POST", "/v2/%s/blobs/uploads/" % repo)
    if st != 202 or not h.get("Location"):
        raise RuntimeError("upload start for %s: HTTP %s %s" % (d[:19], st, body[:200]))
    loc = urllib.parse.urljoin(reg.base + "/", h["Location"])
    loc += ("&" if "?" in loc else "?") + "digest=" + urllib.parse.quote(d)
    src = Verifying(t.extractfile(member))
    st, _, body = reg.req("PUT", loc, data=src, headers={"Content-Type": "application/octet-stream",
                                                         "Content-Length": str(size)})
    if "sha256:" + src.h.hexdigest() != d or src.n != size:
        raise RuntimeError("%s: blob %s does not match its digest" % (path, d[:19]))
    if st != 201:
        raise RuntimeError("upload of %s: HTTP %s %s" % (d[:19], st, body[:200]))
    HAVE.setdefault(d, repo)
    return "uploaded"


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n", 1)[0])
    ap.add_argument("archives", nargs="+", help="oci_pull.py archives, one per platform")
    ap.add_argument("--registry", required=True, help="base URL, e.g. https://127.0.0.1:5000")
    ap.add_argument("--ref", required=True, help="repository:tag to push to, e.g. library/postgres:16")
    ap.add_argument("--ca", help="CA certificate to verify the registry with")
    a = ap.parse_args(argv)
    repo, _, tag = a.ref.rpartition(":")
    if not REPO.match(repo or "") or not TAG.match(tag or ""):
        print("oci_push: bad --ref %r (want repository:tag)" % a.ref, file=sys.stderr)
        return 1
    reg = Registry(a.registry, a.ca)
    st, _, _ = reg.req("GET", "/v2/")
    if st != 200:
        print("oci_push: %s/v2/ answered HTTP %s" % (a.registry, st), file=sys.stderr)
        return 1
    entries, uploaded, present, seen = [], 0, 0, set()
    for path in a.archives:
        t, raw, doc, d, mt, plat = load_archive(path)
        key = (plat.get("os"), plat.get("architecture"), plat.get("variant"))
        if key in seen:
            raise RuntimeError("two archives for %s" % "/".join(x for x in key if x))
        seen.add(key)
        with t:
            for desc in [doc["config"]] + list(doc.get("layers") or []):
                if push_blob(reg, repo, t, desc, path) == "uploaded":
                    uploaded += 1
                else:
                    present += 1
        st, _, body = reg.req("PUT", "/v2/%s/manifests/%s" % (repo, d), data=raw, headers={"Content-Type": mt})
        if st != 201:
            raise RuntimeError("manifest %s: HTTP %s %s" % (d[:19], st, body[:200]))
        entries.append({"mediaType": mt, "digest": d, "size": len(raw), "platform": plat})
    if len(entries) == 1:
        top, top_type = raw, entries[0]["mediaType"]
    else:
        top = json.dumps({"schemaVersion": 2, "mediaType": INDEX_TYPE, "manifests": entries}).encode()
        top_type = INDEX_TYPE
    st, _, body = reg.req("PUT", "/v2/%s/manifests/%s" % (repo, tag), data=top, headers={"Content-Type": top_type})
    if st != 201:
        raise RuntimeError("tag %s: HTTP %s %s" % (tag, st, body[:200]))
    print(json.dumps({"ref": "%s:%s" % (repo, tag), "digest": "sha256:" + hashlib.sha256(top).hexdigest(),
                      "platforms": ["/".join(x for x in k if x) for k in sorted(seen, key=str)],
                      "uploaded": uploaded, "present": present}))
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as e:   # every failure is one clean line and exit 1, never a traceback
        print("oci_push: %s" % e, file=sys.stderr)
        sys.exit(1)
