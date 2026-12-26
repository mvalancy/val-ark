<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../img/popup/gotchas-dark.svg">
  <img src="../img/popup/gotchas-light.svg" width="100%" alt="Pop-up book scene: Hard-won fixes. Symptom, cause, fix: the traps that cost real time, so nobody falls in twice.">
</picture>

# Val Ark — Operational Gotchas & Hard‑Won Fixes

Non‑obvious things that cost real time. Format: **symptom → cause → fix.** Add to this when
you hit (and solve) something the diff alone wouldn't explain. See [README](README.md).

## Contents

> When you append a new `## ` section below, add a matching row to the right group here.

**Shell, platform & storage**
- [Shell / ops](#shell--ops)
- [Cross‑architecture (arm64 boxes: Jetson / Grace‑Blackwell / Rockchip)](#crossarchitecture-arm64-boxes-jetson--graceblackwell--rockchip-class)
- [Storage / data root](#storage--data-root)
- [Agent-session lessons: server, deploy and path traps](#agent-session-lessons-server-deploy-and-path-traps)

**Downloads, mirroring & catalog**
- [Downloads / mirroring](#downloads--mirroring)
- [Catalog: an HTTP‑200 but ENTRY‑LESS feed is NOT "complete" (#95)](#catalog-an-http200-but-entryless-feed-is-not-complete-95)

**First-run, commissioning & access (Phases 1–2)**
- [First-run / bootstrap hand-off (#90)](#first-run--bootstrap-hand-off-90)
- [Commissioning (Phase 1)](#commissioning-phase-1)
- [Auth / recovery (Phase 2)](#auth--recovery-phase-2)
- [Access control / sessions (Phase 2)](#access-control--sessions-phase-2)
- [Recovery card / forgot-password (Phase 2)](#recovery-card--forgot-password-phase-2)
- [Safe Mode (Phase 2)](#safe-mode-phase-2)

**Health & moderation (Phases 6–7)**
- [Health / self-heal (Phase 6)](#health--self-heal-phase-6)
- [Content moderation (Phase 7)](#content-moderation-phase-7)

**Community services**
- [Community services / accounts](#community-services--accounts)

**Web UI & server API**
- [Web UI / a11y (#107)](#web-ui--a11y-107)
- [Library hero on phone screens](#library-hero-on-phone-screens)

- [Notification response after opening the inbox](#notification-arrival-while-open)
- [Web UI: `esc()` is a TEXT escape — an attribute needs `escAttr()` (#121)](#web-ui-esc-is-a-text-escape--an-html-attribute-needs-escattr-121)
- [Server path safety (#101)](#server-path-safety-101)
- [Setup / start.sh serve port (#105)](#setup--startsh-serve-port-105)
- [Packages manifest (`/api/packages`, #89)](#packages-manifest-apipackages-89)
- [Ask assistant (`POST /api/ask`, #67)](#ask-assistant-post-apiask-67)
- [Origins and ports: the library's own address (#327)](#origins-and-ports-the-librarys-own-address-327)

**Tests, CI & releases**
- [Agent files that never loaded](#agent-files-that-never-loaded)
- [Test / VM harness](#test--vm-harness)
- [Git / releases](#git--releases)
- [Update CodeQL steps together](#codeql-pair-544)
- [Benign, don't "fix"](#benign-dont-fix)
- [Running Playwright from a git worktree (#69)](#running-playwright-from-a-git-worktree-69)
- [Structural test asserts must skip the comment line (#96)](#structural-test-asserts-must-skip-the-comment-line-96)
- [A skip guard must not switch itself off in CI (#255, #286)](#a-skip-guard-must-not-switch-itself-off-in-ci-255-286)
- [Browser runner failure evidence](#browser-runner-failure-evidence)
- [VM provisioning must finish](#vm-provisioning-must-finish)

## Shell / ops

- <a id="pipefail-grep-q"></a>**`cmd | grep -q x` fails under `set -o pipefail` when it matches early.**
  `grep -q` exits at the first match; the writer (`tar -t` over a 5,000-entry archive) then dies
  of SIGPIPE, and with `pipefail` the pipeline's status is that failure: a good archive reads as
  damaged (#444: `verify.sh` runs with pipefail). **Fix:** write the listing to a file and grep
  the file, or read to the end (`grep -c x >/dev/null`). Test it with a listing longer than the
  64 KiB pipe buffer and the match near the front, or the bug never shows.
- **`pkill -f "<pat>"` / `pgrep -f "<pat>"` kills your own command.** The shell running the
  command has `<pat>` in its own argv, so the pattern matches itself (and over tailscale‑ssh,
  the `tailscaled --cmd` argv too) → the session dies (exit 144). **Fix:** kill by port
  (`fuser -k 3000/tcp`) or an explicit non‑self PID; never `-f` a pattern that appears in the
  kill command itself.
- **Backgrounded processes die when the Bash tool command exits** (local sandbox kills the
  process group). **Fix:** for a persistent server use the tool's `run_in_background`, or on a
  remote host `setsid nohup … </dev/null & disown`.
- **Re-reading `.env` in a long-running script needs two extra steps.** `valark-env.sh` is
  include-guarded (`_VALARK_ENV_LOADED`), so sourcing it again does nothing. It also loads `.env`
  with `set -a`, so a line you DELETE from `.env` stays alive in the exported environment. A
  daemon that must notice edits (the link-DHCP watcher, #148) first unsets its own knob family
  (`for v in "${!VALARK_LINK_DHCP@}"; do unset "$v"; done`), then `unset _VALARK_ENV_LOADED`, and
  only then sources it again. Tested in `tests/test-link-dhcp.sh` §19.
- **`"${*##* }"` is not "the last argument".** `${*##pat}` strips `pat` from EACH positional
  parameter and then joins them, so on `ip -4 addr show dev eth0` it returns the whole line. Use
  `"${!#}"` for the last argument. (This bit a test stub in #148.)
- **`date +%s%3N` isn't portable** (busybox in a VM emits garbage) → nonsense durations. **Fix:**
  clamp absurd values in consumers (the report does).
- <a id="tsv-exact-id"></a>**Never remove a TSV row with `grep -v -F "id<TAB>"`.** It is a substring
  match, so removing `zim:a` also removes `xzim:a` (any id that *ends* in the target). And when the row
  is the file's only line, `grep -v` prints nothing and exits 1, so `grep … > f.tmp && mv f.tmp f` never
  runs and the row stays put. In `scripts/librarian.sh` this left duplicate manifest rows on re-record
  and dropped unrelated items from the manifest on evict. Match the first column exactly, as a
  STRING, with the id passed through the environment:
  `ID="$id" awk -F'\t' '$1"" != ENVIRON["ID"]""' f > f.tmp && mv f.tmp f`. Not `awk -v id=…`:
  `-v` expands backslash escapes (`C:\temp` becomes `C:<TAB>emp`, so the row is never matched),
  and fields and `-v` values are strnums, so without the `""` id `1` also matches row `1.0`. That is
  `manifest_drop` in `librarian.sh`, which `manifest_add`, `cmd_evict` and `prune_superseded` all
  call; `pin_remove` and `cmd_pins` compare the same way. Tested in
  `tests/test-librarian-download.sh` §10-11. (#192)

## Cross‑architecture (arm64 boxes: Jetson-, Grace‑Blackwell-, Rockchip-class)

- **Source-compiled tools cross-place a WRONG-arch binary — fix at the mirror, not just at
  runtime.** `redis.sh`/`sqlite.sh` build from source with `make`/`gcc`, which target the
  **build host's** arch. Mirrored on an x86_64 host, they dropped an **x86 binary into
  `tools/linux-arm64/`** (`+x` set, so it looks fine) → "Exec format error" on every arm64 box,
  which the Health page flags as "tool present but won't run". **Root-cause fix:** compile ONLY
  for the platform matching `uname -m`; for the other arch keep source + a build-on-target hint
  and **scrub any binary from both `bin/` and the source dir** (`verify.sh` finds by name
  *anywhere* under the tool dir). Runtime fallback (`forum.sh find_redis_server`, verify's
  `"$bin" --version` gate) is still the belt; `tests/test-tool-arch.sh` guards the class (ELF
  arch of each runnable binary must match its platform dir). To get a working native binary on an
  arm64 box, re-run the tool script **on that box** (or `apt install`).
- **NodeBB (forum) is mirrored x86_64‑only; its native `sharp` module crashes on arm64.**
  **Fix:** `forum.sh ensure_native_deps` reinstalls native deps for the host `--os/--cpu`.
  Same class applies to any Node app with native modules.
- **Runtime discovery must prefer the MIRRORED runtime.** Offline boxes have no system
  `node`/`nvm`; check `tools/<platform>/node/bin/node` first (`chat.sh _chat_node` missed this,
  so The Lounge never built). Mirror the robust pattern from `loop.sh _va_node`.
- **Community‑service webs need heavy builds:** NodeBB (npm), The Lounge (npm/webpack),
  ngIRCd (autotools). alps webmail needs a **Go toolchain** (not present on the RK3588) — maddy
  IMAP/SMTP works without it. paste (MicroBin) is a static binary; auth‑gated by design.

## Downloads / mirroring

- <a id="gh-release-redirect"></a>**GitHub release downloads redirect; checksum lists can leave builds
  out.** `https://github.com/<o>/<r>/releases/download/<tag>/checksums.txt` answers 302 to its
  storage host, so a fetch without `curl -L` gets nothing and every checksum lookup fails (#448);
  test stubs should redirect too, or they hide it. Some projects' `checksums.txt` omit platforms
  (docker/buildx lists no macOS or Windows builds): fall back to the per-asset `digest`
  (`sha256:...`) the GitHub API publishes, sending `GITHUB_TOKEN` only to `api.github.com`.
- <a id="pin-fallback-label"></a>**A pin fallback can put an older binary under a newer `.version`.**
  When the latest-release lookup fails, a script falls back to its pin; `version_gate` keeps the
  newer mirror, but a following `download_file` of the pin's URL replaces the file, and
  `version_stamp` refuses to downgrade the label. **Fixed centrally (#443):** `version_gate`
  records each dir where it kept a newer mirror, and `download_file` refuses to write into one
  (counted as already present). Still assemble multi-file mirrors in a staging dir that replaces
  the old one only when every file checks out (headscale/git/docker).
- **`github_asset_url` patterns are BASIC grep regexes** (`grep -i "$pattern"`): `(a|b)` matches
  the literal text "(a|b)". Write alternation as `\(a\|b\)`. Audacity 4.x renamed its assets
  (`-x86_64` / `-aarch64` / `.msi`), and the old `x64…AppImage` / `64bit.*exe` patterns silently
  found nothing.
- **A flat offline repo has no deb-src index**, so `apt-get build-dep <pkg>` by NAME fails there
  ("You must put some 'deb-src' URIs"). Install build deps from the source package's file:
  `apt-get build-dep ./<pkg>_*.dsc` (the `desktop-src` set ships the .dsc under `source/<pkg>/`).
  And in `apt_offline.fetch`, names like `source/<pkg>/<file>` contain a `/`: build the `.part`
  path from the target's basename (`target.with_name(target.name + ".part")`), never from the
  row name (`with_name` rejects a name with a separator).
- **Tailscale's stable channel keeps only the newest build**: a pinned
  `tailscale_<ver>_<arch>.tgz` 404s after the next release. Read the version from
  `https://pkgs.tailscale.com/stable/?mode=json` (`TarballsVersion`) each run.

- **A whole-repo (`hf-repo`) pull is a DIRECTORY, so "any file present" is not "done" and
  `rm -f` does not evict it** (#259). A cut-off `hf download` leaves `config.json` and
  `.cache/huggingface/download/*.incomplete` behind; the old present check (any file in `dest`)
  treated that as complete forever (never resumed, never in the manifest). Now `librarian.sh`
  writes `<dest>/.valark-complete` after `hf download` exits 0 and both present checks
  (`librarian.sh`, `planner.py`) require it; if the stamp cannot be written the pull is not
  recorded. Repos pulled before the stamp existed are in the manifest (it is only written after a
  successful pull), so `ensure_state` stamps those once (`stamp_legacy_repos`, marker
  `state/.hf-repo-stamps-v1`) — without it an OFFLINE box saw them all as missing, re-planned
  them and `request` evicted other content to make room. The marker is written only once every
  listed dir was reachable, so an unmounted disk is retried. **Behaviour change:** a repo dir filled
  OUTSIDE the Librarian (copied by hand, synced from another box, `download-models.sh`) no longer
  counts as present until the Librarian pulls it itself (online: a quick re-check; offline: it is
  re-planned). To adopt such a dir, write the stamp yourself: `date > <dest>/.valark-complete`.
  Curated `repo` dests must never equal or nest in another row's dest or a `download-models.sh`
  directory (eviction `rm -rf`s the whole dest): `vlm/moondream2` was shared and is now
  `vlm/moondream2-gguf`; `tests/test-hf-scout.sh` checks this. Eviction goes
  through `evict_path`, which `rm -rf`s a directory only when it resolves strictly inside
  `MODELS_DIR` / `CONTENT_DIR` / `INSTALLERS_DIR`.
- **Scouted model rows must not open new categories** (#259). The planner's diversity phase takes
  the smallest item of every uncovered category first, and eviction shields a category's sole
  item; a scouted repo with its own raw pipeline tag (`text-classification`, …) would get both.
  `hf_scout.py` maps tags onto the curated category words (or `scouted`), and the planner skips
  `model:scout-*` ids in phase 1 and in the sole-representative shield.
- **A new candidate bucket picks its class** (#347). The planner plans class by class (apps,
  library, models, bulk) from the bucket (`planner.py item_class`). A bucket it does not know lands
  in `bulk`, after every model: give new app-like rows bucket `installers` and new reading rows
  bucket `content`, or extend `item_class`.
- **`release_mirror.py fetch` keeps the 50 GB reserve, even by hand** (#347). On a disk with less
  than `max(2%, 50 GB)` free every file is deferred (exit 3, `deferred` rows). Set
  `VALARK_RESERVE_MIN_GB` / `VALARK_RESERVE_PCT` for that run (the tests set both to 0), or fetch
  to a bigger disk.

- **`apt-get --print-uris` is a trap for offline .deb sets** (`scripts/lib/apt_offline.py`): (1) it
  prints only an **MD5** digest, so take SHA256 from the signed `*_Packages` lists; (2) its local
  file name carries the **epoch** URL-encoded (`zlib1g_1%3a1.3…deb`) while the pool/`Packages`
  `Filename` has none, so name files after the URL basename or the flat-repo index and the SHA
  lookup silently miss ~5% of packages. Resolve against an **empty dpkg status** in a throwaway
  APT root so every dependency (even libc6) is included and the set is truly self-contained.
- <a id="argparse-exit-2"></a>**argparse exits 2 on a usage error**, which silently collides with any
  CLI that documents its own `2` (`apt_offline.py`: "a download failed"), so a typo'd set id looked
  like a flaky mirror. Override `ArgumentParser.error()` to exit **64** (`EX_USAGE`), and when one run
  can hit several failure classes, report the **most severe** one through a single `worst()` instead
  of `return 2 if failed else status` (which hid a set whose resolve failed). (#178)
- **hf‑repo model downloads (e.g. `rhasspy/piper-voices`) fail with exit 127 if the `hf` CLI
  is missing** — silent for a while, then "command not found." **Fix:** `pip install -U
  huggingface_hub` (provides `hf`); `setup.sh` marks it optional but it's required for repo pulls.
- **`/api/archive` HEAD returned 405**, so the UI's download HEAD‑preflight thought every app
  download was broken. Cause: `handleAPI` only allowed GET/POST. **Fix:** let HEAD flow through
  the GET path; `serveArchive` answers HEAD with headers only. Tool downloads = the real mirrored
  artifact via `/api/archive/tools/<platform>/<downloadTarget>` (dir name = **downloadTarget**,
  not always the id — e.g. `piper-tts` → dir `piper`).
- **Content shown "Not Mirrored" though present:** exact dated‑filename matching (`…_2025‑08.zim`)
  vs. the actual `…_2026‑02.zim`. **Fix:** match a date‑independent pattern (`CONTENT_LIBRARY[].match`).
- **NEVER mix resumers on one `.part` — `curl -C -` on an aria2 partial silently corrupts** (#54).
  An aria2 (`-x8`) `.part` is *segmented* — 8 non‑contiguous ranges, and with the default
  `--file-allocation=prealloc` it is **full‑length from the start** — not a linear prefix. `curl -C -`
  resumes from the file's byte‑length, so it "completes" a hole‑filled file instantly (curl ≥7.76
  even treats the server's 416 as success); the ≥90 % size gate passes, a size‑only `verify` never
  catches it → a corrupt flagship ZIM is served forever. **Rule:** the `.aria2` control file marks an
  aria2‑owned partial; while it exists only aria2 may touch the `.part` (skip the curl fallback; if
  aria2c was uninstalled, delete the pair and let curl start fresh). **Corollary:** a *transient*
  failure must keep `.part`+`.aria2` (or a ~100 GB download restarts from 0 every cycle), while a
  *size‑short‑after‑"complete"* file is a catalog/serve mismatch — resuming it wedges retries or
  splices two file versions, so clear it. Kept partials are age‑GC'd in `verify`
  (`VALARK_PARTIAL_MAX_AGE_DAYS`, default 14) so dead URLs can't strand gigabytes.
- **A *partial* Kiwix OPDS fetch must never overwrite a *more‑complete* cache** (#57). The live
  catalog is fetched per‑language (`kiwix_catalog.py eng spa fra …`) and cached to
  `state/catalog/zim.tsv`. The old code set `ok=True` if *any* language fetched, so one language
  timing out / 429‑ing (or returning a truncated feed) still exited 0, and `catalog_refresh_zim`
  atomically replaced the full multi‑language cache with the truncated subset — dropping whole
  languages from the browse feed and breaking `request`/refill for them until the next full refresh.
  A separate trigger: the web browse shelled `librarian.sh catalog` with `VALARK_ZIM_LANGS=eng`,
  which made the *shared* cache re‑fetch English‑only. **Rule (fail‑closed):** `kiwix_catalog.py`
  exit code is a **completeness** signal — 0 **only** if *every* requested language fetched;
  `catalog_refresh_zim` swaps the cache **only** on a complete fetch (still atomic temp+rename),
  keeps the existing cache on any partial/failure, and accepts a partial **only** to bootstrap a
  box that has *no* cache yet. **And never let a browse narrow the shared cache:** the language set
  is owned by the librarian's `VALARK_ZIM_LANGS`; the web UI filters *output* languages in
  `scripts/lib/catalog-parse.js` (`parseCatalogTSV`, content ids end in `_<lang>`), so a browse can
  never degrade the on‑disk catalog. Do **not** pass `VALARK_ZIM_LANGS` from `server.js`.
- **Removing the browse's `VALARK_ZIM_LANGS=eng` un‑masked a hidden cost: `cmd_catalog` refreshes
  the OPDS cache for *every* kind — gate it to CONTENT** (#57 follow‑up). `librarian.sh catalog`
  unconditionally ran `catalog_refresh_zim` before emitting *any* bucket. The old English‑only
  override made that a single fast fetch; once `server.js` stopped forcing it (correct — see above),
  even a `catalog model` browse paid the full ~9‑language live fetch (up to 90 s/lang). On a
  cache‑less host (fresh CI checkout) that blew past the `/api/catalog/models` 15 s poll → the
  browse returned 0 items and the Playwright models test failed — while it *passed* locally, where a
  fresh `zim.tsv` sits inside the 1‑day TTL so the refresh is skipped. Model/installer candidates
  come from local TSVs, not the OPDS feed, so **refresh only when the CONTENT bucket is requested**
  (`content` | `all`). Lesson: a "browse" endpoint must never synchronously pay a live multi‑fetch a
  warm cache normally hides — reproduce cache‑miss timing the way CI (empty state) hits it.

- **"Mirroring… ✓ complete" with the badge still *Not Mirrored* — the piper‑tts "fake download"
  (and a job layer that could not tell success from failure).** Reproduced on the aarch64 NAS and
  locally. *Cause 1:* `piper` (also `onnxruntime`, `vosk`, `syncthing`, `btop`, `ollama`, …) ships a
  tarball with ONE wrapper dir; `download_and_extract` unpacks it as‑is (`tools/<plat>/piper/piper/…`)
  and the status scan only looked at the top level → contentType `empty` → "Not Mirrored" forever;
  re‑clicking Mirror printed "Already extracted — skipping" and "complete" in ~1 s, so the button
  looked like it faked a download. **Fix:** `scripts/lib/tool-scan.js` `scanToolDir` descends through
  wrapper dirs (depth ≤ 3, ≤ 400 stats — never the 45k‑file walk the shallow scan avoids; hidden dirs
  such as `.dist/` are never entered). *Cause 2 (the class):* a job was `exit 0 ⇒ "complete"` — but the
  tool scripts end with `log_success "… download complete"` whatever happened, so a GitHub rate limit,
  a 404, a missing aarch64 asset or a dead network all exited 0; progress was a `Progress: N%` regex
  (stuck at 0 for a single tool); failures carried no reason, vanished from the UI after 8 s and
  "Retry" restarted `<type> all`; a cancelled job was overwritten to "failed"; a busy lock exited 0.
  **Contract now** (`scripts/lib/jobs.js`, read its header): exactly one honest terminal state —
  `complete` only if exit 0 **and** the post‑job verify passed (per‑platform state + `.dist` archive
  integrity; "nothing mirrored" ⇒ `failed` with the script's own reason; a platform with no upstream
  asset ⇒ `complete` + a named warning), `failed` (with `error` + log tail), `cancelled`, `deferred`
  (exit **75** = busy/not‑done, never success), `queued`. The bar is **real bytes**: scripts announce
  `@@valark-dl\t<total>\t<part>\t<sparse>\t<label>` (only when `VALARK_JOB_MARKERS=1`) and the server
  stats that file; no size ⇒ indeterminate bar, never an invented percent. A watchdog
  (`VALARK_JOB_STALL_SEC`, default 900) kills a job as `Stalled` only when there is NO output, NO
  growth of the announced file AND no I/O or CPU in the job's process group (`/proc`: a quiet
  `wget`‑inside‑`$(…)`, `hf download` or multi‑GB extract is alive; a hung `sleep`/dead socket is not). Jobs persist to
  `state/jobs.json`; a restart marks in‑flight ones failed ("interrupted") and stops their leftover
  process group (by the recorded pid, after checking its cmdline still names the job script). The UI re‑syncs from
  `GET /api/status/downloads` on load, on every SSE `init` (which carries the snapshot), on focus /
  back‑online and every 3 s while a job is active, and keeps a failure on screen until Dismiss.
  **Rules for tool scripts:** `log_error` for anything that means a file is missing (it feeds the exit
  status via the opt‑in `VALARK_STRICT_EXIT=1` that `run_tool` sets: errors + nothing mirrored ⇒ exit 1,
  partial ⇒ exit 0 + `PARTIAL:`); never `log_success "complete"` unconditionally on a path that can
  fail; `download_file` fails fast on HTTP 404/410/401/403/429 (no 5×back‑off) and names the status,
  zero‑byte replies are rejected; `github_asset_url` reports API errors (rate limit ⇒ "set
  `GITHUB_TOKEN`") and "release has no asset for this arch" instead of returning nothing silently;
  `clone_repo` runs with `GIT_TERMINAL_PROMPT=0` and surfaces git's reason. Regression:
  `tests/test-mirror-honesty.sh` (shim `curl`/`git`, stub tool scripts, real server) and
  `tests/screenshots/specs/mirror-jobs-ui.spec.ts`; the suite fails on the pre‑fix tree
  (`VALARK_TEST_SCRIPTS_SRC=<old checkout> VALARK_TEST_PARTS=B`). Test knobs: `VALARK_DL_RETRIES`,
  `VALARK_DL_RETRY_DELAY`, `VALARK_DL_SPEED_TIME`, `VALARK_JOB_STALL_SEC`, `VALARK_JOB_POLL_MS`,
  `VALARK_TEST_PATH_PREPEND` (puts a shim dir first on the job's PATH). The librarian's aria2 now runs
  with `--file-allocation=none` so allocated blocks == bytes received (the default prealloc made the
  `.part` full‑length from byte 0, i.e. a fake 100 %).

- **A top‑level `INSTALL.txt` turns a whole mirror into "Install guide only" (#149).**
  `tool-scan.js` treats `tools/<plat>/<tool>/INSTALL.txt` as the `write_install_hint` marker and
  stops there, never looking into subdirectories. So a tool that ships real files *and* a how‑to
  (cad-agent: a 1.4 GB `wheelhouse/` + `install.sh`) must name its doc something else
  (`OFFLINE-INSTALL.txt`), and write it only once the platform is complete. A doc written for a
  failed platform makes the failure look like a finished mirror.
  Regression: `tests/test-cad-agent.sh` §4b.
- **Registry pulls (`scripts/lib/oci_pull.py`): never trust a digest as a path, and expect expiry.**
  Digests from a registry are validated as `sha256:<64 hex>` before they name a file (a crafted
  `sha256:../../x` otherwise reads and deletes outside the blob dir). A `.part` that already
  holds every declared byte is verified, not Range‑requested, because a Range request for it gets
  HTTP 416 on every rerun. A 401 mid‑pull means re‑authenticate (Docker Hub tokens last ~300 s).
  `Authorization` is dropped on a redirect to another host (the blob CDN), and a blob is never
  stored past its declared size.

- **Reference archive copies are kept, not served (cad-agent#323).** `scripts/tools/cad-agent-references.sh`
  stores sources whose licence is unclear or proprietary, so its store is `$VALARK_HOME/private/`, which
  `server.js` never serves. Do not move it under `sources/` or `content/` (both are served, and
  `/api/archive/` tars whole trees), and do not export `private/` on a share without filtering on the
  manifest's `redistribute`. Two other traps: GitHub's `refs/pull/*` would bloat a `clone --mirror`, so
  the mirror fetches only `refs/heads/*` and `refs/tags/*`; and a bundle re-made from unchanged refs is
  not byte-identical, so a re-check compares `git ls-remote` with `git bundle list-heads` first and
  makes no new blob when they match. It is opt-in (`download-tools.sh` skips it in `all`/`list`, the web
  UI cannot start it): a ~37 GB first pass inside the loop's 2 h tool refresh would starve every tool
  after it. If a run is killed mid-fetch, the next run clears `tmp/` and resumes per item (an
  interrupted repo fetch restarts that repo).
  Regression: `tests/test-cad-agent-references.sh`.
- **A `git clone` of a big repo over a flaky link never finishes.** It is ONE non-resumable transfer
  (Linux, TensorFlow and Transformers died at curl 92 / early EOF over Wi-Fi), and git's default
  `http.lowSpeedTime` aborts while GitHub silently packs a large `--deepen` chunk (curl 28 after
  hours). `scripts/lib/git_bundle_mirror.py` fetches `--depth=1`, deepens in chunks with
  `http.lowSpeedTime=1800` and HTTP/1.1, and **keeps the shallow staging dir on failure** so the
  next run resumes. Fetch only `refs/heads/*` + `refs/tags/*`: GitHub's `refs/pull/*` can double
  a bundle.
- <a id="git-bundle-incremental-refresh"></a>**A bundle refresh must not refetch history it already
  holds (#179).** Deleting staging and re-cloning every `--refresh-days` re-downloads Linux-sized
  histories monthly. `git_bundle_mirror.py` seeds a fresh bare staging repo by `git fetch`ing the
  archived `<dest>/<owner>/<repo>.bundle` (heads + tags), then runs one `git fetch --prune origin`,
  so upstream negotiates with our `have`s and sends only new objects; deleted upstream branches are
  pruned and orphaned objects drop out of `bundle create --all`. The rebuilt bundle is
  `git bundle verify`d before the `.part` rename replaces the old one. If the old bundle is
  missing, unreadable or yields a shallow/empty repo, staging is wiped and the full chunked fetch
  runs. The single incremental fetch gets only `INCR_TRIES` (2) attempts. A huge delta (an upstream
  history rewrite) over a flaky link would otherwise fail the same transfer every run, so it then
  falls back in the same run to the chunked shallow/deepen path, which leaves a resumable shallow
  partial. Before any of this, if `git ls-remote --heads --tags` equals the bundle's
  `git bundle list-heads` (peeled `^{}` lines and `HEAD` ignored) and the default branch has not
  moved, nothing is rebuilt or re-copied and the repo is recorded as `unchanged: true`, so a
  multi-GB file on the share is not rewritten monthly for nothing. **That skip also requires the
  archived bundle's size and sha256 to match its `.source.json`.** `list-heads` reads only the
  header, and git 2.43's `bundle verify` passes a *truncated* bundle, so without the hash a torn
  or bit-rotted bundle would stay "unchanged" forever. The `verify` subcommand checks the same
  provenance. **`git bundle verify` needs a repository:** run from a non-repo cwd it fails every
  bundle ("need a repository to verify a bundle"). That broke `verify` and silently discarded
  built bundles in the copy-only resume, so every call goes through `bundle_verify(bundle, repo)`,
  which passes `-C` (an empty scratch repo is enough for full bundles). State records
  `incremental: true|false`. **Resolve `--dest`/`--stage` to absolute paths first:** every git call
  runs with `-C <staging repo>`, so a relative bundle path resolved inside staging
  (`…/acme__widget.git/rel/stage/…bundle.lock: No such file`). **No `.source.json` means
  UNVERIFIED** (exit 3) and never a pass. `verify --adopt` writes one only after `bundle verify`,
  a full bare clone and `fsck --full`. Verify alone adopted a truncated bundle in testing, and clone
  alone accepts a commit with no author email (index-pack skips fsck's object checks). **Read the
  sidecar through ONE strict helper** (`read_provenance`). It accepts only an object with an int
  `bytes` and a 64-hex `sha256`. An earlier "exists" check plus a parse that treated an unparseable
  file as "no mismatch" let a truncated bundle with an empty `.source.json` verify clean. A `[]`
  sidecar crashed `verify` and made every refresh fail. Write bundle and sidecar with fsync, then
  rename, then directory fsync (bundle first) so a power cut cannot produce that pair.
  Regression: `tests/test-git-bundle-mirror.sh` cases 3, 8, 12-22:
  - 3, 8: run from a non-repo cwd
  - 12: the trace shows `have` lines and no `deepen`
  - 14: unchanged, a moved default branch, a truncated / bit-flipped bundle, a moved tag
  - 15: the incremental fetch is retried once, then falls back to the chunked fetch
  - 16: a rebuilt bundle that fails verify leaves the archived one byte-identical
  - 17: relative `--dest`/`--stage` from a non-repo cwd
  - 18: UNVERIFIED and `--adopt`, including refusing a truncated bundle
  - 19: empty / `[]` / garbage / bad-sha sidecars, a refresh over `[]`
  - 20: `--adopt` refuses a bundle that clones but fails fsck
  - 21: the stale `.adopt-*` sweep
  - 22: fsync order
  - 23: a per-bundle error inside `verify` is that bundle's BAD line and the walk goes on
  - 24: stale `.bundle.part` sweep at mirror start. It never follows a symlinked owner dir out of
    `--dest`, and never deletes a symlinked `.part` (`lstat`).
  - 25: `fsync_file` works through a read-only fd

## Storage / data root

- **`VAL_ARK_DATA` autodetect can pick the wrong mount** (once landed on a backup target that
  got pruned overnight). **Fix:** set `VAL_ARK_DATA` explicitly in `.env` on multi‑mount hosts.
- <a id="share-the-data-root"></a>**Sharing the data root also shares `val-ark/state/` (#274).** The
  static pages want `<DATA_ROOT>` shared (models are a sibling of `val-ark/`), but `state/` holds the
  passcode hash, the recovery code (which resets the admin passcode from the LAN) and the claim
  code, plus the community services' data; `private/` and `seaweedfs/` sit there too. The secret files are `0600`, so an
  SMB guest can't read them, but a file server running **as the Ark's own user** (`python3 -m
  http.server`, a same-uid NFS client) serves them with directory listings. **Rule:** `librarian.sh
  site` and `valark_ensure_layout` (setup + every loop cycle) set `state/`, `private/` and
  `seaweedfs/` to `700` via `valark_lock_private` (not the uploads drop,
  which an operator may share on purpose; fleet nodes leaving notes in `state/coordination/` need
  the Ark's uid); shares must run as another account
  ([SERVING.md](../SERVING.md#what-to-share-and-what-not-to)); never share a dev checkout (it holds
  `.env`).
- **Default footprint cap can be tiny** — a box with 7 TB free had `VALARK_MAX_GB=500`, so almost
  nothing mirrored. Check the cap when "nothing downloads."
- <a id="apparent-vs-allocated-size"></a>**Allocated-block sizes read ~0 on ZFS, compressed or
  delayed-allocation filesystems (#176).** Right after a write, `st_blocks` (and so `du` without
  `-b`, and `git count-objects -v`'s `size`/`size-pack`) can report almost nothing until the
  filesystem commits, and compression shrinks it for good. `references_mirror.py` sized a fresh
  fetch with `count-objects -v`, so on a ZFS root `--max-repo-mb` and the budget stop let an
  oversized repo through (6 cases of `tests/test-cad-agent-references.sh` failed there while ext4
  CI passed). **Rule:** any cap, budget or footprint check uses apparent size: `os.stat().st_size`
  summed over the tree, `du -sb`, or `stat -c %s`. Use `du -sh` only for human-readable display.
  The test pins this on any filesystem with a `git` shim that reports `count-objects` as zeros.
- <a id="smb-reserved-chars"></a>**SMB/CIFS shares reject `: * ? " < > | \` in file and directory
  names.** NAS targets are commonly SMB; a name like `run-12:39:51` fails to write, and some clients
  (GVFS) report it as `ENOTDIR` "Not a directory" on the *child* when a *parent* directory name holds
  a `:`, which sends debugging the wrong way. **Rule:** a mirror that writes upstream-chosen names onto
  a share maps those characters (e.g. to `-`) before writing, and does it *before* deriving any id or
  hash from the destination path, so re-discovery maps to the same place and stays idempotent.
  `git_bundle_mirror.py` (`SAFE_NAME` whitelist) and `references_mirror.py` (`ID_RE` ids,
  sha256-named blobs) never write upstream-chosen characters, and `lastbook_mirror.py` rejects
  names outside its `SAFE_NAME` whitelist. Check any new mirror against this rule.
- <a id="data-disk-mount-guard"></a>**A late/failed data-disk mount at `@reboot` would rebuild the
  tree on the ROOT fs** — the writability probe (`valark_ensure_writable`) *passes* on an empty,
  user-writable mountpoint, so `loop.sh`'s unconditional `mkdir` seeded `state/`+`content/` on the
  boot volume, the librarian filled it toward the reserve, and once the real disk mounted it
  shadowed that tree (stale pins/manifest) while a second cron tick opened a **different**
  `loop.lock` inode → concurrent cycles. **Fix (#58):** a data-disk **identity guard** — at
  commissioning `valark_data_stamp` writes a random id into an on-disk sentinel
  (`$VALARK_HOME/.valark-data`) **and** a root-fs marker (`$PROJECT_ROOT/.valark-data-id`,
  git-ignored); `valark_data_mounted` proceeds only when both exist and match, so an unmounted disk
  (sentinel gone) or an autodetect fallback to the repo is **skipped**. `loop.sh`'s `data_disk_guard`
  does a bounded retry-wait then skips with `exit 0` (the next cron tick converges) and drops a
  root-fs breadcrumb (`.valark-mount-wait`) instead of `log()`-ing — `log()` mkdirs `LOG_DIR`, which
  is on the missing disk. **Only for separate-disk boxes:** single-disk / dev mode
  (`DATA_ROOT == PROJECT_ROOT`) is never marked, so `/data`-on-root layouts are never locked out.
  **Deliberately switching a commissioned box back to single-disk mode?** Remove
  `$PROJECT_ROOT/.valark-data-id`, or the guard will keep skipping (it still thinks a disk is
  missing). Never use a "findmnt resolves to non-root fs" heuristic — it wrongly locks out valid
  single-disk-server layouts where the data root lives on the root fs.

- <a id="storage-measure-converge-510"></a>**One `du` per tree never finishes on a big slow library (#510).**
  The storage breakdown sized each tree with a single `du -sb` capped at 120 s; tens of TB of models on a
  spinning-disk array took just over that, so every pass killed du, threw the result away and served
  `incomplete: ['AI Models']` ("at least … measured") forever. Now `computeStorage()` in `server.js` gives
  each unit `VALARK_STORAGE_DU_TIMEOUT_S` (default 900 s, background only), **splits** a unit whose du
  times out into its loose files (stat sizes) plus one unit per child folder (down to 3 levels, remembered
  so later passes converge), and persists every complete figure in `state/storage-measure.json` (tmp +
  rename). A tree a pass cannot re-measure keeps its last complete figure with `measuredAt`/`ageS` and
  `stale: true`, and the UI says "measured 3 hrs ago"; only a tree never measured is `incomplete`. Split
  pieces are separate `du` runs, so a hard link shared between two pieces counts twice.
  `tests/test-storage-measure.sh` drives it with a `du` PATH shim that sleeps past a 1 s budget.

## First-run / bootstrap hand-off (#90)

- <a id="bootstrap-handoff-90"></a>**`./start.sh` (no args) opens the interactive TUI menu — it does NOT start the
  web server.** The web UI/API server is `./start.sh serve [port]` (the `serve` dispatch case). Any
  "next steps" text that tells a fresh owner to run bare `./start.sh` to "start the web UI" is wrong
  — they land in a text menu, not a running box. `bootstrap.sh`'s post-setup hand-off prints
  `cd <dir> && ./start.sh serve` for this reason. Keep this in mind anywhere you write start guidance.
- <a id="bootstrap-env-optional-90"></a>**Editing `.env` (`VAL_ARK_DATA`) is OPTIONAL, not a required
  first step.** `scripts/lib/valark-env.sh` autodetects the largest writable mount (`/mnt/*`, `/data`,
  `/srv/val-ark`, …) and only falls back to the repo. So the hand-off must only tell the owner to set
  `VAL_ARK_DATA` when the resolved `DATA_ROOT` lands on the **OS/boot volume** (would fill the system
  disk) — the exact condition `setup.sh` warns on (`DATA_ROOT == PROJECT_ROOT` **or** the same `df`
  source as `/`). `bootstrap_on_os_vol()` encodes that verdict; `bootstrap_handoff()` omits the `.env`
  step otherwise. Telling every owner to hand-edit `.env` first is misleading noise for the common case.
- <a id="bootstrap-lib-test-seam-90"></a>**Unit-test `bootstrap.sh` offline via its library seam.**
  `VALARK_BOOTSTRAP_LIB=1 . bootstrap.sh` sources it and returns at a sentinel **before** the installer
  runs (no host resolution, no clone, no setup, no server) — so the pure hand-off helpers
  (`bootstrap_port_from_env`, `bootstrap_on_os_vol`, `bootstrap_handoff`, `bootstrap_print_handoff`) can
  be asserted hermetically. A full-flow idempotency test runs the whole installer against a stubbed
  checkout (fake `curl`/`git` on `PATH`, stub `setup.sh`) with a canary `curl` proving zero network
  calls. See `tests/test-bootstrap.sh`. The sentinel is unset in production, so `curl … | bash` is
  unaffected, and `__VALARK_HOST__` (templated by `server.js` at serve time) stays a placeholder.

## Test / VM harness

- <a id="stub-content-length"></a>**A Python HTTPS stub must send `Content-Length`.** curl on a
  newer OpenSSL (3.5, as on CI runners) fails a TLS read that ends with the connection closing
  and no `close_notify`: "SSL_read: unexpected eof while reading", exit 56. A
  `BaseHTTPRequestHandler` that writes a body without `Content-Length` does exactly that, so a
  health check passes locally (OpenSSL 3.0) and never in CI (#449). A check that pipes curl
  into `grep` hides it (the pipeline's status is grep's). **Fix:** `send_header('Content-Length',
  ...)` in every stub, as the real servers do.
- <a id="parallel-test-ports"></a>**A test server on a fixed port breaks parallel runs.** Several
  worktrees or workers often run `tests/run-all.sh` on one box at once. With a literal port
  (`test-server-limits.sh` had 3700; `test-health.sh` and `test-moderation-api.sh` even shared
  3927/3928), the second run either fails "server did not start" or quietly talks to the *first*
  run's server and fails on its state (404 on a temp dir that server never had). A leftover
  `server.js` then holds the port for every run after it. (Bash 5.x *does* run the EXIT trap on
  TERM and INT, so a ^C'd or TERM'd run cleans up if its trap is right.) The real ways a server
  gets left behind are:
  - the EXIT trap never kills it: `test-commission.sh`'s trap only removed the temp dir;
  - the trap kills an empty or stale PID because `$!` was read inside `$(...)` or a subshell;
  - the test is SIGKILLed (`timeout -s KILL`, an OOM kill), so no trap can run;
  - the server outlives a plain TERM.

  **Fix:** source `tests/lib/ports.sh` and:
  - pick every port with `free_port` (kernel-chosen), including a separate `free_port` for
    `VALARK_HTTPS_PORT`. `port + 9000` overflows 65535 on an ephemeral port, and `PORT+1` can
    land on another run's port;
  - stop every server you started with `stop_pids` (TERM, then KILL after about 3s), both in
    the EXIT trap and mid-test;
  - `trap_signals` is optional belt and braces (exit 130/143 through the EXIT trap).

  The lint behind `tests/test-port-hygiene.sh` lives in `tests/lib/port_hygiene.py`. It
  reads bash line by line, joining `\` continuations, and when unsure it reports rather than
  passes. It fails on:
  - a literal port;
  - any port arithmetic (`$((PORT+1))`, `$(($PORT + 1))`, `$((1+PORT))`, or `$((SP + 1))` on
    any variable assigned from `free_port`);
  - a server launch whose PID variable it can't find;
  - a **last** EXIT trap that doesn't `stop_pids` the variable holding that server's PID. Bash
    keeps only the last trap; a trap that names a function, quoted or not, counts that
    function's body plus the helpers it calls, one level deep;
  - a mid-test `stop_pids $X` (quoted or not) that doesn't clear `X=""` on the same line,
    since the trap would later signal a PID that may have been reused.

  Each rule has a fixture in §1d, which also holds the cases that must stay clean: `PIDS+=($!)`,
  a `$(start)` capture of `echo $!`, and helper indirection. §3 includes a negative control
  showing it does catch a trap that never kills the server. If you find a stray `server.js`,
  only kill the ones your own run started; another worker may be mid-test.
  (#195, #199, #208, #224)
- **`run-all.sh`'s green/red gate must not depend on node.** The runner's exit code came
  solely from `report/generate.mjs`; with no node on the host (fresh appliance, minimal
  container) it exited 0 even when suites failed. Every suite writes `results/*.json` with an
  unspaced `"failed":N` (results.sh), so the no-node path greps `"failed":[1-9]` across them
  and exits non-zero — zero-dep, and it covers bash validators, services e2e and the VM matrix
  uniformly (their sub-runner exit codes are deliberately not the signal; the JSONs are).
  Sandbox-tested by `test-runner-exit.sh` (copied runner + node-free PATH shim).
- **multipass is snap‑confined:** its `home` interface reads only **non‑hidden files under
  `$HOME`**. Staging a transfer from `/tmp` → "sftp cannot access"; from `~/.cache` (hidden) →
  "permission denied." **Fix:** stage under a non‑hidden repo path (e.g. `tests/results/`).
- **Unattended `setup.sh` needs headless mode** (`VALARK_YES` / non‑tty) or it prompts forever
  and the box ends up with no Node. For a truly offline bootstrap, `setup.sh` fetches Node from
  the source Ark (`VALARK_HOST`) before nodejs.org.
- **CI gate vs public-mirror rate limits (`test-urls.sh`):** shared GitHub-runner egress IPs
  get throttled (429/403) by public mirrors, so a *sustained* retryable status (000/429/403/
  408/425/5xx) is a **WARN under CI** (`CI=true`/`GITHUB_ACTIONS`) and a FAIL only locally;
  404/410 stays a hard FAIL everywhere (real dead-link detection). Don't re-add a ranged-GET
  fallback after a definitive HEAD 429/403 — the second request only amplifies the throttle.
  The logic is unit-tested offline by `test-urls-logic.sh` (sources the guarded functions,
  stubs `curl`/`sleep` as shell functions — zero network).
- **File times have one-second steps: a test that changes a file twice must cross a second.**
  The dev-stack PASS cache keys on size, mtime and ctime in whole seconds. `test-devstack-ui.sh`
  moved a file's ctime with `touch`, ran verify twice (about half a second each), then moved it
  again with `chmod`. On a fast runner both changes landed in the same second, the key did not
  change, and three counting checks failed, on CI only and not every time. The test now repeats
  the `chmod` until the file's ctime second has moved. Waiting on `date` alone is not enough:
  the kernel stamps ctime from a coarser clock than `date` reads. The first guess, a short time
  limit on the stub, was wrong: raising it changed nothing. Read the counts before picking a cause.

## Community services / accounts

- **`set -u` + optional arg = "unbound variable":** service scripts run under `set -u`, so
  `local user="$1" pass="$2"` **crashes** when `adduser` is called without a password. **Fix:**
  default optional positionals — `local user="${1:-}" pass="${2:-}"`. Bit both `chat.sh` and
  `mail.sh` `cmd_adduser`.
- **Account model differs per service — don't force one signup UX.** chat is **open** by default
  (public/no-login — pick a nickname and join); maddy (mail) has no safe self‑signup → the **host
  provisions** logins (`mail.sh adduser <name>`); NodeBB (forum) has its **own Register page**
  (self‑service); MicroBin (paste) is **one shared gated instance**. The server encodes this as
  `COMMUNITY_ACCOUNTS[id].signup` = `open｜host｜self｜shared`, surfaced in `/api/status/services`
  and the UI panel. **chat's model is dynamic** (`open` unless `VALARK_CHAT_PUBLIC=0`, then `host`)
  — keep it in sync with the mode, or a private operator's `adduser` breaks. `open`/`self`/`shared`
  short‑circuit `addServiceUser` **before** username/password validation, so validation tests must
  target a **host** service (mail), not chat.
- **The Lounge (chat) defaults to PUBLIC / no-login.** A trusted-LAN community box shouldn't make a
  visitor hit a login wall with no way to make an account (the old private-mode default did exactly
  that — the box was unusable without shell access). Val Ark's reverse proxy + Use Mode already gate
  *who* reaches `/app/chat/`, so The Lounge needn't re-auth. `VALARK_CHAT_PUBLIC=0` restores per-user
  logins + persistent history.
- **A "write-once if exists" config can never change on a deployed box.** `chat.sh` used to write
  The Lounge `config.js` only when absent, so flipping the access mode never took effect on a box
  that already had one. Config writers that carry a *setting* must **regenerate every start** (back
  up to `.bak`), like `_write_ngircd_conf` already did.
- **ngIRCd `MaxNickLength` defaults to 9 (classic IRC).** Ordinary names — even The Lounge's own
  default nick — get rejected "nickname too long". Set it in `[Limits]` (30 is safe, within the
  compiled limit). Also pre-create a few `[Channel]` blocks + a multi-line MOTD teaching `/list`
  and `/join`, so a first-timer isn't stuck in one empty room.
- **The Lounge start must capture the REAL pid (nohup, not setsid).** `setsid` forks, so `$!` was
  the dead parent → a wrong pidfile → the loop's per-cycle `start` spawned duplicate instances that
  fought over `:9000`. Use `nohup ... & echo $!` for the true pid, plus a **port-based liveness
  fallback** (`_lounge_up`) so a stale pidfile can never trigger a duplicate start.
- **A sub-app is the Val Ark origin, so its user content must be sandboxed (#317).** `/app/<id>/`
  shares the UI's origin and localhost is the Admin: an HTML file a user uploads (MicroBin
  `/file/{id}?preview=true` serves it inline) could POST to `/api/*` with a valid Origin. The
  proxy sandboxes the upload routes listed in `SUBAPP_USER_CONTENT` (plus any response with
  `Content-Disposition`). **Adding a sub-app, or one gains an upload/raw route? Add its route
  there** (match the decoded path, case-insensitive) and a case in
  `tests/test-subapp-isolation.sh`. Don't strip a sub-app's whole CSP either: only
  `frame-ancestors` blocks the frame, and the rest can be the app's own upload sandbox.
  And a sub-app's **web** port binds `127.0.0.1`, never `VALARK_BIND`: that knob is for
  protocol ports (mail, IRC), and owners set it to `0.0.0.0` for IMAP, which would put the
  web UI on the LAN around the proxy (`tests/test-service-binds.sh`).
- **A sub-app that builds absolute URLs from Host sees the proxy's `127.0.0.1:<port>` (#346).**
  `pipeProxy` rewrites Host for every upstream. Gitea (`PUBLIC_URL_DETECTION = auto`, its default)
  then wrote `http://127.0.0.1:3300/app/gitea/...` into clone URLs and API avatar links, useless
  to a LAN client. Its `APP_SERVICES` entry sets `preserveHost`: the browser's Host (already
  passed `hostAllowed()`) goes through, and `X-Forwarded-Proto` comes from the listener, never
  the client. Gitea's user-content routes are covered in `tests/test-gitea.sh`.
- **Gitea refuses `PUT /repos/{o}/{r}/topics` and every push on an archived repo, but allows
  `PATCH` (#387).** The topics route carries `mustNotBeArchived` (HTTP 423); a push is refused
  by the archived check. So the bundle importer sets its marker topic right after creating a
  repo, before the first archive, and a refresh is `PATCH archived:false` → push →
  `PATCH archived:true`. `git bundle verify` also passes a truncated pack, so the importer does a
  full `git fetch` from the bundle into a bare temp repo before any API write and skips the
  bundle if that fails (`tests/test-gitea-import.sh`). Gitea also refuses a push that deletes
  the repo's **default branch**, and refuses the whole push, so a refresh after an upstream
  `master` → `main` rename must push without `--prune`, move `default_branch`, then prune.
- **`fetch.fsckObjects` does nothing for a bundle on git < 2.46, and `git fsck` only warns about
  a `.git` tree entry (#387).** Fetching a crafted bundle with a `.git/config` inside a tree,
  with `fetch.fsckObjects=true`, succeeded on git 2.43 (Ubuntu 24.04; 22.04 has 2.34). Run
  `git fsck --strict --no-dangling` on the fetched copy and treat a non-zero exit as a bad
  bundle, as `--adopt` does. `tests/test-gitea-import.sh` builds such a bundle with `git mktree`.
- **A Python step under `timeout` loses its `finally` blocks unless it handles SIGTERM.**
  `timeout` TERMs the process group; Python's default is to die at once, so temp dirs stay and
  half-done remote state (an un-archived repo) is never put back. Install a handler that
  raises `SystemExit`, keep scratch on the data disk and wipe leftovers at the next start (a
  KILL still skips everything). In a test, background the interpreter itself, not a shell
  function: `$!` of a backgrounded function is a subshell, and TERM to it leaves python running.
- **`urllib` keeps the `Authorization` header across a redirect, even to another host.** An
  API client that sends a token must refuse redirects (a `HTTPRedirectHandler` whose
  `redirect_request` returns `None`) and git pushes need `http.followRedirects=false`.
- **Minting a login is an admin action → `POST /api/service/adduser` is admin‑gated.** LAN
  users self‑register on the forum, join chat with just a nickname, or ask the host; only the
  operator (localhost/admin) provisions **mail** logins. The UI hides the create form off‑admin
  (`isAdminHost()` mirrors the server gate).

## Auth / recovery (Phase 2)

- **Source `valark-env.sh` BEFORE `set -u`.** The shared env file predates nounset hygiene and
  reads its own guard (`_VALARK_ENV_LOADED`) unguarded → "unbound variable" if you `set -u` first.
  In a new script: source the env, *then* `set -u` (see `scripts/valark`).
- **Content-safety invariant is structural.** `STATE_DIR` (=`<VALARK_HOME>/state`, holds
  `auth.json`) is a sibling of `content/` and a cousin of `models/` (`<DATA_ROOT>/models`) — never a
  parent. So resets that only remove files *under* `STATE_DIR` provably can't touch the multi-TB
  library. `valark reset` still asserts `CONTENT_DIR`/`MODELS_DIR` aren't inside `STATE_DIR` before
  acting, and `tests/test-auth.sh` sha256-checks the sentinels survive a `--tier2` reset.
- **No default credential, ever.** An un-set admin = Open mode + "localhost/console is admin"
  (that's what makes password-less recovery safe). The passcode is scrypt-hashed in a 0600 file;
  the hash/salt must never cross `/api/auth/status`.

## Commissioning (Phase 1)

- **Grandfather existing installs or the wizard hijacks working boxes** — but SNAPSHOT the
  decision, never derive it live. A box has no `commissionedAt` until setup runs, so naive
  first-boot would show the wizard on every deployed Ark. `_legacyActive()` treats a box with a
  **content or model library** as already set up. **Adversarial-review finding (fixed):** deriving
  `commissioned` *live* from the library was a bypass — the `/api/download/*` scripts `mkdir -p`
  into `MODEL_ROOT` *before any download*, so an un-authenticated LAN peer could POST to those
  ungated endpoints, make the library non-empty, and flip a fresh un-owned box to "commissioned",
  permanently locking its owner out of the web wizard. **Fix:** the grandfather decision is made
  **once at first server start** (`commission.grandfather()` writes `commissionedAt`); thereafter
  `boxCommissioned()` reads ONLY the persisted flag, so post-boot library files can't flip it. AND
  every mutating POST is refused with 409 until the box is commissioned (a fresh box serves the
  wizard, not the catalog). `_legacyActive` honors `VALARK_ZIM_DIR`/`VALARK_CONTENT_DIR` so it's
  isolatable; `tests/test-commission.sh` spins a real server to prove the flip is impossible.
- **Claim gate is fail-closed but localhost-trusted.** From the LAN you must present the printed
  claim token; from the box/localhost you commission without one (physical possession = ownership,
  which also keeps recovery possible). The token is single-use (consumed on commission) and never
  crosses `/api/setup/state` — only `needsClaim`/`hasClaim` booleans do.
- **Never promise `<name>.local` or a fill the box didn't start (#306).** The wizard used to say
  "You'll open it at http://<name>.local/" while nothing published the name, and the design said
  commissioning started the fill when it only saved settings. Now `lib/mdns.sh` publishes the
  name when avahi can (never installing anything), and `server.js boxAddress()` is the ONLY place
  that picks the address to show: `.local` only when `state/mdns.json` says it is announced (and, for
  `published`, our publisher pid is alive with the argv mdns.sh recorded), else the LAN IP with the
  reason. "Announced" is not "every client resolves it" (some phones and Windows setups don't do
  mDNS), so the IP is always shown beside it. **Tests must never start a real publisher** (it
  would keep announcing on the LAN after the test): the server skips mdns.sh whenever a
  `VALARK_TEST_*` hook is set or its state dir is in the temp dir, unless `VALARK_MDNS_PUBLISH`
  is `none` or a stub in the temp dir, and mdns.sh refuses a non-temp publisher for a temp state
  dir; `tests/run-all.sh` fails if a test left an `avahi-publish` running. **`crontab -l | … |
  crontab -` wipes the crontab when the read fails** for a reason other than "no crontab";
  `loop.sh cron_install` now stops on that failure. Add a new surface that
  shows the address → call `boxAddress(req)`, don't rebuild `http://${name}.local/`. Commissioning
  starts one `loop.sh once` only when no `val-ark-loop` cron entry exists; any test that
  commissions through a real server must set `VALARK_TEST_NO_SPAWN=1` (or point
  `VALARK_TEST_LOOP_SH` at a stub), or it runs a real maintenance cycle.
- **The wizard is a `file://`-safe SPA takeover.** `#/setup` renders with inline CSS and no
  server, so Playwright previews it offline; `checkSetup()` only redirects when it can reach
  `/api/setup/state` and the box is un-commissioned.

## Access control / sessions (Phase 2)

- **The gate has three tiers.** `ADMIN_ONLY_POSTS` (config/account changes, e.g. `adduser`) always
  need admin; **use-actions** (downloads/requests/service starts) need admin only when Use Mode is
  Passworded/Accounts (Open = anyone on the LAN); and the **read-wall** (`isReadGated`/`readAllowed`)
  gates content READS (`/api/status/*`, `/api/catalog/*`, `/api/archive/*`, `/kiwix/*`, `/app/*`) in
  Passworded/Accounts mode. `isAdmin(req)` = **localhost/console** (always admin — physical
  possession) **OR** a valid session. Login/logout/commission are gate-exempt (you can't be authed
  to log in).
- **The read-wall is two-layer.** Server: content endpoints 401 for un-authed LAN visitors in
  Passworded/Accounts mode — but the **UI shell + `/api/auth/*` + `/api/setup/*` + `/api/health` +
  `/ca.crt` stay open** so the login wall can render and you can sign in. Client: `checkAccess()`
  renders a full-page wall (`renderAccessWall`) before loading the app. Open mode is unchanged, so
  the existing (Open-default) tests don't regress; the wall is exercised via `VALARK_TEST_FORCE_REMOTE`
  in `test-access.sh` and a forced-state Playwright render.
- **A read-wall must gate the raw STATIC data dirs, not just the API doors** (adversarial-review
  finding, high). The static router serves `/content`, `/models`, `/tools`, `/sources`, `/assets`,
  `/docs` straight from ROOT (symlinks to the data disk) — the **same library bytes** that `/kiwix/*`
  and `/api/archive/*` gate. Gating only the `/api`/`/kiwix`/`/app` prefixes left the front door
  open (`curl /content/zim/wikipedia.zim` un-authed). `isReadGated` now also matches
  `^/(content|models|tools|sources|assets|installers|docs)(/|$)`. Lesson: gate by **what the bytes
  are**, not just by URL prefix — a mirror has many doors to the same content.
- **Sessions are stateless HMAC tokens** (`payload.hmac`, signed with a per-box secret in the auth
  store), so there's no session table. Cookie `varksid` is HttpOnly + SameSite=Lax. **"Sign out
  everywhere" = rotate the secret** (`auth.rotateSessionSecret`) — a per-client logout only drops
  the cookie (the token stays cryptographically valid until expiry, the usual stateless tradeoff).
- **Changing the Use Mode (#303)** goes through the admin-only `POST /api/setup/usemode`
  (`{"mode": "open"|"passworded"|"accounts"}`). Three rules hold it safe: (1) a gated mode is
  refused (409) until an admin passcode exists, because that passcode is the only sign-in today
  (`auth.setUseMode` throws too, so the CLI and the wizard's `commission` can't do it either);
  (2) it's refused in **Safe Mode**: `readStore` swallows a corrupt `auth.json` into defaults, so
  writing the mode there would overwrite the file and drop the admin. The raw-parse check lives in
  `auth.setUseMode` itself, so `valark usemode` is refused too, not just the endpoint; (3) sessions
  are **not** rotated: every session is an admin session and the mode doesn't change who the admin
  is, so a rotation would only sign out the admin making the change. `setUseMode(mode, dir, by)`
  writes `[access] Use Mode changed: <old> -> <new> (by …)` to stderr when `by` is given: the
  server's stderr is the server log, and the CLI shows it in the terminal.
- **Testing the LAN gate:** localhost always bypasses, so set `VALARK_TEST_FORCE_REMOTE=1` to make
  the server treat the client as remote and actually exercise the gate. It's **fail-safe** — it only
  REMOVES the localhost admin bypass, never grants access (safe even if set in prod).
  `tests/test-access.sh` spins a Passworded server and proves unauthed use → 401, login → cookie,
  cookie → allowed, forged session → 401.
- **The login cooldown is per-IP + non-permanent** (8 fails / 10 min → 429), never a hard lock —
  localhost/console always bypasses, so the owner is never locked out.
- **Session hardening (from the adversarial review — the HMAC/gate core was sound, these are
  defense-in-depth):** (1) sessions are **IP-bound** (`issueSession(dir, ttl, ip)` / `verifySession(…,
  ip)`) so a cookie captured on the wire can't be replayed from another host; (2) the cookie gets
  **`Secure` only over TLS** (`isSecureReq` — marking it Secure on the default plain HTTP would
  silently drop it); (3) `pipeProxy` **strips `varksid`** before forwarding to sub-apps (NodeBB/
  kiwix/…) so the admin token never reaches third-party backends; (4) a **global** login cap
  (40/10min) on top of per-IP so NIC-alias IP rotation can't multiply guesses; (5) min passcode
  length raised to **8**.
- <a id="visitor-operator-howtos"></a>**An operator how-to is gated by *who you are*, not by the
  download setting.** #482 hid Mirror/self-heal behind `requestsLocked()`, but box-side commands
  (`scripts/services/mail.sh adduser`, `paste.sh creds`, `chat.sh start`, `loop.sh install 30`,
  `.env`/`VALARK_MAX_GB`/`VALARK_REQUESTS`) were still rendered for anonymous visitors on Community,
  tool CLI examples, Home's filling card, Settings and Activity (QA round 3). Wrap them in
  `showOpHowTo()` (admin, or a static no-API preview) and give the visitor a plain sentence ("Ask your host…"); tool CLI rows are
  filtered with `isOperatorCmd()` so a new `scripts/…` example is admin-only by default. A
  `MODEL_PATHS` entry can carry `visitorEnv` for the visitor's line. `tests/test-visitor-ux.sh`
  renders the fill card both ways and fails if an ungated copy of the sign-up commands is left.
  Round 4 found three more: Settings ▸ About & Rescue's `scripts/valark reset --tier1`/`setpassword`,
  the Health tile's "One-click repairs" (a `SETTINGS_SECTIONS` row may carry `visitorPurpose`), and the
  quick start's "Request … or `./scripts/librarian.sh fill`" (`quickstartAssistantHint()`: the request
  half needs `!requestsLocked()`, the script half `showOpHowTo()`). The test now also fails on any
  `scripts/valark reset|setpassword` with no `showOpHowTo()` just before it. Own-machine setup
  commands (`./start.sh …`) stay: the visitor runs those on their own copy.

## Recovery card / forgot-password (Phase 2)

- **Recovery code = the paper backup, so it's stored plaintext (0600), like the claim token** —
  the whole point is to reprint it on the recovery card. It lives in `<state>/settings.json`
  (`recovery`), off the world-readable content disk. `verifyRecovery` is a constant-time compare;
  the code is **single-use** (rotated on every successful recover — old card is dead, new one
  returned to reprint).
- **Two recovery paths, mirroring the design:** `localhost`/console resets the admin passcode with
  **no code** (physical possession); a **LAN** device must present the recovery code from the card.
  `POST /api/auth/recover` (in `AUTH_EXEMPT_POSTS` — you can't be authed to recover) enforces both,
  shares the **login cooldown** (it's a code-guessing surface), and auto-signs-in the recovered admin.
- **The card endpoint leaks a secret, so it's admin-only.** `GET /api/setup/recovery-card` returns
  the code ⇒ `isAdmin` required (localhost or a session); un-authed peers get 401. The code is shown
  in the clear exactly twice: the wizard's "All set!" screen and an admin's Settings → Show recovery
  card.

## Safe Mode (Phase 2)

- **Distinguish MISSING config from CORRUPT config.** `readSettings`/`readStore` swallow parse
  errors and return defaults, so a corrupt `settings.json`/`auth.json` would silently look like a
  fresh box. `commission.configHealth` checks explicitly: ENOENT = fine (fresh), present-but-
  unparseable = **Safe Mode**. Surfaced on `/api/health` (`status:"safe-mode"`) + `/api/setup/state`,
  and the UI takes over with a "needs attention → Reset & recover" screen (never a dead port).
- **Safe Mode must WIN over grandfather.** `_legacyActive()` (content present) would otherwise run
  `grandfather()` at startup, which **overwrites** the corrupt `settings.json` — silently masking
  the corruption and losing the recovery code. The startup block now checks Safe Mode FIRST and
  skips grandfather/ensureClaim when corrupt. (This is what the safemode test caught.)
- **Auth/recovery endpoints must bypass the "not set up yet" 409 gate.** A corrupt-config box reads
  as un-commissioned, so the `boxCommissioned()` POST gate would 409 `/api/auth/recover` — locking
  you out of recovery. The gate now exempts all `AUTH_EXEMPT_POSTS` (login/logout/recover/commission),
  not just commission. Recovery from **localhost** (no code) repairs both `auth.json` (setPassword)
  and a corrupt `settings.json` (reset to a minimal commissioned state) so Safe Mode clears with no
  restart; content is never touched.
- **Safe Mode must FAIL CLOSED (adversarial-review finding, medium).** Surfacing `safeMode` isn't
  enough — a corrupt `auth.json` makes `auth.status().useMode` read as the swallowed default `'open'`,
  which would DROP the read-wall + open every use-action. So `readAllowed` and the POST access gate
  now treat `safeModeState().safeMode` as "requires admin" (localhost/session), independent of the
  useMode read from the corrupt store. `safeModeState()` is cached ~3s (it's on the read/POST hot
  path) and invalidated on recover.
- **`loginAllowed` MUST bypass for localhost (review finding).** The doc said "the owner is never
  locked out" but the global login cap applied to localhost too — a LAN peer could trip it and 429
  the owner's own recovery. `loginAllowed` now `return true` for `isLocalhost(req)` first.

## Health / self-heal (Phase 6)

- **No synchronous library walk on the server's event loop — the liveness probe is a request too.**
  The status scanners (`getToolsStatus` / `getContentStatus` / `getModelsStatus`) and the kiwix
  feeder `findZimFiles` used `readdirSync`/`statSync`, and the listen callback warms them. On a NAS
  with thousands of ZIMs on spinning disks that held the loop for ~45 s after every restart, so
  `/api/health` timed out and the self-heal loop saw a "dead" server. They are async now
  (`cachedScan`: one shared in-flight walk, stale-while-revalidate, an invalidated cache waits);
  `tests/test-startup-responsive.sh` times the first `/api/health` against a 120k-file fixture and
  rejects `*Sync(` in those functions. A new scan over the library must be async too.
- **kiwix-serve is "starting" for minutes on a big library — report it, don't say "down".**
  It opens every ZIM before it binds its port. `kiwixStatus.state` is `stopped | starting |
  running` (`starting` carries `loading` = ZIMs being opened); the `/kiwix/` 503 page, Home's
  banner and the Health card say "the encyclopedias are starting, try again in a few minutes"
  instead of a shell command or "All good". `tests/test-kiwix-starting.sh` drives it with a stub
  (`VALARK_KIWIX_BIN`, `VALARK_ZIM_DIR`, `VALARK_KIWIX_PORT`).
- **The self-heal snapshot is `selfheal.json`, NOT `health.json` — the latter was already taken.**
  Phase 6a's `write_health()` first wrote `state/health.json`, but `librarian.sh maintain` has
  written its OWN `state/health.json` (disk/library stats: `data_root, avail_bytes, managed_items`)
  for ages. Same filename, incompatible schemas → a standalone `librarian maintain` clobbered the
  Health page's data (only a real box running both surfaced it; the isolated tests seeded the file
  directly). Renamed the loop's report to `selfheal.json` (writer `loop.sh` step 8b, reader
  `server.js getHealthDetail`); librarian keeps `health.json` (vestigial — nothing reads its fields).
  **Lesson:** before naming a new state file, grep the repo for that filename — a sibling script may
  already own it.
- **`verify.sh` had only aggregate counts before Phase 6** — `write_health()`/`write_report()` now
  emit the per-check + repair detail the Health page needs. If a doc/log references a state file,
  grep for the *writer* before building a reader on top of it.
- **Emitting JSON from bash — escape, and only trust program-controlled strings.** `verify.sh`
  `_json_str` / `loop.sh` `_hj_str` escape `\` + `"` and strip tab/newline/CR. That's safe
  *because* every interpolated value is our own (check labels, repair sentences, `date -u`,
  integer counts). The moment you interpolate an attacker-influenceable value (a ZIM/model
  **filename**, a URL, a service id) into a bash-built JSON string, that escaper is the only
  thing between you and JSON/field injection — keep such values out, or escape them the same way.
  Write atomically (`.tmp` → `mv`) so a reader never sees a half-written report.
- **`/api/status/health` is read-gated for free — because `isReadGated` matches the prefix.**
  Any new `/api/status/*` GET is caught by `startsWith('/api/status/')`, so it inherits the
  read-wall (Passworded/Accounts LAN visitors must be authed). Don't add a bespoke gate; don't
  put box-revealing detail on an *un*-gated path (only `/api/health` + `/api/status/tls` are
  exempt, and they're deliberately minimal so the login wall can render).
- **The self-heal "Repair" button must carry NO request data into the command.** `POST
  /api/maintenance/repair` runs a **fixed argv** (`bash loop.sh once`) via `spawn` (no shell) —
  the loop's own fixers, nothing from the body. That's what makes a "run a shell script" endpoint
  safe to expose. It's `ADMIN_ONLY_POSTS`, deduped (`_repairProc`) + rate-limited (30s).
- **Test hooks must only ever *subtract* capability.** `VALARK_TEST_NO_SPAWN=1` makes the repair
  endpoint skip the actual `loop.sh` spawn (so CI/Playwright never runs the heavy loop) but it
  runs **after** the auth gate and only *prevents* the action — never grants access. Same
  fail-safe direction as `VALARK_TEST_FORCE_REMOTE=1` (which only removes the localhost bypass).
- **Live metrics are two-sample deltas → the first read is null by design.** `/api/status/metrics`
  computes CPU% and net rate from the *difference* between two `/proc/stat`/`/proc/net/dev`
  snapshots. The server keeps only the previous sample (`_metricsPrev`) and does NOT sleep between
  reads — the client's 15s Health poll spaces them. So the very first call after boot returns
  `cpu.percent: null` / `rxRate: null` (no baseline yet), filled on the next poll. UI shows an
  em-dash, never `NaN`/blank; tests assert the *second* read is a number. Also: guard the
  cumulative-counter wrap/reset (`Δ < 0 → null`), and `mem.used = MemTotal − MemAvailable`
  (NOT `− MemFree`, which excludes reclaimable cache and overstates used).
- **Live gauges must not depend on Telegraf/InfluxDB.** The zero-dep server reads `/proc` + `os`
  itself, so the Health System tiles work on a bare box in CI/VM with no services mirrored. Every
  `/proc`//`sys` read is individually try/caught → the field degrades to `null` off-Linux
  (macOS/Windows/CI get load+uptime+mem-fallback; net/temp/cpu% go null) and the handler NEVER
  throws. Don't shell out per request — reuse the 10s-cached `getDiskStatus()` (its `df` can hang
  on a stale NFS mount) and `fs.readFileSync('/proc/...')` for the rest.
- **A `flock` fd leaks into every detached daemon you spawn while holding it — and the lock then
  NEVER releases.** A flock is owned by the *open-file-description*, not the process; `fork` shares
  the OFD, so a child that inherits the lock fd keeps the lock alive after the locker exits. `loop.sh`
  `run_locked` holds `loop.lock` on **fd 8** for all of `loop_once`, which (re)starts long-lived,
  DETACHED daemons (`_va_start_web`'s `setsid nohup node server.js … & disown`; every community
  service's `setsid`/`nohup … &` in `services/*.sh`). None closed fd 8 → the web server (and each
  service daemon) inherited the OFD holding the flock, so after the first cycle that started a daemon
  the lock was held FOREVER by that daemon. Every later cycle's `flock -n 8` then failed ("another
  loop cycle is running; skipping") and ALL maintenance silently stopped — a self-heal loop that
  deadlocks on its own lock (issue #56 regression, caught in review). **Fix:** append `8>&-` to every
  `setsid`/`nohup`/`&`-backgrounded daemon spawn reachable from a locked cycle so the child closes
  the lock fd before exec. The robust central guard is one `8>&-` on `ensure_services`' `bash
  "$sh" start` invocation (closes fd 8 for the whole service subtree — present + future daemons); the
  web server closes it in `_va_start_web`; each `services/*.sh` spawn also closes it belt-and-suspenders.
  `8>&-` on an already-closed fd is a harmless no-op (safe when the script runs standalone, no lock).
  Bash can't set close-on-exec on a numbered fd portably, so explicit per-spawn `8>&-` is the
  verifiable approach. Guard: `tests/test-loop-lock.sh` §6 drives the real `_va_start_web` with a fake
  long-lived daemon and asserts a fresh `flock -n` acquires after the cycle. **Lesson:** any time you
  `setsid`/`nohup`/`&` a long-lived process from inside a `flock`ed region, close the lock fd on the
  spawn — the flock outlives the locker through the inherited fd.

- <a id="visitor-access-redact"></a>**A visitor's "how to reach the box" is a relative link, nothing more.**
  #483 coarsened `boxAddress()` for non-admins but still returned the box name, `<name>.local`, an
  absolute URL (the visitor's own Host header echoed back) and the mDNS failure reason ("avahi (mDNS)
  is not installed"), so an anonymous `GET /api/setup/state` or `/api/status/health` named the machine
  and its missing packages. Readers now go through `accessFor(req)`: the admin, and the first-boot
  wizard before the box is owned, get `boxAddress()` in full; anyone else on a commissioned box gets
  `{ mdns, url: '/' }`, and `/api/setup/state` drops `name`. The commission reply and the admin-only
  recovery card still call `boxAddress()` directly (the claimer proved the claim code). The Health page
  shows its address line only when `access.host` is present. `tests/test-visitor-exposure.sh` seeds a
  named box with a failed mDNS check and asserts the visitor body never mentions it.

## Content moderation (Phase 7)

- **A permissive WRAPPER can re-open a fail-closed CORE** (adversarial-review finding, **high**).
  `moderation.sh` deliberately decides content type by **magic bytes**, never the client's hint —
  but the first cut of `POST /api/moderation/check` accepted a `?kind=`/`?sensitivity=` query
  param and passed them through. `?kind=text` on image bytes routed them to the **text** classifier
  (which can't see the image) → image screening bypassed → allow; `?sensitivity=lenient` turned a
  score-based *hold* into an *allow*, below the admin's policy floor. **Rule: the web layer must
  never let a caller *weaken* a safety decision.** Type is always server-side magic bytes
  (`kind='auto'`); sensitivity is always the admin-configured `cfg.sensitivity`. When wrapping any
  fail-closed core, audit every caller-supplied field for "can this loosen the verdict?"
- **`realpath`-confine against the intended BASE, not against the resolved dir itself** (adversarial
  finding, medium). `realDir = realpathSync(scanDir); if (path.dirname(cand) !== realDir) hold` is a
  **tautology** — `cand = join(realDir, …)` so it always equals `realDir`; the check never fires and
  a symlinked `<state>/moderation/scan` (planted by a same-uid service or an NFS-mesh peer) silently
  redirects the write outside quarantine. Confine against `join(realpathSync(STATE_DIR),
  'moderation','scan')`, `lstat`-reject symlinked path components, and require the resolved dir to
  **equal the expected path**. (`STATE_DIR` is legitimately a symlink into the data disk → realpath
  it; the components under it must not be.)
- **Screened bytes are content at rest — sweep them.** The `check` endpoint stages the body to a
  0600 temp under `<state>/moderation/scan` and unlinks on the runner's return; a process killed
  mid-check leaks it. `sweepModerationScan()` clears the dir on startup (`onFirstBind`), when nothing
  is in-flight. Also: `req.destroy()` right after `sendJSON(413)` on an over-cap body can reset the
  shared socket before the response flushes → destroy on the response's `finish` event instead.
- **The check endpoint reads its OWN raw body, not `readBody`.** `readBody` caps at 64KB and
  JSON-parses; here the body *is* the content (up to 25MiB, `VALARK_MODERATION_MAX_BYTES`). It's
  intercepted **after** the full POST gate stack (`isLanOrTailnet`+`rateLimitOk`+`boxCommissioned`+
  auth-per-Use-Mode) but **before** `readBody(req).then(...)` consumes the stream. Fail-closed
  everywhere: over-cap→413 hold, empty→hold, unparseable/spawn-fail/timeout→hold; a *disabled*
  engine returns `decision:'skip'` (explicitly **not** allow-by-policy — callers must not treat it
  as approval). Readiness for the status card is probed **async + cached** (`moderation.sh ready`
  runs `find` over the mirror — never `spawnSync` it on the hot path or it blocks the event loop).
- **Never mark a file "screened" unless it's genuinely resolved** (adversarial-review finding,
  **high**). The loop sweep (`mod-sweep.sh`) moves a flagged file to quarantine, then records it in
  a dedupe marker so later sweeps skip it. The first cut wrote the marker **unconditionally** — but
  `mv`'s failure was swallowed (`2>/dev/null`, no `set -e`), so when the loop user couldn't write
  the store (service-owned dir → EACCES) or the copy hit ENOSPC, the flagged file stayed **served
  AND** marked done → never retried, plus a false "quarantined" heal-event. Rule: only mark
  screened on an `allow` **or** a move that actually **succeeded**; on failure leave it unrecorded
  (retried next sweep) and raise a distinct hard-error (`rc 11` → `moderation-error` heal-event).
- **An enabled screener must never leave a flagged file served.** An `action:'flag'` mode (copy to
  quarantine, keep the original) was a third state — *enabled but non-enforcing* — while the Safety
  card still said "screening." Dropped it: both remaining actions (`block`/`quarantine`) **move** the
  file; only an explicit `enabled:false` is the sanctioned no-enforcement state.
- **Dedupe markers: key on a HASH, not a raw `grep -F` of joined fields.** `grep -qF "path\tsize\tmtime"`
  is an unanchored substring match — `mtime` matches as a right-unbounded prefix (200 hits 2001), and
  a filename containing a tab/newline corrupts the marker → a file silently treated as already-screened
  → **served**. Use `sha1(path\0size\0mtime)` and `grep -q "^<hash>"` (fixed-width hex, injection-proof).
  Same reason `_json()` must escape `\n`/`\t`/`\r`, not just `\`/`"`, or an odd filename forges a
  JSONL queue line. And `find` a symlinked store dir with **`-H`** (a `-P` default returns nothing for
  a symlinked top dir → the whole store goes unscreened), while still not following symlinked entries.
- **A write-back destination read from an in-`<state>` log is attacker-controlled** (adversarial-review
  finding, **high**). The Safety card's review queue read `path` from `queue.jsonl` and a "restore"
  action copied the quarantined file back there — with only `isAbsolute + parent-exists + COPYFILE_EXCL`
  guards. But `queue.jsonl` lives in the same in-`<state>` tree the code elsewhere treats as
  attacker-writable (same-uid service / NFS-mesh peer), so a poisoned entry + a planted quarantine file
  turns an admin "Approve" click into an **arbitrary new-file write** (`/etc/cron.d/…` → RCE if root) —
  a confused deputy. `COPYFILE_EXCL` only blocks *overwrite*; `existsSync(dirname)` only blocks *parent
  fabrication*; neither **confines** the write to a store root. Plus a TOCTOU: `realpathSync(src)` then
  `copyFileSync(src)` re-opens and follows a symlink swapped in after the check → exfiltrates any
  readable file. **Decision: dropped restore** — review is remove/dismiss only. If ever re-added:
  realpath the dest parent and require it under an allowlisted store root, and copy from an `O_NOFOLLOW`
  fd, not a re-resolved path. `remove` is safe (`unlinkSync` removes the entry itself — never follows the
  final symlink — and the id is a basename). Also: the item-exists check must scan the FULL pending set,
  not the 200-item display slice, or held items past the cap become un-actionable.
- **Never point the quarantine sweep at a DB-backed store** (real-box investigation). The sweep
  *moves* a flagged file to quarantine — fine for a plain uploads tree, **corrupting** for a store
  whose files a database references. MicroBin (SQLite) and maddy (imapsql/bbolt) both are: their
  on-disk files are DB-referenced (and text pastes / mail bodies often aren't standalone files at
  all), so a move breaks the store. The sweep's default service paths were also just wrong, so it
  no-op'd — but "fixing" them to the real paths would have started corrupting mail/paste. Sweep
  **only** explicit plain-file dirs (`VAL_ARK_UPLOADS` / `VALARK_MODERATION_DIRS`); per-service
  enforcement needs a pre-store intercept or a service-native hook, never a post-store move. The
  fail-closed instinct applies to integrity too: don't let the safety mechanism break what it guards.
- **Newer llama.cpp split `llama-cli` into a REPL — a "fail-closed" classifier can invert into
  block-everything** (#50, confirmed live on the mirrored b7824). `llama-cli` now *rejects*
  `-no-cnv` ("--no-conversation is not supported by llama-cli"), drops into REPL mode, and ECHOES
  the prompt to stdout — so an unsafe-wins substring parse reads the prompt's own "unsafe" and
  blocks 100% of clean text (the model's actual "safe" answer is drowned out). And
  `llama-mtmd-cli` rejects `-st`/`-no-cnv` outright ("error: invalid argument") → nonzero exit →
  every image held + quarantined. Three rules: (1) prefer `llama-completion`, fall back to
  `llama-cli` (verify.sh's fleet pattern) — and keep `mod_ready` probing the same binaries the
  runner resolves; (2) classify in single-turn CONVERSATION mode (`-st`, **no** `-no-cnv`) with
  `--no-display-prompt --temp 0` — raw completion skips the guard model's chat template and
  Llama-Guard *continues* the prompt ("unsafe\n\nsafe") instead of answering it; (3) never trust
  flag suppression alone — end prompts with a fixed sentinel line ("Answer only:") and parse only
  the text AFTER its last occurrence, so an echoing build degrades to hold, never to mass
  false-positives (and never to allow). Flag support differs per binary in the SAME build — test
  each binary's argv against the mirrored build, not just "llama.cpp".
  **Then b12977 (v1.1.1, #433) changed it again:** `llama-cli` is chat-only and rejects BOTH
  `-cnv` and `-no-cnv` ("error: invalid argument: -cnv"), while `llama-completion` still takes
  `-st -cnv` / `-st -no-cnv`. So never hard-code the conversation switch for whichever binary
  was found: pass `-cnv`/`-no-cnv` only when that binary's `--help` lists `-cnv,` (moderation.sh,
  verify.sh, Ask). That check is a heuristic that holds because b12977's `llama-cli` dropped
  the switch from `--help` as well; b7824's `llama-cli` LISTED `-no-cnv` yet answered it with
  "not supported by llama-cli" (exit 0), which is harmless only because every b7824 archive
  also ships `llama-completion`, preferred everywhere. Capture `--help` into a variable and
  match in bash (`[[ $h =~ ... ]]`), time-limited: `--help | grep -q` dies of SIGPIPE under
  pipefail on a busy CPU (31/100 detected on one core), a false "no switch". Also: llama.cpp's "latest" release
  is now a stable `vX.Y.Z` holding only `nightly-tag.txt` (the bNNNN builds are prereleases), so
  `scripts/tools/llama-cpp.sh` reads the build tag from that file.
- **The sweep must enumerate symlinks, and quarantine the LINK — never read through it** (#52,
  adversarial-review). `find -H "$d" -type f` skips every symlink found during traversal (with `-H`
  they aren't followed → they fail `-type f`), so a store `innocent.txt → /outside/flagged` was
  neither screened nor moved while the bytes stayed reachable through the store path (a file server
  that follows symlinks re-serves them; a link back into `<state>/moderation/quarantine` re-exposes
  quarantined content). *Reading the target* would be worse — the dedupe key is `stat`-derived, so an
  attacker earns an `allow` on a benign target then `touch -r`-forges size+mtime after retargeting the
  link (TOCTOU → permanent allow for arbitrary bytes). Rule: enumerate `\( -type f -o -type l \)`,
  test `[ -L ]` **before** `[ -f ]` (which follows the link), and quarantine any symlink as a
  fail-closed `hold` — `mv` moves the link itself, never the target, and one branch covers
  link→file, link→dir (a whole out-of-store tree), and dangling links.
- **`_json()` must escape EVERY C0 control byte, not just `\n`/`\r`/`\t`** (#52). A byte `0x01`-`0x1f`
  is legal in a Unix filename but ILLEGAL raw inside a JSON string, so a filename like `evil␁name.txt`
  wrote a `queue.jsonl` line that `server.js` `_readJsonl` (a `try{JSON.parse}catch{}`) silently
  dropped — the quarantined file became an invisible, un-actionable orphan (never in `_modPending`,
  `reviewModerationItem` returns "not found"). Fail-closed on quarantine still held, but review-queue
  state consistency broke. Fix at the WRITER (not by making the reader lenient): after the short
  escapes, replace each remaining `0x01`-`0x1f` byte with `\u00XX`. Forward-only — lines already
  malformed at rest stay orphaned (no migration).

## Git / releases

- **Don't retarget a PR across a rebase-merge divergence.** After a rebase-merge release, `main`
  and `dev` share content but diverge by SHA. Dependabot PRs are cut from the *pre-release* `main`;
  retargeting them to `dev` corrupts the merge base into a huge false diff. Leave them on `main`
  (or set `target-branch: dev` in `dependabot.yml` so future ones start there), don't retarget.
- **Release artifacts must match what `bootstrap.sh` consumes, not just "a bundle + a tarball"** (#88).
  The offline self-replication payload has an exact shape, set by `bootstrap.sh` + `scripts/mirror-self.sh`:
  the **git bundle** must be full-history (`git bundle create … --all`) because bootstrap does a plain
  `git clone <bundle>`; the **source tarball** must carry a `val-ark/` top-level prefix
  (`git archive --prefix="val-ark/"`) because bootstrap extracts with `tar --strip-components=1`. Drop
  the prefix and every path lands one level too high. Build these **inline with plain git** in
  `release.yml` — do NOT call `mirror-self.sh` from a bare runner: it sources `valark-env.sh`, which
  autodetects a data-disk root (falling back to the repo) and writes **stable, unversioned** names
  (`val-ark.bundle`, `val-ark-latest.tar.gz`) into that data tree, plus mirrors node runtimes — none of
  which fits a versioned, data-diskless CI release. Same git commands, versioned output names, ship a
  `SHA256SUMS`. Note the GitHub-Release artifacts are a *separate* channel from the live Ark's
  `/sources/val-ark/*` (which `mirror-self.sh` still serves under the stable names); keep both formats
  identical so a file grabbed from either clones/extracts the same way. See `tests/test-ci-artifacts.sh`.
- <a id="ci-sha-pin-88"></a>**Pin GitHub Actions to a full commit SHA, not a floating `@vN` tag; and
  make the artifact validator assert `--all`, not just `git bundle create`.** A floating major tag
  (`actions/checkout@v7`) silently follows whoever moves the tag — supply‑chain exposure in a public
  repo. Pin to the 40‑hex commit the tag points at with a trailing `# vN` marker
  (`actions/checkout@9c091bb… # v7`) — the hardened form dependabot still bumps. Resolve the commit
  with `gh api repos/<owner>/<action>/commits/<tag> --jq .sha` (this endpoint **dereferences an
  annotated tag to its commit** for you; the raw `git/refs/tags/<tag>` may return a `tag` object you'd
  otherwise have to deref via `git/tags/<sha>` — `softprops/action-gh-release@v3` is annotated, the
  `actions/*` ones are lightweight → commit directly). Guard both properties in tests, offline: a
  lint (`^…uses:…[^#]*@v[0-9]`, `[^#]*` so the `# vN` comment never trips it) fails if any workflow
  regresses to a floating ref, and the bundle grep is tightened to `git bundle create .*--all` so a
  future edit dropping `--all` (→ a shallow, unclonable bundle) fails CI instead of shipping. See
  `tests/test-ci-artifacts.sh`.
- <a id="codeql-pair-544"></a>**Update CodeQL steps together (#544).** The separate updates in
  #515 and #516 each failed every analysis. The `analyze` step rejected the configuration written
  by a different patch version of `init`. Pin both steps in `.github/workflows/codeql.yml` to the same commit. Keep
  `github/codeql-action*` grouped for version updates in `.github/dependabot.yml`. Dependabot reads
  that file from `main`. Run `bash tests/test-ci-artifacts.sh` with PyYAML to check both files offline.

## Benign, don't "fix"

- **NodeBB `/app/forum/` 503s under rapid bursts** — a transient of `pipeProxy`, self‑recovers.
  Render as "recovering," not an error; don't rework the proxy.

## Packages manifest (`/api/packages`, #89)

- **Enumerate from the SAME roots the download URLs resolve through.** `serveArchive` and the
  static router serve strictly from `path.join(ROOT, <top>)` (`ROOT/tools`, `ROOT/models`,
  `ROOT/content`, `ROOT/sources`). `getPackages()` may enumerate via env overrides
  (`VALARK_TOOLS_DIR`, `VALARK_MODELS_DIR`, …), but the emitted URLs are ALWAYS repo‑relative
  (`/api/archive/…`, `/sources/…`). This is consistent on a real box **only because**
  `valark_ensure_layout` symlinks `ROOT/tools` → the configured dir. A test that sets
  `VALARK_TOOLS_DIR` **without** creating the `ROOT/tools` symlink gets a correct manifest but the
  download URLs **404** — for a true end‑to‑end check, lay down the repo‑root symlinks (they're
  git‑ignored + absent in a fresh worktree) instead of only the env overrides.
- **Never hash multi‑GB files on the request path.** `sha256` for the source bundle/tarball comes
  from a `SHA256SUMS` written **once at mirror time** by `scripts/mirror-self.sh` and read back
  cheaply; the manifest omits `sha256` when that file is absent. Directory packages (tool trees)
  report a cheap shallow (immediate‑children, dotfiles skipped) size — no recursive `du`. The whole
  manifest is cached 60s and `getPackages()` never throws (empty inventory on any error).
- **`mirror-self.sh` SHA256SUMS + an empty glob.** `sha256sum a b node-*.tar.gz` with no node
  runtimes leaves `node-*.tar.gz` literal → sha256sum exits non‑zero → `&& mv` is skipped and the
  good hashes are discarded. Use `shopt -s nullglob` + an existence filter before hashing.
- <a id="pkg-inprogress-89"></a>**A mid‑download/mid‑extraction entry must not be advertised as a
  ready package.** The ZIM enum only lists `*.zim` (a `foo.zim.part` partial fails the suffix), but
  the app/model enums iterated every non‑dotfile entry, so a `model.gguf.part` partial or a tool dir
  still mid‑extraction showed up as a downloadable package (the dir even reported size 0, since
  `_shallowSize` skips dotfiles). Apply the same discipline via `_pkgInProgress(name, full, isDir)`:
  skip a `*.part` single file, and skip a **directory** holding a `.tmp_*` child —
  `_common.sh`'s `download_and_extract` writes `${dir}/.tmp_<archive>` and removes it **only on a
  successful extract**, so its presence is the in‑flight signal (it also covers the mid‑*download* of
  that archive, which lands at `.tmp_<archive>.part`, still `.tmp_`‑prefixed). Mirrors that helper's
  own "already extracted" file count (`! -name '.tmp_*' ! -name '*.part'`).
- <a id="pkg-toplevel-gguf-89"></a>**`getModelsStatus` supports a flat model layout that the manifest
  didn't.** Models live at `models/<category>/<name>`, but a single `.gguf` dropped directly under the
  model root (`models/foo.gguf`, no category dir) is also valid — `getModelsStatus` surfaces those
  under a synthetic `_top`. `computePackages` section 3 only descends into category **directories**
  (`if (!cstat.isDirectory()) continue`), so top‑level files were silently dropped. Added a second
  pass over the model root that lists each top‑level `*.gguf` **file** as `model:<name>` →
  `/api/archive/models/<name>`. Requiring the `.gguf` suffix keeps a `foo.gguf.part` partial out for
  free — the same trick the ZIM enum uses, no extra `.part` guard needed on that path.
- <a id="pkg-probe-queue"></a>**Never fire one HEAD probe per row at once.** A big box lists
  thousands of packages; `checkDownloads()` used to `fetch(href, {method:'HEAD'})` every `a[download]`
  in parallel, so the browser ran out of sockets (`ERR_INSUFFICIENT_RESOURCES`) and Downloads took
  ~15 s. Bulk probes go through `probeHead()` (one queue, `PROBE_MAX_IN_FLIGHT` = 6), links are probed
  only when they scroll into view (IntersectionObserver), and rows that come from an API listing
  (`/api/packages`, the dev stack) carry `data-known="1"` and are not probed at all
  (`tests/test-probe-limit.sh`).
- <a id="pkg-first-call-fast"></a>**The first `/api/packages` after a restart must not wait on the
  walk.** Stale-while-revalidate only helps once a copy is in memory; on a big library the cold walk
  (competing with the storage `du` for the same disks) made the first call take ~50 s. `getPackages()`
  now answers the saved `state/packages.json` (written atomically after every finished build) with
  `stale: true, building: true`, or, with nothing saved, the running build's own list after
  `VALARK_PACKAGES_FIRST_WAIT_MS` (1500) with `building: true`. Downloads shows "Still counting…" and
  re-asks every 3 s. `computePackages(list)` fills the list it is given; sort a **copy** for a partial
  answer, never the array the build still appends to. Test hook: `VALARK_TEST_PACKAGES_DELAY_MS`.
- **`*.stale-loose-copy-*` is not a package.** A disk tidy-up can leave a superseded duplicate
  beside the real copy under that name; `_pkgHidden()` keeps it (and dot-entries) out of the
  manifest, the tools/models status scans and the autoindex.
- <a id="pkg-overlay-502"></a>**A tools overlay must not hide the library (#502).** A box may point
  `VALARK_TOOLS_DIR` at an overlay: real copies of the service sources, every other platform dir and
  tool a symlink into the library's `tools/` (which `ROOT/tools`, and so `/api/archive/tools`, serves).
  Containing each entry against the overlay alone dropped every symlinked tool, so Downloads listed
  only the six service sources while ~55 tools downloaded fine. `_pkgToolsRoots()` enumerates both
  `ROOT/tools` and the override, an entry may resolve into either, first root wins on a duplicate.
  Models: `huggingface/<org>/<repo>` is a namespace (a folder with sub-folders and no files of its
  own lists one `org/repo` row per sub-folder, never an "org, 0 B" row), and an Ollama store is one
  `model:ollama` row. The manifest is async with a stale-while-revalidate cache, so a cold walk of a
  big library on a slow array never blocks the server (`tests/test-packages.sh` section 4).

## Ask assistant (`POST /api/ask`, #67)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../img/story/sorter-dark.svg">
  <img src="../img/story/sorter-light.svg" width="100%" alt="Storybook scene: The shape sorter. A wooden shape-sorter box. Each hole in the lid is an AI runtime the box has: a round hole for the stock llama.cpp build for this platform, and a dashed triangle for a BitNet build, which a box usually lacks because only its source is mirrored. Blocks are model files. Round blocks, mainstream instruct models in a normal quant such as Qwen, Llama, Gemma and Phi, drop into the round hole, and Ask picks them first. The triangle, a BitNet i2_s file, fits no hole, so Ask skips it. When no block fits, Ask is greyed out with the reason in words (no runtime for this platform, or only models it cannot run), GET /api/status/ask says the same, and a run that ends without a word streams a plain error.">
</picture>

- **Model pick: only a model the box's runtime can run.** A BitNet file (`ggml-model-i2_s.gguf`,
  ternary `i2_s`/`tq1_0`/`tq2_0` quants) is small, so smallest-first picked it, but stock llama.cpp
  can't run it: `llama-completion` printed nothing and `/api/ask` streamed a bare `event: done`.
  `pickAskPair()` in `server.js` returns the model AND the runtime for it: a ternary file only with a
  built BitNet runtime (`tools/<platform>/bitnet/…/llama-cli`; `bitnet.sh` mirrors source only, so
  normally never), and mainstream instruct GGUFs (Qwen, Llama, Gemma, Phi…) ahead of the rest. No
  pair → `/api/status/ask` is not ready with a plain `message` (no llama.cpp for this platform, or
  only models it can't run) that the Home card shows, and a run that exits without a word streams
  an `event: error` instead of an empty answer.
- **Model pick: smallest-first must skip ggufs that can't chat.** A multimodal model's folder holds a
  vision projector (`mmproj-*.gguf`) that is usually the smallest file over the 10 MB floor, so a
  plain "smallest .gguf" pick ran the projector as the LLM and every answer came back empty.
  `_isChatGguf()` in `server.js` drops projectors, embedding/reranker models, vocab-only files and
  the later parts of a split gguf; with none left, `/api/status/ask` says `reason: model` (not ready)
  rather than running a file that can't answer. `tests/test-ask-api.sh` plants all four next to a chat
  model and on a projector-only box.
- <a id="ask-consistency-503"></a>**Status, answer and card must tell one story (#503).** Three slips showed
  at once on a live box: (1) `.ask-note{display:flex}` overrode the `hidden` attribute (an author
  `display` beats the user-agent `[hidden]{display:none}`), so "The AI helper isn't downloaded yet."
  sat under every working answer. Any class that sets `display` on an element toggled with `hidden`
  needs its own `.x[hidden]{display:none}`. (2) `llama-completion` prints `[end of text]` on stdout at
  end of generation, and Ask streamed stdout verbatim; `_askEndFilter()` cuts the marker and holds
  back a tail that could still become one, so a marker split across chunks is cut too. (3)
  `/api/status/ask` returned a hard-coded download target as `modelId`, so it named a model the
  answer never used. `modelId` now comes from the same `pickAskPair()` call as `/api/ask` (the
  `done` frame carries it too); the "Get the helper" target is `getModelId`.
- **Client‑disconnect cleanup for a streaming response whose body was read first MUST bind to
  `res.on('close')`, NOT `req.on('close')`.** `handleAsk` runs inside `readBody(req).then(...)`, so
  by the time it attaches listeners the request body is fully drained and `req`'s `'close'` has
  **already fired** at body‑end (Node auto‑destroys the consumed readable) — a `req.on('close')`
  listener there is **dead code that never runs**. The consequence is a real resource‑exhaustion DoS:
  a LAN/tailnet client that aborts mid‑stream (closes tab / fire‑and‑disconnect) leaves the spawned
  `llama.cpp` child un‑SIGKILLed and its admission slot (`askInFlight`, cap `ASK_MAX_CONCURRENT`)
  pinned until the child finishes generating `-n` tokens or the ~120s `ASK_TIMEOUT_S` backstop reaps
  it — two aborts occupy both slots, 503‑ing legitimate callers and starving co‑resident community
  services. `res` `'close'` is the true "client went away" signal for a streaming response and fires
  exactly on disconnect; it **also** fires on normal completion after `res.end()`, so the cleanup
  must stay idempotent (the existing `finished`/`released` guards make the normal‑completion `'close'`
  a no‑op — no double‑release, no kill‑after‑completion). Rule of thumb: **bind disconnect cleanup to
  the object that is still live when the client leaves — the response, not the already‑consumed
  request.**
- **Test the disconnect path with a real (stub) child, not `VALARK_TEST_NO_SPAWN`.** The slot leak is
  only observable when an actual child is alive and holding the slot. `tests/test-ask-api.sh` drives a
  stub `llama-completion` that streams a token then lingers (`HOLDME` → `sleep`), aborts the client
  mid‑stream (`curl --max-time` closes the socket), then asserts the child was SIGKILLed
  (`pgrep -f HOLDME` empty) **and** a subsequent ask is not 503 (slot freed). That assertion fails
  against the `req.on('close')` build and passes with the `res.on('close')` fix — the coverage gap that
  let the bug ship was that no test exercised a mid‑stream disconnect.
- <a id="ask-card-survives-rerender"></a>**Home is re-rendered wholesale; the Ask card's state must live
  outside the DOM (#524).** Any status change (Kiwix "starting" → running, the banner, a poll) calls
  `router()`, which rebuilds Home from template strings, so the answer box came back hidden and the input
  empty ~5 s after an answer. The card now draws the question, answer and busy button from `_ask` /
  `_askBusy`, the input's `input` event keeps `_ask.q`, and every write goes through `_askShow()`, which
  updates the state and whichever `#askAnswer` is on screen (a stream started before a re-render keeps
  writing into the new card). Never hold an element reference across an `await` in page code that a
  re-render can replace. `tests/screenshots/specs/ask-persist.spec.ts` answers, flips the status, re-renders.

## Server path safety (#101)

- <a id="realpath-containment-101"></a>**A lexical path check does NOT stop an in‑tree symlink
  from escaping ROOT — you MUST `realpathSync` before serving/statting.** `isPathSafe()` only does
  `path.resolve` (no realpath), so a symlink planted **inside** a served tree (`tools/models/
  content/sources`) that points **outside** ROOT passes it — and `fs.stat`/`statSync` then FOLLOW
  the link. `serveArchive` streamed the out‑of‑tree target on download and the `/api/packages`
  enumeration `statSync`'d it (shallow‑size leak). **Fix:** `realpathWithin(target, baseDir)` —
  realpath BOTH the target and the base, require `real === base || real.startsWith(base + sep)`.
  **The base MUST be realpathed too**, because on a real box `ROOT/tools` (etc.) are themselves
  symlinks onto the data disk — comparing a realpathed target against a *lexical* `ROOT/tools`
  would 404 **every legitimate download**. So anchor on `realpath(ROOT/<top>)` (serving) or
  `realpath(<enumeration‑root>)` (listing); a legitimate WITHIN‑tree symlink still resolves inside
  the base and keeps serving. Handle dangling/absent links by returning `null` (→ 404/skip), never
  throw. Reachability is low (needs write access to the served tree) but it's a real gap on a
  LAN/tailnet endpoint. Test: `tests/test-path-containment.sh` plants an in‑tree symlink to a
  secret OUTSIDE ROOT and asserts serveArchive 404s (secret not streamed) + `/api/packages` skips
  it, while a real file AND a within‑tree relative symlink both still serve 200.
- <a id="realpath-containment-112"></a>**Same escape class had a THIRD surface #101 missed: the
  kiwix‑serve feeder `findZimFiles()` (#112).** It `readdirSync`'s `content/zim`, then `statSync`'s
  each `.zim` (FOLLOWS symlinks) and hands the surviving in‑tree paths to `kiwix-serve`. So an
  in‑tree `X.zim` symlink pointing OUTSIDE ROOT was resolved and served by kiwix — the identical
  in‑tree‑symlink escape, just on the ZIM‑serving path instead of download/enumeration. **When you
  add a realpath‑containment fix, audit EVERY symlink‑following discovery surface, not just the one
  in the ticket** — grep for `statSync`/`readdirSync` over a served tree. **Fix:** reuse the SAME
  `realpathWithin(join(zimDir, f), zimDir)` inside the `findZimFiles()` filter (it realpaths the
  base too, so the legit `content/zim` → data‑disk symlink layout and within‑tree relative links
  still serve); skip escaping/dangling links with a `console.log`, no throw; keep passing the
  in‑tree path to kiwix (unchanged invocation). Test: `test-path-containment.sh` Section C
  unit‑invokes the REAL `findZimFiles()` (extracted + `vm`‑eval'd against an injected temp ROOT,
  reusing the real `realpathWithin`) and asserts an escaping `.zim` (and a dangling one) are
  EXCLUDED while a legit `.zim` and a within‑tree relative symlink are INCLUDED — no kiwix binary,
  no network. Residual (also noted on #101): a `realpathWithin` → later `open` TOCTOU (low
  reachability; a hardened form would open one fd and fstat it).

## Web UI / a11y (#107)

- <a id="hamburger-a11y-107"></a>**A `<div onclick>` (even with `role="button" tabindex="0"`) is
  NOT keyboard‑operable — a `<div>` does not fire on Enter/Space.** The mobile‑nav hamburger was a
  focusable `<div>` but had no `keydown` handler, so a keyboard‑only user on a narrow viewport
  could Tab TO it yet never OPEN the primary nav (the four‑tab menu was unreachable without a
  pointer). **Fix:** use a native `<button type="button">` — focusable + Enter/Space‑activatable
  for free, and it fires the existing `onclick`. Drop the now‑redundant `role`/`tabindex`; keep
  `aria-controls` + `aria-expanded` toggling. **Watch the UA button chrome:** reset it in CSS
  (`appearance:none; border:none; background:none; color:inherit; font:inherit`) on the base
  `.nav-hamburger` rule so the look doesn't regress, and add a theme‑aware `:focus-visible` ring
  (`outline: 2px solid var(--accent)`). Test (nav.spec.ts): assert `tagName==="BUTTON"`, then focus
  the logo → Tab lands on the hamburger → Enter opens (`.mobile-open` + `aria-expanded=true`) →
  Space closes — a `<div>` build fails the very first `tagName` assertion.

## Setup / start.sh serve port (#105)

- <a id="serve-port-105"></a>**Don't let a wrapper pass a hardcoded default that overrides the
  program's own config resolution.** `start.sh serve)` passed `_port="${2:-3000}"` as argv to
  `server.js`, and `server.js` prefers `process.argv[2]` over `VALARK_WEB_PORT` — so
  `./start.sh serve` bound **3000 regardless of a custom `VALARK_WEB_PORT`**, while the bootstrap
  hand‑off printed the `.env` port as the wizard URL → a dead link. **Fix (root cause):** with NO
  explicit port arg, pass **nothing** to `server.js` (let it own the `VALARK_WEB_PORT` (env or
  `.env`) `|| 3000` fallback via an empty bash array `"${_srv_args[@]}"`); an explicit
  `serve <port>` still wins. Derive the port the SAME way ONLY for the printed URL so it always
  agrees with the bound port. Test (`tests/test-serve-port.sh`) stubs `node` at
  `$HOME/.local/node/bin/node` to record its argv + the port it WOULD bind, against an isolated
  `SCRIPT_DIR`/`.env` — asserting env‑var, explicit‑arg, default, and `.env`‑only cases without
  starting a real server.

## Running Playwright from a git worktree (#69)

- <a id="playwright-in-worktree-69"></a>**A parallel worktree has no `tests/screenshots/node_modules`**
  (it's git‑ignored and per‑directory), so `npx playwright test` there fails with
  `Cannot find module '@playwright/test'` while loading `playwright.config.ts`. **Fix:** symlink the
  main checkout's install in — `ln -sfn <main>/tests/screenshots/node_modules
  tests/screenshots/node_modules` — then run `./node_modules/.bin/playwright test <spec>`. Browsers
  live in the shared `~/.cache/ms-playwright`, so no re‑download. **Watch the commit:** the ignore
  rule is `tests/screenshots/node_modules/` (**directory**, trailing slash), which does NOT match a
  *symlink* of that name — `git status` shows it as untracked. Remove the symlink (`rm -f
  tests/screenshots/node_modules`) before committing, and never `git add .` — add the touched files
  explicitly.
- **Drive UI specs against the live `:3001` server and stub the endpoint with `page.route`.** The
  notification spec (`notifications.spec.ts`) intercepts `**/api/status/notifications` so the bell,
  badge, filters, and dismiss‑persist‑across‑reload assertions are deterministic regardless of the
  shared box's real state (route handlers persist across `page.reload()`; localStorage persists
  within the same context). The endpoint's own shape/gating is covered separately by
  `tests/test-notifications.sh`.

## Web UI: `esc()` is a TEXT escape — an HTML *attribute* needs `escAttr()` (#121)

- <a id="esc-not-onclick-safe-121"></a>**`esc()` (textContent→innerHTML) escapes `<>&` but NOT
  quotes.** That has TWO consequences, and the second was originally mis‑documented as "safe":
  - **(1) Inline JS.** A value in a JS‑string‑inside‑an‑attribute like
    `onclick="dismissNotif('${esc(id)}')"` is unprotected — a single quote in `id` breaks straight
    out of the JS string. **Never interpolate data into inline JS.**
  - **(2) Any HTML attribute — the subtle one.** Even the "safe" delegated pattern
    `data-id="${esc(id)}"` is **still an XSS vector**: `esc()` leaves `"` intact, so a value like
    `x" onmouseover="…"` breaks OUT of the double‑quoted attribute and injects a **real
    event‑handler attribute (executable script) with NO `<>` needed** — it fires on hover, no click
    required. The delegated handler reading via `getAttribute` is injection‑safe *for the read*, but
    does nothing for the *render*. Moving an id from `onclick` to `data-id` fixes (1) but NOT (2).
- **Rule:** pick the escape by CONTEXT. `esc()` only for text between tags; **`escAttr()`** (escapes
  `& < > " '`) for anything interpolated into an attribute value; better still, set it with
  `element.setAttribute` / `element.dataset` so no value ever touches an HTML parser. Do **not** claim
  a value "can't become executable script" unless it truly cannot break its attribute.
- **Accepted patterns in `web-ui/index.html`:** (a) **data‑`*` (via `escAttr`) + a delegated
  handler** — buttons carry `data-id`/`data-act` and a listener on a PERSISTENT parent reads them via
  `getAttribute`; or (b) the file's **`onclick="fn(this)"` idiom** (constant argument, handler reads
  `this.getAttribute(...)`, e.g. `triggerRequestFromEl`/`dlMiniAction`) — again with `escAttr` on any
  interpolated `data-*`. For a panel whose innerHTML is re‑rendered in place (the notif panel), attach
  the delegated listener to the panel ELEMENT, not its children, so it survives the `innerHTML =` swap
  and is GC'd when the panel is removed.
- The notif inbox, dl‑card minis, and the dl‑panel Cancel button are currently safe both because ids
  are server‑constrained (`ev-<hex>`, fixed `cond-*` keys) AND because they now `escAttr` the value —
  don't rely on the first alone. Test it by stubbing an id containing a **double quote + an
  `onmouseover` payload** and asserting the button has no injected handler attribute, `window.__xss`
  stays undefined on hover, AND dismiss still works (`notifications.spec.ts`).

## Catalog: an HTTP‑200 but ENTRY‑LESS feed is NOT "complete" (#95)

- <a id="catalog-empty-feed-95"></a>**A completeness signal built only on exceptions misses the
  200/empty case.** `kiwix_catalog.py` marked a language failed only when its fetch/parse *raised*
  (timeout/429/non‑200/truncated). A well‑formed HTTP‑200 feed with **zero entries** for a requested
  language parsed to 0 rows and counted as *complete* → `catalog_refresh_zim` would atomically
  replace a fuller multi‑language cache with the entry‑less subset and silently DROP that language
  (unlike the exception path, it did not self‑preserve). **Fix:** treat **0 rows for a requested
  language as INCOMPLETE** (`return 2`), preserving #57's invariant (a partial fetch never replaces a
  fuller cache) and the bootstrap exception (stdout still carries whatever rows fetched, so a
  cache‑less first boot bootstraps). Count rows per language with `before = len(rows)` around
  `parse()` — this fires on a genuinely empty feed but NOT on cross‑language duplicate URLs (dedup is
  at stdout, so `parse()` still appends). Offline test: inject a `<feed/>` with no `<entry>` via a
  fixture and assert the prior fuller cache stays byte‑identical (`tests/test-catalog-cache.sh`).

## Structural test asserts must skip the comment line (#96)

- <a id="grep-operative-not-comment-96"></a>**`grep -q '8>&-'` over a function body matches the
  explanatory `# 8>&- : …` comment too — so the assertion passes even if the OPERATIVE redirect is
  deleted (vacuous).** When a structural test asserts a token that also appears in a nearby comment,
  either **strip comment lines first** (`grep -v '^[[:space:]]*#'`) or **anchor to the operative
  line** (`grep 'setsid.*8>&-'` / `grep 'timeout .*bash .*8>&-'`). Prove non‑vacuousness by mutating
  the source to drop the operative token while keeping the comment: the old bare grep still passes,
  the fixed one fails. And back a structural assertion with a **functional** one where you can —
  `test-loop-lock.sh` §6/§6b drive the REAL `_va_start_web`/`ensure_services` spawns (fake long‑lived
  daemon, hold `loop.lock` on fd 8 like `run_locked`, then assert a fresh `flock -n` acquires it) so
  an fd‑8 leak into a detached daemon fails the test regardless of source formatting.


## A skip guard must not switch itself off in CI (#255, #286)

**Symptom:** a validator that needs `python3` or `node` started with
`command -v python3 || { echo SKIP; exit 0; }` (the same for git, flock, openssl, file, zstd …).
That is right on a dev box without the tool, but if CI ever lacks it the check exits 0 and the
gate goes quietly green with nothing tested.

**Fix:** guard with `tests/lib/require-cmd.sh`: `require_python3 "<what>"`,
`require_cmd <cmd> "<what>"`, or `[ -n "$NODE" ] || missing_cmd node "<what>"` for a runtime you
resolved yourself. Locally these skip; when `CI` is set (anything but empty / false / 0 / no / off,
any case) they exit 1. A per-case skip puts `ci_is_set` in code (a comment naming it does not
count) on the `SKIP:` line or the one before: `if ci_is_set; then fail …; else echo "SKIP: …"; fi`.
A skip that is right in CI too (no tools mirror on a fresh checkout) carries a
`# ci-skip-ok: <why>` comment with a non-empty reason on the line before, and is allowed only in a
test listed in `SKIP_OK_FILES` in `tests/test-require-cmd.sh` (today just `test-tool-arch.sh`), so
a new one is a reviewed diff. A runtime CI can provide is pinned in CI instead: `ci.yml` pins
CPython 3.12 (`actions/setup-python`) so test-cad-agent.sh's cp312 case fails there rather than
skipping (#315). `tests/test-require-cmd.sh` runs every guarded test with that command removed from
PATH and lints every `echo "SKIP:` / `printf 'SKIP` / `|| exit 0` / `|| { …; exit 0; }` line plus
every test that calls python3 without `require_python3`, so a new bare guard fails CI. Heredoc
bodies (a stub script the test writes) are not linted: their `|| exit 0` doesn't skip the test.
The same goes for PyYAML: `ci.yml` installs a pinned one, and test-ci-artifacts.sh's full YAML parse
fails under CI without it. **The lint is a speed bump, not proof:** it matches text, so any code line
that mentions `ci_is_set` on or just before a skip satisfies it, whether or not that code actually
fails under CI. Reviewers still read the branch.

<a id="browser-runner-failure-evidence"></a>
## Browser runner failure evidence

**Symptom (2026-10-23):** `tests/run-all.sh` could report green after Playwright
failed before executing tests, or exited nonzero alongside an otherwise passing JSON report.
The runner discarded the process status; the converter ignored top-level `errors`.
Missing, malformed, and empty JSON could therefore remove the browser tier from the gate.

**Rule:** preserve process failure as its own common-schema case, require a usable report
with test cases, and convert global collection/teardown errors into failed cases too.
Remove the prior hidden JSON before launching so stale evidence cannot rescue a new run.
`tests/results/playwright.log` retains startup diagnostics; the raw reporter JSON remains
available until the next browser run. Explicitly skipped browser runs remain opt-in skips;
these checks do not prove coverage of unexecuted browser or hardware cases.

**Evidence:** `bash tests/test-playwright-runner.sh` drives the actual runner and converters
with offline stubs, covering missing/malformed/empty reports, global errors, a nonzero
process with passing JSON, failed cases with exit zero, a successful run, and stale JSON.
It fails against the pre-fix runner/converter and passes after the fix. The existing
`bash tests/test-runner-exit.sh` still checks the separate node-free failure path.

## VM provisioning must finish

<a id="vm-provisioning-must-finish"></a>
**Passing early steps do not prove a VM installation finished.** On 2026-10-23,
`tests/test-vm-provision-exit.sh` reproduced a false green: a stub provisioner
emitted one passing STEP then returned 124, but the original harness reported
three passes and zero failures. `tests/vm/run.sh` had discarded the process exit
status and accepted any STEP output. It now requires exit zero and the final
`### provision done` marker, in addition to the existing per-step results.
The offline regression covers no output, timeout, partial output with exit zero,
a failed exit despite the marker, an explicit failed step, and complete success.
All six cases pass after the fix. Completion verifies the provisioner's checks;
it does not imply browser rendering, reboot persistence, or populated-mirror
coverage. See issue #141.

## Library hero on phone screens

<a id="library-hero-on-phone-screens"></a>
The live Library's Wikipedia action can be longer than a phone's content width.
On 2026-10-23, a 390px viewport produced a 501px document: the hero kept its text
and non-wrapping action in one flex row. Stack the banner and allow action text
to wrap below 640px; keep Library tabs scrollable within their own strip.
`library-responsive.spec.ts` supplies an empty-library API response and checks
action bounds, document width, and Downloads navigation at 320/390/768/1440px.
The two phone cases failed before the fix. Do not hide page overflow to mask an
unreachable action. The API/SSE layer can replace the view after visibility is
asserted; poll the complete bounding-box condition rather than assuming a later
one-shot `boundingBox()` cannot return null. The full suite reproduced that
detachment at 768px even though the layout was valid. See issue #143.


<a id="notification-arrival-while-open"></a>
## Notification response after opening the inbox

**Symptom (2026-10-23):** opening the inbox before its first response arrived
showed all notifications but left the unread badge visible. `openNotifPanel()`
marked only the then-empty active set seen; the later `syncNotifUI()` rendered the
response without applying the same policy.

**Fix:** when a response refreshes an open, mounted inbox, mark its active set seen
before updating the bell. Preserve the existing opening policy and localStorage
persistence. A response arriving after the user closes the inbox must remain unread.
This does not add server-side or cross-device read state.

**Regression evidence:** `notifications.spec.ts` holds the initial intercepted response
behind a promise, opens the empty inbox, then releases the response. The open-inbox
case fails before the fix (badge remains visible) and passes afterward; a second
case closes the inbox before release and proves its three notifications stay unread.
The full notification spec passes all 12 tests, including dismissal persistence and
attribute-injection defenses. Use controlled response ordering, not extra sleeps or
retries, to test this race.


<a id="ci-visuals"></a>
## CI visuals: what GitHub renders, and the workflow_run trap (#487)

- **Job summary and PR comments:** mermaid blocks (`pie`, `xychart-beta`) are recognised server
  side (`data-type="mermaid"` in the comment's `body_html`) and drawn by the browser. `data:` images
  are sanitised and repo-relative images do not resolve in a summary, so SVG/PNG go out as artifacts
  (and PNG in release notes), never inline in the summary. Mermaid x-axis labels must be plain
  `[A-Za-z0-9 ._-]` strings (`mm_label`), or the chart fails to parse.
- **`workflow_run` only starts from the default branch.** `ci-comment.yml` cannot fire on the PR that
  adds or changes it; it works only once released to `main`. Changes to it cannot be proven on their
  own PR: test the renderer (`visuals.py comment`) offline and post one comment by hand to check
  rendering.
- **An artifact from a PR is untrusted input.** The commenting workflow reads only `stats.json` and
  re-validates every field through `visuals.py comment`; it never posts the artifact's own `comment.md`
  and never checks out PR code. Keep it that way.
- **History cache:** only a push to `dev` saves `.ci-history`; PRs restore it read-only, so a PR cannot
  rewrite dev's trend. The cache can expire, in which case the trend simply starts over.
- **Secret scan:** do not put `http://<bare-word>` in test fixtures (`evil` tripped `test-secrets.sh`);
  use `https://example.com/...`.

## Agent-session lessons: server, deploy and path traps

Distilled from the Nov-Dec session; one rule each, evidence in parentheses.

- **Answer `/api/health` right after listening.** Library scans, kiwix discovery and catalogue builds run in the
  background; show a "starting" state (503 page, status `state: starting`) instead of blocking. A 45 s blocked start
  looked dead to supervisors and QA (#474/#475, health now ~4.5 s).
- **`/api/archive/<dir>` directory tars stream the whole archive and ignore Range.** Never probe them with Range or
  point QA/crawlers at them; use the per-file route (a QA agent pulled a 384 MB archive by accident).
- **Anything that picks "the smallest .gguf" must skip companions:** `mmproj-*`, embedding, reranker, `ggml-vocab-*`
  and non-first split parts. A vision projector bundled with Qwen4 (#432) became the "smallest chat model" and Ask ran
  it (#468). Prefer keeping projectors out of `models/llm`, and report "no usable chat model" over running a wrong one.
- **A "swap into place" must check every step.** Unchecked `mkdir`/`find`/`mv` made a failed swap print "mirrored"
  (#462); a failed clone left an INSTALL-hint dir that blocked every later clone and made the tool read "Install guide
  only" (#436).
- **Data dir symlinks:** serving uses realpath containment, so resolve the allowed roots through their symlinks too.
  A mirror `tools` link pointing at an overlay instead of the library made every software download 404 after 0.1.50
  (`/api/archive/tools` 404, wrong package count). Sweeps/prunes must `lstat` and never follow a symlink out of
  `--dest` (#227, #182).
- **`@`, `%`, `:` and `,` in a path break builds and container mounts.** Don't build or bind-mount from a path with `@`
  (NAS volume trees such as `<volume>/@apps`) or from a GVFS/SMB mount (ngircd's build failed on `@`; `docker -v`
  rejects `:`/`,`). Mount state at a plain path and point env paths there; see [ARM64-NAS](../ARM64-NAS.md).
- **The Lounge crashes on Node 24** (offline changelog fetch, then a `p-cancelable` crash). Run it on the mirrored
  Node 22.
- **Supervise and order services; test with a real reboot.** An `ExecStartPost` background child dies with its unit:
  use a separate service plus timer. Order units after the storage volume and network target and avoid
  `multi-user.target` ordering cycles; after any deploy change, reboot once and confirm every unit and collector returns.
- **Never run SQLite or a test server over an SMB/network mount; never two collectors on one store.** A server walking a
  network tree stalled and rendered blank pages; writing an export line by line to SMB stalled for hours (build locally,
  copy in bulk). A collector grew to 1.25 GB in 12 days: cap its memory or restart it on a schedule, and add a periodic
  self-check.
- **Commissioning on a "grandfathered" library answers "already set up".** In Passworded mode with anonymous reads off,
  ZIMs showed "Sign in to view this Val Ark"; the neighbour-facing goal is anonymous reads of content/apps/models with
  admin-only changes (#473, `VALARK_REQUESTS=admin`).

## Agent files that never loaded

<a id="agents-md-shadowed"></a>

- **Symptom:** sessions broke rules that were written down (host values, the package cooldown, local Playwright runs), and
  no skill was ever offered. **Cause:** when a repo has a `CLAUDE.md`, Claude Code reads only that and skips every
  `AGENTS.md`, root and nested; and it looks for skills only at `.claude/skills/<name>/SKILL.md`. Ours were
  `.agents/skills/<name>.md`, and a sentence telling the agent to "also read AGENTS.md" is only a suggestion. **Fix:** one
  root `AGENTS.md`, no `CLAUDE.md` anywhere, skills in the standard format linked from `.claude/skills/`.
  `tests/test-agent-files.sh` guards it. **Check it for real** by asking a fresh session, with no tools, whether its context
  holds the rule: `claude -p "Without using tools: does your context contain ...?" < /dev/null`.
- **Line numbers in a code map rot at once.** 81 of the 86 in `web-ui/AGENTS.md` were off, by 844 lines at the median. Name
  the function and let the reader grep.

## Origins and ports: the library's own address (#327)

- **Cookies are not isolated by port; origins are.** `http://<ark>:3090` (the library) is a different
  origin from `http://<ark>:3000` (the UI), so its scripts can't read the UI's DOM or `localStorage`,
  but the browser still sends the UI's `varksid` cookie to both, and a request from one port to the
  other is *same-site*, so `SameSite=Strict` would not stop it either. That is why `/api/*` checks
  `Origin` / `Sec-Fetch-Site` on every method (`apiCrossOriginRefused` in `scripts/server.js`), not only
  on POSTs. A page on the other port can also *set* a `varksid` with a longer `Path`, which the browser
  sends first; `sessionTokens()` tries every value so it can't shadow the real one.
- **Don't name the new port `VALARK_KIWIX_PORT`.** That is kiwix-serve's internal loopback port (8888),
  used by tests and the loop's `fuser -k 8888/tcp`. The public library ports are
  `VALARK_KIWIX_WEB_PORT` (3090) and `VALARK_KIWIX_HTTPS_PORT` (8493).
- **A `sandbox` CSP on `/kiwix/content/` breaks the real reader.** kiwix-serve's viewer reads its article
  frame (`contentDocument`); without `allow-same-origin` the frame is opaque and the viewer shows nothing
  (checked with kiwix-tools 3.7.0 and a real ZIM). The isolation is the origin, not a sandbox.
- **CSP `frame-ancestors` can't name an IPv6 literal**, so over `http://[addr]:3000` the in-page library
  frame is blocked; the "Open" link still works. Host names and IPv4 are listed per request from the
  `Host` header (`kiwixFrameAncestors`).
- **Test servers: the library listener binds only when kiwix is enabled.** Every server started with
  `VALARK_DISABLE_KIWIX=1` (CI, Playwright's 3001 server) binds no library port, and its `/kiwix/`
  answers the 503 "not available" page instead of a redirect. A test that enables kiwix must pass
  `VALARK_KIWIX_WEB_PORT` / `VALARK_KIWIX_HTTPS_PORT` from `free_port`, or it fights over 3090/8493.
- **A small test ZIM is under the server's 1 MB floor**, so `findZimFiles` skips it. Start kiwix-serve
  yourself on `VALARK_KIWIX_PORT` with `--urlRootLocation /kiwix` and let the server adopt it
  (`tests/test-kiwix-origin.sh` section 7, `tests/screenshots/specs/kiwix-origin.spec.ts`).
