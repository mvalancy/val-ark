# web-ui/ — the zero-dependency SPA (navigation map)

A single-file, no-build web app: `index.html` is one long file of markup + vanilla JS, styled by
`styles.css`. **Do NOT propose splitting it** — the single-file, open-in-a-browser design is a
feature. This file is a map so you can jump to the right section instead of scrolling.

↑ [Repo root](/AGENTS.md) · [Doc map](/docs/README.md)

## What's here

| File / dir | Purpose |
|------------|---------|
| `index.html` | The whole SPA: DATA arrays, utilities, hash router, every `render*` surface, and the API/SSE layer. |
| `styles.css` | All styling (~40 `/* Section */` blocks; a line index sits at the top of the file). Bump the `styles.css?v=N` query in `index.html` when you change it. |
| `logos/` | Per-tool SVG/PNG logos referenced by the `TOOLS` array. |
| `screenshots/` | Tool/detail-page screenshots referenced by `details.screenshots`. |
| `samples/` | Sample prompts / text used by detail pages. |
| `favicon.svg` | App favicon. |
| `README.md` | Human-facing overview + the page-structure diagram. |

## Gotchas — non-negotiable rules

1. **ZERO dependencies.** No npm, bundler, CDN, or external library — ever. Edit `index.html` /
   `styles.css` directly and open the file in a browser. When you touch CSS, bump the cache-buster
   `styles.css?v=N` in `index.html`.
2. **XSS — pick the escape by context.** `escAttr()` for ANY value placed in a double-quoted HTML
   attribute; `esc()` only for text between tags (`esc()` leaves quotes intact → attribute break-out,
   #121). Prefer `data-*` + event delegation over inline handlers with interpolated data. See
   [`gotchas.md#esc-not-onclick-safe-121`](../docs/knowledge/gotchas.md#esc-not-onclick-safe-121).

3. **Throttle probes.** Availability `HEAD`s go through one shared queue (max 6 at a time), only when a link
   scrolls into view, never for rows already known from `/api/packages` (probe flood, #402/#470); `HEAD` on a
   large file must answer headers at once (#471).

## Section map

In file order. Get the current line with `grep -nE "(function|const|let) renderHealth" web-ui/index.html`.

**DATA arrays / constants (top of file)**
- `PLATFORMS` · `ARM64_ALIAS_PLATFORMS` · `OPENWRT_TOOLS`
- `GLOSSARY` · `TOOL_CATEGORIES` · `TOOLS` (big array)
- `TOOL_META` · `TOOL_INFO` · `INSTALLED_TOOLS`
- `CONTENT_LIBRARY` · `CONTENT_STATUS`/`CONTENT_INFO`/`_contentRaw`. An entry is a Kiwix ZIM card by default; a script-fed content release (Lastbook) adds `downloadTarget` (Mirror starts that tool job), `filesMatch` (held files listed as `/api/archive/content/…` downloads) `usage` (replaces the kiwix-serve block) and `probe: false` (no HEAD-probe fallback), and omits `articles`; content entries flagged `external` (an out-of-tree `VALARK_LASTBOOK_DIR`, which `server.js` lists from that dir's `.lastbook-verified.json` records only, never by walking it) count as present but get no download links
- `MODEL_FAMILIES` · `MODEL_META` · `MODEL_PATHS` (no `MODEL_SLUGS` here — that lives in the Playwright spec)
- `STORAGE_DATA` · `TESTIMONIALS` · `SETTINGS_SECTIONS` · `COMMUNITY_NAV_LABELS`

**Utility layer**
- `esc` · `escAttr` · `toggleTheme` (theme applied inline; no `applyTheme`)
- `copyText` · `openLightbox` · `handleDownload` · `checkDownloads`

**Hash router**
- `getRoute` · `getAnchor` · `router` (main)
- `renderNav` (four-tab) · `renderLibraryNav` · `renderBreadcrumb` · `renderFooter`
- bottom: `window.addEventListener('hashchange', router)` · `DOMContentLoaded` init (checkSafeMode → checkSetup → refreshAuthState → checkAccess → initFromAPI → connectSSE)

**Render surfaces**
- Home: `renderHomeStatus` · `renderHome` · Ask card `renderAskCard` / `initAskCard` / `askSubmit`
- Settings `renderSettings` (Use Mode picker `renderUseModeSection` / `setUseMode`, #303) · Activity `renderActivity`
- Developer stack (#397, generated from `/api/devstack`; no per-app entries): `renderDevstack` / `renderDevstackDetail` / `loadDevstack` / `renderGuideText` (a guide as escaped text + light markdown), just before `renderDownloadCard`
- Packages/Downloads: `renderPackages` · `renderDownloadCard` / `loadDownloads` (no `renderDownloads`)
- Notification center: `renderNotifBell` · `renderNotifPanelBody` · `loadNotifications`
- Health/Safety/self-heal: `renderHealth` · `renderSafety` · `runSelfHeal` · `setDownloadProfile`
- Tools: `renderToolsList` · `renderToolDetail`
- Models: `renderModelsList` · `renderModelDetail(slug)`
- Content: `renderContentLibrary` · `renderContentDetail` · `renderFullWikipediaHero` · `renderServiceFrame`
- Quickstart `renderQuickStart` · Glossary `renderGlossary` · Ollama guide `renderOllama`
- Community `renderCommunity` · `renderAppFrame` · `renderStorageBreakdown` · `renderDiskBar`
- Setup wizard `renderSetup` / `paintSetup` · Admin sign-in `signIn` / `wallSignIn`
- Access wall `renderAccessWall` · Recovery `recoverFlow` · Safe Mode `renderSafeMode` / `checkSafeMode` · `renderProgressPanel`

**API / SSE layer**
- `initFromAPI` · `connectSSE` · `triggerRequest` / `triggerRequestFromEl` · `startCommunityService`
- `loadCatalog` · `renderCatalogSection` · `catalogCardHtml` · `filterCatalog`

**Inline per-view CSS blocks** (`const *_CSS` template literals injected into `innerHTML`)
- `_PACKAGES_CSS` · `_HEALTH_CSS` · `_SHELL_CSS` · `_SETUP_CSS` · `_REC_CSS`

## How to work here

- **Routes deep-link & bookmark** (`#/tools/:id`, `#/models/:id`, `#/content/:id`, `#/health`, …); a
  fresh, un-commissioned box force-routes to `/setup`.
- **Graceful degradation:** the app runs fully as a static `file://` page (no API); `initFromAPI`
  layers live data on top when `server.js` is serving.
- **Adding a tool is multi-file** (`TOOLS` + `TOOL_META` entries, a logo, a screenshot, a
  `scripts/tools/<id>.sh`, and the spec's `TOOL_IDS`). Follow the checklist in
  the [`add-tool`](/.agents/skills/add-tool/SKILL.md) skill. `web-ui.spec.ts` `TOOL_IDS` is the test source of truth.

## Related

- [`../scripts/AGENTS.md`](../scripts/AGENTS.md) — `server.js` + the API this UI calls
- [`./README.md`](./README.md) — page-structure diagram (this file carries the code-level nav map)
- [`../tests/screenshots/AGENTS.md`](../tests/screenshots/AGENTS.md) — the specs that exercise this SPA
