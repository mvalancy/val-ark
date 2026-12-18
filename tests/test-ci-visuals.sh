#!/bin/bash
###############################################################################
# Test: the cinematic CI visuals (#487) - tests/report/visuals.py renders the suite
# results into storybook SVGs + job-summary/PR-comment markdown, fully offline.
#
# Renders from the committed fixtures in tests/fixtures/ci-visuals/ (a green run, a run
# with failures, a 10-run history) into a THROWAWAY dir and proves:
#   - every SVG is well-formed XML with <title>, <desc>, role="img", reduced-motion,
#     and no script / event handler / external href / url() / @import / foreignObject;
#   - hostile case names (markup, quotes, control chars, pipes) cannot break the SVGs
#     or the markdown, and the UNTRUSTED stats.json path (`comment`, `release-notes`)
#     re-validates everything it reads;
#   - output is deterministic, and the committed docs sample (docs/img/ci/) is current
#     (UPDATE=1 tests/test-ci-visuals.sh regenerates it);
#   - the workflows still wire the pipeline (summary, artifacts, workflow_run comment
#     with no PR checkout, release attachment) and pin every action by SHA.
###############################################################################
PASS=0; FAIL=0
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
. "$ROOT/tests/lib/require-cmd.sh"; require_python3 "ci-visuals"
pass() { PASS=$((PASS + 1)); }
fail() { echo "FAIL: $1" >&2; FAIL=$((FAIL + 1)); }
V="$ROOT/tests/report/visuals.py"; FX="$ROOT/tests/fixtures/ci-visuals"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
META=(--label "dev @ a1b2c3d" --sha a1b2c3dffff --run 110 --run-url "https://github.com/o/r/actions/runs/110" --date 2026-01-11)

# --- 1. render the failing + green fixtures ------------------------------------
python3 "$V" render --results "$FX/fail" --out "$T/fail" --history "$FX/history.json" --history-out "$T/hist-out.json" "${META[@]}" >/dev/null \
    && pass || fail "render (failing fixture) must succeed"
python3 "$V" render --results "$FX/pass" --out "$T/pass" "${META[@]}" >/dev/null \
    && pass || fail "render (green fixture, no history) must succeed"
for f in scoreboard.svg suites.svg trend.svg failures.svg summary.md comment.md stats.json; do
    [ -s "$T/fail/$f" ] && pass || fail "failing run must produce $f"
done
[ ! -e "$T/pass/failures.svg" ] && pass || fail "a green run must NOT render the failure spotlight"
[ ! -e "$T/pass/trend.svg" ] && pass || fail "no history -> no trend.svg (needs >= 2 runs)"
python3 -c 'import json,sys; h=json.load(open(sys.argv[1])); assert len(h)==11 and h[-1]["run"]=="110" and h[-1]["failed"]==3' "$T/hist-out.json" \
    && pass || fail "history-out must append the current run to the 10 recorded runs"

# --- 2. SVG contract (well-formed, accessible, inert, self-contained) ----------
cat > "$T/svgcheck.py" <<'PY'
import pathlib, re, sys, xml.dom.minidom
bad = 0
files = [pathlib.Path(p) for p in sys.argv[1:]]
for f in files:
    text = f.read_text(encoding='utf-8'); errs = []
    try:
        doc = xml.dom.minidom.parseString(text.encode('utf-8'))
    except Exception as e:
        errs.append(f'not well-formed XML: {e}'); doc = None
    if doc:
        if len(doc.getElementsByTagName('title')) != 1 or not doc.getElementsByTagName('title')[0].firstChild: errs.append('needs exactly one non-empty <title>')
        if len(doc.getElementsByTagName('desc')) != 1: errs.append('needs exactly one <desc>')
        if doc.documentElement.getAttribute('role') != 'img': errs.append('root needs role="img"')
        for tag in ('script', 'foreignObject', 'image', 'a', 'use'):
            if doc.getElementsByTagName(tag): errs.append(f'<{tag}> not allowed')
    if re.search(r'\son[a-z]+\s*=', text): errs.append('event handler attribute')
    if re.search(r'(?:xlink:)?href\s*=', text): errs.append('href attribute')
    if re.search(r'url\(\s*[\'"]?(?!#)', text): errs.append('url() other than a local #ref')
    if '@import' in text or 'javascript:' in text.lower(): errs.append('@import / javascript:')
    if 'prefers-reduced-motion' not in text: errs.append('missing prefers-reduced-motion')
    if len(text) > 60_000: errs.append('over the 60KB budget')
    for e in errs: print(f'FAIL: {f.name}: {e}'); bad += 1
sys.exit(1 if bad else 0)
PY
python3 "$T/svgcheck.py" "$T"/fail/*.svg "$T"/pass/*.svg >&2 && pass || fail "every rendered SVG must satisfy the SVG contract"

# --- 3. hostile input: markup, quotes, control chars, pipes, huge numbers -------
H="$T/hostile"; mkdir -p "$H/r"
python3 - "$H/r" <<'PY'
import json, sys
nasty = '<script>alert(1)</script> "q" \'s\' & ]]> | `tick` \x00\x07\x1b [x](https://example.com/x) ' + 'A' * 500
json.dump({"suite": 's"><script>', "title": nasty, "summary": {"passed": 1, "failed": 1, "skipped": 0, "durationMs": 10 ** 12},
           "cases": [{"name": nasty, "status": "failed", "detail": nasty + "\n<b>second line</b>"}]},
          open(sys.argv[1] + '/nasty.json', 'w'))
open(sys.argv[1] + '/garbage.json', 'w').write('{not json')
json.dump({"suite": "x", "summary": "nope", "cases": 1}, open(sys.argv[1] + '/shape.json', 'w'))
PY
python3 "$V" render --results "$H/r" --out "$H/o" --label '<b>"x"</b>' --sha 'zz<script>' --run '1;rm' >/dev/null \
    && pass || fail "render must survive hostile and malformed result files"
python3 "$T/svgcheck.py" "$H"/o/*.svg >&2 && pass || fail "hostile text must not break or inject into the SVGs"
grep -q '[^\\]<script' "$H/o/comment.md" "$H/o/summary.md" 2>/dev/null && fail "raw <script in the markdown" || pass
grep -q '[^\\]\](http' "$H/o/comment.md" "$H/o/summary.md" 2>/dev/null && fail "a case name must not become a live markdown link" || pass

# --- 4. the untrusted-stats path re-validates (what ci-comment.yml + release run) -
printf '%s' '{"passed":"7","failed":-3,"skipped":1e99,"sha":"abc<script>","run":"12;x","label":"<img src=x onerror=1>","suites":[{"id":"a\"b","title":"<b>t</b>","passed":1e12}],"failures":[{"suite":"s","name":"`](https://example.com/x)","detail":"| a | b |"}],"extra":{"deep":1}}' > "$T/evil-stats.json"
python3 "$V" comment --stats "$T/evil-stats.json" --out "$T/evil-comment.md" --run-url "https://github.com/o/r/actions/runs/1" \
    && pass || fail "comment must accept (and sanitize) odd stats.json"
head -1 "$T/evil-comment.md" | grep -qx '<!-- valark-ci-visuals -->' && pass || fail "comment.md must start with the sticky marker"
[ "$(grep -c 'valark-ci-visuals -->' "$T/evil-comment.md")" = 1 ] && pass || fail "the marker must appear exactly once"
grep -q '<script\|<img\|onerror' "$T/evil-comment.md" && fail "unsanitized markup leaked into the comment" || pass
python3 "$V" comment --stats /nonexistent --out "$T/x.md" 2>/dev/null && fail "comment must fail on a missing stats file" || pass
python3 "$V" release-notes --stats "$T/fail/stats.json" --out "$T/notes.md" --image-url "https://github.com/o/r/releases/download/1/s.png" --run-url "https://github.com/o/r/actions/runs/110" \
    && grep -q '^### Test results' "$T/notes.md" && grep -q '3 failing' "$T/notes.md" && pass || fail "release-notes must render the hero + counts"

# --- 5. markdown: native GitHub visuals present, mermaid labels safe -----------
grep -q '^pie showData' "$T/fail/summary.md" && grep -q 'xychart-beta' "$T/fail/summary.md" && pass || fail "summary.md must carry mermaid pie + xychart-beta"
grep -q 'line \[' "$T/fail/summary.md" && pass || fail "summary.md must carry the trend line when history exists"
grep -q '### Failure spotlight' "$T/fail/summary.md" && pass || fail "failing run summary needs the failure table"
python3 - "$T/fail/summary.md" <<'PY' && pass || fail "mermaid x-axis labels must be plain (no quotes/brackets)"
import re, sys
for m in re.finditer(r'x-axis \[(.*)\]', open(sys.argv[1]).read()):
    for lab in re.findall(r'"([^"]*)"', m.group(1)):
        assert re.fullmatch(r'[A-Za-z0-9 ._-]+', lab), lab
PY

# --- 6. deterministic output + the committed docs sample is current -------------
python3 "$V" render --results "$FX/fail" --out "$T/fail2" --history "$FX/history.json" "${META[@]}" >/dev/null
diff -rq "$T/fail" "$T/fail2" >/dev/null && pass || fail "rendering the same input twice must be byte-identical"
SAMPLE="$ROOT/docs/img/ci"
if [ "${UPDATE:-0}" = 1 ]; then mkdir -p "$SAMPLE"; cp "$T"/fail/{scoreboard,suites,trend,failures}.svg "$SAMPLE/"; echo "  updated $SAMPLE" >&2; fi
for f in scoreboard suites trend failures; do
    cmp -s "$T/fail/$f.svg" "$SAMPLE/$f.svg" && pass || fail "docs/img/ci/$f.svg is stale: run UPDATE=1 tests/test-ci-visuals.sh"
done

# --- 7. empty results do not crash ---------------------------------------------
mkdir -p "$T/empty"; python3 "$V" render --results "$T/empty" --out "$T/empty-o" >/dev/null \
    && grep -q 'No results' "$T/empty-o/scoreboard.svg" && python3 "$T/svgcheck.py" "$T"/empty-o/*.svg >&2 \
    && pass || fail "an empty results dir must render a 'No results' card, not crash"

# --- 8. workflow wiring ---------------------------------------------------------
CI="$ROOT/.github/workflows/ci.yml"; CC="$ROOT/.github/workflows/ci-comment.yml"; REL="$ROOT/.github/workflows/release.yml"
grep -q 'tests/report/visuals.py render' "$CI" && pass || fail "ci.yml must render the visuals"
grep -q 'GITHUB_STEP_SUMMARY' "$CI" && pass || fail "ci.yml must write the job summary"
grep -q 'name: valark-ci-visuals' "$CI" && pass || fail "ci.yml must upload the valark-ci-visuals artifact"
grep -q 'valark-playwright-screenshots' "$CI" && pass || fail "ci.yml must upload the Playwright failure screenshots"
grep -qE '^permissions:\s*$' "$CI" && grep -qE '^  contents: read$' "$CI" && pass || fail "ci.yml must stay contents: read"
grep -qE '^[^#]*pull_request_target' "$CI" && fail "ci.yml must not use pull_request_target" || pass
[ -f "$CC" ] && pass || fail "ci-comment.yml must exist"
grep -q 'workflow_run:' "$CC" && pass || fail "the PR comment must come from a workflow_run workflow"
grep -qE 'ref:.*(head_sha|head_branch|pull_request|workflow_run\.head)' "$CC" && fail "ci-comment.yml must never check out PR code" || pass
grep -q 'pull-requests: write' "$CC" && pass || fail "ci-comment.yml needs pull-requests: write (and only it from the PR side)"
grep -q 'visuals.py comment' "$CC" && pass || fail "ci-comment.yml must build the comment with the validating renderer"
grep -q 'visuals.py release-notes' "$REL" && pass || fail "release.yml must put the scoreboard in the release notes"
grep -q 'valark-ci-visuals' "$REL" && pass || fail "release.yml must fetch the CI visuals"
grep -q "HEAD^{tree}" "$REL" && pass || fail "release.yml must match the green CI run by tree (releases are squash-merged, so the CI head is not an ancestor of the tag)"
for f in "$CC"; do
    if grep -Eq '^[[:space:]]*(- )?uses:[[:space:]]*[^#]*@v[0-9]' "$f"; then fail "$(basename "$f"): actions must be SHA-pinned"; else pass; fi
done
if grep -Pq '\t' "$CC" 2>/dev/null; then fail "ci-comment.yml must not use tabs"; else pass; fi
if python3 -c 'import yaml' 2>/dev/null; then
    for f in "$CI" "$CC" "$REL"; do
        python3 -c 'import yaml,sys; yaml.safe_load(open(sys.argv[1]))' "$f" 2>/dev/null && pass || fail "$(basename "$f") must be valid YAML"
    done
elif ci_is_set; then fail "workflow YAML parse needs PyYAML under CI (ci.yml installs it)"
else echo "  SKIP: workflow YAML parse (no PyYAML here)" >&2; fi

echo "ci-visuals: ${PASS} passed, ${FAIL} failed"
[ $FAIL -eq 0 ] && exit 0 || exit 1
