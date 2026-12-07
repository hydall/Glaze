/* The chat's idle screen (Settings → Chat → "Idle screen").
 *
 * Flutter owns the timer: it knows what the page cannot (the composer's focus,
 * the drawer, a sheet over the chat) and calls `bridge.setIdleScreen(on)`.
 * This side does three things:
 *
 *  * reports the reader's input — taps, keys, the wheel, typing — as
 *    `onUserActivity`, which restarts that timer (throttled while awake, every
 *    time while idle so the first tap wakes the chat at once);
 *  * while idle, fades every message out except the one being generated, and
 *    lays the background's sharp, undimmed copy over the blurred one;
 *  * swallows the tap that wakes the chat, so it lands on nothing — the
 *    buttons it would have hit were invisible a moment ago. The chrome (header,
 *    composer, drawer) is faded by Flutter through its own channel; its events
 *    still pass the window first, so the same capture listener catches them.
 *
 * The message kept on screen is the one a reply is streaming into: the typing
 * placeholder, or else the last message (a regeneration or a continue
 * rewrites the last message in place). It stays once its run ends, until the
 * chat wakes — the reader is most likely reading it.
 */

const IDLE_CLASS = 'glaze-idle';
/* Kept on <body> through the fade back in, so the opacity transition runs
 * both ways without overriding the message sections' own transitions the rest
 * of the time. Must outlast the CSS transition in styles.css. */
const FX_CLASS = 'glaze-idle-fx';
const FX_HOLD_MS = 900;
const KEEP_CLASS = 'glaze-idle-keep';
const STREAMING_ID = '__streaming__';
/* While awake, one report per second is plenty to keep the timer from firing. */
const ACTIVITY_THROTTLE_MS = 1000;
/* After a wake (from either side), the gesture that caused it is still in
 * flight: its pointerup and click must not land on a button that just faded
 * back in. Also covers a wake Flutter saw first (its own pointer listener)
 * before the page got the pointerdown. */
const WAKE_GUARD_MS = 600;
const KEEP_REFRESH_MS = 400;

const POINTER_EVENTS = [
  'pointerdown', 'pointerup', 'mousedown', 'mouseup', 'click', 'dblclick',
  'touchstart', 'touchend', 'contextmenu',
];
const STARTS = new Set(['pointerdown', 'mousedown', 'touchstart']);

export class IdleScreen {
  /**
   * @param {object} opts
   * @param {(name: string, args: any[]) => void} opts.send  Flutter transport.
   * @param {() => boolean} opts.isBusy  A reply is on its way.
   * @param {{ setIdle(on: boolean): void }} opts.background
   */
  constructor({ send, isBusy, background }) {
    this._send = send;
    this._isBusy = isBusy;
    this._background = background;
    this.idle = false;
    this._keepId = null;
    this._lastReportAt = 0;
    this._guardUntil = 0;
    this._fxTimer = 0;
    this._refreshTimer = 0;
    this._setupListeners();
  }

  /** Called by Flutter; also by the page itself on a waking tap. */
  setIdle(on) {
    const next = !!on;
    if (next === this.idle) return;
    this.idle = next;
    const body = document.body;
    if (!body) return;
    if (next) {
      clearTimeout(this._fxTimer);
      body.classList.add(FX_CLASS);
      this._keepId = null;
      this.refresh();
      body.classList.add(IDLE_CLASS);
      this._refreshTimer = setInterval(() => this.refresh(), KEEP_REFRESH_MS);
    } else {
      this._guardUntil = Date.now() + WAKE_GUARD_MS;
      clearInterval(this._refreshTimer);
      this._refreshTimer = 0;
      body.classList.remove(IDLE_CLASS);
      clearTimeout(this._fxTimer);
      this._fxTimer = setTimeout(() => {
        body.classList.remove(FX_CLASS);
        this._clearKeep();
      }, FX_HOLD_MS);
    }
    this._background?.setIdle(next);
  }

  /** Re-picks the message kept on screen; cheap, run on a short interval while idle. */
  refresh() {
    if (!this.idle) return;
    if (this._isBusy()) {
      const id = this._busyTargetId();
      if (id) this._keepId = id;
    }
    this._markKeep();
  }

  _busyTargetId() {
    const container = document.getElementById('chat-container');
    if (!container) return null;
    if (container.querySelector(`.message-section[data-message-id="${STREAMING_ID}"]`)) {
      return STREAMING_ID;
    }
    const sections = container.querySelectorAll('.message-section[data-message-id]');
    const last = sections[sections.length - 1];
    return last ? last.dataset.messageId : null;
  }

  _markKeep() {
    const container = document.getElementById('chat-container');
    if (!container) return;
    const id = this._keepId;
    container.querySelectorAll(`.${KEEP_CLASS}`).forEach((el) => {
      if (!id || el.dataset.messageId !== id) el.classList.remove(KEEP_CLASS);
    });
    if (!id) return;
    const el = container.querySelector(`.message-section[data-message-id="${CSS.escape(id)}"]`);
    if (el && !el.classList.contains(KEEP_CLASS)) el.classList.add(KEEP_CLASS);
  }

  _clearKeep() {
    if (this.idle) return;
    this._keepId = null;
    document.querySelectorAll(`.${KEEP_CLASS}`).forEach((el) => el.classList.remove(KEEP_CLASS));
  }

  _report(force) {
    const now = Date.now();
    if (!force && now - this._lastReportAt < ACTIVITY_THROTTLE_MS) return;
    this._lastReportAt = now;
    this._send('onUserActivity', []);
  }

  _setupListeners() {
    const onPointer = (e) => {
      const guarded = Date.now() < this._guardUntil;
      if (this.idle) {
        if (STARTS.has(e.type)) {
          this.setIdle(false);
          this._report(true);
        }
        this._swallow(e);
        return;
      }
      if (guarded) {
        // Keep extending the guard while the waking gesture is still going.
        if (e.type === 'pointerup' || e.type === 'touchend' || e.type === 'mouseup') {
          this._guardUntil = Math.max(this._guardUntil, Date.now() + 350);
        }
        this._swallow(e);
        return;
      }
      if (STARTS.has(e.type)) this._report(false);
    };
    for (const type of POINTER_EVENTS) {
      window.addEventListener(type, onPointer, { capture: true, passive: false });
    }
    window.addEventListener('keydown', (e) => {
      if (this.idle) {
        this.setIdle(false);
        this._report(true);
        this._swallow(e);
        return;
      }
      this._report(false);
    }, true);
    // Typing on a soft keyboard does not always come with key events.
    window.addEventListener('input', () => this._report(false), true);
    window.addEventListener('wheel', (e) => {
      if (this.idle) {
        this.setIdle(false);
        this._report(true);
        this._swallow(e);
        return;
      }
      this._report(false);
    }, { capture: true, passive: false });
  }

  _swallow(e) {
    e.stopImmediatePropagation();
    if (e.cancelable) e.preventDefault();
  }
}
