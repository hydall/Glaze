/* Isolates the "generating image" placeholder from message CSS.
 *
 * A message body is authored content: cards ship their own `<style>` blocks,
 * and those rules land in the same shadow root as everything the formatter
 * renders. A card that styles `div`, `button` or `*` therefore restyles the
 * loading placeholder too — and because a card's rules can carry `!important`,
 * no amount of specificity in `SHADOW_STYLE` wins that fight. The placeholder
 * is app chrome, not part of the reply, so it must look the same in every chat.
 *
 * The fix is a boundary rather than a specificity war: each `.imggen-loading`
 * becomes a shadow host of its own and its content moves inside, where message
 * rules cannot reach. Two leaks are closed by hand:
 *
 *  - the host element itself still lives in the message tree, so the geometry
 *    that keeps the block visible is pinned as inline `!important` (inline
 *    `!important` outranks a stylesheet's);
 *  - inherited properties (font, colour, spacing) cross a shadow boundary, so
 *    the wrapper inside starts from `all: initial` and sets its own.
 *
 * The shadow root is open, which is what keeps the rest of the WebView working
 * unchanged: click dispatch already walks `composedPath()` (it pierces shadow
 * boundaries), and `ImgGenTimer` descends into the nested root for its ticker.
 */

/** Styles for the placeholder's own shadow tree. Message CSS cannot reach it. */
const PLACEHOLDER_CSS = `
  :host { display: block; }
  .imggen-root {
    /* Cuts every inherited property off at the boundary, so a card's
       font-size / color / letter-spacing stops here. Custom properties are
       exempt from \`all\`, which is what lets the pinned theme colour below
       still reach in. */
    all: initial;
    display: block;
    position: relative;
    box-sizing: border-box;
    width: 100%;
    min-height: 120px;
    border-radius: 12px;
    overflow: hidden;
    font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, 'Helvetica Neue', Arial, sans-serif;
    font-size: 14px;
    line-height: 1.4;
    color: var(--imggen-fg, #e0e0e0);
    text-align: left;
    -webkit-user-select: none;
    user-select: none;
  }
  /* Grey on grey rather than a white sheen: the same shimmer has to read on a
     light theme and a dark one, and the block no longer inherits either. */
  .imggen-surface {
    position: absolute;
    inset: 0;
    z-index: 0;
    border-radius: inherit;
    background-color: rgba(128, 128, 128, 0.12);
    background-image: linear-gradient(90deg,
      rgba(128, 128, 128, 0.00) 25%,
      rgba(128, 128, 128, 0.16) 50%,
      rgba(128, 128, 128, 0.00) 75%);
    background-size: 200% 100%;
    animation: imggen-shimmer 1.5s infinite linear;
    pointer-events: none;
  }
  .imggen-head {
    position: relative;
    z-index: 1;
    display: flex;
    align-items: baseline;
    gap: 6px;
    padding: 12px 44px 0 12px;
  }
  .imggen-loading-hint,
  .imggen-queued-hint,
  .imggen-stalled-hint {
    font-size: 14px;
    font-weight: 600;
    opacity: 0.9;
  }
  .imggen-loading-timer {
    font-size: 14px;
    font-weight: 600;
    opacity: 0.65;
    font-variant-numeric: tabular-nums;
  }
  /* Queued: the reply is still streaming, or post-gen has not reached the
     image stage yet, so nothing is generating (INV-IG1). Neither an elapsed
     time nor a Stop button means anything here — the timer would count a wait
     that is not the generation's, and the button would cancel a token that
     does not exist yet. */
  .imggen-queued-hint { display: none; }
  :host(.imggen-queued) .imggen-loading-hint,
  :host(.imggen-queued) .imggen-loading-timer,
  :host(.imggen-queued) .imggen-stop-btn { display: none; }
  :host(.imggen-queued) .imggen-queued-hint { display: inline; }
  /* Stalled: queued, but the chat is idle, so nothing will ever draw it. */
  .imggen-stalled-hint, .imggen-generate-btn { display: none; }
  :host(.imggen-stalled) .imggen-queued-hint { display: none; }
  :host(.imggen-stalled) .imggen-stalled-hint { display: inline; }
  :host(.imggen-stalled) .imggen-surface { animation: none; }
  :host(.imggen-stalled) .imggen-head { padding-right: 116px; }
  :host(.imggen-stalled) .imggen-generate-btn {
    position: absolute;
    top: 8px;
    right: 8px;
    z-index: 2;
    display: block;
    height: 28px;
    margin: 0;
    padding: 0 12px;
    border: 1px solid rgba(128, 128, 128, 0.4);
    border-radius: 14px;
    background: rgba(128, 128, 128, 0.2);
    color: inherit;
    font: inherit;
    font-size: 12px;
    font-weight: 600;
    cursor: pointer;
  }
  .imggen-generate-btn:active { background: rgba(128, 128, 128, 0.4); }
  .imggen-stop-btn {
    position: absolute;
    top: 8px;
    right: 8px;
    z-index: 2;
    width: 26px;
    height: 26px;
    margin: 0;
    padding: 0;
    border: none;
    border-radius: 50%;
    background: rgba(0, 0, 0, 0.55);
    color: #fff;
    cursor: pointer;
    display: flex;
    align-items: center;
    justify-content: center;
  }
  .imggen-stop-btn:active { background: rgba(0, 0, 0, 0.8); }
  .imggen-stop-btn svg {
    width: 14px;
    height: 14px;
    fill: currentColor;
    pointer-events: none;
  }
  .imggen-loading-prompt {
    position: absolute;
    z-index: 1;
    bottom: 10px;
    left: 10px;
    right: 10px;
    font-size: 11px;
    line-height: 1.4;
    opacity: 0.6;
    max-height: 2.8em;
    overflow: hidden;
    transition: max-height 0.25s ease;
    word-break: break-word;
  }
  /* Tapping the block opens the full prompt; the class lands on the host. */
  :host(.expanded) .imggen-loading-prompt {
    top: 44px;
    max-height: calc(100% - 54px);
    overflow-y: auto;
  }
  @keyframes imggen-shimmer {
    0% { background-position: 100% 0; }
    100% { background-position: -100% 0; }
  }
`;

/* Geometry pinned on the host, where message rules still apply. Inline
 * `!important` is the one declaration a message stylesheet cannot outrank, so
 * these are the properties a card must not be able to take away: the ones that
 * would hide the block outright, and the box the shadow tree is laid out in.
 * Painting is left to `.imggen-surface` inside, hence the transparent host. */
const HOST_STYLE = [
  ['display', 'block'],
  ['position', 'relative'],
  ['box-sizing', 'border-box'],
  ['inset', 'auto'],
  ['width', 'auto'],
  ['max-width', '100%'],
  ['height', 'auto'],
  ['min-height', '120px'],
  ['max-height', 'none'],
  ['margin', '8px 0'],
  ['padding', '0'],
  ['border', '0'],
  ['border-radius', '12px'],
  ['overflow', 'hidden'],
  ['background', 'transparent'],
  ['box-shadow', 'none'],
  ['animation', 'none'],
  ['transform', 'none'],
  ['filter', 'none'],
  ['clip-path', 'none'],
  ['mix-blend-mode', 'normal'],
  ['float', 'none'],
  ['opacity', '1'],
  ['visibility', 'visible'],
  ['pointer-events', 'auto'],
  ['cursor', 'pointer'],
];

/* The one thing that *should* reach in: the app's own text colour, so the
 * placeholder reads on a light theme as well as a dark one. Custom properties
 * survive `all: initial`, and pinning the value the app set on the document
 * keeps a card from redefining it out from under the block. */
const THEME_VARIABLE = '--text-color';
const PINNED_FOREGROUND = '--imggen-fg';

/** Children that belong on the placeholder's header row, in that order. */
const HEAD_CLASSES = [
  'imggen-loading-hint',
  'imggen-queued-hint',
  'imggen-stalled-hint',
  'imggen-loading-timer',
];

/** Marks a block that is waiting its turn rather than generating. */
const QUEUED_CLASS = 'imggen-queued';

/** Marks a queued block that nothing is going to draw. */
const STALLED_CLASS = 'imggen-stalled';

/* How long the chat has to stay idle before a queued block counts as stalled.
 * Between the end of a reply and the start of the image stage every flag is
 * down for a moment, and a working block must not flash a retry button there. */
const STALL_GRACE_MS = 3000;

/* Elapsed-clock starts, keyed `<messageId>#<imgIndex>`.
 *
 * The clock belongs to the *generation*, not to the DOM node showing it. Every
 * render replaces the message body wholesale (`root.innerHTML = …`), so the
 * placeholder is a new element each time and anything stored on it is lost;
 * and the formatter memoizes its output on the message text, so the
 * `data-start` baked into the HTML is whatever the first render of that text
 * happened to stamp. Neither of those is the generation.
 *
 * Holding the start here instead means a re-render finds the clock it left
 * running — a new message arriving mid-generation used to send it back to
 * 0.0s — while a genuinely new attempt starts from zero, because the entry is
 * dropped as soon as the block stops being pending. */
const clockStarts = new Map();

/* The id of the message [node] belongs to, crossing shadow boundaries.
 *
 * Only a fallback. A section is built and its content written *before* it is
 * appended, so during the first render of a message there is no
 * `data-message-id` above the placeholder to find — which is why every caller
 * that knows the id passes it in. */
function messageIdOf(node) {
  let current = node;
  while (current) {
    if (current.nodeType === 1 && current.dataset && current.dataset.messageId) {
      return current.dataset.messageId;
    }
    // A ShadowRoot has no parentNode; its `host` is the way out.
    current = current.parentNode || current.host || null;
  }
  return '';
}

/** Which generation a placeholder's clock belongs to. */
function clockKey(block, messageId) {
  const index = (block.dataset && block.dataset.imgIndex) || '';
  return `${messageId || messageIdOf(block)}#${index}`;
}

/**
 * Whether a pending block is waiting rather than generating.
 *
 * `isGeneratingImage` is the image stage, and that stage is the only thing
 * that ever generates from an `[IMG:GEN…]` tag: `ImageGenProcessor` raises the
 * flag before it dispatches the first block of a message and drops it after
 * the last, on the pipeline path and on every manual retry alike. So the block
 * is live exactly while the flag is up — and queued for the whole reply
 * stream, the post-gen work before the image stage (with Studio on the cleaner
 * runs first and takes seconds), and any block simply left pending.
 *
 * Reading one flag rather than inferring from `isGenerating` also means there
 * is no window between the stream ending and post-gen taking its hold where a
 * block would flicker into a running state it is not in.
 */
function isQueued() {
  const bridge = window.bridge;
  if (!bridge) return false;
  return !bridge.isGeneratingImage;
}

/**
 * Re-reads the generation flags and restamps the placeholders on screen.
 *
 * Called by the bridge whenever a flag changes, because the transition can
 * happen with no re-render at all: the reply's last chunk is already painted
 * when the stream ends. The restamp matters as much as the class — `data-start`
 * was written when the block was *rendered*, so a block that waited out a long
 * reply would otherwise jump straight to "48.2s" the moment it goes live.
 */
export function refreshImgGenPlaceholderState() {
  const queued = isQueued();
  for (const host of document.querySelectorAll('.message-content')) {
    const root = host.shadowRoot;
    if (!root) continue;
    for (const block of root.querySelectorAll('.imggen-loading')) {
      const wasQueued = block.classList.contains(QUEUED_CLASS);
      if (wasQueued === queued) continue;
      block.classList.toggle(QUEUED_CLASS, queued);
      if (!queued) restartTimer(block);
    }
  }
}

/** Whether the chat is doing nothing that could still draw a pending block. */
function isChatIdle() {
  const bridge = window.bridge;
  return !!bridge && !bridge.isGenerating && !bridge.isPostGenRunning &&
    !bridge.isSendPending && !bridge.isGeneratingImage;
}

let stallTimer = null;

/**
 * Re-evaluates which queued blocks are stalled. Called when a generation flag
 * changes and when a placeholder is rendered. Work starting takes the mark off
 * at once; an idle chat puts it on only after STALL_GRACE_MS.
 */
export function refreshImgGenStalledState() {
  if (stallTimer !== null) {
    clearTimeout(stallTimer);
    stallTimer = null;
  }
  const idle = isChatIdle();
  let unmarked = false;
  forEachPlaceholder((block) => {
    if (!idle) block.classList.remove(STALLED_CLASS);
    else if (!block.classList.contains(STALLED_CLASS)) unmarked = true;
  });
  if (!unmarked) return;
  stallTimer = setTimeout(() => {
    stallTimer = null;
    if (!isChatIdle()) return;
    forEachPlaceholder((block) => block.classList.add(STALLED_CLASS));
  }, STALL_GRACE_MS);
}

function forEachPlaceholder(visit) {
  for (const host of document.querySelectorAll('.message-content')) {
    const root = host.shadowRoot;
    if (!root) continue;
    root.querySelectorAll('.imggen-loading').forEach(visit);
  }
}

/** Starts the elapsed clock from now, so it measures the generation itself. */
function restartTimer(block) {
  stampTimer(block, recordClockStart(clockKey(block), Date.now()));
}

/** Picks up a clock already running for this generation, or starts one. */
function resumeTimer(block, messageId) {
  const key = clockKey(block, messageId);
  const running = clockStarts.get(key);
  stampTimer(block, running == null
    ? recordClockStart(key, Date.now())
    : running);
}

function recordClockStart(key, at) {
  clockStarts.set(key, at);
  return at;
}

/** Writes [start] onto the placeholder's timer and paints the reading now. */
function stampTimer(block, start) {
  const root = block.shadowRoot || block;
  const timer = root.querySelector('.imggen-loading-timer');
  if (!timer) return;
  timer.dataset.start = String(start);
  timer.textContent = `${((Date.now() - start) / 1000).toFixed(1)}s`;
}

/* Forgets the clocks of generations that are over.
 *
 * A key survives only while its placeholder is still on screen: once the
 * picture lands, or the attempt fails, the block is gone and the next attempt
 * has to start from zero — which is the whole point of a retry.
 *
 * Only messages that are currently mounted are considered. A row the virtual
 * window unmounted has not finished generating, it has scrolled out of the
 * window, and it must find its clock again when it comes back. */
function pruneClocks() {
  if (clockStarts.size === 0) return;
  const live = new Set();
  const mounted = new Set();
  for (const host of document.querySelectorAll('.message-content')) {
    mounted.add(messageIdOf(host));
    const root = host.shadowRoot;
    if (!root) continue;
    for (const block of root.querySelectorAll('.imggen-loading')) {
      live.add(clockKey(block));
    }
  }
  for (const key of Array.from(clockStarts.keys())) {
    const messageId = key.slice(0, key.lastIndexOf('#'));
    if (!mounted.has(messageId)) continue;
    if (!live.has(key)) clockStarts.delete(key);
  }
}

/**
 * Moves every `.imggen-loading` placeholder under [root] into a shadow root of
 * its own. Idempotent: a placeholder that already has one is left alone, so
 * calling this after every render costs one query on an unchanged message.
 */
export function isolateImgGenPlaceholders(root, messageId) {
  if (!root || !root.querySelectorAll) return;
  let added = false;
  for (const host of root.querySelectorAll('.imggen-loading')) {
    if (host.shadowRoot) continue;
    added = true;
    try {
      isolateOne(host, messageId);
    } catch (_) {
      // attachShadow refuses a host that already has one, and older engines
      // may refuse it outright. The block then renders from SHADOW_STYLE's
      // fallback rules — plainer, but never missing.
    }
  }
  // The section is not attached yet, so the check has to wait for the frame it
  // appears in.
  if (added) setTimeout(refreshImgGenStalledState, 0);
  // Next frame, not now: this runs while the section being rendered is still
  // detached, so the document still shows the message as it was a moment ago.
  // A block that just finished is live in that tree and dead in the new one.
  schedulePrune();
}

/* Coalesces the prune to one pass per frame.
 *
 * A render writes every mounted message, so an un-coalesced prune would sweep
 * the whole list once per message; and it has to run after the new sections
 * are attached, which is the frame after this one. */
let prunePending = false;
function schedulePrune() {
  if (prunePending || clockStarts.size === 0) return;
  prunePending = true;
  const run = () => {
    prunePending = false;
    pruneClocks();
  };
  if (typeof requestAnimationFrame === 'function') {
    requestAnimationFrame(run);
  } else {
    Promise.resolve().then(run);
  }
}

function isolateOne(host, messageId) {
  const shadow = host.attachShadow({ mode: 'open' });

  const wrapper = host.ownerDocument.createElement('div');
  wrapper.className = 'imggen-root';

  const surface = host.ownerDocument.createElement('div');
  surface.className = 'imggen-surface';
  wrapper.appendChild(surface);

  const head = host.ownerDocument.createElement('div');
  head.className = 'imggen-head';
  wrapper.appendChild(head);

  // The formatter emits the hint, the timer, the stop button and the prompt as
  // flat siblings; the header row is assembled here so the nested stylesheet
  // has a box to lay the first two out in.
  for (const child of Array.from(host.childNodes)) {
    const className = child.nodeType === 1 ? child.className : '';
    const inHead = typeof className === 'string' &&
      HEAD_CLASSES.some((name) => className.split(/\s+/).includes(name));
    (inHead ? head : wrapper).appendChild(child);
  }

  const style = host.ownerDocument.createElement('style');
  style.textContent = PLACEHOLDER_CSS;
  shadow.appendChild(style);
  shadow.appendChild(wrapper);

  for (const [property, value] of HOST_STYLE) {
    host.style.setProperty(property, value, 'important');
  }
  pinForeground(host);
  // A freshly rendered block starts in whichever state the flags describe; a
  // render during streaming must not paint a running one for a frame.
  //
  // `resumeTimer`, not `restartTimer`: this element is new on every render of
  // the message, but the generation it stands for may have been running for
  // half a minute.
  if (isQueued()) {
    host.classList.add(QUEUED_CLASS);
  } else {
    resumeTimer(host, messageId);
  }
}

function pinForeground(host) {
  let color = '';
  try {
    color = getComputedStyle(host.ownerDocument.documentElement)
      .getPropertyValue(THEME_VARIABLE)
      .trim();
  } catch (_) {
    // No computed style to read (a detached tree): the stylesheet's own
    // fallback colour stands in.
  }
  if (color) host.style.setProperty(PINNED_FOREGROUND, color, 'important');
}
