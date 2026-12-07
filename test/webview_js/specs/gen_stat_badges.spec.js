// The gen-stat row — elapsed clock and `Nt` token count — is level-reconciled
// out of whatever Flutter last pushed. The bug this file guards is an
// asymmetry: the streaming window strips `.token-count-inline` out of a
// gen-stat that *survives* (the clock keeps the row alive), and the update
// that brought the finished message back only ever retexted an element it
// assumed was still there. So after a Continue or a Regenerate the badge was
// gone for good — until the chat was re-rendered from scratch.
//
// These run in a real browser against the real renderer because the failure is
// a DOM-identity one: nothing about the message map is wrong, only what is
// left of the row that should display it.
import { test, expect } from '@playwright/test';

const PAGE = '/assets/chat_webview/index.html';

async function boot(page) {
  await page.goto(PAGE);
  await page.waitForFunction(() => !!window.bridge);
  await page.evaluate(() => {
    window.__M = (id, role, text, extra = {}) =>
      JSON.stringify({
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
  });
}

/// A finished reply carrying both stats — the state a bubble sits in before
/// the user asks for more of it.
async function finishedReply(page, { genTime = '4.0s', tokens = 120 } = {}) {
  await page.evaluate(
    ([genTime, tokens]) => {
      window.bridge.setMessages(
        JSON.stringify([
          JSON.parse(window.__M('a1', 'assistant', 'She set the lamp down.', {
            genTime,
            tokens,
          })),
        ]),
      );
    },
    [genTime, tokens],
  );
  await page.waitForTimeout(60);
}

const update = async (page, extra) => {
  await page.evaluate(
    (extra) =>
      window.bridge.updateMessage(
        window.__M('a1', 'assistant', extra.text ?? 'She set the lamp down.', extra),
      ),
    extra,
  );
  await page.waitForTimeout(80);
};

/// Every token count the page is actually showing, one entry per meta row.
const tokenBadges = (page) =>
  page.evaluate(() =>
    [...document.querySelectorAll('.token-count-inline')].map((el) =>
      el.textContent.trim(),
    ),
  );

/// Waits for every elapsed-time badge to settle on `expected`, then returns
/// how many there were.
///
/// The badge is a RollingNumber, so its `textContent` is not the value: each
/// character is a column carrying a hidden `.digit-measure` ("0") next to the
/// visible `.digit`, and a column being animated out lingers in the DOM. The
/// value has to be composed from the visible glyphs instead.
async function settledTimeBadges(page, expected) {
  await page.waitForFunction((expected) => {
    const read = (badge) => {
      const columns = [...badge.querySelectorAll('.rolling-column')];
      if (columns.length === 0) return badge.textContent.trim();
      return columns
        .map((col) => {
          const glyph =
            col.querySelector('.symbol') ?? col.querySelector('.digit');
          return glyph ? glyph.textContent : '';
        })
        .join('');
    };
    const badges = [...document.querySelectorAll('.gen-time-badge')];
    return badges.length > 0 && badges.every((el) => read(el) === expected);
  }, expected);
  return page.evaluate(
    () => document.querySelectorAll('.gen-time-badge').length,
  );
}

test('a finished reply shows its token count', async ({ page }) => {
  await boot(page);
  await finishedReply(page);

  const badges = await tokenBadges(page);
  expect(badges.length).toBeGreaterThan(0);
  for (const badge of badges) expect(badge).toBe('120t');
});

test('the token count is dropped while the reply streams', async ({ page }) => {
  await boot(page);
  await finishedReply(page);

  // A Continue or Regenerate flags the target bubble as typing for the whole
  // streaming window; a stale count from the previous run must not sit there.
  await update(page, { isTyping: true, genTime: '4.0s', tokens: 120 });

  expect(await tokenBadges(page)).toEqual([]);
});

test('the token count comes back when the continuation lands', async ({
  page,
}) => {
  await boot(page);
  await finishedReply(page);
  await update(page, { isTyping: true, genTime: '4.0s', tokens: 120 });

  // The merged message: both runs' stats, and no longer typing.
  await update(page, {
    text: 'She set the lamp down.\n\nThen the door opened.',
    isTyping: false,
    genTime: '6.5s',
    tokens: 150,
  });

  const badges = await tokenBadges(page);
  expect(badges.length).toBeGreaterThan(0);
  for (const badge of badges) expect(badge).toBe('150t');
});

test('the elapsed time keeps updating across the same window', async ({
  page,
}) => {
  await boot(page);
  await finishedReply(page);
  await update(page, { isTyping: true, genTime: '4.0s', tokens: 120 });
  await update(page, { isTyping: false, genTime: '6.5s', tokens: 150 });

  expect(await settledTimeBadges(page, '6.5s')).toBeGreaterThan(0);
});

test('bubble layout: the count returns to the stat row, not the #N chip', async ({
  page,
}) => {
  await boot(page);
  // The bubble meta leads with the `#N` chip, which carries the gen-stat class
  // too. Reconciling against the first `.gen-stat` wrote the regenerated
  // reply's clock and count into that chip and left the stat row without one.
  await page.evaluate(() => {
    window.bridge.applyLayout('bubble');
    window.bridge.setMessages(
      JSON.stringify([
        JSON.parse(window.__M('a1', 'assistant', 'She set the lamp down.', {
          genTime: '4.0s',
          tokens: 120,
          messageIndex: 0,
        })),
      ]),
    );
  });
  await page.waitForTimeout(60);
  await update(page, { isTyping: true, text: '' });
  await update(page, { isTyping: false, genTime: '3.0s', tokens: 99 });

  const meta = await page.evaluate(() => {
    const bubble = document.querySelector('[data-message-id="a1"] .bubble-meta');
    return {
      index: bubble.querySelector('.msg-index').textContent.trim(),
      stat: bubble
        .querySelector('.gen-stat:not(.msg-index) .token-count-inline')
        ?.textContent.trim(),
    };
  });
  expect(meta.index).toBe('#1');
  expect(meta.stat).toBe('99t');
});

test('an error that replaces a timed reply drops the frozen clock', async ({
  page,
}) => {
  await boot(page);
  // The live clock stops ticking while the app is in the background, so the
  // badge a failed run leaves behind is wherever it froze, not how long the
  // request took. The error map carries no time, and the row must show none.
  await finishedReply(page, { genTime: '49.6s' });
  await update(page, { isTyping: true, genTime: '49.6s' });
  await update(page, {
    text: 'Server took too long to respond',
    isTyping: false,
    isError: true,
  });

  expect(
    await page.evaluate(
      () => document.querySelectorAll('[data-message-id="a1"] .gen-time-badge').length,
    ),
  ).toBe(0);
});

test('a clock-less row keeps its token count', async ({ page }) => {
  await boot(page);
  await finishedReply(page, { genTime: '4.0s', tokens: 120 });
  await update(page, { isTyping: false, tokens: 120 });

  expect(
    await page.evaluate(() => document.querySelectorAll('.gen-time-badge').length),
  ).toBe(0);
  const badges = await tokenBadges(page);
  expect(badges.length).toBeGreaterThan(0);
  for (const badge of badges) expect(badge).toBe('120t');
});

test('the clock leads the row it is rebuilt into', async ({ page }) => {
  await boot(page);
  // A reply with a count but no measurable time: the row exists without a
  // clock, so a later time has to be inserted ahead of the count rather than
  // appended after it.
  await finishedReply(page, { genTime: '0s', tokens: 120 });
  await update(page, { isTyping: false, genTime: '3.0s', tokens: 120 });

  const order = await page.evaluate(() =>
    [...document.querySelectorAll('.gen-stat')]
      .filter((stat) => stat.querySelector('.gen-time-badge'))
      .map((stat) =>
        [...stat.children].map((child) =>
          child.classList.contains('token-count-inline')
            ? 'tokens'
            : child.classList.contains('gen-time-wrapper')
              ? 'time'
              : 'icon',
        ),
      ),
  );

  expect(order.length).toBeGreaterThan(0);
  for (const row of order) {
    expect(row.indexOf('time')).toBeLessThan(row.indexOf('tokens'));
  }
});

const tpsBadges = (page) =>
  page.evaluate(() =>
    [...document.querySelectorAll('.tps-inline')].map((el) =>
      el.textContent.trim(),
    ),
  );

test('a finished reply shows its TPS badge after the token count', async ({
  page,
}) => {
  await boot(page);
  await finishedReply(page, { genTime: '4.0s', tokens: 120 });

  const badges = await tpsBadges(page);
  expect(badges.length).toBeGreaterThan(0);
  for (const badge of badges) expect(badge).toBe('30.0 t/s');

  const order = await page.evaluate(() =>
    [...document.querySelectorAll('.gen-stat:not(.msg-index)')].map((stat) =>
      [...stat.children].map((c) =>
        c.classList.contains('gen-time-wrapper')
          ? 'time'
          : c.classList.contains('token-count-inline')
            ? 'tokens'
            : c.classList.contains('tps-inline')
              ? 'tps'
              : 'icon',
      ),
    ),
  );
  expect(order.length).toBeGreaterThan(0);
  for (const row of order) {
    expect(row.indexOf('time')).toBeLessThan(row.indexOf('tokens'));
    expect(row.indexOf('tokens')).toBeLessThan(row.indexOf('tps'));
  }
});

test('a clock-less or errored reply drops its TPS badge', async ({ page }) => {
  await boot(page);
  await finishedReply(page, { genTime: '4.0s', tokens: 120 });
  await update(page, { isTyping: false, tokens: 120 });
  expect(await tpsBadges(page)).toEqual([]);

  await finishedReply(page, { genTime: '4.0s', tokens: 120 });
  await update(page, {
    text: 'Server error',
    isTyping: false,
    isError: true,
  });
  expect(await tpsBadges(page)).toEqual([]);
});

test('hideTps hides only the TPS badge and preserves gen-stat when others stay on', async ({
  page,
}) => {
  await boot(page);
  await finishedReply(page, { genTime: '4.0s', tokens: 120 });

  await page.evaluate(() => {
    window.bridge.setMessageSettings(
      JSON.stringify({
        batterySaver: false,
        hideMessageId: false,
        hideGenerationTime: false,
        hideTokenCount: false,
        hideTps: true,
        disableSwipeRegeneration: false,
        studioEnabled: false,
      }),
    );
  });
  const tpsHidden = await page.evaluate(() => {
    const tps = document.querySelector('.msg-meta .tps-inline');
    const tokens = document.querySelector('.msg-meta .token-count-inline');
    return {
      tpsDisplay: getComputedStyle(tps).display,
      tokensDisplay: getComputedStyle(tokens).display,
    };
  });
  expect(tpsHidden.tpsDisplay).toBe('none');
  expect(tpsHidden.tokensDisplay).not.toBe('none');

  // Hiding time + tokens while keeping TPS on must keep `.gen-stat` visible.
  await page.evaluate(() => {
    window.bridge.setMessageSettings(
      JSON.stringify({
        batterySaver: false,
        hideMessageId: false,
        hideGenerationTime: true,
        hideTokenCount: true,
        hideTps: false,
        disableSwipeRegeneration: false,
        studioEnabled: false,
      }),
    );
  });
  const onlyTpsVisible = await page.evaluate(() => {
    const stat = document.querySelector('.msg-meta .gen-stat');
    const tps = document.querySelector('.msg-meta .tps-inline');
    return {
      statDisplay: getComputedStyle(stat).display,
      tpsDisplay: getComputedStyle(tps).display,
    };
  });
  expect(onlyTpsVisible.statDisplay).not.toBe('none');
  expect(onlyTpsVisible.tpsDisplay).not.toBe('none');
});

test('TPS updates live during streaming and reconciles on completion', async ({
  page,
}) => {
  await boot(page);
  await page.evaluate(() => {
    window.bridge.setMessages(JSON.stringify([]));
    window.bridge.appendMessage(
      window.__M('__streaming__', 'assistant', '', {
        isTyping: true,
        isGenerating: true,
      }),
    );
    window.bridge.setGenerating(true);
  });
  await page.waitForTimeout(250);
  await page.evaluate(() => {
    window.bridge.updateMessage(
      window.__M(
        '__streaming__',
        'assistant',
        'A steady stream of roleplay prose arriving chunk by chunk from the model.',
        { isTyping: true, isGenerating: true },
      ),
    );
  });
  await page.waitForFunction(() => {
    const el = document.querySelector('[data-message-id="__streaming__"] .tps-inline');
    return el && /\d+\.\d t\/s/.test(el.textContent.trim());
  });
  const live = await page.evaluate(() =>
    document.querySelector('[data-message-id="__streaming__"] .tps-inline').textContent.trim(),
  );
  expect(live).toMatch(/^\d+\.\d t\/s$/);

  await page.evaluate(() => {
    window.bridge.setGenerating(false);
    window.bridge.updateMessage(
      window.__M(
        '__streaming__',
        'assistant',
        'A steady stream of roleplay prose arriving chunk by chunk from the model.',
        { isTyping: false, isGenerating: false, genTime: '2.0s', tokens: 60 },
      ),
    );
  });
  await page.waitForTimeout(80);
  const finalBadges = await tpsBadges(page);
  expect(finalBadges.length).toBeGreaterThan(0);
  for (const badge of finalBadges) expect(badge).toBe('30.0 t/s');
});

test('TPS leaves the wait for the first token out of the time', async ({
  page,
}) => {
  await boot(page);
  // 120 tokens in 4.0s, of which the first 1.0s was waiting: 40 t/s.
  await page.evaluate(() => {
    window.bridge.setMessages(
      JSON.stringify([
        JSON.parse(window.__M('a1', 'assistant', 'She set the lamp down.', {
          genTime: '4.0s',
          tokens: 120,
          ttftMs: 1000,
        })),
      ]),
    );
  });
  await page.waitForTimeout(60);
  for (const badge of await tpsBadges(page)) expect(badge).toBe('40.0 t/s');

  // A badge update brings its own delay along — or none, for a time that was
  // not measured from a stream.
  await update(page, { isTyping: false, genTime: '4.0s', tokens: 120, ttftMs: 2000 });
  for (const badge of await tpsBadges(page)) expect(badge).toBe('60.0 t/s');
  await update(page, { isTyping: false, genTime: '4.0s', tokens: 120 });
  for (const badge of await tpsBadges(page)) expect(badge).toBe('30.0 t/s');
});

test('a first-token delay that fills the whole time falls back to all of it', async ({
  page,
}) => {
  await boot(page);
  await page.evaluate(() => {
    window.bridge.setMessages(
      JSON.stringify([
        JSON.parse(window.__M('a1', 'assistant', 'She set the lamp down.', {
          genTime: '4.0s',
          tokens: 120,
          ttftMs: 4000,
        })),
      ]),
    );
  });
  await page.waitForTimeout(60);
  for (const badge of await tpsBadges(page)) expect(badge).toBe('30.0 t/s');
});
