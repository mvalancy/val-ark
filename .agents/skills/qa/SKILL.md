---
name: qa
description: Run a read-only new-user pass over a running Val Ark box. Use after a deploy or release, or when asked to test it as a visitor.
---

# Skill: qa — independent "new user" pass after a deploy

## When to use
After any deploy or release of the web server, UI or mirrors: a fresh agent that did not build it
looks at the running box as an anonymous user.

## Steps
1. Brief a **read-only** agent with an explicit rules list: anonymous only; no POST except the one you
   allow; **no GET of `/api/archive/<dir>` folders** (directory tars stream the whole archive and ignore
   Range; one QA pass pulled a 384 MB model archive by accident, use the per-file route); screenshots to the
   scratch dir; report findings by priority.
2. It walks: home, library, software downloads (every platform link answers), models, Ask, status banners,
   what an anonymous visitor can and cannot do.
3. Fix or file each finding; re-run after the fix.

## Gotchas
- Round 1 and 2 of the Dec QA found: 0.1.50 broke every software download (404, the tools symlink pointed at
  an overlay), Ask returned nothing, misleading status banners, buttons shown to anonymous users. None showed in CI.
- Use a unique `VALARK_WEB_PORT`, kill each server you start by PID, and never touch the owner's browser.

## Checklist
- [ ] Read-only brief with the rules list
- [ ] Downloads, Ask and anonymous views exercised on the real box
- [ ] Findings fixed or filed
