import { reportCssErrors } from './css_diagnostics.js';
import { ICON } from './icon_library.js';
import { createFileAttachments, createImageAttachments, setImageAttachmentHidden } from './image_embed.js';
import { isolateImgGenPlaceholders } from './imggen_placeholder.js';
import { retryFailedLocalImages } from './local_image_retry.js';
import { writeShadowContent } from './markdown.js';
import { sanitizeMessageHtml } from '../bridge/html_sanitizer.js';
import { rewriteTargetSelectors } from './target_toggle.js';
import {
  computeTps,
  defaultName,
  formatDate,
  formatDateDisplay,
  formatTime,
  isUserRole,
  memoryStatusClass,
  roleKey,
} from './message_template.js';
import { SHADOW_STYLE } from './shadow_style.js';
import {
  applyContentStyle,
  applyMessageLayout,
  hasMessageLayout,
  messageData as layoutData,
  refreshMessageLayout,
} from './theme_layout.js';
import { DEFAULT_TYPING_TEXT } from './typing_phase.js';

/* ============================================================
 * Renderer — produces DOM matching Glaze/src/components/chat/ChatMessage.vue
 *
 * Root           .message-section[.user|.char|.system][.error][.selected][.selection-mode][.msg-hidden][.native-lite].layout-{bubble|standard|default|system}
 *   .msg-header    .msg-avatar  .msg-name (>.msg-name-label .msg-index.header-idx .item-version .msg-memory-badge .msg-lb-trigger-menu)  .msg-time
 *   .msg-guidance-block (optional)
 *   .msg-reasoning (optional) > .msg-reasoning-header / .msg-reasoning-content > .msg-transition-wrapper > .msg-reasoning-inner
 *   .msg-content-stack
 *     .msg-transition-wrapper > .msg-body (.error-window for errors, .typing-container for typing)
 *       (bubble layout) .bubble-meta — gen-stat / token-count-inline / bubble-time
 *     .msg-footer
 *       .msg-meta            — gen-stat (full layout only)
 *       .msg-center-controls — .msg-switcher / .msg-regenerate / .msg-guided-swipe-btn
 *       .msg-trailing-actions (> .msg-translate-btn .msg-actions-btn) or .edit-buttons
 *   .guided-swipe-container (toggled by bridge)
 * ============================================================ */

export class Renderer {
  constructor(formatter, virtualList) {
    this.formatter = formatter;
    this.virtualList = virtualList;
    this.searchQuery = null;
    this.activeSearchIndex = -1;
    this.searchMatches = [];
    // How many highlights the last full pass numbered. The arrow keys only
    // move which one is active, and that is only safe to do in place while the
    // highlights still in the DOM are the ones that pass counted.
    this.searchTotal = 0;
    this._lastTimestamps = { date: null, idx: -1 };
    this.selectionManager = null;
    this.allowMessageScripts = false;
    // The "Allow external media" setting; on until Flutter says otherwise.
    this.allowExternalMedia = true;
    // Id of the oldest message the next prompt still carries. Every render of
    // that message draws the CONTEXT LIMIT rule above it; null draws none.
    // Held here rather than on the message map so a re-render (a preset switch,
    // a scrollback batch) keeps the rule without Flutter re-sending it.
    this.contextStartId = null;
    // The rule goes *under* contextStartId instead: the prompt carries none of
    // the chat, so even the newest message is past the limit.
    this.contextStartAfter = false;
  }

  /** Sets which message opens the prompt window; '' or null clears the rule. */
  setContextWindowStart(messageId, after = false) {
    this.contextStartId = messageId || null;
    this.contextStartAfter = !!(this.contextStartId && after);
  }

  /* ----- Public: render a message ----- */
  renderMessage(messageData) {
    if (messageData.messageIndex == null && this.virtualList) {
      const items = this.virtualList.items;
      for (let i = items.length - 1; i >= 0; i--) {
        const el = items[i].el;
        if (el && el.dataset && el.dataset.messageIndex != null) {
          messageData.messageIndex = parseInt(el.dataset.messageIndex, 10) + 1;
          break;
        }
      }
    }

    // Origin marker ("Created on" / "Branched on"), injected by the Dart
    // bridge as the first synthetic entry of a full setMessages batch. Seed
    // the date tracking so a following same-date message does not also emit a
    // redundant date row directly beneath it.
    if (messageData.__separator) {
      if (messageData.timestamp) {
        const originDate = this._formatDate(messageData.timestamp);
        if (originDate) this._lastTimestamps = { date: originDate, idx: 0 };
      }
      return [this._createOriginSeparator(messageData)];
    }

    const elements = [];

    if (messageData.timestamp) {
      const dateStr = this._formatDate(messageData.timestamp);
      if (dateStr && dateStr !== this._lastTimestamps.date) {
        elements.push(this._createDateSeparator(dateStr));
        this._lastTimestamps = { date: dateStr, idx: 0 };
      }
    }

    const messageEl = this._createSection(messageData);
    elements.push(messageEl);
    return elements;
  }

  _createSection(messageData) {
    const {
      id, role, text, reasoning,
      isError, isHidden, isLast, isTyping,
      guidanceText, guidanceType,
      imagePath, imagePaths, files, imageHidden,
    } = messageData;

    const layout = this._currentLayout();

    const section = document.createElement('div');
    section.dataset.messageId = id;
    section.dataset.rawText = text || '';
    // Present only when the stored text differs from what is rendered (macros
    // expanded, display regexes applied). The editor opens this instead of
    // rawText so a display-only rewrite is never saved over the source.
    if (messageData.sourceText != null) {
      section.dataset.sourceText = messageData.sourceText;
    }
    if (reasoning) section.dataset.reasoning = reasoning;
    if (isLast && this._roleKey(role) === 'char') section.dataset.isLast = 'true';
    if (messageData.personaName) section.dataset.personaName = messageData.personaName;
    if (messageData.messageIndex != null) section.dataset.messageIndex = String(messageData.messageIndex);
    if (messageData.swipeIndex != null) section.dataset.swipeId = String(messageData.swipeIndex);
    if (messageData.swipeTotal != null) section.dataset.swipeTotal = String(messageData.swipeTotal);
    if (messageData.agentSwipeIndex != null) section.dataset.agentSwipeId = String(messageData.agentSwipeIndex);
    if (messageData.agentSwipeTotal != null) section.dataset.agentSwipeTotal = String(messageData.agentSwipeTotal);
    if (messageData.greetingTotal != null) section.dataset.greetingTotal = String(messageData.greetingTotal);
    // Mirrors swipeId: the greeting arrows need the current index to know when
    // they sit on an edge, since greeting navigation no longer wraps around.
    if (messageData.greetingIndex != null) section.dataset.greetingId = String(messageData.greetingIndex);

    const roleKey = this._roleKey(role);
    const classes = ['message-section', roleKey, `layout-${layout}`];
    // Tavo theme compatibility: a Tavo theme's custom CSS addresses these
    // names (renderer/../bridge/../tavo_theme_css.dart sorts its rules by
    // where they can match).
    classes.push('tavo-bubble');
    if (roleKey === 'user') classes.push('tavo-user-bubble');
    else if (roleKey === 'char') classes.push('tavo-character-bubble');
    if (hasMessageLayout()) classes.push('layout-themed');
    if (isError) classes.push('error');
    if (isHidden) classes.push('msg-hidden');
if (messageData.isEditing) classes.push('editing');
    if (this.selectionManager) this.selectionManager.applyClassesToSection(section, classes);
    section.className = classes.join(' ');
    section.classList.add('msg-appear');
    section.addEventListener('animationend', () => section.classList.remove('msg-appear'), { once: true });

    /* --- Context-window rule: the chat above it is out of the prompt --- */
    const contextRule = !!id && id === this.contextStartId;
    if (contextRule) section.dataset.contextStart = '1';
    if (contextRule && !this.contextStartAfter) {
      section.appendChild(this.createContextLimitMarker());
    }

    /* --- Header --- */
    section.appendChild(this._createHeader(messageData));

    /* --- Guidance block (header-level) --- */
    if (guidanceText) {
      section.appendChild(this._createGuidanceBlock(guidanceText, guidanceType));
    }

    /* --- Content stack --- */
    const stack = document.createElement('div');
    stack.className = 'msg-content-stack';

    /* --- Reasoning (inside content stack so it flows with the bubble) --- */
    if (reasoning && reasoning.trim()) {
      stack.appendChild(this._createReasoningBlock(reasoning, this._isUser(role)));
    }

    /* --- In-game clock (between reasoning and the main body) --- */
    if (messageData.gameTime) {
      stack.appendChild(this._createGameTimeBlock(messageData.gameTime));
    }

    const wrapper = document.createElement('div');
    wrapper.className = 'msg-transition-wrapper';

    const body = document.createElement('div');
    body.className = 'msg-body tavo-bubble-content';
    if (roleKey === 'user') body.classList.add('tavo-user-bubble-content');
    else if (roleKey === 'char') body.classList.add('tavo-character-bubble-content');

    if (isTyping && (!text || !text.trim())) {
      body.appendChild(this._createTypingContainer());
    } else if (isError) {
      body.appendChild(this._createErrorWindow(messageData));
    } else {
      const content = this._createContentContainer(roleKey);
      body.appendChild(content);
      this._writeShadowContent(content, text, this._isUser(role), false, {
        messageId: id,
      });
    }

    // `imagePaths` is the whole set; `imagePath` is the first one, still sent
    // for anything that only knows the single-attachment shape.
    const attachments = this._createImageAttachment(
      imagePaths && imagePaths.length ? imagePaths : imagePath,
      imageHidden,
    );
    if (attachments) body.appendChild(attachments);
    const fileCards = createFileAttachments(files, imageHidden, ICON, !attachments);
    if (fileCards) body.appendChild(fileCards);

    if (layout === 'bubble') {
      body.appendChild(this._createBubbleMeta(messageData));
    }

    wrapper.appendChild(body);
    stack.appendChild(wrapper);

    /* --- Output-token cap warning (under the body) --- */
    if (messageData.outputLimitHit) {
      stack.appendChild(this._createOutputLimitChip(id));
    }
    if (messageData.macroLimitHit) {
      stack.appendChild(this._createMacroLimitChip(id));
    }

    /* --- Footer --- */
    stack.appendChild(this._createFooter(messageData));
    section.appendChild(stack);

    if (contextRule && this.contextStartAfter) {
      section.appendChild(this.createContextLimitMarker(true));
    }

    // A theme's own layout moves the pieces built above (theme_layout.js).
    const name = messageData.displayName || messageData.personaName || this._getDefaultName(role);
    applyMessageLayout(section, layoutData(messageData, window.bridge || null, name));

    // Avatars and attachments are the message's light-DOM pictures, so the
    // body's own pass (writeShadowContent) never sees them.
    retryFailedLocalImages(section);

    return section;
  }

  /* ----- Header ----- */
  _createHeader(m) {
    const header = document.createElement('div');
    header.className = 'msg-header';

    /* Avatar */
    const roleKey = this._roleKey(m.role);
    const avatar = document.createElement('div');
    avatar.className = 'msg-avatar tavo-avatar';
    if (roleKey === 'user') avatar.classList.add('tavo-user-avatar', 'tavo-group-user-avatar');
    else if (roleKey === 'char') avatar.classList.add('tavo-character-avatar', 'tavo-group-character-avatar');
    const finalName = m.displayName || m.personaName || this._getDefaultName(m.role);
    const identity = window.bridge || null;
    // Avatars follow the active identity: a persona switch re-faces every
    // user message (setIdentity repaints the ones already on screen).
    const avatarUrl = roleKey === 'user'
      ? (identity && identity._personaAvatarUrl)
      : roleKey === 'char'
        ? (identity && identity._charAvatarUrl)
        : null;
    if (avatarUrl) {
      const img = document.createElement('img');
      img.src = avatarUrl;
      img.alt = finalName;
      avatar.appendChild(img);
    } else {
      avatar.style.backgroundColor = m.avatarColor || '#555';
      avatar.textContent = (finalName || '?').charAt(0).toUpperCase();
    }
    header.appendChild(avatar);

    /* Name span */
    const nameEl = document.createElement('span');
    nameEl.className = 'msg-name tavo-speaker-name';

    const label = document.createElement('span');
    label.className = 'msg-name-label';
    label.textContent = finalName;
    nameEl.appendChild(label);

    if (m.messageIndex != null) {
      const idx = document.createElement('span');
      idx.className = 'msg-index gen-stat header-idx';
      idx.textContent = `#${m.messageIndex + 1}`;
      nameEl.appendChild(idx);
    }

    if (m.modelVersion) {
      const ver = document.createElement('sup');
      ver.className = 'item-version';
      ver.textContent = `#${m.modelVersion}`;
      nameEl.appendChild(ver);
    }

    if (m.memoryStatus) {
      const badge = document.createElement('button');
      badge.type = 'button';
      const cls = this._memoryStatusClass(m.memoryStatus);
      badge.className = `msg-memory-badge ${cls}`;
      badge.dataset.action = 'memory-click';
      badge.dataset.messageId = m.id;
      badge.textContent = m.memoryStatus;
      nameEl.appendChild(badge);
    }

    const hasTriggers =
      (m.triggeredLorebooks && m.triggeredLorebooks.length) ||
      (m.triggeredMemories && m.triggeredMemories.length) ||
      (m.triggeredRegexes && m.triggeredRegexes.length);
    if (hasTriggers) {
      const trig = document.createElement('div');
      trig.className = 'msg-lb-trigger-menu';
      trig.dataset.action = 'inject-click';
      trig.dataset.messageId = m.id;
      trig.innerHTML = ICON.lbTrigger;
      nameEl.appendChild(trig);
    }

    header.appendChild(nameEl);

    /* Time */
    const time = document.createElement('span');
    time.className = 'msg-time';
    if (m.isHidden) {
      const eye = document.createElement('span');
      eye.innerHTML = ICON.hidden;
      const svg = eye.firstChild;
      svg.classList.add('msg-hidden-badge');
      svg.dataset.action = 'toggle-hidden';
      svg.dataset.messageId = m.id;
      time.appendChild(svg);
    }
    if (m.timestamp) {
      time.appendChild(document.createTextNode(this._formatTime(m.timestamp)));
    }
    header.appendChild(time);

    return header;
  }

  /* ----- Guidance block ----- */
  _createGuidanceBlock(text, type) {
    const block = document.createElement('div');
    block.className = 'msg-guidance-block';

    const label = document.createElement('div');
    label.className = 'guidance-label';
    const labelText = document.createElement('span');
    labelText.textContent = `GUIDED ${(type || 'SWIPE').toUpperCase()}`;
    label.appendChild(labelText);

    const body = document.createElement('div');
    body.className = 'guidance-content';
    body.textContent = text;

    block.appendChild(label);
    block.appendChild(body);
    return block;
  }

  /* ----- Reasoning ----- */
  _createReasoningBlock(reasoning, isUser) {
    const block = document.createElement('div');
    block.className = 'msg-reasoning collapsed tavo-message-reasoning';

    const header = document.createElement('div');
    header.className = 'msg-reasoning-header';
    header.dataset.action = 'toggle-reasoning';
    header.innerHTML = `<span>Reasoning</span>${ICON.chevron}`;

    const content = document.createElement('div');
    content.className = 'msg-reasoning-content';
    const wrap = document.createElement('div');
    wrap.className = 'msg-transition-wrapper';
    const inner = document.createElement('div');
    inner.className = 'msg-reasoning-inner';

    const shadowHost = this._createContentContainer(
      isUser ? 'user' : 'char',
      { tavoMessage: false },
    );
    inner.appendChild(shadowHost);
    this._writeShadowContent(shadowHost, reasoning, isUser, false, {
      isReasoning: true,
    });

    wrap.appendChild(inner);
    content.appendChild(wrap);

    block.appendChild(header);
    block.appendChild(content);
    return block;
  }

  /* ----- Continue footer -----
   * Shown on the message a continuation run is extending, for the whole
   * streaming window. Lives in the footer meta column next to the gen/token
   * stats so it never displaces the body text mid-stream.
   */
  _createContinuingBadge() {
    const badge = document.createElement('span');
    badge.className = 'msg-continuing';
    badge.textContent = 'Continuing…';
    return badge;
  }

  /* ----- Output-token cap warning -----
   * The reply stopped because it ran out of output tokens, not because the
   * model finished it. Flutter decides that (finish reason, usage, or its own
   * count) and sends `outputLimitHit`; the chip only reports it.
   */
  _createOutputLimitChip(messageId) {
    const chip = document.createElement('button');
    chip.type = 'button';
    chip.className = 'msg-output-limit';
    // Tapping it opens Flutter's sheet explaining the cap and what to do.
    chip.dataset.action = 'output-limit-click';
    chip.dataset.messageId = messageId;
    chip.innerHTML = ICON.warning;
    const label = document.createElement('span');
    label.textContent = 'Max output tokens reached';
    chip.appendChild(label);
    return chip;
  }

  /* ----- Macro cap warning -----
   * A macro in this reply's prompt asked for more than Glaze allows
   * (`{{space::1000000000}}`, a huge dice roll…) and was clamped or left
   * out. Flutter sends `macroLimitHit`; tapping opens its sheet naming them.
   */
  _createMacroLimitChip(messageId) {
    const chip = document.createElement('button');
    chip.type = 'button';
    chip.className = 'msg-macro-limit';
    chip.dataset.action = 'macro-limit-click';
    chip.dataset.messageId = messageId;
    chip.innerHTML = ICON.warning;
    const label = document.createElement('span');
    label.textContent = 'Macro limit reached';
    chip.appendChild(label);
    return chip;
  }

  /* ----- In-game clock (ledger-stamped, display-only) ----- */
  _createGameTimeBlock(gameTime) {
    const el = document.createElement('div');
    el.className = 'msg-game-time';
    el.textContent = `⏱ ${gameTime}`;
    return el;
  }

  /* ----- Error window ----- */
  _createErrorWindow(m) {
    const win = document.createElement('div');
    win.className = 'error-window';

    const hdr = document.createElement('div');
    hdr.className = 'error-header';

    const label = document.createElement('span');
    label.textContent = 'ERROR';
    hdr.appendChild(label);

    if (m.providerName) {
      const chip = document.createElement('span');
      chip.className = 'error-provider-chip';
      chip.textContent = `${m.providerName} API`;
      hdr.appendChild(chip);
    }

    const copyBtn = document.createElement('button');
    copyBtn.className = 'error-copy-btn';
    copyBtn.dataset.messageId = m.id;
    copyBtn.innerHTML = ICON.copy;
    hdr.appendChild(copyBtn);

    win.appendChild(hdr);

    const content = document.createElement('div');
    content.className = 'error-content';
    const host = this._createContentContainer();
    content.appendChild(host);
    this._writeShadowContent(host, m.text || '', this._isUser(m.role), false, {
      messageId: m.id,
    });
    win.appendChild(content);
    return win;
  }

  /* ----- Image attachment ----- */
  _createImageAttachment(src, hidden) {
    return createImageAttachments(src, hidden, ICON);
  }

  /* Flip an existing attachment between "sent to the model" and "hidden from
   * the model" without rebuilding the bubble. */
  updateImageAttachmentHidden(sectionEl, hidden) {
    if (!sectionEl) return;
    for (const wrap of sectionEl.querySelectorAll('.msg-image-attachment, .msg-file-attachments')) {
      setImageAttachmentHidden(wrap, hidden, ICON);
    }
  }

  /* ----- Typing container ----- */
  /* The label names the phase the generation is actually in — Flutter pushes
   * it through bridge.setGenerationPhase() as the run walks from prompt
   * assembly to streaming. A bubble rendered mid-run (scrollback, re-render)
   * reads the current label off the bridge so it never rewinds to the
   * default. */
  _createTypingContainer() {
    const wrap = document.createElement('div');
    wrap.className = 'typing-container';
    wrap.innerHTML = `
      <svg class="typing-icon" viewBox="0 0 24 24"><path d="M3 17.25V21h3.75L17.81 9.94l-3.75-3.75L3 17.25zM20.71 7.04c.39-.39.39-1.02 0-1.41l-2.34-2.34c-.39-.39-1.02-.39-1.41 0l-1.83 1.83 3.75 3.75 1.83-1.83z"/></svg>
      <span class="typing-text"></span>
    `;
    wrap.querySelector('.typing-text').textContent =
      window.bridge?.generationPhaseText || DEFAULT_TYPING_TEXT;
    return wrap;
  }

  _createGenStat(genTime, tokenCount, clockMargin = '2px', ttftMs = null) {
    const stat = document.createElement('div');
    stat.className = 'gen-stat';
    const hasGen = genTime && genTime !== '0s';
    const hasTokens = tokenCount && tokenCount > 0;
    const tps = hasGen && hasTokens ? computeTps(genTime, tokenCount, ttftMs) : '';
    if (hasGen) stat.appendChild(this._buildGenTime(genTime, clockMargin));
    if (hasTokens) stat.appendChild(this._createTokenCount(tokenCount, hasGen));
    if (tps) stat.appendChild(this._createTps(tps, hasGen || hasTokens));
    return stat;
  }

  /* Clock icon + rolling elapsed-time badge as one fragment. The clock leads
     the gen-stat, so callers insert this at the front rather than append. */
  _buildGenTime(genTime, clockMargin = '2px') {
    const frag = document.createDocumentFragment();
    const clock = document.createElement('span');
    clock.innerHTML = ICON.clock;
    clock.firstChild.style.cssText = `width:12px;height:12px;fill:currentColor;margin-right:${clockMargin};`;
    frag.appendChild(clock.firstChild);
    const gw = document.createElement('span');
    gw.className = 'gen-time-wrapper';
    const rn = new RollingNumber(genTime);
    rn.el.classList.add('gen-time');
    rn.el.classList.add('gen-time-badge');
    gw.rollingNumber = rn;
    gw.appendChild(rn.el);
    frag.appendChild(gw);
    return frag;
  }

  /* Doc icon + `Nt` token count. Built standalone so `updateMessageMeta` can
     put it back into a gen-stat the streaming window stripped it out of. */
  _createTokenCount(tokenCount, hasGen) {
    const tc = document.createElement('div');
    tc.className = 'token-count-inline';
    if (hasGen) tc.style.marginLeft = '6px';
    const doc = document.createElement('span');
    doc.innerHTML = ICON.doc;
    doc.firstChild.style.cssText = 'width:12px;height:12px;fill:currentColor;margin-right:2px;';
    tc.appendChild(doc.firstChild);
    const t = document.createElement('span');
    t.textContent = `${tokenCount}t`;
    tc.appendChild(t);
    return tc;
  }

  /* Make `stat` show `tokenCount`, whether or not it still has the element:
     retext when present, re-create when the streaming window removed it. */
  _reconcileTokenCount(stat, tokenCount, hasGen) {
    if (!stat) return;
    const existing = stat.querySelector('.token-count-inline span:last-child');
    if (existing) {
      existing.textContent = `${tokenCount}t`;
      return;
    }
    const tpsEl = stat.querySelector('.tps-inline');
    const tc = this._createTokenCount(tokenCount, hasGen);
    if (tpsEl) stat.insertBefore(tc, tpsEl);
    else stat.appendChild(tc);
  }

  /* Bolt icon + `N.N t/s` throughput badge. */
  _createTps(tpsText, hasPreceding) {
    const el = document.createElement('div');
    el.className = 'tps-inline';
    if (hasPreceding) el.style.marginLeft = '6px';
    const bolt = document.createElement('span');
    bolt.innerHTML = ICON.bolt;
    bolt.firstChild.style.cssText = 'width:12px;height:12px;fill:currentColor;margin-right:2px;';
    el.appendChild(bolt.firstChild);
    const t = document.createElement('span');
    t.textContent = tpsText;
    el.appendChild(t);
    return el;
  }

  /* Make `stat` show `tpsText`, creating or updating `.tps-inline` in place. */
  _reconcileTps(stat, tpsText, hasPreceding) {
    if (!stat || !tpsText) return;
    const existing = stat.querySelector('.tps-inline');
    if (existing) {
      existing.style.marginLeft = hasPreceding ? '6px' : '';
      const label = existing.querySelector('span:last-child');
      if (label) label.textContent = tpsText;
      return;
    }
    stat.appendChild(this._createTps(tpsText, hasPreceding));
  }

  /* Drops `.tps-inline` from the gen-stat row in `meta`, and the row itself
     when nothing else is left in it. */
  _removeTps(meta) {
    const stat = meta?.querySelector('.gen-stat:not(.msg-index)');
    const tpsEl = stat?.querySelector('.tps-inline');
    if (!tpsEl) return;
    tpsEl.remove();
    if (!stat.firstElementChild) stat.remove();
  }

  /* Same contract for the elapsed-time badge: a gen-stat that was built from
     a token count alone has no clock to retext, so build one. */
  _reconcileGenTime(stat, genTime, clockMargin) {
    if (!stat) return;
    const wrapper = stat.querySelector('.gen-time-wrapper');
    if (wrapper && wrapper.rollingNumber) {
      wrapper.rollingNumber.setValue(genTime);
      return;
    }
    const badge = stat.querySelector('.gen-time-badge');
    if (badge) {
      badge.textContent = genTime;
      return;
    }
    stat.insertBefore(this._buildGenTime(genTime, clockMargin), stat.firstChild);
  }

  /* Drops the clock icon and badge from the gen-stat row in `meta`, and the
     row itself when nothing else is left in it. */
  _removeGenTime(meta) {
    const stat = meta?.querySelector('.gen-stat:not(.msg-index)');
    const wrapper = stat?.querySelector('.gen-time-wrapper');
    if (!wrapper) return;
    const icon = wrapper.previousElementSibling;
    if (icon && icon.tagName.toLowerCase() === 'svg') icon.remove();
    wrapper.remove();
    const tokens = stat.querySelector('.token-count-inline');
    if (tokens) tokens.style.marginLeft = '';
    const tps = stat.querySelector('.tps-inline');
    if (tps && !tokens) tps.style.marginLeft = '';
    if (!stat.firstElementChild) stat.remove();
  }

  /* ----- Bubble meta (inside body) ----- */
  _createBubbleMeta(m) {
    const meta = document.createElement('div');
    meta.className = 'bubble-meta';

    if (m.messageIndex != null) {
      const idx = document.createElement('span');
      idx.className = 'msg-index gen-stat';
      idx.textContent = `#${m.messageIndex + 1}`;
      meta.appendChild(idx);
    }

    const hasGen = m.genTime && m.genTime !== '0s';
    const hasTokens = m.tokens && m.tokens > 0 && !m.isTyping;
    if (hasGen || hasTokens) {
      const stat = this._createGenStat(m.genTime, m.tokens, '2px', m.ttftMs);
      stat.style.marginRight = 'auto';
      meta.appendChild(stat);
    }

    const time = document.createElement('span');
    time.className = 'bubble-time';
    if (!hasGen && !hasTokens) time.style.marginLeft = 'auto';
    if (m.isHidden) {
      const hi = document.createElement('span');
      hi.innerHTML = ICON.hidden;
      hi.firstChild.classList.add('msg-hidden-badge');
      time.appendChild(hi.firstChild);
    }
    if (m.timestamp) {
      time.appendChild(document.createTextNode(this._formatTime(m.timestamp)));
    }
    meta.appendChild(time);

    return meta;
  }

  /* ----- Footer / controls ----- */
  _createFooter(m) {
    const footer = document.createElement('div');
    footer.className = 'msg-footer';

    /* --- Left meta (standard layout shows it; bubble hides via CSS) --- */
    const metaCol = document.createElement('div');
    metaCol.className = 'msg-meta';
    const hasGen = m.genTime && m.genTime !== '0s';
    const hasTokens = m.tokens && m.tokens > 0 && !m.isTyping;
    if (hasGen || hasTokens) {
      const stat = this._createGenStat(m.genTime, m.tokens, '4px', m.ttftMs);
      metaCol.appendChild(stat);
    }
    if (m.isContinuing) metaCol.appendChild(this._createContinuingBadge());
    footer.appendChild(metaCol);

    /* --- Center controls --- */
    const center = document.createElement('div');
    center.className = 'msg-center-controls tavo-action-bar-button-group';

    const isChar = this._roleKey(m.role) === 'char';
    const hasSwipes = isChar && m.swipeTotal && m.swipeTotal > 1;
    const hasAgentSwipes = isChar && m.agentSwipeFinalCount && m.agentSwipeFinalCount > 1;
    const hasGreetings = isChar && m.messageIndex === 0 && m.greetingTotal && m.greetingTotal > 1;
    // `isSendPending` is the window between the user's bubble being painted
    // and its generation being published: nothing streams yet, but the reply
    // is on its way, so this message is not one to offer a re-roll of.
    const showRegen = ((!isChar && m.isLast) || m.isError)
      && !m.isGenerating && !m.isSendPending && !m.isEditing;

    if (hasSwipes) {
      center.appendChild(this._createSwitcher(m.id, m.swipeIndex || 0, m.swipeTotal, 'swipe'));
    } else if (hasGreetings) {
      center.appendChild(this._createSwitcher(m.id, m.greetingIndex || 0, m.greetingTotal, 'greeting'));
    }

    // Nested swipes: blue sub-swipe switcher (final/cleaned/regen-final).
    if (hasAgentSwipes) {
      center.appendChild(this._createSwitcher(m.id, m.agentSwipeIndex || 0, m.agentSwipeTotal, 'agent-swipe'));
    }

    // Rerun cleaner: re-runs POST-cleaner against the final (agentSwipes[0])
    // text and appends a new 'cleaned' sub-swipe. Visible only on the last
    // char message with ≥1 agent swipe (i.e. any message that was generated
    // or has a 'final' swipe). Hidden while generating/editing to avoid
    // overlapping with the streaming bubble or edit controls.
    if (isChar && m.isLast && !m.isGenerating && !m.isEditing &&
        m.agentSwipeTotal && m.agentSwipeTotal >= 1) {
      const rerun = document.createElement('div');
      rerun.className = 'msg-rerun-cleaner tavo-action-bar-button';
      rerun.dataset.action = 'rerun-cleaner';
      rerun.dataset.messageId = m.id;
      rerun.title = 'Re-run cleaner';
      rerun.innerHTML = ICON.rerunCleaner;
      center.appendChild(rerun);
    }

    if (isChar && m.isLast && !m.isGenerating && !m.isEditing) {
      const guided = document.createElement('div');
      guided.className = 'msg-guided-swipe-btn tavo-action-bar-button';
      guided.dataset.action = 'toggle-guided';
      guided.dataset.messageId = m.id;
      guided.title = 'Guided swipe';
      guided.innerHTML = ICON.guided;
      center.appendChild(guided);
    }

    if (showRegen) {
      const regen = document.createElement('div');
      regen.className = 'msg-regenerate tavo-action-bar-button';
      if (hasSwipes || hasGreetings || hasAgentSwipes) regen.classList.add('icon-only');
      regen.dataset.action = 'regenerate';
      regen.dataset.messageId = m.id;
      regen.dataset.mode = 'magic';
      regen.title = 'Regenerate';
      regen.innerHTML = ICON.regen;
      if (!hasSwipes && !hasGreetings && !hasAgentSwipes) {
        const span = document.createElement('span');
        span.textContent = '↻';
        // text label; Flutter side may localize
        span.textContent = 'Regenerate';
        regen.appendChild(span);
      }
      center.appendChild(regen);
    }

    footer.appendChild(center);

    /* --- Right: actions / edit buttons --- */
    if (m.isEditing) {
      footer.appendChild(this._createEditButtons(m.id));
    } else {
      // The translate button sits left of the menu, so both share one cell
      // of the footer grid. It is always built and shown only while
      // translation is on (`.translation-enabled` on the container, see
      // Bridge.setMessageSettings); the section's `translating` /
      // `translated` class picks which glyph it wears.
      const trailing = document.createElement('div');
      trailing.className = 'msg-trailing-actions tavo-action-bar-button-group';
      // Built on streaming and error bubbles too, because the footer is not
      // rebuilt when the run ends; CSS hides it on those until then.
      if (this._roleKey(m.role) !== 'system') {
        const translate = document.createElement('div');
        translate.className = 'msg-translate-btn tavo-action-bar-button';
        translate.dataset.action = 'translate';
        translate.dataset.messageId = m.id;
        translate.title = 'Translate';
        translate.innerHTML = ICON.translate + ICON.showOriginal;
        trailing.appendChild(translate);
      }
      const actions = document.createElement('div');
      actions.className = 'msg-actions-btn tavo-action-bar-button';
      actions.dataset.action = 'open-actions';
      actions.dataset.messageId = m.id;
      actions.innerHTML = ICON.menu;
      trailing.appendChild(actions);
      footer.appendChild(trailing);
    }

    return footer;
  }

  _createSwitcher(messageId, index, total, kind) {
    const wrap = document.createElement('div');
    wrap.className = 'msg-switcher tavo-action-bar-button-group';
    wrap.dataset.kind = kind;
    if (kind === 'agent-swipe') wrap.classList.add('agent-switcher');

    const prev = document.createElement('div');
    prev.className = 'msg-switcher-btn prev tavo-action-bar-button';
    prev.dataset.action = kind === 'greeting' ? 'greeting-prev'
      : kind === 'agent-swipe' ? 'agent-swipe-left' : 'swipe-left';
    prev.dataset.messageId = messageId;
    prev.innerHTML = ICON.swipeLeft;
    wrap.appendChild(prev);

    const count = document.createElement('div');
    count.className = 'msg-switcher-count';
    // Tapping the counter opens a picker over every variation (Flutter sheet).
    count.dataset.action = 'open-variants';
    count.dataset.kind = kind;
    count.dataset.messageId = messageId;
    count.textContent = `${index + 1}/${total}`;
    wrap.appendChild(count);

    const next = document.createElement('div');
    next.className = 'msg-switcher-btn next tavo-action-bar-button';
    next.dataset.action = kind === 'greeting' ? 'greeting-next'
      : kind === 'agent-swipe' ? 'agent-swipe-right' : 'swipe-right';
    next.dataset.messageId = messageId;
    next.innerHTML = ICON.swipeRight;
    wrap.appendChild(next);

    return wrap;
  }

  _createEditButtons(id) {
    const box = document.createElement('div');
    box.className = 'edit-buttons tavo-action-bar-button-group';

    const cancel = document.createElement('div');
    cancel.className = 'edit-btn cancel tavo-action-bar-button';
    cancel.dataset.action = 'edit-cancel';
    cancel.dataset.messageId = id;
    cancel.title = 'Cancel';
    cancel.innerHTML = ICON.cancel;
    box.appendChild(cancel);

    const save = document.createElement('div');
    save.className = 'edit-btn save tavo-action-bar-button';
    save.dataset.action = 'edit-save';
    save.dataset.messageId = id;
    save.title = 'Save';
    save.innerHTML = ICON.save;
    box.appendChild(save);

    return box;
  }

  /* ----- Shadow DOM content host ----- */
  _createContentContainer(roleKey = '', { tavoMessage = true } = {}) {
    const host = document.createElement('div');
    host.className = 'message-content';
    if (roleKey) host.classList.add(roleKey);
    if (tavoMessage) {
      host.classList.add('tavo-message-content', 'tavo-bubble-content-body');
      if (roleKey) host.classList.add(`tavo-${roleKey}-bubble-content`);
    }
    if (!host.shadowRoot) {
      const shadow = host.attachShadow({ mode: 'open' });
      const style = document.createElement('style');
      style.textContent = SHADOW_STYLE;
      shadow.appendChild(style);
      const root = document.createElement('div');
      root.className = 'glaze-message';
      shadow.appendChild(root);
    }
    applyContentStyle(host);
    return host;
  }

  // [isReasoning] marks the split-out `message.reasoning` panel: the same
  // formatter, but image tags there stay text (INV-IG11).
  // [messageId] is passed rather than looked up: a section is built and its
  // content written before it is appended, so a placeholder inside it has no
  // `data-message-id` above it yet and its elapsed clock would have nothing to
  // be keyed on (see renderer/imggen_placeholder.js).
  _writeShadowContent(
    host,
    text,
    isUser,
    isTyping,
    { isReasoning = false, messageId } = {},
  ) {
    writeShadowContent({
      host,
      text,
      isUser,
      isTyping,
      isReasoning,
      messageId,
      formatter: this.formatter,
      searchQuery: this.searchQuery,
      applySearchHighlight: (html) => this._applySearchHighlight(html),
      allowMessageScripts: this.allowMessageScripts,
      allowExternalMedia: this.allowExternalMedia,
    });
  }

  /* ----- Public mutation API ----- */
  updateMessageContent(sectionEl, text, reasoning, isUser, isTyping, animate) {
    if (!sectionEl) return;
    const body = sectionEl.querySelector('.msg-body');
    if (!body) return;

    const isError = sectionEl.classList.contains('error');

    // A typing bubble with nothing in it yet is not a content bubble: it is the
    // pencil and the phase label the run pushes through setGenerationPhase().
    // Reusing the existing content host for it writes an empty shadow root and
    // leaves the bubble blank, which is what swallowed the phase label on
    // regenerate / continue / post-clean runs — those start from a bubble that
    // already has a host, so they never reached the rebuild below.
    const isTypingPlaceholder = isTyping && (!text || !text.trim());

    if (!isError && !animate && !isTypingPlaceholder) {
      // Only reuse the bubble's OWN content host (a direct child of the body).
      // A ':scope >' guard is essential: the error window nests its own
      // `.message-content` (body > .error-window > … > .message-content), so a
      // plain descendant query would match it when swiping error → healthy
      // variation and rewrite the new text *inside* the red error chrome. By
      // scoping to a direct child we get null there and fall through to the
      // full rebuild below, which drops the error window.
      const existingHost = body.querySelector(':scope > .message-content');
      if (existingHost && existingHost.shadowRoot) {
        const glazeMsg = existingHost.shadowRoot.querySelector('.glaze-message');
        if (glazeMsg) {
          this._writeShadowContent(existingHost, text, isUser, isTyping, {
            messageId: sectionEl.dataset.messageId,
          });
          if (reasoning && reasoning.trim()) {
            let reasoningEl = sectionEl.querySelector('.msg-reasoning');
            if (reasoningEl) {
              const rHost = reasoningEl.querySelector('.msg-reasoning-inner .message-content');
              if (rHost) {
                this._writeShadowContent(rHost, reasoning, isUser, isTyping, {
                  isReasoning: true,
                });
              }
            } else {
              reasoningEl = this._createReasoningBlock(reasoning, isUser);
              const contentStack = sectionEl.querySelector('.msg-content-stack');
              contentStack.insertBefore(reasoningEl, contentStack.firstChild);
            }
          } else {
            sectionEl.querySelector('.msg-reasoning')?.remove();
          }
          refreshMessageLayout(sectionEl, { text, reasoning, isTyping });
          return;
        }
      }
    }

    const meta = body.querySelector('.bubble-meta');
    const image = body.querySelector('.msg-image-attachment');
    const fileCards = body.querySelector('.msg-file-attachments');
    body.innerHTML = '';

    if (isTyping && (!text || !text.trim())) {
      body.appendChild(this._createTypingContainer());
    } else if (isError) {
      body.appendChild(this._createErrorWindow({
        id: sectionEl.dataset.messageId,
        text: text,
        role: sectionEl.classList.contains('user') ? 'user' : 'char',
      }));
    } else {
      const host = this._createContentContainer();
      body.appendChild(host);
      this._writeShadowContent(host, text, isUser, false, {
        messageId: sectionEl.dataset.messageId,
      });
    }

    if (image) body.appendChild(image);
    if (fileCards) body.appendChild(fileCards);
    if (meta) body.appendChild(meta);

    /* Reasoning lives inside .msg-content-stack (before .msg-transition-wrapper) */
    let reasoningEl = sectionEl.querySelector('.msg-reasoning');
    if (reasoning && reasoning.trim()) {
      if (!reasoningEl) {
        reasoningEl = this._createReasoningBlock(reasoning, isUser);
        const contentStack = sectionEl.querySelector('.msg-content-stack');
        contentStack.insertBefore(reasoningEl, contentStack.firstChild);
      } else {
        const host = reasoningEl.querySelector('.msg-reasoning-inner .message-content');
        if (host) {
          this._writeShadowContent(host, reasoning, isUser, false, {
            isReasoning: true,
          });
        }
      }
    } else if (reasoningEl) {
      reasoningEl.remove();
    }

    refreshMessageLayout(sectionEl, { text, reasoning, isTyping });

    if (animate) {
      sectionEl.classList.add('swipe-animating');
      const dir = sectionEl.dataset.swipeDirection || 'left';
      sectionEl.style.transform = dir === 'left' ? 'translateX(-30px)' : 'translateX(30px)';
      sectionEl.style.opacity = '0.3';
      requestAnimationFrame(() => {
        sectionEl.style.transition = 'transform 0.2s ease, opacity 0.2s ease';
        sectionEl.style.transform = '';
        sectionEl.style.opacity = '';
        setTimeout(() => {
          sectionEl.classList.remove('swipe-animating');
          sectionEl.style.transition = '';
          delete sectionEl.dataset.swipeDirection;
        }, 220);
      });
    }
  }

  updateMessage(messageId, newText, isUser = false, reasoning = null) {
    const el = document.querySelector(`[data-message-id="${messageId}"]`);
    if (el) {
      this.updateMessageContent(el, newText, reasoning || el.dataset.reasoning || null, isUser, false, false);
    }
  }

  updateMessageMeta(sectionEl, msg) {
    refreshMessageLayout(sectionEl, msg);
    // In-game clock: the ledger stamps the message after the turn, so the
    // element usually appears (or updates) via this live path rather than at
    // initial render.
    const stack = sectionEl.querySelector('.msg-content-stack');
    if (stack) {
      let clock = stack.querySelector('.msg-game-time');
      if (Object.prototype.hasOwnProperty.call(msg, 'gameTime')) {
        if (msg.gameTime) {
          if (!clock) {
            clock = this._createGameTimeBlock(msg.gameTime);
            // The reasoning panel nests its own `.msg-transition-wrapper`, so a
            // plain descendant query matches that one first and insertBefore
            // throws (the node is not a direct child of the stack) whenever a
            // reasoning message is stamped with a clock. Scope to the stack's
            // own body wrapper: the clock belongs between reasoning and body.
            const wrapper = stack.querySelector(':scope > .msg-transition-wrapper');
            stack.insertBefore(clock, wrapper || null);
          } else {
            clock.textContent = `⏱ ${msg.gameTime}`;
          }
        } else {
          clock?.remove();
        }
      }
    }

    if (msg.messageIndex !== undefined && msg.messageIndex !== null) {
      sectionEl.dataset.messageIndex = String(msg.messageIndex);
      const idxStr = `#${msg.messageIndex + 1}`;
      
      const headerName = sectionEl.querySelector('.msg-header .msg-name');
      if (headerName) {
        let idx = headerName.querySelector('.msg-index');
        if (!idx) {
          idx = document.createElement('span');
          idx.className = 'msg-index gen-stat header-idx';
          const label = headerName.querySelector('.msg-name-label');
          if (label && label.nextSibling) {
            headerName.insertBefore(idx, label.nextSibling);
          } else {
            headerName.appendChild(idx);
          }
        }
        idx.textContent = idxStr;
      }
      
      const bubbleMeta = sectionEl.querySelector('.bubble-meta');
      if (bubbleMeta) {
        let idx = bubbleMeta.querySelector('.msg-index');
        if (!idx) {
          idx = document.createElement('span');
          idx.className = 'msg-index gen-stat';
          bubbleMeta.insertBefore(idx, bubbleMeta.firstChild);
        }
        idx.textContent = idxStr;
      }
    }

    const hasGen = msg.genTime && msg.genTime !== '0s';
    const hasTokens = msg.tokens && msg.tokens > 0 && !msg.isTyping;
    const tps = hasGen && hasTokens ? computeTps(msg.genTime, msg.tokens, msg.ttftMs) : '';
    const hasTrigger = (msg.triggeredLorebooks && msg.triggeredLorebooks.length) ||
                       (msg.triggeredMemories && msg.triggeredMemories.length) ||
                       (msg.triggeredRegexes && msg.triggeredRegexes.length);
    const hasMemoryStatus = !!msg.memoryStatus;

    let bubbleMeta = sectionEl.querySelector('.bubble-meta');
    let footerMeta = sectionEl.querySelector('.msg-meta');

    // A full message map (`role` present) that is no longer typing and carries
    // no time has no clock to show. The one left on the row is the live
    // GenTimer's, frozen wherever it last ticked — WebView timers stop while
    // the app is in the background, so a request that failed there left
    // "49.6s" on an error card that had waited two minutes.
    if (msg.role !== undefined && !msg.isTyping && !hasGen) {
      this._removeGenTime(bubbleMeta);
      this._removeGenTime(footerMeta);
    }

    if (hasGen || hasTokens) {
      // `:not(.msg-index)`: the bubble meta's `#N` chip shares the gen-stat
      // class for its styling and comes first, so a bare `.gen-stat` matched
      // it and the reconciled clock and count were written into the chip
      // while the real stat row kept none — the count vanished after a
      // Regenerate in bubble layout (and stayed hidden under Hide message ID).
      let genStatBubble = bubbleMeta?.querySelector('.gen-stat:not(.msg-index)');
      let genStatFooter = footerMeta?.querySelector('.gen-stat:not(.msg-index)');

      if (hasGen) {
        this._reconcileGenTime(genStatBubble, msg.genTime, '2px');
        this._reconcileGenTime(genStatFooter, msg.genTime, '4px');
      }

      if (hasTokens) {
        // Level-reconcile, don't just retext: the streaming window strips
        // `.token-count-inline` out of a gen-stat that survives (the clock
        // keeps `hasGen` true), so after a Continue or Regenerate the element
        // is gone while its parent is not. Updating text in place would then
        // find nothing and the badge would never come back.
        this._reconcileTokenCount(genStatBubble, msg.tokens, hasGen);
        this._reconcileTokenCount(genStatFooter, msg.tokens, hasGen);
      }

      if (tps) {
        this._reconcileTps(genStatBubble, tps, hasGen || hasTokens);
        this._reconcileTps(genStatFooter, tps, hasGen || hasTokens);
      }

      if (!genStatBubble && bubbleMeta && (hasGen || hasTokens)) {
        const stat = this._createGenStat(msg.genTime, msg.tokens, '2px', msg.ttftMs);
        stat.style.marginRight = 'auto';
        bubbleMeta.appendChild(stat);
      }

      if (!genStatFooter && footerMeta && (hasGen || hasTokens)) {
        const stat = this._createGenStat(msg.genTime, msg.tokens, '4px', msg.ttftMs);
        footerMeta.appendChild(stat);
      }
    }

    // Level-reconcile the Continue footer. `role` marks a full message map:
    // partial patches (memory badges, plain content updates) carry no
    // `isContinuing` and must leave the badge exactly as it is.
    if (msg.role !== undefined) {
      // Same contract for the output-token cap warning: it follows the
      // visible variation, so a swipe or a continuation can add or drop it.
      const limitChip = stack?.querySelector(':scope > .msg-output-limit');
      if (msg.outputLimitHit && !limitChip && stack) {
        const footer = stack.querySelector(':scope > .msg-footer');
        stack.insertBefore(
          this._createOutputLimitChip(sectionEl.dataset.messageId),
          footer || null,
        );
      } else if (!msg.outputLimitHit && limitChip) {
        limitChip.remove();
      }
      const macroChip = stack?.querySelector(':scope > .msg-macro-limit');
      if (msg.macroLimitHit && !macroChip && stack) {
        const footer = stack.querySelector(':scope > .msg-footer');
        stack.insertBefore(
          this._createMacroLimitChip(sectionEl.dataset.messageId),
          footer || null,
        );
      } else if (!msg.macroLimitHit && macroChip) {
        macroChip.remove();
      }

      const existing = sectionEl.querySelector('.msg-continuing');
      if (msg.isContinuing && !existing) {
        if (footerMeta) footerMeta.appendChild(this._createContinuingBadge());
      } else if (!msg.isContinuing && existing) {
        existing.remove();
      }
    }

    if (!hasTokens) {
      // The current swipe has no token count (e.g. it is still streaming) —
      // drop any stale count left over from a sibling variation so the old
      // value isn't shown during the generation animation.
      sectionEl.querySelectorAll('.token-count-inline').forEach((el) => el.remove());
    }

    if (
      !tps &&
      !msg.isTyping &&
      (msg.role !== undefined || msg.genTime !== undefined || msg.tokens !== undefined)
    ) {
      this._removeTps(bubbleMeta);
      this._removeTps(footerMeta);
    }

    if (hasTrigger) {
      const nameEl = sectionEl.querySelector('.msg-name');
      if (nameEl) {
        let trig = nameEl.querySelector('.msg-lb-trigger-menu');
        if (!trig) {
          trig = document.createElement('div');
          trig.className = 'msg-lb-trigger-menu';
          trig.dataset.action = 'inject-click';
          trig.dataset.messageId = msg.id;
          trig.innerHTML = ICON.lbTrigger;
          nameEl.appendChild(trig);
        }
      }
    } else {
      // The current swipe triggered no entries — drop any stale button left
      // over from a sibling variation that did (per-swipe triggered entries).
      sectionEl.querySelector('.msg-lb-trigger-menu')?.remove();
    }

    if (hasMemoryStatus) {
      const nameEl = sectionEl.querySelector('.msg-name');
      if (nameEl) {
        let badge = nameEl.querySelector('.msg-memory-badge');
        if (!badge) {
          badge = document.createElement('button');
          badge.type = 'button';
          badge.className = 'msg-memory-badge';
          badge.dataset.action = 'memory-click';
          badge.dataset.messageId = msg.id;
          nameEl.appendChild(badge);
        }
        const cls = this._memoryStatusClass(msg.memoryStatus);
        badge.className = `msg-memory-badge ${cls}`;
        badge.textContent = msg.memoryStatus;
      }
    } else {
      sectionEl.querySelector('.msg-memory-badge')?.remove();
    }

    if (msg.isHidden !== undefined) {
      // Place the crossed-out-eye badge to the left of the time, matching the
      // initial render (_createHeader / _createBubbleMeta).
      sectionEl.querySelectorAll('.msg-time, .bubble-time').forEach((timeEl) => {
        let hi = timeEl.querySelector('.msg-hidden-badge');
        if (msg.isHidden) {
          if (!hi) {
            const eye = document.createElement('span');
            eye.innerHTML = ICON.hidden;
            hi = eye.firstChild;
            hi.classList.add('msg-hidden-badge');
            hi.dataset.action = 'toggle-hidden';
            hi.dataset.messageId = msg.id;
            timeEl.insertBefore(hi, timeEl.firstChild);
          }
        } else if (hi) {
          hi.remove();
        }
      });
    }
  }

  /* ----- Helpers ----- */
  _roleKey(role) { return roleKey(role); }
  _isUser(role) { return isUserRole(role); }

  _currentLayout() {
    const c = document.getElementById('chat-container');
    if (!c) return 'default';
    for (const cls of c.classList) {
      if (cls.startsWith('layout-')) return cls.slice(7);
    }
    return 'default';
  }

  _memoryStatusClass(status) { return memoryStatusClass(status); }
  _getDefaultName(role) { return defaultName(role); }
  _formatTime(timestamp) { return formatTime(timestamp); }
  _formatDate(timestamp) { return formatDate(timestamp); }
  _formatDateDisplay(dateStr) { return formatDateDisplay(dateStr); }

  _createDateSeparator(dateStr) {
    const el = document.createElement('div');
    el.className = 'date-separator';
    el.dataset.dateSeparator = dateStr;
    el.innerHTML = `<div class="date-separator-line"></div><span class="date-separator-label">${this._formatDateDisplay(dateStr)}</span><div class="date-separator-line"></div>`;
    return el;
  }

  /// The rule the first in-prompt message wears. Built like a date separator
  /// so the two read as the same kind of divider, and public because the bridge
  /// stamps it onto an already-rendered row when the boundary moves.
  /// `after` draws it under the message, for a prompt that kept no chat.
  createContextLimitMarker(after = false) {
    const el = document.createElement('div');
    el.className = after ? 'context-limit-marker after' : 'context-limit-marker';
    el.innerHTML = `<div class="date-separator-line"></div><span class="date-separator-label">Context limit</span><div class="date-separator-line"></div>`;
    return el;
  }

  _createOriginSeparator(data) {
    const el = document.createElement('div');
    el.className = 'date-separator origin-separator';
    // Stable id so the virtual list keys it as `__date_origin` (see the bridge
    // controller) — it is kept/pruned distinctly from date separators.
    el.dataset.dateSeparator = 'origin';
    const label = this._formatOriginLabel(data.separatorKind, data.timestamp);
    el.innerHTML = `<div class="date-separator-line"></div><span class="date-separator-label">${label}</span><div class="date-separator-line"></div>`;
    return el;
  }

  _formatOriginLabel(kind, timestamp) {
    const verb = kind === 'branched' ? 'Branched on' : 'Created on';
    if (!timestamp) return verb;
    const d = new Date(timestamp);
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    const hh = String(d.getHours()).padStart(2, '0');
    const mm = String(d.getMinutes()).padStart(2, '0');
    return `${verb} ${hh}:${mm}, ${months[d.getMonth()]} ${d.getDate()}, ${d.getFullYear()}`;
  }

  resetDateTracking() { this._lastTimestamps = { date: null, idx: -1 }; }

  /**
   * Re-writes every message body (and reasoning block) from the raw text kept
   * on the section's dataset. Used when `allowMessageScripts` or
   * `allowExternalMedia` flips, so the messages already on screen pick up the
   * new policy instead of waiting for the next content update.
   */
  rerenderMessageBodies() {
    // `virtualList.items` also covers messages the list has not mounted, so a
    // scroll back up does not reveal content rendered under the old policy.
    const items = (window.bridge && window.bridge.virtualList)
      ? window.bridge.virtualList.items.map(it => it.el)
      : document.querySelectorAll('.message-section');

    items.forEach(section => {
      if (!section) return;
      const isUser = section.classList.contains('user');

      const reasoningHost = section.querySelector('.msg-reasoning-inner .message-content');
      if (reasoningHost) {
        this._writeShadowContent(
          reasoningHost,
          section.dataset.reasoning || '',
          isUser,
          false,
          { isReasoning: true },
        );
      }

      const bodyHost = section.querySelector('.msg-body .message-content');
      if (bodyHost) {
        this._writeShadowContent(
          bodyHost,
          section.dataset.rawText || '',
          isUser,
          false,
          { messageId: section.dataset.messageId },
        );
      }
    });
  }

  _applySearchHighlight(html, globalState) {
    if (!this.searchQuery) return html;
    const escapedQuery = this.searchQuery.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
    const regex = new RegExp(`(${escapedQuery})(?![^<]*>)`, 'gi');
    return html.replace(regex, (match) => {
      let isActive = false;
      if (globalState) {
        isActive = globalState.matchIndex === this.activeSearchIndex;
        this.searchMatches.push(globalState.matchIndex);
        globalState.matchIndex++;
      }
      return `<span class="search-highlight-text${isActive ? ' active-search-match' : ''}">${match}</span>`;
    });
  }

  // `scroll` brings the active match into view. A refresh pass (the messages
  // changed under an open search) passes false: it only has to re-number the
  // highlights, and scrolling would yank the reader away from the message they
  // just edited.
  setSearch(query, activeIndex = -1, scroll = true, _retried = false) {
    // Nothing highlighted and nothing to highlight: skip the full re-render.
    // This is the common path when a chat opens without an active search.
    if (!query && !this.searchQuery) {
      this.searchQuery = query;
      this.activeSearchIndex = -1;
      this.searchMatches = [];
      this.searchTotal = 0;
      return;
    }

    // Walking the hits with the prev/next arrows changes exactly one thing
    // about the page: which highlight is the active one. The full pass below
    // re-formats and re-writes the shadow body of *every message in the chat*
    // to arrive at that — hundreds of milliseconds on a long chat, once per
    // press, while the presses arrive faster than the passes finish. That is
    // what made the arrows feel dead and the list feel unable to reach the
    // hit. Move the class instead, and let the scroll be the only work.
    if (query && query === this.searchQuery && !_retried &&
        this._moveActiveMatch(activeIndex, scroll)) {
      return;
    }

    this.searchQuery = query;
    this.activeSearchIndex = activeIndex;
    this.searchMatches = [];
    const globalState = { matchIndex: 0 };

    // Every message, not just the ones the virtual list currently mounts —
    // `items` keeps the (possibly detached) element of each message, so match
    // indices stay aligned with the ones Flutter counted over the raw text.
    const items = (window.bridge && window.bridge.virtualList)
      ? window.bridge.virtualList.items.map(it => it.el)
      : document.querySelectorAll('.message-section');

    items.forEach(section => {
      if (!section) return;
      const isUser = section.classList.contains('user');
      
      const processHost = (host, rawText, isReasoning = false) => {
        if (host && host.shadowRoot) {
          const root = host.shadowRoot.querySelector('.glaze-message');
          if (root) {
            const formatted = this.formatter.format(rawText, isUser, isReasoning);
            const highlighted = this._applySearchHighlight(formatted, globalState);
            // Same policy as a normal render (see writeShadowContent), so a
            // search pass renders the message exactly like the pass before it:
            // the scripts it keeps are dropped right after, unexecuted.
            root.innerHTML = sanitizeMessageHtml(highlighted, {
              allowScripts: this.allowMessageScripts,
              allowExternalMedia: this.allowExternalMedia,
            });
            root.querySelectorAll('script').forEach(script => script.remove());
            // The rewrite dropped the re-keyed `:target` rules with the rest
            // of the body; put them back so a search pass cannot leave a
            // card's toggles dead (see renderer/target_toggle.js).
            rewriteTargetSelectors(root);
            // The rewrite dropped the placeholders' shadow roots with the rest
            // of the body; re-isolate so a search pass cannot expose them to
            // the message stylesheet.
            isolateImgGenPlaceholders(root, section.dataset.messageId);
            // The rewrite dropped the CSS report with the rest of the body;
            // put it back so searching does not hide a broken stylesheet.
            if (!window.bridge?.isGenerating) reportCssErrors(root);
          }
        }
      };

      const reasoningHost = section.querySelector('.msg-reasoning-inner .message-content');
      if (reasoningHost) {
        processHost(reasoningHost, section.dataset.reasoning || '', true);
      }

      const bodyHost = section.querySelector('.msg-body .message-content');
      if (bodyHost) {
        processHost(bodyHost, section.dataset.rawText || '');
      }
    });

    const total = globalState.matchIndex;
    this.searchTotal = total;

    // Flutter counts matches over the raw message text while this pass counts
    // them over the formatted HTML, so the two can drift apart (markdown
    // syntax, display regexes). Rather than leaving the arrows dead when the
    // requested index overshoots, clamp into range and re-run once.
    if (!_retried && activeIndex >= total && total > 0) {
      this.setSearch(query, total - 1, scroll, true);
      return;
    }

    if (!scroll) return;

    // Same reveal the arrows use — this pass just rebuilt the highlights, so
    // the nodes it numbered are the ones in the page right now.
    if (this.activeSearchIndex >= 0 && this._moveActiveMatch(this.activeSearchIndex, true)) {
      return;
    }
    // The numbering found nothing to reveal at that index. A highlight may
    // still be marked active in the page from an earlier pass; take that.
    this._scrollToActiveMatch();
  }

  /* The sections the highlight numbering runs over: every message, not only
   * the ones the virtual list currently mounts. `items` keeps the (possibly
   * detached) element of each message, and a detached element keeps its shadow
   * root — so a match in an unmounted message is still countable and still
   * findable. */
  _searchSections() {
    return (window.bridge && window.bridge.virtualList)
      ? window.bridge.virtualList.items.map(it => it.el)
      : Array.from(document.querySelectorAll('.message-section'));
  }

  /* The highlight nodes in the numbering the last pass gave them: message
   * order, reasoning before body, document order within each. Re-collected on
   * demand rather than cached — a message re-render (an edit, a swipe, a
   * scrollback batch) replaces the nodes, and a handful of querySelectorAll
   * calls over shadow roots is nothing next to re-formatting the chat. */
  _collectSearchHighlights() {
    const found = [];
    for (const section of this._searchSections()) {
      if (!section) continue;
      const hosts = [
        section.querySelector('.msg-reasoning-inner .message-content'),
        section.querySelector('.msg-body .message-content'),
      ];
      for (const host of hosts) {
        const root = host && host.shadowRoot &&
          host.shadowRoot.querySelector('.glaze-message');
        if (!root) continue;
        for (const node of root.querySelectorAll('.search-highlight-text')) {
          found.push({ node, section });
        }
      }
    }
    return found;
  }

  /* Moves the active highlight without re-rendering anything. Returns false
   * when the highlights in the DOM are not the set the last pass numbered —
   * a message was re-rendered with a different number of hits, say — which is
   * the caller's cue to run the full pass instead of moving a class onto the
   * wrong word. */
  _moveActiveMatch(activeIndex, scroll) {
    if (activeIndex < 0) return false;
    const found = this._collectSearchHighlights();
    if (found.length === 0 || found.length !== this.searchTotal) return false;

    // Flutter numbers matches over the raw text and can overshoot what the
    // formatted HTML holds; clamp rather than leaving the arrow dead.
    const index = Math.min(activeIndex, found.length - 1);
    this.activeSearchIndex = index;
    found.forEach((m, i) => m.node.classList.toggle('active-search-match', i === index));
    if (scroll) this._revealMatch(found[index]);
    return true;
  }

  /* Brings one hit into view — through the virtual list, in one move.
   *
   * The match may live in a message the list has not mounted at all, so the row
   * has to be rendered before anything about it can be measured; and its height
   * is not final until images and fonts have landed, so where the hit sits
   * inside it keeps moving for a few hundred milliseconds after that. Handing
   * the node itself to the jump lets every correction pass aim at the word
   * rather than at the middle of the message — and keeps the list the only
   * thing writing scrollTop, which is what a second, independent scroll used to
   * fight. */
  _revealMatch(match) {
    if (!match || !match.node) return;
    const vl = window.bridge && window.bridge.virtualList;
    const section = match.section;
    const id = section && (section.dataset.messageId || section.dataset.vlId);
    const known = vl && id && typeof vl.scrollToMessage === 'function' &&
      (typeof vl.hasMessage !== 'function' || vl.hasMessage(id));
    if (!known) {
      this._alignHighlight(match.node);
      return;
    }
    vl.scrollToMessage(id, false, { fineTarget: match.node });
  }

  /* Centres the highlight itself, measured live against the scroll container.
   *
   * Not `scrollIntoView`: the node sits in a shadow root inside a virtualised
   * row, and its smooth animation runs against the list's own scrolling — the
   * two used to fight, which is how a hit ended up landing anywhere but on the
   * match. A measured delta on the container is a single, final move. */
  _alignHighlight(node) {
    const vl = window.bridge && window.bridge.virtualList;
    const container = (vl && vl.container) || document.getElementById('chat-container');
    if (!container || !node || !node.isConnected) return;
    const apply = () => {
      const rect = node.getBoundingClientRect();
      // No box to aim at (a hit inside a collapsed reasoning block, say): the
      // row is already centred, which is as close as this gets.
      if (rect.height === 0) return;
      const cRect = container.getBoundingClientRect();
      const delta = (rect.top - cRect.top) - (cRect.height / 2) + (rect.height / 2);
      if (Math.abs(delta) < 2) return;
      container.scrollTop = Math.max(0, container.scrollTop + delta);
    };
    // Claim the scroll for the duration: the list must read these as its own
    // moves, not as the reader scrolling away. Never while a jump of the list's
    // own is in flight, though — that one owns the flag, and handing it back
    // early would let the rest of its corrections read as the reader scrolling.
    const claimed = !!vl && !vl._settleActive;
    if (claimed) vl.isProgrammaticScrolling = true;
    apply();
    clearTimeout(this._matchAlignTimer);
    // One late correction — the row's own height can still be settling
    // (images, fonts) after the list reports it landed.
    this._matchAlignTimer = setTimeout(() => {
      apply();
      if (claimed) {
        vl.isProgrammaticScrolling = false;
        vl._lastScrollTop = container.scrollTop;
      }
    }, 120);
  }

  _scrollToActiveMatch() {
    const hosts = document.querySelectorAll('.message-content');
    for (const host of hosts) {
      if (!host.shadowRoot) continue;
      const active = host.shadowRoot.querySelector('.search-highlight-text.active-search-match');
      if (!active) continue;
      this._revealMatch({ node: active, section: host.closest('.message-section') });
      return;
    }
  }

  scrollToSearchMatch(index) { this.setSearch(this.searchQuery, index); }

  animateRemoveSection(el, onDone) {
    if (!el) { onDone?.(); return; }
    if (el.classList.contains('native-lite')) { onDone?.(); return; }
    const h = el.offsetHeight;
    el.style.overflow = 'hidden';
    el.style.pointerEvents = 'none';
    el.style.transition = 'opacity 0.18s ease, transform 0.18s ease';
    el.style.opacity = '0';
    el.style.transform = 'translateY(-8px)';
    setTimeout(() => {
      el.style.transition = 'max-height 0.14s ease, padding-top 0.14s ease, padding-bottom 0.14s ease, margin-top 0.14s ease, margin-bottom 0.14s ease';
      el.style.maxHeight = h + 'px';
      requestAnimationFrame(() => requestAnimationFrame(() => {
        el.style.maxHeight = '0';
        el.style.paddingTop = '0';
        el.style.paddingBottom = '0';
        el.style.marginTop = '0';
        el.style.marginBottom = '0';
      }));
      setTimeout(() => onDone?.(), 150);
    }, 190);
  }
}
