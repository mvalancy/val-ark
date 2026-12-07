<picture>
  <source media="(prefers-color-scheme: dark)" srcset="img/popup/tools-dark.svg">
  <img src="img/popup/tools-light.svg" width="100%" alt="Pop-up book scene: A toolbox for every job. Dev tools, AI runtimes, creative suites and media, mirrored for each platform.">
</picture>

# Val Ark - Tools Catalog (55 Tools)

[Back to Docs](README.md) | [Back to Project Root](../README.md)

These are the tool cards in the web UI (`TOOLS` in `web-ui/index.html`), grouped by its categories. Content mirrors (Lastbook, cad-agent references, git bundles) are listed under [Content mirrors](#content-mirrors).

```mermaid
%%{init: {'theme': 'dark', 'themeVariables': {'pie1': '#2563eb', 'pie2': '#7c3aed', 'pie3': '#e87d0d', 'pie4': '#16a34a', 'pie5': '#db2777', 'pie6': '#0891b2', 'pie7': '#6366f1'}}}%%
pie title Tool Categories (55 Total)
    "AI Inference (7)" : 7
    "AI Platforms (5)" : 5
    "Creative & Engineering (9)" : 9
    "Media (5)" : 5
    "Community & Comms (5)" : 5
    "Infrastructure (15)" : 15
    "Dev Tools (9)" : 9
```

---

## AI Inference (7)

Local inference engines for running AI models directly on hardware without cloud dependencies.

| # | Tool | Description | Platforms | Method | License |
|---|------|-------------|-----------|--------|---------|
| 1 | **llama.cpp** | LLM/VLM inference engine for GGUF quantized models with GPU offloading | arm64, x86_64, mac, windows | Prebuilt binary (mac/win), source build (Linux CUDA) | MIT |
| 2 | **whisper.cpp** | Fast speech-to-text using OpenAI Whisper models in C/C++ | arm64, x86_64, mac, windows | Prebuilt binary (win), source build (Linux CUDA / mac Metal) | MIT |
| 3 | **Piper TTS** | Fast neural text-to-speech with VITS/ONNX models, 51 languages | arm64, x86_64, mac, windows | Prebuilt binary | MIT |
| 4 | **stable-diffusion.cpp** | Image generation from text prompts (SD 1.x, SDXL, SD3.5, FLUX, Wan2.1) | arm64, x86_64, mac, windows | Prebuilt binary (mac/win), source build (Linux CUDA) | MIT |
| 5 | **ONNX Runtime** | Inference runtime for Kokoro TTS, Silero VAD, Moonshine ASR, and ONNX models | arm64, x86_64, mac, windows | Prebuilt binary | MIT |
| 6 | **Vosk** | Lightweight offline speech recognition (Kaldi-based), 30+ languages, streaming | arm64, x86_64, mac, windows | Prebuilt binary / pip | Apache-2.0 |
| 7 | **BitNet.cpp** | 1-bit (ternary) LLM inference, 2-6x CPU speedup over FP16 | arm64, x86_64, mac, windows | Source build (Python setup) | MIT |

---

## AI Platforms (5)

Higher-level AI services, workflow systems, and model management interfaces.

| # | Tool | Description | Platforms | Method | License |
|---|------|-------------|-----------|--------|---------|
| 8 | **Ollama** | Model manager and server for local LLMs with pull/run/serve workflow | arm64, x86_64, mac, windows | Prebuilt binary | MIT |
| 9 | **n8n** | Workflow automation platform with AI nodes, connects to Ollama/llama.cpp | arm64, x86_64 | npm / Docker | Sustainable Use |
| 10 | **Milvus** | Vector database for embeddings, similarity search, and RAG pipelines | x86_64 | pip (Milvus Lite) / Docker | Apache-2.0 |
| 11 | **ComfyUI** | Node-based image/video generation workflow editor using sd.cpp models | arm64, x86_64, mac, windows | pip / source (Python) | GPL-3.0 |
| 12 | **Open WebUI** | ChatGPT-style web interface for Ollama and local LLMs with RAG support | arm64, x86_64, mac, windows | pip / Docker | MIT |

---

## Creative & Engineering (9)

Design, modeling, content creation, and editing tools with scripting capabilities.

| # | Tool | Description | Platforms | Method | License |
|---|------|-------------|-----------|--------|---------|
| 13 | **Blender** | 3D modeling, animation, rendering with Python scripting API (bpy) | x86_64, mac, windows | Prebuilt binary | GPL-2.0+ |
| 14 | **FreeCAD** | Parametric 3D CAD modeler with headless mode (FreeCADCmd) and Python API | x86_64, mac, windows | Prebuilt binary | LGPL-2.1+ |
| 15 | **KiCad** | PCB/schematic EDA suite with kicad-cli for headless Gerber/BOM/DRC export | x86_64, mac, windows | Prebuilt binary (universal DMG / exe), package manager (Linux) | GPL-3.0+ |
| 16 | **cad-agent** | CAD verification toolkit (CadQuery, FEA, CFD, slicing): offline Python wheelhouse, git bundle, OpenFOAM image | arm64, x86_64, mac, windows | Wheelhouse (`pip --no-index`) + conda-forge set (arm64) + `docker load` image | MIT |
| 17 | **Bambu Studio** | 3D-printing slicer; its CLI gives cad-agent real filament grams and print time | x86_64, mac, windows | Prebuilt binary (AppImage/DMG/exe) | AGPL-3.0 |
| 18 | **Godot Engine** | 2D/3D game engine with GDScript, headless export, and CI integration | arm64, x86_64, mac, windows | Prebuilt binary | MIT |
| 19 | **GIMP** | Raster image editor with batch processing via Script-Fu and Python-Fu | arm64, x86_64, mac, windows | Prebuilt binary (AppImage/DMG/exe) | GPL-3.0 |
| 20 | **Inkscape** | Vector graphics editor (SVG) with CLI export to PDF/PNG/EPS | x86_64, mac, windows | Prebuilt binary (AppImage/DMG/exe) | GPL-2.0+ |
| 21 | **Kdenlive** | Non-linear video editor with multi-track timeline, effects, and titling | x86_64, mac, windows | Prebuilt binary (AppImage/DMG/exe) | GPL-3.0 |

---

## Media (5)

Media playback, recording, download, conversion and e-book tools.

| # | Tool | Description | Platforms | Method | License |
|---|------|-------------|-----------|--------|---------|
| 22 | **FFmpeg** | Audio/video processing, transcoding, streaming, and frame extraction | arm64, x86_64, mac, windows | Prebuilt binary | LGPL-2.1+ |
| 23 | **VLC** | Universal media player with CLI transcoding and HTTP streaming (cvlc) | arm64, x86_64, mac, windows | Prebuilt binary | GPL-2.0+ |
| 24 | **Audacity** | Multi-track audio editor with recording, effects, and noise reduction | arm64, x86_64, mac, windows | Prebuilt binary (AppImage x86_64 + aarch64, DMG, MSI) | GPL-3.0 |
| 25 | **yt-dlp** | Video/audio downloader supporting 1000+ sites with format selection | arm64, x86_64, mac, windows | Prebuilt binary | Unlicense |
| 26 | **Calibre** | E-book library manager, format converter, and content server | arm64, x86_64, mac, windows | Prebuilt binary | GPL-3.0 |

---

## Community & Comms (5)

Offline LAN messaging, mail, forums, file sharing and a git forge, run by `scripts/services/*.sh` and surfaced in the web UI's Community hub (see [COMMUNITY.md](COMMUNITY.md)).

| # | Tool | Description | Platforms | Method | License |
|---|------|-------------|-----------|--------|---------|
| 27 | **IRC Chat** | Offline, federation-free IRC (ngIRCd + The Lounge): channels + DMs with a persistent-history web client | arm64, x86_64, mac, windows | Source build (`scripts/services/chat.sh`) | GPL-2.0+ / MIT |
| 28 | **Mail** | Offline community email (maddy + alps): local mailboxes that never relay to the internet | arm64, x86_64, mac, windows | Prebuilt binary (Linux), source build (mac/windows) | GPL-3.0+ / MIT |
| 29 | **Message Boards** | Offline async forums, threads, announcements and Q&A (NodeBB on the mirrored Redis) | arm64, x86_64, mac, windows | Source build (Node) | GPL-3.0+ |
| 30 | **Files & Pastebin** | Self-hosted pastebin, file upload and URL shortener (MicroBin) for quick offline sharing | arm64, x86_64, mac, windows | Prebuilt binary | BSD-3-Clause |
| 31 | **Git Forge** | Self-hosted git forge (Gitea): repos, issues, pull requests, wikis and npm/PyPI/Cargo/Go/Debian/OCI package registries; optional LAN service at `/app/gitea/` | arm64, x86_64, mac, windows | Prebuilt binary (sha256-verified) | MIT |

---

## Infrastructure (15)

Networking, sync, databases, monitoring, self-hosting, and IoT messaging.

| # | Tool | Description | Platforms | Method | License |
|---|------|-------------|-----------|--------|---------|
| 32 | **SeaweedFS** | Distributed object/file store with S3-compatible API - fast blob layer for the fleet | arm64, x86_64, mac, windows | Prebuilt binary | Apache-2.0 |
| 33 | **Syncthing** | Peer-to-peer continuous file synchronization across devices | arm64, x86_64, mac, windows | Prebuilt binary | MPL-2.0 |
| 34 | **Docker** | Static engine + CLI for Linux, the CLI for macOS/Windows, compose + buildx plugins: `docker run` with no internet ([below](#docker-with-no-internet-348)) | arm64, x86_64, mac, windows | Prebuilt binary | Apache-2.0 |
| 35 | **Coolify** | Self-hosted PaaS for deploying apps, databases, and services with Git push | x86_64 | Docker / install script | Apache-2.0 |
| 36 | **Kiwix** | Offline content server for ZIM archives (Wikipedia, StackOverflow, etc.) | arm64, x86_64, mac, windows | Prebuilt binary | GPL-3.0 |
| 37 | **Tailscale** | Mesh VPN / overlay network with zero-config device connectivity | arm64, x86_64, mac, windows | Prebuilt binary | BSD-3-Clause |
| 38 | **Headscale** | Self-hosted Tailscale control server: the mirrored Tailscale apps form a mesh VPN with no internet; runs on the Ark as a service ([Community guide](COMMUNITY.md#mesh-vpn-control-server--headscale-port-8444--3478udp-no-web-page-350)) | arm64, x86_64, mac | Prebuilt binary | BSD-3-Clause |
| 39 | **Mosquitto** | Lightweight MQTT broker and clients for IoT device messaging | arm64 | Source build (compiled) | EPL-2.0 / EDL-1.0 |
| 40 | **MQTT Explorer** | Visual GUI MQTT client for browsing topics and debugging IoT data flows | arm64, x86_64, mac, windows | Prebuilt binary (AppImage/DMG/exe) | CC-BY-ND-4.0 |
| 41 | **Redis** | In-memory key-value store for caching, pub/sub, and session management | arm64 | Source build (compiled) | RSALv2 / SSPLv1 |
| 42 | **PostgreSQL** | Relational database with pgvector extension for AI embeddings | arm64 | Source build (compiled) | PostgreSQL License |
| 43 | **InfluxDB** | Time-series database (OSS 2.x) for metrics and IoT data, mirrored with the influx CLI | arm64, x86_64, mac, windows | Prebuilt binary | MIT / Apache-2.0 |
| 44 | **Grafana** | Observability dashboards for InfluxDB, Prometheus, and 150+ data sources | arm64, x86_64, mac, windows | Prebuilt binary | AGPL-3.0 |
| 45 | **Telegraf** | Metrics collection agent with 300+ plugins for system and app monitoring | arm64, x86_64, mac, windows | Prebuilt binary | MIT |
| 46 | **SQLite** | Embedded SQL database CLI for experiment tracking, logs, and local storage | arm64, x86_64, windows | Prebuilt binary | Public Domain |

### Docker with no internet (#348)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="img/story/stamps-dark.svg">
  <img src="img/story/stamps-light.svg" width="100%" alt="Storybook scene: The stamp sheet. A sheet of postage stamps on an album page, one big stamp per platform: Linux x86_64: engine + CLI, unpack to /usr/local/bin; Linux arm64: engine + CLI, Jetson and GB10 too; macOS: the CLI, DOCKER_HOST=ssh://&lt;linux box&gt;; Windows: the CLI, DOCKER_HOST=ssh://&lt;linux box&gt;. A strip of small stamps holds the compose and buildx plugins, for all four platforms. A postmark across the sheet reads SHA256 CHECKED: every file is checked against the sha256 upstream publishes. scripts/tools/docker.sh mirrors them; tools/&lt;platform&gt;/docker/INSTALL.txt has the steps, the systemd unit included.">
</picture>

`scripts/tools/docker.sh` mirrors Docker's static builds into `tools/<platform>/docker/`, each file
checked against the sha256 upstream publishes (download.docker.com's `.sha256` files, the compose
and buildx `checksums.txt`, or GitHub's per-file digest for the builds `checksums.txt` leaves out)
and kept beside it as `<file>.sha256`. About 400 MB for all four platforms:

- **Linux x86_64 and arm64** (Jetson and GB10 too): `docker-<v>.tgz`, the engine and the CLI
  (`dockerd`, `containerd`, `runc`, `docker`). `INSTALL.txt` has the steps: unpack into
  `/usr/local/bin`, the systemd unit, the plugin folder, the `docker` group.
- **macOS and Windows:** the `docker` CLI only. Neither runs Linux containers without a VM, so the
  CLI drives an engine on a Linux box over ssh: `DOCKER_HOST=ssh://<user>@<linux-box>`.
- **All four:** the `docker compose` and `docker buildx` CLI plugins.

Images with no internet: `docker load -i <image>.tar` (`scripts/lib/oci_pull.py` writes those).
`scripts/verify.sh` re-checks the sha256 of the Ark's own platform's files each cycle (files
unchanged since they last matched are not hashed again) and, on Linux, runs the mirrored
`docker --version`, `docker-compose version` and `docker-buildx version`. A file that fails a
check never replaces the working mirror, and a refresh never downgrades the engine or a plugin. Ubuntu's own packages are the alternative: the offline
`containers` .deb set (`data/apt-sets.tsv`).

---

## Dev Tools (9)

Editors, runtimes, CLI utilities, and AI coding assistants.

| # | Tool | Description | Platforms | Method | License |
|---|------|-------------|-----------|--------|---------|
| 47 | **Helix** | Modal text editor (Rust) with built-in LSP, tree-sitter, and multi-cursor | arm64, x86_64, mac, windows | Prebuilt binary | MPL-2.0 |
| 48 | **VSCodium** | Open-source VS Code (telemetry-free) with Open VSX extension registry | arm64, x86_64, mac, windows | Prebuilt binary | MIT |
| 49 | **Miniforge** | Conda-forge distribution for managing Python environments and packages offline | arm64, x86_64, mac, windows | Prebuilt installer | BSD-3-Clause |
| 50 | **Python Standalone** | Portable CPython build with no system dependencies, pip included | arm64, x86_64, mac, windows | Prebuilt binary | MPL-2.0 |
| 51 | **Dev CLI Bundle** | ripgrep, fd, bat, jq, fzf, lazygit bundled as portable CLI dev tools | arm64, x86_64, mac, windows | Prebuilt binary | MIT / Apache-2.0 |
| 52 | **Claude Code** | Anthropic's agentic coding CLI, works offline via Ollama or llama.cpp backend | arm64, x86_64, mac, windows | npm | Proprietary |
| 53 | **btop** | Interactive system/resource monitor with CPU, GPU, memory, and process views | arm64, x86_64, mac, windows | Prebuilt binary | Apache-2.0 |
| 54 | **tmux** | Terminal multiplexer with session persistence, splits, and remote attach | arm64, x86_64, mac | Prebuilt binary (static) | ISC |
| 55 | **Git** | The git client for fresh Windows/macOS machines: PortableGit + MinGit for Windows, the upstream source with offline build steps for everything else | windows (+ source for arm64, x86_64, mac) | Prebuilt binary / source | GPL-2.0 |

### Git on a machine with no internet (#352)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="img/story/bento-dark.svg">
  <img src="img/story/bento-light.svg" width="100%" alt="Storybook scene: The lunch box. A lacquered bento box seen from straight above on a wooden table, one compartment for each way to get git with no internet: Windows: PortableGit-&lt;v&gt;-64-bit.7z.exe, run it, pick a folder: git, Git Bash, GUI; Windows, scripts: MinGit-&lt;v&gt;-64-bit.zip, just git.exe: unzip, add cmd\ to PATH; Any compiler: git-&lt;v&gt;.tar.xz (kernel.org), a minimal make needs only zlib; Linux: the dev-toolchain .deb set, apt-get install git, offline; macOS: the source, with Apple&#x27;s, Command Line Tools (needs a sign-in). Every file is checked against the sha256 upstream publishes (GitHub release digests, kernel.org sha256sums.asc). scripts/tools/git.sh mirrors it; the INSTALL.txt in each tools/&lt;platform&gt;/git/ says which to use.">
</picture>

`scripts/tools/git.sh` mirrors one way in for every machine, each file checked against the sha256
upstream publishes; the `INSTALL.txt` in each `tools/<platform>/git/` says which to use:

- **Windows:** `PortableGit-<v>-64-bit.7z.exe` (git, Git Bash, Git GUI, git-lfs; run it and pick a
  folder, no installer or admin) or `MinGit-<v>-64-bit.zip` (just `git.exe`, for scripts and IDEs).
- **Linux:** `apt-get install git` from the offline `dev-toolchain` .deb set, or build the source.
- **Any machine with a C compiler:** `tools/sources/git-<v>-src/git-<v>.tar.xz` from kernel.org.
  The minimal build needs only make and zlib (tested with git 2.56.1 on Ubuntu):
  `make prefix=$HOME/.local NO_RUST=YesPlease NO_OPENSSL=YesPlease NO_CURL=YesPlease NO_EXPAT=YesPlease NO_GETTEXT=YesPlease NO_TCLTK=YesPlease install`.
  Drop `NO_CURL`/`NO_EXPAT` for http(s) remotes such as the Ark's Gitea (libcurl and expat headers).
- **macOS:** there is no git until Apple's Command Line Tools are installed, and those need the
  internet or an Apple developer sign-in, so the Ark cannot mirror them. A Mac that has them
  builds the source as above.

Each file keeps the upstream sha256 it was checked against beside it (`<file>.sha256`), and
`scripts/verify.sh` re-checks it every cycle, then looks inside what it can: MinGit's zip holds
`cmd/git.exe`, PortableGit is a Windows program, the source tarball unpacks. A file that fails a
check never replaces the mirror it would update.

---

## Platform Support Matrix

All aarch64 boards (Jetson Orin, Jetson Thor, GB10) and OpenWRT routers share the
**same `tools/linux-arm64` artifacts**. See [PLATFORMS.md](PLATFORMS.md) for per-board
CUDA profiles and setup.

| Platform | Architecture | Examples / Notes |
|----------|-------------|------------------|
| linux-arm64 | ARM64 | Jetson Orin / Thor, GB10 Grace-Blackwell (SBSA), Raspberry Pi |
| linux-x86_64 | x86_64 | Ubuntu, Debian, Arch, Fedora |
| macos-arm64 | Apple Silicon | M1 / M2 / M3 / M4 |
| windows-x64 | x86_64 | Windows 10 / 11 |
| openwrt | ARM64 | Router nodes — content / sync / infra subset only (no inference engines) |

**Mesh:** the data disk is NFS-exportable, so fleet nodes can mount one shared mirror
and run GPU inference on the served models over the network. The 24/7 verify loop
(`scripts/verify.sh`) checks this; see [ARCHITECTURE.md](ARCHITECTURE.md).

---

## Download Methods

| Method | Description |
|--------|-------------|
| Prebuilt binary | Static binary or portable archive, runs immediately |
| Source build | Compiled from source with platform-specific flags (CUDA, Metal) |
| pip | Python package installed via pip into a virtualenv |
| npm | Node.js package installed globally via npm |
| Docker | Container image pulled and run via Docker/Compose |
| Wheelhouse | Python wheels for one platform, installed offline with `pip install --no-index --find-links` (see `scripts/tools/cad-agent.sh`) |
| Container archive | One platform of a container image as a `docker load` tar, pulled without Docker by `scripts/lib/oci_pull.py` |
| Package manager | Installed via apt, brew, or flatpak |

---

## Developer stack

The developer + security stack (`data/dev-stack.tsv`, about 230 projects: compilers, Docker,
Caddy, Headscale, Prometheus, databases, backup and security tools) is **not** in the tables
above and has no `TOOLS` entry. Its cards under **Library ▸ Developer stack** are generated
from the list and from what the box holds, so adding a row is all it takes to get a card
([LIBRARIAN.md](LIBRARIAN.md#developer--security-stack-release_mirrorpy)).

| To add | Where | Schema |
|--------|-------|--------|
| A project | `data/dev-stack.tsv` | `rank\|kind\|ref\|match\|group\|note` (the note is the card's description) |
| Its offline guide (card detail + `INSTALL.txt` beside the files) | `data/dev-stack-guides/<key>.md` | plain text with light markdown, about 60 lines at most |
| Its run check (`verify.sh`, Health page) | `data/dev-stack-checks.tsv` | `ref\|file\|binary\|args\|expect` |

Guides exist today for Gitea, the Docker static engine, Compose, Buildx, the registry
(distribution), Caddy, Headscale, Git for Windows, CMake, Ninja, KeePassXC, rclone, restic,
age, croc, Prometheus, node_exporter, Alertmanager, DuckDB, Go, the Temurin JDK, Ventoy,
pandoc, typst, arduino-cli, esptool, Rufus and balenaEtcher.

### Documents: pandoc + typst

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="img/story/press-dark.svg">
  <img src="img/story/press-light.svg" width="100%" alt="Storybook scene: The print shop. The inside of a print shop, cut open like a doll&#x27;s house: one room with a panelled back wall, a window, a hanging lamp and a board floor. On a desk at the left lie your notes: plain text, written in any editor. A sheet goes into pandoc, a cabinet with turning gears, which converts Markdown, HTML, Word and dozens more formats, in or out. Finished pages hang on a drying line: DOCX, HTML and EPUB come straight from pandoc. For a PDF, pandoc passes the sheet along a rail as typst markup to typst, a screw press, which lays out the pages and writes the PDF. A sign in the shop says what works with no internet (each is a single program, and typst carries its own fonts) and what is not mirrored yet: typst @preview packages and templates, which you carry over by hand, or do without.">
</picture>

Two developer-stack projects turn plain notes into a finished document with no internet
(#361). Both are in the `dev-tools` group, for all four platforms:

- **pandoc** converts between formats: Markdown, HTML, Word, EPUB and dozens more.
- **typst** typesets: it lays out the pages and writes the PDF. Its manual is mirrored
  with it as `typst-documentation.pdf`.

Install each from its card (the guide on the card is also the `INSTALL.txt` beside the
files), then:

```
pandoc notes.md -o notes.docx                      # or .html, .epub
pandoc notes.md -o notes.pdf --pdf-engine=typst    # a PDF, set by typst
typst compile report.typ                           # a document written for typst
```

What works offline today, and what does not:

- **Works.** Both are single programs with nothing else to install. typst has the fonts
  for a plain document built in, and also uses the fonts on the computer.
- **Not mirrored yet.** typst `@preview` packages (the packages and templates on Typst Universe) are
  downloaded on first use, and the Ark does not hold them. A document with no `@preview`
  import always works. The typst guide says how to carry a package folder over by hand.
- **Not included.** LaTeX. pandoc's default PDF route (`pdflatex`) is not in this folder:
  name `--pdf-engine=typst`.

`verify.sh` runs `pandoc --version` and `typst --version` from the mirrored files, like
the other run checks.

### Flashing a board: esptool + arduino-cli

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="img/story/bench-dark.svg">
  <img src="img/story/bench-light.svg" width="100%" alt="Storybook scene: The bench, from above. A workbench seen from straight above. On the left lies a laptop; its screen shows the command esptool write-flash &lt;address&gt; firmware.bin (the address comes with the firmware; it is not always 0x0), a progress bar and &quot;Hash of data verified&quot;. A USB cable crosses the bench to a development board drawn large on a mat, and small squares, the firmware, travel down the cable. On the board: the USB socket, the chip esptool writes to (an ESP32 or ESP8266), two rows of pins that light in turn, the EN and BOOT buttons (if it will not connect: hold BOOT, tap EN, let go) and an LED that blinks: esptool restarts the board and the firmware runs. With a ready firmware .bin file this needs no compiler, no board core and no internet. A parts tray on the right is what the Ark holds: esptool (mirrored for all four platforms; writes a ready .bin to the chip); arduino-cli (mirrored for all four platforms; compiles a sketch, uploads it); board cores (not mirrored yet: arduino-cli needs one to compile. Copy the Arduino15 folder from a machine that has them).">
</picture>

Two developer-stack projects put firmware on a microcontroller with no internet (#364).
Both are in the `toolchains` group, for all four platforms:

- **esptool** writes a firmware file to an Espressif chip (the ESP32 family, ESP8266)
  over USB. It is one program and needs nothing else.
- **arduino-cli** compiles an Arduino sketch and uploads it to a board. To compile it
  needs a **core** for that board: the board files and the compiler.

Install each from its card (the guide on the card is also the `INSTALL.txt` beside the
files). With the firmware as a ready `.bin` file, plug the board in, then:

```
esptool flash-id                                   # finds the board, names the chip
esptool --port /dev/ttyUSB0 write-flash <address> firmware.bin
```

Use the address the firmware's own instructions give. `0x0` is right only for a merged
image; some single files start elsewhere (MicroPython on the original ESP32: `0x1000`).
A wrong address does not harm the chip: flash again with the right one. Firmware in
several files has an address for each.

What works offline today, and what does not:

- **Works.** Writing a ready `.bin` to an ESP32 or ESP8266 with esptool: no compiler, no
  core, no internet. arduino-cli itself also runs, on a machine that already has cores.
- **Not mirrored yet.** Arduino cores and their compilers (ESP32, AVR, RP2040). They are
  large, arduino-cli downloads them on first use, and the Ark does not hold them: that
  is [#382](https://github.com/mvalancy/val-ark/issues/382). Until then
  `arduino-cli core install ...` fails with no internet. The arduino-cli guide says how
  to carry the `Arduino15` data folder over from a machine that has the cores, and which
  two settings a mirror would use later.
- **Not included.** USB-serial drivers for Windows and macOS, and firmware files
  themselves.

`verify.sh` runs `arduino-cli version` and `esptool version` from the mirrored files,
like the other run checks.

### Make a rescue USB stick

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="img/story/kit-dark.svg">
  <img src="img/story/kit-light.svg" width="100%" alt="Storybook scene: The rescue kit. A first-aid pocket case, unzipped and opened flat: the lid on the left, the tray on the right. In the lid, the patient: a PC that will not start, drawn as a small monitor whose flat red line (&quot;No boot device&quot;) becomes a green heartbeat (&quot;Booted from the USB stick&quot;) once the stick is plugged in. Plug the stick in and boot from it (the boot menu key is often F12, F10 or Esc); the rescue system runs from the stick, so the PC&#x27;s own disk does not have to work. Under an elastic strap sit the USB writers: Ventoy: Linux, Windows. Many ISOs on one stick. Rufus: Windows only. One .exe. balenaEtcher: Windows, macOS, Linux x86_64. Pi Imager: All four platforms. dd: Part of Linux and macOS: not mirrored. The first four are mirrored in the developer stack. In the tray, the stick in its own pocket: a writer puts a rescue system on it; writing erases the stick, so check which drive it is first (lsblk on Linux); with Ventoy, copy several ISO files on and pick one when the PC starts. Below it, one vial per rescue image: SystemRescue (1.4 GB ISO): Repair a disk or a system: ddrescue, testdisk, gparted, smartctl. Clonezilla live (523 MB ISO): Copy a whole disk to an image file, and back. Or disk to disk. Memtest86+ (6 MB ISO, in a zip): Test the memory (RAM). It runs until you stop it. On the Ark they are in the installers/rescue/ folder, with the other OS installers.">
</picture>

A PC that will not start can often be saved from a USB stick: boot a small rescue system
from the stick and work on the PC from there (#356). The Ark holds the rescue systems and
the programs that write them to a stick, so this works with no internet.

**The rescue images** are in the Ark's `installers/rescue/` folder (the **OS installers**
page of the static browse pages; `/api/archive/installers/rescue/<file>` from the web
server). All three are for ordinary 64-bit PCs (x86_64):

| File | What it is for |
|------|----------------|
| `systemrescue-<version>-amd64.iso` (1.4 GB) | **SystemRescue**: a repair system. `ddrescue` copies a failing disk, `testdisk` finds lost partitions, `gparted` resizes and repairs them, `smartctl` reads a disk's health. |
| `clonezilla-live-<version>-amd64.iso` (523 MB) | **Clonezilla live**: saves a whole disk to an image file and restores it, or clones one disk to another. |
| `mt86plus_<version>_x86_64.iso.zip` (under 1 MB) | **Memtest86+**: tests the memory (RAM). Unzip it to get `memtest.iso`. |
| `mt86plus_<version>.binaries.zip` | The bare Memtest86+ programs, for a boot loader you set up yourself. Most people want the ISO. |

**The writers** are developer-stack projects: find them under **Library ▸ Developer stack**
(group `dev-tools`), each with its files and, for Ventoy, Rufus and balenaEtcher, a guide.

| Your computer | Use | Notes |
|---------------|-----|-------|
| Windows | **Rufus**, or **Ventoy** | Rufus is one `.exe`: one image per stick. Ventoy: many images on one stick. balenaEtcher and Raspberry Pi Imager work too. |
| Linux x86_64 | **Ventoy**, balenaEtcher, Raspberry Pi Imager, or `dd` | |
| Linux ARM64 | `dd`, or Raspberry Pi Imager (not yet tried offline) | Ventoy should work too: its Linux package carries ARM64 tools and `Ventoy2Disk.sh` picks them itself. That is untested, and its card lists the package under Linux x86_64 only. balenaEtcher has no ARM64 Linux build. |
| macOS (Apple Silicon) | **balenaEtcher**, Raspberry Pi Imager, or `dd` | There is no Ventoy installer and no Rufus for macOS. A Mac can write the stick; the stick then boots a PC, not the Mac. |

In Raspberry Pi Imager, choose **Use custom** as the operating system and pick the ISO file.

**Writing erases the whole stick, or whatever disk you name instead of it.** Unplug other
USB drives first, and check the size of the drive you pick.

**The easy way, on Windows or Linux: Ventoy.** Install Ventoy on the stick once (this
erases it), then copy ISO files onto it like onto any drive. At boot, a menu lists them.

```
lsblk -o NAME,SIZE,MODEL,TRAN,MOUNTPOINT    # run it before and after plugging in: the new line is the stick
tar xzf ventoy-*-linux.tar.gz
cd ventoy-*/
sudo sh Ventoy2Disk.sh -i /dev/sdX          # the whole disk, not a partition; it asks twice: read the name it shows
```

On Windows: unpack `ventoy-<version>-windows.zip`, run `Ventoy2Disk.exe`, choose the
stick, press **Install**. Then copy the SystemRescue and Clonezilla ISOs and `memtest.iso`
onto the drive named `Ventoy`. If one image will not start from the Ventoy menu, write
that image to a stick of its own, as below.

**One image, one stick: `dd`.** `dd` is part of Linux and macOS; the Ark does not need to
mirror it. It copies the image over the stick byte for byte, with no questions asked, so
the device name must be right.

If you name the wrong device, `dd` erases that disk instead, including the computer's own. It does not ask.

On Linux:

```
lsblk -o NAME,SIZE,MODEL,TRAN,MOUNTPOINT    # find the stick: its size, its model, TRAN says usb
sudo umount /dev/sdX1                       # for each partition lsblk shows as mounted
sudo dd if=systemrescue-13.03-amd64.iso of=/dev/sdX bs=4M status=progress conv=fsync
```

On macOS:

```
diskutil list external physical             # external drives only; run it before and after plugging in
diskutil unmountDisk /dev/diskN
sudo dd if=clonezilla-live-3.3.5-3-amd64.iso of=/dev/rdiskN bs=4m
```

macOS `dd` prints nothing while it works: press Ctrl+T to see how far it is. When it is
done macOS may say it cannot read the disk: choose **Eject** (or **Ignore**). Do not
choose **Initialize**: that would wipe the stick you just wrote. Use the file name you have;
`sdX` and `diskN` stand for your stick. For Memtest86+, run
`unzip mt86plus_9.00_x86_64.iso.zip` first and write `memtest.iso`.

**Boot from it.** Plug the stick into the PC that will not start and switch it on. The
boot menu key is often F12, F10 or Esc. If the PC refuses the stick, Secure Boot is the
usual reason: switch it off in the PC's setup (Ventoy can also enroll its key once; see
its guide). On a Windows PC with BitLocker, switching Secure Boot off can bring up the
recovery-key prompt at the next start of Windows: have the recovery key first. Then:

- **SystemRescue** starts at a command line. `startx` opens a desktop with GParted.
  `smartctl -a /dev/sdX` shows a disk's health; `testdisk` looks for lost partitions.
  `ddrescue` copies a failing disk to an image file on another drive, and can be stopped
  (Ctrl+C) and resumed. Mount the backup drive first: without it, `/mnt/backup` is the
  rescue system's memory, not a disk.

  ```
  lsblk -o NAME,SIZE,MODEL,TRAN,MOUNTPOINT      # which is the failing disk (sdX), which the backup drive (sdY)
  mkdir -p /mnt/backup
  mount /dev/sdY1 /mnt/backup
  ddrescue /dev/sdX /mnt/backup/disk.img /mnt/backup/disk.map
  ```
- **Clonezilla live** asks its questions in menus: save a disk to an image, or restore one.
- **Memtest86+** starts testing at once and runs until you stop it (Esc). Let it finish
  at least one pass. An error means the memory, or something close to it (its slot, the
  board), cannot be trusted.

What the Ark does and does not do here:

- **Kept current.** The four writers follow upstream's newest release (the loop's step
  5d, weekly). The rescue images are fixed releases in `data/installers.tsv` (category
  `rescue`), planned by the Librarian with the other installers; a newer release needs
  the row changed.
- **Checked by size.** Like every installer, a downloaded image is checked against the
  size in the catalog, not against a checksum. Each row names upstream's own checksum
  file, for whoever wants to compare by hand.
- **Not run.** Nothing here has a run check: the writers are window apps (Rufus is Windows
  only) and an ISO cannot be started on the Ark.
- **PCs only.** The images are x86_64. They do not boot a Raspberry Pi, a Jetson or an
  Apple Silicon Mac.

## Content mirrors

Tool scripts that mirror a content release rather than an app, so they have no Software card.
They are also the exception to "tool output goes to `${TOOLS_DIR}`": Lastbook writes to
`content/lastbook/` (served; its card is in **Library ▸ Content**, fed by the `/api/status/content`
walk) and cad-agent-references writes to `private/` (never served, no card).

| Script | What it keeps | Where | In `download-tools.sh all`? |
|--------|---------------|-------|------------------------------|
| `scripts/tools/lastbook.sh` | [Lastbook](https://lastbook.org) (MIT), a free offline survival library: one content pack (Small 7.7 GB / Medium 67.5 GB / All 388 GB), state maps (~85 GB), address indexes (~5 GB), its GGUF model (16.9 GB), and every installer of the current app version (mac, Windows, both Ubuntu debs). Current release only, sha256-verified, resumable. | `content/lastbook/{packs,maps,addresses,models,app/<ver>}` + the three upstream manifests | **Yes, sized by the librarian's planner (#203):** each pack, state map (+ address index), the model and the installers are librarian candidates, so the planner's phases decide what fits next to the ZIMs, models and installers (one pack at most, since they nest; the survival profile takes the Small pack + installers as essentials; see [LIBRARIAN.md](LIBRARIAN.md#lastbook-planned-like-any-other-content)). `lastbook.sh` fetches the planned rows with `--pack auto --pack-limit <planned>` (that pack or a smaller one) and a budget of the planned bytes still to fetch; downloads stop at the reserve and the STOP flag. A Lastbook dir on another filesystem, or `VALARK_LASTBOOK_ADDRESSES=all` / a code list, also uses the share mode below. An operator-chosen selection (`VALARK_LASTBOOK_PACK` other than `auto`, `VALARK_LASTBOOK_BUDGET`, or the deprecated `VALARK_LASTBOOK_BUDGET_PCT`) is sized by the old share instead: Lastbook may hold `VALARK_LASTBOOK_BUDGET_PCT` (default 50) percent of (headroom above the reserve on its disk, capped by `VALARK_MAX_GB` when the dir is inside the data trees, + what it already holds). Once a larger pack is verified, the smaller packs nested in it are pruned, ranked by verified on-disk bytes, never by manifest sizes alone (not with `every`). `auto` steps up, never down: it never downloads a pack smaller than the one held (a same-id re-release of at least half its size excepted), so the held pack can be **frozen** (kept, not updated, exit 3) while the maps, addresses, model and installers keep refreshing. To force the current pack anyway: `VALARK_LASTBOOK_PACK=all`. **Every pack is opt-in** (`VALARK_LASTBOOK_PACK=every`, `MAPS=all`, `MODEL=yes`, ~570 GB) for servers and NAS mirrors. Preview: `scripts/tools/lastbook.sh plan`. |
| `scripts/tools/cad-agent-references.sh` | A private archive of every source cad-agent cites (git bundles, pages, PDFs) | `private/cad-agent-references/` (never served) | No: opt-in, run by hand (~37 GB, a day-long first pass) |
| `scripts/lib/git_bundle_mirror.py` | Full-history single-file git bundles of `data/source-repos.tsv` (+ `--top N` most-starred), each with a `.source.json` (sha256, bytes, head) and an `INDEX.txt` | `--dest DIR` (any disk or share; relative paths are fine) | No: opt-in, run by hand or from cron (`mirror --dest DIR`) |

`scripts/lib/lastbook_mirror.py` exit codes: `0` complete, `1` failure (manifest unreadable or
failed validation, a download or sha256 check failed), `3` incomplete (the budget or the disk left
part of the selection out, or `--pack auto` found no pack that fits), `64` usage. Only https URLs on
`downloads.lastbook.org`, `lastbook.org` and `huggingface.co` are fetched; any other URL in a
manifest fails the run. A 206 whose `Content-Range` does not start at the `.part` size restarts
from 0; a 404 / 410 fails that file at once instead of retrying. Prune removes only files the tool
recorded (plus stray `*.part`s whose section/[version/]name path a current or previously kept
manifest gives), never a held pack unless this run verified a pack at least as large on disk (a pack re-released
under a new name replaces its old file once the new one verifies with at least half its bytes; a
pack that would displace a held one is HEAD-confirmed first, and a failed HEAD keeps the held pack), and refuses
when the release looks truncated, including maps, addresses or models each losing more than half of
their held files while the release lists fewer than are held. Decision record:
[decisions.md](knowledge/decisions.md#202611--lastbook-auto-sized-by-default-every-pack-opt-in-181).

**Source bundles: I/O cost.** `git_bundle_mirror.py` I/O:
- **Every refresh reads each due bundle in full.** Each `--refresh-days` (30 by default), every
  repo that is due gets its archived bundle read and sha256-hashed against `.source.json` before
  the "unchanged" skip is trusted. A torn or bit-rotted bundle is rebuilt instead of kept.
- **An unchanged repo is never rewritten.** Over a network share, one refresh still reads about the
  whole mirror (hundreds of GB for the full catalog).
- **A changed repo is also read once** to seed the incremental fetch, then rewritten.
- **`verify` is a full read:** `git bundle verify` plus a sha256 of every byte of every bundle.
  Schedule it like a scrub, not like a health ping.

`verify` exit codes:
- `0`: every bundle is good.
- `2`: any bundle is bad, or there are none.
- `3`: the only problem is bundles with no valid `.source.json`. That means missing, empty,
  `[]`, garbage, or lacking an integer `bytes` and a 64-hex `sha256`. They are listed as
  `UNVERIFIED … no provenance`, because git's own verify passes a truncated bundle and so cannot
  vouch for them. One bad bundle or sidecar never stops the walk over the rest.

`verify --adopt` writes a `.source.json` for those from their current bytes, but only after
`git bundle verify`, a full bare clone, and `git fsck --full` in a scratch dir under `--stage`.
Clone alone accepts a malformed commit. That needs about one repo's worth of free space there.
A bundle that fails any step is reported `BAD` and is not adopted. Leftover `.adopt-*` scratch
dirs older than a day (from a killed run) are removed when `verify` starts. Likewise,
`<owner>/<repo>.bundle.part` files older than a day, left by a copy that was killed mid-way, are
removed when `mirror` starts. A fresh `.part` may belong to a copy in flight and is kept. The
sweep never leaves the `--dest` tree. A `.part` whose owner directory is a symlink, or resolves
outside `--dest`, is skipped, and a `.part` that is itself a symlink is not a regular file
(checked with `lstat`), so it is skipped too.

**Adopting trusts the bundle's current header.** Ref names and the commits they point to carry no
checksum, so a renamed or repointed ref (to an object that exists) cannot be detected. Only adopt
bundles whose origin you trust. A refresh from upstream replaces the adopted provenance anyway.

Bundle bytes are fsync'd before the `.part` rename and the sidecar after it, each followed by a
directory fsync. After a power cut you may get a new bundle with the old sidecar: that reads as a
mismatch and gets rebuilt. You never get a torn pair that passes.

---

## No upstream build for a platform? Offline install + source

Some apps publish no build for a platform: Linux arm64 for **Inkscape, Blender, Kdenlive,
KiCad, VLC and Bambu Studio**, Linux x86_64 for KiCad and VLC (distro packages only), macOS
for btop and tmux. Their tool scripts (`build_from_source_hint` in
`scripts/tools/_common.sh`) write an `INSTALL.txt` that names every offline way in:

1. **The `desktop-apps` .deb set** (`data/apt-sets.tsv`, ~1.2 GB per arch): Ubuntu's
   package with every dependency, as a flat repo for `apt-get install` with no internet.
2. **The `desktop-src` set** (~2.7 GB per arch): Ubuntu's source package (`source/<pkg>/`)
   plus every build dependency, so `apt-get build-dep ./<pkg>_*.dsc` + `dpkg-buildpackage`
   work offline (the flat repo has no deb-src index, so build-dep by package NAME fails).
   These are the Ubuntu suite's versions, which can be older than upstream's.
3. **The upstream source tarball**, mirrored by the script to
   `tools/sources/<tool>-<version>-src/` (`mirror_source_tarball`; older versions are pruned),
   with the upstream build commands. A maintainer-made release tarball usually bundles its
   submodules / vendored code; a forge's auto-generated tag archive (KiCad's GitLab archive,
   Bambu Studio and btop on GitHub) does not, and the hint says which one it is. A newer
   upstream release may need newer libraries than the `desktop-src` build deps. Libraries a
   source build needs beyond the OS are mirrored too (libevent for tmux on macOS).
4. **The full-history git bundle** of the upstream repo (`data/source-repos.tsv`).

Bambu Studio's own build script downloads third-party sources while it builds, so its
hint says so and points at the x86_64 AppImage or OrcaSlicer (which ships arm64 builds).

## Build From Source

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="img/story/recipe-dark.svg">
  <img src="img/story/recipe-light.svg" width="100%" alt="Storybook scene: The recipe card. A recipe card pinned to a kitchen wall, with a pantry shelf and a stove. The card is titled GPU llama.cpp, whisper.cpp, sd.cpp, for any arm64 box with no internet. Three jars on the shelf hold the ingredients, all on the Ark: the source (tools/linux-arm64/), CMake and Ninja (dev-stack/toolchains). The steps: 1. Gather: CMake + Ninja from Library &gt; Developer stack (or the dev-toolchain APT set); 2. Mix: cmake -S . -B build -G Ninja -DGGML_CUDA=ON -DCMAKE_CUDA_ARCHITECTURES=&lt;arch&gt; (&lt;arch&gt;: 87 Jetson Orin, 110 Jetson Thor, 121 GB10); 3. Bake: cmake --build build -j$(nproc). The full recipe is the INSTALL.txt beside each arm64 source folder; stable-diffusion.cpp spells its switch -DSD_CUDA=ON. Dough travels from the shelf into the oven, whose window glows; out on the rack, build/bin/, cool the programs: llama-cli, whisper-cli, sd-cli.">
</picture>

There is **no upstream prebuilt aarch64 CUDA binary** for llama.cpp, whisper.cpp, or
stable-diffusion.cpp, so GPU acceleration on Jetson / GB10 requires a source build.
`scripts/download-tools.sh` clones the source repos; you then compile with the right
acceleration flag for your platform. A box with no CMake gets it, and Ninja, from
**Library ▸ Developer stack** (`dev-stack/toolchains/Kitware/CMake/` and
`dev-stack/toolchains/ninja-build/ninja/` on the disk; each has an `INSTALL.txt`). The
`INSTALL.txt` beside each arm64 source clone (`tools/linux-arm64/{llama-cpp,whisper-cpp,sd-cpp}/`)
walks through it: unpack those two, configure with Ninja, build. stable-diffusion.cpp spells the
CUDA switch `-DSD_CUDA=ON`:

| Platform | Flag | Notes |
|----------|------|-------|
| Jetson Orin | `-DGGML_CUDA=ON -DCMAKE_CUDA_ARCHITECTURES=87` | SM 8.7 |
| Jetson Thor | `-DGGML_CUDA=ON -DCMAKE_CUDA_ARCHITECTURES=110` | Blackwell (SM 11.0) |
| GB10 (DGX Spark) | `-DGGML_CUDA=ON -DCMAKE_CUDA_ARCHITECTURES=121` | Blackwell (SM 12.1) |
| Linux x86_64 | `-DGGML_CUDA=ON` | CUDA auto-detect; CPU build also auto-tunes AVX2/AVX-512/FMA |
| macOS | `-DGGML_METAL=ON` | Metal (llama.cpp / sd.cpp prebuilt already include it) |

See [PLATFORMS.md](PLATFORMS.md) for full per-board build commands.

---

## Related Docs

- [LIBRARIAN.md](LIBRARIAN.md) — the librarian engine that auto-fills the mirror disk
- [PLATFORMS.md](PLATFORMS.md) — per-platform setup and CUDA/Metal builds
- [ARCHITECTURE.md](ARCHITECTURE.md) — system architecture, the 24/7 self-healing loop, and the NFS mesh
- [MODEL_INVENTORY.md](MODEL_INVENTORY.md) — AI model catalog and tiers
