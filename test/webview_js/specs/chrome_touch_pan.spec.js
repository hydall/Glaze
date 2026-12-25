// A finger dragged over the chat chrome — header, composer, its buttons — or
// over a chat too short to scroll must not reach the page (chrome/pan_guard.js).
//
// A keyboard that overlays the WebView leaves the visual viewport shorter than
// the layout viewport, and a drag with no scroller under it pans the page
// through the difference. The document scroll lock puts that back every frame,
// so on the phone the whole screen wobbled under the finger.
//
// The harness has no such keyboard, and zooming the page (the stand-in used in
// document_scroll_lock.spec.js) makes Chromium send touches that cannot be
// cancelled. So what is checked is the cancelling itself: a touchmove that was
// cancelled scrolls nothing, the visual viewport included.
import { test, expect } from '@playwright/test';

const INSET = 260;

function message(i, text) {
  return {
    id: `m${i}`, role: 'assistant', text,
    timestamp: 1767225600000, isUser: false, isAssistant: true,
    isSystem: false, isError: false, isHidden: false, isTyping: false,
    isGenerating: false, isPostGenRunning: false,
  };
}

async function open(page, { draft = '', messages = 1, pins = 1 } = {}) {
  await page.setViewportSize({ width: 412, height: 800 });
  await page.addInitScript(() => {
    // The chrome's shadow root is closed; the draft is found by its scroll.
    window.__fieldScroll = 0;
    const attach = Element.prototype.attachShadow;
    Element.prototype.attachShadow = function (init) {
      const root = attach.call(this, init);
      root.addEventListener('scroll', (e) => {
        if (e.target.tagName === 'TEXTAREA') window.__fieldScroll = e.target.scrollTop;
      }, true);
      return root;
    };
  });
  await page.goto('/assets/chat_webview/index.html');
  await page.waitForFunction(() => !!window.__glazeChrome && !!window.bridge);
  await page.evaluate(({ draft, inset, pins, msgs }) => {
    window.bridge.setMessages(JSON.stringify(msgs));
    window.bridge.setBottomPadding(inset + 130, innerHeight);
    const key = window.__glazeChrome.handshake().split(':')[0];
    window.__glazeChrome.apply(key, JSON.stringify({
      theme: { accent: [196, 42, 74, 1], fillSurface: [25, 25, 26, 0.8], blurSigma: 0 },
      layout: { safeTop: 0, safeBottom: 0, inset, viewportH: innerHeight, gutter: 0, fades: false,
        drawer: { show: false, height: 300, progress: 0 } },
      header: { show: true, title: 'Seraphina', session: 'Session #3', avatar: { initial: 'S' },
        search: { kind: 'mobile', open: false, hint: 'Search' } },
      composer: { show: true, mode: 'compose', placeholder: 'Message...',
        pins: Array.from({ length: pins }, (_, i) => ({ key: `reply:p${i}`, icon: { cp: 57521 }, tap: true })),
        send: { icon: { cp: 62754 }, tap: true, slot: false } },
      text: { v: draft, rev: 1 },
    }));
    // Last in line, so it sees what the page decided.
    window.__moves = [];
    window.addEventListener('touchmove', (e) => window.__moves.push(e.defaultPrevented), { passive: true });
  }, {
    draft, pins, inset: INSET,
    msgs: Array.from({ length: messages }, (_, i) => message(i, `message ${i}\n\nsecond paragraph`)),
  });
  await page.waitForTimeout(500);
}

/** Drags a finger from (x, y); whether each move was cancelled. */
async function drag(page, x, y, dx, dy) {
  await page.evaluate(() => { window.__moves.length = 0; });
  const cdp = await page.context().newCDPSession(page);
  const at = (p) => [{ x: x + dx * p, y: y + dy * p }];
  await cdp.send('Input.dispatchTouchEvent', { type: 'touchStart', touchPoints: at(0) });
  for (let i = 1; i <= 12; i++) {
    await cdp.send('Input.dispatchTouchEvent', { type: 'touchMove', touchPoints: at(i / 12) });
    await page.waitForTimeout(16);
  }
  await cdp.send('Input.dispatchTouchEvent', { type: 'touchEnd', touchPoints: [] });
  await page.waitForTimeout(150);
  const moves = await page.evaluate(() => window.__moves);
  expect(moves.length).toBeGreaterThan(3);
  return moves;
}

const BOTTOM = 800 - INSET;
const BUTTONS = BOTTOM - 28;
const FIELD = BOTTOM - 85;

for (const [name, x, y] of [
  ['header', 150, 40],
  ['composer buttons', 36, BUTTONS],
  ['empty field', 150, FIELD],
]) {
  test(`a drag over the ${name} is kept from the page`, async ({ page }) => {
    await open(page);
    for (const dy of [-120, 120]) {
      const moves = await drag(page, x, y, 0, dy);
      expect(moves.every(Boolean)).toBe(true);
    }
  });
}

test('a long draft still scrolls under the finger', async ({ page }) => {
  await open(page, { draft: Array.from({ length: 40 }, (_, i) => `line ${i}`).join('\n') });
  await drag(page, 150, FIELD, 0, -300);
  const up = await page.evaluate(() => window.__fieldScroll);
  await drag(page, 150, FIELD, 0, 200);
  const down = await page.evaluate(() => window.__fieldScroll);
  expect(Math.abs(up - down)).toBeGreaterThan(50);
});

test('a crowded button row still scrolls sideways', async ({ page }) => {
  await open(page, { pins: 20 });
  const moves = await drag(page, 200, BUTTONS, -120, 0);
  expect(moves[0]).toBe(false);
});

test('a chat too short to scroll keeps the drag from the page', async ({ page }) => {
  await open(page);
  const moves = await drag(page, 200, 250, 0, -120);
  expect(moves.every(Boolean)).toBe(true);
});

test('a longer chat keeps its drag', async ({ page }) => {
  await open(page, { messages: 30 });
  const moves = await drag(page, 200, 200, 0, 150);
  expect(moves[0]).toBe(false);
});
