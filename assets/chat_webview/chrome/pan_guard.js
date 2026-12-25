// Keeps a finger from dragging the page itself.
//
// A drag with no scroller under it goes to the page. The page has no scroll
// range, but a keyboard that lies over the WebView leaves the visual viewport
// shorter than the layout viewport, and the browser pans through that. The
// document scroll lock (bridge, _setupDocumentScrollLock) puts every pan back,
// so the whole screen wobbled under a finger that had grabbed the composer.
//
// The gesture's first touchmove is where the browser decides whether it scrolls
// at all, so that is where such a drag is cancelled. Done here rather than with
// `touch-action`: whether there is something to scroll depends on what is under
// the finger right now (an empty field, or a draft taller than it).

import * as S from './safe.js';

const DOCUMENT_NODE = 9;
const ELEMENT_NODE = 1;

function scrolls(el, vertical) {
  // A single-line field scrolls its text sideways without saying so.
  if (!vertical && S.getTagName(el) === 'INPUT') return true;
  const room = vertical
    ? S.getScrollHeight(el) - S.getClientHeight(el)
    : S.getScrollWidth(el) - S.getClientWidth(el);
  if (room <= 1) return false;
  const overflow = S.computedValue(el, vertical ? 'overflow-y' : 'overflow-x');
  return overflow === 'auto' || overflow === 'scroll';
}

/** Whether anything from the touched node up to [root] can take the drag. */
function hasScroller(e, root, vertical) {
  const path = S.composedPath(e);
  for (let i = 0; i < path.length; i++) {
    const node = path[i];
    const type = S.getNodeType(node);
    if (type === ELEMENT_NODE && scrolls(node, vertical)) return true;
    if (node === root || type === DOCUMENT_NODE) return false;
  }
  return false;
}

/**
 * Cancels touch drags over [root] that nothing inside it can scroll.
 * Scrollers that do take a drag must not pass it on at their ends:
 * `overscroll-behavior` is theirs to set. With [verticalOnly], sideways drags
 * are left alone.
 */
export function guardPan(root, { verticalOnly = false } = {}) {
  let start = null;
  let blocked = null; // null until the gesture's first move decides it

  S.on(root, 'touchstart', (e) => {
    start = S.firstTouchPoint(e);
    blocked = null;
  }, { passive: true });

  S.on(root, 'touchmove', (e) => {
    if (blocked === null) {
      const at = S.firstTouchPoint(e);
      if (!start || !at) return;
      const dx = S.mathAbs(at.x - start.x);
      const dy = S.mathAbs(at.y - start.y);
      if (dx === 0 && dy === 0) return;
      const vertical = dy >= dx;
      blocked = (vertical || !verticalOnly) && !hasScroller(e, root, vertical);
    }
    if (blocked) S.preventDefault(e);
  }, { passive: false });
}
