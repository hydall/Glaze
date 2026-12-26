// The document a message body gets.
//
// A message renders into a shadow root (`.message-content`), which is what
// keeps a card's CSS out of the app chrome. Cards, though, are written against
// a *document*: they look elements up with `document.getElementById`, declare
// functions a `onclick=` attribute calls, wait for `DOMContentLoaded`, and put
// a modal in `document.body`. None of that works inside a shadow root on its
// own, and for a while each case was discovered by a user and patched one at
// a time.
//
// This module is the whole list, in one place. What a card may rely on is
// written down in docs/INVARIANTS.md § Message document contract
// (INV-MR1…INV-MR9); every item here has a case in test/webview_js. Add to
// the contract rather than shimming one more thing where it happens to help.

import { rewriteTargetSelectors } from './target_toggle.js';
import { withParsedSheet } from '../bridge/css_sanitizer.js';
import { hasExternalCssUrl, isExternalUrl } from '../bridge/external_media.js';

/** Events during which a message's own code may run and query the document. */
const SCOPED_EVENTS = [
  'click', 'dblclick', 'pointerdown', 'pointerup', 'mousedown', 'mouseup',
  'input', 'change', 'submit', 'keydown', 'keyup', 'toggle',
  'transitionend', 'animationend',
];

const SCOPED_TIMERS = ['setTimeout', 'setInterval', 'requestAnimationFrame', 'requestIdleCallback'];

const SCOPED_OBSERVERS = ['MutationObserver', 'ResizeObserver', 'IntersectionObserver'];

/** Load events a card waits for, which the real document fired long ago. */
const READY_EVENTS = new Set(['DOMContentLoaded', 'load', 'readystatechange']);

/** Where `document.body.appendChild` puts a node — inside the message. */
const OVERLAY_CLASS = 'glaze-message-overlay';

// Captured before anything can shim `document.head`, which the scope below
// points at the message root: a <script> appended to a shadow root never runs.
const REAL_HEAD = document.head || document.documentElement;
const REAL_BODY = document.body || document.documentElement;
// The scope wraps `window.setTimeout` for a card's timers; the scope's own
// backstop must not be one of them.
const REAL_SET_TIMEOUT = window.setTimeout.bind(window);

/**
 * The app's own body, for chrome that must land outside a message.
 *
 * While a message's code runs — its `<script>`, and any handler it fires —
 * `document.body` is the message's overlay layer (INV-MR6). App code that
 * appends chrome during such an event (the selection bar, a measuring host)
 * has to say so, or its element ends up inside somebody's card.
 */
export function appBody() {
  return REAL_BODY;
}

/**
 * A stylesheet a message imported, hoisted into the document.
 *
 * `@import` inside a shadow root is ignored by the browser, so a card that
 * pulls a web font this way used to fall back to `cursive` with nothing on
 * screen to say why. The rule is lifted to a `<link>` in the document head,
 * which is the only place a `@font-face` can be registered from.
 *
 * The cost is real and deliberate: the sheet is fetched from a third party
 * (which learns the reader's IP), and its rules apply to the whole document,
 * app chrome included. Only `https:` is loaded, each URL once, and no more
 * than MAX_HOISTED per session — a message cannot turn the app into a
 * request generator. See INV-MR5.
 */
const MAX_HOISTED = 32;
const hoisted = new Set();

// `@import url(x)`, `@import url("x")`, `@import "x"` — the three spellings.
const IMPORT_RULE =
  /@import\s+(?:url\(\s*(?:"([^"]*)"|'([^']*)'|([^)'"]*))\s*\)|"([^"]*)"|'([^']*)')/gi;

/**
 * Hoists every `@import` in [styleSources] and returns the URLs it refused.
 *
 * [styleSources] are the `<style>` bodies as the message wrote them: the CSS
 * policy strips the rule before insertion, so by the time the message is in
 * the DOM there is nothing left to read. With [allowExternalMedia] off an
 * external sheet is skipped without a report: the reader chose that.
 */
export function hoistStyleImports(styleSources, { allowExternalMedia = true } = {}) {
  const refused = [];
  for (const css of styleSources) {
    IMPORT_RULE.lastIndex = 0;
    let match;
    while ((match = IMPORT_RULE.exec(css)) !== null) {
      const url = (match[1] ?? match[2] ?? match[3] ?? match[4] ?? match[5] ?? '').trim();
      if (!url) continue;
      if (!allowExternalMedia && isExternalUrl(url)) continue;
      // https only: `http:` is a downgrade, and `data:`/`javascript:` in a
      // stylesheet href is a rule-injection vector rather than a font.
      if (!/^https:\/\//i.test(url)) {
        refused.push(url);
        continue;
      }
      if (hoisted.has(url)) continue;
      if (hoisted.size >= MAX_HOISTED) {
        refused.push(url);
        continue;
      }
      hoisted.add(url);
      const link = document.createElement('link');
      link.rel = 'stylesheet';
      link.href = url;
      link.dataset.glazeImport = '';
      REAL_HEAD.appendChild(link);
    }
  }
  return refused;
}

/**
 * A `@font-face` a message declared, registered with the document.
 *
 * Chromium does not register `@font-face` rules from a shadow-root stylesheet,
 * so a card that brings its own font rendered in the fallback face. A rule
 * whose every source is a `data:` URL, an `https:` URL or `local()` is copied
 * into a `<style data-glaze-font-face>` in the document head; `http:` and
 * anything else is refused and reported. As with a hoisted `@import`, an
 * `https:` font is fetched from a third party, and the family name becomes
 * document-wide — accepted knowingly, the same trade SillyTavern makes when it
 * allows external media. See INV-MR5.
 */
const MAX_FONT_FACES = 32;
const MAX_FONT_FACE_CHARS = 16 * 1024 * 1024;
const hoistedFontFaces = new Set();
let hoistedFontFaceChars = 0;

const FONT_FACE_AT_RULE = /@font-face\b/i;
const ALLOWED_FONT_URL = /url\(\s*(["']?)(?:data:|https:\/\/)[^"'()\s]*\1\s*\)/gi;
const INERT_FONT_FUNCTION = /\b(?:local|format|tech)\([^()]*\)/gi;

/** True when [src] names only data:, https: or locally installed fonts. */
function isAllowedFontSource(src) {
  const rest = String(src || '')
    .replace(ALLOWED_FONT_URL, '')
    .replace(INERT_FONT_FUNCTION, '');
  return Boolean(src) && !rest.includes('(') && !rest.includes('\\');
}

function fontFaceRules(css) {
  return withParsedSheet(css, (sheet) => Array.from(sheet.cssRules).filter(
    (rule) => typeof CSSFontFaceRule === 'function' && rule instanceof CSSFontFaceRule,
  )) || [];
}

/**
 * Registers every allowed `@font-face` in [styleSources] with the
 * document and returns report lines for the ones it refused. With
 * [allowExternalMedia] off a face that would fetch is skipped without a report.
 */
export function hoistStyleFontFaces(styleSources, { allowExternalMedia = true } = {}) {
  const refused = [];
  for (const css of styleSources) {
    if (!FONT_FACE_AT_RULE.test(css)) continue;
    for (const rule of fontFaceRules(css)) {
      const family = rule.style.getPropertyValue('font-family').trim() || '?';
      const src = rule.style.getPropertyValue('src');
      if (!allowExternalMedia && hasExternalCssUrl(src)) continue;
      if (!isAllowedFontSource(src)) {
        refused.push(`@font-face ${family} ignored: only data: and https fonts are loaded`);
        continue;
      }
      const text = rule.cssText;
      if (hoistedFontFaces.has(text)) continue;
      if (hoistedFontFaces.size >= MAX_FONT_FACES ||
          hoistedFontFaceChars + text.length > MAX_FONT_FACE_CHARS) {
        refused.push(`@font-face ${family} ignored: too many fonts loaded`);
        continue;
      }
      hoistedFontFaces.add(text);
      hoistedFontFaceChars += text.length;
      const style = document.createElement('style');
      style.dataset.glazeFontFace = '';
      style.textContent = text;
      REAL_HEAD.appendChild(style);
    }
  }
  return refused;
}

/**
 * Takes back every hoisted sheet and font that loads from a third party, for
 * when "Allow external media" is switched off. The messages re-render right
 * after and hoist again only what the setting still allows.
 */
export function dropExternalHoists() {
  for (const link of REAL_HEAD.querySelectorAll('link[data-glaze-import]')) {
    const url = link.getAttribute('href');
    if (!isExternalUrl(url)) continue;
    hoisted.delete(url);
    link.remove();
  }
  for (const style of REAL_HEAD.querySelectorAll('style[data-glaze-font-face]')) {
    const text = style.textContent;
    if (!hasExternalCssUrl(text)) continue;
    hoistedFontFaces.delete(text);
    hoistedFontFaceChars -= text.length;
    style.remove();
  }
}

function escapeSelector(value) {
  const text = String(value == null ? '' : value);
  if (typeof CSS !== 'undefined' && CSS.escape) return CSS.escape(text);
  return text.replace(/["\\\]]/g, '\\$&');
}

/**
 * The message's overlay layer: `display: contents`, so a node moved here lays
 * out exactly where `document.body.appendChild` would have put it — except
 * that it is still under the message's own stylesheet instead of naked in the
 * app chrome (INV-MR6).
 */
export function messageOverlay(root) {
  let layer = root.querySelector(`:scope > .${OVERLAY_CLASS}`);
  if (!layer) {
    layer = document.createElement('div');
    layer.className = OVERLAY_CLASS;
    root.appendChild(layer);
  }
  return layer;
}

/** The message root a DOM event passed through, or null for app chrome. */
function messageRootOf(event) {
  const path = (event.composedPath && event.composedPath()) || [];
  for (const node of path) {
    if (node && node.nodeType === 1 && node.classList &&
        node.classList.contains('glaze-message')) {
      return node;
    }
  }
  return null;
}

// Roots whose own code has actually run. A message with no `<script>` never
// needs the scope, and keeping it off for those means the app's document is
// untouched for all but a handful of messages.
const scripted = new WeakSet();

/** The root the scope is currently installed for, or null. */
let installed = null;

// What a card's document-level listener was registered as, by the function the
// card passed.
const listenerWrappers = new WeakMap();

/**
 * [listener] as a message registers it on the document or the window.
 *
 * By the time an event is there, `event.target` is the message's shadow host:
 * the usual `event.target.closest('.my-button')` found nothing. For an event
 * out of a message the listener gets the element that was really touched, and
 * the document of that message (INV-MR8).
 */
function wrapListener(listener) {
  if (!listener || (typeof listener !== 'function' && typeof listener !== 'object')) {
    return listener;
  }
  let wrapped = listenerWrappers.get(listener);
  if (wrapped) return wrapped;
  wrapped = function (event) {
    const call = () => (typeof listener === 'function'
      ? listener.call(this, event)
      : listener.handleEvent?.(event));
    const root = messageRootOf(event);
    if (!root) return call();
    const restore = scripted.has(root) && SCOPED_EVENTS.includes(event.type)
      ? installDocumentScope(root, () => {})
      : () => {};
    Object.defineProperty(event, 'target', {
      configurable: true,
      value: event.composedPath()[0],
    });
    try {
      return call();
    } finally {
      delete event.target;
      restore();
    }
  };
  listenerWrappers.set(listener, wrapped);
  return wrapped;
}

/**
 * Lets a listener be removed by the function it was added with, whether or not
 * a message's code is running at the time.
 */
function unwrapOnRemove(target) {
  const remove = target.removeEventListener;
  target.removeEventListener = function (type, listener, options) {
    remove.call(target, type, listener, options);
    const wrapped = listener && listenerWrappers.get(listener);
    if (wrapped) remove.call(target, type, wrapped, options);
  };
}

/**
 * `window.open` for a message's code: the reader is asked first, by the app.
 *
 * The WebView holds the chat and opens no windows, so the call did nothing.
 * Only http(s), and only in answer to a touch or a key. The stub returned
 * stands for the new window, or a card takes the call for a blocked popup and
 * tries its next way.
 */
function installLinkOpener() {
  window.open = (url) => {
    let link;
    try {
      link = new URL(String(url), 'https://invalid.');
    } catch (_) {
      return null;
    }
    if (!/^https?:$/.test(link.protocol) || link.hostname === 'invalid.') return null;
    if (navigator.userActivation && !navigator.userActivation.isActive) return null;
    window.bridge?._sendToFlutter('onScriptLink', [link.href]);
    return { closed: false, opener: null, focus() {}, blur() {}, close() {} };
  };
}

/**
 * Points the document's lookups at [root] for as long as the returned restore
 * has not been called. Everything is an own property on `document` / `window`,
 * so restoring is a delete and the originals are never rewritten.
 */
function installDocumentScope(root, collectReady) {
  if (installed) return () => {};
  const defined = [];
  const define = (target, name, descriptor) => {
    defined.push({ target, name, own: Object.getOwnPropertyDescriptor(target, name) });
    Object.defineProperty(target, name, { configurable: true, ...descriptor });
  };
  const method = (name, fn) => define(document, name, { value: fn, writable: true });

  const documentQuery = Document.prototype;
  const first = (selector) => {
    try {
      return root.querySelector(selector);
    } catch (_) {
      return null;
    }
  };
  const all = (selector) => {
    try {
      return root.querySelectorAll(selector);
    } catch (_) {
      return [];
    }
  };

  // INV-MR3: a lookup finds the message's own element first, and falls back to
  // the document so app-level code called from a card still works.
  method('getElementById', (id) =>
    first(`#${escapeSelector(id)}`) || documentQuery.getElementById.call(document, id));
  method('querySelector', (selector) =>
    first(selector) || documentQuery.querySelector.call(document, selector));
  method('querySelectorAll', (selector) => {
    const found = all(selector);
    return found.length ? found : documentQuery.querySelectorAll.call(document, selector);
  });
  method('getElementsByClassName', (name) =>
    all(String(name).trim().split(/\s+/).map((c) => `.${escapeSelector(c)}`).join('')));
  method('getElementsByTagName', (name) =>
    (String(name) === '*' ? all('*') : all(escapeSelector(name))));
  method('getElementsByName', (name) => all(`[name="${escapeSelector(name)}"]`));

  // INV-MR4: the document's collections are the message's own.
  define(document, 'forms', { get: () => all('form') });
  define(document, 'images', { get: () => all('img') });
  define(document, 'links', { get: () => all('a[href], area[href]') });
  define(document, 'styleSheets', {
    get: () => Array.from(all('style')).map((style) => style.sheet).filter(Boolean),
  });

  // INV-MR6: a node the card hands to the document lands in the message.
  define(document, 'body', { get: () => messageOverlay(root) });
  define(document, 'head', { get: () => root });

  // INV-MR7: the load events the card is waiting for are collected, not
  // registered — the real ones fired before the message existed.
  const documentAdd = document.addEventListener.bind(document);
  const windowAdd = window.addEventListener.bind(window);
  method('addEventListener', function (type, listener, options) {
    if (READY_EVENTS.has(type) && listener) {
      collectReady(listener);
      return;
    }
    documentAdd(type, wrapListener(listener), options);
  });
  define(window, 'addEventListener', {
    writable: true,
    value: function (type, listener, options) {
      if (READY_EVENTS.has(type) && listener) {
        collectReady(listener);
        return;
      }
      windowAdd(type, wrapListener(listener), options);
    },
  });
  define(window, 'onload', {
    get: () => null,
    set: (listener) => { if (listener) collectReady(listener); },
  });

  const timers = [];
  for (const name of SCOPED_TIMERS) {
    const original = window[name];
    if (typeof original !== 'function') continue;
    const own = Object.getOwnPropertyDescriptor(window, name);
    timers.push({ name, own });
    Object.defineProperty(window, name, {
      configurable: true,
      writable: true,
      value: function (callback, ...rest) {
        if (typeof callback !== 'function') return original.call(window, callback, ...rest);
        return original.call(window, function (...args) {
          const restore = installDocumentScope(root, () => {});
          try {
            return callback.apply(this, args);
          } finally {
            restore();
          }
        }, ...rest);
      },
    });
  }

  for (const name of SCOPED_OBSERVERS) {
    const Real = window[name];
    if (typeof Real !== 'function') continue;
    const wrap = (callback) => (typeof callback !== 'function' ? callback : function (...args) {
      const restore = installDocumentScope(root, () => {});
      try {
        return callback.apply(this, args);
      } finally {
        restore();
      }
    });
    define(window, name, {
      writable: true,
      value: class extends Real {
        constructor(callback, options) {
          super(wrap(callback), options);
        }
      },
    });
  }

  installed = root;
  return () => {
    if (installed !== root) return;
    installed = null;
    for (const { target, name, own } of defined.reverse()) {
      delete target[name];
      if (own) Object.defineProperty(target, name, own);
    }
    for (const { name, own } of timers) {
      if (own) Object.defineProperty(window, name, own);
      else delete window[name];
    }
  };
}

/**
 * Keeps the document scope in place for the length of an event dispatch, so a
 * card's `onclick` sees the same document its `<script>` saw. Installed once,
 * on the first message rendered.
 */
let bridged = false;
function installEventScope() {
  if (bridged) return;
  bridged = true;
  unwrapOnRemove(document);
  unwrapOnRemove(window);
  installLinkOpener();
  for (const type of SCOPED_EVENTS) {
    document.addEventListener(type, (event) => {
      const root = messageRootOf(event);
      if (!root || !scripted.has(root)) return;
      const restore = installDocumentScope(root, () => {});
      // The card's own handlers all run inside its shadow root. Once the
      // event reaches the host it is the app's listeners' turn, and they —
      // and any timer they start — get the app's document back.
      const host = root.getRootNode().host;
      let done = false;
      const finish = () => {
        if (done) return;
        done = true;
        if (host) host.removeEventListener(type, finish);
        restore();
      };
      if (host) host.addEventListener(type, finish);
      // The dispatch is one task: a microtask runs once it has finished
      // propagating, for an event a card stopped before it left the message.
      // The timeout is only a backstop for a listener that throws past the
      // checkpoint.
      queueMicrotask(finish);
      REAL_SET_TIMEOUT(finish, 0);
    }, true);
  }
}

/** Runs [source] in the page's global scope, so `function f(){}` becomes `f`. */
function runInGlobalScope(source) {
  // `new Function(src)()` gives the script a function scope of its own, so a
  // card that declares the handler its own `onclick=` calls left the attribute
  // pointing at nothing. A real <script> element executes synchronously, in
  // the global scope, and declares its globals.
  const element = document.createElement('script');
  element.textContent = source;
  REAL_HEAD.appendChild(element);
  element.remove();
}

/**
 * Runs a message's `<script>` blocks — or drops them, which is what the
 * message-scripts toggle turns off (nothing else about the message changes).
 */
const SCRIPT_TYPES = new Set([
  '', 'module', 'text/javascript', 'application/javascript', 'text/ecmascript',
  'application/ecmascript', 'application/x-javascript', 'application/x-ecmascript',
  'text/x-javascript', 'text/x-ecmascript', 'text/jscript', 'text/livescript',
  'text/javascript1.0', 'text/javascript1.1', 'text/javascript1.2',
  'text/javascript1.3', 'text/javascript1.4', 'text/javascript1.5',
]);

function isClassicScript(script) {
  const type = (script.getAttribute('type') || '').split(';')[0].trim().toLowerCase();
  return SCRIPT_TYPES.has(type);
}

export function runMessageScripts(root, allowMessageScripts = false) {
  const all = Array.from(root.querySelectorAll('script'));
  if (!allowMessageScripts) {
    all.forEach((script) => script.remove());
    return;
  }
  const scripts = all.filter(isClassicScript);
  if (!scripts.length) return;

  const ready = [];
  scripted.add(root);
  const restoreScope = installDocumentScope(root, (listener) => ready.push(listener));
  // A script inserted this way reports a throw to window.onerror instead of to
  // the caller, and one broken card must not read as an app crash.
  const swallow = (event) => {
    console.error('Message script error:', event.message || event.error);
    event.preventDefault();
  };
  window.addEventListener('error', swallow, true);
  try {
    for (const script of scripts) {
      // ST-style cards read `document.currentScript.previousElementSibling` to
      // find the element they decorate; the real currentScript would be our
      // injected element, sitting in the document's head.
      // Read now: the script is removed once it has run, and a handler that
      // asks later must still get the message's shadow root.
      const parent = script.parentElement;
      const rootNode = script.getRootNode();
      const shim = {
        previousElementSibling: script.previousElementSibling,
        nextElementSibling: script.nextElementSibling,
        parentNode: script.parentNode,
        parentElement: parent,
        closest: (selector) => (parent && parent.closest ? parent.closest(selector) : null),
        getRootNode: () => rootNode,
        dataset: script.dataset,
        getAttribute: (name) => script.getAttribute(name),
      };
      Object.defineProperty(document, 'currentScript', {
        value: shim,
        configurable: true,
      });
      try {
        runInGlobalScope(script.textContent || '');
      } finally {
        delete document.currentScript;
      }
      script.remove();
    }
    for (const listener of ready) {
      try {
        listener.call(document, new Event('DOMContentLoaded'));
      } catch (e) {
        console.error('Message script error:', e);
      }
    }
  } finally {
    window.removeEventListener('error', swallow, true);
    restoreScope();
  }
}

/**
 * Gives a freshly written message body its document: `:target` re-keyed onto
 * the attribute the click dispatcher stamps, the scoped document installed for
 * later events, and the message's own scripts run.
 */
export function installMessageDocument(root, { allowMessageScripts = false } = {}) {
  if (!root) return;
  installEventScope();
  rewriteTargetSelectors(root);
  runMessageScripts(root, allowMessageScripts);
}
