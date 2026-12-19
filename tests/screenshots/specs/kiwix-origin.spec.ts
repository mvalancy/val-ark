import { test, expect } from '@playwright/test';
import { spawn, ChildProcess } from 'child_process';
import * as http from 'http';
import * as net from 'net';
import * as os from 'os';
import * as fs from 'fs';
import * as path from 'path';

// The offline library is served from its OWN origin (#327). This spec starts its own
// server.js (kiwix enabled, its own ports) in front of a kiwix upstream and drives a
// real browser through it, as the Admin (the browser is on the box: localhost):
//   - the Library page embeds the reader cross-origin, and the reader works in the frame
//     (it reads its own article frame, which needs same-origin access within the library);
//   - a script inside library content cannot read the Val Ark API, and its POSTs are 403;
//   - an old /kiwix/... link on the Val Ark origin lands on the library origin.
// Upstream: a REAL kiwix-serve when VALARK_TEST_KIWIX_SERVE + VALARK_TEST_ZIM are set
// (search + article through the real viewer), otherwise a small stand-in that behaves like
// the viewer (CI has no kiwix binary).

const ROOT = path.resolve(__dirname, '../../..');
const REAL_BIN = process.env.VALARK_TEST_KIWIX_SERVE || '';
const REAL_ZIM = process.env.VALARK_TEST_ZIM || '';
const REAL = !!(REAL_BIN && REAL_ZIM && fs.existsSync(REAL_BIN) && fs.existsSync(REAL_ZIM));
const QUERY = process.env.VALARK_TEST_ZIM_QUERY || 'Charles';

function freePort(): Promise<number> {
  return new Promise((resolve, reject) => {
    const s = net.createServer();
    s.once('error', reject);
    s.listen(0, '127.0.0.1', () => { const p = (s.address() as net.AddressInfo).port; s.close(() => resolve(p)); });
  });
}
async function waitFor(fn: () => Promise<boolean>, ms = 20000) {
  const end = Date.now() + ms;
  while (Date.now() < end) { if (await fn().catch(() => false)) return true; await new Promise(r => setTimeout(r, 250)); }
  return false;
}
function getText(url: string): Promise<string> {
  return new Promise((resolve, reject) => {
    http.get(url, (r) => { let s = ''; r.on('data', d => s += d); r.on('end', () => resolve(s)); }).on('error', reject);
  });
}

let PORT = 0, KPORT = 0, KINT = 0;
let MAIN = '', LIB = '';
let srv: ChildProcess | null = null, kiwix: ChildProcess | null = null;
let stub: http.Server | null = null;
let tmp = '';

test.describe.configure({ mode: 'serial' });

test.beforeAll(async () => {
  PORT = await freePort(); KPORT = await freePort(); KINT = await freePort();
  const HPORT = await freePort(), KHPORT = await freePort();
  MAIN = `http://localhost:${PORT}`; LIB = `http://localhost:${KPORT}`;
  tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'valark-kiwix-origin-'));
  if (REAL) {
    kiwix = spawn(REAL_BIN, ['--port', String(KINT), '--address', '127.0.0.1', '--urlRootLocation', '/kiwix', REAL_ZIM], { stdio: 'ignore' });
  } else {
    // Stand-in viewer: the outer page reads its article frame's title (same-origin access,
    // like kiwix-serve's viewer); the article runs a script, like any ZIM page may.
    stub = http.createServer((req, res) => {
      const u = req.url || '/';
      let body = '';
      if (u.startsWith('/kiwix/viewer')) {
        body = `<!doctype html><title>Library viewer</title><div id="saw">waiting</div>
<iframe id="content_iframe" src="/kiwix/content/book/A/Article"></iframe>
<script>const f=document.getElementById('content_iframe');f.onload=()=>{document.getElementById('saw').textContent='VIEWER SAW: '+f.contentDocument.title;};</script>`;
      } else if (u.startsWith('/kiwix/content/')) {
        body = `<!doctype html><title>Stub Article</title><h1>Stub Article</h1><script>window.zimScript = 1;</script>`;
      } else {
        body = `<!doctype html><title>Library home</title><h1>Welcome to the library</h1><a href="/kiwix/viewer">viewer</a>`;
      }
      res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' });
      res.end(body);
    });
    await new Promise<void>(r => stub!.listen(KINT, '127.0.0.1', () => r()));
  }
  expect(await waitFor(async () => (await getText(`http://127.0.0.1:${KINT}/kiwix/`)).length > 0), 'kiwix upstream up').toBe(true);
  const env: NodeJS.ProcessEnv = { ...process.env, VALARK_TEST_NO_SPAWN: '1', VALARK_COMMISSIONED: '1', VALARK_BIND: '127.0.0.1',
    VALARK_WEB_PORT: String(PORT), VALARK_HTTPS_PORT: String(HPORT), VALARK_DISABLE_TLS: '1',
    VALARK_KIWIX_PORT: String(KINT), VALARK_KIWIX_WEB_PORT: String(KPORT), VALARK_KIWIX_HTTPS_PORT: String(KHPORT),
    VALARK_KIWIX_BIN: path.join(tmp, 'none'), VALARK_ZIM_DIR: path.join(tmp, 'zim'), VALARK_STATE_DIR: path.join(tmp, 'state'),
    VALARK_TOOLS_DIR: path.join(tmp, 'tools'), VALARK_MODELS_DIR: path.join(tmp, 'models') };
  delete env.VALARK_DISABLE_KIWIX;
  delete env.VALARK_TEST_FORCE_REMOTE;
  srv = spawn(process.execPath, [path.join(ROOT, 'scripts/server.js'), String(PORT)], { env, stdio: 'ignore' });
  expect(await waitFor(async () => /"running":true/.test(await getText(`${MAIN}/api/status/kiwix`))), 'server adopted kiwix').toBe(true);
  expect(await waitFor(async () => (await getText(`${LIB}/kiwix/`)).length > 0), 'library origin up').toBe(true);
});

test.afterAll(async () => {
  for (const p of [srv, kiwix]) { try { p && p.kill('SIGTERM'); } catch (_) { /* gone */ } }
  if (stub) await new Promise(r => stub!.close(() => r(null)));
  try { fs.rmSync(tmp, { recursive: true, force: true }); } catch (_) { /* best effort */ }
});

test('the Library page embeds the reader from the library origin, and it renders', async ({ page }) => {
  await page.goto(MAIN + '/#/content', { waitUntil: 'load' });
  const frameEl = page.locator('iframe#kiwixFrame');
  await expect(frameEl).toHaveCount(1, { timeout: 15000 });
  const src = await frameEl.getAttribute('src');
  expect(src, 'the frame must point at the library origin').toBe(`${LIB}/kiwix/`);
  // Framing allowed by the library's frame-ancestors: the frame's document actually loads.
  // A frame the browser refused to embed shows an error page (chrome-error://) instead.
  await expect.poll(() => page.frames().map(f => f.url()).find(u => u.startsWith(LIB)) || page.frames().map(f => f.url()).join(' '),
    { timeout: 15000 }).toMatch(new RegExp('^' + LIB.replace(/[.*+?^${}()|[\]\\]/g, '\\$&') + '/kiwix/'));
  const lib = page.frames().find(f => f.url().startsWith(LIB))!;
  await expect.poll(() => lib.evaluate(() => document.body ? document.body.innerText.length : 0), { timeout: 15000 }).toBeGreaterThan(0);
  // The Val Ark nav stays on top: the way home.
  await expect(page.locator('a.nav-logo[href="#/"]')).toBeVisible();
});

test('the reader works on its own origin (article + search)', async ({ page }) => {
  if (REAL) {
    // kiwix-serve's own viewer reads its content frame: an article, then full-text search.
    const book = path.basename(REAL_ZIM).replace(/\.zim$/i, '');
    await page.goto(`${LIB}/kiwix/viewer#${book}`, { waitUntil: 'load' });
    const content = page.frameLocator('#content_iframe');
    await expect(content.locator('body')).not.toBeEmpty({ timeout: 20000 });
    await page.goto(`${LIB}/kiwix/viewer#search?books.name=${encodeURIComponent(book)}&pattern=${encodeURIComponent(QUERY)}`, { waitUntil: 'load' });
    await expect(page.frameLocator('#content_iframe').locator(`a[href*="/kiwix/content/${book}/"]`).first()).toBeVisible({ timeout: 20000 });
    const first = page.frameLocator('#content_iframe').locator(`a[href*="/kiwix/content/${book}/"]`).first();
    await first.click();
    await expect(page.frameLocator('#content_iframe').locator('body')).toContainText(QUERY, { timeout: 20000 });
  } else {
    await page.goto(`${LIB}/kiwix/viewer`, { waitUntil: 'load' });
    await expect(page.locator('#saw')).toHaveText('VIEWER SAW: Stub Article', { timeout: 10000 });
  }
});

test('a script in library content cannot use the Val Ark API, even for the Admin', async ({ page }) => {
  const apiStatuses: number[] = [];
  page.on('response', (r) => { if (r.url().startsWith(MAIN + '/api/')) apiStatuses.push(r.status()); });
  await page.goto(`${LIB}/kiwix/`, { waitUntil: 'load' });
  const result = await page.evaluate(async (main) => {
    const out: Record<string, string> = {};
    try { const r = await fetch(main + '/api/auth/status', { credentials: 'include' }); out.read = 'read ' + r.status + ' ' + (await r.text()); }
    catch (e) { out.read = 'blocked'; }
    try { await fetch(main + '/api/maintenance/repair', { method: 'POST', mode: 'no-cors', credentials: 'include', body: '{}' }); out.post = 'sent'; }
    catch (e) { out.post = 'blocked'; }
    try { out.storage = String(localStorage.length); } catch (e) { out.storage = 'n/a'; }
    return out;
  }, MAIN);
  expect(result.read, 'the API response must not be readable from the library origin').toBe('blocked');
  await expect.poll(() => apiStatuses.length).toBeGreaterThanOrEqual(1);
  for (const s of apiStatuses) expect(s, 'the API must refuse requests from the library origin').toBe(403);
  // The Admin's session from the box is still intact (nothing changed).
  const auth = await (await page.request.get(MAIN + '/api/auth/status')).json();
  expect(auth.authed).toBe(true);
});

test('old /kiwix/ links on the Val Ark origin land on the library origin', async ({ page }) => {
  await page.goto(`${MAIN}/kiwix/viewer`, { waitUntil: 'load' });
  expect(page.url()).toMatch(new RegExp("^" + LIB + "/kiwix/"));
  // And the library origin serves nothing else: no Val Ark UI there.
  const r = await page.goto(`${LIB}/index.html`);
  expect(r && r.status()).toBe(404);
});
