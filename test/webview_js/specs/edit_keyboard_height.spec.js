// An edited message's textarea is capped to the visible part of the chat while
// the soft keyboard is up, and scrolls inside itself past that.
//
// Uncapped, a long message grows the textarea past the keyboard's top edge, so
// moving the caret into its lower part put the caret behind the keyboard. On
// Android the system answered each such move by panning the whole window up to
// reveal the caret and then dropping it back: the screen jumped with every
// caret move. Inside a box that fits on screen the textarea reveals the caret
// with its own scroll, and nothing outside it has to move.
import { test, expect } from '@playwright/test';

const COMPOSER = 130;
const KEYBOARD = 300;

async function openChatAndEdit(page) {
  await page.goto('/assets/chat_webview/index.html');
  await page.waitForFunction(() => !!window.bridge);
  await page.evaluate((composer) => {
    const long = Array.from({ length: 120 }, (_, i) => `line ${i} of the reply`).join('\n');
    const msgs = [];
    for (let i = 0; i < 6; i++) {
      msgs.push({
        id: `m${i}`, role: 'assistant', text: i === 5 ? long : `short ${i}`,
        timestamp: 1767225600000, isUser: false, isAssistant: true,
        isSystem: false, isError: false, isHidden: false, isTyping: false,
        isGenerating: false, isPostGenRunning: false,
      });
    }
    window.bridge.setMessages(JSON.stringify(msgs));
    window.bridge.setBottomPadding(composer, 0);
  }, COMPOSER);
  await page.waitForTimeout(300);
  await page.evaluate(() => window.bridge.startEdit('m5'));
  await page.waitForTimeout(200);
}

function measure(page) {
  return page.evaluate(() => {
    const c = document.getElementById('chat-container');
    const ta = document.querySelector('[data-message-id="m5"] .edit-textarea');
    const cs = getComputedStyle(ta);
    return {
      maxHeight: cs.maxHeight,
      height: ta.getBoundingClientRect().height,
      scrollable: ta.scrollHeight > ta.clientHeight + 1,
      visible: c.clientHeight - (parseFloat(c.style.paddingBottom) || 0),
    };
  });
}

test('the edited textarea grows to its content while no keyboard is up', async ({ page }) => {
  await openChatAndEdit(page);
  const m = await measure(page);
  expect(m.maxHeight).toBe('none');
  expect(m.height).toBeGreaterThan(m.visible);
});

test('with the keyboard up the edited textarea fits above it and scrolls inside', async ({ page }) => {
  await openChatAndEdit(page);
  await page.evaluate((inset) => {
    window.bridge.setBottomPadding(inset, 0);
    window.bridge.setEditKeyboardVisible(true);
  }, COMPOSER + KEYBOARD);
  await page.waitForTimeout(100);

  const m = await measure(page);
  expect(m.maxHeight).not.toBe('none');
  expect(m.height).toBeLessThanOrEqual(m.visible);
  expect(m.scrollable).toBe(true);

  // Moving the caret to the end scrolls the textarea itself, not the page.
  await page.evaluate(() => {
    const ta = document.querySelector('[data-message-id="m5"] .edit-textarea');
    ta.focus({ preventScroll: true });
    ta.setSelectionRange(0, 0);
    ta.scrollTop = 0;
  });
  await page.keyboard.press('Control+End');
  await page.waitForTimeout(100);
  const after = await page.evaluate(() => ({
    textareaTop: document.querySelector('[data-message-id="m5"] .edit-textarea').scrollTop,
    docTop: document.scrollingElement.scrollTop,
  }));
  expect(after.docTop).toBe(0);
  expect(after.textareaTop).toBeGreaterThan(0);
});

test('the cap is lifted once the keyboard goes away', async ({ page }) => {
  await openChatAndEdit(page);
  await page.evaluate((inset) => {
    window.bridge.setBottomPadding(inset, 0);
    window.bridge.setEditKeyboardVisible(true);
  }, COMPOSER + KEYBOARD);
  await page.waitForTimeout(100);
  await page.evaluate((inset) => {
    window.bridge.setEditKeyboardVisible(false);
    window.bridge.setBottomPadding(inset, 0);
  }, COMPOSER);
  await page.waitForTimeout(100);

  const m = await measure(page);
  expect(m.maxHeight).toBe('none');
  expect(m.height).toBeGreaterThan(m.visible);
});
