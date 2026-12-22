#!/bin/bash
# The agent instructions must actually reach the agents (docs/knowledge/gotchas.md#agents-md-shadowed):
#  - a CLAUDE.md anywhere in the tree makes Claude Code ignore every AGENTS.md, so there must be none;
#  - each skill needs SKILL.md frontmatter and a .claude/skills link to be offered;
#  - the always-loaded AGENTS.md stays short, and code maps carry names, not line numbers that drift.
set -u
cd "${VALARK_TEST_ROOT:-$(dirname "$0")/..}" || exit 1
fails=0
ok()  { echo "  ok: $1"; }
bad() { echo "  FAIL: $1"; fails=$((fails+1)); }

echo "=== Agent instruction files ==="
# tracked + new files only: a mirrored source tree in the data folders may carry its own CLAUDE.md
if git rev-parse --is-inside-work-tree >/dev/null 2>&1 && [ "$(git rev-parse --show-toplevel)" = "$(pwd -P)" ]; then
    shadow=$(git ls-files --cached --others --exclude-standard | grep -E '(^|/)CLAUDE(\.local)?\.md$')
else
    shadow=$(find . -maxdepth 1 -name 'CLAUDE*.md'; find .agents data docs scripts tests web-ui -name node_modules -prune -o -name 'CLAUDE*.md' -print)
fi
[ -z "$shadow" ] && ok "no CLAUDE.md shadows the AGENTS.md files" || bad "these stop Claude Code reading AGENTS.md: $shadow"

n=$(wc -l < AGENTS.md)
[ "$n" -le 200 ] && ok "AGENTS.md is $n lines (limit 200)" || bad "AGENTS.md is $n lines (limit 200): move detail to an owner doc or a skill"

for d in .agents/skills/*; do
    s=$(basename "$d"); f="$d/SKILL.md"
    if [ ! -f "$f" ]; then bad "$d: no SKILL.md"; continue; fi
    [ "$(head -1 "$f")" = "---" ] || bad "$s: frontmatter must start on line 1"
    fm=$(sed -n '2,/^---$/p' "$f")
    grep -qx "name: $s" <<<"$fm" || bad "$s: frontmatter name must be '$s'"
    grep -qE '^description: .{40,}' <<<"$fm" || bad "$s: description missing or too short to trigger on"
    [ -f ".claude/skills/$s/SKILL.md" ] || bad "$s: no working link at .claude/skills/$s"
    for idx in AGENTS.md .agents/README.md; do
        grep -qF "skills/$s/SKILL.md" "$idx" || bad "$s: not listed in $idx"
    done
done
[ "$fails" -eq 0 ] && ok "every skill has frontmatter, a link and an index row"

drift=$(grep -lE '≈ ?[0-9]{2,}|^\| ?[0-9]+[–-][0-9]+ \|' web-ui/AGENTS.md scripts/AGENTS.md)
[ -z "$drift" ] && ok "code maps carry no line numbers" || bad "line numbers in $drift: use the function name"

[ "$fails" -eq 0 ] && echo "PASS" || { echo "$fails failed"; exit 1; }
