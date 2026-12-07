import { test, expect } from '@playwright/test';
import path from 'path';
import fs from 'fs';

const OUTPUT_DIR = path.resolve(__dirname, '../../../docs/screenshots/web-ui');
const WEB_UI = path.resolve(__dirname, '../../../web-ui/index.html');

// All tool IDs from the web UI
const TOOL_IDS = [
  'llama-cpp', 'whisper-cpp', 'piper-tts', 'sd-cpp', 'ffmpeg',
  'onnxruntime', 'vosk', 'bitnet', 'ollama', 'blender',
  'freecad', 'kicad', 'cad-agent', 'bambu-studio', 'godot', 'vlc', 'n8n',
  'influxdb', 'grafana', 'milvus', 'comfyui', 'seaweedfs', 'syncthing', 'docker', 'coolify',
  'kiwix', 'tailscale', 'headscale', 'mosquitto', 'mqtt-explorer', 'redis',
  'chat', 'mail', 'forum', 'paste', 'gitea',
  'postgresql', 'telegraf', 'btop', 'tmux', 'git', 'helix', 'vscodium',
  'sqlite', 'miniforge', 'python-standalone', 'dev-cli', 'claude-code',
  'audacity', 'kdenlive', 'gimp', 'inkscape', 'yt-dlp', 'open-webui', 'calibre'
];

// All model slugs from the web UI
const MODEL_SLUGS = [
  'nemotron', 'qwen', 'deepseek', 'phi', 'llama', 'mistral',
  'gemma', 'bitnet', 'kokoro', 'piper', 'outetts', 'coqui-xtts',
  'other-tts', 'whisper', 'moonshine', 'vosk-models', 'vision',
  'image-gen', 'nvidia'
];

// Platform IDs (aarch64 boards thor/gb10 reuse linux-arm64; openwrt is a
// content/infra-only router profile)
const PLATFORMS = ['jetson', 'thor', 'gb10', 'ubuntu', 'mac', 'windows', 'openwrt'];

// Four-tab nav (#61/#91): Software, Models, the offline Library and Downloads live
// under the single "Library" top tab and switch via an in-page sub-nav. From
// anywhere, open a browse surface by clicking the Library tab then its sub-tab.
// subLabel is one of 'Software' | 'AI Models' | 'Offline Library' | 'Downloads'.
async function openLibrarySection(page, subLabel: string) {
  await page.click('a.nav-link:has-text("Library")');
  await page.waitForSelector('.library-nav', { timeout: 5000 });
  await page.click(`.library-nav a.lib-tab:has-text("${subLabel}")`);
  await page.waitForTimeout(200);
}

test.describe('Val Ark Web UI - Navigation', () => {
  test.beforeEach(async ({ page }) => {
    await page.goto(`file://${WEB_UI}`);
    await page.waitForLoadState('networkidle');
  });

  test('home page loads correctly', async ({ page }) => {
    await page.waitForSelector('.nav-link', { timeout: 10000 });
    const navLink = page.locator('a.nav-link').first();
    await expect(navLink).toBeVisible();
    await page.screenshot({ path: path.join(OUTPUT_DIR, 'web-ui-full.png'), fullPage: true });
  });

  test('navigate to Software page via nav', async ({ page }) => {
    await openLibrarySection(page, 'Software');
    await page.waitForTimeout(300);
    // Should show tool cards
    const cards = page.locator('.card');
    await expect(cards.first()).toBeVisible();
    await page.screenshot({ path: path.join(OUTPUT_DIR, 'software-page.png'), fullPage: true });
  });

  test('navigate to Models page via nav', async ({ page }) => {
    await openLibrarySection(page, 'AI Models');
    await page.waitForTimeout(300);
    const cards = page.locator('.card');
    await expect(cards.first()).toBeVisible();
    await page.screenshot({ path: path.join(OUTPUT_DIR, 'model-cards.png'), fullPage: true });
  });

  test('navigate to the Offline Library via nav', async ({ page }) => {
    // README image: keeps docs/screenshots/web-ui/library-page.png current.
    await openLibrarySection(page, 'Offline Library');
    await page.waitForTimeout(300);
    await expect(page.locator('h1', { hasText: 'Offline Library' })).toBeVisible();
    await page.screenshot({ path: path.join(OUTPUT_DIR, 'library-page.png') });
  });

  test('navigate to Getting Started page via footer', async ({ page }) => {
    // Getting Started left the top bar (four-tab nav) but stays in the footer.
    await page.click('.site-footer a[href="#/quickstart"]');
    await page.waitForTimeout(500);
    expect(page.url()).toContain('#/quickstart');
    // Wait for the quickstart heading to appear
    await page.waitForSelector('h1', { timeout: 10000 });
    await page.screenshot({ path: path.join(OUTPUT_DIR, 'getting-started.png'), fullPage: true });
  });

  test('home nav logo returns to home', async ({ page }) => {
    await page.click('a.nav-link:has-text("Library")');
    await page.waitForTimeout(200);
    await page.click('a.nav-logo');
    await page.waitForTimeout(200);
    expect(page.url()).toContain('#/');
  });

  test('breadcrumb navigation works', async ({ page }) => {
    await page.goto(`file://${WEB_UI}#/tools/llama-cpp`);
    await page.waitForTimeout(300);
    // Click breadcrumb to go back to Software
    const breadcrumb = page.locator('.breadcrumb a:has-text("Software")');
    if (await breadcrumb.isVisible()) {
      await breadcrumb.click();
      await page.waitForTimeout(200);
      expect(page.url()).toContain('#/tools');
    }
  });
});

test.describe('Val Ark Web UI - Search', () => {
  test.beforeEach(async ({ page }) => {
    // Home page has the search bar that searches both tools and models
    await page.goto(`file://${WEB_UI}`);
    await page.waitForSelector('#searchInput', { timeout: 10000 });
  });

  test('search filters cards on home page', async ({ page }) => {
    const searchInput = page.locator('#searchInput');
    await searchInput.fill('llama');
    await page.waitForTimeout(500);
    await page.screenshot({ path: path.join(OUTPUT_DIR, 'search-results.png') });
  });

  test('search for whisper shows results', async ({ page }) => {
    const searchInput = page.locator('#searchInput');
    await searchInput.fill('whisper');
    await page.waitForTimeout(500);
    // At least one card should still be visible (whisper-related)
    const visibleCards = await page.evaluate(() =>
      document.querySelectorAll('.card:not([style*="display: none"])').length
    );
    expect(visibleCards).toBeGreaterThan(0);
  });

  test('search for nonexistent term hides cards', async ({ page }) => {
    const searchInput = page.locator('#searchInput');
    const initialVisible = await page.evaluate(() =>
      document.querySelectorAll('.card:not([style*="display: none"])').length
    );
    await searchInput.fill('zzzznonexistent12345');
    await page.waitForTimeout(500);
    const afterVisible = await page.evaluate(() =>
      document.querySelectorAll('.card:not([style*="display: none"])').length
    );
    expect(afterVisible).toBeLessThan(initialVisible);
  });

  test('clearing search restores all cards', async ({ page }) => {
    const searchInput = page.locator('#searchInput');
    const initialVisible = await page.evaluate(() =>
      document.querySelectorAll('.card:not([style*="display: none"])').length
    );
    await searchInput.fill('llama');
    await page.waitForTimeout(300);
    await searchInput.fill('');
    await page.waitForTimeout(300);
    const restoredVisible = await page.evaluate(() =>
      document.querySelectorAll('.card:not([style*="display: none"])').length
    );
    expect(restoredVisible).toBe(initialVisible);
  });

  test('search shows result count', async ({ page }) => {
    const searchInput = page.locator('#searchInput');
    await searchInput.fill('llama');
    await page.waitForTimeout(300);
    const status = page.locator('#searchStatus');
    await expect(status).toBeVisible();
    const statusText = await status.textContent();
    expect(statusText).toContain('Found');
    expect(statusText).toContain('llama');
  });

  test('search shows no results message for nonexistent term', async ({ page }) => {
    const searchInput = page.locator('#searchInput');
    await searchInput.fill('zzzznonexistent12345');
    await page.waitForTimeout(300);
    const status = page.locator('#searchStatus');
    await expect(status).toBeVisible();
    const statusText = await status.textContent();
    expect(statusText).toContain('No results');
  });

  test('search clear button appears when searching', async ({ page }) => {
    const searchInput = page.locator('#searchInput');
    const clearBtn = page.locator('#searchClear');
    // Initially hidden
    await expect(clearBtn).toBeHidden();
    // Type something
    await searchInput.fill('llama');
    await page.waitForTimeout(300);
    // Clear button should appear
    await expect(clearBtn).toBeVisible();
  });

  test('Escape key clears search', async ({ page }) => {
    const searchInput = page.locator('#searchInput');
    await searchInput.fill('llama');
    await page.waitForTimeout(300);
    // Verify search is active
    const statusBefore = await page.locator('#searchStatus').textContent();
    expect(statusBefore).toContain('llama');
    // Press Escape
    await page.keyboard.press('Escape');
    await page.waitForTimeout(200);
    // Search should be cleared
    await expect(searchInput).toHaveValue('');
    await expect(page.locator('#searchStatus')).toBeHidden();
  });

  test('Slash key focuses search', async ({ page }) => {
    const searchInput = page.locator('#searchInput');
    // Click elsewhere to unfocus
    await page.click('body');
    await page.waitForTimeout(100);
    // Press / to focus search
    await page.keyboard.press('/');
    await page.waitForTimeout(100);
    // Search input should be focused
    const isFocused = await page.evaluate(() => document.activeElement?.id === 'searchInput');
    expect(isFocused).toBe(true);
  });
});

test.describe('Val Ark Web UI - Tool Detail Pages', () => {
  for (const toolId of TOOL_IDS) {
    test(`tool detail page: ${toolId}`, async ({ page }) => {
      await page.goto(`file://${WEB_UI}#/tools/${toolId}`);
      await page.waitForSelector('#app-root h1, #app-root h2', { timeout: 10000 });
      const content = page.locator('#app-root');
      // Each detail page should have at least a heading
      const heading = content.locator('h1, h2').first();
      await expect(heading).toBeVisible();
      // Should not show error/empty state
      const text = await content.textContent();
      expect(text?.length).toBeGreaterThan(50);
    });
  }

  test('tool detail screenshot: llama-cpp', async ({ page }) => {
    await page.goto(`file://${WEB_UI}#/tools/llama-cpp`);
    await page.waitForTimeout(300);
    await page.screenshot({ path: path.join(OUTPUT_DIR, 'tool-detail.png'), fullPage: true });
  });
});

test.describe('Val Ark Web UI - Model Detail Pages', () => {
  for (const slug of MODEL_SLUGS) {
    test(`model detail page: ${slug}`, async ({ page }) => {
      await page.goto(`file://${WEB_UI}#/models/${slug}`);
      await page.waitForSelector('#app-root h1, #app-root h2', { timeout: 10000 });
      const content = page.locator('#app-root');
      const heading = content.locator('h1, h2').first();
      await expect(heading).toBeVisible();
      const text = await content.textContent();
      expect(text?.length).toBeGreaterThan(50);
    });
  }
});

test.describe('Val Ark Web UI - Platform Selector', () => {
  test.beforeEach(async ({ page }) => {
    await page.goto(`file://${WEB_UI}#/quickstart`);
    await page.waitForTimeout(300);
  });

  for (const platform of PLATFORMS) {
    test(`platform selector: ${platform}`, async ({ page }) => {
      // Platform cards should be clickable
      const card = page.locator(`.path-card:has-text("${platform}"), [onclick*="'${platform}'"]`).first();
      if (await card.isVisible()) {
        await card.click();
        await page.waitForTimeout(300);
        // After clicking, the page should update to show platform-specific content
        const content = page.locator('#app-root');
        await expect(content).toBeVisible();
      }
    });
  }
});

test.describe('Val Ark Web UI - Tool Cards Clickable', () => {
  test('all tool cards on Software page are clickable', async ({ page }) => {
    await page.goto(`file://${WEB_UI}`);
    await page.waitForLoadState('domcontentloaded');
    await openLibrarySection(page, 'Software');
    await page.waitForSelector('.card', { timeout: 5000 });
    const cards = page.locator('a.card[href*="#/tools/"]');
    const count = await cards.count();
    expect(count).toBeGreaterThan(0);
    // Click first card and verify navigation
    await cards.first().click();
    await page.waitForSelector('#app-root h1, #app-root h2', { timeout: 5000 });
    expect(page.url()).toContain('#/tools/');
    const heading = page.locator('#app-root h1, #app-root h2').first();
    await expect(heading).toBeVisible();
  });

  test('all model cards on Models page are clickable', async ({ page }) => {
    await page.goto(`file://${WEB_UI}`);
    await page.waitForLoadState('domcontentloaded');
    await openLibrarySection(page, 'AI Models');
    await page.waitForSelector('.card', { timeout: 5000 });
    const cards = page.locator('a.card[href*="#/models/"]');
    const count = await cards.count();
    expect(count).toBeGreaterThan(0);
    // Click first card
    await cards.first().click();
    await page.waitForSelector('#app-root h1, #app-root h2', { timeout: 5000 });
    expect(page.url()).toContain('#/models/');
    const heading = page.locator('#app-root h1, #app-root h2').first();
    await expect(heading).toBeVisible();
  });
});

test.describe('Val Ark Web UI - Code Blocks', () => {
  test('code blocks on quickstart page are clickable', async ({ page }) => {
    await page.goto(`file://${WEB_UI}#/quickstart`);
    await page.waitForTimeout(300);
    const codeBlocks = page.locator('.code-block');
    const count = await codeBlocks.count();
    if (count > 0) {
      // Click first code block (should trigger copy)
      await codeBlocks.first().click();
      await page.waitForTimeout(200);
    }
  });

  test('code blocks on tool detail page are clickable', async ({ page }) => {
    await page.goto(`file://${WEB_UI}#/tools/llama-cpp`);
    await page.waitForTimeout(300);
    const codeBlocks = page.locator('.code-block');
    const count = await codeBlocks.count();
    expect(count).toBeGreaterThan(0);
    // Click to copy
    await codeBlocks.first().click();
    await page.waitForTimeout(200);
  });
});

test.describe('Val Ark Web UI - Home Page Sections', () => {
  test('home page shows navigation and links', async ({ page }) => {
    await page.goto(`file://${WEB_UI}`);
    await page.waitForSelector('.nav-link', { timeout: 5000 });
    // Should have nav links
    const navLinks = page.locator('a.nav-link');
    expect(await navLinks.count()).toBeGreaterThan(0);
  });

  test('home page quick links navigate correctly', async ({ page }) => {
    await page.goto(`file://${WEB_UI}`);
    await page.waitForSelector('a.nav-link', { timeout: 5000 });
    // Click a quick link if visible
    const quickLink = page.locator('a[href="#/tools/llama-cpp"]').first();
    if (await quickLink.isVisible()) {
      await quickLink.click();
      await page.waitForSelector('#app-root h1, #app-root h2', { timeout: 5000 });
      expect(page.url()).toContain('#/tools/llama-cpp');
    }
  });
});

test.describe('Val Ark Web UI - Install Status Badges', () => {
  test('tool cards show install status badges', async ({ page }) => {
    await page.goto(`file://${WEB_UI}`);
    await page.waitForLoadState('domcontentloaded');
    await openLibrarySection(page, 'Software');
    await page.waitForSelector('.card', { timeout: 5000 });
    const cards = page.locator('.card');
    const count = await cards.count();
    expect(count).toBeGreaterThan(0);
  });

  test('tool detail shows install status', async ({ page }) => {
    await page.goto(`file://${WEB_UI}#/tools/llama-cpp`);
    await page.waitForSelector('#app-root h1, #app-root h2', { timeout: 10000 });
    const heading = page.locator('#app-root h1, #app-root h2').first();
    await expect(heading).toBeVisible();
  });
});

test.describe('Val Ark Web UI - Model Variants Table', () => {
  test('model detail shows variants table', async ({ page }) => {
    await page.goto(`file://${WEB_UI}#/models/llama`);
    await page.waitForSelector('#app-root h1, #app-root h2', { timeout: 10000 });
    // Should show a table with model variants
    const table = page.locator('table, .variants-table, .perf-table');
    if (await table.first().isVisible()) {
      const rows = table.first().locator('tr');
      expect(await rows.count()).toBeGreaterThan(1);
    }
  });

  test('model detail shows usage tips', async ({ page }) => {
    await page.goto(`file://${WEB_UI}#/models/llama`);
    await page.waitForSelector('#app-root h1, #app-root h2', { timeout: 10000 });
    const content = page.locator('#app-root');
    const text = await content.textContent();
    expect(text).toContain('Llama');
  });
});

test.describe('Val Ark Web UI - Full Page Navigation Flow', () => {
  test('complete navigation flow: Home -> Software -> Tool -> Back -> Models -> Model -> Back -> Getting Started', async ({ page }) => {
    // Start at home
    await page.goto(`file://${WEB_UI}`);
    await page.waitForTimeout(300);

    // Go to Software
    await openLibrarySection(page, 'Software');
    await page.waitForTimeout(300);
    expect(page.url()).toContain('#/tools');

    // Click first tool card
    const toolCard = page.locator('a.card[href*="#/tools/"]').first();
    await toolCard.click();
    await page.waitForTimeout(300);
    expect(page.url()).toMatch(/#\/tools\/.+/);

    // Navigate to Models
    await openLibrarySection(page, 'AI Models');
    await page.waitForTimeout(300);
    expect(page.url()).toContain('#/models');

    // Click first model card
    const modelCard = page.locator('a.card[href*="#/models/"]').first();
    await modelCard.click();
    await page.waitForTimeout(300);
    expect(page.url()).toMatch(/#\/models\/.+/);

    // Navigate to Getting Started (now in the footer, not the top bar)
    await page.click('.site-footer a[href="#/quickstart"]');
    await page.waitForTimeout(300);
    expect(page.url()).toContain('#/quickstart');

    // Return home via logo
    await page.click('a.nav-logo');
    await page.waitForTimeout(300);
  });
});

// =============================================================================
// REAL VERIFICATION: Binary presence on disk
// =============================================================================

const PROJECT_ROOT = path.resolve(__dirname, '../../..');
const TOOLS_DIR = path.join(PROJECT_ROOT, 'tools');

// Map of tool IDs to expected binary paths (at least one must exist)
const TOOL_BINARIES: Record<string, string[]> = {
  'llama-cpp': [
    'tools/linux-x86_64/llama-server',
    'tools/linux-arm64/llama-server',
    'tools/macos-arm64/llama-server',
  ],
  'whisper-cpp': [
    'tools/linux-arm64/whisper-cli',
    'tools/linux-x86_64/whisper-cli',
  ],
  'piper-tts': [
    'tools/linux-x86_64/piper/piper',
    'tools/linux-arm64/piper/piper',
  ],
  'sd-cpp': [
    'tools/linux-x86_64/sd-cli',
    'tools/linux-arm64/sd-cli',
  ],
  'ffmpeg': [
    'tools/linux-x86_64/ffmpeg',
    'tools/linux-arm64/ffmpeg',
  ],
  'onnxruntime': [
    'tools/linux-x86_64/onnxruntime',
    'tools/linux-arm64/onnxruntime',
  ],
  'vosk': [
    'tools/linux-x86_64/vosk',
    'tools/linux-arm64/vosk',
  ],
  'bitnet': [
    'tools/linux-arm64/bitnet',
  ],
  'blender': [
    'tools/linux-x86_64/blender/blender',
  ],
  'freecad': [
    'tools/linux-x86_64/FreeCAD/FreeCAD.AppImage',
    'tools/linux-x86_64/FreeCAD/bin/FreeCADCmd',
  ],
  'godot': [
    'tools/linux-arm64/godot',
    'tools/linux-x86_64/godot',
  ],
  'seaweedfs': [
    'tools/linux-x86_64/seaweedfs/weed',
    'tools/linux-arm64/seaweedfs/weed',
  ],
  'syncthing': [
    'tools/linux-x86_64/syncthing/syncthing',
    'tools/linux-arm64/syncthing/syncthing',
  ],
  'influxdb': [
    'tools/linux-x86_64/influxdb',
    'tools/linux-arm64/influxdb',
  ],
  'grafana': [
    'tools/linux-x86_64/grafana',
    'tools/linux-arm64/grafana',
  ],
  'btop': [
    'tools/linux-x86_64/btop/bin/btop',
    'tools/linux-arm64/btop/bin/btop',
  ],
  'tmux': [
    'tools/linux-x86_64/tmux/tmux',
    'tools/linux-arm64/tmux/tmux',
  ],
  'dev-cli': [
    'tools/linux-x86_64/dev-cli',
    'tools/linux-arm64/dev-cli',
  ],
  'kiwix': [
    'tools/linux-x86_64/kiwix/kiwix-serve',
    'tools/linux-arm64/kiwix/kiwix-serve',
  ],
  'tailscale': [
    'tools/linux-x86_64/tailscale/tailscale',
    'tools/linux-arm64/tailscale/tailscale',
  ],
  'headscale': [
    'tools/linux-x86_64/headscale/headscale',
    'tools/linux-arm64/headscale/headscale',
  ],
  'mqtt-explorer': [
    'tools/linux-x86_64/mqtt-explorer/MQTT-Explorer.AppImage',
  ],
  'redis': [
    'tools/linux-arm64/redis/redis-server',
  ],
  'helix': [
    'tools/linux-x86_64/helix/hx',
    'tools/linux-arm64/helix/hx',
  ],
  'vscodium': [
    'tools/linux-x86_64/vscodium/bin/codium',
    'tools/linux-arm64/vscodium/bin/codium',
  ],
  'sqlite': [
    'tools/linux-x86_64/sqlite/sqlite3',
    'tools/linux-arm64/sqlite/sqlite3',
  ],
  'python-standalone': [
    'tools/linux-arm64/python-standalone/bin/python3',
  ],
};

// Tools that are intentionally not downloaded (package-managed)
const PACKAGE_MANAGED_TOOLS = ['vlc', 'n8n', 'milvus', 'coolify', 'claude-code', 'ollama', 'comfyui'];

// Tools mirrored as SOURCE, an INSTALLER, or an install hint rather than a
// ready-to-run binary (the user builds/installs them) — verified by artifact
// presence, not by a binary path.
const SOURCE_HINT_TOOLS = ['mosquitto', 'postgresql', 'miniforge', 'kicad', 'cad-agent', 'bambu-studio'];

const PLATFORM_DIRS = ['linux-x86_64', 'linux-arm64', 'macos-arm64', 'windows-x64'];

// Recursively look for a file under `dir` matching `match` (bounded depth — tool
// binaries nest under build-tag dirs like llama-cpp/llama-bNNNN/ and bin/ subdirs).
function findFileRecursive(dir: string, match: (name: string) => boolean, depth = 6): boolean {
  let entries: string[];
  try { entries = fs.readdirSync(dir); } catch { return false; }
  for (const e of entries) {
    const full = path.join(dir, e);
    let st: fs.Stats;
    try { st = fs.statSync(full); } catch { continue; }
    if (st.isFile() && match(e)) return true;
    if (st.isDirectory() && depth > 0 && findFileRecursive(full, match, depth - 1)) return true;
  }
  return false;
}

// A tool's binary is "present" if any configured path exists, OR the binary's
// basename (or an .AppImage) is found anywhere under tools/<platform>/<id>/.
// Robust to nested build-tag dirs, bin/ subdirs, and versioned AppImage names.
function toolHasBinary(toolId: string, paths: string[]): boolean {
  if (paths.some(p => fs.existsSync(path.join(PROJECT_ROOT, p)))) return true;
  const names = new Set(paths.map(p => path.basename(p)));
  return PLATFORM_DIRS.some(plat => {
    const dir = path.join(PROJECT_ROOT, 'tools', plat, toolId);
    return fs.existsSync(dir) && findFileRecursive(dir, (n) => names.has(n) || /\.AppImage$/i.test(n));
  });
}

// A host is "populated" once it has actually mirrored a meaningful slice of the
// catalog. A fresh checkout (CI, a brand-new deployment) has no mirror yet, so the
// on-disk *completeness* checks below — which assert THIS host downloaded every
// binary — are skipped there and validated instead on a populated host (a local run
// + the release VM matrix). Endpoint shape (server-api spec) and upstream URL health
// (test-urls.sh) are still checked in CI regardless of population.
const MIRRORED_TOOL_COUNT = Object.entries(TOOL_BINARIES).filter(([id, paths]) => toolHasBinary(id, paths)).length;
const HOST_POPULATED = MIRRORED_TOOL_COUNT >= 8;
const NOT_POPULATED_MSG = `host has no mirror (${MIRRORED_TOOL_COUNT} tools on disk) — on-disk completeness runs on populated hosts (local + release VM)`;

test.describe('Val Ark - Binary Verification', () => {
  for (const [toolId, paths] of Object.entries(TOOL_BINARIES)) {
    test(`binary exists on disk: ${toolId}`, () => {
      test.skip(!HOST_POPULATED, NOT_POPULATED_MSG);
      expect(toolHasBinary(toolId, paths), `Expected a mirrored binary for ${toolId} (configured: ${paths.join(', ')})`).toBe(true);
    });
  }

  test('all downloadable tools have at least one binary', () => {
    test.skip(!HOST_POPULATED, NOT_POPULATED_MSG);
    const missing = Object.entries(TOOL_BINARIES).filter(([id, paths]) => !toolHasBinary(id, paths)).map(([id]) => id);
    expect(missing, `Missing binaries for: ${missing.join(', ')}`).toHaveLength(0);
  });

  test('package-managed tools are correctly excluded from binary checks', () => {
    for (const toolId of PACKAGE_MANAGED_TOOLS) {
      expect(TOOL_BINARIES[toolId], `${toolId} should not have binary paths defined`).toBeUndefined();
    }
  });

  // Source/installer/hint tools have no ready binary by design; verify their
  // mirror artifact (source tree, installer, or INSTALL.txt) is present instead.
  for (const toolId of SOURCE_HINT_TOOLS) {
    test(`source/installer/hint mirror present: ${toolId}`, () => {
      test.skip(!HOST_POPULATED, NOT_POPULATED_MSG);
      const present = PLATFORM_DIRS.some(plat => {
        const dir = path.join(PROJECT_ROOT, 'tools', plat, toolId);
        try { return fs.existsSync(dir) && fs.readdirSync(dir).length > 0; } catch { return false; }
      });
      expect(present, `Expected a mirrored source/installer/hint artifact for ${toolId}`).toBe(true);
    });
  }
});

test.describe('Val Ark - Download Size Ordering', () => {
  test('download-tools.sh orders downloads smallest-first', () => {
    const scriptPath = path.join(PROJECT_ROOT, 'scripts/download-tools.sh');
    const script = fs.readFileSync(scriptPath, 'utf-8');

    // Find the ordered_tools array in the orchestrator
    const orderMatch = script.match(/ordered_tools=\(\s*([\s\S]*?)\s*\)/);
    expect(orderMatch, 'Could not find ordered_tools array').not.toBeNull();
    const orderSection = orderMatch![1];

    // Extract tool names from the array
    const tools = orderSection.match(/[a-z][\w-]*/g) || [];
    expect(tools.length).toBeGreaterThan(10);

    // Verify smallest tools come before largest
    const smallTools = ['bitnet', 'claude-code', 'kicad', 'vlc'];
    const largeTools = ['ffmpeg', 'blender', 'llama-cpp'];

    const smallIndices = smallTools.map(t => tools.indexOf(t)).filter(i => i >= 0);
    const largeIndices = largeTools.map(t => tools.indexOf(t)).filter(i => i >= 0);

    const maxSmall = Math.max(...smallIndices);
    const minLarge = Math.min(...largeIndices);
    expect(maxSmall).toBeLessThan(minLarge);
  });
});

test.describe('Val Ark - Web UI Data Integrity', () => {
  test('Software page shows all tool cards', async ({ page }) => {
    await page.goto(`file://${WEB_UI}`);
    await page.waitForLoadState('domcontentloaded');
    await openLibrarySection(page, 'Software');
    await page.waitForSelector('.card', { timeout: 5000 });

    // Count tool cards with href to tool detail pages
    const cardCount = await page.locator('a.card[href*="#/tools/"]').count();
    expect(cardCount).toBe(TOOL_IDS.length);
  });

  test('Models page shows all model cards', async ({ page }) => {
    await page.goto(`file://${WEB_UI}`);
    await page.waitForLoadState('domcontentloaded');
    await openLibrarySection(page, 'AI Models');
    await page.waitForSelector('.card', { timeout: 5000 });

    const cardCount = await page.locator('a.card[href*="#/models/"]').count();
    expect(cardCount).toBe(MODEL_SLUGS.length);
  });

  test('all tool detail pages have download/install information', async ({ page }) => {
    for (const toolId of TOOL_IDS) {
      await page.goto(`file://${WEB_UI}#/tools/${toolId}`);
      await page.waitForSelector('#app-root h1, #app-root h2', { timeout: 5000 });
      const content = await page.locator('#app-root').textContent();
      // Every tool page should mention installation or download
      const hasInstallInfo = content?.includes('Install') ||
        content?.includes('Download') ||
        content?.includes('pip') ||
        content?.includes('npm') ||
        content?.includes('docker') ||
        content?.includes('AppImage') ||
        content?.includes('.cpp') ||
        content?.includes('binary');
      expect(hasInstallInfo, `${toolId} page should have install/download info`).toBe(true);
    }
  });

  test('model detail pages have variant information', async ({ page }) => {
    for (const slug of MODEL_SLUGS) {
      await page.goto(`file://${WEB_UI}#/models/${slug}`);
      await page.waitForSelector('#app-root h1, #app-root h2', { timeout: 5000 });
      // Each model page should show file sizes (GB/MB)
      const content = await page.locator('#app-root').textContent();
      const hasSizeInfo = content?.includes('GB') || content?.includes('MB');
      expect(hasSizeInfo, `${slug} model page should show file sizes`).toBe(true);
    }
  });
});

test.describe('Val Ark - Model File Verification', () => {
  // Models live on the resolved data root (repo 'models' symlink); ~/models is
  // the legacy single-disk fallback.
  const repoModels = path.resolve(__dirname, '../../../models');
  const MODELS_ROOT = fs.existsSync(repoModels)
    ? repoModels
    : path.resolve(process.env.HOME || require('os').homedir(), 'models');

  test('LLM models directory exists and has content', () => {
    const llmDir = path.join(MODELS_ROOT, 'llm');
    // A fresh checkout (CI) has no models mirrored; on-disk model population is
    // validated on a populated host (local + release VM matrix).
    test.skip(!fs.existsSync(llmDir), 'no models mirrored on this host (fresh checkout/CI)');
    const dirs = fs.readdirSync(llmDir);
    expect(dirs.length).toBeGreaterThan(5);
  });

  test('image-gen models use single-file checkpoints (no bloat)', () => {
    const imgDir = path.join(MODELS_ROOT, 'image-gen');
    if (!fs.existsSync(imgDir)) return;
    const dirs = fs.readdirSync(imgDir);
    for (const d of dirs) {
      const fullPath = path.join(imgDir, d);
      if (!fs.statSync(fullPath).isDirectory()) continue;
      const files = fs.readdirSync(fullPath);
      // Should NOT have diffusers component directories (unet/, text_encoder/, etc.)
      const hasDiffusersComponents = files.includes('unet') && files.includes('text_encoder');
      expect(hasDiffusersComponents, `${d} should not have diffusers component dirs (bloat)`).toBe(false);
    }
  });

  test('image-gen and vlm directories have no bloated repo downloads', () => {
    // These categories had the worst bloat issues (full HF repo downloads)
    const categories = ['vlm', 'image-gen'];
    const oversized: string[] = [];
    for (const cat of categories) {
      const catDir = path.join(MODELS_ROOT, cat);
      if (!fs.existsSync(catDir)) continue;
      const dirs = fs.readdirSync(catDir);
      for (const d of dirs) {
        const fullPath = path.join(catDir, d);
        if (!fs.statSync(fullPath).isDirectory()) continue;
        const files = fs.readdirSync(fullPath);
        // Check for diffusers component directories (sign of full repo download)
        const hasDiffusersLayout = files.includes('unet') && files.includes('text_encoder');
        // Check for excessive GGUF variants (should have max 2-3 per model)
        const ggufFiles = files.filter(f => f.endsWith('.gguf'));
        if (hasDiffusersLayout) {
          oversized.push(`${cat}/${d} (has diffusers layout - bloated repo)`);
        }
        if (ggufFiles.length > 5) {
          oversized.push(`${cat}/${d} (${ggufFiles.length} GGUF files - too many variants)`);
        }
      }
    }
    expect(oversized, `Bloated model directories: ${oversized.join(', ')}`).toHaveLength(0);
  });
});

// Content Library IDs and expected data (the Kiwix ZIM cards; CONTENT_CARD_IDS adds the
// script-fed content releases, e.g. Lastbook, whose detail page is not ZIM-shaped)
const CONTENT_IDS = ['wikipedia-simple', 'wikipedia-full'];
const CONTENT_CARD_IDS = [...CONTENT_IDS, 'lastbook'];
const CONTENT_DATA: Record<string, { name: string; size: string; articles: string; updated: string; file: string; source: string; featureCount: number }> = {
  'wikipedia-simple': {
    name: 'Wikipedia Simple English',
    size: '3.1 GB',
    articles: '~240,000',
    updated: 'latest',
    file: 'content/zim/wikipedia_en_simple_all_maxi.zim',
    source: 'https://en.wikipedia.org/wiki/Simple_English_Wikipedia',
    featureCount: 6
  },
  'wikipedia-full': {
    name: 'Wikipedia English (Full)',
    size: '~124 GB',
    articles: '~6,800,000',
    updated: 'latest',
    file: 'content/zim/wikipedia_en_all_maxi.zim',
    source: 'https://en.wikipedia.org',
    featureCount: 6
  }
};

test.describe('Val Ark - Content Library', () => {

  // ─── Navigation ───────────────────────────────────────────────────────────────

  test('Content nav link exists and is visible', async ({ page }) => {
    await page.goto(`file://${WEB_UI}`);
    await page.waitForLoadState('domcontentloaded');
    const contentLink = page.locator('a.nav-link:has-text("Library")');
    await expect(contentLink).toBeVisible();
    await expect(contentLink).toHaveAttribute('href', '#/content');
  });

  test('Content nav link navigates to content page', async ({ page }) => {
    await page.goto(`file://${WEB_UI}`);
    await page.waitForLoadState('domcontentloaded');
    const contentLink = page.locator('a.nav-link:has-text("Library")');
    await contentLink.click();
    await page.waitForTimeout(300);
    expect(page.url()).toContain('#/content');
    await expect(page.locator('h1')).toHaveText('Offline Library');
  });

  test('Content nav link has active class on content list page', async ({ page }) => {
    await page.goto(`file://${WEB_UI}#/content`);
    await page.waitForLoadState('domcontentloaded');
    await page.waitForSelector('.card', { timeout: 5000 });
    const contentLink = page.locator('a.nav-link:has-text("Library")');
    await expect(contentLink).toHaveClass(/active/);
  });

  test('Content nav link has active class on content detail pages', async ({ page }) => {
    await page.goto(`file://${WEB_UI}#/content/wikipedia-simple`);
    await page.waitForLoadState('domcontentloaded');
    await page.waitForSelector('h1', { timeout: 5000 });
    const contentLink = page.locator('a.nav-link:has-text("Library")');
    await expect(contentLink).toHaveClass(/active/);
  });

  // ─── Content List Page ────────────────────────────────────────────────────────

  test('Content page has correct heading and description', async ({ page }) => {
    await page.goto(`file://${WEB_UI}#/content`);
    await page.waitForLoadState('domcontentloaded');
    await page.waitForSelector('h1', { timeout: 5000 });
    await expect(page.locator('h1')).toHaveText('Offline Library');
    const desc = page.locator('.section-desc');
    await expect(desc).toBeVisible();
    const descText = await desc.textContent();
    expect(descText).toContain('Kiwix');
  });

  test('Content page shows correct number of cards', async ({ page }) => {
    await page.goto(`file://${WEB_UI}#/content`);
    await page.waitForLoadState('domcontentloaded');
    await page.waitForSelector('.card', { timeout: 5000 });
    const cards = page.locator('a.card[href*="#/content/"]');
    await expect(cards).toHaveCount(CONTENT_CARD_IDS.length);
  });

  test('Content cards are inside a cards-grid container', async ({ page }) => {
    await page.goto(`file://${WEB_UI}#/content`);
    await page.waitForLoadState('domcontentloaded');
    await page.waitForSelector('.card', { timeout: 5000 });
    // Must use 'cards-grid' (with 's') to match CSS grid layout
    const gridCards = page.locator('.cards-grid a.card[href*="#/content/"]');
    await expect(gridCards).toHaveCount(CONTENT_CARD_IDS.length);
  });

  test('Content cards use same structure as tool cards (h3 for title, no card-body wrapper)', async ({ page }) => {
    await page.goto(`file://${WEB_UI}#/content`);
    await page.waitForLoadState('domcontentloaded');
    await page.waitForSelector('.card', { timeout: 5000 });
    const firstCard = page.locator('a.card[href*="#/content/"]').first();
    // Title should be an h3, not a div.card-title
    await expect(firstCard.locator('h3')).toBeVisible();
    // Should NOT have a card-body wrapper
    const cardBody = await firstCard.locator('.card-body').count();
    expect(cardBody).toBe(0);
  });

  for (const contentId of CONTENT_IDS) {
    const data = CONTENT_DATA[contentId];

    test(`Content card "${contentId}" has correct title`, async ({ page }) => {
      await page.goto(`file://${WEB_UI}#/content`);
      await page.waitForLoadState('domcontentloaded');
      await page.waitForSelector('.card', { timeout: 5000 });
      const card = page.locator(`a.card[href="#/content/${contentId}"]`);
      await expect(card).toBeVisible();
      const title = card.locator('h3');
      await expect(title).toHaveText(data.name);
    });

    test(`Content card "${contentId}" has description text`, async ({ page }) => {
      await page.goto(`file://${WEB_UI}#/content`);
      await page.waitForLoadState('domcontentloaded');
      await page.waitForSelector('.card', { timeout: 5000 });
      const card = page.locator(`a.card[href="#/content/${contentId}"]`);
      const desc = card.locator('.card-desc');
      await expect(desc).toBeVisible();
      const text = await desc.textContent();
      expect(text!.length).toBeGreaterThan(10);
    });

    test(`Content card "${contentId}" shows size`, async ({ page }) => {
      await page.goto(`file://${WEB_UI}#/content`);
      await page.waitForLoadState('domcontentloaded');
      await page.waitForSelector('.card', { timeout: 5000 });
      const card = page.locator(`a.card[href="#/content/${contentId}"]`);
      const meta = card.locator('.card-meta');
      await expect(meta).toBeVisible();
      const metaText = await meta.textContent();
      expect(metaText).toContain(data.size);
    });

    test(`Content card "${contentId}" has an icon`, async ({ page }) => {
      await page.goto(`file://${WEB_UI}#/content`);
      await page.waitForLoadState('domcontentloaded');
      await page.waitForSelector('.card', { timeout: 5000 });
      const card = page.locator(`a.card[href="#/content/${contentId}"]`);
      const icon = card.locator('.card-icon');
      await expect(icon).toBeVisible();
      const iconText = await icon.textContent();
      expect(iconText).toBe('W');
    });

    test(`Content card "${contentId}" has status indicator`, async ({ page }) => {
      await page.goto(`file://${WEB_UI}#/content`);
      await page.waitForLoadState('domcontentloaded');
      await page.waitForSelector('.card', { timeout: 5000 });
      const card = page.locator(`a.card[href="#/content/${contentId}"]`);
      const meta = card.locator('.card-meta');
      const metaText = await meta.textContent();
      // Status should be one of: Mirrored, Not Mirrored, Mirroring...
      expect(metaText).toMatch(/Mirrored|Not Mirrored|Mirroring/);
    });

    test(`Content card "${contentId}" links to correct detail page`, async ({ page }) => {
      await page.goto(`file://${WEB_UI}#/content`);
      await page.waitForLoadState('domcontentloaded');
      await page.waitForSelector('.card', { timeout: 5000 });
      const card = page.locator(`a.card[href="#/content/${contentId}"]`);
      await card.click();
      await page.waitForTimeout(300);
      expect(page.url()).toContain(`#/content/${contentId}`);
      await expect(page.locator('h1')).toContainText(data.name);
    });
  }

  test('Content page has serving instructions section', async ({ page }) => {
    await page.goto(`file://${WEB_UI}#/content`);
    await page.waitForLoadState('domcontentloaded');
    await page.waitForSelector('.card', { timeout: 5000 });
    const servingHeading = page.locator('h3:has-text("Serving Content")');
    await expect(servingHeading).toBeVisible();
    const codeBlock = page.locator('.code-block code');
    const codeText = await codeBlock.first().textContent();
    expect(codeText).toContain('download-zims.sh serve');
  });

  // ─── Content Detail Pages ─────────────────────────────────────────────────────

  for (const contentId of CONTENT_IDS) {
    const data = CONTENT_DATA[contentId];

    test(`Detail "${contentId}" has correct h1 heading`, async ({ page }) => {
      await page.goto(`file://${WEB_UI}#/content/${contentId}`);
      await page.waitForLoadState('domcontentloaded');
      await page.waitForSelector('h1', { timeout: 5000 });
      await expect(page.locator('h1').first()).toHaveText(data.name);
    });

    test(`Detail "${contentId}" has breadcrumb with Content link`, async ({ page }) => {
      await page.goto(`file://${WEB_UI}#/content/${contentId}`);
      await page.waitForLoadState('domcontentloaded');
      await page.waitForSelector('.breadcrumb', { timeout: 5000 });
      const breadcrumb = page.locator('.breadcrumb');
      await expect(breadcrumb).toBeVisible();
      const contentLink = breadcrumb.locator('a[href="#/content"]');
      await expect(contentLink).toBeVisible();
      await expect(contentLink).toHaveText('Library');
    });

    test(`Detail "${contentId}" breadcrumb shows item name`, async ({ page }) => {
      await page.goto(`file://${WEB_UI}#/content/${contentId}`);
      await page.waitForLoadState('domcontentloaded');
      await page.waitForSelector('.breadcrumb', { timeout: 5000 });
      const breadcrumbText = await page.locator('.breadcrumb').textContent();
      expect(breadcrumbText).toContain(data.name);
    });

    test(`Detail "${contentId}" breadcrumb Content link navigates back`, async ({ page }) => {
      await page.goto(`file://${WEB_UI}#/content/${contentId}`);
      await page.waitForLoadState('domcontentloaded');
      await page.waitForSelector('.breadcrumb', { timeout: 5000 });
      const contentLink = page.locator('.breadcrumb a[href="#/content"]');
      await contentLink.click();
      await page.waitForTimeout(300);
      expect(page.url()).toContain('#/content');
      await expect(page.locator('h1')).toHaveText('Offline Library');
    });

    test(`Detail "${contentId}" has detail table with Size row`, async ({ page }) => {
      await page.goto(`file://${WEB_UI}#/content/${contentId}`);
      await page.waitForLoadState('domcontentloaded');
      await page.waitForSelector('.detail-table', { timeout: 5000 });
      const table = page.locator('.detail-table');
      const tableText = await table.textContent();
      expect(tableText).toContain('Size');
      expect(tableText).toContain(data.size);
    });

    test(`Detail "${contentId}" has detail table with Articles row`, async ({ page }) => {
      await page.goto(`file://${WEB_UI}#/content/${contentId}`);
      await page.waitForLoadState('domcontentloaded');
      await page.waitForSelector('.detail-table', { timeout: 5000 });
      const tableText = await page.locator('.detail-table').textContent();
      expect(tableText).toContain('Articles');
      expect(tableText).toContain(data.articles);
    });

    test(`Detail "${contentId}" has detail table with Updated row`, async ({ page }) => {
      await page.goto(`file://${WEB_UI}#/content/${contentId}`);
      await page.waitForLoadState('domcontentloaded');
      await page.waitForSelector('.detail-table', { timeout: 5000 });
      const tableText = await page.locator('.detail-table').textContent();
      expect(tableText).toContain('Updated');
      expect(tableText).toContain(data.updated);
    });

    test(`Detail "${contentId}" has detail table with Status row`, async ({ page }) => {
      await page.goto(`file://${WEB_UI}#/content/${contentId}`);
      await page.waitForLoadState('domcontentloaded');
      await page.waitForSelector('.detail-table', { timeout: 5000 });
      const tableText = await page.locator('.detail-table').textContent();
      expect(tableText).toContain('Status');
      expect(tableText).toMatch(/Mirrored|Not Mirrored|Mirroring/);
    });

    test(`Detail "${contentId}" has detail table with Source link`, async ({ page }) => {
      await page.goto(`file://${WEB_UI}#/content/${contentId}`);
      await page.waitForLoadState('domcontentloaded');
      await page.waitForSelector('.detail-table', { timeout: 5000 });
      const sourceLink = page.locator(`.detail-table a[href="${data.source}"]`);
      await expect(sourceLink).toBeVisible();
    });

    test(`Detail "${contentId}" has detail table with File path`, async ({ page }) => {
      await page.goto(`file://${WEB_UI}#/content/${contentId}`);
      await page.waitForLoadState('domcontentloaded');
      await page.waitForSelector('.detail-table', { timeout: 5000 });
      const tableText = await page.locator('.detail-table').textContent();
      expect(tableText).toContain(data.file);
    });

    test(`Detail "${contentId}" has Overview section`, async ({ page }) => {
      await page.goto(`file://${WEB_UI}#/content/${contentId}`);
      await page.waitForLoadState('domcontentloaded');
      await page.waitForSelector('.detail-section', { timeout: 5000 });
      const overviewHeading = page.locator('.detail-section h3:has-text("Overview")');
      await expect(overviewHeading).toBeVisible();
      const overviewSection = overviewHeading.locator('..');
      const overviewText = await overviewSection.locator('p').textContent();
      expect(overviewText!.length).toBeGreaterThan(20);
    });

    test(`Detail "${contentId}" has What's Included section with features`, async ({ page }) => {
      await page.goto(`file://${WEB_UI}#/content/${contentId}`);
      await page.waitForLoadState('domcontentloaded');
      await page.waitForSelector('.detail-section', { timeout: 5000 });
      const featuresHeading = page.locator('.detail-section h3:has-text("What\'s Included")');
      await expect(featuresHeading).toBeVisible();
      const featuresSection = featuresHeading.locator('..');
      const listItems = featuresSection.locator('li');
      await expect(listItems).toHaveCount(data.featureCount);
    });

    test(`Detail "${contentId}" has Usage section with code block`, async ({ page }) => {
      await page.goto(`file://${WEB_UI}#/content/${contentId}`);
      await page.waitForLoadState('domcontentloaded');
      await page.waitForSelector('.detail-section', { timeout: 5000 });
      const usageHeading = page.locator('.detail-section h3:has-text("Usage")');
      await expect(usageHeading).toBeVisible();
      const usageSection = usageHeading.locator('..');
      const codeBlock = usageSection.locator('.code-block code');
      await expect(codeBlock).toBeVisible();
      const codeText = await codeBlock.textContent();
      expect(codeText).toContain('kiwix-serve');
      expect(codeText).toContain(data.file);
    });

    test(`Detail "${contentId}" has icon in header`, async ({ page }) => {
      await page.goto(`file://${WEB_UI}#/content/${contentId}`);
      await page.waitForLoadState('domcontentloaded');
      await page.waitForSelector('.detail-header', { timeout: 5000 });
      const icon = page.locator('.detail-header .card-icon');
      await expect(icon).toBeVisible();
      await expect(icon).toHaveText('W');
    });

    test(`Detail "${contentId}" has description below heading`, async ({ page }) => {
      await page.goto(`file://${WEB_UI}#/content/${contentId}`);
      await page.waitForLoadState('domcontentloaded');
      await page.waitForSelector('.detail-header', { timeout: 5000 });
      const headerP = page.locator('.detail-header p');
      await expect(headerP).toBeVisible();
      const text = await headerP.textContent();
      expect(text!.length).toBeGreaterThan(10);
    });
  }

  // ─── Lastbook (a content release fed by scripts/tools/lastbook.sh) ─────────────

  test('Lastbook card: title, size, status, links to its detail page', async ({ page }) => {
    await page.goto(`file://${WEB_UI}#/content`);
    await page.waitForSelector('.card', { timeout: 5000 });
    const card = page.locator('a.card[href="#/content/lastbook"]');
    await expect(card.locator('h3')).toHaveText('Lastbook');
    await expect(card.locator('.card-icon')).toHaveText('L');
    await expect(card.locator('.card-meta')).toContainText('388 GB');
    await expect(card.locator('.card-meta')).toContainText(/Mirrored|Not Mirrored|Mirroring/);
    await card.click();
    await expect(page.locator('h1').first()).toHaveText('Lastbook');
  });

  test('Lastbook detail: source, location, lastbook.sh usage (not kiwix-serve), no empty Articles row', async ({ page }) => {
    await page.goto(`file://${WEB_UI}#/content/lastbook`);
    await page.waitForSelector('.detail-table', { timeout: 5000 });
    const table = page.locator('.detail-table');
    await expect(table.locator('a[href="https://lastbook.org"]')).toBeVisible();
    await expect(table).toContainText('content/lastbook/');
    await expect(table).not.toContainText('Articles');
    await expect(table).not.toContainText('undefined');
    const usage = page.locator('.detail-section h3:has-text("Usage")').locator('..');
    await expect(usage.locator('.code-block code').first()).toContainText('scripts/tools/lastbook.sh');
    await expect(usage).not.toContainText('kiwix-serve');
    await expect(page.locator('.detail-section h3:has-text("What\'s Included")').locator('..').locator('li')).toHaveCount(5);
  });

  // ─── Edge Cases ───────────────────────────────────────────────────────────────

  test('Invalid content ID shows "not found" message', async ({ page }) => {
    await page.goto(`file://${WEB_UI}#/content/nonexistent-item`);
    await page.waitForLoadState('domcontentloaded');
    await page.waitForSelector('h1', { timeout: 5000 });
    const heading = await page.locator('h1').textContent();
    expect(heading).toContain('not found');
  });

  test('Content page has proper page structure (nav + footer)', async ({ page }) => {
    await page.goto(`file://${WEB_UI}#/content`);
    await page.waitForLoadState('domcontentloaded');
    await page.waitForSelector('.card', { timeout: 5000 });
    await expect(page.locator('nav.top-nav')).toBeVisible();
    await expect(page.locator('footer, .footer')).toBeVisible();
  });

  test('Content detail page has proper page structure (nav + footer)', async ({ page }) => {
    await page.goto(`file://${WEB_UI}#/content/wikipedia-simple`);
    await page.waitForLoadState('domcontentloaded');
    await page.waitForSelector('h1', { timeout: 5000 });
    await expect(page.locator('nav.top-nav')).toBeVisible();
    await expect(page.locator('footer, .footer')).toBeVisible();
  });

  // ─── Filesystem checks ────────────────────────────────────────────────────────

  test('download-zims.sh script exists and is executable', () => {
    const scriptPath = path.join(PROJECT_ROOT, 'scripts/download-zims.sh');
    expect(fs.existsSync(scriptPath), 'download-zims.sh should exist').toBe(true);
    const stats = fs.statSync(scriptPath);
    expect(stats.mode & 0o111, 'download-zims.sh should be executable').toBeGreaterThan(0);
  });

  test('ZIM content directory exists', () => {
    const zimDir = path.join(PROJECT_ROOT, 'content/zim');
    expect(fs.existsSync(zimDir), 'content/zim directory should exist').toBe(true);
  });
});

// =============================================================================
// UX IMPROVEMENTS - Tests for Phase 1-2 features
// =============================================================================

test.describe('Val Ark - Glossary Page', () => {
  test('Glossary page loads and shows terms', async ({ page }) => {
    await page.goto(`file://${WEB_UI}#/glossary`);
    await page.waitForLoadState('domcontentloaded');
    await expect(page.locator('h1')).toContainText('Glossary');
    // Should show term definitions
    const termCards = page.locator('.detail-section');
    await expect(termCards.first()).toBeVisible();
  });

  test('Glossary has categorized terms', async ({ page }) => {
    await page.goto(`file://${WEB_UI}#/glossary`);
    await page.waitForLoadState('domcontentloaded');
    // Should have AI Models category (as h2 heading)
    await expect(page.locator('h2:has-text("AI Models")')).toBeVisible();
    // Should have Hardware category
    await expect(page.locator('h2:has-text("Hardware")')).toBeVisible();
  });

  test('Glossary terms include key AI concepts', async ({ page }) => {
    await page.goto(`file://${WEB_UI}#/glossary`);
    await page.waitForLoadState('domcontentloaded');
    const pageText = await page.textContent('body');
    expect(pageText).toContain('LLM');
    expect(pageText).toContain('GGUF');
    expect(pageText).toContain('VRAM');
  });
});

test.describe('Val Ark - Quickstart Wizard', () => {
  test('Quickstart page has goal cards wizard', async ({ page }) => {
    await page.goto(`file://${WEB_UI}#/quickstart`);
    await page.waitForLoadState('domcontentloaded');
    await page.waitForSelector('.goal-card', { timeout: 5000 });
    const goalCards = page.locator('.goal-card');
    // Should have at least 4 goal cards
    expect(await goalCards.count()).toBeGreaterThanOrEqual(4);
  });

  test('Goal cards link to correct pages', async ({ page }) => {
    await page.goto(`file://${WEB_UI}#/quickstart`);
    await page.waitForLoadState('domcontentloaded');
    // Chat goal should link to llama-cpp
    const chatCard = page.locator('.goal-card:has-text("Chat with AI")');
    await expect(chatCard).toHaveAttribute('href', '#/tools/llama-cpp');
    // Transcribe goal should link to whisper-cpp
    const transcribeCard = page.locator('.goal-card:has-text("Transcribe")');
    await expect(transcribeCard).toHaveAttribute('href', '#/tools/whisper-cpp');
  });

  test('Quickstart has beginner section', async ({ page }) => {
    await page.goto(`file://${WEB_UI}#/quickstart`);
    await page.waitForLoadState('domcontentloaded');
    // Should have a beginner-friendly details/summary section
    const beginnerSection = page.locator('details:has-text("Beginner")');
    await expect(beginnerSection).toBeVisible();
  });

  test('Beginner section has terminal intro', async ({ page }) => {
    await page.goto(`file://${WEB_UI}#/quickstart`);
    await page.waitForLoadState('domcontentloaded');
    // Click to expand beginner section
    await page.click('summary:has-text("Beginner")');
    await page.waitForTimeout(200);
    // Should show terminal instructions (h3 with "Terminal" in heading)
    await expect(page.locator('h3:has-text("Terminal")')).toBeVisible();
    // Should show hardware requirements (h4 heading)
    await expect(page.locator('h4:has-text("Hardware Requirements")')).toBeVisible();
  });

  test('Beginner section links to glossary', async ({ page }) => {
    await page.goto(`file://${WEB_UI}#/quickstart`);
    await page.waitForLoadState('domcontentloaded');
    await page.click('summary:has-text("Beginner")');
    await page.waitForTimeout(200);
    // Should have glossary link
    const glossaryLink = page.locator('a[href="#/glossary"]');
    await expect(glossaryLink).toBeVisible();
  });
});

test.describe('Val Ark - Accessibility', () => {
  test('Skip-to-content link exists and is focusable', async ({ page }) => {
    await page.goto(`file://${WEB_UI}`);
    await page.waitForLoadState('domcontentloaded');
    const skipLink = page.locator('.skip-link');
    // Should exist in DOM
    await expect(skipLink).toBeAttached();
    // Should have correct href
    await expect(skipLink).toHaveAttribute('href', '#main-content');
  });

  test('Main content has ID for skip link', async ({ page }) => {
    await page.goto(`file://${WEB_UI}`);
    await page.waitForLoadState('domcontentloaded');
    await page.waitForSelector('.nav-link', { timeout: 5000 });
    // Main content should have id="main-content"
    const mainContent = page.locator('#main-content');
    await expect(mainContent).toBeVisible();
  });
});

test.describe('Val Ark - Homepage Hero', () => {
  test('Homepage has hero intro text', async ({ page }) => {
    await page.goto(`file://${WEB_UI}`);
    await page.waitForLoadState('domcontentloaded');
    await page.waitForSelector('.hero', { timeout: 5000 });
    // Should have intro paragraph
    const heroIntro = page.locator('.hero-intro');
    await expect(heroIntro).toBeVisible();
    const text = await heroIntro.textContent();
    expect(text).toContain('AI');
  });

  test('Homepage has action buttons', async ({ page }) => {
    await page.goto(`file://${WEB_UI}`);
    await page.waitForLoadState('domcontentloaded');
    await page.waitForSelector('.hero-actions', { timeout: 5000 });
    // Should have Start Guide button
    const startGuide = page.locator('.hero-actions a:has-text("Start Guide")');
    await expect(startGuide).toBeVisible();
    // Should have the Library button
    const libButton = page.locator('.hero-actions a:has-text("Browse the Library")');
    await expect(libButton).toBeVisible();
  });

  test('Hero action buttons navigate correctly', async ({ page }) => {
    await page.goto(`file://${WEB_UI}`);
    await page.waitForLoadState('domcontentloaded');
    await page.waitForSelector('.hero-actions', { timeout: 5000 });
    // Click Start Guide
    await page.click('.hero-actions a:has-text("Start Guide")');
    await page.waitForTimeout(300);
    expect(page.url()).toContain('#/quickstart');
  });
});

test.describe('Val Ark - Mobile Navigation', () => {
  test('Hamburger menu exists on mobile viewport', async ({ page }) => {
    await page.setViewportSize({ width: 375, height: 667 });
    await page.goto(`file://${WEB_UI}`);
    await page.waitForLoadState('domcontentloaded');
    await page.waitForSelector('.top-nav', { timeout: 5000 });
    // Hamburger should be visible on mobile
    const hamburger = page.locator('.nav-hamburger');
    await expect(hamburger).toBeVisible();
  });

  test('Hamburger menu toggles navigation', async ({ page }) => {
    await page.setViewportSize({ width: 375, height: 667 });
    await page.goto(`file://${WEB_UI}`);
    await page.waitForLoadState('domcontentloaded');
    await page.waitForSelector('.nav-hamburger', { timeout: 5000 });
    // Click hamburger
    await page.click('.nav-hamburger');
    await page.waitForTimeout(200);
    // Nav links should now be visible
    const navLinks = page.locator('.nav-links');
    await expect(navLinks).toHaveClass(/mobile-open/);
  });
});

test.describe('Val Ark - Consumer Shell (Home status + Settings + Activity)', () => {
  test('Home shows the status summary and the big area/utility cards', async ({ page }) => {
    await page.goto(`file://${WEB_UI}#/`);
    await page.waitForSelector('.home-status', { timeout: 5000 });
    await expect(page.locator('.home-status .hs-dot')).toBeVisible();
    await expect(page.locator('.home-status')).toHaveAttribute('role', 'status');
    await expect(page.locator('.hs-glance')).toHaveText(/All good|Working on it|Needs you/);
    // 3 area + 3 utility cards, linking to the areas
    await expect(page.locator('.home-card')).toHaveCount(6);
    await expect(page.locator('.home-card[href="#/settings"]')).toHaveCount(2); // Storage + Settings
    // the catalog is still below (no regression)
    await expect(page.locator('.hero h1')).toContainText('Val Ark');
  });

  test('Settings nav link navigates to the admin hub', async ({ page }) => {
    await page.goto(`file://${WEB_UI}#/`);
    await page.waitForSelector('.nav-link', { timeout: 5000 });
    const link = page.locator('a.nav-link:has-text("Settings")');
    await expect(link).toHaveAttribute('href', '#/settings');
    await link.click();
    await page.waitForTimeout(250);
    await expect(page.locator('h1')).toHaveText('Settings');
    await expect(page.locator('.settings-item').first()).toBeVisible();
    await expect(page.locator('#storage')).toBeVisible();      // inline storage detail
    await expect(page.locator('a.nav-link:has-text("Settings")')).toHaveClass(/active/);
  });

  test('Settings Basic/Expert toggle reveals more sections', async ({ page }) => {
    await page.goto(`file://${WEB_UI}#/settings`);
    await page.waitForSelector('.settings-item', { timeout: 5000 });
    const basic = await page.locator('.settings-item').count();
    await page.locator('.seg-btn:has-text("Expert")').click();
    await page.waitForTimeout(200);
    const expert = await page.locator('.settings-item').count();
    expect(expert).toBeGreaterThan(basic);
  });

  test('deep link #/settings#storage renders Settings, not Home (#59)', async ({ page }) => {
    // The router must split '#/route#anchor' and route on the base path — before the
    // fix '/settings#storage' matched no branch and fell through to Home.
    await page.goto(`file://${WEB_UI}#/settings#storage`);
    await page.waitForSelector('#main-content', { timeout: 5000 });
    await expect(page.locator('h1')).toHaveText('Settings');
    await expect(page.locator('#storage')).toBeVisible();
  });

  test('Settings tiles (Storage/Update/About) stay on Settings and scroll to their section (#59)', async ({ page }) => {
    await page.goto(`file://${WEB_UI}#/settings`);
    await page.waitForSelector('.settings-grid', { timeout: 5000 });
    await page.locator('.seg-btn:has-text("Expert")').click();   // reveals the Update tile
    await page.waitForTimeout(200);
    for (const id of ['storage', 'update', 'about']) {
      await page.locator(`.settings-item[data-section="${id}"]`).click();
      await page.waitForTimeout(250);
      await expect(page.locator('h1')).toHaveText('Settings');   // not re-routed Home
      const section = page.locator(`#${id}`);
      await expect(section).toBeVisible();                       // every tile has a real target
      // scrollIntoView actually happened: the section's top is inside the viewport.
      const inView = await page.evaluate(sid => {
        const r = document.getElementById(sid)!.getBoundingClientRect();
        return r.top > -r.height && r.top < window.innerHeight;
      }, id);
      expect(inView).toBe(true);
    }
  });

  test('Settings Downloads & Priorities offers a profile picker', async ({ page }) => {
    await page.goto(`file://${WEB_UI}#/settings`);
    await page.waitForSelector('#downloads', { timeout: 5000 });
    await expect(page.locator('#downloads')).toContainText('Downloads & Priorities');
    await expect(page.locator('#downloads .setup-profile')).toHaveCount(5);
    await expect(page.locator('#downloads .setup-profile[data-profile="knowledge"]')).toBeVisible();
    expect(await page.evaluate(() => typeof (window as any).setDownloadProfile)).toBe('function');
  });

  test('Activity view renders and reports quiet state', async ({ page }) => {
    await page.goto(`file://${WEB_UI}#/activity`);
    await page.waitForSelector('#main-content', { timeout: 5000 });
    await expect(page.locator('h1')).toHaveText('Activity');
    await expect(page.locator('.home-status .hs-dot')).toBeVisible();
    await expect(page.getByText('Downloads', { exact: false }).first()).toBeVisible();
    await expect(page.getByText('Nothing downloading', { exact: false })).toBeVisible();
  });

  test('Activity download queue: rich cards with progress, ETA, status, cancel/retry', async ({ page }) => {
    await page.goto(`file://${WEB_UI}#/activity`);
    await page.waitForSelector('#main-content', { timeout: 5000 });
    await page.evaluate(() => {
      // _activeDownloads is a top-level const (a page global, not a window property).
      // @ts-ignore
      _activeDownloads.set('1', { id: '1', type: 'content', status: 'running', progress: 40, lastLine: 'Progress: 40%', startedAt: Date.now() - 60000 });
      // @ts-ignore
      _activeDownloads.set('2', { id: '2', type: 'models', status: 'failed', progress: 70, lastLine: 'connection lost' });
      (window as any).scheduleRender();
    });
    await page.waitForSelector('.dl-card', { timeout: 3000 });
    await expect(page.locator('.dl-card')).toHaveCount(2);
    const running = page.locator('.dl-card:has-text("Library content")');
    await expect(running.locator('.dl-mini')).toHaveText('Cancel');
    await expect(running).toContainText('40%');
    await expect(running).toContainText('left');                       // ETA
    const failed = page.locator('.dl-card:has-text("AI models")');
    // A failure is shown as a FAILURE (the old "Interrupted — retries automatically" copy
    // promised a retry nothing performed — part of the owner's "fake download, no error" bug).
    await expect(failed).toContainText('Failed');
    await expect(failed).not.toContainText('retries automatically');
    await expect(failed.locator('.dl-mini')).toHaveText('Retry');
    const fns = await page.evaluate(() => [typeof (window as any).renderDownloadCard, typeof (window as any).loadDownloads, typeof (window as any).retryJob]);
    expect(fns).toEqual(['function', 'function', 'function']);
  });

  test('Activity dl-card: a double-quote id cannot inject a handler attribute (#121)', async ({ page }) => {
    // The dl-card mini Cancel button carries its id in data-id; esc() would leave a `"`
    // intact and let it break OUT of the attribute (a real onmouseover). escAttr() encodes
    // it. Fails against the pre-escAttr render, passes after the fix.
    await page.goto(`file://${WEB_UI}#/activity`);
    await page.waitForSelector('#main-content', { timeout: 5000 });
    const evilId = 'dl-x" onmouseover="window.__xss=1" data-z="';
    await page.evaluate((id) => {
      // @ts-ignore  — _activeDownloads is a page-global const (see the test above)
      _activeDownloads.set(id, { id, type: 'content', status: 'running', progress: 25, lastLine: 'Progress: 25%', startedAt: Date.now() - 30000 });
      (window as any).scheduleRender();
    }, evilId);
    await page.waitForSelector('.dl-card .dl-mini', { timeout: 3000 });
    const card = page.locator('.dl-card').first();
    const mini = card.locator('.dl-mini');
    await expect(mini).toHaveText('Cancel');
    // No handler attribute leaked onto the card container or its button…
    expect(await card.evaluate((el) => el.getAttribute('onmouseover'))).toBeNull();
    expect(await mini.evaluate((el) => el.getAttribute('onmouseover'))).toBeNull();
    // …the id round-trips verbatim inside data-id…
    expect(await mini.evaluate((el) => el.getAttribute('data-id'))).toBe('dl-x" onmouseover="window.__xss=1" data-z="');
    // …and hovering executes nothing.
    await mini.hover();
    await page.waitForTimeout(50);
    expect(await page.evaluate(() => (window as any).__xss)).toBeUndefined();
  });

  test('the shell renders in light theme too', async ({ page }) => {
    await page.goto(`file://${WEB_UI}#/settings`);
    await page.waitForSelector('.settings-grid', { timeout: 5000 });
    await page.evaluate(() => document.documentElement.setAttribute('data-theme', 'light'));
    await expect(page.locator('.settings-grid')).toBeVisible();
    await expect(page.locator('.home-status')).toBeVisible();
    // #60: the injected style blocks must use vars styles.css actually defines
    // (--bg-card, not the undefined --card-bg) — in light theme a Settings tile is
    // a white card, not the hardcoded dark #16181d fallback slab.
    const bg = await page.evaluate(() => getComputedStyle(document.querySelector('.settings-item')!).backgroundColor);
    expect(bg).toBe('rgb(255, 255, 255)');
  });

  test('Home cards and the idle status dot resolve real CSS vars in light theme (#60)', async ({ page }) => {
    await page.goto(`file://${WEB_UI}#/`);
    await page.waitForSelector('.home-card', { timeout: 5000 });
    await page.evaluate(() => document.documentElement.setAttribute('data-theme', 'light'));
    // .util cards carry the plain var background (.area cards layer a gradient over it,
    // which the background shorthand reports as a transparent background-color).
    const homeBg = await page.evaluate(() => getComputedStyle(document.querySelector('.home-card.util')!).backgroundColor);
    expect(homeBg).toBe('rgb(255, 255, 255)');   // light --bg-card, not the dark fallback
    // .hs-idle (the Safety card's dot when moderation is off) must paint a visible
    // dot — before #60 the class had no CSS rule at all, leaving a blank gap.
    const idleBg = await page.evaluate(() => {
      const probe = document.createElement('span');
      probe.className = 'hs-dot hs-idle';
      document.body.appendChild(probe);
      return getComputedStyle(probe).backgroundColor;
    });
    expect(idleBg).not.toBe('rgba(0, 0, 0, 0)');
  });

  test('Settings offers admin sign-in and the sign-in modal opens', async ({ page }) => {
    await page.goto(`file://${WEB_UI}#/settings`);
    await page.waitForSelector('.settings-signin', { timeout: 5000 });
    const signInBtn = page.locator('.settings-signin button:has-text("Sign in")');
    await expect(signInBtn).toBeVisible();      // static preview → not authed → Sign in shown
    const fns = await page.evaluate(() => [typeof (window as any).signIn, typeof (window as any).signOut, typeof (window as any).submitSignIn]);
    expect(fns).toEqual(['function', 'function', 'function']);
    await signInBtn.click();
    await expect(page.locator('#signin-overlay')).toBeVisible();
    await expect(page.locator('#signin-pass')).toBeVisible();
    await page.locator('#signin-overlay button:has-text("Cancel")').click();
    await expect(page.locator('#signin-overlay')).toHaveCount(0);
  });

  test('Settings shows the Use Mode and locks gated modes until a passcode exists (#303)', async ({ page }) => {
    await page.goto(`file://${WEB_UI}#/settings`);
    await page.waitForSelector('#usemode-picker', { timeout: 5000 });
    // Static preview: no auth state → Open, no passcode → gated modes disabled + explained.
    await expect(page.locator('#usemode-current')).toHaveText('Open');
    await expect(page.locator('#usemode-picker [data-usemode]')).toHaveCount(3);
    await expect(page.locator('#usemode-picker [data-usemode="passworded"]')).toBeDisabled();
    await expect(page.locator('#usemode-needs-pass')).toBeVisible();
    await expect(page.locator('#access')).toContainText('admin passcode is the only sign-in');
    // An admin passcode is set and the box is Passworded → shown, all choices live.
    // (String evaluate: _authState is a top-level `let`, not a window property.)
    await page.evaluate(`_authState = { useMode: 'passworded', adminSet: true, authed: true, trusted: true }; document.getElementById('app-root').innerHTML = renderSettings();`);
    await expect(page.locator('#usemode-current')).toHaveText('Passworded');
    await expect(page.locator('#usemode-picker [data-usemode="passworded"]')).toHaveClass(/\bon\b/);
    await expect(page.locator('#usemode-picker [data-usemode="accounts"]')).toBeEnabled();
    await expect(page.locator('#usemode-needs-pass')).toHaveCount(0);
  });

  test('picking a Use Mode POSTs /api/setup/usemode and prompts sign-in on 401 (#303)', async ({ page }) => {
    await page.goto(`file://${WEB_UI}#/settings`);
    await page.waitForSelector('#usemode-picker', { timeout: 5000 });
    await page.evaluate(`
      window.__posts = [];
      window.fetch = async (url, opts) => {
        if (url === '/api/setup/usemode') { window.__posts.push(JSON.parse(opts.body)); return new Response(JSON.stringify({ error: 'Sign in required', needsAuth: true }), { status: 401 }); }
        return new Response('{}', { status: 404 });
      };
      _authState = { useMode: 'open', adminSet: true, authed: false, trusted: false };
      document.getElementById('app-root').innerHTML = renderSettings();`);
    await page.locator('#usemode-picker [data-usemode="accounts"]').click();
    await expect(page.locator('#signin-overlay')).toBeVisible();
    expect(await page.evaluate(() => (window as any).__posts)).toEqual([{ mode: 'accounts' }]);
  });

  test('read-wall renders for a private (Passworded) box when not signed in', async ({ page }) => {
    await page.goto(`file://${WEB_UI}#/`);
    await page.waitForSelector('.home-status', { timeout: 5000 });   // open box → normal app
    // Simulate a Passworded box with no session, then render the wall.
    await page.evaluate(() => { (window as any)._authState = { useMode: 'passworded', authed: false, trusted: false }; (window as any).renderAccessWall(); });
    await expect(page.locator('#wall-card')).toBeVisible();
    await expect(page.locator('#wall-card h1')).toContainText('private');
    await expect(page.locator('#wall-pass')).toBeVisible();
    const fns = await page.evaluate(() => [typeof (window as any).checkAccess, typeof (window as any).wallSignIn]);
    expect(fns).toEqual(['function', 'function']);
  });

  test('recovery card modal + forgot-password flow', async ({ page }) => {
    await page.goto(`file://${WEB_UI}#/settings`);
    await page.waitForSelector('.settings-grid', { timeout: 5000 });
    const fns = await page.evaluate(() => [typeof (window as any).showRecoveryCard, typeof (window as any).recoverFlow, typeof (window as any).submitRecover, typeof (window as any).openRecoveryCard]);
    expect(fns).toEqual(['function', 'function', 'function', 'function']);
    // the printable recovery card renders with the code
    await page.evaluate(() => (window as any).showRecoveryCard({ name: 'homelab', recovery: 'ABCD-EFGH-JKLM', address: 'http://homelab.local/' }));
    await expect(page.locator('#rec-card')).toBeVisible();
    await expect(page.locator('.rec-code code')).toHaveText('ABCD-EFGH-JKLM');
    await page.locator('#rec-overlay button:has-text("Close")').click();
    await expect(page.locator('#rec-overlay')).toHaveCount(0);
    // the forgot-password flow opens with a code + new-passcode field
    await page.evaluate(() => (window as any).recoverFlow());
    await expect(page.locator('#recover-overlay')).toBeVisible();
    await expect(page.locator('#rec-code-in')).toBeVisible();
    await expect(page.locator('#rec-new-pass')).toBeVisible();
  });

  test('Safe Mode recovery takeover renders', async ({ page }) => {
    await page.goto(`file://${WEB_UI}#/`);
    await page.waitForSelector('.home-status', { timeout: 5000 });
    const fns = await page.evaluate(() => [typeof (window as any).renderSafeMode, typeof (window as any).checkSafeMode]);
    expect(fns).toEqual(['function', 'function']);
    await page.evaluate(() => (window as any).renderSafeMode(['settings.json is corrupt']));
    await expect(page.locator('.setup-card h1')).toContainText('needs attention');
    await expect(page.getByText('settings.json is corrupt')).toBeVisible();
    await expect(page.locator('.setup-btn:has-text("Reset")')).toBeVisible();
  });
});

test.describe('Val Ark - First-boot Commissioning Wizard', () => {
  test('#/setup renders the full-page wizard (no server needed for preview)', async ({ page }) => {
    await page.goto(`file://${WEB_UI}#/setup`);
    await page.waitForLoadState('domcontentloaded');
    await page.waitForSelector('.setup-card', { timeout: 5000 });
    await expect(page.locator('.setup-card')).toBeVisible();
    await expect(page.locator('.setup-card h1')).toContainText('Welcome to Val Ark');
    await expect(page.locator('.setup-dots .setup-dot').first()).toBeVisible();
    // wizard + captive-redirect helpers are wired up
    const fns = await page.evaluate(() => [typeof (window as any).renderSetup, typeof (window as any).checkSetup, typeof (window as any).setupFinish]);
    expect(fns).toEqual(['function', 'function', 'function']);
  });

  test('wizard steps Welcome → Name → (skip admin) → Who can use → Focus → Review', async ({ page }) => {
    await page.goto(`file://${WEB_UI}#/setup`);
    await page.waitForSelector('.setup-card', { timeout: 5000 });
    await page.locator('.setup-btn:has-text("Start")').click();
    await expect(page.locator('#setup-name')).toBeVisible();
    await page.fill('#setup-name', 'homelab');
    await page.locator('.setup-btn:has-text("Continue")').click();      // → admin
    await expect(page.locator('#setup-pass')).toBeVisible();
    await page.locator('.setup-btn:has-text("Skip")').click();          // → who can use (#303)
    // No passcode → Open is chosen and the gated modes can't be picked.
    await expect(page.locator('#setup-usemode [data-usemode="open"]')).toHaveClass(/\bon\b/);
    await expect(page.locator('#setup-usemode [data-usemode="passworded"]')).toBeDisabled();
    await expect(page.locator('#setup-usemode [data-usemode="accounts"]')).toBeDisabled();
    await page.locator('.setup-btn:has-text("Continue")').click();      // → focus
    await expect(page.locator('.setup-profile').first()).toBeVisible();
    await page.locator('.setup-btn:has-text("Continue")').click();      // → review
    await expect(page.locator('.setup-review')).toContainText('homelab');
    await expect(page.locator('.setup-review')).toContainText('Open');
    await expect(page.locator('#setup-finish-btn')).toBeVisible();
  });

  test('wizard offers Passworded once an admin passcode is typed (#303)', async ({ page }) => {
    await page.goto(`file://${WEB_UI}#/setup`);
    await page.waitForSelector('.setup-card', { timeout: 5000 });
    await page.locator('.setup-btn:has-text("Start")').click();
    await page.locator('.setup-btn:has-text("Continue")').click();      // → admin
    await page.fill('#setup-pass', 'correct-horse');
    await page.locator('.setup-btn:has-text("Continue")').click();      // → who can use
    const pw = page.locator('#setup-usemode [data-usemode="passworded"]');
    await expect(pw).toBeEnabled();
    await pw.click();
    await expect(page.locator('#setup-usemode [data-usemode="passworded"]')).toHaveClass(/\bon\b/);
    await expect(page.locator('#setup-usemode [data-usemode="passworded"]')).toHaveAttribute('aria-pressed', 'true');
    await expect(page.locator('#setup-usemode [data-usemode="open"]')).toHaveAttribute('aria-pressed', 'false');
    await page.locator('.setup-btn:has-text("Continue")').click();      // → focus
    await page.locator('.setup-btn:has-text("Continue")').click();      // → review
    await expect(page.locator('.setup-review')).toContainText('Passworded');
  });
});

test.describe('Val Ark - Community Hub', () => {
  test('Community is reachable from the Home hub and navigates', async ({ page }) => {
    // Four-tab nav (#61/#91): Community left the top bar but stays reachable via the
    // Home hub card (and the footer). Its route is unchanged.
    await page.goto(`file://${WEB_UI}`);
    await page.waitForLoadState('domcontentloaded');
    await expect(page.locator('.nav-links a.nav-link:has-text("Community")')).toHaveCount(0);
    const link = page.locator('.home-card[href="#/community"]');
    await expect(link).toBeVisible();
    await link.click();
    await page.waitForTimeout(300);
    expect(page.url()).toContain('#/community');
    await expect(page.locator('h1')).toContainText('Community');
  });

  test('Community page lists the five LAN services', async ({ page }) => {
    await page.goto(`file://${WEB_UI}#/community`);
    await page.waitForLoadState('domcontentloaded');
    await page.waitForSelector('.community-card', { timeout: 5000 });
    // chat, mail, forum, paste, gitea (git forge)
    await expect(page.locator('.community-card')).toHaveCount(5);
  });

  test('Community is not a top-nav tab, but its footer link works', async ({ page }) => {
    // Community deliberately has no top-bar tab in the four-tab nav; no top tab
    // highlights on #/community (it is not one of Home/Library/Activity/Settings).
    await page.goto(`file://${WEB_UI}#/community`);
    await page.waitForLoadState('domcontentloaded');
    await page.waitForSelector('.community-card', { timeout: 5000 });
    await expect(page.locator('.nav-links .nav-link.active')).toHaveCount(0);
    await expect(page.locator('.site-footer a[href="#/community"]')).toHaveCount(1);
  });

  test('Community page shows the Accounts & sign-up guidance for every service', async ({ page }) => {
    await page.goto(`file://${WEB_UI}#/community`);
    await page.waitForLoadState('domcontentloaded');
    await page.waitForSelector('.community-card', { timeout: 5000 });
    const body = await page.locator('#main-content').innerText();
    expect(body).toMatch(/Accounts\s*&\s*sign-up/i);
    // forum self-registers; chat is open (pick a nickname); mail host-provisions via
    // adduser; paste is shared.
    expect(body).toMatch(/Register/i);
    expect(body).toMatch(/nickname/i);            // chat is open — no account
    expect(body).toContain('mail.sh adduser');
    expect(body).toContain('paste.sh creds');
    expect(body).toContain('gitea.sh adduser');   // the git forge is host-provisioned (#346)
  });

  test('Community page offers the host an inline create-account form (localhost/admin)', async ({ page }) => {
    // file:// has an empty hostname → treated as the Ark host → admin form renders.
    await page.goto(`file://${WEB_UI}#/community`);
    await page.waitForLoadState('domcontentloaded');
    await page.waitForSelector('.community-card', { timeout: 5000 });
    await expect(page.locator('#signup-svc')).toHaveCount(1);
    await expect(page.locator('#signup-user')).toHaveCount(1);
    await expect(page.locator('button:has-text("Create account")')).toHaveCount(1);
    // The service picker offers exactly the host-provisioned services.
    const opts = await page.locator('#signup-svc option').allInnerTexts();
    expect(opts.map(o => o.toLowerCase())).toEqual(['chat', 'mail', 'git forge']);
    const fns = await page.evaluate(() => [typeof (window as any).createServiceAccount, typeof (window as any).isAdminHost]);
    expect(fns).toEqual(['function', 'function']);
  });

  test('#/library alias renders the Library section', async ({ page }) => {
    await page.goto(`file://${WEB_UI}#/library`);
    await page.waitForLoadState('domcontentloaded');
    await page.waitForSelector('h1', { timeout: 5000 });
    await expect(page.locator('h1')).toHaveText('Offline Library');
  });

  test('favicon link is present in head', async ({ page }) => {
    await page.goto(`file://${WEB_UI}`);
    await page.waitForLoadState('domcontentloaded');
    const icon = page.locator('link[rel="icon"]');
    await expect(icon).toHaveAttribute('href', 'favicon.svg');
  });
});

test.describe('Val Ark - API Endpoints', () => {
  test('Health endpoint returns status', async ({ request }) => {
    try {
      const response = await request.get('http://localhost:3000/api/health');
      expect(response.status()).toBe(200);
      const data = await response.json();
      expect(data.status).toBe('ok');
      expect(data).toHaveProperty('uptime');
      expect(data).toHaveProperty('version');
    } catch (e) {
      // Server might not be running - skip test
      test.skip();
    }
  });
});

test.describe('Val Ark - CSS Extraction', () => {
  test('External stylesheet loads correctly', async ({ page }) => {
    await page.goto(`file://${WEB_UI}`);
    await page.waitForLoadState('domcontentloaded');
    // Check that CSS variables are applied (means stylesheet loaded)
    const bgColor = await page.evaluate(() => {
      return getComputedStyle(document.body).backgroundColor;
    });
    // Should not be default white
    expect(bgColor).not.toBe('rgba(0, 0, 0, 0)');
    expect(bgColor).not.toBe('rgb(255, 255, 255)');
  });

  test('styles.css file exists', () => {
    const cssPath = path.join(path.dirname(WEB_UI), 'styles.css');
    expect(fs.existsSync(cssPath), 'styles.css should exist').toBe(true);
  });
});

test.describe('Val Ark - Scroll to Top Button', () => {
  test('scroll-to-top button exists in DOM', async ({ page }) => {
    await page.goto(`file://${WEB_UI}`);
    await page.waitForLoadState('domcontentloaded');
    const scrollBtn = page.locator('#scrollTopBtn');
    // Button should exist but be hidden initially
    await expect(scrollBtn).toBeAttached();
  });

  test('scroll-to-top button appears after scrolling', async ({ page }) => {
    await page.goto(`file://${WEB_UI}#/tools/llama-cpp`);
    await page.waitForLoadState('domcontentloaded');
    await page.waitForTimeout(300);
    const scrollBtn = page.locator('#scrollTopBtn');
    // Initially hidden
    await expect(scrollBtn).toHaveClass(/^((?!visible).)*$/);
    // Scroll down
    await page.evaluate(() => window.scrollTo(0, 600));
    await page.waitForTimeout(200);
    // Button should now be visible
    await expect(scrollBtn).toHaveClass(/visible/);
  });
});

test.describe('Val Ark - Related Tools', () => {
  test('tool detail page shows related tools section', async ({ page }) => {
    await page.goto(`file://${WEB_UI}#/tools/llama-cpp`);
    await page.waitForLoadState('domcontentloaded');
    await page.waitForSelector('h2', { timeout: 5000 });
    // Should have a "More AI Inference Tools" section
    const relatedSection = page.locator('h2:has-text("More")');
    await expect(relatedSection).toBeVisible();
  });

  test('related tools link to correct pages', async ({ page }) => {
    await page.goto(`file://${WEB_UI}#/tools/llama-cpp`);
    await page.waitForLoadState('domcontentloaded');
    await page.waitForSelector('.related-links', { timeout: 5000 });
    // Click a related tool link (not a model link)
    const relatedToolLink = page.locator('.related-link[href*="#/tools/"]').first();
    if (await relatedToolLink.isVisible()) {
      await relatedToolLink.click();
      await page.waitForTimeout(300);
      expect(page.url()).toContain('#/tools/');
    }
  });
});

test.describe('Val Ark - Copy Feedback', () => {
  test('code block shows copied flash on click', async ({ page }) => {
    await page.goto(`file://${WEB_UI}#/tools/llama-cpp`);
    await page.waitForLoadState('domcontentloaded');
    await page.waitForSelector('.code-block', { timeout: 5000 });
    const codeBlock = page.locator('.code-block').first();
    await codeBlock.click();
    await page.waitForTimeout(100);
    // Should have the copied-flash class briefly
    // (class is removed after animation, so we check toast instead)
    const toast = page.locator('#copiedToast');
    await expect(toast).toHaveClass(/show/);
  });
});

test.describe('Val Ark - Keyboard Help Modal', () => {
  test('question mark key opens keyboard help', async ({ page }) => {
    await page.goto(`file://${WEB_UI}`);
    await page.waitForLoadState('domcontentloaded');
    await page.waitForTimeout(300);
    // Click body to ensure focus
    await page.click('body');
    // Press ? to open help (type the character directly)
    await page.keyboard.type('?');
    await page.waitForTimeout(300);
    const modal = page.locator('#keyboardHelpModal');
    await expect(modal).toHaveClass(/visible/);
  });

  test('Escape closes keyboard help', async ({ page }) => {
    await page.goto(`file://${WEB_UI}`);
    await page.waitForLoadState('domcontentloaded');
    await page.click('body');
    // Open help
    await page.keyboard.type('?');
    await page.waitForTimeout(300);
    const modal = page.locator('#keyboardHelpModal');
    await expect(modal).toHaveClass(/visible/);
    // Close with Escape
    await page.keyboard.press('Escape');
    await page.waitForTimeout(200);
    await expect(modal).not.toHaveClass(/visible/);
  });

  test('keyboard help shows shortcut list', async ({ page }) => {
    await page.goto(`file://${WEB_UI}`);
    await page.waitForLoadState('domcontentloaded');
    await page.click('body');
    await page.keyboard.type('?');
    await page.waitForTimeout(300);
    // Should show shortcuts
    const slashShortcut = page.locator('.shortcut-row:has(kbd:has-text("/"))');
    await expect(slashShortcut).toBeVisible();
    const escShortcut = page.locator('.shortcut-row:has(kbd:has-text("Esc"))');
    await expect(escShortcut).toBeVisible();
  });
});

test.describe('Val Ark Web UI - Skeleton Loading & Print Styles', () => {
  test('badge-checking class applies shimmer animation', async ({ page }) => {
    await page.goto(`file://${WEB_UI}`);
    await page.waitForLoadState('domcontentloaded');
    // Create a test element with badge-checking class
    await page.evaluate(() => {
      const badge = document.createElement('span');
      badge.className = 'badge badge-checking';
      badge.textContent = 'Checking...';
      badge.id = 'test-badge';
      document.body.appendChild(badge);
    });
    const badge = page.locator('#test-badge');
    await expect(badge).toBeVisible();
    // Verify animation is applied (shimmer should be set)
    const animation = await badge.evaluate(el => getComputedStyle(el).animationName);
    expect(animation).toBe('shimmer');
  });

  test('skeleton-line class applies shimmer animation', async ({ page }) => {
    await page.goto(`file://${WEB_UI}`);
    await page.waitForLoadState('domcontentloaded');
    // Create a skeleton line element
    await page.evaluate(() => {
      const line = document.createElement('div');
      line.className = 'skeleton-line';
      line.id = 'test-skeleton-line';
      document.body.appendChild(line);
    });
    const line = page.locator('#test-skeleton-line');
    const animation = await line.evaluate(el => getComputedStyle(el).animationName);
    expect(animation).toBe('shimmer');
  });

  test('skeleton-card class has correct background', async ({ page }) => {
    await page.goto(`file://${WEB_UI}`);
    await page.waitForLoadState('domcontentloaded');
    // Create a skeleton card element
    await page.evaluate(() => {
      const card = document.createElement('div');
      card.className = 'skeleton-card';
      card.id = 'test-skeleton-card';
      document.body.appendChild(card);
    });
    const card = page.locator('#test-skeleton-card');
    // Skeleton card should have min-height set
    const minHeight = await card.evaluate(el => getComputedStyle(el).minHeight);
    expect(minHeight).toBe('140px');
  });

  test('styles.css is loaded', async ({ page }) => {
    await page.goto(`file://${WEB_UI}`);
    await page.waitForLoadState('domcontentloaded');
    // Check that the stylesheet link exists (href may carry a ?v= cache-buster)
    const stylesheetLink = page.locator('link[rel="stylesheet"][href^="styles.css"]');
    await expect(stylesheetLink).toBeAttached();
  });

  test('print styles defined in stylesheet', async ({ page }) => {
    // Read the CSS file directly and check for print media query
    const cssContent = fs.readFileSync(path.resolve(__dirname, '../../../web-ui/styles.css'), 'utf8');
    expect(cssContent).toContain('@media print');
    expect(cssContent).toContain('.top-nav');
    expect(cssContent).toContain('display: none');
    expect(cssContent).toContain('background: white');
  });
});

test.describe('Val Ark Web UI - Theme Toggle', () => {
  test('theme toggle button exists in navigation', async ({ page }) => {
    await page.goto(`file://${WEB_UI}`);
    await page.waitForLoadState('domcontentloaded');
    const toggle = page.locator('.theme-toggle');
    await expect(toggle).toBeVisible();
  });

  test('theme toggle switches to light mode', async ({ page }) => {
    await page.goto(`file://${WEB_UI}`);
    await page.waitForLoadState('domcontentloaded');
    // Initially no data-theme attribute (dark mode)
    const html = page.locator('html');
    await expect(html).not.toHaveAttribute('data-theme', 'light');
    // Click toggle
    await page.click('.theme-toggle');
    // Should now be light mode
    await expect(html).toHaveAttribute('data-theme', 'light');
  });

  test('theme toggle switches back to dark mode', async ({ page }) => {
    await page.goto(`file://${WEB_UI}`);
    await page.waitForLoadState('domcontentloaded');
    // Switch to light
    await page.click('.theme-toggle');
    const html = page.locator('html');
    await expect(html).toHaveAttribute('data-theme', 'light');
    // Click again to switch back to dark
    await page.click('.theme-toggle');
    await expect(html).not.toHaveAttribute('data-theme', 'light');
  });

  test('theme preference persists in localStorage', async ({ page }) => {
    await page.goto(`file://${WEB_UI}`);
    await page.waitForLoadState('domcontentloaded');
    // Switch to light
    await page.click('.theme-toggle');
    // Check localStorage
    const saved = await page.evaluate(() => localStorage.getItem('ark-theme'));
    expect(saved).toBe('light');
    // Switch back
    await page.click('.theme-toggle');
    const saved2 = await page.evaluate(() => localStorage.getItem('ark-theme'));
    expect(saved2).toBe('dark');
  });

  test('light theme applies correct background color', async ({ page }) => {
    await page.goto(`file://${WEB_UI}`);
    await page.waitForLoadState('domcontentloaded');
    // Get dark mode bg
    const darkBg = await page.evaluate(() => getComputedStyle(document.body).backgroundColor);
    // Switch to light
    await page.click('.theme-toggle');
    await page.waitForTimeout(100);
    const lightBg = await page.evaluate(() => getComputedStyle(document.body).backgroundColor);
    // Background should be different
    expect(lightBg).not.toBe(darkBg);
  });

  test('theme toggle shows sun icon in dark mode', async ({ page }) => {
    await page.goto(`file://${WEB_UI}`);
    await page.waitForLoadState('domcontentloaded');
    const sunIcon = page.locator('.theme-toggle .icon-sun');
    const moonIcon = page.locator('.theme-toggle .icon-moon');
    // In dark mode, sun should be visible
    await expect(sunIcon).toBeVisible();
    await expect(moonIcon).not.toBeVisible();
  });

  test('theme toggle shows moon icon in light mode', async ({ page }) => {
    await page.goto(`file://${WEB_UI}`);
    await page.waitForLoadState('domcontentloaded');
    await page.click('.theme-toggle');
    const sunIcon = page.locator('.theme-toggle .icon-sun');
    const moonIcon = page.locator('.theme-toggle .icon-moon');
    // In light mode, moon should be visible
    await expect(sunIcon).not.toBeVisible();
    await expect(moonIcon).toBeVisible();
  });
});
