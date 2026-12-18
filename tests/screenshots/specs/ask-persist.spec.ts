import { test, expect } from '@playwright/test';

// Home "Ask Val Ark" card: a status refresh (Kiwix "starting" → running, the banner, any
// scheduleRender) rebuilds the whole Home page. A finished answer and a half-typed question
// must survive that; only a new question replaces the answer. /api/status/ask and /api/ask
// are stubbed so the test is offline and independent of any model on the box.
const BASE_URL = process.env.VALARK_TEST_URL || 'http://localhost:3001';
const ANSWER = 'Plug the disk in, then open Settings and choose Storage.';

async function stubAsk(page) {
  await page.route('**/api/status/ask', (route) =>
    route.fulfill({ status: 200, contentType: 'application/json', body: JSON.stringify({ ready: true }) }));
  const sse = ANSWER.split(' ').map((w, i) => `event: token\ndata: ${JSON.stringify({ t: (i ? ' ' : '') + w })}\n\n`).join('')
    + 'event: done\ndata: {}\n\n';
  await page.route('**/api/ask', (route) =>
    route.fulfill({ status: 200, contentType: 'text/event-stream', body: sse }));
}

// What the Kiwix poll does when the library finishes loading: new status, then a repaint.
async function statusFlip(page) {
  await page.evaluate(() => {
    // @ts-ignore page globals
    _kiwixStatus = { state: 'running', running: true, starting: false, files: 3 };
    // @ts-ignore
    router();
  });
}

test.describe('Ask Val Ark survives Home re-renders', () => {
  test('a completed answer and its question stay after a status refresh', async ({ page }) => {
    await stubAsk(page);
    await page.goto(BASE_URL + '/#/', { waitUntil: 'load' });
    const input = page.locator('#askInput');
    await expect(input).toBeEnabled();
    await input.fill('How do I add a disk?');
    await page.locator('#askBtn').click();
    await expect(page.locator('#askAnswer')).toHaveText(ANSWER);

    await statusFlip(page);
    await statusFlip(page);   // and a second refresh for good measure

    await expect(page.locator('#askAnswer')).toBeVisible();
    await expect(page.locator('#askAnswer')).toHaveText(ANSWER);
    await expect(page.locator('#askAnswer')).toHaveClass('ask-answer');
    await expect(page.locator('#askInput')).toHaveValue('How do I add a disk?');
    await expect(page.locator('#askBtn')).toBeEnabled();
    await expect(page.locator('#askBtn')).toHaveText('Ask');
  });

  test('a question still being typed is kept across a refresh', async ({ page }) => {
    await stubAsk(page);
    await page.goto(BASE_URL + '/#/', { waitUntil: 'load' });
    await expect(page.locator('#askInput')).toBeEnabled();
    await page.locator('#askInput').fill('What is on this bo');
    await statusFlip(page);
    await expect(page.locator('#askInput')).toHaveValue('What is on this bo');
    await expect(page.locator('#askAnswer')).toBeHidden();
  });

  test('only a new question replaces the answer', async ({ page }) => {
    await stubAsk(page);
    await page.goto(BASE_URL + '/#/', { waitUntil: 'load' });
    await expect(page.locator('#askInput')).toBeEnabled();
    await page.locator('#askInput').fill('first');
    await page.locator('#askBtn').click();
    await expect(page.locator('#askAnswer')).toHaveText(ANSWER);
    await page.unroute('**/api/ask');
    await page.route('**/api/ask', (route) => route.fulfill({ status: 200, contentType: 'text/event-stream',
      body: 'event: token\ndata: {"t":"Second answer."}\n\nevent: done\ndata: {}\n\n' }));
    await page.locator('#askInput').fill('second');
    await page.locator('#askBtn').click();
    await expect(page.locator('#askAnswer')).toHaveText('Second answer.');
    await statusFlip(page);
    await expect(page.locator('#askAnswer')).toHaveText('Second answer.');
    await expect(page.locator('#askInput')).toHaveValue('second');
  });
});
