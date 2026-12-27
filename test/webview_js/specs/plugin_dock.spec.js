// The plugin button dock: with two or more plugins floating a button over
// the chat, the host gathers them under one button of its own and shows them
// in one window when it is tapped (AssistiveTouch-like). The buttons stay the
// plugins' own, in their frames.
import { test, expect } from '@playwright/test';

const URL = '/test/webview_js/harness/plugins.html';
const LAYER_URL = '/assets/chat_webview/plugin_layer.html';

async function setup(page, plugins, extra = {}) {
  const errors = [];
  page.on('pageerror', (e) => errors.push(String(e)));
  await page.setViewportSize({ width: 400, height: 700 });
  await page.goto(URL);
  await page.evaluate(async ({ list, extra }) => {
    const load = async (p) => (await fetch('/assets/chat_webview/plugins/' + p)).text();
    const sdk = await load('plugin_sdk.js');
    const tavo = await load('compat/tavo_compat.js');
    window.glazePlugins.setup({ sdk, compat: { tavo }, plugins: list, dock: true, ...extra });
  }, { list: plugins, extra });
  return errors;
}

async function setupLayer(page, plugins) {
  await page.setViewportSize({ width: 400, height: 700 });
  await page.addInitScript(() => {
    window.__calls = [];
    window.flutter_inappwebview = {
      callHandler: async (name, request) => {
        window.__calls.push({ name, request });
        return { ok: true, result: null };
      },
    };
  });
  await page.goto(LAYER_URL);
  await page.evaluate(async (list) => {
    const sdk = await (await fetch('/assets/chat_webview/plugins/plugin_sdk.js')).text();
    return window.glazePlugins.setup({ sdk, compat: {}, plugins: list, layer: 'panels', dock: true });
  }, plugins);
}

function plugin(id, html, extra) {
  return {
    pluginId: id,
    name: 'Plugin ' + id.toUpperCase(),
    compat: null,
    main: null,
    panels: [{ id: 'fab', placement: 'chat', html }],
    config: {},
    i18n: null,
    vars: { chat: {}, global: {} },
    storage: {},
    methods: ['ui.toast'],
    events: [],
    messageActions: [],
    ...extra,
  };
}

// A floating button the way plugins write one: fixed, inline left/top, a
// toast on click.
function fab(id, left, top, attrs = '') {
  return plugin(id, `<button id="fab" ${attrs} style="position:fixed;left:${left}px;top:${top}px;width:48px;height:48px;border:0;background:#7b5cd6" onclick="glaze.ui.toast('${id}')">${id}</button>`);
}

// One moved by its own pointer handlers, the way draggable buttons are.
function draggableFab(id, left, top) {
  return plugin(id, `
    <div id="fab" style="position:fixed;left:${left}px;top:${top}px;width:56px;height:56px;background:#7b5cd6"></div>
    <script>
      const b = document.getElementById('fab');
      let start = null, moved = false;
      b.addEventListener('pointerdown', (e) => {
        start = { x: e.clientX, y: e.clientY, left: b.offsetLeft, top: b.offsetTop };
        moved = false;
        b.setPointerCapture(e.pointerId);
      });
      b.addEventListener('pointermove', (e) => {
        if (!start) return;
        moved = true;
        b.style.left = start.left + e.clientX - start.x + 'px';
        b.style.top = start.top + e.clientY - start.y + 'px';
      });
      b.addEventListener('pointerup', () => {
        if (start && !moved) glaze.ui.toast('${id} tapped');
        start = null;
      });
    <\/script>`);
}

const toasts = (page) => page.evaluate(() =>
  window.__calls.filter((c) => c.request && c.request.method === 'ui.toast').map((c) => c.request.params[0]));

const handlerCalls = (page, name) =>
  page.evaluate((n) => window.__calls.filter((c) => c.name === n).map((c) => c.request), name);

const inner = (page, id) => page.frameLocator(`iframe[data-glaze-plugin="${id}"]`).frameLocator('iframe');

const fabState = (page, id) => inner(page, id).locator('#fab').evaluate((el) => {
  const r = el.getBoundingClientRect();
  const cs = getComputedStyle(el);
  return {
    docked: el.getAttribute('data-glaze-docked'),
    opacity: cs.opacity,
    x: Math.round(r.left + r.width / 2),
    y: Math.round(r.top + r.height / 2),
    left: el.style.left,
    top: el.style.top,
  };
});

// The dock's button: the host's only <button aria-label="Plugins">.
const dockButton = (page) => page.locator('button[aria-label="Plugins"]');
const dockWindow = (page) => page.locator('[role="menu"]');

test('one plugin button is left alone', async ({ page }) => {
  const errors = await setup(page, [fab('a', 100, 200)]);
  await expect.poll(() => page.locator('iframe[data-glaze-plugin="a"]').evaluate((el) => el.style.clipPath)).toContain('path(');
  await page.waitForTimeout(300);
  expect(await dockButton(page).count()).toBe(0);
  expect((await fabState(page, 'a')).docked).toBe(null);
  await page.mouse.click(124, 224);
  await expect.poll(() => toasts(page)).toEqual(['a']);
  expect(errors).toEqual([]);
});

test('two plugin buttons go under one, and open in its window', async ({ page }) => {
  const errors = await setup(page, [fab('a', 100, 200), fab('b', 300, 400)]);
  await expect(dockButton(page)).toBeVisible();
  await expect.poll(async () => (await fabState(page, 'a')).docked).toBe('closed');
  await expect.poll(async () => (await fabState(page, 'b')).docked).toBe('closed');
  expect((await fabState(page, 'a')).opacity).toBe('0');
  // Hidden, they take no taps: the chat under them gets it.
  await page.mouse.click(124, 224);
  await page.waitForTimeout(200);
  expect(await toasts(page)).toEqual([]);
  expect(await page.evaluate(() => window.__underClicks)).toBe(1);

  // At rest on the right edge.
  const btn = await dockButton(page).boundingBox();
  expect(btn.x + btn.width).toBe(392);

  await dockButton(page).click();
  await expect(dockWindow(page)).toBeVisible();
  // The window stands in for the button while it is open.
  await expect(dockButton(page)).toHaveCSS('opacity', '0');
  await expect(dockWindow(page)).toContainText('Plugin A');
  await expect(dockWindow(page)).toContainText('Plugin B');
  await expect.poll(async () => (await fabState(page, 'a')).docked).toBe('open');
  await expect.poll(async () => (await fabState(page, 'b')).docked).toBe('open');
  const a = await fabState(page, 'a');
  const b = await fabState(page, 'b');
  // Side by side in one row, inside the window, the plugin's own place kept.
  expect(a.y).toBe(b.y);
  expect(b.x - a.x).toBe(84);
  expect(a.left).toBe('100px');
  const win = await dockWindow(page).boundingBox();
  expect(a.x).toBeGreaterThan(win.x);
  expect(b.x).toBeLessThan(win.x + win.width);

  // A tap is the plugin's own, and closes the window.
  await expect.poll(() => page.locator('iframe[data-glaze-plugin="b"]').evaluate((el) => el.style.clipPath)).toContain('path(');
  await page.mouse.click(b.x, b.y);
  await expect.poll(() => toasts(page)).toEqual(['b']);
  await expect.poll(async () => (await fabState(page, 'b')).docked).toBe('closed');
  await expect(dockWindow(page)).toBeHidden();
  expect(errors).toEqual([]);
});

test('a tap outside the window closes it', async ({ page }) => {
  await setup(page, [fab('a', 100, 200), fab('b', 300, 400)]);
  await dockButton(page).click();
  await expect.poll(async () => (await fabState(page, 'a')).docked).toBe('open');
  await page.mouse.click(20, 650);
  await expect.poll(async () => (await fabState(page, 'a')).docked).toBe('closed');
  await expect(dockWindow(page)).toBeHidden();
  expect(await toasts(page)).toEqual([]);
});

test('a draggable button is tapped in the window, not dragged', async ({ page }) => {
  await setup(page, [draggableFab('a', 100, 200), fab('b', 300, 400)]);
  await dockButton(page).click();
  await expect.poll(async () => (await fabState(page, 'a')).docked).toBe('open');
  await expect.poll(() => page.locator('iframe[data-glaze-plugin="a"]').evaluate((el) => el.style.clipPath)).toContain('path(');
  const a = await fabState(page, 'a');
  await page.mouse.move(a.x, a.y);
  await page.mouse.down();
  await page.mouse.move(a.x + 3, a.y + 2, { steps: 3 });
  await page.mouse.up();
  await expect.poll(() => toasts(page)).toEqual(['a tapped']);
  await expect.poll(async () => (await fabState(page, 'a')).docked).toBe('closed');
  const after = await fabState(page, 'a');
  expect([after.left, after.top]).toEqual(['100px', '200px']);
});

test('the dock button is dragged to the other edge and stays there', async ({ page }) => {
  await setup(page, [fab('a', 100, 200), fab('b', 300, 400)]);
  const box = await dockButton(page).boundingBox();
  await page.mouse.move(box.x + 28, box.y + 28);
  await page.mouse.down();
  await page.mouse.move(120, 300, { steps: 8 });
  await page.mouse.up();
  await expect.poll(async () => (await dockButton(page).boundingBox()).x).toBe(8);
  expect(await page.evaluate(() => JSON.parse(localStorage.getItem('glaze.pluginDock')).side)).toBe('left');
  // A drag is not a tap.
  await expect(dockWindow(page)).toBeHidden();
});

test('buttons the plugin keeps out, and windows, are not docked', async ({ page }) => {
  await setup(page, [
    fab('a', 100, 200, 'data-glaze-dock="off"'),
    fab('b', 300, 400),
    plugin('c', '<div id="fab" style="position:fixed;left:20px;top:300px;width:300px;height:200px;background:#333"></div>'),
  ]);
  await page.waitForTimeout(400);
  expect(await dockButton(page).count()).toBe(0);
  expect((await fabState(page, 'a')).docked).toBe(null);
  expect((await fabState(page, 'b')).docked).toBe(null);
  expect((await fabState(page, 'c')).docked).toBe(null);
});

test('with every button hidden by its plugin the dock hides, and comes back with them', async ({ page }) => {
  await setup(page, [fab('a', 100, 200), fab('b', 300, 400)]);
  await expect.poll(async () => (await fabState(page, 'a')).docked).toBe('closed');
  const show = (id, on) => inner(page, id).locator('#fab').evaluate((el, v) => { el.style.display = v ? '' : 'none'; }, on);
  await show('a', false);
  await show('b', false);
  await expect(dockButton(page)).toBeHidden();
  await show('a', true);
  await expect(dockButton(page)).toBeVisible();
  await expect.poll(async () => (await fabState(page, 'a')).docked).toBe('closed');
  await dockButton(page).click();
  await expect(dockWindow(page)).toContainText('Plugin A');
  await expect(dockWindow(page)).not.toContainText('Plugin B');
});

test('a window opened inside a docked button is shown', async ({ page }) => {
  await setup(page, [
    plugin('a', `<div id="fab" style="position:fixed;left:100px;top:200px;width:48px;height:48px">a
      <div id="win" style="display:none;position:absolute;left:0;top:0;width:200px;height:200px;background:#333"></div></div>`),
    fab('b', 300, 400),
  ]);
  await expect.poll(async () => (await fabState(page, 'a')).docked).toBe('closed');
  const win = (v) => inner(page, 'a').locator('#win').evaluate((el, d) => { el.style.display = d; }, v);
  await win('block');
  await expect.poll(async () => (await fabState(page, 'a')).docked).toBe(null);
  expect((await fabState(page, 'b')).docked).toBe('closed');
  await win('none');
  await expect.poll(async () => (await fabState(page, 'a')).docked).toBe('closed');
});

// Watches [id]'s #fab from inside its frame: every state it was ever in.
const recordStates = (page, id) => inner(page, id).locator('#fab').evaluate((el) => {
  window.__seen = [];
  const note = () => window.__seen.push(el.getAttribute('data-glaze-docked') || 'free');
  new MutationObserver(note).observe(el, { attributes: true, attributeFilter: ['data-glaze-docked'] });
  note();
});
const seenStates = (page, id) => inner(page, id).locator('#fab').evaluate(() => [...new Set(window.__seen)]);

test('a docked button stays in while its plugin keeps changing its page', async ({ page }) => {
  await setup(page, [fab('a', 100, 200), fab('b', 300, 400)]);
  await expect.poll(async () => (await fabState(page, 'a')).docked).toBe('closed');
  await expect.poll(async () => (await fabState(page, 'b')).docked).toBe('closed');
  await recordStates(page, 'a');
  await recordStates(page, 'b');
  for (let i = 0; i < 5; i++) {
    await inner(page, 'a').locator('#fab').evaluate((el, n) => { el.style.zIndex = String(10 + n); }, i);
    await page.waitForTimeout(170);
    await expect(dockButton(page)).toBeVisible();
  }
  expect(await seenStates(page, 'a')).toEqual(['closed']);
  expect(await seenStates(page, 'b')).toEqual(['closed']);
});

test('a plugin hiding its button for its window leaves the other one docked', async ({ page }) => {
  await setup(page, [
    plugin('a', `<button id="fab" style="position:fixed;left:100px;top:200px;width:48px;height:48px">a</button>
      <div id="win" hidden style="position:fixed;left:40px;top:100px;width:300px;height:300px;background:#333"></div>
      <script>
        const f = document.getElementById('fab'), w = document.getElementById('win');
        f.addEventListener('click', () => { w.hidden = false; f.style.display = 'none'; });
        w.addEventListener('click', () => { w.hidden = true; f.style.display = ''; });
      <\/script>`),
    fab('b', 300, 400),
  ]);
  await expect.poll(async () => (await fabState(page, 'b')).docked).toBe('closed');
  await dockButton(page).click();
  await expect.poll(async () => (await fabState(page, 'a')).docked).toBe('open');
  await expect.poll(() => page.locator('iframe[data-glaze-plugin="a"]').evaluate((el) => el.style.clipPath)).toContain('path(');
  await recordStates(page, 'b');
  const a = await fabState(page, 'a');
  await page.mouse.click(a.x, a.y);
  await expect(inner(page, 'a').locator('#win')).toBeVisible();
  await expect(dockWindow(page)).toBeHidden();
  await page.waitForTimeout(400);
  await expect(dockButton(page)).toBeVisible();
  expect(await seenStates(page, 'b')).not.toContain('free');
  // Its window shut, the button goes straight back in.
  await inner(page, 'a').locator('#win').evaluate((el) => el.click());
  await expect.poll(async () => (await fabState(page, 'a')).docked).toBe('closed');
  await dockButton(page).click();
  await expect(dockWindow(page)).toContainText('Plugin A');
  await expect(dockWindow(page)).toContainText('Plugin B');
});

test('a button drawn anew all the time is docked, not left on the screen', async ({ page }) => {
  await setup(page, [
    fab('a', 100, 200),
    plugin('b', `<div id="root"></div><script>
      const draw = () => { document.getElementById('root').innerHTML =
        '<button id="fab" style="position:fixed;left:300px;top:400px;width:48px;height:48px">b</button>'; };
      draw(); setInterval(draw, 50);
    <\/script>`),
  ]);
  await expect(dockButton(page)).toBeVisible();
  await page.waitForTimeout(300);
  // On a timer: a frame clipped to nothing gets no animation frames.
  const free = await inner(page, 'b').locator('#root').evaluate(() => new Promise((done) => {
    let n = 0, out = 0;
    const timer = setInterval(() => {
      if (!document.getElementById('fab').hasAttribute('data-glaze-docked')) out++;
      if (++n >= 100) { clearInterval(timer); done(out); }
    }, 7);
  }));
  expect(free).toBe(0);
});

test('a strip stays hidden while its plugin keeps changing its page', async ({ page }) => {
  await setup(page, [
    tavo('t3', `<div id="bar" style="position:fixed;right:10px;top:200px;display:flex;flex-direction:column;gap:8px">
      ${tavoButton('t3', 'one', '')}${tavoButton('t3', 'two', '')}</div>`),
  ]);
  const bar = inner(page, 't3').locator('#bar');
  await expect(bar).toHaveAttribute('data-glaze-docked-bar', '');
  for (let i = 0; i < 4; i++) {
    await bar.evaluate((el, n) => { el.style.zIndex = String(n + 1); }, i);
    await page.waitForTimeout(170);
    await expect(bar).toHaveAttribute('data-glaze-docked-bar', '', { timeout: 1 });
  }
});

test('without the dock flag every button stays its own', async ({ page }) => {
  await setup(page, [fab('a', 100, 200), fab('b', 300, 400)], { dock: false });
  await page.waitForTimeout(400);
  expect(await dockButton(page).count()).toBe(0);
  expect((await fabState(page, 'a')).docked).toBe(null);
});

test('a plugin kept out of the dock keeps its button', async ({ page }) => {
  await setup(page, [{ ...fab('a', 100, 200), dock: false }, fab('b', 300, 400), fab('c', 300, 200)]);
  await expect.poll(async () => (await fabState(page, 'b')).docked).toBe('closed');
  expect((await fabState(page, 'a')).docked).toBe(null);
  await dockButton(page).click();
  await expect(dockWindow(page)).toContainText('Plugin B');
  await expect(dockWindow(page)).not.toContainText('Plugin A');
  await page.mouse.click(20, 650);
  await expect(dockWindow(page)).toBeHidden();
  await page.mouse.click(124, 224);
  await expect.poll(() => toasts(page)).toEqual(['a']);
});

test('the dock is switched and plugins taken out while they run', async ({ page }) => {
  const errors = await setup(page, [fab('a', 100, 200), fab('b', 300, 400), fab('c', 300, 200)]);
  const setDock = (enabled, out) => page.evaluate(([e, o]) => window.glazePlugins.setDock(e, o), [enabled, out]);
  const docked = async () => [
    (await fabState(page, 'a')).docked, (await fabState(page, 'b')).docked, (await fabState(page, 'c')).docked];
  await expect.poll(docked).toEqual(['closed', 'closed', 'closed']);
  // Marks the frames: none of them may be made anew.
  await inner(page, 'a').locator('#fab').evaluate((el) => { el.dataset.same = '1'; });

  await setDock(true, ['a']);
  await expect.poll(docked).toEqual([null, 'closed', 'closed']);
  await expect.poll(() => page.locator('iframe[data-glaze-plugin="a"]').evaluate((el) => el.style.clipPath)).toContain('path(');
  await page.mouse.click(124, 224);
  await expect.poll(() => toasts(page)).toEqual(['a']);
  await expect(dockButton(page)).toBeVisible();

  // One left in: nothing to gather.
  await setDock(true, ['a', 'b']);
  await expect.poll(docked).toEqual([null, null, null]);
  await expect(dockButton(page)).toBeHidden();

  await setDock(true, []);
  await expect.poll(docked).toEqual(['closed', 'closed', 'closed']);
  // Off with the window open: it goes too.
  await dockButton(page).click();
  await expect(dockWindow(page)).toBeVisible();
  await setDock(false, []);
  await expect.poll(docked).toEqual([null, null, null]);
  await expect(dockButton(page)).toBeHidden();
  await expect(dockWindow(page)).toBeHidden();
  expect(await inner(page, 'a').locator('#fab').getAttribute('data-same')).toBe('1');
  expect(errors).toEqual([]);
});

test('in the plugin layer the dock takes taps where it is', async ({ page }) => {
  await setupLayer(page, [fab('a', 100, 200), fab('b', 300, 400)]);
  await expect(dockButton(page)).toBeVisible();
  const box = await dockButton(page).boundingBox();
  await expect.poll(async () => (await handlerCalls(page, 'pluginHoles')).at(-1))
    .toEqual([[box.x, box.y, 56, 56]]);
  await dockButton(page).click();
  // Open, the whole page: a tap anywhere outside the window closes it.
  await expect.poll(async () => (await handlerCalls(page, 'pluginHoles')).at(-1))
    .toContainEqual([0, 0, 400, 700]);
  await expect.poll(async () => (await fabState(page, 'a')).docked).toBe('open');
  // Both frames are clipped to their buttons, so the gaps are the dock's.
  await expect.poll(() => page.locator('iframe[data-glaze-plugin="a"]').evaluate((el) => el.style.clipPath)).toContain('path(');
  const a = await fabState(page, 'a');
  await page.mouse.click(a.x, a.y);
  await expect.poll(() => toasts(page)).toEqual(['a']);
  await expect.poll(async () => (await handlerCalls(page, 'pluginHoles')).at(-1))
    .toEqual([[box.x, box.y, 56, 56]]);
});

/* ---------- Tavo plugins ---------- */
// A converted Tavo plugin runs its main script and chat fragments in one page
// and builds its buttons the way it would in Tavo's chat page: hung in a
// see-through layer over the page, nested in wrappers, or a few in a strip.

function tavo(id, html, main = '') {
  return plugin(id, html, {
    compat: 'tavo',
    onePage: true,
    main,
    panels: [{ id: 'fab', placement: 'chat', src: 'ui/fab.html', html }],
  });
}

const tavoButton = (id, label, css) =>
  `<button id="${label}" style="${css};width:44px;height:44px;border:0;border-radius:50%;background:#e67e22" onclick="tavo.utils.toast('${label}')">${label[0]}</button>`;

const stateOf = (page, id, sel) => inner(page, id).locator(sel).evaluate((el) => {
  const r = el.getBoundingClientRect();
  return { docked: el.getAttribute('data-glaze-docked'), x: Math.round(r.left + r.width / 2), y: Math.round(r.top + r.height / 2) };
});

test('Tavo buttons in a see-through layer, nested, and in a strip all go in', async ({ page }) => {
  const errors = await setup(page, [
    // Absolute in a layer over the page that lets taps through.
    tavo('t1', `<div style="position:fixed;inset:0;pointer-events:none"><div style="pointer-events:auto">
      ${tavoButton('t1', 'layer', 'position:absolute;right:16px;top:200px')}</div></div>`),
    // Deep in the plugin's own wrappers, built by its main script.
    tavo('t2', '<div id="app"></div>', `
      document.addEventListener('DOMContentLoaded', () => {
        const root = document.getElementById('app');
        root.innerHTML = '<div><section><div class="w">${tavoButton('t2', 'deep', 'position:fixed;left:16px;top:300px').replace(/'/g, "\\'")}</div></section></div>';
      });`),
    // A column of two at the edge, moved there by a transform.
    tavo('t3', `<div style="position:fixed;right:10px;top:50%;transform:translateY(-50%);display:flex;flex-direction:column;gap:8px">
      ${tavoButton('t3', 'one', '')}${tavoButton('t3', 'two', '')}</div>`),
  ]);
  await expect(dockButton(page)).toBeVisible();
  for (const [id, sel] of [['t1', '#layer'], ['t2', '#deep'], ['t3', '#one'], ['t3', '#two']]) {
    await expect.poll(async () => (await stateOf(page, id, sel)).docked).toBe('closed');
  }
  await dockButton(page).click();
  await expect(dockWindow(page)).toContainText('Plugin T3');
  // Four cells: two rows of two, each button centred in its own.
  const cells = [];
  for (const [id, sel] of [['t1', '#layer'], ['t2', '#deep'], ['t3', '#one'], ['t3', '#two']]) {
    await expect.poll(async () => (await stateOf(page, id, sel)).docked).toBe('open');
    cells.push(await stateOf(page, id, sel));
  }
  expect(cells[0].y).toBe(cells[1].y);
  expect(cells[2].y).toBe(cells[3].y);
  expect(cells[2].y - cells[0].y).toBe(90);
  expect(cells[1].x - cells[0].x).toBe(84);
  expect(cells[2].x).toBe(cells[0].x);
  expect(cells[3].x).toBe(cells[1].x);
  // The strip's button, moved out of a transformed box, takes its tap.
  await expect.poll(() => page.locator('iframe[data-glaze-plugin="t3"]').evaluate((el) => el.style.clipPath)).toContain('path(');
  await page.mouse.click(cells[3].x, cells[3].y);
  await expect.poll(() => toasts(page)).toEqual(['two']);
  await expect.poll(async () => (await stateOf(page, 't3', '#two')).docked).toBe('closed');
  expect(errors).toEqual([]);
});

test('a Tavo window and what is in it stay the plugin\'s', async ({ page }) => {
  await setup(page, [
    tavo('t1', `<div id="win" style="position:fixed;inset:40px;background:#222">
      ${tavoButton('t1', 'close', 'position:absolute;right:8px;top:8px')}
      <div style="position:fixed;left:60px;top:60px;width:40px;height:40px"></div></div>`),
    fab('a', 100, 200),
  ]);
  await page.waitForTimeout(400);
  expect(await dockButton(page).count()).toBe(0);
  expect((await stateOf(page, 't1', '#close')).docked).toBe(null);
});

test('after the window closes, a Tavo strip is back as it was', async ({ page }) => {
  await setup(page, [
    tavo('t3', `<div id="bar" style="position:fixed;right:10px;top:200px;display:flex;flex-direction:column;gap:8px">
      ${tavoButton('t3', 'one', '')}${tavoButton('t3', 'two', '')}</div>`),
  ]);
  await expect(dockButton(page)).toBeVisible();
  const bar = () => inner(page, 't3').locator('#bar').evaluate((el) => [el.hasAttribute('data-glaze-docked-bar'), getComputedStyle(el).visibility]);
  await expect.poll(bar).toEqual([true, 'hidden']);
  await inner(page, 't3').locator('#two').evaluate((el) => el.remove());
  // One button left: nothing to gather.
  await expect.poll(bar).toEqual([false, 'visible']);
  await expect(dockButton(page)).toBeHidden();
  expect((await stateOf(page, 't3', '#one')).docked).toBe(null);
});

// Shapes taken from published Tavo plugins: a toggle sitting right in a
// pass-through box that also holds the window it opens (Manyteller), and a
// fixed button in a box of no size (Pusya Diary, Pusya Social).
function manytellerLike(id) {
  return tavo(id, `
    <style>
      #root { position: fixed; right: 18px; bottom: 110px; pointer-events: none; }
      #toggle { pointer-events: auto; width: 48px; height: 48px; border-radius: 50%; }
      #panel { pointer-events: auto; position: fixed; left: 50%; top: 50%; transform: translate(-50%, -50%); width: 300px; height: 300px; background: #172131; }
    </style>
    <div id="root"><div id="panel" hidden><button id="close" style="position:absolute;right:6px;top:6px;width:30px;height:30px">x</button></div>
    <button id="toggle">M</button></div>
    <script>
      document.getElementById('toggle').addEventListener('click', () => {
        const p = document.getElementById('panel'); p.hidden = !p.hidden; tavo.utils.toast('${id} ' + (p.hidden ? 'shut' : 'open'));
      });
      document.getElementById('close').addEventListener('click', () => { document.getElementById('panel').hidden = true; });
    <\/script>`);
}

function pusyaLike(id) {
  return tavo(id, `
    <style>
      #root { position: fixed; width: 0; height: 0; left: 0; top: 0; z-index: 99990; }
      .fab { position: fixed; right: 12px; bottom: 200px; width: 50px; height: 50px; display: flex; border-radius: 50%; }
      .fab b { position: absolute; height: 17px; right: 2px; top: 2px; }
    </style>
    <div id="root"><button class="fab" id="fab" onclick="tavo.utils.toast('${id}')">P<b>3</b></button></div>`);
}

test('Tavo buttons in a holder go in, and the window they open stays the plugin\'s', async ({ page }) => {
  const errors = await setup(page, [manytellerLike('mt'), pusyaLike('pd')]);
  await expect(dockButton(page)).toBeVisible();
  await expect.poll(async () => (await stateOf(page, 'mt', '#toggle')).docked).toBe('closed');
  await expect.poll(async () => (await stateOf(page, 'pd', '#fab')).docked).toBe('closed');
  // The holder itself is left alone.
  expect(await inner(page, 'mt').locator('#root').getAttribute('data-glaze-docked')).toBe(null);

  await dockButton(page).click();
  await expect.poll(async () => (await stateOf(page, 'mt', '#toggle')).docked).toBe('open');
  await expect(dockWindow(page)).toContainText('Plugin MT');
  const t = await stateOf(page, 'mt', '#toggle');
  await expect.poll(() => page.locator('iframe[data-glaze-plugin="mt"]').evaluate((el) => el.style.clipPath)).toContain('path(');
  await page.mouse.click(t.x, t.y);
  await expect.poll(() => toasts(page)).toEqual(['mt open']);
  // The window it opened is shown whole, where the plugin put it, and takes taps.
  const panel = () => inner(page, 'mt').locator('#panel').evaluate((el) => {
    const r = el.getBoundingClientRect();
    return [Math.round(r.left), Math.round(r.top), getComputedStyle(el).opacity];
  });
  await expect.poll(panel).toEqual([50, 200, '1']);
  await expect.poll(() => page.locator('iframe[data-glaze-plugin="mt"]').evaluate((el) => el.style.clipPath)).toContain('M 44 194');
  await page.mouse.click(329, 221);
  await expect.poll(() => inner(page, 'mt').locator('#panel').evaluate((el) => el.hidden)).toBe(true);
  expect(errors).toEqual([]);
});
