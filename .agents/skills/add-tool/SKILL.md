---
name: add-tool
description: Add a new mirrored tool or app to Val Ark (mirror script, web UI entries, logo, screenshot, test). Use when asked to add, onboard or mirror a tool in the catalog. Apps that only belong in the developer stack need just a data/dev-stack.tsv row instead.
---

# Skill: add-tool — mirror a new tool end to end

A tool is done when every item below is done: the mirror script, the UI, the art and the test all have to agree. Pick the closest
existing script shape first: [`scripts/tools/AGENTS.md`](../../../scripts/tools/AGENTS.md).

## Checklist

- [ ] `scripts/tools/<name>.sh` -- Download/mirror script
- [ ] `web-ui/index.html` -- TOOLS array entry
- [ ] `web-ui/index.html` -- TOOL_META entry
- [ ] `web-ui/logos/<name>.svg` -- Logo (SVG preferred)
- [ ] `web-ui/screenshots/<name>-1.png` -- At least one screenshot
- [ ] `tests/screenshots/specs/web-ui.spec.ts` -- Add to TOOL_IDS array
- [ ] Failures are honest: `log_error` whenever a platform's file is missing/failed (the exit status and the web UI's Mirror result are derived from it — see [gotchas](../../../docs/knowledge/gotchas.md#downloads--mirroring), "Mirroring… ✓ complete"); never end on an unconditional `log_success "… complete"` over a path that can fail
- [ ] Run the tests that cover your change (`tests/test-*.sh`; for a tool, its `TOOL_IDS` spec); `tests/run-all.sh` is the full gate and CI runs it
- [ ] Verify URLs: `curl -sI -o /dev/null -w "%{http_code}" <url>` for each platform

## 1. Download Script (`scripts/tools/<name>.sh`)

```bash
#!/bin/bash
source "$(dirname "$0")/_common.sh"

TOOL_NAME="<display-name>"
PINNED_VERSION="v1.0.0"

download_<name>() {
    log "Downloading ${TOOL_NAME}..."

    local repo="owner/repo"
    local tag=$(github_latest_tag "$repo" "$PINNED_VERSION")

    # linux-arm64
    local url
    url=$(github_asset_url "$repo" "$tag" "linux.*arm64.*tar.gz")
    [ -n "$url" ] && download_and_extract "$url" "${TOOLS_DIR}/linux-arm64/<name>" "<name> linux-arm64" 1

    # linux-x86_64
    url=$(github_asset_url "$repo" "$tag" "linux.*amd64.*tar.gz")
    [ -n "$url" ] && download_and_extract "$url" "${TOOLS_DIR}/linux-x86_64/<name>" "<name> linux-x86_64" 1

    # macos-arm64
    url=$(github_asset_url "$repo" "$tag" "darwin.*arm64.*tar.gz")
    [ -n "$url" ] && download_and_extract "$url" "${TOOLS_DIR}/macos-arm64/<name>" "<name> macos-arm64" 1

    # windows-x64
    url=$(github_asset_url "$repo" "$tag" "windows.*amd64.*zip")
    [ -n "$url" ] && download_and_extract "$url" "${TOOLS_DIR}/windows-x64/<name>" "<name> windows-x64" 1

    log_success "${TOOL_NAME} download complete."
}

[ "${BASH_SOURCE[0]}" = "$0" ] && download_<name>
```

For versioned mirrors that should track upstream, wrap each platform download with
`version_gate "$dest" "$tag"` before and `version_stamp "$dest" "$tag"` after a
successful download (see `scripts/tools/audacity.sh`) so the weekly loop refresh
replaces stale versions without re-downloading current ones.

For tools without portable binaries, use `write_install_hint`:
```bash
write_install_hint "${TOOLS_DIR}/${platform}/<name>" "<name>" "$instructions"
```

## 2. TOOLS Array Entry (`web-ui/index.html`)

Add to the TOOLS array in the appropriate category position:

```javascript
{
    id: '<name>', name: '<Display Name>', category: '<category>', icon: '<X>', iconBg: '#hex', logo: 'logos/<name>.svg', downloadTarget: '<name>',
    desc: '<One-line description>',
    size: '~XX MB',
    platforms: { jetson: 'prebuilt', ubuntu: 'prebuilt', mac: 'prebuilt', windows: 'prebuilt' }, // thor/gb10 inherit jetson; openwrt derived

    downloads: {
        releases: 'https://github.com/owner/repo/releases',
    },
    details: {
        overview: '<2-3 sentence description of what it does and why it matters>',
        features: [
            'Feature 1',
            'Feature 2',
            'Feature 3'
        ],
        screenshots: ['screenshots/<name>-1.png'],
        cli: [
            {cmd: '<command>', desc: '<what it does>'},
        ]
    }
},
```

## Platform Values

The per-tool `platforms` object uses four keys — `jetson` (Linux ARM64), `ubuntu`
(x86_64), `mac` (Apple Silicon), `windows` (x64) — each `'prebuilt'`, `'build'`, or
`'none'`. The web UI **derives** the rest: Jetson Thor and GB10 inherit the `jetson`
(ARM64) status, and OpenWRT routers get the content/sync/infra subset. GPU-accelerated
llama.cpp / whisper.cpp / sd.cpp on ARM64 have no upstream binary and need a CUDA source
build, so those are marked `'build'` for `jetson`.

## Categories

| ID | Label | Examples |
|----|-------|---------|
| `ai-inference` | AI Inference | llama.cpp, whisper.cpp, piper |
| `ai-platform` | AI Platform | Ollama, n8n, ComfyUI |
| `creative` | Creative & Engineering | Blender, GIMP, Godot |
| `media` | Media | FFmpeg, VLC, yt-dlp |
| `community` | Community & Comms | IRC Chat, Mail, Message Boards |
| `infrastructure` | Infrastructure | Syncthing, Kiwix, Redis |
| `dev-tools` | Dev Tools | Helix, VSCodium, btop |

## 3. TOOL_META Entry (`web-ui/index.html`)

Add to the TOOL_META object:

```javascript
'<name>': { maker: '<Company/Author>', website: '<url>', license: '<SPDX>', licenseUrl: '<url>' },
```

## 4. Logo (`web-ui/logos/<name>.svg`)

Create a simple SVG icon (48x48 viewBox). Use geometric shapes representing the tool.

## 5. Screenshot (`web-ui/screenshots/<name>-1.png`)

Download or capture at least one screenshot showing the tool in use. Reference it in the `details.screenshots` array. Standard naming: `<name>-1.png`, `<name>-2.png`.

## 6. Test Integration (`tests/screenshots/specs/web-ui.spec.ts`)

Add the tool ID to the `TOOL_IDS` array (the spec iterates it per tool and asserts the catalog card count matches its length).

## Shared helpers (`_common.sh`)

| Function | Purpose |
|----------|---------|
| `github_latest_tag REPO FALLBACK` | Get latest release tag (falls back to pinned) |
| `github_asset_url REPO TAG PATTERN` | Find asset URL matching grep pattern |
| `download_file URL DEST` | Download single file (retry, `.part` resume, size-verify, atomic rename) |
| `download_and_extract URL DEST LABEL STRIP` | Download + extract archive |
| `version_gate DIR VERSION` | Before a re-mirror: keep DIR if its `.version` marker is current or newer (downgrade-safe; a kept-newer DIR then refuses `download_file` writes, #443), else clear stale artifacts (preserves `.dist/` history) |
| `version_stamp DIR VERSION` | After success: record VERSION in DIR's `.version` marker (never downgrades) |
| `clone_repo URL REF DEST [LABEL] [submodules]` | Shallow git clone (`submodules`: with its submodules, shallow; an older clone gets them on the next run) |
| `create_source_tarball SRC_DIR LABEL VERSION` | Pack a checked-out dir into a `.tar.gz` (excludes `.git`) |
| `scripts/lib/oci_pull.py IMAGE --platform os/arch --out X.tar` | Mirror one platform of a container image as a `docker load` archive (stdlib Python; see `scripts/tools/cad-agent.sh`) |
| `scripts/lib/oci_push.py --registry URL --ref repo:tag A.tar [B.tar]` | Push those archives into a registry, all platforms under one tag (`registry.sh seed`, `scripts/container-images.sh`, #381) |
| `write_install_hint DIR TOOL INSTRUCTIONS` | Write INSTALL.txt for non-binary tools |
| `cuda_build_hint DIR NAME ARCH FLAG BINS [EXTRA]` | INSTALL.txt beside a source clone (llama.cpp / whisper.cpp / sd.cpp): build it offline with the mirrored CMake + Ninja (only written once the clone exists) |
| `mirror_source_tarball TOOL VERSION URL...` | Mirror an upstream release source tarball (first URL that answers) to `tools/sources/<tool>-<version>-src/`; echoes its archive path |
| `build_from_source_hint TOOL TITLE PLATFORM APT_PKG UBUNTU_SRC SRC_PATH BUNDLE STEPS` | INSTALL.txt for a platform with no upstream build: the `desktop-apps` / `desktop-src` .deb sets, the mirrored source tarball, the git bundle and the build steps |
| `ensure_dir PATH` | mkdir -p with safety |
