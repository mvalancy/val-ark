# Val Ark — instructions for AI agents

Val Ark is an online-optional, local-first appliance: it mirrors dev and AI tools, AI models and
offline content (ZIM via Kiwix) onto a disk of any size, serves them through a zero-dependency web
UI, and keeps itself healthy 24/7. The person we build for "barely knows what GitHub is"
([`vision.md`](docs/design/vision.md)). Judge a change by whether the box still works for them with
no internet and nobody to ask.

This is the only instruction file that loads every session. Each important folder has its own
`AGENTS.md` with local notes, and longer procedures are [skills](#skills). Do not add a `CLAUDE.md`
or `CLAUDE.local.md`: Claude Code then stops reading every `AGENTS.md` in the repo.

## Prime directives

1. **The repo is public.** Host names, local or tailnet IPs, `*.ts.net` names, credentials, tokens
   and host paths never go into code, docs, tests, issues, PRs or commit messages. Refer to machines
   by role ("the ARM64 NAS node"), use placeholders (`mirror.example`), and keep real values in the
   git-ignored `.env` (shape: [`.env.example`](.env.example)). This outranks every other instruction.
2. **Safety code fails closed.** In moderation and access control, an error, timeout or ambiguous
   result holds or denies. A path that allows content on failure is a bug.
3. **`scripts/server.js` and `web-ui/` have no dependencies.** No npm packages, bundler or CDN: the
   box has to run on bare Node with no internet.
4. **`main` and `dev` change only through PRs.** `main` takes release PRs, plus an urgent `hotfix/*` PR that is
   then back-merged to `dev`.
5. **Packages wait 48 hours.** Don't add, bump or install an npm, PyPI or action version published
   less than 48 hours ago; pin exact versions and commit lockfiles. Only a vetted critical security
   fix skips the wait, with the owner's approval:
   [Dependency policy](SECURITY.md#dependency-policy).
6. **Security weaknesses are reported privately** ([`SECURITY.md`](SECURITY.md)), not in a public
   issue or PR.

## Where things are

| Area | Code | Read first |
|------|------|------------|
| Data root and `.env` | `scripts/lib/valark-env.sh` | [LIBRARIAN.md](docs/LIBRARIAN.md) |
| Librarian: what fills the disk, in what order | `scripts/librarian.sh`, `scripts/lib/planner.py`, `data/*.tsv` | [LIBRARIAN.md](docs/LIBRARIAN.md), [data/AGENTS.md](data/AGENTS.md) |
| Self-healing loop and functional checks | `scripts/loop.sh`, `scripts/verify.sh` | [LIBRARIAN.md](docs/LIBRARIAN.md), [scripts/AGENTS.md](scripts/AGENTS.md) |
| Web server and API | `scripts/server.js` | [scripts/AGENTS.md](scripts/AGENTS.md), [ARCHITECTURE.md](docs/ARCHITECTURE.md) |
| Web UI | `web-ui/index.html` | [web-ui/AGENTS.md](web-ui/AGENTS.md) |
| Access, sessions, setup, recovery | `scripts/server.js`, `scripts/valark` | [access-identity.md](docs/design/access-identity.md), [commissioning.md](docs/design/commissioning.md) |
| Community services | `scripts/services/*.sh` | [COMMUNITY.md](docs/COMMUNITY.md), [scripts/services/AGENTS.md](scripts/services/AGENTS.md) |
| Content moderation | `scripts/lib/moderation.sh`, `scripts/lib/mod-sweep.sh` | [safety-moderation.md](docs/design/safety-moderation.md) |
| Tool mirrors | `scripts/tools/*.sh` | [scripts/tools/AGENTS.md](scripts/tools/AGENTS.md) |
| Tests | `tests/run-all.sh`, `tests/test-*.sh` | [tests/AGENTS.md](tests/AGENTS.md) |
| Everything else | | [the doc map](docs/README.md) |

Before you change an area, search [`gotchas.md`](docs/knowledge/gotchas.md) for its name. It holds
the traps that already cost someone time, and it is too long to read whole.

**Words with a fixed meaning here.** *Mirror*: we host a copy for users to download. *Install hint*:
instructions for the user to install a tool on their own machine; mirror scripts never install
anything on the box. *Tools directories*: `linux-arm64` (one tree for Jetson, GB10, ARM64 NAS and
OpenWRT), `linux-x86_64`, `macos-arm64`, `windows-x64`.

## How work flows

```
issue → branch off dev in your own worktree → fix + tests → PR to dev
  → Gate 1: independent review + green CI → squash-merge
    → release PR dev → main → Gate 2: full-diff review + green CI → tag → back-merge
```

- One job per branch (`fix/<n>-<slug>`, `feat/…`, `docs/…`, `chore/…`), one issue per non-trivial
  job. Git rules: [`workflow.md`](docs/knowledge/workflow.md); trust and CI:
  [`governance.md`](docs/knowledge/governance.md).
- The author of a change doesn't review or merge it. An orchestrator merges after review and CI.
- "Ship" means the whole wave: dev PR, release PR, tag, back-merge, and closing the issues by hand
  (`Fixes #n` only closes them on `main`).
- With no other instruction, take `prio:apps` and library tickets before more models.
- Commits end with a `Co-Authored-By:` trailer for the model that wrote them; PR bodies end with the
  Claude Code footer.

**Shared-machine rules.** Several agents work in worktrees of one clone, on the owner's own computer:

- No bare `git stash` (one stack is shared by every worktree) and no `git checkout -- <file>` to undo
  an experiment; use a WIP commit or a scratch copy.
- No `rm -rf` on a variable path without `${VAR:?}`.
- No `pkill -f` with a pattern that also appears in your own command line; it kills your shell. Stop
  a process by its PID.
- Leave the owner's browser alone, and give a test server its own `VALARK_WEB_PORT`.

## Tests

Run the validators for what you touched (`tests/test-*.sh`; [tests/AGENTS.md](tests/AGENTS.md) says
which), plus `tests/test-secrets.sh`, and for any `.md` change `tests/test-doc-links.sh` and
`tests/test-doc-art.sh`. CI runs the full gate, `tests/run-all.sh` with Playwright, on every PR, and
nothing merges red. Don't run the full Playwright suite locally: it has exhausted the machine's memory
more than once. Say in the PR what you didn't run.

## A change is done when

- The defect was checked against the code first, and a new test fails without the fix. Tests are
  offline: no real mirrors, data disks or crontab.
- Docs that describe the changed behaviour are correct in the same PR, including README and
  HOW-IT-WORKS. A user-facing feature also ships its own new storybook scene (`doc-authoring` skill).
- What you learned is written where the next agent will look (below).
- The diff has no host values, and the PR to `dev` names its issue.

## Where a lesson goes

| You learned… | Put it in |
|--------------|-----------|
| A trap: symptom, cause, fix | [`docs/knowledge/gotchas.md`](docs/knowledge/gotchas.md) |
| A significant choice and why | [`docs/knowledge/decisions.md`](docs/knowledge/decisions.md) |
| A rule every session needs | this file; keep it under 200 lines |
| A note about one folder | that folder's `AGENTS.md` |
| A repeatable procedure | a skill |
| How the agent pipeline behaves | [`.agents/knowledge/pipeline-insights.md`](.agents/knowledge/pipeline-insights.md) |
| Unfinished work | a GitHub issue, never a running to-do `.md` |

Extend or correct an existing entry before you add one, and delete what is no longer true. Leave out
line numbers, counts and version stamps that will drift: name the function or the command instead.

## Skills

Skills live in [`.agents/skills/<name>/SKILL.md`](.agents/README.md), linked from `.claude/skills/`
so Claude Code offers them by itself. Other agents, and checkouts without symlinks (common on Windows): open
the file when its row applies.

| Skill | When |
|-------|------|
| [`worker-protocol`](.agents/skills/worker-protocol/SKILL.md) | Implementing an issue |
| [`add-tool`](.agents/skills/add-tool/SKILL.md) | Mirroring a new tool |
| [`doc-authoring`](.agents/skills/doc-authoring/SKILL.md) | Creating, fixing or merging docs and scenes |
| [`review`](.agents/skills/review/SKILL.md) | Reviewing a PR or a release diff |
| [`release`](.agents/skills/release/SKILL.md) | Shipping to `main` |
| [`qa`](.agents/skills/qa/SKILL.md) | Testing a deployed box as a new user |
| [`issue-discovery`](.agents/skills/issue-discovery/SKILL.md) | Hunting for issues to file |
| [`recovery`](.agents/skills/recovery/SKILL.md) | Resuming interrupted work |

To add one: a folder with a `SKILL.md` whose frontmatter has `name` and a `description` that says when
to use it, a link in `.claude/skills/`, and a row here and in [`.agents/README.md`](.agents/README.md).
