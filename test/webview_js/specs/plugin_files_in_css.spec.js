// Plugin files named in CSS.
//
// A plugin frame has a null origin and cannot load `files/global/…` itself,
// so the SDK swaps such paths for data URLs. It did that only for `src`,
// `href` and `poster`; a Tavo plugin that shows a saved photo as a CSS
// background (inline, through a custom property, or in a <style>) got a
// blank tile in Glaze while the same plugin worked in Tavo.
import { test, expect } from '@playwright/test';

const URL = '/test/webview_js/harness/plugins.html';

async function run(page, main) {
  await page.goto(URL);
  await page.evaluate(async (main) => {
    const sdk = await (await fetch('/assets/chat_webview/plugins/plugin_sdk.js')).text();
    window.glazePlugins.setup({
      sdk,
      plugins: [{
        pluginId: 'p', compat: null, main, panels: [], config: {}, i18n: null,
        vars: { chat: {}, global: {} }, storage: {},
        methods: ['ui.toast', 'files.dataUrl'], events: [], messageActions: [],
      }],
    });
  }, main);
}

const toasts = (page) => page.evaluate(() =>
  window.__calls.filter((c) => c.request.method === 'ui.toast').map((c) => c.request.params[0]));

// Reports each probe's computed background once every one of them settled
// (or after two seconds), as one toast.
const REPORT = `
  const report = () => {
    const out = {};
    document.querySelectorAll('[data-probe]').forEach((el) => {
      out[el.dataset.probe] = getComputedStyle(el).backgroundImage.slice(0, 30);
    });
    return out;
  };
  const started = Date.now();
  const tick = () => {
    const now = report();
    const done = Object.values(now).every((v) => v.includes('data:'));
    if (done || Date.now() - started > 2000) glaze.ui.toast(JSON.stringify(now));
    else setTimeout(tick, 50);
  };
  setTimeout(tick, 50);
`;

test('file paths in inline styles, custom properties and <style> load', async ({ page }) => {
  await run(page, `
    document.body.insertAdjacentHTML('beforeend', [
      '<style>.sheet { background-image: url(files/global/b.png); }</style>',
      '<div data-probe="inline" style="width:4px;height:4px;background-image:url(\\'files/global/a.png\\')"></div>',
      '<div data-probe="sheet" class="sheet" style="width:4px;height:4px"></div>',
      '<div data-probe="var" style="--img:url(&quot;files/chat/c.png&quot;);width:4px;height:4px;background-image:var(--img)"></div>',
    ].join(''));
    ${REPORT}
  `);
  await expect.poll(() => toasts(page), { timeout: 8000 }).toHaveLength(1);
  const seen = JSON.parse((await toasts(page))[0]);
  expect(seen.inline).toContain('data:image/png');
  expect(seen.sheet).toContain('data:image/png');
  expect(seen.var).toContain('data:image/png');
});

test('a style set from script after load is resolved too', async ({ page }) => {
  await run(page, `
    const el = document.createElement('div');
    el.dataset.probe = 'late';
    el.style.cssText = 'width:4px;height:4px';
    document.body.appendChild(el);
    setTimeout(() => { el.style.backgroundImage = 'url(files/global/late.png)'; }, 100);
    ${REPORT}
  `);
  await expect.poll(() => toasts(page), { timeout: 8000 }).toHaveLength(1);
  expect(JSON.parse((await toasts(page))[0]).late).toContain('data:image/png');
});

test('other urls in CSS are left alone', async ({ page }) => {
  await run(page, `
    const el = document.createElement('div');
    el.style.cssText = 'background-image:url(https://example.invalid/x.png), url(files/global/a.png)';
    document.body.appendChild(el);
    setTimeout(() => glaze.ui.toast(el.getAttribute('style')), 500);
  `);
  await expect.poll(() => toasts(page), { timeout: 8000 }).toHaveLength(1);
  const style = (await toasts(page))[0];
  expect(style).toContain('https://example.invalid/x.png');
  expect(style).toContain('data:image/png');
  expect(style).not.toContain('files/global/a.png');
});
