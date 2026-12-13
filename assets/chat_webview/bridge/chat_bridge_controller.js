/* Extracted from ../bridge.legacy.js. Keep public behavior stable. */

import { GenTimer } from './gen_timer.js';
import { ImgGenTimer } from './imggen_timer.js';
import { refreshImgGenPlaceholderState } from '../renderer/imggen_placeholder.js';
import { MessageUpdateBatcher } from './message_update_batcher.js';
import { SelectionManager } from './selection_manager.js';
import { EditController } from './edit_controller.js';
import { textareaCaretRect } from './textarea_caret.js';
import { SwipeGestureHandler } from './swipe_gesture_handler.js';
import { ScrollRelay } from './scroll_relay.js';
import { InteractionDispatch } from './interaction_dispatch.js';
import { PanelHost } from './panel_host.js';
import { sanitizeExtBlockHtml } from './html_sanitizer.js';
import { stripExternalMedia } from './external_media.js';
import { dropExternalHoists } from '../renderer/message_document.js';
import { parseImageResultElement, parseImagePendingPayload, parseImageResultPayload } from '../formatter/formatter.js';

/* Breathing room the caret keeps from the chrome it is being revealed past.
 * Landing the caret exactly on the input bar's edge reads as though it is
 * still half under it. */
const CARET_REVEAL_GUTTER_PX = 12;
/* How far the list must be from the first message before the scroll-to-top
 * button is worth showing. Mirrors the 100px the scroll-to-bottom button uses
 * (see emitScrollToBottomVisibility). */
const SCROLL_TO_TOP_THRESHOLD_PX = 100;
/* How recently the reader must have touched the list for an upward scroll to
 * count as theirs. Spacer rewrites and late image heights move scrollTop on
 * their own; without this the correction after a chat's opening jump read as
 * the reader scrolling up and put the button on screen unprompted. */
const USER_SCROLL_INPUT_WINDOW_MS = 1000;
import { ICON } from '../renderer/icon_library.js';
import { applyTypingPhase } from '../renderer/typing_phase.js';
import { retryFailedLocalImages } from '../renderer/local_image_retry.js';
import { refreshMessageLayout, setMessageLayout } from '../renderer/theme_layout.js';
import {
  BackgroundLayers,
  applyMessageSettingsClasses,
  applyThemeVars,
  normalizeLayout,
  setChatFont,
} from './page_theme.js';

/* Id of the virtual typing placeholder. It is not a persisted message: Flutter
 * owns one constant id for it and the page keeps it pinned to the tail, so a
 * persisted message that lands while it is up never slots in underneath. */
const STREAMING_ID = '__streaming__';
/* Must match the .msg-body.translation-fade-out duration in styles.css. */
const TRANSLATION_FADE_OUT_MS = 140;

export class Bridge {
  constructor(renderer, virtualList) {
    this.renderer = renderer;
    this.virtualList = virtualList;
    this._background = new BackgroundLayers();
    // Display-only translations, id -> { original, text, label }. `text` is
    // null while the request is in flight. Never written into the section's
    // datasets: rawText / sourceText keep the original, so edit, copy and
    // everything Flutter reads back stay on the stored message.
    this._translations = new Map();
    this.translationEnabled = false;
    this._pendingRequests = new Map();
    this._requestCounter = 0;
    this.isGenerating = false;
    this.isGeneratingImage = false;
    this.isPostGenRunning = false;
    // A send is painted but its generation has not been published yet. The
    // typing bubble is already on screen for it, so the elapsed clock under
    // the bubble runs on this too — see _syncGenerationTimer().
    this.isSendPending = false;
    // Label under the typing pencil, naming the phase the generation is
    // actually in. Empty = the renderer's default. See setGenerationPhase().
    this.generationPhaseText = '';
    // Placeholder element lifted out by clearAll, waiting for the setMessages
    // that follows it. See _keepingPlaceholderLast().
    this._parkedPlaceholder = null;
    // Whether Flutter still believes a typing placeholder is on screen. The
    // page may carry that node across a re-render of the same list, but it
    // must never bring one back on its own: `updateMessage` is rAF-batched, so
    // a delta issued before the placeholder was taken away can execute after
    // it, and the re-create branch in _executeUpdateMessage would then put the
    // finished reply back on screen as a second copy of itself.
    this._placeholderActive = false;
    // Scroll-hide header state. Lifted out of the _setupScrollListener closure
    // so the rest of the controller can reach it: _ensureHeaderReachable()
    // un-hides the header when the list shrinks out of scroll range, and
    // showHeader() clears it when a chat opens.
    this._headerHidden = false;
    // Last scroll offset the header tracker decided on, and the deadline until
    // which it only re-baselines instead of deciding. Both are instance fields
    // so showHeader() can reset them — see showHeader() for why that matters.
    this._headerLastTop = 0;
    this._headerRebaselineUntil = 0;
    // Scroll-to-top button. `_scrolledUpFromTop` latches once the reader
    // scrolls up away from the first message; a downward scroll does not take
    // the button away, only returning to the top does. `_lastScrollToTopShown`
    // caches the emitted state so a chat open can realign it (see showHeader()).
    this._scrolledUpFromTop = false;
    this._lastScrollToTopShown = null;
    // Last wheel / touch / key event on the list, used to tell a reader's
    // upward scroll from a layout correction (see USER_SCROLL_INPUT_WINDOW_MS).
    this._lastUserScrollInputAt = 0;
    this._genTimer = new GenTimer(renderer);
    this._imgGenTimer = new ImgGenTimer();
    this._updateBatcher = new MessageUpdateBatcher();
    this._selectionManager = new SelectionManager(
      (name, args) => this._sendToFlutter(name, args),
      () => this._orderedMessageIds(),
      () => this._allMessageSections(),
    );
    this._editController = new EditController((name, args) => this._sendToFlutter(name, args));
    this._interaction = new InteractionDispatch(this);
    this._charName = null;
    this._personaName = null;
    this._charAvatarUrl = null;
    this._personaAvatarUrl = null;
    this.batterySaver = false;
    this.disableSwipeRegeneration = false;
    // Settings → Chat → "Auto-scroll while streaming", stored inverted. Only
    // the follow during a generation is gated; a send still jumps down.
    this.disableStreamAutoScroll = false;
    virtualList.isFollowSuppressed = () =>
      this.disableStreamAutoScroll && !!this.isGenerating;
    // One "a message tried to run JS" report per WebView load — see
    // notifyMessageScriptBlocked().
    this._messageScriptBlockedNotified = false;
    // Live elapsed clock for running ext-blocks (see _ensureExtBlockTicker).
    this._extBlockTicker = null;
    // Localized "Generating image…" label for the block image placeholder.
    // Flutter passes it with each showExtBlocksPanel; the default keeps a panel
    // rendered before the first push readable.
    this._extBlockImageGenLabel = 'Generating image…';
    renderer.selectionManager = this._selectionManager;
    this._swipeHandler = new SwipeGestureHandler(
      (name, args) => this._sendToFlutter(name, args),
      () => this.virtualList.container,
      () => this.isGenerating,
      () => this.disableSwipeRegeneration,
    );
    // Windows-only path: the embedder never delivers touchpad pans to WebView2
    // as wheel events, and the plugin shrinks mouse-wheel notches, so Flutter
    // relays both through here.
    this._scrollRelay = new ScrollRelay(() => this.virtualList.container);
    // Bottom-inset reconciliation state — see setBottomPadding().
    // `_bottomInsetPx` is the inset Flutter measured from the bottom edge of the
    // full-size WebView box (input bar + keyboard/drawer + safe area);
    // `_viewportFullH` is that box's height in Flutter logical px. Comparing the
    // latter against the live container height reveals how much of the inset the
    // embedder already removed by shrinking the WebView's own viewport.
    this._bottomInsetPx = 0;
    this._viewportFullH = 0;
    // The part of `_bottomInsetPx` whose changes must not move the reading
    // position — the composer's height while the "follow the composer" setting
    // is off, otherwise 0. See setBottomPadding().
    this._nonScrollingInsetPx = 0;
    // Re-pin glide state (see _glideScrollTo). `_atBottom` is the live
    // parked-at-bottom flag kept by the scroll listener; the very first inset
    // application lands instantly so the chat doesn't slide into place on open.
    this._atBottom = true;
    this._repinAnimating = false;
    this._repinRaf = 0;
    this._bottomInsetApplied = false;
    this._setupScrollListener();
    this._setupViewportShrinkListener();
    this._setupDocumentScrollLock();
    this._setupInteractionListener();
    this._setupGlazeRequestRelay();
    this._setupImageClickForward();
    this._swipeHandler.setup();
  }

  /* ---------- Identity (active char / persona) ---------- */
  setIdentity(opts) {
    opts = opts || {};
    if ('charName' in opts) this._charName = opts.charName || null;
    if ('personaName' in opts) this._personaName = opts.personaName || null;
    if ('charAvatarUrl' in opts) this._charAvatarUrl = opts.charAvatarUrl || null;
    if ('personaAvatarUrl' in opts) this._personaAvatarUrl = opts.personaAvatarUrl || null;
    this._refreshIdentityDom();
  }

  _refreshIdentityDom() {
    const sections = document.querySelectorAll('.message-section.user, .message-section.char');
    sections.forEach(section => {
      const isUser = section.classList.contains('user');
      const stored = section.dataset.personaName || '';
      // Every user message wears the active persona, so a switch re-faces the
      // whole chat at once.
      const newName = isUser
        ? (this._personaName || 'You')
        : (this._charName || stored || 'Character');
      const newAvatarUrl = isUser ? this._personaAvatarUrl : this._charAvatarUrl;

      const label = section.querySelector('.msg-name-label');
      if (label) label.textContent = newName;
      refreshMessageLayout(section, { name: newName, avatarUrl: newAvatarUrl || '' });

      const avatar = section.querySelector('.msg-avatar');
      if (!avatar) return;
      const existingImg = avatar.querySelector('img');
      if (newAvatarUrl) {
        if (existingImg) {
          if (existingImg.src !== newAvatarUrl) existingImg.src = newAvatarUrl;
          existingImg.alt = newName;
        } else {
          avatar.textContent = '';
          const img = document.createElement('img');
          img.src = newAvatarUrl;
          img.alt = newName;
          avatar.appendChild(img);
        }
      } else {
        if (existingImg) existingImg.remove();
        avatar.textContent = (newName.charAt(0) || '?').toUpperCase();
      }
      // The avatar may have been created here rather than in the section
      // build, so it is wired for a retry the same way.
      retryFailedLocalImages(avatar);
    });
  }

  /* Names the phase of the running generation in the typing bubble. Called
   * from Flutter on every transition (prompt assembly -> retrieval -> waiting
   * on the model -> streaming -> post-gen), and with an empty string when the
   * run ends so the next bubble starts from the default label instead of the
   * last phase of the previous turn. */
  setGenerationPhase(text) {
    const next = typeof text === 'string' ? text : '';
    if (next === this.generationPhaseText) return;
    this.generationPhaseText = next;
    this._applyGenerationPhase();
  }

  /* A typing bubble is only ever on screen for the live generation, so every
   * `.typing-text` currently rendered belongs to this phase. */
  _applyGenerationPhase() {
    const reduceMotion = window.matchMedia
      && window.matchMedia('(prefers-reduced-motion: reduce)').matches;
    const animate = !this.batterySaver && !reduceMotion;
    document.querySelectorAll('.typing-container .typing-text').forEach((el) => {
      applyTypingPhase(el, this.generationPhaseText, animate);
    });
  }

  setGenerating(value) {
    const wasGenerating = this.isGenerating;
    this.isGenerating = !!value;
    this._syncGenerationTimer();
    // A cancelled generation trims its empty placeholder, so the list can
    // shrink right here — possibly below the scroll range a hidden header
    // needs to be scrolled back into view. See _ensureHeaderReachable().
    if (wasGenerating && !this.isGenerating) this._ensureHeaderReachable();
  }

  /* The send window that precedes a generation: the user's message is painted
   * and the durable append is still in flight. Nothing else in the page reads
   * it — it only keeps the elapsed clock honest, so the bubble does not sit
   * there without one for as long as that write takes. */
  setSendPending(value) {
    this.isSendPending = !!value;
    this._syncGenerationTimer();
  }

  setPostGenRunning(value) {
    this.isPostGenRunning = !!value;
  }

  // The image stage is the only thing that generates from an `[IMG:GEN…]` tag,
  // so this flag is what tells a pending block apart from a running one
  // (INV-IG1). The transition carries no re-render of its own — the reply's
  // last chunk is already painted — so the placeholders are restamped here,
  // and the ticker is woken for the clocks that just started.
  setImageGenerating(value) {
    this.isGeneratingImage = !!value;
    refreshImgGenPlaceholderState();
    this._imgGenTimer.ensureRunning();
  }

  _syncGenerationTimer() {
    // Post-generation work is deliberately absent here: the reply is written
    // by then and its badge is final. The send window is not — the bubble it
    // puts up is the same bubble the reply streams into, so the clock spans
    // both and `ensureRunning` keeps the hand-off from restarting it.
    if (this.isGenerating || this.isSendPending) {
      this._genTimer.ensureRunning();
    } else {
      this._genTimer.stop();
    }
  }

  /* ---------- Flutter transport ---------- */
  _sendToFlutter(name, args) {
    if (window.flutter_inappwebview) {
      window.flutter_inappwebview.callHandler(name, ...args);
    }
  }

  _requestToFlutter(name, args, timeoutMs = 60000) {
    return new Promise((resolve, reject) => {
      const requestId = `${name}_${++this._requestCounter}`;
      const timer = setTimeout(() => {
        this._pendingRequests.delete(requestId);
        reject(new Error(`Bridge request "${name}" timed out after ${timeoutMs}ms`));
      }, timeoutMs);
      this._pendingRequests.set(requestId, { resolve, reject, timer });
      this._sendToFlutter(name, [requestId, ...args]);
    });
  }

  _setupGlazeRequestRelay() {
    window.addEventListener('message', async (e) => {
      const data = e.data || {};
      if (!data || data.type !== 'glaze:request') return;
      if (!e.source) return;
      // Panels are answered by their host, which stamps the panel identity.
      if (this._panelHost && this._panelHost.owns(e.source)) return;
      try {
        const result = await this._callGlazeBridge({
          id: data.id,
          method: data.method,
          params: data.params || {},
          context: data.context || {},
        });
        e.source.postMessage({ type: 'glaze:response', id: data.id, ok: true, result }, '*');
      } catch (error) {
        e.source.postMessage({
          type: 'glaze:response',
          id: data.id,
          ok: false,
          error: { code: error && error.code, message: String(error && error.message ? error.message : error) },
        }, '*');
      }
    });
  }

  async _callGlazeBridge(request) {
    if (!window.flutter_inappwebview || !window.flutter_inappwebview.callHandler) {
      throw new Error('Flutter bridge is not available');
    }
    const response = await window.flutter_inappwebview.callHandler('glazeBridge', request);
    if (response && response.ok === false) {
      const error = response.error || {};
      const bridgeError = new Error(error.message || 'Glaze bridge error');
      bridgeError.code = error.code;
      throw bridgeError;
    }
    return response && Object.prototype.hasOwnProperty.call(response, 'result')
      ? response.result
      : response;
  }

  _resolveRequest(requestId, result) {
    const pending = this._pendingRequests.get(requestId);
    if (!pending) return;
    clearTimeout(pending.timer);
    this._pendingRequests.delete(requestId);
    pending.resolve(result);
  }

  _rejectRequest(requestId, error) {
    const pending = this._pendingRequests.get(requestId);
    if (!pending) return;
    clearTimeout(pending.timer);
    this._pendingRequests.delete(requestId);
    pending.reject(new Error(error));
  }

  /* ---------- Scroll / load-more ---------- */

  // Windows touchpad pan relayed by Flutter, a frame's worth in CSS pixels;
  // evened out and followed a frame or two behind. See ./scroll_relay.js for
  // why the embedder can't deliver it itself.
  trackpadScroll(dx, dy, x, y) {
    this._scrollRelay.pan(dx, dy, x, y);
  }

  // The fingers touched the pad: a flick still gliding stops.
  trackpadScrollStart() {
    this._scrollRelay.panStart();
  }

  // The fingers left the pad at (vx, vy) CSS px/s, wheel sign: the chat
  // carries the motion on and lets it die away, as a Flutter list does.
  trackpadScrollEnd(vx, vy) {
    this._scrollRelay.panEnd(vx, vy);
  }

  // Windows mouse-wheel notch relayed by Flutter, in the CSS pixels a browser
  // would scroll it; spread over the frames that follow. See ./scroll_relay.js
  // for why the copy the plugin forwards itself is no use.
  wheelScroll(dx, dy, x, y) {
    this._scrollRelay.wheel(dx, dy, x, y);
  }

  // Flutter relays the mouse wheel through wheelScroll from now on: the
  // trusted copy the plugin still forwards for every notch is to be dropped.
  relayNativeWheel(on) {
    this._scrollRelay.relayNativeWheel(on);
  }

  // True while the list is being scrolled by us rather than by the user. The
  // virtual list raises the flag around its own scrolls (streaming
  // auto-follow, scroll-to-bottom / -message, anchor restore) and the bridge
  // raises it around the bottom-inset re-pin glide (see
  // _reconcileBottomInset), which also drives `_repinAnimating`.
  _isProgrammaticScroll() {
    return !!(this._repinAnimating || this.virtualList?.isProgrammaticScrolling);
  }

  // Re-shows the header when scrolling can no longer bring it back.
  //
  // The tracker only un-hides on an upward scroll, so a hidden header stays
  // recoverable only while the list has scroll range left. Losing it strands
  // the header off screen with no gesture that could restore it — which is
  // what a cancelled generation does when it trims its empty placeholder and
  // the remaining chat is shorter than the viewport.
  //
  // Deliberately conditional: while the list still scrolls, the header belongs
  // to the user, so this must not undo a hide they asked for by scrolling down
  // mid-stream. Emitting keeps JS the single source of truth for the Flutter
  // header state.
  _ensureHeaderReachable() {
    if (!this._headerHidden) return;
    const container = this.virtualList?.container;
    if (!container) return;
    // Mirrors the `st > 50` hide threshold: with less range than that left
    // there is no upward scroll available to bring the header back.
    if (container.scrollHeight - container.clientHeight > 50) return;
    this._headerHidden = false;
    this._sendToFlutter('onHeaderScroll', [false]);
  }

  // Re-shows the header and re-baselines the hide-on-scroll tracker. Flutter
  // calls this whenever a chat is opened or a session is switched.
  //
  // The WebView — and therefore this controller — is kept alive across chats
  // (see chat_webview_keep_alive.dart), so both `_headerHidden` and the scroll
  // baseline carry over from the chat that was open before. That broke a chat
  // open two ways: the load's jump to the bottom of the new chat read as one
  // large downward scroll and hid the header the instant the chat appeared,
  // and a stale `_headerHidden === true` left JS disagreeing with Flutter's
  // fresh state — since this tracker only emits on transitions, the desync
  // then persisted and the header stopped responding to scrolling at all.
  //
  // Emitted unconditionally so Flutter's state is realigned even when JS
  // already believed the header was visible.
  showHeader() {
    this._headerHidden = false;
    this._headerLastTop = this.virtualList?.container?.scrollTop || 0;
    // The messages land and the list jumps to the bottom over the frames right
    // after this call; those scrolls are programmatic, not user intent. Matches
    // the window setMessages() already uses to suppress load-more.
    this._headerRebaselineUntil = Date.now() + 1000;
    this._sendToFlutter('onHeaderScroll', [false]);
    // Same carried-over-state problem for the scroll-to-top button: the latch
    // belongs to the chat being left, so clear it for the fresh one. The
    // reconciler below is flushed too, so Flutter does not keep a button the
    // new chat has nothing to scroll. The input timestamp goes with it, so a
    // gesture from the previous chat cannot arm the button here.
    this._scrolledUpFromTop = false;
    this._lastUserScrollInputAt = 0;
    this._emitScrollToTopVisibility(false);
  }

  // Emits the scroll-to-top button state, deduped. An instance method (not a
  // closure in _setupScrollListener) so showHeader() and scrollToTop() can
  // realign the cached value instead of racing a stale one.
  _emitScrollToTopVisibility(show) {
    if (this._lastScrollToTopShown === show) return;
    this._lastScrollToTopShown = show;
    this._sendToFlutter('onScrollToTopVisibility', [show]);
  }

  _setupScrollListener() {
    let loadMoreCooldown = false;
    let lastLoadTop = 0;
    let lastShowScrollToBottom = null;
    // Header hide-on-scroll (ported from Glaze/src/core/services/ui.js initHeaderScroll).
    // `_headerHidden` / `_headerLastTop` are instance fields (see constructor)
    // so _ensureHeaderReachable() can re-show the header when the list shrinks
    // and showHeader() can re-baseline the tracker when a chat opens.
    let ticking = false;
    const container = this.virtualList.container;

    // Reconcile the scroll-to-top button from the current offset. The latch
    // (`_scrolledUpFromTop`) only turns on from an upward move; this clears it
    // again at the top and emits, so every path out of updateHeader — including
    // the early returns — leaves the button consistent with where the list is.
    const syncScrollToTop = () => {
      if (container.scrollTop <= SCROLL_TO_TOP_THRESHOLD_PX) {
        this._scrolledUpFromTop = false;
      }
      this._emitScrollToTopVisibility(
        this._scrolledUpFromTop &&
          container.scrollTop > SCROLL_TO_TOP_THRESHOLD_PX,
      );
    };

    // An upward move only arms the button when the reader made it: one of
    // these input events has to be behind it. `_headerLastTop` is the offset
    // the move is compared against, so read it before it is advanced.
    const isUserScrollUp = (st) =>
      st > SCROLL_TO_TOP_THRESHOLD_PX &&
      st < this._headerLastTop - 3 &&
      Date.now() - this._lastUserScrollInputAt < USER_SCROLL_INPUT_WINDOW_MS;

    const emitScrollToBottomVisibility = () => {
      const distanceFromBottom =
        container.scrollHeight - container.scrollTop - container.clientHeight;
      // Live parked-at-bottom flag for the inset reconciler. Frozen while our
      // own re-pin glide runs: its intermediate offsets all read as "not at
      // bottom", and letting those through would make a mid-glide correction
      // (the keyboard settle push) re-aim at the wrong offset.
      if (!this._repinAnimating) this._atBottom = distanceFromBottom < 5;
      // Mirror Vue ChatView.onScroll(): button appears past 100px from bottom.
      const show = distanceFromBottom > 100;
      if (lastShowScrollToBottom === show) return;
      lastShowScrollToBottom = show;
      this._sendToFlutter('onScrollToBottomVisibility', [show]);
    };
    // A reply that grows below a reader who turned the streaming follow off
    // fires no scroll event, so updateMessage re-checks the button itself.
    this._emitScrollToBottomVisibility = emitScrollToBottomVisibility;

    // Content that grows or shrinks *above* the reader moves `scrollTop` with
    // it — a page of older messages prepended, rows mounting above the viewport
    // at their real heights, the browser's own scroll anchoring — while the
    // text on screen does not move at all. Read as scrolling, each of those hid
    // the header and the next upward flick brought it back: the header bouncing
    // on every load-more. So the baseline is carried along with the row at the
    // top of the screen, and only what moves that row on screen counts.
    let headerRef = null;
    let headerRefTop = 0;
    const followHeaderRef = (st) => {
      if (headerRef && headerRef.isConnected) {
        this._headerLastTop += headerRef.offsetTop - headerRefTop;
      }
      headerRef = null;
      const vl = this.virtualList;
      // offsetTop is measured from the body, scrollTop from the container.
      const base = container.offsetTop;
      for (let i = vl.renderStart; i < vl.renderEnd; i++) {
        const el = vl.items[i]?.el;
        if (el && el.isConnected && el.offsetTop - base + el.offsetHeight > st) {
          headerRef = el;
          headerRefTop = el.offsetTop;
          break;
        }
      }
    };

    const updateHeader = () => {
      ticking = false;
      const st = container.scrollTop;
      followHeaderRef(st);
      // Right after showHeader() the list is still being filled and scrolled to
      // the bottom programmatically. Follow the offset without deciding, so the
      // jump is never mistaken for the user scrolling down.
      if (Date.now() < this._headerRebaselineUntil) {
        this._headerLastTop = st <= 0 ? 0 : st;
        syncScrollToTop();
        return;
      }
      // Scrolls we caused ourselves are not user intent: the streaming
      // auto-follow, the keyboard / input-bar re-pin glide, scroll-to-message
      // and the anchor restore all move scrollTop on their own. Follow the
      // offset without deciding, so none of them hides the header.
      //
      // This replaced a blanket freeze on the generation flag, which suspended
      // hide-on-scroll for the whole streaming window: during a long reply the
      // header simply stopped responding to scrolling. Only the auto-follow
      // needs suppressing, and it already announces itself through the virtual
      // list's own programmatic-scroll flag.
      //
      // An upward move still restores an already-hidden header. The auto-follow
      // only ever pins downward, so an upward one inside this window is the
      // user's — and it is how they detach from the follow in the first place
      // (the flag stays set for ~80ms after the last pin, see smartScroll()).
      if (this._isProgrammaticScroll()) {
        if (st < this._headerLastTop - 3) {
          if (this._headerHidden) {
            this._headerHidden = false;
            this._sendToFlutter('onHeaderScroll', [false]);
          }
          // The auto-follow only ever pins downward, so an upward move inside
          // its window is the reader's — and it is how they detach from the
          // follow in the first place.
          if (isUserScrollUp(st)) this._scrolledUpFromTop = true;
        }
        this._headerLastTop = st <= 0 ? 0 : st;
        syncScrollToTop();
        return;
      }
      // A shrink can clamp scrollTop without leaving room to scroll back up.
      this._ensureHeaderReachable();
      if (st < 0 || st + container.clientHeight > container.scrollHeight) {
        this._headerLastTop = st <= 0 ? 0 : st;
        syncScrollToTop();
        return;
      }
      if (st > this._headerLastTop + 3 && st > 50) {
        if (!this._headerHidden) {
          this._headerHidden = true;
          this._sendToFlutter('onHeaderScroll', [true]);
        }
      } else if (st < this._headerLastTop - 3) {
        if (this._headerHidden) {
          this._headerHidden = false;
          this._sendToFlutter('onHeaderScroll', [false]);
        }
        // An upward move away from the top is what arms the scroll-to-top
        // button; a downward one never takes it away, only reaching the top.
        if (isUserScrollUp(st)) this._scrolledUpFromTop = true;
      }
      syncScrollToTop();
      this._headerLastTop = st <= 0 ? 0 : st;
    };

    container.addEventListener('scroll', () => {
      // Load-more on upward scroll near top.
      if (!loadMoreCooldown && !this._suppressLoadMore) {
        const st = container.scrollTop;
        const scrollingUp = st < lastLoadTop;
        lastLoadTop = st;
        if (scrollingUp && this.virtualList.isNearTop(500)) {
          loadMoreCooldown = true;
          this._sendToFlutter('onLoadMore', []);
          setTimeout(() => { loadMoreCooldown = false; }, 500);
        }
      }
      // Header hide via rAF throttling.
      if (!ticking) {
        ticking = true;
        requestAnimationFrame(updateHeader);
      }
      emitScrollToBottomVisibility();
    }, { passive: true });

    // A reader's scroll always has one of these in front of it (the Windows
    // touchpad and wheel are replayed as a synthetic wheel — see ScrollRelay),
    // so the
    // timestamp is the tell between a real upward scroll and a layout
    // correction. Passive: none of them preventDefault.
    for (const type of ['wheel', 'touchstart', 'touchmove', 'keydown']) {
      container.addEventListener(
        type,
        () => { this._lastUserScrollInputAt = Date.now(); },
        { passive: true },
      );
    }

    requestAnimationFrame(emitScrollToBottomVisibility);
    requestAnimationFrame(() => this._emitScrollToTopVisibility(false));
  }

  /* ---------- Viewport shrink (soft keyboard) ---------- */
  // Whether the soft keyboard shrinks the WebView's own viewport or merely
  // overlays it is decided by the embedder (Android window resize mode +
  // edge-to-edge, iOS WKWebView, desktop), and Flutter cannot tell which
  // happened — every earlier attempt to hard-code one answer broke the other
  // case. So the container measures it: `#chat-container` is `height: 100vh`,
  // and any shrink of the visible viewport shows up in its clientHeight.
  // Reconcile whenever that can change; the padding is then derived from the
  // difference, never assumed. See setBottomPadding() / _viewportShrinkPx().
  _setupViewportShrinkListener() {
    const container = this.virtualList.container;
    const onViewportChange = () => this._reconcileBottomInset();
    if (typeof ResizeObserver === 'function') {
      this._viewportObserver = new ResizeObserver(onViewportChange);
      // Border-box, so our own paddingBottom writes (which shrink the content
      // box) don't re-enter this handler on every inset change.
      this._viewportObserver.observe(container, { box: 'border-box' });
    }
    window.addEventListener('resize', onViewportChange);
    if (window.visualViewport) {
      window.visualViewport.addEventListener('resize', onViewportChange);
    }
  }

  /* ---------- Document scroll lock ---------- */
  // #chat-container is the only scroller in this page. If the document itself
  // still scrolls — the browser revealing a focused caret or a dragged text
  // selection on an engine that ignores the CSS lock, or the embedder panning
  // its viewport — the whole page slides, and with it every `position: fixed`
  // layer, including the Flutter-glass overlay-blur strips Flutter mirrors into
  // the page. The strips then sit away from the Flutter chrome and trail it
  // through keyboard/drawer animations.
  //
  // The page is locked in CSS (html/body fixed, overflow hidden); this is the
  // belt to that suspenders. A document scroll is undone and the same movement
  // is handed to the container, so the caret/selection reveal still scrolls the
  // chat instead of the WebView.
  //
  // The second way the page slides is the visual viewport. A keyboard that
  // overlays the WebView instead of resizing it leaves the visual viewport
  // shorter than the layout viewport, and that difference — the keyboard's own
  // height — is room the browser may pan through to reveal the focused field.
  // It does so when the keyboard lands before Flutter's inset has lifted the
  // composer: the page goes up by the keyboard's height, then the inset lifts
  // the composer by the same amount again, and it ends at the top of the screen
  // over an empty page until the keyboard closes. No CSS takes that room away
  // and `window.scrollTo` does not reach the visual viewport, so the pan is
  // undone the way it was made: revealing a `position: fixed` box moves the
  // visual viewport only, and the root element is one that starts at its top.
  _setupDocumentScrollLock() {
    const vv = window.visualViewport;
    const unpanVisualViewport = () => {
      if (!vv) return;
      if (!(vv.offsetTop > 0.5) && !(vv.offsetLeft > 0.5)) return;
      try {
        document.documentElement.scrollIntoView({
          block: 'start', inline: 'start', behavior: 'instant',
        });
      } catch (_) {}
    };
    const pin = () => {
      unpanVisualViewport();
      const doc = document.scrollingElement;
      if (!doc) return;
      const top = doc.scrollTop;
      const left = doc.scrollLeft;
      if (top === 0 && left === 0) return;
      doc.scrollTop = 0;
      doc.scrollLeft = 0;
      const container = this.virtualList && this.virtualList.container;
      if (container && top) container.scrollTop += top;
    };
    window.addEventListener('scroll', pin, { passive: true });
    document.addEventListener('scroll', pin, { passive: true });
    // The events above miss a pan now and then: between the tap that focuses
    // the composer and the keyboard settling, the browser can pan in a frame
    // that fires no visual viewport scroll of its own (or fires it before the
    // offset reads back), and the composer is then lifted to the top of the
    // screen until the keyboard closes. So for a short while after a field
    // takes focus or the viewport resizes, the lock also checks every frame.
    // Outside that window it costs nothing.
    let watchUntil = 0;
    let watching = false;
    const watchFrame = () => {
      pin();
      if (performance.now() < watchUntil) {
        requestAnimationFrame(watchFrame);
      } else {
        watching = false;
      }
    };
    const watch = () => {
      watchUntil = performance.now() + 1500;
      if (watching) return;
      watching = true;
      requestAnimationFrame(watchFrame);
    };
    this._watchDocumentScrollLock = watch;
    document.addEventListener('focusin', watch, true);
    if (vv) {
      vv.addEventListener('scroll', pin, { passive: true });
      // The keyboard arriving is a resize; a pan made in the same step may not
      // announce itself with a scroll of its own.
      vv.addEventListener('resize', () => { pin(); watch(); }, { passive: true });
    }
  }

  // How many px of Flutter's bottom inset the WebView viewport already ate by
  // shrinking. 0 when the viewport stays full-screen and the keyboard simply
  // overlays it (then the whole inset must become real padding).
  _viewportShrinkPx() {
    const full = this._viewportFullH || 0;
    if (full <= 0) return 0;
    const shrink = full - this._visibleViewportH();
    // CSS px and Flutter logical px agree (initial-scale=1), but rounding on
    // either side can leave a pixel or two of slack — ignore that as noise so a
    // non-shrinking embedder never loses real padding to it.
    if (shrink < 8) return 0;
    return Math.min(shrink, this._bottomInsetPx);
  }

  // The height of the scrollport, in CSS px.
  //
  // Deliberately the container's own layout height and not the visual
  // viewport, even though an overlaying keyboard shrinks the latter and not
  // the former. What the padding above buys is SCROLL RANGE: room to push the
  // end of the list out from under the chrome. Only a scrollport that actually
  // got shorter needs less of it, and an overlaying keyboard does not shorten
  // this one — it covers it.
  //
  // Measuring the visual viewport here subtracted the keyboard's height from
  // the padding while the scroll range it was standing in for never appeared,
  // so the bottom of the list became unreachable: at maximum scroll the last
  // lines sat behind the keyboard with nothing left to scroll. Where the
  // embedder really does resize the WebView, the container's own height falls
  // with it and the shrink is still seen, which is the case this subtraction
  // exists for.
  _visibleViewportH() {
    return this.virtualList.container.clientHeight;
  }

  /* ---------- Interaction dispatch ---------- */
  _setupInteractionListener() {
    document.addEventListener('click', (e) => this._interaction.handleClick(e));

    document.addEventListener('selectionchange', () => this._selectionManager.handleSelectionChange());
    this._setupEditCaretKeeper();

    document.addEventListener('contextmenu', (e) => this._selectionManager.handleContextMenu(e));
  }

  // What the message menu's Copy puts on the clipboard: the stored text, the
  // same source the editor opens. `rawText` is the display form — macros
  // expanded and display regexes applied — and copying it handed over the
  // HTML a regex renders a tracker or a phone widget into instead of the
  // message. `sourceText` is only set when the two differ.
  _extractText(section) {
    return section.dataset.sourceText ?? section.dataset.rawText ?? '';
  }

  /* ---------- Loading screen ---------- */
  _hideLoadingScreen() {
    const loading = document.getElementById('loading-screen');
    if (loading) {
      loading.style.opacity = '0';
      setTimeout(() => loading.remove(), 200);
    }
  }

  _showLoadingScreen() {
    let loading = document.getElementById('loading-screen');
    if (!loading) {
      loading = document.createElement('div');
      loading.id = 'loading-screen';
      loading.appendChild(document.createElement('glaze-spinner'));
      document.body.insertBefore(loading, document.body.firstChild);
    }
    loading.style.opacity = '1';
    loading.style.display = 'flex';
  }

  /* ---------- Typing placeholder pinning ---------- */

  /* Lifts the placeholder out of the list and hands back its element, or null
   * when it is not the tail. The node survives detached, so putting it back
   * keeps whatever has already streamed into it. */
  _detachStreamingPlaceholder() {
    const items = this.virtualList.items;
    const last = items[items.length - 1];
    if (!last || last.id !== STREAMING_ID) return null;
    const el = last.el;
    this.virtualList.remove(STREAMING_ID);
    return el;
  }

  _reattachStreamingPlaceholder(el) {
    if (!el) return;
    this.virtualList.append(STREAMING_ID, el);
  }

  /* Retires the typing bubble for good, without an exit animation, so a
   * `setMessages` issued right after this call has nothing left to carry
   * across. Flutter makes the call when it opens a chat with no run in
   * flight: the page is a keep-alive singleton, so a run that ended while
   * the chat was closed left its bubble here with no falling edge to take it
   * away, and the carry below would read that leftover as proof a reply is
   * still on its way.
   *
   * Level-triggered on the page's own belief: `removeMessage` clears
   * `_placeholderActive` the moment Flutter stops believing in the bubble, so
   * a node still on screen under that flag is playing its exit animation and
   * is left alone to finish it. */
  retireTypingPlaceholder() {
    if (!this._placeholderActive && !this._parkedPlaceholder) return;
    this.flush();
    this._placeholderActive = false;
    this._parkedPlaceholder = null;
    this.virtualList.remove(STREAMING_ID);
    this._pruneOrphanSeparators();
    this._ensureHeaderReachable();
  }

  /* Runs [fn] with the placeholder lifted out, then puts it back at the tail.
   * Every batch append goes through here: `virtualList.append` lands after
   * whatever is currently last, so a persisted message arriving mid-generation
   * would otherwise render *below* the bubble that is still typing. */
  _keepingPlaceholderLast(fn) {
    const el = this._detachStreamingPlaceholder();
    try {
      fn();
    } finally {
      this._reattachStreamingPlaceholder(el);
    }
  }

  /* ---------- Display-only translation ---------- */
  _translationSection(id) {
    return this.virtualList.itemMap?.get(id)?.el
      || [...document.querySelectorAll('.message-section[data-message-id]')]
        .find(el => el.dataset.messageId === id)
      || null;
  }

  /* Shows the "translating" typing bubble on [id]. Refused (false) when the
   * message no longer shows [original] — a swipe or edit landed meanwhile. A
   * section that has not rendered yet is not a refusal: the entry is kept and
   * painted when the bubble appears (auto-translation of an arriving message
   * races the sync that appends it). */
  setTranslationPending(payloadJson) {
    const { id, original, label, deferred } = JSON.parse(payloadJson);
    const section = this._translationSection(id);
    if (section && section.dataset.rawText !== original && !deferred) return false;
    this._translations.set(id, { original, text: null, label: label || '' });
    if (section) this._fadeTranslation(section);
    return true;
  }

  setTranslation(payloadJson) {
    const { id, original, text, deferred } = JSON.parse(payloadJson);
    if (!text) {
      this.clearTranslation(id);
      return false;
    }
    const section = this._translationSection(id);
    if (section && section.dataset.rawText !== original) {
      if (deferred) {
        // The section has not caught up yet; keep the result so it paints once
        // it matches, instead of dropping a finished auto-translation.
        this._translations.set(id, { original, text, label: '' });
        return true;
      }
      this.clearTranslation(id);
      return false;
    }
    this._translations.set(id, { original, text, label: '' });
    if (section) this._fadeTranslation(section);
    return true;
  }

  clearTranslation(id) {
    const had = this._translations.delete(id);
    const section = this._translationSection(id);
    if (!section) return;
    if (had || section.classList.contains('translated')
        || section.classList.contains('translating')) {
      this._fadeTranslation(section);
    }
  }

  clearAllTranslations() {
    for (const id of [...this._translations.keys()]) this.clearTranslation(id);
  }

  /* Re-applies a translation after the section was rendered from its stored
   * text. Cheap no-op for the (usual) message that has none. */
  _reapplyTranslation(section) {
    const id = section?.dataset?.messageId;
    if (!id || !this._translations.has(id)) return;
    this._paintTranslation(section);
  }

  /* Paints whatever the map holds for the section: the translation, the
   * translating bubble, or — with no (or a stale) entry — the original. */
  _paintTranslation(section) {
    const id = section.dataset.messageId;
    let entry = this._translations.get(id);
    if (entry && entry.original !== section.dataset.rawText) {
      // Swiped, edited or regenerated under the translation.
      this._translations.delete(id);
      entry = null;
    }
    section.classList.toggle('translating', !!entry && entry.text == null);
    section.classList.toggle('translated', !!entry && entry.text != null);
    if (section.classList.contains('editing')) return;
    const isUser = section.classList.contains('user');
    const reasoning = section.dataset.reasoning || null;
    if (entry && entry.text == null) {
      this.renderer.updateMessageContent(section, '', reasoning, isUser, true, false);
      const typing = section.querySelector('.msg-body > .typing-container');
      if (typing) {
        typing.classList.add('translation-typing');
        const label = typing.querySelector('.typing-text');
        if (label) label.textContent = entry.label;
      }
      return;
    }
    this.renderer.updateMessageContent(
      section,
      entry ? entry.text : (section.dataset.rawText || ''),
      reasoning, isUser, false, false,
    );
  }

  /* Cross-fades the body into whatever _paintTranslation draws now. Re-entrant:
   * a second call mid-fade drops the pending swap, and the swap always paints
   * the latest state, so nothing is lost. */
  _fadeTranslation(section) {
    const body = section.querySelector('.msg-body');
    const animate = body && section.isConnected && !this.batterySaver
      && !window.matchMedia?.('(prefers-reduced-motion: reduce)').matches;
    if (!animate) {
      this._paintTranslation(section);
      return;
    }
    clearTimeout(body._translationFadeTimer);
    clearTimeout(body._translationFadeInTimer);
    body.classList.remove('translation-fade-in');
    body.classList.add('translation-fade-out');
    body._translationFadeTimer = setTimeout(() => {
      body._translationFadeTimer = null;
      this._paintTranslation(section);
      body.classList.remove('translation-fade-out');
      void body.offsetWidth;
      body.classList.add('translation-fade-in');
      body._translationFadeInTimer = setTimeout(() => {
        body.classList.remove('translation-fade-in');
      }, 240);
    }, TRANSLATION_FADE_OUT_MS);
  }

  /* ---------- Message list API ---------- */
  setMessages(messagesJson, preserveScroll = false) {
    this.flush();
    // A full re-render drops the placeholder while Flutter still believes it
    // is on screen — every following delta would then update a node that no
    // longer exists and the reply would stream into nothing. Carry it across.
    // `clearAll` runs as its own call right before this one on the re-render
    // path, so it parks the element here for us to pick up.
    const carriedPlaceholder =
      this._detachStreamingPlaceholder() || this._parkedPlaceholder || null;
    this._parkedPlaceholder = null;
    // Carrying one across says it is still live. Not carrying one says
    // nothing: the node may simply have been lost, which is the case the
    // re-create branch in _executeUpdateMessage exists for. Only removeMessage,
    // retireTypingPlaceholder and a chat-replacing clearAll retire the
    // placeholder — and the first inference only holds because Flutter retires
    // a leftover before the setMessages that reopens a chat, so what is
    // carried here is always a bubble some run is still streaming into.
    if (carriedPlaceholder) this._placeholderActive = true;
    this._suppressLoadMore = true;
    // When re-rendering in place (e.g. a preset switch changes display regexes),
    // remember the current reading position so the batch replace below doesn't
    // yank the chat back to the top/bottom.
    const anchor = preserveScroll ? this.virtualList.captureAnchor() : null;
    // A chat replaced outright (a session switch, a reopen) starts still: a
    // notch or a flick left over from the last one would pull the new chat
    // away from its jump to the bottom.
    if (!preserveScroll) this._scrollRelay.stop();
    this._panelHost?.closeAll();
    const container = document.getElementById('chat-container') || document.body;
    if (![...container.classList].some(c => c.startsWith('layout-'))) {
      container.classList.add('layout-default');
    }

    this.renderer.resetDateTracking();
    const messages = JSON.parse(messagesJson);

    const ids = [];
    const elements = [];
    for (const msg of messages) {
      const rendered = this.renderer.renderMessage(msg);
      for (const el of rendered) {
        this._reapplyTranslation(el);
        const id = el.dataset.messageId || `__date_${el.dataset.dateSeparator || Date.now()}`;
        ids.push(id);
        elements.push(el);
      }
    }

    this.virtualList.setMessagesBatch(ids, elements);
    this._reattachStreamingPlaceholder(carriedPlaceholder);
    if (anchor) this.virtualList.restoreAnchor(anchor);
    this._hideLoadingScreen();
    this._imgGenTimer.ensureRunning();
    setTimeout(() => { this._suppressLoadMore = false; }, 1000);
  }

  _renderAndAppend(msg) {
    const rendered = this.renderer.renderMessage(msg);
    for (const el of rendered) {
      this._reapplyTranslation(el);
      const id = el.dataset.messageId || `__date_${el.dataset.dateSeparator || Date.now()}`;
      this.virtualList.append(id, el);
    }
  }

  appendMessage(messageJson) {
    this.flush();
    const msg = JSON.parse(messageJson);
    // The placeholder is itself appended through here — pinning it behind
    // itself would evict and re-add the node for nothing.
    if (msg.id === STREAMING_ID) {
      this._placeholderActive = true;
      this._renderAndAppend(msg);
    } else {
      this._keepingPlaceholderLast(() => this._renderAndAppend(msg));
    }
    // No scroll of its own: `virtualList.append` already follows the end when
    // the reader is parked there (or when a send armed the pending follow), and
    // a second call here re-pinned the list a frame later — the extra step a
    // send showed.
    this._imgGenTimer.ensureRunning();
  }

  appendMessages(messagesJson) {
    this.flush();
    const messages = JSON.parse(messagesJson);
    this._keepingPlaceholderLast(() => {
      messages.forEach(msg => this._renderAndAppend(msg));
    });
    this._imgGenTimer.ensureRunning();
  }

  prependMessages(messagesJson) {
    this.flush();
    this._suppressLoadMore = true;
    const messages = JSON.parse(messagesJson);
    const container = this.virtualList.container;
    const topBefore = container.scrollTop;
    const scrollBefore = container.scrollHeight;
    for (let i = messages.length - 1; i >= 0; i--) {
      const msg = messages[i];
      const rendered = this.renderer.renderMessage(msg);
      for (let j = rendered.length - 1; j >= 0; j--) {
        const el = rendered[j];
        this._reapplyTranslation(el);
        const id = el.dataset.messageId || `__date_${el.dataset.dateSeparator || Date.now()}`;
        this.virtualList.prepend(id, el);
      }
    }
    const scrollAfter = container.scrollHeight;
    // Absolute, not `+=`: where the browser anchors natively (Chromium) the
    // layout the read above just forced has already moved `scrollTop` by the
    // growth, and adding it again threw the reader a whole page down — onto
    // messages they had already read. Where it does not (WebKit, or at the
    // very top, where Chromium never anchors) this is the whole correction.
    container.scrollTop = topBefore + (scrollAfter - scrollBefore);
    // The page went in above the reader as spacer only: `prepend` keeps the
    // window on the rows already on screen, and the observer will not grow it
    // until one of them changes visibility — with long replies, not before the
    // reader has scrolled into the spacer and seen an empty chat. Mount the
    // buffer above them now, while the reader's row is still in view, so their
    // real heights replace the estimates against that row instead of against a
    // position the blank-viewport recovery guessed from the estimates.
    this.virtualList.updateWindow();
    this._hideLoadingScreen();
    setTimeout(() => { this._suppressLoadMore = false; }, 500);
  }

  updateMessage(messageJson) {
    const msg = JSON.parse(messageJson);
    this._updateBatcher.enqueue(msg.id, () => this._executeUpdateMessage(msg));
  }

  // Moves the CONTEXT LIMIT rule to the oldest message the next prompt still
  // carries; '' retires it. `after` draws it under the message instead — the
  // prompt kept none of the chat. Patches only the two rows involved instead
  // of re-rendering the chat, and reaches them through `itemMap`, which retains
  // every row element — so the rule is right whether or not the boundary is
  // currently mounted. The renderer keeps the id as well, which is what makes a
  // later full re-render draw the rule again without another call from Flutter.
  setContextWindowStart(messageId, after = false) {
    const next = messageId || null;
    const nextAfter = !!(next && after);
    const previous = this.renderer.contextStartId || null;
    const previousAfter = !!this.renderer.contextStartAfter;
    this.renderer.setContextWindowStart(next, nextAfter);
    if (previous === next && previousAfter === nextAfter) return;
    if (previous) {
      const el = this.virtualList.itemMap?.get(previous)?.el;
      if (el) {
        el.querySelector(':scope > .context-limit-marker')?.remove();
        delete el.dataset.contextStart;
      }
    }
    if (next) {
      const el = this.virtualList.itemMap?.get(next)?.el;
      if (el && !el.querySelector(':scope > .context-limit-marker')) {
        el.dataset.contextStart = '1';
        const marker = this.renderer.createContextLimitMarker(nextAfter);
        if (nextAfter) el.appendChild(marker);
        else el.insertBefore(marker, el.firstChild);
      }
    }
  }

  // Patch only memory badges when the async memory providers settle. This
  // deliberately avoids rebuilding message bodies/panels and works for both
  // mounted and virtualized rows because itemMap retains every row element.
  patchMemoryStatuses(statusesJson) {
    const statuses = JSON.parse(statusesJson);
    for (const [id, status] of Object.entries(statuses)) {
      const item = this.virtualList.itemMap?.get(id);
      const section = item?.el;
      if (!section) continue;
      const current = section.querySelector('.msg-memory-badge')?.textContent;
      // REBUILD/STALE come from message-local coverage and outrank book state.
      if (current === 'REBUILD' || current === 'STALE') continue;
      this.renderer.updateMessageMeta(section, { id, memoryStatus: status });
    }
  }

  _executeUpdateMessage(msg) {
    // A row scrolled out of the virtual window is detached from the document
    // but kept in `itemMap`; patch that element too, or the change (a hide, an
    // edit) is lost and the row comes back stale when it scrolls into view.
    const section = document.querySelector(`[data-message-id="${msg.id}"]`)
      || this.virtualList?.itemMap?.get(msg.id)?.el
      || null;
    if (!section) {
      // Last line of defence for the virtual placeholder: while Flutter still
      // believes one is on screen, a node the list lost has to be re-created
      // or the reply streams into nothing. Once the placeholder has been taken
      // away — or a full re-render landed without it — a late delta must not
      // bring it back: that is the finished reply, shown a second time under
      // itself, and it outlives the run that produced it.
      if (msg.id === STREAMING_ID && this._placeholderActive) {
        this._renderAndAppend(msg);
      }
      return;
    }

    const animate = !!msg.swipeDirection;
    if (msg.swipeDirection) section.dataset.swipeDirection = msg.swipeDirection;

    if (msg.reasoning) section.dataset.reasoning = msg.reasoning;
    else if (msg.reasoning === null || msg.reasoning === '') delete section.dataset.reasoning;

    if (msg.text != null) section.dataset.rawText = msg.text;

    // Kept in step with rawText: an update that carries text but no sourceText
    // means the stored text and the rendered one are identical again, so a
    // stale source from an earlier update must not survive into the editor.
    if (msg.sourceText != null) section.dataset.sourceText = msg.sourceText;
    else if (msg.text != null) delete section.dataset.sourceText;

    if (msg.isError !== undefined) section.classList.toggle('error', !!msg.isError);

    // A background update (memory badge, LEDGER clock, gen-time) can land while
    // the section is open for editing. `updateMessageContent` clears `.msg-body`
    // and rebuilds it, which would destroy the `.edit-textarea` the user is
    // typing into — leaving the section classed `editing` with no editor and
    // the Dart side still believing an edit is active. Keep the textarea: the
    // datasets above are what `stopEdit` re-renders from, so the saved text
    // still reaches the bubble when the edit ends.
    if (!section.classList.contains('editing')) {
      const isUser = section.classList.contains('user');
      this.renderer.updateMessageContent(
        section,
        msg.text != null ? msg.text : (section.dataset.rawText || ''),
        msg.reasoning ?? null,
        isUser,
        !!msg.isTyping,
        animate,
      );
      if (!msg.isTyping) this._reapplyTranslation(section);
    }
    this._imgGenTimer.ensureRunning();

    if (msg.isHidden !== undefined) {
      section.classList.toggle('msg-hidden', !!msg.isHidden);
    }

    if (msg.imageHidden !== undefined) {
      this.renderer.updateImageAttachmentHidden(section, !!msg.imageHidden);
    }

    if (msg.swipeIndex !== undefined) section.dataset.swipeId = String(msg.swipeIndex);
    if (msg.swipeTotal !== undefined) section.dataset.swipeTotal = String(msg.swipeTotal);
    if (msg.agentSwipeIndex !== undefined) section.dataset.agentSwipeId = String(msg.agentSwipeIndex);
    if (msg.agentSwipeTotal !== undefined) section.dataset.agentSwipeTotal = String(msg.agentSwipeTotal);
    if (msg.greetingTotal !== undefined) section.dataset.greetingTotal = String(msg.greetingTotal);
    if (msg.greetingIndex !== undefined) section.dataset.greetingId = String(msg.greetingIndex);

    // Restore data-is-last on char sections after generation ends.
    // setLastMessage(null) clears this flag at generation start; without
    // re-applying it here, the swipe gesture handler sees isLast=false and
    // blocks the left-swipe-to-regenerate gesture on subsequent swipes.
    if (msg.isLast !== undefined && !section.classList.contains('user')) {
      if (msg.isLast) section.dataset.isLast = 'true';
      else delete section.dataset.isLast;
    }

    this._syncMessageControls(section, msg);

    this.renderer.updateMessageMeta(section, msg);

    // Follow the bottom while a message streams in — ported from Vue
    // ChatView.smartScroll() invoked on every generation chunk. Gated on the
    // typing flag (the streamed message) and suppressed during search so the
    // active match stays in view. The pin gate inside smartScroll keeps it from
    // yanking a user who scrolled up.
    if (msg.isTyping && !(this.renderer && this.renderer.searchQuery)) {
      this.virtualList.smartScroll();
      if (this.disableStreamAutoScroll) this._emitScrollToBottomVisibility?.();
    }
  }

  flush() { this._updateBatcher.flush(); }

  _syncMessageControls(section, msg) {
    const center = section.querySelector('.msg-center-controls');
    if (!center) return;

    const isChar = section.classList.contains('char');
    const isEditing = section.classList.contains('editing');
    const isLast = section.dataset.isLast === 'true';
    const isError = msg.isError !== undefined ? !!msg.isError : section.classList.contains('error');
    const isGenerating = msg.isGenerating !== undefined ? !!msg.isGenerating : !!this.isGenerating;
    const swipeIndex = msg.swipeIndex !== undefined ? msg.swipeIndex : parseInt(section.dataset.swipeId || '0', 10);
    const swipeTotal = msg.swipeTotal !== undefined ? msg.swipeTotal : parseInt(section.dataset.swipeTotal || '0', 10);
    const agentSwipeIndex = msg.agentSwipeIndex !== undefined ? msg.agentSwipeIndex : parseInt(section.dataset.agentSwipeId || '0', 10);
    const agentSwipeTotal = msg.agentSwipeTotal !== undefined ? msg.agentSwipeTotal : parseInt(section.dataset.agentSwipeTotal || '0', 10);
    const agentSwipeFinalCount = msg.agentSwipeFinalCount !== undefined ? msg.agentSwipeFinalCount : 0;
    const greetingIndex = msg.greetingIndex !== undefined ? msg.greetingIndex : parseInt(section.dataset.greetingId || '0', 10);
    const greetingTotal = msg.greetingTotal !== undefined ? msg.greetingTotal : parseInt(section.dataset.greetingTotal || '0', 10);
    const messageIndex = parseInt(section.dataset.messageIndex || '-1', 10);
    const hasSwipes = isChar && swipeTotal > 1;
    const hasAgentSwipes = isChar && agentSwipeFinalCount > 1;
    const hasGreetings = isChar && messageIndex === 0 && greetingTotal > 1;
    const showRegen = ((!isChar && isLast) || isError) && !isGenerating && !isEditing;

    // Built off-DOM and then reconciled, so taps on the arrows survive an
    // update landing mid-press (see _reconcileControls).
    const fresh = document.createElement('div');

    if (hasSwipes) {
      fresh.appendChild(this.renderer._createSwitcher(section.dataset.messageId, swipeIndex || 0, swipeTotal, 'swipe'));
    } else if (hasGreetings) {
      fresh.appendChild(this.renderer._createSwitcher(section.dataset.messageId, greetingIndex || 0, greetingTotal, 'greeting'));
    }

    // Nested swipes: blue sub-swipe switcher.
    if (hasAgentSwipes) {
      fresh.appendChild(this.renderer._createSwitcher(section.dataset.messageId, agentSwipeIndex || 0, agentSwipeTotal, 'agent-swipe'));
    }

    if (isChar && isLast && !isGenerating && !isEditing && agentSwipeTotal >= 1) {
      const rerun = document.createElement('div');
      rerun.className = 'msg-rerun-cleaner tavo-action-bar-button';
      rerun.dataset.action = 'rerun-cleaner';
      rerun.dataset.messageId = section.dataset.messageId;
      rerun.title = 'Re-run cleaner';
      rerun.innerHTML = ICON.rerunCleaner;
      fresh.appendChild(rerun);
    }

    if (isChar && isLast && !isGenerating && !isEditing) {
      const guided = document.createElement('div');
      guided.className = 'msg-guided-swipe-btn tavo-action-bar-button';
      guided.dataset.action = 'toggle-guided';
      guided.dataset.messageId = section.dataset.messageId;
      guided.title = 'Guided swipe';
      guided.innerHTML = ICON.guided;
      fresh.appendChild(guided);
    }

    if (showRegen) {
      const regen = document.createElement('div');
      regen.className = 'msg-regenerate tavo-action-bar-button';
      if (hasSwipes || hasGreetings || hasAgentSwipes) regen.classList.add('icon-only');
      regen.dataset.action = 'regenerate';
      regen.dataset.messageId = section.dataset.messageId;
      regen.dataset.mode = 'magic';
      regen.title = 'Regenerate';
      regen.innerHTML = ICON.regen;
      if (!hasSwipes && !hasGreetings && !hasAgentSwipes) {
        const span = document.createElement('span');
        span.textContent = 'Regenerate';
        regen.appendChild(span);
      }
      fresh.appendChild(regen);
    }

    this._reconcileControls(center, fresh);
  }

  /* Puts the freshly built footer controls into `center`. When the set of
   * controls is the same as what is on screen — the common case while the
   * reader flips through variations — only the counters are rewritten and the
   * existing buttons stay. Replacing them on every update meant a tap that was
   * pressed on one arrow and released on its replacement never became a click,
   * so quick taps on the switcher were silently dropped. */
  _reconcileControls(center, fresh) {
    const signature = (el) => [...el.children].map((child) =>
      `${child.className}|${child.dataset.kind || ''}|${child.dataset.action || ''}|${child.childElementCount}`
    ).join(';');
    if (signature(center) !== signature(fresh)) {
      center.replaceChildren(...fresh.children);
      return;
    }
    const nextCounts = fresh.querySelectorAll('.msg-switcher-count');
    center.querySelectorAll('.msg-switcher-count').forEach((count, i) => {
      const text = nextCounts[i]?.textContent ?? '';
      if (count.textContent !== text) count.textContent = text;
    });
  }

  setLastMessage(newLastId) {
    // Clear previous last — char or user
    const prevLast = document.querySelector('.message-section[data-is-last="true"]');
    if (prevLast) {
      delete prevLast.dataset.isLast;
      refreshMessageLayout(prevLast, { isLast: false });
      const center = prevLast.querySelector('.msg-center-controls');
      if (center) {
        center.querySelector('.msg-regenerate')?.remove();
        center.querySelector('.msg-guided-swipe-btn')?.remove();
      }
    }
    if (!newLastId) return;
    const newLast = document.querySelector(`[data-message-id="${newLastId}"]`);
    if (!newLast) return;
    newLast.dataset.isLast = 'true';
    refreshMessageLayout(newLast, { isLast: true });

    // For user messages: inject regen button directly into DOM
    if (newLast.classList.contains('user')) {
      let center = newLast.querySelector('.msg-center-controls');
      if (!center) {
        center = document.createElement('div');
        center.className = 'msg-center-controls';
        const footer = newLast.querySelector('.msg-footer');
        if (footer) footer.appendChild(center);
      }
      if (!center.querySelector('.msg-regenerate')) {
        const regen = document.createElement('div');
        regen.className = 'msg-regenerate';
        regen.dataset.action = 'regenerate';
        regen.dataset.messageId = newLastId;
        regen.dataset.mode = 'magic';
        regen.innerHTML = (typeof ICON !== 'undefined' && ICON.regen) ? ICON.regen : '<svg viewBox="0 0 24 24"><path d="M17.65 6.35C16.2 4.9 14.21 4 12 4c-4.42 0-7.99 3.58-7.99 8s3.57 8 7.99 8c3.73 0 6.84-2.55 7.73-6h-2.08c-.82 2.33-3.04 4-5.65 4-3.31 0-6-2.69-6-6s2.69-6 6-6c1.66 0 3.14.69 4.22 1.78L13 11h7V4l-2.35 2.35z"/></svg>';
        const span = document.createElement('span');
        span.textContent = 'Regenerate';
        regen.appendChild(span);
        center.appendChild(regen);
      }
    }
    // For char messages: renderer rebuilds controls on next render; flag is enough.
  }

  removeMessage(messageId) {
    this.flush();
    // The node lingers for its exit animation, but Flutter has stopped
    // believing in it right here — anything that arrives for it from now on is
    // a leftover of the run that just ended.
    if (messageId === STREAMING_ID) this._placeholderActive = false;
    if (this._panelHost) {
      for (const [panelId, panel] of [...this._panelHost._panels.entries()]) {
        if (panel.messageId === messageId) this._panelHost.close(panelId);
      }
    }
    const el = document.querySelector(`[data-message-id="${messageId}"]`);
    if (el && this.renderer) {
      this.renderer.animateRemoveSection(el, () => {
        // The exit animation runs for ~340ms and the id can be re-registered
        // in the meantime — the streaming placeholder reuses one constant id,
        // and `append` already evicted the node we animated out. Dropping the
        // id here regardless would delete the *new* bubble.
        const item = this.virtualList.itemMap?.get(messageId);
        if (!item || item.el === el) {
          this.virtualList.remove(messageId);
        }
        this._pruneOrphanSeparators();
        // The list just got shorter; a hidden header may have lost the scroll
        // range that lets the user bring it back. This lands ~340ms after the
        // exit animation started, which is why setGenerating()'s own check
        // (the placeholder is still on screen there) is not enough.
        this._ensureHeaderReachable();
      });
    } else {
      this.virtualList.remove(messageId);
      this._pruneOrphanSeparators();
      this._ensureHeaderReachable();
    }
  }

  // Drop separators that no longer head any message. Deleting the last
  // message under a date separator (or trimming the tail on a branch/edit)
  // otherwise leaves the separator hanging until a full chat reload. A date
  // separator is orphaned when no real message follows it before the next
  // separator or the end of the list; the origin marker (`__date_origin`)
  // stays as long as any real message remains.
  _pruneOrphanSeparators() {
    if (!this.virtualList || !this.virtualList.items) return;
    const items = this.virtualList.items;
    const isSep = (id) => typeof id === 'string' && id.startsWith('__date_');
    let realCount = 0;
    for (const it of items) if (!isSep(it.id)) realCount++;
    const orphanIds = [];
    for (let i = 0; i < items.length; i++) {
      const id = items[i].id;
      if (!isSep(id)) continue;
      if (id === '__date_origin') {
        if (realCount === 0) orphanIds.push(id);
        continue;
      }
      let hasMsg = false;
      for (let j = i + 1; j < items.length; j++) {
        if (isSep(items[j].id)) break;
        hasMsg = true;
        break;
      }
      if (!hasMsg) orphanIds.push(id);
    }
    for (const id of orphanIds) this.virtualList.remove(id);
  }

  /* [keepPlaceholder] is false when the chat itself is being replaced. The
   * typing bubble belongs to the chat being left: carrying it into the next
   * one shows a reply on its way in a session where nothing is running, and it
   * then rides along on every following re-render. */
  clearAll(keepPlaceholder = true) {
    this.flush();
    this._showLoadingScreen();
    this._panelHost?.closeAll();
    // Park the placeholder rather than dropping it: every clearAll on the
    // message-sync path is immediately followed by setMessages, which puts it
    // back at the tail. Without this the reply streams into a removed node.
    const parked = this._detachStreamingPlaceholder();
    this._parkedPlaceholder = keepPlaceholder ? parked : null;
    if (!keepPlaceholder) this._placeholderActive = false;
    // Another chat: its translations went with it.
    if (!keepPlaceholder) this._translations.clear();
    this.virtualList.clear();
  }

  scrollToBottom(behavior = 'auto') {
    const settled = this.virtualList.scrollToBottom(behavior);
    requestAnimationFrame(() => {
      this._sendToFlutter('onScrollToBottomVisibility', [false]);
    });
    return settled;
  }

  // Jump back to the first message. The button's latch is cleared before the
  // jump so the (programmatic) scroll does not re-arm it; the header tracker
  // re-shows a hidden header on the upward move the jump produces.
  scrollToTop() {
    this._scrolledUpFromTop = false;
    this._emitScrollToTopVisibility(false);
    this.virtualList.scrollToTop();
  }

  // Arm a one-shot "stick to bottom on the next append" so that sending a
  // message scrolls the view down even when the user had scrolled up (the
  // append handler otherwise only follows the bottom when already near it).
  requestScrollToBottomOnAppend() {
    this.virtualList.pendingScrollToBottom();
  }
  scrollToMessage(messageId, highlight = false) { this.virtualList.scrollToMessage(messageId, highlight); }

  setSearch(query, activeIndex, scroll = true) { this.renderer.setSearch(query, activeIndex, scroll); }

  setChatFont(fontFamily, fontDataUrl, fontSize, letterSpacing) {
    setChatFont(fontFamily, fontDataUrl, fontSize, letterSpacing);
  }

  /* A theme's own layout: its message template and its stylesheet for the
   * page (renderer/theme_layout.js). Every section is laid out again in place,
   * the ones the list has not mounted included. Returns the template's
   * problems, for Flutter to log. */
  setThemeLayout(layoutJson) {
    let layout = null;
    try { layout = layoutJson ? JSON.parse(layoutJson) : null; } catch (_) { layout = null; }
    const sections = this.virtualList
      ? this.virtualList.items.map((it) => it.el)
      : Array.from(document.querySelectorAll('.message-section'));
    const anchor = this.virtualList ? this.virtualList.captureAnchor() : null;
    const errors = setMessageLayout(layout, sections);
    if (anchor) this.virtualList.restoreAnchor(anchor);
    return errors;
  }

  _normalizeLayout(layout) { return normalizeLayout(layout); }

  applyTheme(themeJson) {
    applyThemeVars(JSON.parse(themeJson));
  }

  // [px] is the bottom inset Flutter measured from the bottom edge of the
  // full-size WebView box: input bar + keyboard/drawer + leftover safe area.
  // [viewportHeight] is that box's height (Flutter logical px), which lets the
  // page tell how much of the inset its own viewport already absorbed — see
  // _setupViewportShrinkListener. Pass 0/undefined and the whole inset becomes
  // padding, i.e. the behaviour of the single-argument version.
  //
  // The keyboard moves the content by exactly [px]'s delta either way; only how
  // much of it has to be *padding* differs, so the scroll compensation below is
  // driven by the inset and stays independent of the split.
  //
  // [nonScrollingInset] is the part of [px] whose changes leave the reading
  // position alone: the composer's height when the reader turned off following
  // it as it grows, otherwise 0. A push in which only that part moved (a long
  // message wrapping onto another line) re-pads the list without scrolling it;
  // the keyboard and drawer keep the usual follow.
  setBottomPadding(px, viewportHeight, nonScrollingInset) {
    const next = Number(px) || 0;
    const insetDiff = next - this._bottomInsetPx;
    this._bottomInsetPx = next;
    if (viewportHeight != null) this._viewportFullH = Number(viewportHeight) || 0;
    const hold = Number(nonScrollingInset) || 0;
    const holdDiff = hold - this._nonScrollingInsetPx;
    this._nonScrollingInsetPx = hold;
    // Only a push the held part fully accounts for skips the follow. One that
    // also carries a keyboard move — or a settings toggle, where the held part
    // jumps while the inset stays put — takes the ordinary path.
    if (
      this._bottomInsetApplied &&
      Math.abs(insetDiff) >= 0.1 &&
      Math.abs(insetDiff - holdDiff) < 0.1
    ) {
      this._repadWithoutScroll();
      return;
    }
    // A moving inset is the keyboard (or drawer) on its way: the one window in
    // which the browser pans the page, even when the keyboard overlays the
    // WebView and the visual viewport never reports a resize.
    if (Math.abs(insetDiff) >= 0.1 && this._watchDocumentScrollLock) {
      this._watchDocumentScrollLock();
    }
    this._reconcileBottomInset(insetDiff);
  }

  // Applies `inset - viewport shrink` as the container's real padding and keeps
  // the reading position anchored.
  //
  // [insetDiff] is how much Flutter's inset just moved (0 when a viewport resize
  // triggered this instead). Only the inset drives the scroll: a pure shrink
  // needs no scroll adjustment, because dropping the same number of px from the
  // padding leaves scrollHeight - clientHeight — and therefore the offset that
  // parks the newest message on the input bar — exactly where it was.
  _reconcileBottomInset(insetDiff = 0) {
    const container = document.getElementById('chat-container') || document.body;
    const target = this._targetBottomPadding();
    const prevPadding = parseFloat(container.style.paddingBottom) || 0;
    const paddingChanged = Math.abs(target - prevPadding) >= 0.1;
    if (!paddingChanged && Math.abs(insetDiff) < 0.1) return;

    // The browser is already scrolling to reveal the inline caret. Running
    // the composer-follow animation at the same time fights that scroll.
    if (this._bottomInsetApplied && document.activeElement?.classList.contains('edit-textarea')) {
      if (this._repinAnimating) {
        cancelAnimationFrame(this._repinRaf);
        this._repinAnimating = false;
        this._finishRepin(container);
      }
      this._repadWithoutScroll();
      return;
    }

    // Ported from Vue ChatView.updateContentPadding(). We shift scrollTop by the
    // inset delta so the content the user is reading stays anchored to the
    // rising/falling input bar when the keyboard / magic drawer / input height
    // changes — and so more-recent messages slide up into view above the
    // keyboard. This must happen whether or not the chat is parked at the
    // bottom; the at-bottom branch is just the numerically-clean equivalent of
    // `+= insetDiff` that avoids float drift at the very end of the list.
    //
    // The tracked flag wins over the live metric because the live one is
    // unreliable here: mid-glide offsets and a viewport that just shrank both
    // read as "scrolled away" while the user is in fact parked at the newest
    // message. The live metric is still consulted so a list that grew without
    // emitting a scroll event (streamed append) keeps following.
    const liveDistance =
      container.scrollHeight - container.scrollTop - container.clientHeight;
    const wasAtBottom = this._atBottom || liveDistance < 5;

    // Lock the virtual-scroll window logic while we programmatically re-pin so
    // the inset-follow does not fight onContainerScroll / the pin tracker. The
    // matching unlock is owned by _finishRepin — a fixed timeout here would
    // release it mid-glide.
    const vl = this.virtualList;
    if (vl) vl.isProgrammaticScrolling = true;
    clearTimeout(this._bottomPadUnlockTimer);

    // Content height is padding-independent, so it survives the padding moves
    // below and can be measured once, here.
    const contentHeight = container.scrollHeight - prevPadding;
    const targetScrollTop = wasAtBottom
      ? this._restingScrollTop(container, contentHeight)
      : container.scrollTop + insetDiff;

    // The first application (chat just opened) must land instantly — gliding
    // there would show the list visibly sliding into place on open.
    if (!this._bottomInsetApplied) {
      this._bottomInsetApplied = true;
      cancelAnimationFrame(this._repinRaf);
      this._repinAnimating = false;
      this._applyBottomPadding(container, target);
      container.scrollTop = targetScrollTop;
      this._finishRepin(container);
      return;
    }

    // Grow the padding now; defer any reduction (see _scheduleShrink). Growing
    // early is always free — a longer scroll range can never clamp.
    //
    // The padding is applied in ONE step either way, never tweened: it relayouts
    // the whole message list, so animating it would relayout every frame — the
    // jank the Flutter side already avoids by pushing only end values. The
    // visible smoothness comes from gliding scrollTop, a compositor scroll, and
    // the padding it reveals sits under the keyboard / input bar where it cannot
    // be seen mid-transition.
    if (target > prevPadding) {
      this._applyBottomPadding(container, target);
    } else if (paddingChanged) {
      this._scheduleShrink(container);
    }

    this._glideScrollTo(container, targetScrollTop);
  }

  // Applies the target padding and leaves scrollTop where it is: the list stays
  // put while the composer grows over it. A reduction under a list parked at the
  // bottom still lets the engine clamp scrollTop, which is the list following a
  // composer that shrank back — nothing is left to reveal below it.
  _repadWithoutScroll() {
    const container = document.getElementById('chat-container') || document.body;
    const target = this._targetBottomPadding();
    const prevPadding = parseFloat(container.style.paddingBottom) || 0;
    if (Math.abs(target - prevPadding) < 0.1) return;
    // Mid-glide a reduction could clamp the glide's own target; let it wait
    // for the transition to settle like any other reduction.
    if (target < prevPadding && this._repinAnimating) {
      this._scheduleShrink(container);
      return;
    }
    this._applyBottomPadding(container, target);
    // No scroll event fires when only the padding moves, so refresh the
    // parked-at-bottom flag and the scroll-down button here.
    this._emitScrollToBottomVisibility?.();
  }

  // A padding REDUCTION waits until both sides of the transition have stopped
  // moving. Shortening the scroll range under a list parked at the bottom makes
  // the engine clamp scrollTop *itself*, instantly — the un-animatable jump the
  // glide exists to avoid — and mid-transition the two sides disagree about how
  // much padding is right: Flutter predicts the end inset the moment the
  // keyboard starts falling, while the viewport is still shrunk. Applying the
  // reduction from that inconsistent pair left no slack for the viewport growing
  // back, which is what made closing the keyboard at the end of a chat jump.
  //
  // Once everything is settled the reduction is clamp-free by construction: at
  // the resting offset the shortened range ends exactly where the list already
  // is (see _restingScrollTop).
  _scheduleShrink(container) {
    clearTimeout(this._paddingShrinkTimer);
    this._paddingShrinkTimer = setTimeout(() => {
      // Still gliding — the transition has not settled, try again after it.
      if (this._repinAnimating) {
        this._scheduleShrink(container);
        return;
      }
      const target = this._targetBottomPadding();
      const applied = parseFloat(container.style.paddingBottom) || 0;
      if (target >= applied - 0.1) return;
      this._applyBottomPadding(container, target);
    }, 260);
  }

  // Padding = the part of Flutter's inset the WebView viewport did not already
  // absorb by shrinking. See _setupViewportShrinkListener.
  _targetBottomPadding() {
    return Math.max(0, this._bottomInsetPx - this._viewportShrinkPx());
  }

  /* Writes the bottom inset as BOTH kinds of padding.
   *
   * `padding-bottom` reserves the space at the end of the list, which is what
   * keeps the newest message off the input bar. It does nothing for anything
   * reached mid-list, though, and the browser's own "scroll this into view" is
   * the main such caller: the chat WebView is full-screen and never resizes
   * when the keyboard opens (the scaffold runs with
   * `resizeToAvoidBottomInset: false`), so as far as the page is concerned the
   * scrollport runs to the bottom of the screen and a caret sitting behind the
   * input bar is perfectly visible — the browser leaves it there. That is what
   * put the caret of an edited message under the composer: the reveal had
   * nothing to reveal.
   *
   * `scroll-padding-bottom` is the property for exactly this — the part of the
   * scrollport something else is covering — and the browser's caret reveal
   * honours it. The extra gutter keeps the caret off the chrome's edge instead
   * of flush against it. */
  _applyBottomPadding(container, target) {
    container.style.paddingBottom = target + 'px';
    container.style.scrollPaddingBottom = target + CARET_REVEAL_GUTTER_PX + 'px';
  }

  /* While the soft keyboard is up, the caret of an edited message is kept in
   * the part of the chat the header, the composer and the keyboard leave
   * visible, by scrolling the chat after every caret move. The textarea itself
   * keeps the full height of its message.
   *
   * Left alone, a caret moved line by line (keyboard arrows, the space-bar
   * swipe, a dragged handle) could walk down past the composer and behind the
   * keyboard. Android answered every caret move there by panning the whole
   * window up to reveal it and dropping it back: the screen jumped with each
   * move. Revealed after each move, the caret never gets further than one
   * line past the visible part, which is still above the keyboard: the
   * composer sits between the two. */
  setEditKeyboardVisible(visible) {
    this._editKeyboardVisible = visible;
  }

  _setupEditCaretKeeper() {
    let scheduled = false;
    let last = null;
    document.addEventListener('selectionchange', () => {
      if (!this._editKeyboardVisible || scheduled) return;
      const textarea = document.activeElement;
      if (!textarea?.classList.contains('edit-textarea')) return;
      scheduled = true;
      requestAnimationFrame(() => {
        scheduled = false;
        const now = { textarea, start: textarea.selectionStart, end: textarea.selectionEnd };
        const offset = this._movedEditOffset(last?.textarea === textarea ? last : null, now);
        last = now;
        if (offset != null) this._keepEditCaretVisible(offset);
      });
    });
  }

  /* The text offset to keep in view after the selection went from [before]
   * to [now]: the caret, or the edge of a selection the user is dragging.
   * Following the far edge instead (the end, while the start handle is
   * dragged up) scrolled the text out from under the finger, and the
   * selection ran away with it. A selection whose both edges changed at once
   * was just made where the user touched (a long press): nothing to chase. */
  _movedEditOffset(before, now) {
    if (now.start == null || now.end == null) return null;
    if (now.start === now.end) return now.end;
    if (!before) return null;
    const startMoved = now.start !== before.start;
    const endMoved = now.end !== before.end;
    if (startMoved && !endMoved) return now.start;
    if (endMoved && !startMoved) return now.end;
    return null;
  }

  _keepEditCaretVisible(offset) {
    if (!this._editKeyboardVisible) return;
    const textarea = document.activeElement;
    if (!textarea?.classList.contains('edit-textarea')) return;
    const caret = textareaCaretRect(textarea, offset);
    if (!caret) return;
    const container = this.virtualList.container;
    const box = container.getBoundingClientRect();
    const top = box.top + (parseFloat(container.style.scrollPaddingTop) || 0);
    const bottom = box.top + container.clientHeight
      - (parseFloat(container.style.scrollPaddingBottom) || 0);
    if (bottom - top < caret.bottom - caret.top) return;
    let delta = 0;
    if (caret.bottom > bottom) delta = caret.bottom - bottom;
    else if (caret.top < top) delta = caret.top - top;
    if (Math.abs(delta) >= 1) container.scrollTop += delta;
  }

  // The offset that parks the newest message on the input bar, once everything
  // has settled. Derived from the FULL box height instead of the live viewport
  // on purpose: at rest the padding is `inset - shrink` and the viewport is
  // `full - shrink`, so the shrink cancels out and the resting offset is just
  //     contentHeight + inset - full
  // — the same number whether the keyboard has already resized the viewport,
  // hasn't yet, or never will. That is what lets the glide aim at the final
  // position from the first frame of a transition instead of chasing a target
  // that moves again when the resize lands.
  _restingScrollTop(container, contentHeight) {
    const full = this._viewportFullH || 0;
    // No box height yet — fall back to whatever the current layout reports.
    if (full <= 0) return container.scrollHeight - container.clientHeight;
    return Math.max(0, contentHeight + this._bottomInsetPx - full);
  }

  // Eases scrollTop to [target] over one keyboard beat instead of snapping it,
  // so the list travels with the rising input bar rather than teleporting when
  // Flutter pushes the settled inset. Retargetable: a call mid-flight re-aims
  // from the current offset, so the keyboard's rise and its settle correction
  // read as one continuous follow instead of a staircase of jumps.
  _glideScrollTo(container, target) {
    cancelAnimationFrame(this._repinRaf);
    const start = container.scrollTop;
    const delta = target - start;
    if (Math.abs(delta) < 1) {
      container.scrollTop = target;
      this._repinAnimating = false;
      this._finishRepin(container);
      return;
    }

    // Matches the Flutter input bar's easeOutCubic beat so the chat and the
    // input pill travel together.
    const duration = 240;
    const t0 = performance.now();
    this._repinAnimating = true;
    const step = (now) => {
      const p = Math.min(1, (now - t0) / duration);
      container.scrollTop = start + delta * (1 - Math.pow(1 - p, 3));
      if (p < 1) {
        this._repinRaf = requestAnimationFrame(step);
        return;
      }
      this._repinAnimating = false;
      this._finishRepin(container);
    };
    this._repinRaf = requestAnimationFrame(step);
  }

  _finishRepin(container) {
    // The list has landed; let any held-back reduction settle behind it.
    const target = this._targetBottomPadding();
    const applied = parseFloat(container.style.paddingBottom) || 0;
    if (target > applied) {
      this._applyBottomPadding(container, target);
    } else if (target < applied - 0.1) {
      this._scheduleShrink(container);
    }

    const vl = this.virtualList;
    clearTimeout(this._bottomPadUnlockTimer);
    this._bottomPadUnlockTimer = setTimeout(() => {
      if (vl) vl.isProgrammaticScrolling = false;
    }, 60);
    requestAnimationFrame(() => {
      const distanceFromBottom =
        container.scrollHeight - container.scrollTop - container.clientHeight;
      this._sendToFlutter('onScrollToBottomVisibility', [distanceFromBottom > 100]);
    });
  }

  setTopPadding(px) {
    const container = document.getElementById('chat-container') || document.body;
    container.style.paddingTop = px + 'px';
    // The floating header covers the same number of pixels at the top, and a
    // reveal that parks its target under it is just as invisible — see
    // _applyBottomPadding.
    container.style.scrollPaddingTop = px + CARET_REVEAL_GUTTER_PX + 'px';
  }

  /* ---------- Overlay blur regions (Flutter glass over the WebView) ----------
   * Flutter's BackdropFilter cannot sample the platform view, so the header /
   * input-bar glass widgets can't blur the messages scrolling under them.
   * Flutter mirrors their rects here; each region becomes a fixed
   * backdrop-filter strip that blurs the page content (the messages) while the
   * global background stays on the Flutter side (the page is transparent, so
   * there is nothing else to blur). No tint/noise — those stay in Flutter. */
  setOverlayBlurRegions(regions) {
    let parsed;
    try {
      parsed = typeof regions === 'string' ? JSON.parse(regions) : regions;
    } catch (_) {
      parsed = [];
    }
    this._overlayBlurRegions = Array.isArray(parsed) ? parsed : [];
    this._renderOverlayBlurRegions();
  }

  _renderOverlayBlurRegions() {
    const regions = this.batterySaver ? [] : (this._overlayBlurRegions || []);
    let layer = document.getElementById('overlay-blur-layer');
    if (regions.length === 0) {
      if (layer) layer.remove();
      return;
    }
    if (!layer) {
      layer = document.createElement('div');
      layer.id = 'overlay-blur-layer';
      document.body.appendChild(layer);
    }
    const seen = new Set();
    for (const r of regions) {
      if (!r || r.id == null) continue;
      const id = String(r.id);
      seen.add(id);
      let el = layer.querySelector(`[data-region-id="${CSS.escape(id)}"]`);
      if (!el) {
        el = document.createElement('div');
        el.className = 'overlay-blur-region';
        el.dataset.regionId = id;
        layer.appendChild(el);
      }
      el.style.left = (r.x || 0) + 'px';
      el.style.top = (r.y || 0) + 'px';
      el.style.width = (r.w || 0) + 'px';
      el.style.height = (r.h || 0) + 'px';
      el.style.borderRadius = (r.r || 0) + 'px';
    }
    for (const el of Array.from(layer.children)) {
      if (!seen.has(el.dataset.regionId)) el.remove();
    }
  }

  applyLayout(layout) {
    const normalized = this._normalizeLayout(layout);
    const container = document.getElementById('chat-container') || document.body;
    container.classList.remove('layout-bubble', 'layout-default');
    container.classList.add(`layout-${normalized}`);
    document.querySelectorAll('.message-section').forEach(el => {
      el.classList.remove('layout-bubble', 'layout-default');
      el.classList.add(`layout-${normalized}`);
    });
  }

  setMessageSettings(json) {
    let s;
    try { s = typeof json === 'string' ? JSON.parse(json) : (json || {}); }
    catch (_) { s = {}; }
    this.batterySaver = !!s.batterySaver;
    this.disableSwipeRegeneration = !!s.disableSwipeRegeneration;
    this.disableStreamAutoScroll = !!s.disableStreamAutoScroll;
    applyMessageSettingsClasses(s);
    this.translationEnabled = !!s.translationEnabled;
    const container = document.getElementById('chat-container') || document.body;
    container.classList.toggle('translation-enabled', this.translationEnabled);
    if (!this.translationEnabled) this.clearAllTranslations();
    // Battery saver kills the overlay backdrop-filter strips too.
    this._renderOverlayBlurRegions();
  }

  setAllowMessageScripts(enabled) {
    const previous = this.renderer.allowMessageScripts;
    this.renderer.allowMessageScripts = enabled === true;
    // Apply the new policy to what is already on screen: enabling runs the
    // scripts of the messages the user is looking at, disabling re-inserts
    // their sanitized form.
    if (this.renderer.allowMessageScripts !== previous) {
      this.renderer.rerenderMessageBodies();
    }
  }

  setAllowExternalMedia(enabled) {
    const previous = this.renderer.allowExternalMedia;
    this.renderer.allowExternalMedia = enabled !== false;
    if (this.renderer.allowExternalMedia === previous) return;
    if (!this.renderer.allowExternalMedia) {
      dropExternalHoists();
      // ExtBlock panels are not re-sent on a settings change: strip what is
      // on screen in place. Switching back on restores them on their next
      // update.
      document.querySelectorAll('.ext-blocks-panel').forEach(stripExternalMedia);
    }
    this.renderer.rerenderMessageBodies();
  }

  _extBlockHtml(html) {
    return sanitizeExtBlockHtml(html, {
      allowExternalMedia: this.renderer.allowExternalMedia,
    });
  }

  /**
   * Called by the renderer when a message carried a `<script>` while message
   * script execution is off. Reported to Flutter once per WebView load — the
   * app then offers to enable execution, and its answer is persisted there.
   */
  notifyMessageScriptBlocked() {
    if (this._messageScriptBlockedNotified) return;
    this._messageScriptBlockedNotified = true;
    this._sendToFlutter('onMessageScriptBlocked', []);
  }

  /* ---------- Inline edit (toggle into .msg-body) ---------- */
  /* Entering edit mode does not move the chat. The controller restores the
   * scroll position it took before swapping the body for the textarea, and
   * nothing else here touches it: a message tapped for editing is a message the
   * reader is already looking at, and the jump this used to make — a smooth
   * scroll putting the message's top under the header — took the rest of the
   * chat with it and dragged the header and the context card through their own
   * scroll reactions on the way.
   *
   * The caret is still kept in view, but by the browser rather than by us: it
   * reveals the caret on focus and as the text grows, and `scroll-padding`
   * on the container is what keeps that reveal clear of the chrome (see
   * _applyBottomPadding). That only ever scrolls as far as the caret needs. */
  startEdit(messageId) {
    this._editController.startEdit(messageId, (pos) => {
      if (pos !== undefined) this.virtualList.container.scrollTop = pos;
      return this.virtualList.container.scrollTop;
    });
  }

  stopEdit(messageId) {
    this._editController.stopEdit(messageId);
    // The editor re-renders the stored text; a translation that still matches
    // it (a cancelled edit) goes back on screen, a stale one is dropped.
    const section = this._translationSection(messageId);
    if (section) this._reapplyTranslation(section);
  }

  setBackgroundImage(url, blur) { this._background.setImage(url, blur); }

  setBackgroundNoise(opacity, intensity) { this._background.setNoise(opacity, intensity); }

  setPerformanceMode(enabled) {
    const container = document.getElementById('chat-container') || document.body;
    container.classList.toggle('perf-mode', !!enabled);
    /* Mirror .native-lite onto each message for class-scoped styles */
    document.querySelectorAll('.message-section').forEach(el => {
      el.classList.toggle('native-lite', !!enabled);
    });
  }

  animateGenTime(messageId, targetTime) {
    const section = document.querySelector(`[data-message-id="${messageId}"]`);
    if (!section) return;
    const badge = section.querySelector('.gen-time-badge');
    if (!badge) return;

    const match = targetTime.match(/([\d.]+)(.*)/);
    if (!match) { badge.textContent = targetTime; return; }
    const target = parseFloat(match[1]);
    const suffix = match[2] || '';
    if (isNaN(target)) { badge.textContent = targetTime; return; }

    const start = performance.now();
    const duration = 600;
    const tick = (now) => {
      const progress = Math.min((now - start) / duration, 1);
      const eased = 1 - Math.pow(1 - progress, 3);
      const current = (target * eased).toFixed(target % 1 !== 0 ? 1 : 0);
      badge.textContent = `${current}${suffix}`;
      if (progress < 1) requestAnimationFrame(tick);
    };
    requestAnimationFrame(tick);
  }

  setSelectionMode(enabled) { this._selectionManager.setSelectionMode(enabled); }

  // Toolbar "select everything above / below the last tapped message" buttons.
  selectMessagesAbove() { this._selectionManager.selectAbove(); }

  selectMessagesBelow() { this._selectionManager.selectBelow(); }

  /* Every message element the chat holds, mounted or not. `items` keeps the
   * (possibly detached) element of each message, and the list re-mounts that
   * same element instead of re-rendering it — so anything that has to reach the
   * whole chat has to come through here rather than through the document. */
  _allMessageSections() {
    const list = this.virtualList;
    if (Array.isArray(list?.items)) {
      return list.items.map(item => item.el).filter(Boolean);
    }
    return Array.from(document.querySelectorAll('.message-section'));
  }

  // Ordered list of real message ids (top → bottom), excluding date separators.
  // Range selection needs the full order even for messages currently outside
  // the virtual-scroll render window, so it reads from the complete backing
  // item order rather than the DOM.
  _orderedMessageIds() {
    const list = this.virtualList;
    const order = Array.isArray(list?.items)
      ? list.items.map(item => item.id)
      : (list?.messageOrder || []);
    return order.filter(id => typeof id === 'string' && !id.startsWith('__date_'));
  }

  _setupImageClickForward() {
    this.virtualList.container.addEventListener('image-click', (e) => {
      this._sendToFlutter('onImageClick', [e.detail.src]);
    });
  }

  debugFormatter(text) {
    const formatted = this.renderer.formatter.format(text, false);
    document.title = 'DBG:' + formatted.substring(0, 200);
  }

  // ── Interactive panels (sandboxed iframe islands) ──────────────────────

  /**
   * Persistent, sandboxed iframe islands rendered under assistant messages.
   * Unlike `runSandboxedScript`, these stay alive for the entire lifetime
   * of the message so the user can interact with the panel (click, type,
   * fetch via glaze.* etc.) and call back into Dart through the standard
   * `glaze:request` postMessage relay.
   *
   * Security model:
   *   - iframe uses `sandbox="allow-scripts"` WITHOUT `allow-same-origin`
   *     → null origin blocks `window.parent` and `window.flutter_inappwebview`
   *   - All `glaze.*` calls go through the same parent reлай as
   *     `runSandboxedScript`, so cross-origin spoofing is impossible:
   *     parent only answers if `e.source === iframe.contentWindow`
   *   - Iframe HTML is constructed in two parts: a trusted SDK bootstrap
   *     (`window.__glazeSdkSource`) + caller-supplied HTML in a sandbox
   *     container. The user HTML is **not** injected via `innerHTML` on the
   *     parent side — only the iframe sees it.
   *   - ResizeObserver reports height back to Dart so the virtual list
   *     can keep the cached section height in sync.
   */
  initPanelHost() {
    if (this._panelHost) return;
    this._panelHost = new PanelHost(this);
  }

  openPanel(messageId, html, optionsJson) {
    this.initPanelHost();
    return this._panelHost.open(messageId, html, optionsJson || '{}');
  }

  closePanel(panelId) {
    this._panelHost?.close(panelId);
  }

  postToPanel(panelId, method, paramsJson) {
    return this._panelHost?.postToPanel(panelId, method, paramsJson || '{}');
  }

  // ── Ext Blocks panel ──────────────────────────────────────────────────────

  /**
   * Called from Flutter to show/update the inline ext-blocks panel under a
   * message. If `blocks` is empty the panel is removed.
   * @param {string} json  - JSON string: { messageId: string, blocks: Array }
   */
  showExtBlocksPanel(json) {
    let data;
    try { data = JSON.parse(json); } catch (_) { return; }
    const { messageId, blocks, canRunAll } = data;
    if (!messageId) return;

    if (data.imageGenLabel) this._extBlockImageGenLabel = data.imageGenLabel;

    const section = document.querySelector(`[data-message-id="${messageId}"]`);
    if (!section) return;

    if (!blocks || blocks.length === 0) {
      section.querySelector('.ext-blocks-panel')?.remove();
      return;
    }

    let panel = section.querySelector('.ext-blocks-panel');
    if (!panel) {
      panel = document.createElement('div');
      panel.className = 'ext-blocks-panel';
      const content = section.querySelector('.msg-content') || section;
      content.appendChild(panel);
    }

    // A full re-render drops the DOM, so carry running blocks' elapsed-clock
    // start times across so their timer doesn't reset to 0 on every refresh.
    const prevStarts = new Map();
    panel.querySelectorAll('.ext-block-item[data-start]').forEach((el) => {
      prevStarts.set(el.dataset.blockId, el.dataset.start);
    });

    panel.innerHTML = '';

    if (canRunAll) {
      const toolbar = document.createElement('div');
      toolbar.className = 'ext-blocks-toolbar';
      const runAllBtn = document.createElement('button');
      runAllBtn.type = 'button';
      runAllBtn.className = 'ext-blocks-run-all';
      runAllBtn.dataset.action = 'ext-blocks-run-all';
      runAllBtn.dataset.messageId = messageId;
      runAllBtn.title = 'Запустить блоки';
      runAllBtn.innerHTML = `${ICON.play}<span>Запустить блоки</span>`;
      toolbar.appendChild(runAllBtn);
      panel.appendChild(toolbar);
    }

    for (const block of blocks) {
      const item = document.createElement('div');
      item.className = `ext-block-item ${block.status || 'done'}`;
      item.dataset.blockId = block.blockId;

      const header = document.createElement('div');
      header.className = 'ext-block-header';

      const caret = document.createElement('span');
      caret.className = 'ext-block-caret';
      caret.innerHTML = ICON.chevronDown;
      header.appendChild(caret);

      const name = document.createElement('span');
      name.className = 'ext-block-name';
      name.textContent = block.blockName || block.blockId || '—';
      header.appendChild(name);

      // Header marker: a live clock while running, a muted pill for the
      // pre-run / stopped states, and nothing for done. An error block takes
      // over the body instead of a header marker.
      if (block.status === 'running') {
        if (prevStarts.has(block.blockId)) item.dataset.start = prevStarts.get(block.blockId);
        header.appendChild(this._extBlockTimerEl(item));
      } else if (block.status === 'pending' || block.status === 'stopped') {
        const statusEl = document.createElement('span');
        statusEl.className = 'ext-block-status';
        statusEl.textContent = this._extBlockStatusLabel(block.status);
        header.appendChild(statusEl);
      }

      // Icon buttons — no per-btnGroup listener, so the click bubbles up to
      // the document-level delegation in `_interaction.handleClick` (which
      // dispatches via `_actionMap`). The header's own click listener has a
      // `closest('.ext-block-btn')` guard so it won't toggle collapse.
      const btnGroup = document.createElement('span');
      btnGroup.className = 'ext-block-actions';

      const makeButton = (action, icon, title, danger = false) => {
        const btn = document.createElement('button');
        btn.type = 'button';
        btn.className = 'ext-block-btn' + (danger ? ' ext-block-btn-danger' : '');
        btn.dataset.action = action;
        btn.dataset.blockId = block.blockId;
        btn.dataset.messageId = messageId;
        btn.title = title;
        btn.innerHTML = icon;
        return btn;
      };

      // Pending entries are preset placeholders and have no persisted row yet.
      // A running block shows Stop alone: with Edit and Delete still there,
      // Delete slid into the spot "Regenerate image" had a moment before, and
      // a quick second tap asked to delete the block (issue #839).
      if (block.id && block.status !== 'running') {
        btnGroup.appendChild(makeButton('ext-block-edit', ICON.edit, 'Редактировать'));
        btnGroup.appendChild(makeButton('ext-block-delete', ICON.trash, 'Удалить', true));
      }

      if (block.status === 'running') {
        btnGroup.appendChild(makeButton('ext-block-stop', ICON.stop, 'Стоп'));
      } else if (block.status === 'pending') {
        btnGroup.appendChild(makeButton('ext-block-regen', ICON.play, 'Запустить'));
      } else {
        // Type-agnostic on purpose: a block can be redrawn because its
        // content holds an image, not because it was made by an image block.
        const canRegenImage = block.content && (
          /\[IMG:RESULT:/.test(block.content) ||
          /\[IMG:GEN:/.test(block.content) ||
          /data-iig-instruction/i.test(block.content)
        );
        if (canRegenImage) {
          btnGroup.appendChild(makeButton('ext-block-regen-image', ICON.image, 'Перегенерировать картинку'));
        }
        btnGroup.appendChild(makeButton('ext-block-regen', ICON.regen, 'Перегенерировать'));
      }

      // Trailing buttons are pinned right; the spacer absorbs the space so the
      // name and its timer hug the left edge.
      const spacer = document.createElement('span');
      spacer.className = 'ext-block-spacer';
      header.appendChild(spacer);

      header.appendChild(btnGroup);
      header.addEventListener('click', (e) => {
        if (e.target.closest('.ext-block-btn')) return;
        item.classList.toggle('collapsed');
      });
      item.appendChild(header);

      // Collapsible body — animated like reasoning, not display:none.
      const collapse = document.createElement('div');
      collapse.className = 'ext-block-collapse';
      const body = document.createElement('div');
      body.className = 'ext-block-body';
      const inner = document.createElement('div');
      inner.className = 'ext-block-inner';
      this._fillExtBlockBody(inner, block);
      body.appendChild(inner);
      collapse.appendChild(body);
      item.appendChild(collapse);

      panel.appendChild(item);
    }

    this._ensureExtBlockTicker();
  }

  /**
   * Lightweight streaming update — only replaces one block's body + status.
   * Returns false if the panel or block row is not on screen yet.
   */
  patchExtBlockContent(json) {
    let data;
    try { data = JSON.parse(json); } catch (_) { return false; }
    const { messageId, blockId, content, status } = data;
    if (!messageId || !blockId) return false;

    const section = document.querySelector(`[data-message-id="${messageId}"]`);
    if (!section) return false;
    const panel = section.querySelector('.ext-blocks-panel');
    if (!panel) return false;

    const item = panel.querySelector(`.ext-block-item[data-block-id="${blockId}"]`);
    if (!item) return false;

    item.className = `ext-block-item ${status || 'running'}`;

    // Keep the header clock in step: while running it keeps counting (the full
    // render already placed it), otherwise a leftover clock is torn down. A
    // terminal state always arrives via showExtBlocksPanel, so this is only a
    // defensive cleanup.
    if ((status || 'running') === 'running') {
      item.querySelector('.ext-block-status')?.remove();
      if (!item.querySelector('.ext-block-timer')) {
        const header = item.querySelector('.ext-block-header');
        const spacer = item.querySelector('.ext-block-spacer');
        if (header && spacer) header.insertBefore(this._extBlockTimerEl(item), spacer);
        else if (header) header.appendChild(this._extBlockTimerEl(item));
      }
      this._ensureExtBlockTicker();
    } else {
      delete item.dataset.start;
      item.querySelector('.ext-block-timer')?.remove();
    }

    const inner = item.querySelector('.ext-block-inner');
    if (!inner) return false;
    inner.innerHTML = '';
    this._fillExtBlockBody(inner, { content, status });
    item.classList.remove('collapsed');
    return true;
  }

  _escapeAttr(value) {
    return String(value || '')
      .replace(/&/g, '&amp;')
      .replace(/"/g, '&quot;')
      .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;');
  }

  _escapeHtml(value) {
    return String(value || '')
      .replace(/&/g, '&amp;')
      .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;');
  }

  _extBlockImageSrc(payload) {
    let path = payload || '';
    const pipeIdx = path.indexOf('|');
    if (pipeIdx !== -1) path = path.substring(0, pipeIdx);
    if (path.startsWith('data:') || path.startsWith('file://') || path.startsWith('http://') || path.startsWith('https://')) return path;
    const normalized = path.replace(/\\/g, '/');
    return normalized.startsWith('/') ? `file://${normalized}` : `file:///${normalized}`;
  }

  /**
   * One picture of a card. [payload] is an `[IMG:RESULT:…]` payload, which may
   * list every image of the block (see `_extBlockLegacyImageTokens`); [at] is
   * the block's position among the image blocks of the content, the numbering
   * Flutter addresses it by. A block holding more than one image gets the same
   * ‹ n/m › switcher a message shows (issue #839).
   */
  _renderExtBlockImageHtml(payload, at = 0) {
    const parsed = parseImageResultPayload(payload);
    const variants = parsed.paths.map((p) => this._extBlockImageSrc(p));
    if (variants.length < 2) return this._renderExtBlockSingleImageHtml(payload);
    const active = Math.min(Math.max(parsed.activeIndex || 0, 0), variants.length - 1);
    const src = this._escapeAttr(variants[active]);
    const list = this._escapeAttr(variants.join(';;'));
    const index = Number.isInteger(at) && at >= 0 ? at : 0;
    const button = (action, icon, title) =>
      `<button class="ext-block-variant-btn" type="button" data-action="${action}" data-img-index="${index}" title="${title}">${icon}</button>`;
    const switcher = `<span class="ext-block-variants">${button('ext-block-img-variant-prev', ICON.swipeLeft, 'Previous image')}<span class="ext-block-variant-count">${active + 1}/${variants.length}</span>${button('ext-block-img-variant-next', ICON.swipeRight, 'Next image')}</span>`;
    return `<span class="ext-block-image-wrapper img-result-wrapper" data-variants="${list}" data-variant-index="${active}"><img src="${src}" class="ext-block-image" loading="eager" decoding="sync" data-action="image-click" data-src="${src}"><button class="img-download-btn" data-action="img-download" data-src="${src}" title="Save image">⤓</button>${switcher}</span>`;
  }

  _renderExtBlockSingleImageHtml(payload) {
    const src = this._escapeAttr(this._extBlockImageSrc(payload));
    // loading="eager" (not "lazy"): the ext-block panel hangs off the last
    // assistant message, i.e. at the very bottom edge of the WebView next to
    // the input bar. On iOS WKWebView, lazy images that close to the viewport
    // edge get unloaded/reloaded as the keyboard + input pill resize the
    // viewport while typing — the image blinks, and because .ext-block-image
    // has no reserved height the whole block collapses and re-expands
    // ("opens and closes"). These are already-generated local files, so eager
    // loading costs nothing and keeps the image pinned.
    return `<span class="ext-block-image-wrapper img-result-wrapper"><img src="${src}" class="ext-block-image" loading="eager" decoding="sync" data-action="image-click" data-src="${src}"><button class="img-download-btn" data-action="img-download" data-src="${src}" title="Save image">⤓</button></span>`;
  }

  /**
   * Rewrites the stored `<img data-iig-…>` form of a finished image block into
   * the `[IMG:RESULT:…]` token this panel already renders — with the download
   * button and the viewer action the bare element would not carry. Purely a
   * render-time normalization; the block's stored content is untouched.
   */
  _extBlockLegacyImageTokens(content) {
    const text = String(content == null ? '' : content);
    if (text.indexOf('data-iig-instruction') === -1) return text;
    return text.replace(
      /<img\s[^>]*?data-iig-instruction\s*=\s*(?:"[^"]*"|'[^']*')[^>]*>/gi,
      (tag) => {
        const parsed = parseImageResultElement(tag);
        if (!parsed) return tag;
        const paths = parsed.paths.filter(Boolean);
        if (!paths.length) return tag;
        // Every image of the block is kept, the visible one marked, so the
        // card can page through them like a message does.
        if (paths.length === 1) return `[IMG:RESULT:${paths[0]}]`;
        const active = Math.min(Math.max(parsed.activeIndex || 0, 0), paths.length - 1);
        const list = paths.map((p, i) => (i === active ? `*${p}` : p)).join(';;');
        return `[IMG:RESULT:${list}]`;
      },
    );
  }

  /* The shimmer placeholder a pending `[IMG:GEN:…]` block renders as — the
   * same visual language as a message's inline image placeholder. */
  _extBlockImageGenMarkup(instruction) {
    const prompt = this._extBlockImageGenPrompt(instruction);
    const promptEl = prompt
      ? `<div class="ext-block-imagegen-prompt">${this._escapeHtml(prompt)}</div>`
      : '';
    return `<div class="ext-block-imagegen"><div class="ext-block-imagegen-surface"></div><div class="ext-block-imagegen-head">${this._escapeHtml(this._extBlockImageGenLabel)}</div>${promptEl}</div>`;
  }

  /* The human-readable prompt out of a `[IMG:GEN:…]` instruction payload
   * (JSON `prompt`/`caption`, or the raw text), matching the message formatter. */
  _extBlockImageGenPrompt(instruction) {
    const raw = parseImagePendingPayload(instruction).instruction.trim();
    if (!raw) return '';
    try {
      const json = JSON.parse(raw);
      if (json && typeof json === 'object') {
        return (json.prompt || json.caption || '').replace(/^SCENE_PROMPT:\s*/, '');
      }
    } catch (_) { /* fall through to raw text */ }
    return raw;
  }

  /* The card a failed `[IMG:ERROR:…]` renders as.
   *
   * These only reach a block now that its content goes through the same image
   * pipeline a message does: a picture that fails leaves a retryable card in
   * place of its tag instead of taking the whole block down with it. The
   * block's own "regenerate image" control redraws every failed picture at
   * once, so the card states what went wrong rather than carrying a button of
   * its own. */
  _extBlockImageErrorMarkup(payload) {
    let message = 'Unknown error';
    try {
      const parsed = JSON.parse(payload);
      if (parsed && parsed.error) message = parsed.error;
    } catch (_) { /* keep the default */ }
    return `<div class="ext-block-image-error"><span class="ext-block-image-error-icon">⚠</span><span class="ext-block-image-error-msg">${this._escapeHtml(message)}</span></div>`;
  }

  _fillExtBlockBody(body, block) {
    if (block.status === 'error') {
      this._renderExtBlockError(body, block);
      return;
    }
    const hasContent = block.content && block.content.trim().length > 0;
    if (!hasContent && block.status !== 'pending') {
      const empty = document.createElement('div');
      empty.className = 'ext-block-content empty';
      empty.textContent = '(пусто)';
      body.appendChild(empty);
      return;
    }
    if (!hasContent) return;

    const content = this._extBlockLegacyImageTokens(block.content);
    const imgResultRegex = /\[IMG:RESULT:([^\]]+)\]/;
    const imgGenRegex = /\[IMG:GEN(?::([\s\S]*?))?\]/;
    const imgErrorRegex = /\[IMG:ERROR:([\s\S]*?)\]/;
    const hasImgResult = imgResultRegex.test(content);
    const hasImgGen = imgGenRegex.test(content);
    const hasImgError = imgErrorRegex.test(content);
    const hasHtmlMarkup = /<[a-z][\s\S]*>/i.test(content);

    // One bare picture and nothing else keeps its unwrapped form.
    if (hasImgResult && !hasImgGen && !hasImgError && !hasHtmlMarkup) {
      const imgMatch = content.match(imgResultRegex);
      const wrapper = document.createElement('span');
      wrapper.innerHTML = this._extBlockHtml(this._renderExtBlockImageHtml(imgMatch[1], 0));
      body.appendChild(wrapper.firstElementChild);
      retryFailedLocalImages(body);
      return;
    }

    // Every image token is rewritten in one pass rather than one kind per
    // branch: a block's content goes through the same pipeline a message's
    // does, so it can hold a finished picture, one still generating and one
    // that failed, all at the same time.
    //
    // One pass over all three kinds, in document order, so each picture knows
    // its position among the block's images — the index its switcher reports.
    let imageAt = 0;
    const html = content
      .replace(/<p class="ext-block-image-pending">[\s\S]*?<\/p>/g, '')
      .replace(
        /\[IMG:ERROR:([\s\S]*?)\]|\[IMG:GEN(?::([\s\S]*?))?\]|\[IMG:RESULT:([^\]]+)\]/g,
        (match, error, instruction, result) => {
          const at = imageAt++;
          if (error !== undefined) return this._extBlockImageErrorMarkup(error);
          if (result !== undefined) return this._renderExtBlockImageHtml(result, at);
          return this._extBlockImageGenMarkup(instruction || '');
        },
      );

    const htmlEl = document.createElement('div');
    htmlEl.className = 'ext-block-content';
    htmlEl.innerHTML = this._extBlockHtml(html);
    body.appendChild(htmlEl);
    retryFailedLocalImages(body);
  }

  /**
   * Updates the panel if it's currently visible for this message.
   * Has the same signature as showExtBlocksPanel — just delegates.
   */
  updateExtBlocksPanel(json) {
    this.showExtBlocksPanel(json);
  }

  hideExtBlocksPanel(messageId) {
    if (!messageId) return;
    const section = document.querySelector(`[data-message-id="${messageId}"]`);
    section?.querySelector('.ext-blocks-panel')?.remove();
  }

  _extBlockStatusLabel(status) {
    switch (status) {
      case 'pending': return 'ожидает';
      case 'running': return 'генерация…';
      case 'error': return 'ошибка';
      case 'stopped': return 'остановлен';
      case 'done': return 'готово';
      default: return status || '—';
    }
  }

  /* Builds the running block's header clock: a clock glyph + a rolling seconds
   * label. [item.dataset.start] is stamped with the current time when absent,
   * so a re-run starts from 0 and a re-render reuses the preserved start. */
  _extBlockTimerEl(item) {
    if (!item.dataset.start) item.dataset.start = String(Date.now());
    const timer = document.createElement('span');
    timer.className = 'ext-block-timer';
    const clock = document.createElement('span');
    clock.innerHTML = ICON.clock;
    clock.firstChild.style.cssText = 'width:12px;height:12px;fill:currentColor;';
    timer.appendChild(clock.firstChild);
    const time = document.createElement('span');
    time.className = 'ext-block-time';
    const sec = (Date.now() - Number(item.dataset.start)) / 1000;
    time.textContent = (this.batterySaver ? sec.toFixed(0) : sec.toFixed(1)) + 's';
    timer.appendChild(time);
    return timer;
  }

  /* One shared interval repaints every running block's elapsed label; it stops
   * itself when no running block is left on screen. */
  _ensureExtBlockTicker() {
    if (this._extBlockTicker) return;
    const tick = () => {
      const els = document.querySelectorAll('.ext-block-item.running .ext-block-time');
      if (els.length === 0) { this._stopExtBlockTicker(); return; }
      const now = Date.now();
      const battery = this.batterySaver;
      for (const el of els) {
        const item = el.closest('.ext-block-item');
        const start = Number(item?.dataset.start || now);
        const sec = (now - start) / 1000;
        el.textContent = (battery ? sec.toFixed(0) : sec.toFixed(1)) + 's';
      }
    };
    if (!document.querySelector('.ext-block-item.running .ext-block-time')) return;
    tick();
    this._extBlockTicker = setInterval(tick, this.batterySaver ? 1000 : 100);
  }

  _stopExtBlockTicker() {
    if (this._extBlockTicker) {
      clearInterval(this._extBlockTicker);
      this._extBlockTicker = null;
    }
  }

  /* A failed block shows the message-style error window in place of its own
   * content. */
  _renderExtBlockError(inner, block) {
    const win = document.createElement('div');
    win.className = 'error-window';
    const hdr = document.createElement('div');
    hdr.className = 'error-header';
    const label = document.createElement('span');
    label.textContent = 'ERROR';
    hdr.appendChild(label);
    win.appendChild(hdr);
    const content = document.createElement('div');
    content.className = 'error-content';
    content.innerHTML = this._extBlockHtml(block.content || '');
    win.appendChild(content);
    inner.appendChild(win);
  }

  /**
   * Called from Flutter to push a minimal updateMessageMeta call.
   * `json` is the same shape as a message object (at least { id, blockStatus }).
   */
  updateMessageMeta(json) {
    let msg;
    try { msg = JSON.parse(json); } catch (_) { return; }
    if (!msg.id) return;
    const section = document.querySelector(`[data-message-id="${msg.id}"]`);
    if (!section) return;
    this.renderer.updateMessageMeta(section, msg);
  }

  /**
   * Runs user-provided JS in a sandboxed iframe and returns a Promise<string>.
   *
   * Security model:
   *   - iframe uses sandbox="allow-scripts" WITHOUT allow-same-origin
   *   - This gives the iframe a null origin, blocking access to window.parent
   *     and window.flutter_inappwebview (cross-origin barrier)
   *   - Context is passed via srcdoc (not postMessage) to avoid the timing
   *     issue of the iframe not being ready yet
   *   - Only text data is passed: messages, character fields, previousOutput
   *   - API keys are never in JS context (they live in Dart/SQLite)
   *   - Source-check: e.source !== iframe.contentWindow guards against spoofing
   *   - Timeout: 55 s (Dart side gives 60 s — races without leaking)
   *
   * @param {string} script - User JS. Must return a string (via `return`).
   * @param {string} contextJson - JSON string with messages/character/previousOutput.
   * @returns {Promise<string>}
   */
  runSandboxedScript(script, contextJson) {
    return new Promise((resolve, reject) => {
      let iframe = null;

      const cleanup = () => {
        if (iframe) {
          iframe.remove();
          iframe = null;
        }
      };

      // A script written for the original ExtBlocks may wait on block
      // generation, which takes longer than a plain script is given.
      let extBlocks = false;
      try { extBlocks = !!JSON.parse(contextJson).extBlocks; } catch (_) {}
      const limitMs = extBlocks ? 595000 : 55000;
      const timeoutId = setTimeout(() => {
        cleanup();
        reject(new Error(`JS runner timeout (${limitMs / 1000}s)`));
      }, limitMs);

      // Escape script and contextJson for safe embedding in srcdoc attribute.
      // We use a JSON string as the JS literal so that any quotes/backslashes
      // inside the user script are properly escaped, and `<` is escaped so a
      // `</script>` inside cannot close the tag.
      const asLiteral = (text) => JSON.stringify(text).replace(/</g, '\\u003c');
      const escapedScript = asLiteral(script);
      const escapedContext = contextJson;
      const sdkSource = asLiteral(window.__glazeSdkSource || '');
      const compatSource = asLiteral(extBlocks ? window.__extBlocksCompatSource || '' : '');

      const sandboxHtml = `<!DOCTYPE html><html><body><script>
(function() {
  var context;
  try { context = ${escapedContext}; } catch(e) { context = {}; }
  window.__glazeContext = context;
  var glazeSdkSource = ${sdkSource};
  if (glazeSdkSource) {
    (new Function(glazeSdkSource))();
  }
  var userScript = ${escapedScript};
  var compatSource = ${compatSource};
  var run;
  try {
    run = compatSource
      ? (new Function('context', compatSource))(context).__run(userScript)
      : (new Function('context', '"use strict"; return (async function() { ' + userScript + ' })();'))(context);
  } catch (e) {
    run = Promise.reject(e);
  }
  Promise.resolve(run)
    .then(function(r) {
      parent.postMessage({ ok: true, result: String(r !== undefined && r !== null ? r : '') }, '*');
    })
    .catch(function(e) {
      parent.postMessage({ ok: false, error: String(e && e.message ? e.message : e) }, '*');
    });
})();
<\/script></body></html>`;

      const handler = (e) => {
        if (!iframe || e.source !== iframe.contentWindow) return;
        if (e.data && e.data.type) return;
        clearTimeout(timeoutId);
        window.removeEventListener('message', handler);
        cleanup();
        if (e.data && e.data.ok) {
          resolve(e.data.result);
        } else {
          reject(new Error(e.data && e.data.error ? e.data.error : 'JS runner error'));
        }
      };

      window.addEventListener('message', handler);

      iframe = document.createElement('iframe');
      iframe.sandbox = 'allow-scripts';
      iframe.style.display = 'none';
      iframe.srcdoc = sandboxHtml;
      document.body.appendChild(iframe);
    });
  }
}
