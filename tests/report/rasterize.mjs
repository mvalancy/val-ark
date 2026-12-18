#!/usr/bin/env node
// Val Ark - SVG -> PNG for the CI visuals (issue #487). Zero new dependencies: it reuses the
// Chromium that the Playwright suite already installs (tests/screenshots/node_modules).
// PNGs are what release notes and chat tools can embed; SVGs stay the source of truth.
//
// Usage: node tests/report/rasterize.mjs <dir>   (renders every <dir>/*.svg to <dir>/*.png)
// Fail-soft by design: exits 0 with a note when Playwright is missing, so a render problem
// never reds the gate; the SVGs and markdown are already written by visuals.py.
import fs from 'fs';
import path from 'path';
import { createRequire } from 'module';
import { fileURLToPath } from 'url';

const here = path.dirname(fileURLToPath(import.meta.url));
const dir = path.resolve(process.argv[2] || path.join(here, '..', 'results', 'visuals'));
let chromium;
try {
  const req = createRequire(path.join(here, '..', 'screenshots', 'package.json'));
  ({ chromium } = req('@playwright/test'));
} catch (e) {
  console.log('rasterize: Playwright not installed, skipping PNGs');
  process.exit(0);
}
try {
  const browser = await chromium.launch();
  const page = await browser.newPage({ deviceScaleFactor: 1 });
  // Freeze the entrance animations so the PNG shows the finished picture.
  await page.emulateMedia({ reducedMotion: 'reduce', colorScheme: 'light' });
  let n = 0;
  for (const f of fs.readdirSync(dir).filter((x) => x.endsWith('.svg'))) {
    const svg = fs.readFileSync(path.join(dir, f), 'utf8');
    const m = svg.match(/viewBox="0 0 (\d+) (\d+)"/);
    if (!m) continue;
    await page.setViewportSize({ width: +m[1], height: +m[2] });
    await page.setContent(`<!doctype html><body style="margin:0;background:transparent">${svg}</body>`);
    await page.screenshot({ path: path.join(dir, f.replace(/\.svg$/, '.png')), omitBackground: true });
    n++;
  }
  await browser.close();
  console.log(`rasterize: ${n} PNG(s) in ${dir}`);
} catch (e) {
  console.log(`rasterize: skipped (${String(e.message || e).split('\n')[0]})`);
}
