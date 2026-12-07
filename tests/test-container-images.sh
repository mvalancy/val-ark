#!/bin/bash
###############################################################################
# Test: the curated container images for the LAN registry (#381, #348): data/container-images.tsv,
# scripts/lib/oci_push.py, scripts/container-images.sh and `registry.sh seed`. Offline: a stub
# OCI registry (tests/lib/mini_registry.py) plays the upstream, and again (as the mirrored
# `registry` program, with TLS from the local CA) the Ark's registry. Invariants:
#   - every list row is well formed, with a unique, safe ref
#   - oci_push pushes one archive per platform under one tag (an OCI index), uploads only
#     blobs the registry lacks (a re-push uploads nothing), refuses a corrupt archive and a
#     bad ref, and never follows a Location to another host
#   - container-images.sh pull fetches each image for linux/amd64 + linux/arm64 into
#     <dir>/<ref>/ with its digests and a ref file; a re-pull fetches nothing
#   - registry.sh seed pushes them (writable on loopback only while it runs), then the
#     registry serves the image for both platforms and is read-only again
###############################################################################
PASS=0; FAIL=0
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
pass() { PASS=$((PASS + 1)); }
fail() { echo "FAIL: $1" >&2; FAIL=$((FAIL + 1)); }
. "$ROOT/tests/lib/require-cmd.sh"; require_python3 "container-images"; require_cmd openssl "container-images"; require_cmd curl "container-images"
. "$ROOT/tests/lib/ports.sh"
command -v sha256sum >/dev/null 2>&1 || sha256sum() { shasum -a 256 "$@"; }
case "$(uname -s)-$(uname -m)" in
    Linux-x86_64) ARCH=linux_amd64 ;; Linux-aarch64) ARCH=linux_arm64 ;;
    *) echo "container-images: SKIP (the registry service is Linux only)"; exit 0 ;;
esac
T="$(mktemp -d)"
cleanup() { stop_pids $(pgrep -f -- "$T/" 2>/dev/null); rm -rf "$T"; }
trap cleanup EXIT; trap_signals
: > "$T/none.env"
PUSH="$ROOT/scripts/lib/oci_push.py"; MINI="$ROOT/tests/lib/mini_registry.py"

# --- 1. the list --------------------------------------------------------------------
LIST="$ROOT/data/container-images.tsv"
bad=$(awk -F'|' '!/^#/ && NF {if (NF != 5 || $1 !~ /^[0-9]+$/ || $3 !~ /^[a-z0-9][a-z0-9._\/-]*:[A-Za-z0-9_][A-Za-z0-9_.-]*$/ || $4 !~ /^[0-9.]+$/ || $5 == "") print NR": "$0}' "$LIST")
[ -z "$bad" ] && pass || fail "malformed rows: $bad"
[ -z "$(awk -F'|' '!/^#/ && NF {print $3}' "$LIST" | sort | uniq -d)" ] && [ -z "$(awk -F'|' '!/^#/ && NF {print $2}' "$LIST" | sort | uniq -d)" ] \
    && pass || fail "duplicate images or refs in the list"
! awk -F'|' '!/^#/ && NF {print $3}' "$LIST" | grep -q '\.\.' && ! awk -F'|' '!/^#/ && NF {print $3}' "$LIST" | grep -q '^library/' && pass || fail "refs must be safe and drop Docker Hub's library/"

# --- 2. a two-platform fixture image, pushed upstream with oci_push ----------------
mkdir -p "$T/fx"
python3 -I - "$T/fx" <<'PY'
import hashlib, io, json, sys, tarfile
out = sys.argv[1]
def add(t, name, data):
    i = tarfile.TarInfo(name); i.size = len(data); t.addfile(i, io.BytesIO(data))
for arch in ("amd64", "arm64"):
    layer = ("layer for %s\n" % arch).encode() * 50
    cfg = json.dumps({"architecture": arch, "os": "linux", "rootfs": {"type": "layers", "diff_ids": []}}).encode()
    d = lambda b: "sha256:" + hashlib.sha256(b).hexdigest()
    man = json.dumps({"schemaVersion": 2, "mediaType": "application/vnd.oci.image.manifest.v1+json",
        "config": {"mediaType": "application/vnd.oci.image.config.v1+json", "digest": d(cfg), "size": len(cfg)},
        "layers": [{"mediaType": "application/vnd.oci.image.layer.v1.tar", "digest": d(layer), "size": len(layer)}]}).encode()
    idx = json.dumps({"schemaVersion": 2, "manifests": [{"mediaType": "application/vnd.oci.image.manifest.v1+json",
        "digest": d(man), "size": len(man), "platform": {"os": "linux", "architecture": arch}}]}).encode()
    with tarfile.open("%s/linux-%s.tar" % (out, arch), "w") as t:
        add(t, "oci-layout", b'{"imageLayoutVersion":"1.0.0"}'); add(t, "index.json", idx)
        for b in (man, cfg, layer): add(t, "blobs/sha256/" + d(b)[7:], b)
PY
UP=$(free_port); mkdir -p "$T/up"
python3 -I "$MINI" --port "$UP" --root "$T/up" & 
for _ in $(seq 1 30); do curl -fs -o /dev/null "http://127.0.0.1:$UP/v2/" && break; sleep 0.2; done
python3 -I "$PUSH" --registry "http://127.0.0.1:$UP" --ref x/demo:1 "$T/fx/linux-amd64.tar" "$T/fx/linux-arm64.tar" > "$T/p1" 2>&1 \
    && grep -q '"platforms": \["linux/amd64", "linux/arm64"\]' "$T/p1" && grep -q '"uploaded": 4' "$T/p1" && pass || fail "oci_push: two platforms under one tag: $(cat "$T/p1")"
python3 -I "$PUSH" --registry "http://127.0.0.1:$UP" --ref x/demo:1 "$T/fx/linux-amd64.tar" "$T/fx/linux-arm64.tar" > "$T/p2" 2>&1 \
    && grep -q '"uploaded": 0, "present": 4' "$T/p2" && pass || fail "a re-push uploads nothing: $(cat "$T/p2")"
curl -fs -H 'Accept: application/vnd.oci.image.index.v1+json' "http://127.0.0.1:$UP/v2/x/demo/manifests/1" | grep -q '"architecture": "arm64"' \
    && pass || fail "the tag is an index naming both platforms"
python3 -I "$PUSH" --registry "http://127.0.0.1:$UP" --ref x/demo2:1 "$T/fx/linux-amd64.tar" "$T/fx/linux-arm64.tar" > "$T/pm" 2>&1 \
    && grep -q '"uploaded": 4' "$T/pm" && pass || fail "a separate run uploads to a new repository: $(cat "$T/pm")"
# the same blobs to two repositories in one run: the second mounts them
python3 -I - "$PUSH" "http://127.0.0.1:$UP" "$T/fx" > "$T/pm2" 2>&1 <<'PY' && grep -q "mounted ok" "$T/pm2" && pass || fail "a shared blob is mounted, not uploaded again: $(cat "$T/pm2")"
import importlib.util, sys
spec = importlib.util.spec_from_file_location("oci_push", sys.argv[1]); m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
reg = m.Registry(sys.argv[2]); m.HAVE.clear()
t, raw, doc, d, mt, plat = m.load_archive(sys.argv[3] + "/linux-amd64.tar")
r1 = [m.push_blob(reg, "x/m1", t, b, "a") for b in [doc["config"]] + doc["layers"]]
r2 = [m.push_blob(reg, "x/m2", t, b, "a") for b in [doc["config"]] + doc["layers"]]
print("mounted ok" if r1 == ["uploaded", "uploaded"] and r2 == ["present", "present"] else (r1, r2))
PY
python3 -I "$PUSH" --registry "http://127.0.0.1:$UP" --ref 'Bad Ref' "$T/fx/linux-amd64.tar" > "$T/p3" 2>&1 && fail "a bad ref must be refused" || grep -q "bad --ref" "$T/p3" && pass || fail "bad ref message"
# a corrupt archive: its layer no longer matches the digest the manifest names
python3 -I - "$T/fx/linux-amd64.tar" "$T/fx/bad.tar" <<'PY'
import io, sys, tarfile
src, dst = sys.argv[1:3]
with tarfile.open(src) as s, tarfile.open(dst, "w") as d:
    for m in s.getmembers():
        b = s.extractfile(m).read()
        if m.name.startswith("blobs/") and b.startswith(b"layer"): b = b"tampered!" + b[9:]
        i = tarfile.TarInfo(m.name); i.size = len(b); d.addfile(i, io.BytesIO(b))
PY
python3 -I "$PUSH" --registry "http://127.0.0.1:$UP" --ref x/bad:1 "$T/fx/bad.tar" > "$T/p4" 2>&1 && fail "a corrupt archive must be refused" || pass
! curl -fs -o /dev/null "http://127.0.0.1:$UP/v2/x/bad/manifests/1" && pass || fail "a corrupt archive must leave no tag behind"

# an upload Location on another host is never followed (the blob would go elsewhere)
touch "$T/up/EVIL_LOCATION"
python3 -I "$PUSH" --registry "http://127.0.0.1:$UP" --ref x/other:1 "$T/fx/linux-arm64.tar" > "$T/p6" 2>&1 \
    && fail "a Location to another host must be refused" || grep -q "sent us elsewhere" "$T/p6" && pass || fail "Location refusal message: $(cat "$T/p6")"
rm -f "$T/up/EVIL_LOCATION"

# --- 3. container-images.sh pull, from the stub upstream ----------------------------
printf '# test list\n900|x/demo:1|demo:1|0.01|fixture\n800|x/missing:1|missing:1|0.01|not upstream\n' > "$T/list.tsv"
C="$T/my disk's/c"   # a data root on a removable disk: a space and a quote in the path
pull() { env VAL_ARK_CONFIG="$T/none.env" VAL_ARK_DATA="$T/data" VALARK_CONTAINER_LIST="$T/list.tsv" VALARK_CONTAINER_DIR="$C" \
             VALARK_CONTAINER_UPSTREAM="http://127.0.0.1:$UP" VALARK_CONTAINER_RESERVE_GB=0 bash "$ROOT/scripts/container-images.sh" "$@"; }
pull pull > "$T/o1" 2>&1; rc=$?
[ "$rc" -ne 0 ] && grep -q "x/missing:1 linux/amd64" "$T/o1" && grep -q "pulled 1 image(s), 1 failed" "$T/o1" && pass || fail "pull: one image, one honest failure (rc=$rc): $(cat "$T/o1")"
[ "$(cat "$C/demo/1/ref")" = demo:1 ] && [ -s "$C/demo/1/linux-amd64.tar" ] && [ -s "$C/demo/1/linux-arm64.tar" ] && [ -s "$C/demo/1/linux-arm64.tar.digest" ] \
    && [ ! -e "$C/missing/1/ref" ] && pass || fail "pull layout: $(find "$C" -type f | sed "s|$T/||" | tr '\n' ' ')"
pull status | grep -q "^demo:1 *ready" && pull status | grep -q "^missing:1 *not pulled" && pass || fail "status lists ready and not pulled"
pull pull --only x/demo:1 > "$T/o2" 2>&1
grep -q '"status": "current"' "$C/demo/1/.pull-amd64.log" && grep -q '"status": "current"' "$C/demo/1/.pull-arm64.log" && [ -f "$C/demo/1/ref" ] \
    && pass || fail "a re-pull of the same digests fetches nothing, for either platform"
pull pull --only > "$T/o3" 2>&1; rc=$?
[ "$rc" = 2 ] && grep -q "needs an image name" "$T/o3" && pass || fail "--only with no value is an error, not a hang (rc=$rc)"
pull pull --max-gb 0.5x > "$T/o4" 2>&1; rc=$?
[ "$rc" = 2 ] && pull pull --max-gb 0.5 --only x/demo:1 > "$T/o5" 2>&1 && pass || fail "--max-gb takes a number, decimals too (rc=$rc): $(cat "$T/o4" "$T/o5")"

# --- 4. registry.sh seed into the Ark's registry (the stub plays the mirrored binary) -----
DS="$T/ds/containers/distribution/distribution/v3.1.2"; mkdir -p "$DS" "$T/bin"
cp "$MINI" "$T/bin/registry"; chmod +x "$T/bin/registry"
tar -C "$T/bin" -czf "$DS/registry_3.1.2_${ARCH}.tar.gz" registry
( cd "$DS" && sha256sum "registry_3.1.2_${ARCH}.tar.gz" > "registry_3.1.2_${ARCH}.tar.gz.sha256" )
RP=$(free_port)
reg() { env VAL_ARK_CONFIG="$T/none.env" VAL_ARK_DATA="$T/data" VALARK_DEVSTACK_DIR="$T/ds" VALARK_REGISTRY_DIR="$T/reg" \
            VALARK_TLS_DIR="$T/tls" VALARK_BIND=127.0.0.1 VALARK_REGISTRY_BIND=0.0.0.0 VALARK_REGISTRY_PORT="$RP" bash "$ROOT/scripts/services/registry.sh" "$@"; }
addr() { sed -n 's/^  addr: "\(.*\)"$/\1/p' "$T/reg/config.yml"; }
reg start > "$T/r1" 2>&1 && pass || fail "the registry starts: $(cat "$T/r1")"
reg seed "$C" > "$T/r2" 2>&1; rc=$?
[ "$rc" -eq 0 ] && grep -q "pushed demo:1" "$T/r2" && grep -q "seeded 1 image(s), 0 failed" "$T/r2" && pass || fail "seed pushes the pulled image (rc=$rc): $(cat "$T/r2")"
curl -fs --cacert "$T/tls/ca.crt" -H 'Accept: application/vnd.oci.image.index.v1+json' "https://127.0.0.1:$RP/v2/demo/manifests/1" > "$T/idx" \
    && grep -q '"amd64"' "$T/idx" && grep -q '"arm64"' "$T/idx" && pass || fail "the Ark's registry serves demo:1 for both platforms: $(cat "$T/idx")"
reg status > "$T/r3" 2>&1
head -1 "$T/r3" | grep -q "(read-only)$" && [ "$(addr)" = "0.0.0.0:$RP" ] && pass || fail "read-only again, on its own address, after seeding: $(head -1 "$T/r3") $(addr)"
python3 -I "$PUSH" --registry "https://127.0.0.1:$RP" --ca "$T/tls/ca.crt" --ref demo:2 "$T/fx/linux-amd64.tar" > "$T/p5" 2>&1 \
    && fail "after seeding a push must be refused" || grep -q "HTTP 405" "$T/p5" && pass || fail "the refusal is a 405: $(cat "$T/p5")"
# Interrupted mid-push (SIGTERM): the registry is still put back, read-only on its address.
touch "$T/reg/data/SLOW"
reg seed "$C" > "$T/r4" 2>&1 & SP=$!
for _ in $(seq 1 40); do grep -q "seeding from" "$T/r4" 2>/dev/null && break; sleep 0.25; done
sleep 1
# $! is the subshell running reg(); signal the registry.sh seed process itself (by its pid).
SEEDPID=$(pgrep -f -- "registry.sh seed $C" | head -1)
[ -n "$SEEDPID" ] && kill -TERM "$SEEDPID"
wait "$SP" 2>/dev/null
rm -f "$T/reg/data/SLOW"
reg status > "$T/r5" 2>&1
head -1 "$T/r5" | grep -q "(read-only)$" && [ "$(addr)" = "0.0.0.0:$RP" ] && pass || fail "a seed killed mid-push still restores the registry: $(head -1 "$T/r5") $(addr) / $(cat "$T/r4")"
# The seed-mode start fails: the original registry comes back, and seed says why.
touch "$T/reg/data/FAIL_WRITABLE"
reg seed "$C" > "$T/r6" 2>&1; rc=$?
rm -f "$T/reg/data/FAIL_WRITABLE"
reg status > "$T/r7" 2>&1
[ "$rc" -ne 0 ] && grep -q "could not start the registry for seeding" "$T/r6" && head -1 "$T/r7" | grep -q "(read-only)$" \
    && pass || fail "a failed seed start leaves the registry running as before (rc=$rc): $(head -1 "$T/r7")"
reg stop >/dev/null 2>&1
# A registry that was not running stays stopped after a seed.
reg seed "$C" > "$T/r8" 2>&1
reg status > "$T/r9" 2>&1; grep -q "^registry: stopped" "$T/r9" && pass || fail "seed must not start a registry that was not running: $(head -1 "$T/r9")"

bash -n "$ROOT/scripts/container-images.sh" && python3 -m py_compile "$PUSH" && pass || fail "syntax"
echo "container-images: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
