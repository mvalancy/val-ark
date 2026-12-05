<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../docs/img/popup/scripts-dark.svg">
  <img src="../docs/img/popup/scripts-light.svg" width="100%" alt="Pop-up book scene: The scripts. Orchestration, curation and the server; all find the data through one file.">
</picture>

# Scripts

Orchestration, curation, and server layer for Val Ark. All scripts resolve their
data location through `lib/valark-env.sh`, so they can be run from the project root
or from this directory.

## Architecture

```mermaid
flowchart TD
    start[start.sh] --> setup[setup.sh]
    start --> dt[download-tools.sh]
    start --> srv[server.js]
    start --> loop[loop.sh]

    loop -->|every cycle| env[lib/valark-env.sh<br/>data-root + layout]
    loop --> lib[librarian.sh]
    loop --> vfy[verify.sh]
    loop --> srv

    lib --> cat[lib/catalog.sh]
    lib --> plan[lib/planner.py<br/>essentials-first plan]
    plan --> ess[data/essentials.tsv<br/>phase 0]
    cat --> kiwix[lib/kiwix_catalog.py<br/>live OPDS]
    cat --> tsv[data/installers.tsv<br/>data/models-extra.tsv]

    loop -->|2e| self[mirror-self.sh<br/>LAN self-replication]
    loop -->|7c| sweep[lib/mod-sweep.sh<br/>moderation sweep]
    loop -->|7d opt-in| gimp[services/gitea.sh import] --> gi[lib/gitea_import.py<br/>bundles into Gitea]

    loop -->|5d| rel[lib/release_mirror.py] --> devtsv[data/dev-stack.tsv]
    manual([run by hand]) --> apt[lib/apt_offline.py] --> apttsv[data/apt-sets.tsv]
    manual --> gb[lib/git_bundle_mirror.py] --> srctsv[data/source-repos.tsv]

    lib -->|aria2 / curl| zim[content/zim ZIMs]
    lib --> models[models/]
    lib --> inst[installers/]

    dt --> tools[scripts/tools/*.sh]
    tools --> toolbins[tools/<platform>/]

    srv --> webui[web-ui/]
    srv --> api[JSON API + SSE]
    srv -->|auto-launch| ks[kiwix-serve]
    ks --> zim

    vfy --> fleet[fleet nodes over SSH<br/>NFS-shared mirror]
    env -.->|NFS export| fleet
```

## Data Root (`lib/valark-env.sh`)

Every script sources `lib/valark-env.sh` to learn **where** Val Ark keeps data. It
resolves `DATA_ROOT` from `$VAL_ARK_DATA` (set in the git-ignored `.env` — see
[`.env.example`](../.env.example)), else autodetects the largest writable mount,
else falls back to the repo directory for single-disk/dev use. Models live at
`<root>/models`; everything else under `<root>/val-ark/{tools,content,sources,assets,installers,state}`.
Repo-relative dirs are symlinked onto the disk so legacy scripts keep working, and
the layout scales to any disk size. The data disk is NFS-exportable so a fleet can
mount one shared mirror — see [Platforms](../docs/PLATFORMS.md).

## Script Reference

| Script | Purpose |
|--------|---------|
| `setup.sh` | First-run dependency checks and directory creation |
| `update.sh` | Update the Ollama installers, tool logos/assets, and check for new tool releases |
| `librarian.sh` | Scalable, diversity-first disk-fill + curation engine (see below) |
| `loop.sh` | 24/7 self-healing + verification cycle; installs a cron driver |
| `verify.sh` | Functional checks: tools run, kiwix serves, LLM infers, fleet reachable |
| `valark` | Admin & recovery CLI (Phase-2 safety net): set/verify the admin passcode, use-mode, `claim`, `reset --tier1\|--tier2` — every reset touches only `<state>`, never content/models |
| `download-tools.sh` | Orchestrates tool downloads via `scripts/tools/*.sh` |
| `download-models.sh` | Curated AI model downloads to `<root>/models/` (resumable, never aborts) |
| `download-zims.sh` | Direct ZIM content downloads for Kiwix |
| `mirror-self.sh` | Self-replication: package the codebase (git bundle + tarball + VERSION) under `<data>/sources/val-ark/`, served at `/sources/` + `/bootstrap.sh` |
| `server.js` | Zero-dependency Node.js server: web UI + JSON API + SSE; auto-serves Kiwix |
| `audit-tools.sh` | Report mirrored vs. missing tool binaries per platform |
| `monitor.sh` | Watch active downloads and disk usage |
| `status.sh` | Print current state of downloads, tools, and disk |
| `retry-failed.sh` | Re-attempt previously failed model downloads |
| `release.sh` | Tag a release from the `VERSION` file (`./release.sh [--push]`; unprefixed tags, e.g. `0.1.10`) |
| `screenshots.sh` | Capture web/terminal screenshots for docs |
| `optimize-images.py` | Compress/resize web-ui screenshots and logos |
| `docs/popup_art.py` | Generate the animated pop-up-book chapter art in `docs/img/popup/` (`--check` for CI) |
| `docs/flow_art.py` | Generate the animated flow diagrams in `docs/img/flow/` (`--check` for CI) |
| `docs/story_art.py` | Generate the storybook scenes in `docs/img/story/` (`--check` for CI) |
| `uninstall.sh` | Remove Val Ark config (leaves models and tools intact) |

Shared library under `lib/` — sourced/required building blocks, not entry points
(full contract in [`lib/AGENTS.md`](lib/AGENTS.md)):

| File | Purpose |
|------|---------|
| `lib/valark-env.sh` | Resolve data root, layout, disk math, writability self-heal, URL checks |
| `lib/catalog.sh` | Unify live ZIM + model + installer download candidates |
| `lib/kiwix_catalog.py` | Fetch the live Kiwix OPDS feed → TSV (no stale dates ever) |
| `lib/planner.py` | Order candidates into a diversity-first download plan |
| `lib/catalog-parse.js` | Parse `librarian.sh catalog` TSV into the web browse feed (ZIM language filter narrows output only, #57) |
| `lib/moderation.sh` | Fail-closed on-device moderation decision core (allow/block/hold) — screens bytes, prints one JSON verdict |
| `lib/mod-sweep.sh` | Loop enforcement: screen files already stored on the box, quarantine anything not cleanly allowed |
| `lib/auth.js` | Admin identity: one scrypt passcode + HMAC sessions; shared by `server.js` and the `valark` CLI |
| `lib/commission.js` | First-boot claim/commissioning + config store (profile/use-mode/recovery/moderation); shared by `server.js` and `valark` |
| `lib/tls.sh` | Offline local certificate authority (CA + server leaf) for LAN HTTPS with no internet |
| `lib/jobs.js` | Download/mirror job manager behind `/api/status/downloads` + SSE: real-byte progress, honest terminal states, restart recovery |
| `lib/tool-scan.js` | Mirrored-tool directory scan + per-platform mirror verification (sees through wrapper dirs) |
| `lib/release_mirror.py` | Loop step 5d (before the fill) or by hand: the current release of every `data/dev-stack.tsv` project, every platform (`plan` / `fetch`) |
| `lib/devstack.js` | The developer stack for the web UI and `verify.sh`: `data/dev-stack.tsv` joined with the mirrored tree (`/api/devstack`), the offline guides, and the run-check plan (`checks`) |
| `lib/hf_scout.py` | Weekly Hugging Face model scout: speech + vision models (any age, ≤ 6 GB) and new open models (≤ 10 GB) as `models-extra.tsv` rows, cached by `catalog.sh` and run by `librarian.sh scout` / `maintain` (bounded by `VALARK_SCOUT_TIMEOUT`, 30 min) |
| `lib/static_site.py` | Static browse pages (`index.html` + `browse/`) for plain file shares: cards with pictures, descriptions, sizes and relative links; run by `librarian.sh site` / `maintain` |
| `lib/apt_offline.py` | Standalone: dependency-complete offline APT sets from `data/apt-sets.tsv`, indexed as a flat repo |
| `lib/git_bundle_mirror.py` | Standalone: full-history git bundles of `data/source-repos.tsv` (`plan` / `mirror` / `verify`) |
| `lib/gitea_import.py` | Loop step 7d (opt-in, `VALARK_GITEA_IMPORT=1`) or `services/gitea.sh import`: each verified bundle into Gitea's `mirror` organisation as an archived, read-only repo; idempotent, bounded per run (`run` / `names` / `status`) |
| `lib/lastbook_mirror.py` | The current Lastbook release, budget-sized (used by `tools/lastbook.sh`) |
| `lib/references_mirror.py` | Private content-addressed archive of cad-agent's reference library (used by `tools/cad-agent-references.sh`) |
| `lib/oci_pull.py` | One platform of a container image as a `docker load` tar, no Docker needed (used by `tools/cad-agent.sh`) |

## Librarian (`librarian.sh`)

Fills a disk of **any size** from live catalogs in priority order:
`grid-down essentials`, then apps → library → models → bulk, each `diversity → small-valuable → fill-remaining` (#347; `fill` never evicts; it only drops a smaller copy once a fuller version of the same item is on disk; `evict` and `request` trade up when room is needed). Downloads prefer
**aria2** multi-connection (~3× faster on per-connection-throttled mirrors) with a
curl fallback; both resume, retry, verify size, atomic-rename, and never abort on a
single failure. A single `flock` prevents concurrent fills from racing.

```bash
./librarian.sh status              # disk + coverage summary
./librarian.sh plan [--budget B]   # dry-run: print the ordered plan
./librarian.sh fill [opts]         # execute the plan, bounded
./librarian.sh verify              # integrity-check managed files; requeue bad
./librarian.sh evict --need BYTES  # free space (lowest value/byte, protect diversity)
./librarian.sh maintain            # refresh (+ weekly scout) + verify + bounded top-up + health report + static pages
./librarian.sh refresh             # refresh the live Kiwix catalog cache
./librarian.sh scout               # scout Hugging Face for new models now (weekly otherwise)
./librarian.sh catalog [content|model|installer|all]  # not-yet-downloaded items (browse feed)
./librarian.sh request <content|model|tool> <id>  # pin + fetch ONE item now
./librarian.sh pin <kind> <id> / unpin <id>       # keep an item; pins are never evicted
./librarian.sh pins [--refill]     # list pins / re-fetch any that went missing
./librarian.sh site                # rewrite the static browse pages (index.html + browse/) for plain file shares
```

`fill`/`maintain` accept `--max-bytes B`, `--max-items N`, `--time SECONDS`, and
`--budget B`. See [`docs/LIBRARIAN.md`](../docs/LIBRARIAN.md) for the full model.

## 24/7 Loop (`loop.sh`)

One cycle is safe to run repeatedly and concurrently with a standalone fill. In order:
ensure the data disk is writable → repair the symlink layout → ensure the web server
(and Kiwix) is up → keep the standard-port redirect (`VALARK_WEB_PUBLIC_PORT`) → keep
enabled community services up → self-mirror Val Ark's source (LAN bootstrap) → refresh
the live catalog (heals content links) → link-check + repair → integrity verify →
re-fill pinned requests → bounded top-up fill → weekly tool refresh → functional
verification → UI smoke → moderation sweep of uploads → opt-in Gitea import of the
source bundles → report + coordination →
self-heal snapshot (`state/selfheal.json`).

```bash
./loop.sh once             # one maintenance cycle (cron / manual)
./loop.sh run [SECS]       # run forever, sleeping SECS between cycles (default 1800)
./loop.sh install [MIN]    # register a flock-guarded cron (default every 30 min)
./loop.sh uninstall        # remove the cron entries
```

## Verify (`verify.sh`)

Confirms apps actually **run**, best-effort and non-destructively: native tool
binaries answer `--version`, `kiwix-serve` serves a real ZIM, a tiny LLM infers via
`llama.cpp`, and the Val Ark web API responds. With `VALARK_FLEET` set in `.env`, it
also SSHes each remote node to confirm it mounts the shared mirror and can run GPU
inference on a model served over NFS.

```bash
./verify.sh [local|fleet|all]      # default: all
```

## Tool Scripts (`scripts/tools/`)

There are **50+** self-contained tool download scripts (e.g. `llama-cpp.sh`, `piper.sh`,
`ffmpeg.sh`) plus the shared `_common.sh`. Each sources `_common.sh` for shared helpers
(logging, retrying downloads, platform detection, GitHub release lookup) and defines a
`download_<tool>()` function. `download-tools.sh` discovers them automatically:

```bash
./download-tools.sh list           # List available tools
./download-tools.sh llama-cpp      # Download a specific tool
./download-tools.sh all            # Download everything (smallest first)
./download-tools.sh validate       # Run any per-tool URL validators
```

Outputs land in `tools/<platform>/<tool>/` where platform is one of
`linux-arm64` (Jetson Orin/Thor, GB10, Raspberry Pi), `linux-x86_64`, `macos-arm64`,
or `windows-x64`. GPU-accelerated llama/whisper/sd on aarch64 need a CUDA source
build (no upstream binary). See [`tools/README.md`](tools/README.md) and
[Platforms](../docs/PLATFORMS.md).

## server.js

A zero-dependency Node.js HTTP server (no `npm install`). It serves the static
`web-ui/` directory, exposes a JSON API plus an SSE stream for live download
status/inventory, and auto-launches `kiwix-serve` for any complete `.zim` in
`content/zim`. Default port is `3000`; override with the first argument:
`node scripts/server.js 8080`. The loop and verify scripts read the same port from
`VALARK_WEB_PORT` (`.env`).

## Community services (`scripts/services/`)

Offline LAN comms — `chat.sh` (ngIRCd + The Lounge), `mail.sh` (maddy + alps),
`forum.sh` (NodeBB + Redis), `paste.sh` (MicroBin), plus the `seaweedfs.sh` storage
backend. Each is a `start|stop|status` runner bound to a fixed `127.0.0.1` port,
same-origin reverse-proxied by `server.js` at `/app/<id>/`, enabled via
`VALARK_SERVICES` in `.env` and kept up by the loop. See
[`services/AGENTS.md`](services/AGENTS.md) and [`docs/COMMUNITY.md`](../docs/COMMUNITY.md).

---

[Back to Project Root](../README.md) · [scripts/AGENTS.md](AGENTS.md) · [Tool Scripts](tools/README.md) · [Architecture](../docs/ARCHITECTURE.md) · [Gotchas](../docs/knowledge/gotchas.md) · [Agent guide](../AGENTS.md)
