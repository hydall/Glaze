/* Keeps the caret of an edited message in view while the soft keyboard is up.
 *
 * The WebView is full-screen and the keyboard, the composer and the header
 * cover parts of it, so something has to scroll the caret out from under them.
 * It must not be done on every caret move, though. While the user drags the
 * caret or a selection handle, the caret is wherever the finger is: scrolling
 * it back into view puts the next line under the finger, the next touch event
 * moves the caret onto that line, and it is scrolled back again. At the rate a
 * touch screen reports, a finger resting on the edge threw the chat dozens of
 * lines away within half a second.
 *
 * The browser's own reveal does exactly that, with `scroll-padding` as the
 * edge. So while the keyboard is up, or the message is edited by touch, the
 * `edit-keyboard` class drops the container's scroll-padding, which leaves the browser nothing to reveal short
 * of the real edge of the screen, and this class scrolls instead: at once after
 * typing, where no finger is involved, and otherwise at a limited speed that
 * grows with how far past the edge the caret is.
 *
 * A handle drag cannot be told apart from other caret moves here: the handles
 * are native windows and their touches never reach the page. */
import { textareaCaretRect } from './textarea_caret.js';

/* A selection change this soon after an input event is the typing itself. */
const TYPING_WINDOW_MS = 150;
/* How long after the keyboard starts rising its inset may still be settling. */
const KEYBOARD_RISE_MS = 700;

/* Scroll speed, px/s: `gain` per px the caret is past the edge, clamped. */
const DRAG_SPEED = { gain: 4, min: 50, max: 500 };
const REVEAL_SPEED = { gain: 10, min: 200, max: 4000 };

function editedTextarea() {
  const el = document.activeElement;
  return el?.classList.contains('edit-textarea') ? el : null;
}

function selectionOf(textarea) {
  return { textarea, start: textarea.selectionStart, end: textarea.selectionEnd };
}

export class EditCaretKeeper {
  /* [getFullHeight] is the height of the WebView's box, which the keyboard may
   * have shortened the container from; 0 when not known. */
  constructor(getContainer, getFullHeight = () => 0) {
    this._getContainer = getContainer;
    this._getFullHeight = getFullHeight;
    this._keyboardVisible = false;
    // The last press was a finger's. Selection handles can be dragged with no
    // keyboard up, and the browser's reveal runs away from them just the same.
    this._touch = false;
    this._typedAt = -Infinity;
    this._revealUntil = -Infinity;
    this._selection = null;
    this._checkRaf = 0;
    this._scrollRaf = 0;

    document.addEventListener('input', () => { this._typedAt = performance.now(); }, true);
    document.addEventListener('selectionchange', () => this._onSelectionChange());
    document.addEventListener('focusin', () => {
      // Where the caret starts out is not a move: a fresh editor has it at the
      // end of the text, usually far below what is on screen.
      const textarea = editedTextarea();
      if (textarea) this._selection = selectionOf(textarea);
      this._syncScrollPadding();
    });
    document.addEventListener('focusout', () => this._syncScrollPadding());
    document.addEventListener('pointerdown', (e) => {
      this._touch = e.pointerType === 'touch';
      this._syncScrollPadding();
    }, { passive: true, capture: true });
    // The user took the scroll over.
    const yieldToUser = () => { this._revealUntil = -Infinity; this._stop(); };
    for (const type of ['touchstart', 'wheel']) {
      document.addEventListener(type, yieldToUser, { passive: true, capture: true });
    }
  }

  /* Whether the caret is ours to reveal rather than the browser's. */
  get _active() {
    return this._keyboardVisible || this._touch;
  }

  setKeyboardVisible(visible) {
    if (visible === this._keyboardVisible) return;
    this._keyboardVisible = visible;
    this._syncScrollPadding();
    if (!visible) {
      this._revealUntil = -Infinity;
      this._stop();
      return;
    }
    this._revealUntil = performance.now() + KEYBOARD_RISE_MS;
    this.onInsetChanged();
  }

  /* The keyboard came up over the caret: bring it back. Later inset changes
   * (the keyboard's suggestion strip) leave the chat where the user put it, and
   * so does a caret that was off screen to begin with: the keyboard is not what
   * hid it, and going to it takes the chat to the end of a long message. */
  onInsetChanged() {
    if (!this._keyboardVisible || performance.now() > this._revealUntil) return;
    const textarea = editedTextarea();
    if (!textarea || !this._onScreen(textarea, textarea.selectionEnd)) return;
    this._bringIntoView(textarea, textarea.selectionEnd, REVEAL_SPEED);
  }

  /* Whether the line at [offset] is on the screen, covered or not. */
  _onScreen(textarea, offset) {
    const container = this._getContainer();
    const caret = container && textareaCaretRect(textarea, offset);
    if (!caret) return false;
    const top = container.getBoundingClientRect().top;
    const height = Math.max(container.clientHeight, this._getFullHeight() || 0);
    return caret.bottom > top && caret.top < top + height;
  }

  _syncScrollPadding() {
    this._getContainer()?.classList.toggle(
      'edit-keyboard', this._active && !!editedTextarea());
  }

  _onSelectionChange() {
    if (!this._active || this._checkRaf || !editedTextarea()) return;
    this._checkRaf = requestAnimationFrame(() => {
      this._checkRaf = 0;
      const textarea = editedTextarea();
      if (!textarea || !this._active) return;
      const typed = performance.now() - this._typedAt < TYPING_WINDOW_MS;
      const offset = this._movedOffset(textarea, typed);
      if (offset === undefined) return;
      if (offset === null) { this._stop(); return; }
      this._bringIntoView(textarea, offset, typed ? null : DRAG_SPEED);
    });
  }

  /* The caret, or the edge of the selection that just moved. Null when both
   * edges did — a long press or "select all", made where the user is already
   * looking. Undefined when neither did and nothing was typed: that is no move
   * at all, and a running reveal goes on. */
  _movedOffset(textarea, typed) {
    const before = this._selection;
    const now = selectionOf(textarea);
    this._selection = now;
    const known = before?.textarea === textarea;
    const startMoved = !known || now.start !== before.start;
    const endMoved = !known || now.end !== before.end;
    if (!startMoved && !endMoved && !typed) return undefined;
    if (now.start === now.end) return now.end;
    if (startMoved === endMoved) return null;
    return startMoved ? now.start : now.end;
  }

  /* How far, in px, the chat has to scroll for the line at [offset] to clear the
   * chrome; negative is up. The inline scroll-padding still names the covered
   * parts: the class only overrides what the browser makes of it. */
  _overshoot(container, textarea, offset) {
    const caret = textareaCaretRect(textarea, offset);
    if (!caret) return 0;
    const box = container.getBoundingClientRect();
    const top = box.top + (parseFloat(container.style.scrollPaddingTop) || 0);
    const bottom = box.top + container.clientHeight
      - (parseFloat(container.style.scrollPaddingBottom) || 0);
    if (bottom - top < caret.bottom - caret.top) return 0;
    if (caret.bottom > bottom) return caret.bottom - bottom;
    if (caret.top < top) return caret.top - top;
    return 0;
  }

  /* Scrolls at [speed], or in one step when it is null. Called again for every
   * caret move, so a running scroll is re-aimed rather than restarted. */
  _bringIntoView(textarea, offset, speed) {
    const container = this._getContainer();
    const distance = container ? this._overshoot(container, textarea, offset) : 0;
    if (Math.abs(distance) < 1) { this._stop(); return; }
    if (!speed) {
      this._stop();
      container.scrollTop += distance;
      return;
    }
    this._speed = speed;
    this._position = container.scrollTop;
    this._target = this._position + distance;
    if (this._scrollRaf) return;
    this._frameAt = performance.now();
    this._scrollRaf = requestAnimationFrame((now) => this._step(container, now));
  }

  _step(container, now) {
    this._scrollRaf = 0;
    const left = this._target - this._position;
    const { gain, min, max } = this._speed;
    const pace = Math.min(max, Math.max(min, Math.abs(left) * gain));
    // A late frame must not turn into a jump.
    const dt = Math.min(50, Math.max(0, now - this._frameAt)) / 1000;
    this._frameAt = now;
    const move = Math.min(Math.abs(left), pace * dt);
    this._position += Math.sign(left) * move;
    container.scrollTop = this._position;
    // The end of the list, or someone else scrolled.
    if (Math.abs(container.scrollTop - this._position) > 1.5) return;
    if (Math.abs(this._target - this._position) < 0.5) return;
    this._scrollRaf = requestAnimationFrame((t) => this._step(container, t));
  }

  _stop() {
    cancelAnimationFrame(this._scrollRaf);
    this._scrollRaf = 0;
  }
}
