// "Color character dialogue" off: quoted speech in a character message keeps
// the colour around it, such as a preset regex's span for one NPC. The user's
// own messages and ==mark== text are not dialogue colouring and stay as is.
import { test, expect } from '@playwright/test';

const PAGE = '/assets/chat_webview/index.html';
const NPC = 'rgb(1, 2, 3)';
const CHAR_QUOTE = 'rgb(200, 10, 20)';
const USER_QUOTE = 'rgb(20, 10, 200)';

const applyTheme = (page, dialogueColor) => page.evaluate(
  (theme) => window.bridge.applyTheme(JSON.stringify(theme)),
  {
    'char-quote-color': CHAR_QUOTE,
    'user-quote-color': USER_QUOTE,
    'char-dialogue-color': dialogueColor,
  },
);

const colours = (page) => page.evaluate(() => {
  const of = (id, sel) => {
    const section = document.querySelector(`.message-section[data-message-id="${id}"]`);
    const root = section.querySelector('.msg-body .message-content').shadowRoot;
    return getComputedStyle(root.querySelector(sel)).color;
  };
  return {
    npc: of('a1', '.chat-quote-text'),
    mark: of('a1', '.glaze-mark'),
    user: of('u1', '.chat-quote-text'),
  };
});

test('the switch leaves character dialogue to the message, and gives it back', async ({ page }) => {
  await page.goto(PAGE);
  await page.waitForFunction(() => !!window.bridge);
  await applyTheme(page, 'initial');
  await page.evaluate((npc) => {
    const message = (id, role, text) => ({
      id,
      role,
      text,
      timestamp: 1767225600000,
      isUser: role === 'user',
      isAssistant: role !== 'user',
      isSystem: false,
      displayName: role,
      isError: false,
      isHidden: false,
      isGenerating: false,
      isPostGenRunning: false,
    });
    window.bridge.setMessages(JSON.stringify([
      message('u1', 'user', '"Hi"'),
      message('a1', 'assistant',
        `She nods. <span style="color: ${npc}">"Hello"</span> ==mark==note==`),
    ]));
  }, NPC);

  const on = { npc: CHAR_QUOTE, mark: CHAR_QUOTE, user: USER_QUOTE };
  await expect.poll(() => colours(page).catch(String)).toEqual(on);
  await applyTheme(page, 'currentColor');
  expect(await colours(page)).toEqual({ ...on, npc: NPC });
  await applyTheme(page, 'initial');
  expect(await colours(page)).toEqual(on);
});
