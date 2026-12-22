---
name: doc-authoring
description: Create, clean up or merge Val Ark docs and their animated storybook scenes. Use when adding, renaming, splitting or deleting any .md, fixing stale docs, or shipping a user-facing feature that needs a scene.
---

# Skill: doc-authoring — create, clean up and consolidate Val Ark docs

The one guide for writing docs here. [`docs/README.md`](../../../docs/README.md) is the canonical
**map** of what exists; this skill is the **procedure** for changing it. Do not start a second
guide elsewhere: extend this file.

## When to use

- You are adding a feature a user or operator can see (it needs a doc update and an animated scene).
- You are adding, renaming, splitting or deleting any tracked `.md`.
- You found a doc that is stale, wrong, duplicated or orphaned.
- A task says "clean up the docs" or "merge these files".

## A. Creating a doc

### 1. Does it need a new file at all?

Default to **extending** an existing doc. A new file is warranted only when the topic has its own
reader and its own lifespan, and no existing doc is its natural owner. Use the **owner table** in
[`docs/AGENTS.md`](../../../docs/AGENTS.md#canonical-source--edit-the-owner-link-everywhere-else):
one fact, one home; every other doc links to it and never restates it.

| You have… | It lives in | Notes |
|-----------|-------------|-------|
| A guide or reference for operators/users | `docs/<TOPIC>.md` (UPPER-CASE, one word or hyphenated) | Gets a pop-up header scene and a `DOC_TREE` node. |
| Product/architecture design (scope-first) | `docs/design/<slug>.md` (lower-case) | Listed in `docs/design/README.md`. |
| A footgun that cost time (symptom, cause, fix) | `docs/knowledge/gotchas.md` | Append under the right area; distinct `<a id>`. |
| An architecturally significant call (context, decision, why) | `docs/knowledge/decisions.md` | Newest first; distinct `<a id>`. |
| A rule every session must follow | the root `AGENTS.md` | Keep it under 200 lines; link out for detail. |
| A reusable agent procedure | `.agents/skills/<verb-noun>/SKILL.md` | Row in `.agents/README.md`. |
| An insight about running the pipeline | `.agents/knowledge/` | |
| Local operating notes for a folder | `<dir>/AGENTS.md` (agents) and/or `<dir>/README.md` (people) | Only for a folder with real conventions. |
| A fact about a feature that has a canonical owner | the owner doc | Never a new file. |
| Host names, IPs, credentials, host paths | nowhere in git | Git-ignored `.env`; the repo is PUBLIC. |

Naming: `docs/` guides `UPPER-KEBAB.md`; everything else `lower-kebab.md`; skills `verb-noun/SKILL.md`.
Never put a date or version in a filename.

### 2. Shape of a doc

1. A pop-up header `<picture>` (human-facing guides only, see section B).
2. `# Title`, then a **front-of-doc summary**: 1 to 3 sentences saying what the doc is, who it is
   for and what it owns. A reader must know in ten seconds whether to keep reading.
3. Body: task-first headings, concrete commands ("run X, expect Y, if Z then W"), a **Gotchas**
   section when there are traps. Reference docs describe what the code *is*; verify every claim
   (section C).
4. Footer breadcrumb: `↑ [Repo root](...) · [Doc map](...)`, with relative links.

Style: relative links only, ` · ` separators, no emoji, no host names/IPs/creds/host paths, no
restated counts that will drift (link the owner or say "see `scripts/tools/*.sh`").

### 3. Wire it in (same change, or CI fails)

1. Add a row to the matching group in [`docs/README.md`](../../../docs/README.md) (and the per-folder
   table for a new folder). Check with `git ls-files '*.md'`.
2. A human-facing doc also goes into `DOC_TREE` and gets a pop-up scene in
   `scripts/docs/popup_art.py`; then run `python3 scripts/docs/popup_art.py`. Exempt: nested
   `AGENTS.md`, `.github/`, `.agents/` skills, and `data/dev-stack-guides/`.
3. A new skill gets a link in `.claude/skills/`, a row in the root `AGENTS.md` and one in [`.agents/README.md`](../../README.md).
4. Link it from at least one other doc (an orphan is a bug).
5. Run `bash tests/test-doc-links.sh` and `bash tests/test-doc-art.sh`.

## B. The house visual style: the storybook

Docs **explain with pictures**. Every user-facing feature gets a **new-form** animated SVG scene
shipped in the same PR as the feature. Three generators, all stdlib-only and deterministic
(committed output must equal generator output, checked with `--check`). **Never hand-edit a
generated SVG.**

| Kind | Generator | Output | Use |
|------|-----------|--------|-----|
| Pop-up header | `scripts/docs/popup_art.py` (`SCENES`, `DOC_TREE`) | `docs/img/popup/<id>-{light,dark}.svg`, 1200x320 | The opening scene of each human-facing doc. Paper cut-outs unfold from a book spine. |
| Storybook scene | `scripts/docs/story_art.py` (`SCENES`) | `docs/img/story/<id>-{light,dark}.svg`, 1200 wide, height per scene (about 560-600) | One hand-composed scene per feature or idea, in its own **form**. This is what "explain with a picture" means. |
| Flow diagram | `scripts/docs/flow_art.py` (`DIAGRAMS`) | `docs/img/flow/<id>-{light,dark}.svg` | Precise parts-and-arrows: cards, arrows with travelling dots, or a ring for a cycle. Prefer over a mermaid chart for a reader-facing explanation; keep the mermaid in a `<details>` block for the detail. |

### Adding a storybook scene (the common case)

1. **Pick a form nobody used yet.** Run `python3 scripts/docs/story_art.py --list` and read the
   `SCENES` titles and `desc`s in `story_art.py`: landscape, cutaway, frieze, open book, comic strip,
   island map, noticeboard, blueprint, workbench from above, canal lock, vending machine, water
   tower and many more are taken. Choose a real-world object whose mechanics mirror the feature
   (a lock for a gated importer, a tower for an access valve). **Never reuse a form, and never
   clone the previous scene's layout with new labels.**
2. Write `def <id>(t, theme, h)` returning the SVG body for a theme (`t` is the palette dict from
   `THEMES['dark'|'light']`; use its named colours, never new literal colours for ink or sky).
3. Register it in `SCENES`: `chapter`, `title`, `h`, `draw`, `desc`, `used=[docs that embed it]`.
   Add `site_chapter=` only when a static-browse-site page also heads with it (then `used=` lists
   `site:<section>` too and `scripts/lib/static_site.py` must agree; `--check` verifies both).
4. `python3 scripts/docs/story_art.py`, then look at **both** themes in a real browser.
5. Embed it in the doc named in `used=`:

```html
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="img/story/<id>-dark.svg">
  <img src="img/story/<id>-light.svg" width="100%" alt="Storybook scene: <Title>. <desc text>">
</picture>
```

Dark `<source>` first, light `<img>` second, same scene id, non-empty `alt`.

### Conventions the tests enforce (`tests/test-doc-art.sh`)

- **Size:** 1200 px wide viewBox; each SVG at most **40,000 bytes**.
- **Accessibility:** root `<svg role="img">` with `aria-label`, a non-empty `<title>` ("Val Ark: <title>") and `<desc>`. The `desc` is also the alt text: write the **facts the scene shows in words** (names, counts, limits, env vars, endpoints), and check each against the code. A caption is a claim; keep it true.
- **Safety:** no `<script>`, no event-handler attributes, no external `href`/`url()`, no `@import`/`@font-face`. Fonts are the system stacks already in `css()`.
- **Motion:** pure CSS animation (`@keyframes`) plus `offset-path` travellers (class `go`). Every file carries a `prefers-reduced-motion` rule; the **resting state is the finished picture**, so with animation off the scene is complete and only the travellers disappear.
- **Themes:** two files per scene, `-light` and `-dark`, from one draw function and the shared palette. Contrast must read in both.
- **Usage:** each scene is embedded as a light/dark `<picture>` pair in every doc named in `used=`; a doc named there that does not embed it fails. A scene used only by the browse site (`site:` in `used=`) is exempt.
- **Doc tree:** every tracked human-facing doc is on `DOC_TREE`.

Pop-up and flow specifics (the generator docstrings carry the rest): popup scenes are cards on an
open book with a pull-tab, one scene per doc (`SCENES` in `popup_art.py`; `--list` shows where
each is used); flow diagrams declare `zones`, `nodes` (x, y, icon, label, sub, delay) and `edges`.

### Screenshots

Real UI evidence, not art. Never show real host names, IPs, usernames or tokens: capture on a
throwaway or test data root.

- `docs/screenshots/<topic>/` for guides (`web-ui/`, `serving/`, `mirror-honesty/`); regenerate the
  web ones with `scripts/screenshots.sh web` instead of hand-capturing where the script covers them.
- `web-ui/screenshots/<tool>-<n>.png` for a tool's detail page; naming `<name>-1.png`,
  `<name>-2.png` (see the [`add-tool`](../add-tool/SKILL.md) skill).
- Run `python3 scripts/optimize-images.py` after adding PNG/JPEG to `web-ui/screenshots/` or
  `web-ui/logos/` (resizes to 1200 px, compresses; needs Pillow). It does not touch `docs/screenshots/`,
  so keep those under about 1200 px wide and PNG-compressed yourself.
- Prefer a before/after pair with a one-line caption over a gallery. Screenshots go stale: re-take
  them when the UI changes, and don't commit incidental Playwright churn.

## C. Cleaning up (staleness)

A doc is stale when it says something the code no longer does. Look for, and **verify against code
before editing**:

| Smell | How to check |
|-------|--------------|
| Path to a script/file/dir that is gone | `git ls-files <path>`; the repo scan below |
| Removed flag, env var, endpoint, command | `grep -rn "<name>" scripts web-ui data tests`; endpoints in `scripts/server.js` |
| Version number ("as of 0.1.17", "ten diagrams", "12 specs") | compare to the tree (`ls`, `--list`, `git tag`); prefer deleting the number to maintaining it |
| `TODO`/`FIXME`/"coming soon"/"not yet" | does the feature exist now? `git log -S"<feature>" --oneline` |
| Statement of a past plan as current ("currently targets", "missing today") | match to reality, or move to a dated log |
| A "resolved/safe now" claim | re-verify; a wrong "now safe" is worse than none |
| Links | `bash tests/test-doc-links.sh` (internal links and anchors) |

Repo scan for dead path references (run from the repo root; ignore globs and placeholders):

```bash
python3 - <<'EOF'
import re, subprocess, os
files = set(subprocess.check_output(['git','ls-files'], text=True).split())
for md in subprocess.check_output(['git','ls-files','*.md'], text=True).split():
    for p in set(re.findall(r'`((?:scripts|tests|docs|data|web-ui|\.agents|\.github)/[\w./-]+)`', open(md).read())):
        p = p.rstrip('.,:')
        if p not in files and not any(f.startswith(p.rstrip('/') + '/') for f in files):
            print(md, '->', p)
EOF
```

Expect a few false positives (git-ignored output such as `tests/results/`); anything else is stale.

Rules:

- **Fix, don't annotate.** Correct the sentence to match the code; don't append "(outdated)".
- **Logs are append-only.** `decisions.md` and `gotchas.md` record history: correct an entry that is
  *wrong*, but never reorder or rewrite past entries to look tidy. Point-in-time reports
  (`docs/SECURITY-AUDIT.md`, `docs/design/current-state.md`) keep their dated body; update the
  addendum or the as-of line.
- **Public repo.** If you meet a host name, IP, credential or host path, remove it and mention it in
  the PR (without repeating it).
- Dead-link policy: fix the link to the new canonical home; if the target is gone and nothing
  replaces it, remove the sentence rather than the link text alone.

## D. Consolidating old `.md` files

One canonical home per topic. Procedure:

1. **Inventory.** `git ls-files '*.md'`; count inbound links per file (grep for its name); read both
   candidates fully. Overlap means the same reader asking the same question, not the same keyword.
2. **Pick the owner** (the one with more inbound links, the better name, or the area's canonical
   doc per the owner table). Merge the *unique, still-true* content into it; drop what is duplicate
   or false. Don't concatenate.
3. **Preserve history.** If the loser is deleted, `git mv` the *better* file into the final name
   first (so `git log --follow` tracks it), then fold in the other's content; say in the commit
   which file's history was kept.
4. **Redirect stub vs deletion.** Delete when the old path was only ever linked from files you can
   fix in this PR (the usual case: update every inbound link, remove its row from `docs/README.md`
   and `DOC_TREE`). Keep a **one-line redirect stub** only for a path outside the repo may bookmark
   (a released tarball's doc, a GitHub URL quoted in an issue): `# Moved: see [X](X.md)`; list
   it in `docs/README.md` as a stub and plan its deletion.
5. **Update every inbound link and anchor** (docs, `AGENTS.md`, code comments, tests,
   scene `used=`, `DOC_TREE`, `static_site.py`). Then `bash tests/test-doc-links.sh` and
   `bash tests/test-doc-art.sh`.
6. **Never merge across the "log vs guide" line** (an append-only log into a guide) and never merge
   a README (people) with an AGENTS.md (agents) just because they sit in one folder: they have
   different readers. Trim duplicated paragraphs and cross-link instead.
7. **Risky merges become issues, not drive-by edits**: anything that moves a heavily linked file,
   changes a generated doc tree, or touches the append-only logs.
8. Record the pass in the PR body as an audit table: file, finding, action, reason.

## Gotchas

- **The top-level README stays short and diagram-first** (screenshots live in `docs/SCREENSHOTS.md`, long material under `docs/`);
  every flow arrow in a scene must be traceable to code (the owner rejected a how-it-works scene that did not connect the static
  pages to the data disk). A PR that changes user-visible behaviour updates README, HOW-IT-WORKS and the doc map in the same change.
- **Reviewers reject near-duplicate scenes** (a tool wall redrawn as a noticeboard, then a blueprint, was bounced) and overlapping
  labels. Keep seeds fixed (regenerating must produce no diff) and avoid animations that start invisible.
- **Alt text is a code claim:** every `desc` fact needs a file:line behind it; overclaims ("no reads, no changes", "fill never deletes",
  "anonymous clone works") sank most storybook PRs (#400-#402, #425).
- **Never keep a running gaps/todo `.md`:** convert to issues under an epic and delete it (#385). Mark superseded notes in the
  existing "superseded by #N" style rather than deleting history.
- `tests/test-doc-art.sh` fails when a new human-facing doc is missing from `DOC_TREE`, or when you
  hand-edit a generated SVG: regenerate, don't patch.
- Adding a story scene changes `static_site.py` coupling only if it lists `site:`; otherwise leave
  the site alone.
- Anchors: GitHub slugs are lower-case, punctuation stripped, spaces to hyphens; renaming a heading
  silently breaks inbound `#anchors`; the link test catches it.
- Do not run the full Playwright suite for a docs change. Run the relevant validators
  (`tests/test-doc-links.sh`, `tests/test-doc-art.sh`, plus any test named for what you touched);
  CI runs the whole suite.

## Checklist

- [ ] New file justified (no existing owner); named per convention; summary at the top
- [ ] Row in `docs/README.md` (+ `DOC_TREE`/pop-up scene if human-facing); linked from another doc
- [ ] User-facing feature: new-form storybook scene, both themes viewed, `desc` verified against code
- [ ] Claims verified against the code; no drifting counts; no host/IP/cred/path
- [ ] Consolidation: unique content kept, history via `git mv`, every inbound link updated
- [ ] `bash tests/test-doc-links.sh` and `bash tests/test-doc-art.sh` pass
- [ ] Durable lessons baked into `docs/knowledge/` or `.agents/`
