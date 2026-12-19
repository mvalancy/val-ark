<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../docs/img/popup/tests-dark.svg">
  <img src="../docs/img/popup/tests-light.svg" width="100%" alt="Pop-up book scene: Proving it works. Validators, browser tests and fresh-VM installs, in one offline report.">
</picture>

# Val Ark — Test Library

One command runs every suite and produces a single **self-contained, offline HTML
report** you can host anywhere (no internet, no CDN — the same ethos as Val Ark):

```bash
tests/run-all.sh
# -> tests/results/report.html
# host it: (cd tests/results && python3 -m http.server 8099) -> http://<host>:8099/report.html
```

Every suite writes a small JSON file to `tests/results/` in one **common schema**,
and `tests/report/generate.mjs` renders them into the dashboard. That's the whole
contract — add a suite by emitting a matching JSON file.

## Suites

| Suite | What it checks | Where |
|-------|----------------|-------|
| **Bash validators** | host deps, model inventory, TLS/local-CA, tool scripts, upstream mirror URLs, grid-down essentials, source fallbacks for platforms with no upstream build (test-source-fallbacks), the standalone mirrors (release / APT server stack / git bundles / Lastbook, all against local fixtures), pop-up doc art, port hygiene, **internal doc-link integrity**, **secret/host-leak scan** | `tests/test-*.sh` |
| **Playwright** | web UI, server API + SSE, install icons, dynamic UI exercise, health, metrics, notifications, packages, nav, mirror-job UI, responsive library, attribute-escaping sweep, Ask card persistence, the library's own origin (14 specs; hundreds of tests, parametrized over the catalog) | `tests/screenshots/specs/*.spec.ts` |
| **Community services e2e** | chat/mail/forum/paste status + `/app/<id>/` proxy frames, against a live Ark | `tests/services/run.sh` |
| **Fresh-VM setup** | real setup + web-UI/API smoke on clean Ubuntu 22.04 / 24.04 / 26.04 | `tests/vm/{run,provision}.sh` |

```mermaid
graph TD
    R[tests/run-all.sh] --> V[Bash validators]
    R --> P[Playwright]
    R --> S[Community services e2e]
    R --> M[Fresh-VM setup matrix]
    V --> J[(tests/results/*.json)]
    P --> J
    S --> J
    M --> J
    J --> H[report/generate.mjs -> report.html]
```

## Running

```bash
# Everything the machine can do (Playwright always; services e2e if an Ark answers)
tests/run-all.sh

# Point the services e2e at a specific Ark (LAN or tailnet)
VALARK_URL=http://<ark-host>:3000 tests/run-all.sh

# Also run the fresh-VM matrix (slow — boots real VMs via multipass + KVM)
VALARK_RUN_VM=1 tests/run-all.sh
VALARK_VM_VERSIONS="24.04" VALARK_RUN_VM=1 tests/run-all.sh   # one version

# Skip the browser suite
VALARK_NO_PLAYWRIGHT=1 tests/run-all.sh
```

Individual suites (each writes its own result file + runs standalone):

```bash
cd tests/screenshots && npx playwright test            # browser suite
VALARK_URL=http://127.0.0.1:3000 tests/services/run.sh
VALARK_VM_VERSIONS="22.04 24.04 26.04" tests/vm/run.sh
node tests/report/generate.mjs                          # (re)render report from results/
```

## The visual pipeline (CI results as pictures)

CI does not just go red or green. Every run turns the same `tests/results/*.json` into images:

<img src="../docs/img/ci/scoreboard.svg" width="100%" alt="CI scoreboard card: 3 failing, 768 passed, 3 skipped across 8 suites in 3m32s, with a pass-rate ring and a trend sparkline.">

<img src="../docs/img/ci/suites.svg" width="100%" alt="Per-suite heat strip: each suite's pass/fail/skip split and a duration bar, failing suites first.">

(Samples rendered from `tests/fixtures/ci-visuals/`; `trend.svg` and `failures.svg` sit beside them in `docs/img/ci/`.)

```mermaid
graph LR
    A[tests/results/*.json] --> B[report/visuals.py render]
    H[(cached pass-rate history)] --> B
    B --> C[SVG: scoreboard / suites / trend / failures]
    B --> D[summary.md with mermaid]
    B --> E[stats.json]
    C --> F[report/rasterize.mjs -> PNG]
    D --> G[Job summary tab]
    C --> I[artifact: valark-ci-visuals]
    E --> I
    I --> J[ci-comment.yml: sticky PR comment]
    I --> K[release.yml: Release assets + notes]
```

| Where | What you see | How |
|-------|--------------|-----|
| **Job summary** (Actions run page) | Mermaid pie of outcomes, bar chart of the slowest suites, pass-rate line across recent runs, failure table, suite table with block bars | `visuals.py` writes `summary.md`; `ci.yml` appends it to `$GITHUB_STEP_SUMMARY`. Mermaid renders natively, so nothing is hosted. (GitHub strips `data:` images and does not resolve repo-relative images in summaries, so the SVGs are linked as artifacts instead.) |
| **Artifacts** | `valark-ci-visuals` (SVG + PNG + markdown + `stats.json`), `valark-test-report` (the offline HTML report), `valark-playwright-screenshots` (failure screenshots/traces, only on a red run) | `upload-artifact` steps in `ci.yml` |
| **PR comment** | One sticky comment, edited in place each run: headline, mermaid pie + trend, failures, collapsible suite table | `ci-comment.yml` (a `workflow_run` workflow) |
| **Release** | The scoreboard PNG in the release notes, plus the SVG/PNG images and the offline HTML report as release assets | `release.yml` finds the newest green CI run on the tag's ancestry |

The trend needs history: a push to `dev` saves a small rolling `history.json` in the Actions cache,
and later runs (PRs included) restore it read-only. PR runs show "dev's recent runs plus this one" but
never write the history.

**Why the comment is a separate workflow.** `ci.yml` runs on `pull_request` with a read-only token so
PR code (a stranger's fork included) cannot write to the repo. A comment needs `pull-requests: write`,
so `ci-comment.yml` runs from the default branch after CI finishes and only consumes the artifact: it
never checks out or executes PR code, reads nothing but `stats.json`, and `visuals.py comment`
rebuilds every number and string (bounded, cleaned, escaped) before posting. The PR number comes
from the API for the run's head SHA, never from the artifact. GitHub starts `workflow_run`
workflows only from the default branch, so the comment appears once this has been released to `main`.

Render locally from any results dir (no dependencies beyond python3):

```bash
python3 tests/report/visuals.py render --results tests/results --out /tmp/visuals \
  --history tests/fixtures/ci-visuals/history.json --label "local run"
UPDATE=1 tests/test-ci-visuals.sh   # refresh the docs/img/ci samples after changing the renderer
```

`tests/test-ci-visuals.sh` proves, offline, that the SVGs are well-formed with a title, no script or
external reference, that hostile case names cannot break them, and that the workflows still wire it all.

## Layout

```
tests/
  run-all.sh              # orchestrator -> runs suites + renders the report
  test-*.sh               # bash validators
  lib/results.sh          # shared: results_init / results_case / results_run / results_finish
  lib/ports.sh            # free_port / stop_pids / trap_signals for local fixture servers
  lib/md_link_check.py    # internal doc-link + anchor checker (test-doc-links.sh)
  lib/package_age.py      # 48h package-age check + package-age-allowlist.txt (test-package-age.sh)
  lib/secret_scan.py      # secret / host-leak scan (+ secrets-allowlist.txt) (test-secrets.sh)
  lib/port_hygiene.py     # hard-coded port checks (test-port-hygiene.sh)
  lib/require-cmd.sh      # require_cmd / require_python3 / missing_cmd / ci_is_set: skip locally, fail under CI (#255, #286)
  fixtures/lastbook/      # offline Lastbook manifests for test-lastbook.sh
  services/run.sh         # community-services e2e (target = VALARK_URL)
  vm/run.sh, provision.sh # fresh-Ubuntu setup matrix (multipass); provisioner runs inside the VM
  report/generate.mjs     # results/*.json -> self-contained report.html
  report/from-playwright.mjs   # Playwright JSON -> common schema
  report/visuals.py       # results -> storybook SVGs + job-summary / PR-comment markdown (python3 stdlib)
  report/rasterize.mjs    # SVG -> PNG via the Playwright Chromium (fail-soft)
  fixtures/ci-visuals/    # offline results + history for test-ci-visuals.sh
  screenshots/specs/      # Playwright specs
  results/                # generated (git-ignored): per-suite JSON + report.html
```

## Common result schema

```json
{
  "suite": "services-e2e",
  "title": "Community services (e2e @ http://<ark-host>:3000)",
  "generated": "2026-07-12 03:58:23 UTC",
  "summary": { "passed": 8, "failed": 0, "skipped": 1, "durationMs": 0 },
  "cases": [ { "name": "forum: /app/forum/ frame reachable", "status": "passed", "durationMs": 0, "detail": "" } ]
}
```

`status` is one of `passed | failed | skipped`. Bash suites produce it via
`tests/lib/results.sh`; Playwright via `tests/report/from-playwright.mjs`.

## Notes

- **Playwright source of truth:** `web-ui.spec.ts` `TOOL_IDS` lists every mirrored
  tool — each must have a card, detail page, icon/logo, and a `scripts/tools/<id>.sh`.
  `install-icons.spec.ts` cross-checks the scripts ↔ `server.js VALID_TOOL_TARGETS`.
- **Test server:** `playwright.config.ts` starts `scripts/server.js` on port **3001**
  (reused if already running). Production defaults to `VALARK_WEB_PORT` (3000).
- **File + server modes:** web-UI tests pass both as a static `file://` page and
  API-connected through the test server — the offline-first, online-optional design.
- **Requirements:** `node` (bundled/mirrored is fine); Playwright deps
  (`cd tests/screenshots && npm install`); and for the VM matrix, `multipass` + KVM.

---

[Back to Project Root](../README.md) · [Architecture](../docs/ARCHITECTURE.md) · [Playwright Config](screenshots/playwright.config.ts)
