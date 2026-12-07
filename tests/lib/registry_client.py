#!/usr/bin/env python3
"""Tiny registry API client for tests (no docker needed): push a one-layer image, or pull one
and check every digest. Usage: registry_client.py push|pull BASE CAFILE NAME:TAG"""
import hashlib, json, ssl, sys, urllib.error, urllib.request

def req(method, url, ctx, data=None, headers=None):
    r = urllib.request.Request(url, data=data, method=method, headers=headers or {})
    try:
        with urllib.request.urlopen(r, context=ctx, timeout=20) as resp:
            return resp.status, dict(resp.headers), resp.read()
    except urllib.error.HTTPError as e:
        return e.code, dict(e.headers), e.read()

def push(base, ctx, name, tag):
    layer = b"hello from the ark\n"
    config = json.dumps({"architecture": "amd64", "os": "linux", "rootfs": {"type": "layers", "diff_ids": []}}).encode()
    blobs = []
    for b in (layer, config):
        d = "sha256:" + hashlib.sha256(b).hexdigest()
        st, h, _ = req("POST", f"{base}/v2/{name}/blobs/uploads/", ctx)
        if st != 202:
            print(f"upload start: {st}"); return 1
        loc = h.get("Location"); loc = loc if loc.startswith("http") else base + loc
        st, _, body = req("PUT", loc + ("&" if "?" in loc else "?") + "digest=" + d, ctx, data=b,
                          headers={"Content-Type": "application/octet-stream"})
        if st != 201:
            print(f"upload: {st} {body[:200]}"); return 1
        blobs.append((d, len(b)))
    m = {"schemaVersion": 2, "mediaType": "application/vnd.oci.image.manifest.v1+json",
         "config": {"mediaType": "application/vnd.oci.image.config.v1+json", "digest": blobs[1][0], "size": blobs[1][1]},
         "layers": [{"mediaType": "application/vnd.oci.image.layer.v1.tar", "digest": blobs[0][0], "size": blobs[0][1]}]}
    st, _, body = req("PUT", f"{base}/v2/{name}/manifests/{tag}", ctx, data=json.dumps(m).encode(),
                      headers={"Content-Type": "application/vnd.oci.image.manifest.v1+json"})
    print(f"manifest: {st}")
    return 0 if st == 201 else 1

def pull(base, ctx, name, tag):
    st, _, body = req("GET", f"{base}/v2/{name}/manifests/{tag}", ctx,
                      headers={"Accept": "application/vnd.oci.image.manifest.v1+json"})
    if st != 200:
        print(f"manifest: {st}"); return 1
    m = json.loads(body)
    for d in [m["config"]["digest"]] + [l["digest"] for l in m["layers"]]:
        st, _, b = req("GET", f"{base}/v2/{name}/blobs/{d}", ctx)
        if st != 200 or "sha256:" + hashlib.sha256(b).hexdigest() != d:
            print(f"blob {d}: {st}"); return 1
    print("pulled", len(m["layers"]), "layer(s), digests ok")
    return 0

if __name__ == "__main__":
    op, base, ca, ref = sys.argv[1:5]
    name, tag = ref.rsplit(":", 1)
    ctx = ssl.create_default_context(cafile=ca)
    sys.exit((push if op == "push" else pull)(base, ctx, name, tag))
