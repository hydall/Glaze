// A pending image block in a chat that is doing nothing.
//
// Nothing is going to draw it, so "Image queued…" would stay up forever with
// no way out. After a short grace it says so and offers to generate; while any
// work is running it stays queued or generating.
import { test, expect } from '@playwright/test';

const PAGE = '/assets/chat_webview/index.html';
const PENDING = 'Here: [IMG:GEN:a cat on a windowsill]';

async function render(page, text) {
  await page.evaluate((body) => {
    window.__calls = [];
    window.bridge._sendToFlutter = (name, args) =>
      window.__calls.push({ name, args });
    window.bridge.setMessages(JSON.stringify([{
      id: 'm1',
      role: 'assistant',
      text: body,
      timestamp: 1767225600000,
      isUser: false,
      isAssistant: true,
      displayName: 'Alice',
    }]));
  }, text);
}

const visible = (page, selector) =>
  page.evaluate((sel) => {
    const root = document.querySelector('.message-content')
      .shadowRoot;
    const block = root.querySelector('.imggen-loading');
    const el = block.shadowRoot.querySelector(sel);
    return getComputedStyle(el).display !== 'none';
  }, selector);

test.beforeEach(async ({ page }) => {
  await page.goto(PAGE);
  await page.waitForFunction(() => !!window.bridge);
});

test('an idle chat offers to generate the block', async ({ page }) => {
  await render(page, PENDING);
  // Not at once: a reply that just ended has its image stage still to come.
  expect(await visible(page, '.imggen-queued-hint')).toBe(true);
  expect(await visible(page, '.imggen-generate-btn')).toBe(false);

  await page.waitForTimeout(3400);
  expect(await visible(page, '.imggen-queued-hint')).toBe(false);
  expect(await visible(page, '.imggen-stalled-hint')).toBe(true);

  await page.locator('.imggen-generate-btn').click();
  const call = await page.evaluate(() =>
    window.__calls.find((c) => c.name === 'onImgRetry'));
  expect(call.args).toEqual(['a cat on a windowsill', 'm1', 0]);

  // The generation it starts takes the mark off again.
  await page.evaluate(() => window.bridge.setImageGenerating(true));
  expect(await visible(page, '.imggen-generate-btn')).toBe(false);
  expect(await visible(page, '.imggen-loading-hint')).toBe(true);
});

test('a block waiting for running work stays queued', async ({ page }) => {
  await page.evaluate(() => window.bridge.setPostGenRunning(true));
  await render(page, PENDING);
  await page.waitForTimeout(3400);
  expect(await visible(page, '.imggen-queued-hint')).toBe(true);
  expect(await visible(page, '.imggen-generate-btn')).toBe(false);
});
