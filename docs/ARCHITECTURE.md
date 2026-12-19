<picture>
  <source media="(prefers-color-scheme: dark)" srcset="img/popup/architecture-dark.svg">
  <img src="img/popup/architecture-light.svg" width="100%" alt="Pop-up book scene: How the Ark is built. One config, two entry points, a librarian and a zero-dependency web server.">
</picture>

# Val Ark - Architecture

↑ [Docs](README.md) · [Repo root](../README.md)

Val Ark is an online-optional, local-first mirror of dev/AI tools, AI models, and
offline content (ZIM via Kiwix), with a web UI. It fills a disk of *any* size from
live catalogs and keeps everything intact and verified via a 24/7 self-healing loop.
For the curation/fill engine see [LIBRARIAN.md](LIBRARIAN.md); for the disk layout
and `.env` config see the same doc's "Where data lives" section.

## Contents

- [Architecture Overview](#architecture-overview)
- [Fill Priority Flow](#fill-priority-flow)
- [Self-Healing Loop](#self-healing-loop)
- [Mesh Topology](#mesh-topology)
- [Web Server](#web-server)
- [Content Serving](#content-serving)
- [Platforms](#platforms)
- [Project Structure](#project-structure)

## Architecture Overview

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="img/flow/system-dark.svg">
  <img src="img/flow/system-light.svg" width="100%" alt="Animated diagram: How an Ark works, end to end. Fetch once from the internet, keep it healthy on one disk, share it on the LAN.">
</picture>

<details>
<summary>The detailed component diagram</summary>

```mermaid
%%{init: {'theme': 'base', 'themeVariables': {
  'primaryColor': '#1a2230',
  'primaryBorderColor': '#2a3545',
  'primaryTextColor': '#e8edf4',
  'lineColor': '#4da6ff',
  'secondaryColor': '#131921',
  'tertiaryColor': '#0a0e14'
}}}%%
graph TB
    subgraph Entry["Entry Points"]
        style Entry fill:#1a2230,stroke:#4ade80
        START["start.sh<br/>Menu + CLI"]
        LOOP["loop.sh<br/>24/7 self-heal cron"]
    end

    subgraph WebServer["Web Server"]
        style WebServer fill:#1a2230,stroke:#60a5fa
        SERVER["server.js<br/>zero-dep Node<br/>UI + JSON API + SSE<br/>VALARK_WEB_PORT (3000)"]
        KIWIX["kiwix-serve<br/>auto-launched<br/>Port 8888"]
    end

    subgraph Engine["Librarian Engine"]
        style Engine fill:#1a2230,stroke:#4da6ff
        LIB["librarian.sh<br/>status|plan|fill|verify<br/>evict|maintain|refresh|scout<br/>catalog|request|pin|unpin|pins|site"]
        CAT["lib/catalog.sh<br/>lib/kiwix_catalog.py<br/>live OPDS catalog"]
        PLAN["lib/planner.py<br/>priority model"]
        VERIFY["verify.sh<br/>does it run?"]
    end

    subgraph EnvLayer["Env / Layout"]
        style EnvLayer fill:#1a2230,stroke:#fbbf24
        ENV["lib/valark-env.sh<br/>resolve DATA_ROOT (.env)<br/>symlink repo dirs<br/>disk math + reserve"]
    end

    subgraph Storage["Data Root (any disk)"]
        style Storage fill:#1a2230,stroke:#a78bfa
        MODELS["models/<br/>GGUF + repos"]
        TOOLS["val-ark/tools/<br/>prebuilt binaries"]
        CONTENT["val-ark/content/zim/<br/>ZIM (Kiwix)"]
        INSTALLERS["val-ark/installers/<br/>OS/router images"]
        STATE["val-ark/state/<br/>manifest + health"]
    end

    subgraph External["Live Catalogs / Sources"]
        style External fill:#1a2230,stroke:#fb923c
        KIWIXCDN["Kiwix OPDS + CDN"]
        HF["HuggingFace Hub"]
        GITHUB["GitHub Releases"]
        DIRECT["Direct URLs"]
    end

    START --> LIB
    START --> SERVER
    LOOP --> LIB
    LOOP --> VERIFY
    LOOP --> SERVER

    SERVER --> ENV
    LIB --> ENV
    LIB --> CAT
    LIB --> PLAN
    CAT -.-> KIWIXCDN
    ENV --> Storage

    SERVER -->|API + SSE| TOOLS
    SERVER -->|auto-launch| KIWIX
    KIWIX -->|serves| CONTENT

    LIB -->|aria2 / curl| MODELS
    LIB --> CONTENT
    LIB --> INSTALLERS
    LIB --> STATE
    MODELS -.-> HF
    TOOLS -.-> GITHUB
    INSTALLERS -.-> DIRECT
    VERIFY -.-> STATE
```

</details>

## Fill Priority Flow

The Librarian fills the data root in curation order from **live** catalogs. There is
no fixed tier ceiling — it scales to whatever disk is mounted, stopping at the
reserve (`max(VALARK_RESERVE_PCT%, VALARK_RESERVE_MIN_GB)`) and, if set, the
`VALARK_MAX_GB` footprint cap (bounds Val Ark's own data on a shared disk;
`VALARK_MODEL_MAX_GB` additionally skips oversized single models). See
[LIBRARIAN.md](LIBRARIAN.md) for the full model.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="img/flow/fill-dark.svg">
  <img src="img/flow/fill-light.svg" width="100%" alt="Animated diagram: How the Librarian fills a disk. Essentials, then apps, the library, then models, until the disk reaches its reserve.">
</picture>

<details>
<summary>The detailed fill flow</summary>

```mermaid
%%{init: {'theme': 'base', 'themeVariables': {
  'primaryColor': '#1a2230',
  'primaryBorderColor': '#2a3545',
  'primaryTextColor': '#e8edf4',
  'lineColor': '#4da6ff',
  'secondaryColor': '#131921',
  'tertiaryColor': '#0a0e14'
}}}%%
flowchart TD
    START([fill]) --> REFRESH["Refresh live catalogs<br/>Kiwix OPDS + models + installers"]
    REFRESH --> PLANNER["planner.py builds ordered plan<br/>budget = fillable bytes<br/>(reserve + optional VALARK_MAX_GB cap)"]
    PLANNER --> P0

    subgraph P0["0. Grid-down essentials"]
        style P0 fill:#1a2230,stroke:#f87171
        D0["data/essentials.tsv in rank order<br/>smallest variant that fits;<br/>a misfit is skipped, never blocks"]
    end

    P0 --> P1
    subgraph P1["1. Diversity first"]
        style P1 fill:#1a2230,stroke:#4ade80
        D1["Smallest item from every<br/>category before deepening any"]
    end

    P1 --> P2
    subgraph P2["2. Small valuable"]
        style P2 fill:#1a2230,stroke:#4da6ff
        D2["Items by value/byte,<br/>capped per category"]
    end

    P2 --> P3
    subgraph P3["3. Fill remaining"]
        style P3 fill:#1a2230,stroke:#a78bfa
        D3["Big flagships by value<br/>full Wikipedia, large quants, ISOs"]
    end

    subgraph P4["Trade up (on request, not during fill)"]
        style P4 fill:#1a2230,stroke:#fb923c
        D4["evict or a request that must fit the cap<br/>drop lowest value/byte, unpinned<br/>never a sole category rep"]
    end

    P1 --> DL{Headroom<br/>above reserve?}
    P0 --> DL
    P2 --> DL
    P3 --> DL
    DL -->|No| DONE([stop at reserve])
    DL -->|Yes| GET["download_one<br/>aria2 -x8 (curl fallback)<br/>resume, retry, size-verify,<br/>atomic rename, flock"]
    GET --> DONE
```

</details>

## Self-Healing Loop

`loop.sh once` runs one maintenance cycle; `loop.sh install [minutes]` registers a
flock-guarded cron so it survives reboots. The install adds **two** entries: an
`@reboot` line (90 s after boot, once the `nofail` fstab mount of the data disk is
up) so the Ark resumes within ~90 s of a reboot, plus the periodic `*/N` tick that
keeps it healthy. Each cycle restarts the web server + kiwix + the enabled
community services (`VALARK_SERVICES`), keeps the optional standard-port redirect
in place (`VALARK_WEB_PUBLIC_PORT`), mirrors Val Ark's own source for LAN
self-replication (`scripts/mirror-self.sh`), refreshes the live catalog, link-checks,
integrity-verifies, re-fills pinned requests, runs a bounded top-up fill (plus a weekly
refresh of the tool mirror to the latest upstream versions, `VALARK_TOOL_REFRESH_DAYS`),
functionally verifies, smoke-tests the UI, sweeps plain-file uploads through the
fail-closed moderation check, and writes a self-heal snapshot — so a reboot needs no
manual steps. Each cycle is safe to
run repeatedly and concurrently with a standalone fill (the fill flock prevents
double-downloading) and never aborts on a single failure. TLS certs persist under
`~/.config/val-ark/tls` and the server re-bootstraps them on first boot, so HTTPS
comes back automatically too (see [`ENCRYPTION.md`](ENCRYPTION.md)).

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="img/flow/heal-loop-dark.svg">
  <img src="img/flow/heal-loop-light.svg" width="100%" alt="Animated diagram: The self-healing loop. Every 30 minutes, and after a reboot, the Ark checks itself and fixes what it can.">
</picture>

<details>
<summary>The detailed loop diagram</summary>

```mermaid
%%{init: {'theme': 'base', 'themeVariables': {
  'primaryColor': '#1a2230',
  'primaryBorderColor': '#2a3545',
  'primaryTextColor': '#e8edf4',
  'lineColor': '#4da6ff',
  'secondaryColor': '#131921',
  'tertiaryColor': '#0a0e14'
}}}%%
flowchart TD
    CRON([cron / loop.sh once]) --> WRITE["1. Ensure disk writable<br/>self-heal ro/NTFS reverts"]
    WRITE --> LAYOUT["2. Repair repo to disk symlinks"]
    LAYOUT --> WEB["2b. Ensure web server + kiwix up"]
    WEB --> PUB["2c. Ensure standard-port access<br/>VALARK_WEB_PUBLIC_PORT redirect"]
    PUB --> SVCS["2d. Ensure enabled community<br/>services up (VALARK_SERVICES)"]
    SVCS --> SELF["2e. Self-mirror<br/>own source for LAN bootstrap"]
    SELF --> LDHCP["2f. Link DHCP (opt-in)<br/>serve a direct-plugged laptop"]
    LDHCP --> TSMODE["2g. Tailscale mode check<br/>warn on userspace networking"]
    TSMODE --> MDNS["2h. Publish name.local<br/>avahi when present, else show the LAN IP"]
    MDNS --> REFRESH["3. Refresh live catalog<br/>heals content links, no stale dates"]
    REFRESH --> LINK["4. Link check + repair<br/>tool/installer URLs, web-ui assets"]
    LINK --> INTEG["5. Integrity verify<br/>requeue corrupt/short files"]
    INTEG --> PINS["5b. Re-fill pinned requests<br/>user picks win before generic fill"]
    PINS --> TOOLREF["5c. Weekly tool refresh<br/>mirrored apps to latest upstream"]
    TOOLREF --> DEVSTACK["5d. Weekly dev-stack mirror<br/>release_mirror.py, reserve + budget"]
    DEVSTACK --> FILL["6. Bounded top-up fill<br/>essentials, apps, library, then models"]
    FILL --> FUNC["7. Functional verification<br/>verify.sh: tools run, kiwix serves,<br/>tiny LLM infers, fleet reachable"]
    FUNC --> UISMOKE["7b. UI smoke<br/>dynamic controls + back-to-ark nav"]
    UISMOKE --> MOD["7c. Moderation sweep<br/>quarantine flagged uploads"]
    MOD --> GIMP["7d. Gitea bundle import (opt-in)<br/>source bundles as read-only repos"]
    GIMP --> REPORT["8. Report + coordination<br/>librarian maintain"]
    REPORT --> SNAP["8b. Self-heal snapshot<br/>state/selfheal.json + heal-events.jsonl"]
    SNAP --> DONE([cycle complete])
```

</details>

## Mesh Topology

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="img/flow/fleet-dark.svg">
  <img src="img/flow/fleet-light.svg" width="100%" alt="Animated diagram: One Ark, many machines. Share one Ark across the LAN, or set up new ones from it, without the internet.">
</picture>

The data root is **NFS-exportable**: fleet nodes mount the single shared mirror and
run GPU inference on served models over the network. Syncthing additionally offers
opportunistic P2P replication to peers. `verify.sh fleet` SSHes to each host in
`VALARK_FLEET` (set in `.env`), confirms it mounts the shared disk, and runs a real
inference check. Nothing host-specific is committed — see `.env.example`.

<details>
<summary>The detailed mesh diagram</summary>

```mermaid
%%{init: {'theme': 'base', 'themeVariables': {
  'primaryColor': '#1a2230',
  'primaryBorderColor': '#2a3545',
  'primaryTextColor': '#e8edf4',
  'lineColor': '#4da6ff',
  'secondaryColor': '#131921',
  'tertiaryColor': '#0a0e14'
}}}%%
graph TB
    subgraph Internet["Internet (online-optional)"]
        style Internet fill:#1a2230,stroke:#fb923c
        CAT["Live catalogs<br/>Kiwix / HuggingFace / GitHub"]
    end

    subgraph Server["Val Ark Server"]
        style Server fill:#1a2230,stroke:#4ade80
        LIB["librarian.sh + loop.sh"]
        STORE["Data Root<br/>models + tools + content<br/>(NFS export)"]
        SYNC["Syncthing<br/>P2P daemon"]
        WEBUI["server.js Web UI"]
    end

    subgraph Fleet["Mesh Fleet"]
        style Fleet fill:#1a2230,stroke:#a78bfa
        N1["Jetson Orin / Thor"]
        N2["GB10 Grace-Blackwell"]
        N3["x86_64 / Apple Silicon"]
        RT["OpenWRT router<br/>content/sync subset"]
    end

    CAT -->|"initial fill (online)"| LIB
    LIB --> STORE
    STORE -->|"NFS mount<br/>(offline OK)"| N1
    STORE -->|"NFS mount"| N2
    STORE -->|"NFS mount"| N3
    N1 -->|"GPU inference<br/>on served models"| STORE
    N2 -->|"GPU inference"| STORE
    SYNC <-.->|"Syncthing P2P"| RT
```

</details>

## Web Server

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="img/flow/request-dark.svg">
  <img src="img/flow/request-light.svg" width="100%" alt="Animated diagram: What happens when you tap Request. From one tap on any device to a file on the disk, with live progress on the way.">
</picture>

This is the **dynamic** way to serve an Ark. The **static** way needs no server: the
pages written by `librarian.sh site` work from any file share. [SERVING.md](SERVING.md) compares
the two.

`server.js` is a **zero-dependency Node** server. It serves the static web UI plus a
JSON API and Server-Sent Events (SSE) for live progress. Download actions spawn the
relevant shell scripts as child processes and stream their output back to the browser.
The listen port comes from `VALARK_WEB_PORT` (`.env`, default 3000);
`VALARK_WEB_EXTRA_PORTS` adds extra listen ports, and the loop can hold a NAT
redirect from a standard port (`VALARK_WEB_PUBLIC_PORT`, e.g. 80). `/api/health`
returns `{status:"ok", version}` so the loop and `verify.sh` can confirm it is really
the Val Ark server and not another app squatting the port. File downloads support
HTTP Range (resumable), and `/api/archive/<path>` streams any mirrored file or
directory (as tar.gz).

It also acts as a same-origin **reverse proxy** for embedded sub-apps: `/app/<id>/`
fronts each community service (chat, mail, forum, paste, gitea). The offline library is
the exception (#327): kiwix-serve is fronted by the same process on **its own origin**,
separate listeners on `VALARK_KIWIX_WEB_PORT` (default 3090) and `VALARK_KIWIX_HTTPS_PORT`
(default 8493) that serve nothing but `/kiwix/`, so third-party ZIM pages never share an
origin with the admin UI; the UI's `/kiwix/...` redirects there and the Library page frames
it. All these upstreams bind `127.0.0.1` and are reached only through `server.js`. See [COMMUNITY.md](COMMUNITY.md) for the community/comms layer and its
LAN-only, no-federation security model.

<details>
<summary>The detailed server diagram</summary>

```mermaid
%%{init: {'theme': 'base', 'themeVariables': {
  'primaryColor': '#1a2230',
  'primaryBorderColor': '#2a3545',
  'primaryTextColor': '#e8edf4',
  'lineColor': '#4da6ff',
  'secondaryColor': '#131921',
  'tertiaryColor': '#0a0e14'
}}}%%
sequenceDiagram
    participant Browser
    participant server.js
    participant filesystem
    participant download script

    Browser->>server.js: GET /api/status
    server.js->>filesystem: scan tools/ + content/zim/
    filesystem-->>server.js: listing + metadata + kiwix status
    server.js-->>Browser: JSON response

    Browser->>server.js: POST /api/download/{tools|models|content}
    server.js->>download script: spawn child process
    loop Progress updates
        download script-->>server.js: stdout/stderr
        server.js-->>Browser: SSE progress events
    end
    download script-->>server.js: exit code
    server.js-->>Browser: SSE completion event
```

</details>

## Content Serving

On startup (and again whenever the loop heals it), `server.js` scans `content/zim/`
for complete `.zim` files. If any exist it auto-launches `kiwix-serve` on port 8888
(loopback-only, fronted by the library's own origin, see above) with the whole ZIM
library. The web UI polls `/api/status`, sees kiwix is running, and shows a
"Browse Wikipedia" banner linking to the offline encyclopedia. The ZIM
catalog is fetched **live** from the Kiwix OPDS feed, so download dates are never
stale.

<details>
<summary>The detailed content-serving diagram</summary>

```mermaid
%%{init: {'theme': 'base', 'themeVariables': {
  'primaryColor': '#1a2230',
  'primaryBorderColor': '#2a3545',
  'primaryTextColor': '#e8edf4',
  'lineColor': '#4da6ff',
  'secondaryColor': '#131921',
  'tertiaryColor': '#0a0e14'
}}}%%
sequenceDiagram
    participant server.js
    participant filesystem
    participant kiwix-serve
    participant Browser

    Note over server.js: Startup / loop heal
    server.js->>filesystem: scan content/zim/ for .zim
    filesystem-->>server.js: complete ZIM files
    server.js->>kiwix-serve: spawn on :8888 with library
    kiwix-serve-->>server.js: listening on :8888

    Browser->>server.js: GET /api/status
    server.js-->>Browser: {kiwix: {running: true, port: 8888}}
    Note over Browser: Shows "Browse Wikipedia" banner

    Browser->>server.js: GET :3000/kiwix/<zim>/article
    server.js-->>Browser: 302 to :3090/kiwix/<zim>/article (the library's own origin)
    Browser->>server.js: GET :3090/kiwix/<zim>/article
    server.js->>kiwix-serve: proxy to 127.0.0.1:8888
    kiwix-serve-->>server.js: article (HTML)
    server.js-->>Browser: article (HTML, frame-ancestors = the Val Ark UI)
```

</details>

## Platforms

Tools ship as prebuilt binaries per platform; the web UI lets you pick one and shows
its availability. GPU-accelerated `llama.cpp` / `whisper.cpp` / `sd.cpp` on aarch64
require a CUDA source build (no upstream binary) — see [PLATFORMS.md](PLATFORMS.md).

| web-ui platform | Arch / tools dir | Notes |
|-----------------|------------------|-------|
| `jetson` | `linux-arm64` | Jetson Orin |
| `thor` | `linux-arm64` | Jetson Thor (inherits arm64) |
| `gb10` | `linux-arm64` | GB10 Grace-Blackwell (SBSA) |
| `ubuntu` | `linux-x86_64` | Ubuntu / Debian / Fedora |
| `mac` | `macos-arm64` | Apple Silicon |
| `windows` | `windows-x64` | Windows 10/11 |
| `openwrt` | `linux-arm64` | Routers; content/sync/infra subset only |

## Project Structure

| Path | Purpose |
|------|---------|
| `start.sh` | Interactive menu + CLI (setup, download, update, monitor, status, serve, cron, service, chat, transcribe, image, speak, test, screenshots, optimize-images, uninstall) |
| `scripts/librarian.sh` | Disk-fill + curation engine (`status\|plan\|fill\|verify\|evict\|maintain\|refresh\|scout\|catalog\|request\|pin\|unpin\|pins\|site`) |
| `scripts/loop.sh` | 24/7 self-healing + verification cycle (`once\|run\|install\|uninstall`) |
| `scripts/verify.sh` | Functional checks: tools run, kiwix serves, LLM infers, fleet reachable |
| `scripts/lib/valark-env.sh` | Resolve `DATA_ROOT` from `.env`, symlink repo dirs, disk math |
| `scripts/lib/catalog.sh` | Build candidate catalog (models/installers + live ZIM) |
| `scripts/lib/kiwix_catalog.py` | Fetch + parse the live Kiwix OPDS catalog |
| `scripts/lib/planner.py` | Apply the priority model (essentials first) to produce the ordered plan |
| `scripts/lib/{release,git_bundle,lastbook,references}_mirror.py`, `apt_offline.py`, `oci_pull.py` | Mirror CLIs: dev + security stack (loop step 5d, before the fill), git bundles and offline APT sets (standalone, run by hand); Lastbook, cad-agent references and container images (driven by `scripts/tools/*.sh`) (see [`scripts/lib/AGENTS.md`](../scripts/lib/AGENTS.md)) |
| `scripts/mirror-self.sh` | Package Val Ark's own source for LAN self-replication (`/bootstrap.sh`) |
| `scripts/services/` | Community services (chat, mail, forum, paste, SeaweedFS) |
| `scripts/download-tools.sh` | Mirror prebuilt tool binaries (per `scripts/tools/*.sh`) |
| `scripts/download-models.sh` | Tiered model downloads |
| `scripts/server.js` | Zero-dep Node web UI + JSON API + SSE; auto-launches kiwix |
| `scripts/setup.sh` / `status.sh` / `monitor.sh` | Deps, inventory, progress |
| `data/*.tsv` | Catalog source rows: essentials, installers, models-extra (librarian); dev-stack, apt-sets, source-repos (standalone mirrors). Schemas in [`data/AGENTS.md`](../data/AGENTS.md) |
| `web-ui/` | Static dashboard (TOOLS array, logos, screenshots) |
| `tests/` | Bash validators (`test-*.sh`) + Playwright suite under `tests/screenshots/` |
| `.env.example` | Documented machine config (`VAL_ARK_DATA`, `VALARK_WEB_PORT`, `VALARK_FLEET`, reserve) |

Val Ark currently mirrors **50+** tools (the web UI's tool cards; `scripts/tools/*.sh` also holds the content mirrors and the Node runtime). The scripts never
install anything on the server itself — they mirror binaries and write install hints
for the user. See [TOOLS.md](TOOLS.md) for the catalog and [LIBRARIAN.md](LIBRARIAN.md)
for the fill engine.
