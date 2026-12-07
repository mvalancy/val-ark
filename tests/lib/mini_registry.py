#!/usr/bin/env python3
"""A tiny OCI registry for tests (stdlib only): pulls and pushes, optional TLS, read-only mode.

    mini_registry.py --port P --root DIR [--cert C --key K] [--readonly]
    mini_registry.py serve CONFIG.yml      (stands in for distribution's `registry serve`:
                                            reads http.addr, http.tls, readonly, rootdirectory)

Implements what oci_pull.py, oci_push.py and docker use: GET /v2/, HEAD/GET blobs, POST uploads,
PUT uploads?digest= (monolithic, digest verified), HEAD/GET/PUT manifests by tag or digest.
Every response has a Content-Length (curl on OpenSSL 3.5 rejects a TLS body that just ends).
Read-only answers 405 to every write, as distribution does. Blobs are scoped per repository,
as in distribution: a blob pushed to one repository is not there for another."""
import hashlib, http.server, json, os, re, ssl, sys, uuid

ARGS = sys.argv[1:]
if ARGS[:1] == ["--version"]:
    print("registry github.com/distribution/distribution/v3 3.1.2 (test stub)"); sys.exit(0)
if ARGS[:1] == ["serve"]:
    conf = open(ARGS[1]).read()
    def key(k):
        m = re.search(r"^\s*" + k + r":\s*(\S+)", conf, re.M); return m.group(1).strip('"') if m else ""
    addr = key("addr"); HOST, PORT = addr.rsplit(":", 1); HOST = HOST.strip("[]")
    ROOT, CERT, KEY = key("rootdirectory"), key("certificate"), key("key")
    RO = re.search(r"readonly:\s*\n\s*enabled:\s*true", conf) is not None
else:
    a = dict(zip(ARGS[::2], ARGS[1::2])); HOST = "127.0.0.1"; PORT = a["--port"]; ROOT = a["--root"]
    CERT, KEY = a.get("--cert", ""), a.get("--key", ""); RO = "--readonly" in ARGS
# Test switches (files in ROOT): FAIL_WRITABLE = refuse to start writable; SLOW = slow uploads.
if not RO and os.path.exists(os.path.join(ROOT, "FAIL_WRITABLE")):
    print("mini_registry: refusing to start writable (test switch)", file=sys.stderr); sys.exit(1)
os.makedirs(os.path.join(ROOT, "blobs"), exist_ok=True); os.makedirs(os.path.join(ROOT, "manifests"), exist_ok=True)
UPLOADS = {}
D = re.compile(r"^sha256:[0-9a-f]{64}$")

class H(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    def log_message(self, *x): pass
    def send(self, code, body=b"", headers=None):
        self.send_response(code)
        for k, v in (headers or {}).items(): self.send_header(k, v)
        self.send_header("Content-Length", str(len(body))); self.end_headers()
        if self.command != "HEAD": self.wfile.write(body)
    def body(self):
        n = int(self.headers.get("Content-Length") or 0); return self.rfile.read(n) if n else b""
    def link(self, repo, d):
        return os.path.join(ROOT, "blobs", repo.replace("/", "__") + "@" + d[7:])
    def has(self, repo, d):
        return bool(D.match(d)) and os.path.exists(self.link(repo, d)) and os.path.exists(os.path.join(ROOT, "blobs", d[7:]))
    def mpath(self, repo, ref):
        return os.path.join(ROOT, "manifests", repo.replace("/", "__") + "@" + ref.replace(":", "_"))
    def route(self):
        p = self.path.split("?", 1)[0]
        if p == "/v2/": return self.send(200, b"{}")
        m = re.match(r"^/v2/(.+)/(blobs|manifests)/([^/]+)$", p)
        u = re.match(r"^/v2/(.+)/blobs/uploads/([^/]*)$", p)
        if u and self.command in ("POST", "PUT"):
            if RO: return self.send(405, b'{"errors":[{"code":"UNSUPPORTED"}]}')
            if self.command == "POST":
                if os.path.exists(os.path.join(ROOT, "SLOW")):
                    import time; time.sleep(2)
                q = dict(x.split("=", 1) for x in self.path.split("?", 1)[1].split("&") if "=" in x) if "?" in self.path else {}
                md, mf = q.get("mount", "").replace("%3A", ":"), q.get("from", "")
                if md and mf and self.has(mf, md):   # a cross-repository mount
                    open(self.link(u.group(1), md), "w").close()
                    return self.send(201, b"", {"Docker-Content-Digest": md})
                uid = uuid.uuid4().hex; UPLOADS[uid] = True
                if os.path.exists(os.path.join(ROOT, "EVIL_LOCATION")):   # test switch: send the client elsewhere
                    return self.send(202, b"", {"Location": "http://elsewhere.example/v2/upload/" + uid})
                return self.send(202, b"", {"Location": "/v2/%s/blobs/uploads/%s" % (u.group(1), uid)})
            q = dict(x.split("=", 1) for x in self.path.split("?", 1)[1].split("&") if "=" in x) if "?" in self.path else {}
            d = q.get("digest", "").replace("%3A", ":"); data = self.body()
            if u.group(2) not in UPLOADS or not D.match(d) or "sha256:" + hashlib.sha256(data).hexdigest() != d:
                return self.send(400, b'{"errors":[{"code":"DIGEST_INVALID"}]}')
            open(os.path.join(ROOT, "blobs", d[7:]), "wb").write(data)
            open(self.link(u.group(1), d), "w").close()
            return self.send(201, b"", {"Docker-Content-Digest": d})
        if not m: return self.send(404, b"{}")
        repo, kind, ref = m.groups()
        if kind == "blobs":
            if os.path.exists(os.path.join(ROOT, "SLOW")):
                import time; time.sleep(1)
            if self.command in ("GET", "HEAD") and self.has(repo, ref):
                return self.send(200, open(os.path.join(ROOT, "blobs", ref[7:]), "rb").read(), {"Docker-Content-Digest": ref})
            return self.send(404 if self.command in ("GET", "HEAD") else 405, b"{}")
        if self.command in ("GET", "HEAD"):
            f = self.mpath(repo, ref)
            if not os.path.exists(f): return self.send(404, b'{"errors":[{"code":"MANIFEST_UNKNOWN"}]}')
            raw = open(f, "rb").read(); mt = json.loads(raw).get("mediaType", "application/vnd.oci.image.manifest.v1+json")
            return self.send(200, raw, {"Content-Type": mt, "Docker-Content-Digest": "sha256:" + hashlib.sha256(raw).hexdigest()})
        if self.command == "PUT":
            if RO: return self.send(405, b'{"errors":[{"code":"UNSUPPORTED"}]}')
            raw = self.body(); dg = "sha256:" + hashlib.sha256(raw).hexdigest()
            if D.match(ref) and ref != dg: return self.send(400, b'{"errors":[{"code":"DIGEST_INVALID"}]}')
            doc = json.loads(raw)
            for b in ([doc["config"]] + doc.get("layers", [])) if "config" in doc else []:
                if not self.has(repo, b["digest"]): return self.send(400, b'{"errors":[{"code":"BLOB_UNKNOWN"}]}')
            for mm in doc.get("manifests", []):
                if not os.path.exists(self.mpath(repo, mm["digest"])): return self.send(400, b'{"errors":[{"code":"MANIFEST_BLOB_UNKNOWN"}]}')
            open(self.mpath(repo, ref), "wb").write(raw); open(self.mpath(repo, dg), "wb").write(raw)
            return self.send(201, b"", {"Docker-Content-Digest": dg})
        return self.send(405, b"{}")
    do_GET = do_HEAD = do_POST = do_PUT = do_DELETE = route

s = http.server.ThreadingHTTPServer((HOST, int(PORT)), H)
s.handle_error = lambda *a: None   # a client hanging up is not a test failure
if CERT:
    c = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER); c.load_cert_chain(CERT, KEY); s.socket = c.wrap_socket(s.socket, server_side=True)
s.serve_forever()
