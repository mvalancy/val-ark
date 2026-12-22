# `.agents/` — the agents' operating manual

The reusable skills and operational knowledge that AI agents use to build Val Ark. Governed by
[`../AGENTS.md`](../AGENTS.md), which also defines how this folder is maintained and improved.

This is the **agent-operational** layer (how the pipeline is run). The **product** knowledge —
code gotchas, architecture decisions, git workflow — lives in
[`../docs/knowledge/`](../docs/knowledge/README.md). When in doubt: "how do I run a release?" →
here; "why does NodeBB burst-503?" → `docs/knowledge/`.

The git strategy in [`workflow.md`](../docs/knowledge/workflow.md) and the trust / CI / governance
model in [`governance.md`](../docs/knowledge/governance.md) are **implemented by the skills here** —
those docs state the rules; these skills carry them out (branch → PR → Gate 1 → release → Gate 2).

## Skills (`skills/<name>/SKILL.md`)

The standard skill format: `name` and `description` frontmatter, then the procedure. `.claude/skills/` holds a link to
each folder, which is where Claude Code looks.

| Skill | Use it when |
|-------|-------------|
| [`worker-protocol`](skills/worker-protocol/SKILL.md) | You are implementing one issue: branch → fix → test → PR. |
| [`add-tool`](skills/add-tool/SKILL.md) | You are mirroring a new tool. |
| [`review`](skills/review/SKILL.md) | You are reviewing someone else's PR or a release diff (Gate 1 / Gate 2). |
| [`issue-discovery`](skills/issue-discovery/SKILL.md) | You are hunting for real, confirmed issues to file. |
| [`release`](skills/release/SKILL.md) | You are cutting a `dev → main` release and tagging it. |
| [`recovery`](skills/recovery/SKILL.md) | A session restarted, a limit was hit, or a worker died — resume without losing work. |
| [`qa`](skills/qa/SKILL.md) | A deploy or release just happened: run an independent read-only new-user pass. |
| [`doc-authoring`](skills/doc-authoring/SKILL.md) | You are creating, cleaning up or consolidating docs (house storybook-SVG style, staleness checks, merge rules). |

## Knowledge (`knowledge/`)

| File | Contents |
|------|----------|
| [`pipeline-insights.md`](knowledge/pipeline-insights.md) | Hard-won operational insights about running the multi-agent pipeline. |

---

↑ [Repo root](../README.md) · [Doc map](../docs/README.md) · [Agent manual](../AGENTS.md) · [Knowledge base](../docs/knowledge/README.md)
