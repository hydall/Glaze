import { test, expect } from '@playwright/test';
import { card } from '../corpus/cards.js';
import { openHarness, render } from './harness.js';

test.beforeEach(async ({ page }) => {
  await openHarness(page);
});

const root = (page, fn, arg) =>
  page.evaluate(([src, a]) => new Function('root', 'arg', `return (${src})(root, arg)`)(
    window.harness.currentRoot(), a), [fn.toString(), arg]);

test('the newline between two tags in a card is not a <br>', async ({ page }) => {
  await render(page, card('indented-grid-card').text);
  const shape = await root(page, (r) => ({
    br: r.querySelectorAll('.igc br').length,
    cells: r.querySelector('.igc').children.length,
  }));
  expect(shape).toEqual({ br: 0, cells: 3 });
});

test('prose keeps its line breaks', async ({ page }) => {
  await render(page, '<div class="note">Первая строка\nВторая строка</div>');
  const br = await root(page, (r) => r.querySelectorAll('.note br').length);
  expect(br).toBe(1);
});

test("a card's class out-ranks the app's img defaults", async ({ page }) => {
  await render(page, card('classed-img-card').text);
  const img = await root(page, (r) => {
    const s = getComputedStyle(r.querySelector('.cic-eye'));
    return { h: s.height, mt: s.marginTop, radius: s.borderTopLeftRadius, max: s.maxWidth };
  });
  expect(img).toEqual({ h: '20px', mt: '0px', radius: '0px', max: 'none' });
});

test('a bare markdown image still gets the app defaults', async ({ page }) => {
  await render(page, '<img src="data:image/gif;base64,R0lGODlhAQABAAAAACH5BAEKAAEALAAAAAABAAEAAAICTAEAOw==" alt="">');
  const radius = await root(page, (r) => getComputedStyle(r.querySelector('img')).borderTopLeftRadius);
  expect(radius).toBe('8px');
});

test("a card's label is not torn by the prose word-wrap", async ({ page }) => {
  await render(page, card('narrow-label-card').text);
  const wrap = await root(page, (r) => getComputedStyle(r.querySelector('.nlc-label')).overflowWrap);
  expect(wrap).toBe('normal');
});

test('data in a hidden element is still read line by line', async ({ page }) => {
  await render(page, '<div class="hud"><div class="raw" style="display:none;">Time: 21:40\nDate: 14.11\n</div><b>--:--</b></div>');
  const raw = await root(page, (r) => r.querySelector('.raw').textContent.trim().split('\n'));
  expect(raw).toEqual(['Time: 21:40', 'Date: 14.11']);
});
