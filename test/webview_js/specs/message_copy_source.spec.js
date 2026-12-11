// The message menu's Copy gets the stored text of the message.
//
// A display regex can turn a tracker line or a phone block into a whole HTML
// widget. That rewrite is for the bubble only: the section's `rawText` holds
// it, while `sourceText` holds what the message really says. The menu used to
// hand Flutter `rawText`, so Copy put the widget's <style> and <div> soup on
// the clipboard instead of the message.
import { test, expect } from '@playwright/test';

const message = (overrides = {}) => ({
  id: 'c1', role: 'char', text: 'Hello there',
  timestamp: 1767225600000, isUser: false, isAssistant: true,
  isSystem: false, isError: false, isHidden: false, isTyping: false,
  isGenerating: false, isPostGenRunning: false, isLast: true,
  ...overrides,
});

async function openChat(page, msg) {
  await page.goto('/assets/chat_webview/index.html');
  await page.waitForFunction(() => !!window.bridge);
  await page.evaluate((m) => {
    window.__sent = [];
    window.bridge._sendToFlutter = (name, args) => window.__sent.push([name, args]);
    window.bridge.setMessages(JSON.stringify([m]));
  }, msg);
  await page.waitForTimeout(300);
}

const openMenu = (page) =>
  page.evaluate(() => {
    document.querySelector('[data-message-id="c1"] .msg-actions-btn').click();
    const sent = window.__sent.filter(([name]) => name === 'onMessageContext').at(-1);
    return sent ? JSON.parse(sent[1][0]).content : null;
  });

test('copy gets the stored text, not what display regexes rendered', async ({ page }) => {
  await openChat(page, message({
    text: '<div class="st-widget"><div class="st-time">17:02</div></div>\n\nHe shut the door.',
    sourceText: '[17:02 | 11.12.26]\n\nHe shut the door.',
  }));
  expect(await openMenu(page)).toBe('[17:02 | 11.12.26]\n\nHe shut the door.');
});

test('a message no regex touched is copied as it is', async ({ page }) => {
  await openChat(page, message({ text: 'He *shut* the door.' }));
  expect(await openMenu(page)).toBe('He *shut* the door.');
});

test('an update that rewrites the display keeps copy on the new source', async ({ page }) => {
  await openChat(page, message({ text: 'old' }));
  await page.evaluate(() => {
    window.bridge.updateMessage(JSON.stringify({
      id: 'c1', role: 'char', text: '<b>new</b>', sourceText: 'new',
      isUser: false, isAssistant: true, isLast: true,
    }));
    window.bridge.flush();
  });
  await page.waitForTimeout(100);
  expect(await openMenu(page)).toBe('new');
});
