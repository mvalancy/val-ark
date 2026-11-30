#!/bin/bash
###############################################################################
# Test: data/installers.tsv is well-formed (offline).
#
# The librarian stores every row at installers/<category>/<url basename>
# (scripts/lib/catalog.sh), so two rows in one category whose URLs end in the
# same file name (NVIDIA's public_sources.tbz2 per release, "latest.tar.gz")
# would silently overwrite each other. Also: 9 fields, unique ids, value 0-1000,
# http(s) URL, positive bytes, known category. The rescue-boot pack (#356) is present, each
# row with upstream's checksum file.
###############################################################################
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
. "$ROOT/tests/lib/require-cmd.sh"; require_python3 "installers-catalog"
python3 - "$ROOT/data/installers.tsv" <<'PY'
import re, sys
# Add a new category here when data/installers.tsv gains one.
CATS = {"netboot", "os-install", "rescue", "router-firmware", "jetson-bsp", "server-source"}
errors, ids, dests, rows, rescue = [], {}, {}, 0, []
for n, line in enumerate(open(sys.argv[1]), 1):
    line = line.rstrip("\n")
    if not line.strip() or line.lstrip().startswith("#"):
        continue
    rows += 1
    f = line.split("|")
    if len(f) != 9:
        errors.append(f"line {n}: {len(f)} fields (want 9)"); continue
    value, rid, name, cat, arch, url, size, sha_url, note = f
    if rid in ids: errors.append(f"line {n}: duplicate id {rid} (also line {ids[rid]})")
    ids[rid] = n
    if cat not in CATS: errors.append(f"line {n}: unknown category {cat}")
    if not url.startswith(("https://", "http://")): errors.append(f"line {n}: bad url")
    try:
        if not 0 <= int(value) <= 1000: errors.append(f"line {n}: value {value}")
        if int(size) <= 0: errors.append(f"line {n}: bytes {size}")
    except ValueError:
        errors.append(f"line {n}: non-numeric value/bytes")
    dest = cat + "/" + url.rsplit("/", 1)[-1]
    if dest in dests: errors.append(f"line {n}: {rid} collides with line {dests[dest]} on installers/{dest}")
    dests[dest] = n
    # The rescue-boot pack (#356): x86_64 images at a pinned release, each with upstream's own
    # checksum file, so a bump can be checked against it.
    if cat == "rescue":
        rescue.append(rid)
        if not sha_url.startswith("https://"): errors.append(f"line {n}: rescue row {rid} has no upstream checksum URL")
        if not url.startswith("https://"): errors.append(f"line {n}: rescue row {rid} is not https")
        if arch != "x86_64": errors.append(f"line {n}: rescue row {rid} arch {arch}")
        # pinned rows need a URL upstream keeps: no moving "latest"/"current" path, and not
        # SystemRescue's own CDN, which prunes old releases (SourceForge keeps them)
        if re.search(r"(^|[/_.-])(latest|current)([/_.-]|$)", url.split("://", 1)[-1].split("/", 1)[-1]):
            errors.append(f"line {n}: rescue row {rid} uses a moving latest/current path")
        if "fastly-cdn.system-rescue.org" in url: errors.append(f"line {n}: rescue row {rid} uses the SystemRescue CDN, which prunes old releases")
for want in ("systemrescue-amd64", "clonezilla-live-amd64", "memtest86plus-iso"):
    if want not in rescue: errors.append(f"rescue pack: no {want} row (#356)")
for e in errors:
    print("FAIL:", e, file=sys.stderr)
print(f"installers-catalog: {rows} rows, {len(errors)} problems")
sys.exit(1 if errors else 0)
PY
