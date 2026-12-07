// The chat's idle screen — assets/chat_webview/bridge/idle_screen.js. Flutter
// runs the timer and calls `bridge.setIdleScreen`; the page fades everything
// but the message being generated, shows the background sharp and undimmed,
// reports input as `onUserActivity`, and swallows the tap that wakes it.
import { test, expect } from '@playwright/test';

const PAGE = '/assets/chat_webview/index.html';
// A 1×1 PNG: enough for #bg-layer to exist.
const BG = 'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';

async function boot(page) {
  await page.addInitScript(() => {
    window.__calls = [];
    window.flutter_inappwebview = {
      callHandler: (...args) => { window.__calls.push(args); return Promise.resolve(null); },
    };
  });
  await page.goto(PAGE);
  await page.waitForFunction(() => !!window.bridge);
  await page.evaluate(() => {
    window.__M = (id, role, text, extra = {}) => ({
      id,
      role,
      text,
      timestamp: 1767225600000,
      isUser: role === 'user',
      isAssistant: role !== 'user',
      isSystem: false,
      displayName: role === 'user' ? 'You' : 'Alice',
      isError: false,
      isHidden: false,
      isGenerating: false,
      isPostGenRunning: false,
      ...extra,
    });
    window.bridge.setMessages(JSON.stringify([
      window.__M('a1', 'assistant', 'greeting'),
      window.__M('u1', 'user', 'hello'),
    ]));
  });
  await page.waitForSelector('.message-section[data-message-id="u1"]');
  await settle(page);
}

// Lets the rows' appear animation (msgSlideIn, from opacity 0) finish, so an
// opacity read is the idle screen's and not the animation's.
const settle = (page) => page.waitForTimeout(400);

const opacityOf = (page, id) => page.evaluate((id) => {
  const el = document.querySelector(`.message-section[data-message-id="${id}"]`);
  return el ? getComputedStyle(el).opacity : null;
}, id);

const activityCalls = (page) => page.evaluate(
  () => window.__calls.filter((c) => c[0] === 'onUserActivity').length,
);

test('idle hides every message; nothing is kept when nothing generates', async ({ page }) => {
  await boot(page);
  await page.evaluate(() => window.bridge.setIdleScreen(true));
  await expect.poll(() => opacityOf(page, 'a1')).toBe('0');
  await expect.poll(() => opacityOf(page, 'u1')).toBe('0');
  await page.evaluate(() => window.bridge.setIdleScreen(false));
  await expect.poll(() => opacityOf(page, 'u1')).toBe('1');
  await expect.poll(() => opacityOf(page, 'a1')).toBe('1');
});

test('the message being streamed stays, also after its run ends', async ({ page }) => {
  await boot(page);
  await page.evaluate(() => {
    window.bridge.setGenerating(true);
    window.bridge.appendMessage(JSON.stringify(
      window.__M('__streaming__', 'assistant', 'Once upon', { isTyping: true }),
    ));
  });
  await page.waitForSelector('.message-section[data-message-id="__streaming__"]');
  await settle(page);
  await page.evaluate(() => window.bridge.setIdleScreen(true));
  await expect.poll(() => opacityOf(page, 'u1')).toBe('0');
  expect(await opacityOf(page, '__streaming__')).toBe('1');
  // The run ends while the chat is idle: the reply stays readable.
  await page.evaluate(() => window.bridge.setGenerating(false));
  await page.waitForTimeout(500);
  expect(await opacityOf(page, '__streaming__')).toBe('1');
  expect(await opacityOf(page, 'u1')).toBe('0');
});

test('a regeneration keeps the last message', async ({ page }) => {
  await boot(page);
  await page.evaluate(() => {
    window.bridge.setMessages(JSON.stringify([
      window.__M('u1', 'user', 'hello'),
      window.__M('a2', 'assistant', 'old reply'),
    ]));
  });
  await settle(page);
  await page.evaluate(() => {
    window.bridge.setGenerating(true);
    window.bridge.setIdleScreen(true);
  });
  await expect.poll(() => opacityOf(page, 'u1')).toBe('0');
  expect(await opacityOf(page, 'a2')).toBe('1');
});

test('the background shows sharp and undimmed while idle', async ({ page }) => {
  await boot(page);
  await page.evaluate((bg) => {
    window.bridge.applyTheme(JSON.stringify({ 'bg-dim': '0.50' }));
    window.bridge.setBackgroundImage(bg, 12);
  }, BG);
  expect(await page.$('#bg-idle-layer')).toBeNull();
  await page.evaluate(() => window.bridge.setIdleScreen(true));
  const layer = await page.evaluate((bg) => {
    const el = document.getElementById('bg-idle-layer');
    return el && {
      afterBg: el.previousElementSibling?.id,
      image: el.style.backgroundImage.includes(bg),
      filter: getComputedStyle(el).filter,
    };
  }, BG);
  expect(layer).toEqual({ afterBg: 'bg-layer', image: true, filter: 'none' });
  await expect.poll(() => page.evaluate(
    () => getComputedStyle(document.getElementById('bg-idle-layer')).opacity,
  )).toBe('1');
  await page.evaluate(() => window.bridge.setIdleScreen(false));
  await expect.poll(() => page.evaluate(
    () => getComputedStyle(document.getElementById('bg-idle-layer')).opacity,
  )).toBe('0');
});

test('the waking tap wakes the chat, is reported, and lands on nothing', async ({ page }) => {
  await boot(page);
  await page.evaluate(() => {
    window.__clicks = 0;
    document.getElementById('chat-container')
      .addEventListener('click', () => { window.__clicks++; });
  });
  await page.evaluate(() => window.bridge.setIdleScreen(true));
  await expect.poll(() => opacityOf(page, 'u1')).toBe('0');
  const before = await activityCalls(page);
  const box = await page.locator('.message-section[data-message-id="u1"]').boundingBox();
  await page.mouse.click(box.x + box.width / 2, box.y + box.height / 2);
  expect(await page.evaluate(() => window.__clicks)).toBe(0);
  expect(await activityCalls(page)).toBe(before + 1);
  expect(await page.evaluate(() => window.bridge._idleScreen.idle)).toBe(false);
  await expect.poll(() => opacityOf(page, 'u1')).toBe('1');
  // Once the waking gesture is over, taps land again.
  await page.waitForTimeout(1000);
  await page.mouse.click(box.x + box.width / 2, box.y + box.height / 2);
  expect(await page.evaluate(() => window.__clicks)).toBe(1);
});

test('input while awake is reported, throttled', async ({ page }) => {
  await boot(page);
  await page.waitForTimeout(1100);
  const before = await activityCalls(page);
  await page.keyboard.press('a');
  await page.keyboard.press('b');
  await page.keyboard.press('c');
  expect(await activityCalls(page)).toBe(before + 1);
});
