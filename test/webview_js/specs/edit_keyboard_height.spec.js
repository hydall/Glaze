// An edited message's textarea keeps the full height of its message while the
// soft keyboard is up; instead, every caret move scrolls the chat so the caret
// stays in the part the keyboard and the composer leave visible.
//
// Left alone, a caret moved line by line could walk behind the keyboard. On
// Android the system answered each such move by panning the whole window up
// to reveal the caret and then dropping it back: the screen jumped with every
// caret move. Revealed after each move, the caret never gets further than one
// line past the visible part, which is still above the keyboard.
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

async function raiseKeyboard(page) {
  await page.evaluate((inset) => {
    window.bridge.setBottomPadding(inset, 0);
    window.bridge.setEditKeyboardVisible(true);
  }, COMPOSER + KEYBOARD);
  await page.waitForTimeout(100);
}

function measure(page) {
  return page.evaluate(() => {
    const c = document.getElementById('chat-container');
    const ta = document.querySelector('[data-message-id="m5"] .edit-textarea');
    return {
      height: ta.getBoundingClientRect().height,
      scrollable: ta.scrollHeight > ta.clientHeight + 1,
      visible: c.clientHeight - (parseFloat(c.style.paddingBottom) || 0),
    };
  });
}

// Moves the caret without the browser's own reveal (setSelectionRange does not
// scroll), then reports where the caret's line landed against the visible part.
function moveCaretTo(page, line) {
  return page.evaluate(async (line) => {
    const c = document.getElementById('chat-container');
    const ta = document.querySelector('[data-message-id="m5"] .edit-textarea');
    if (document.activeElement !== ta) ta.focus({ preventScroll: true });
    const offset = ta.value.split('\n').slice(0, line).join('\n').length + (line ? 1 : 0);
    ta.setSelectionRange(offset, offset);
    await new Promise((r) => setTimeout(r, 50));
    await new Promise((r) => requestAnimationFrame(() => requestAnimationFrame(r)));
    const style = getComputedStyle(ta);
    const lineHeight = parseFloat(style.lineHeight);
    const box = ta.getBoundingClientRect();
    const caretTop = box.top + parseFloat(style.borderTopWidth)
      + parseFloat(style.paddingTop) + line * lineHeight;
    return {
      caretTop,
      caretBottom: caretTop + lineHeight,
      visibleBottom: c.getBoundingClientRect().top + c.clientHeight
        - (parseFloat(c.style.paddingBottom) || 0),
      docTop: document.scrollingElement.scrollTop,
    };
  }, line);
}

test('the edited textarea grows to its content while no keyboard is up', async ({ page }) => {
  await openChatAndEdit(page);
  const m = await measure(page);
  expect(m.height).toBeGreaterThan(m.visible);
});

test('with the keyboard up the edited textarea keeps its full height', async ({ page }) => {
  await openChatAndEdit(page);
  const before = await measure(page);
  await raiseKeyboard(page);
  const m = await measure(page);
  expect(m.height).toBe(before.height);
  expect(m.scrollable).toBe(false);
});

test('with the keyboard up a caret moved down stays above the keyboard', async ({ page }) => {
  await openChatAndEdit(page);
  await raiseKeyboard(page);
  // Walk the caret down line by line from the top of the message, the way
  // arrow keys or the space-bar swipe move it.
  await moveCaretTo(page, 0);
  for (let line = 1; line <= 60; line++) {
    const r = await moveCaretTo(page, line);
    expect(r.caretBottom).toBeLessThanOrEqual(r.visibleBottom + 1);
    expect(r.docTop).toBe(0);
  }
  // A jump far down is revealed as well.
  const end = await moveCaretTo(page, 119);
  expect(end.caretBottom).toBeLessThanOrEqual(end.visibleBottom + 1);
});

test('without the keyboard the chat is left to the browser', async ({ page }) => {
  await openChatAndEdit(page);
  const before = await page.evaluate(() => document.getElementById('chat-container').scrollTop);
  await moveCaretTo(page, 0);
  await moveCaretTo(page, 119);
  const after = await page.evaluate(() => document.getElementById('chat-container').scrollTop);
  expect(after).toBe(before);
});

// Sets the selection of the edited textarea to the lines [from, to) without
// the browser's own reveal, the way a dragged selection handle moves it, and
// reports where the given line landed and how far the chat scrolled.
function selectLines(page, from, to, watch) {
  return page.evaluate(async ({ from, to, watch }) => {
    const c = document.getElementById('chat-container');
    const ta = document.querySelector('[data-message-id="m5"] .edit-textarea');
    if (document.activeElement !== ta) ta.focus({ preventScroll: true });
    const at = (line) => ta.value.split('\n').slice(0, line).join('\n').length + (line ? 1 : 0);
    ta.setSelectionRange(at(from), at(to), 'forward');
    await new Promise((r) => setTimeout(r, 50));
    await new Promise((r) => requestAnimationFrame(() => requestAnimationFrame(r)));
    const style = getComputedStyle(ta);
    const lineHeight = parseFloat(style.lineHeight);
    const box = ta.getBoundingClientRect();
    const top = box.top + parseFloat(style.borderTopWidth)
      + parseFloat(style.paddingTop) + watch * lineHeight;
    return {
      top,
      bottom: top + lineHeight,
      scroll: c.scrollTop,
      visibleTop: c.getBoundingClientRect().top,
      visibleBottom: c.getBoundingClientRect().top + c.clientHeight
        - (parseFloat(c.style.paddingBottom) || 0),
    };
  }, { from, to, watch });
}

test('dragging the start of a selection does not chase its far end', async ({ page }) => {
  await openChatAndEdit(page);
  await raiseKeyboard(page);
  // A caret near the top of the message, then a long selection around it
  // (both edges new, as a long press makes it) whose end is far below the
  // keyboard: the finger is on the start handle.
  await selectLines(page, 12, 12, 12);
  const made = await selectLines(page, 10, 90, 10);
  // Made where the finger is, the selection scrolls nothing.
  const caret = await selectLines(page, 10, 90, 12);
  expect(caret.scroll).toBe(made.scroll);
  // Dragged up, the start stays in view: following the far end instead
  // scrolled the text out from under the finger and the selection ran away.
  for (const line of [9, 8, 7, 6]) {
    const r = await selectLines(page, line, 90, line);
    expect(r.top).toBeGreaterThanOrEqual(r.visibleTop - 1);
    expect(r.bottom).toBeLessThanOrEqual(r.visibleBottom + 1);
  }
});

test('dragging the end of a selection down keeps the end above the keyboard', async ({ page }) => {
  await openChatAndEdit(page);
  await raiseKeyboard(page);
  await selectLines(page, 0, 0, 0);
  await selectLines(page, 0, 1, 1);
  for (let line = 2; line <= 40; line++) {
    const r = await selectLines(page, 0, line, line);
    expect(r.bottom).toBeLessThanOrEqual(r.visibleBottom + 1);
  }
});
