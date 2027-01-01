// The chat chrome's stylesheet. It lives inside the chrome's closed shadow
// root, so nothing a message writes can match these elements, and every value
// it reads is a `--gc-*` property the chrome sets on its own root from the
// theme Flutter sends — inherited custom properties from the page are always
// shadowed. Metrics mirror the Flutter widgets they replaced: GlazeAppBar /
// ChatHeader, ChatInputBar and ChatDrawerPanel.

export const CHROME_CSS = `
:host { all: initial; }
.gc, .gc * { box-sizing: border-box; margin: 0; padding: 0; }
.gc {
  position: fixed; inset: 0; pointer-events: none; overflow: hidden;
  font-family: var(--gc-font); color: var(--gc-text);
  -webkit-font-smoothing: antialiased; text-rendering: optimizeLegibility;
  /* Flutter never picks an optical size by itself; the page would, and a
     variable font with an opsz axis (Inter) would set narrower than it. */
  font-optical-sizing: none; font-kerning: normal;
  -webkit-text-size-adjust: none; text-size-adjust: none;
  -webkit-tap-highlight-color: transparent; -webkit-touch-callout: none;
  user-select: none; -webkit-user-select: none;
  font-size: 14px; line-height: normal; letter-spacing: normal;
  direction: ltr; text-align: left; white-space: normal;
}
:where(.gc button) {
  font: inherit; color: inherit; background: none; border: 0; outline: none;
  cursor: pointer; -webkit-appearance: none; appearance: none;
}
:where(.gc textarea, .gc input) {
  font: inherit; color: inherit; background: transparent; border: 0;
  outline: none; resize: none; -webkit-appearance: none; appearance: none;
  user-select: text; -webkit-user-select: text; pointer-events: auto;
  caret-color: var(--gc-accent); width: 100%; display: block;
}
:where(.gc textarea) { overscroll-behavior: contain; }
.gc textarea::placeholder, .gc input::placeholder { opacity: 1; }
.gc-hidden { display: none !important; }
.gc-live { pointer-events: auto; }
.gc-click { cursor: pointer; }

/* ---------- Shared pieces ---------- */
.gc-icon { display: inline-flex; align-items: center; justify-content: center; flex: none; line-height: 0; }
.gc-icon svg { display: block; }
.gc-icon-mask { display: block; background-color: currentColor; -webkit-mask-size: contain; mask-size: contain;
  -webkit-mask-repeat: no-repeat; mask-repeat: no-repeat; -webkit-mask-position: center; mask-position: center; }
.gc-icon-img { display: block; object-fit: contain; }
.gc-glyph-text { font-weight: 700; letter-spacing: -1px; line-height: 1; white-space: nowrap; }

.gc-glass {
  position: relative; overflow: hidden; isolation: isolate;
  background-color: var(--gc-fill, transparent);
  -webkit-backdrop-filter: var(--gc-backdrop, none); backdrop-filter: var(--gc-backdrop, none);
}
.gc-glass::after {
  content: ''; position: absolute; inset: 0; border-radius: inherit; pointer-events: none; z-index: 3;
  box-shadow: inset 0 0 0 var(--gc-bw, 0px) var(--gc-bc, transparent);
}
.gc-noise { position: absolute; inset: 0; z-index: 0; pointer-events: none; display: none;
  background-repeat: repeat; image-rendering: pixelated; border-radius: inherit; }
.gc-glass-content { position: relative; z-index: 1; }
.gc-glow-layer { position: absolute; inset: 0; z-index: 2; pointer-events: none; overflow: hidden; border-radius: inherit; }
.gc-glow { position: absolute; border-radius: 50%; pointer-events: none; will-change: transform, opacity;
  background: radial-gradient(circle closest-side, var(--gc-glow-color) 0%, transparent 70%);
  filter: blur(10px); }
.gc-glow { --gc-glow-color: rgba(0,0,0,0); }

/* Material IconButton: 48px target, a soft state layer while pressed. */
.gc-iconbtn { position: relative; display: flex; align-items: center; justify-content: center;
  width: 48px; height: 48px; flex: none; color: var(--gc-accent); pointer-events: auto; }
.gc-iconbtn::before { content: ''; position: absolute; width: 40px; height: 40px; border-radius: 50%;
  background: currentColor; opacity: 0; transition: opacity 120ms; }
.gc-iconbtn:hover::before { opacity: 0.08; }
.gc-iconbtn:active::before { opacity: 0.1; }
.gc-iconbtn[disabled] { color: var(--gc-disabled) !important; cursor: default; }
.gc-iconbtn[disabled]::before { opacity: 0 !important; }

.gc-tooltip { position: absolute; z-index: 50; pointer-events: none; opacity: 0; transition: opacity 150ms;
  max-width: 280px; padding: 4px 8px; border-radius: 4px; font-size: 12px; line-height: 1.35;
  color: var(--gc-tip-text); background: var(--gc-tip-bg); white-space: normal; }

/* ---------- Fades ---------- */
.gc-fade-top, .gc-fade-bottom { position: absolute; left: 0; right: 0; pointer-events: none; }
.gc-fade-top { top: 0; background: linear-gradient(to bottom, rgba(0,0,0,0.541), rgba(0,0,0,0)); }
.gc-fade-bottom { bottom: 0; background: linear-gradient(to top, rgba(0,0,0,0.541), rgba(0,0,0,0)); }

/* ---------- Scroll buttons ---------- */
.gc-scrollbtn { position: absolute; width: 44px; height: 44px; border-radius: 50%;
  display: flex; align-items: center; justify-content: center; color: var(--gc-accent);
  box-shadow: inset 0 0 0 1px rgba(255,255,255,0.08), 0 8px 18px rgba(0,0,0,0.22);
  opacity: 0; transform: translateY(8.8px); pointer-events: none;
  transition: opacity 180ms cubic-bezier(0.215, 0.61, 0.355, 1), transform 180ms cubic-bezier(0.215, 0.61, 0.355, 1); }
.gc-scrollbtn.gc-on { opacity: 1; transform: none; pointer-events: auto; }

/* ---------- Spinner ---------- */
.gc-spin { display: inline-flex; flex: none; line-height: 0; }
.gc-spin svg { display: block; animation: gc-spin-turn 1.6s linear infinite; }
.gc-spin-arc { stroke-dasharray: 60 60; animation: gc-spin-sweep 1.6s cubic-bezier(0.645, 0.045, 0.355, 1) infinite; }
@keyframes gc-spin-turn { to { transform: rotate(360deg); } }
@keyframes gc-spin-sweep {
  0% { stroke-dasharray: 5 60; stroke-dashoffset: 0; }
  50% { stroke-dasharray: 49 60; stroke-dashoffset: -6; }
  100% { stroke-dasharray: 5 60; stroke-dashoffset: -60; } }

/* ---------- Busy (switching sessions) ---------- */
.gc-busy { position: absolute; inset: 0; display: flex; align-items: center; justify-content: center; }

/* ---------- Cards under the header ---------- */
.gc-ellipsis { white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.gc-clamp3, .gc-clamp4 { display: -webkit-box; -webkit-box-orient: vertical; overflow: hidden; }
.gc-clamp3 { -webkit-line-clamp: 3; }
.gc-clamp4 { -webkit-line-clamp: 4; }
.gc-cards { position: absolute; display: flex; flex-direction: column; gap: 8px; pointer-events: none; }
.gc-cov-slot { display: contents; }
.gc-status { display: flex; align-items: center; gap: 10px; min-height: 40px; padding: 10px 12px;
  border-radius: 14px; border: 1px solid transparent; box-shadow: 0 8px 18px rgba(0,0,0,0.22); }
.gc-status-label { flex: 1 1 0; min-width: 0; font-size: 14px; font-weight: 600; color: var(--gc-on);
  white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.gc-status-btn { position: relative; display: flex; align-items: center; justify-content: center;
  width: 28px; height: 28px; margin: -6px -4px -6px 0; flex: none; border-radius: 50%; pointer-events: auto; }
.gc-status-btn:hover, .gc-status-btn:active { background: var(--gc-on-06); }

.gc-cov { border-radius: 16px; border: 1px solid transparent; overflow: hidden;
  box-shadow: 0 8px 18px rgba(0,0,0,0.24); color: var(--gc-on);
  transition: transform 300ms cubic-bezier(0.215, 0.61, 0.355, 1), opacity 300ms cubic-bezier(0.215, 0.61, 0.355, 1); }
.gc-cov-head { display: flex; align-items: center; padding: 10px 10px 10px 12px; }
.gc-cov-head:hover, .gc-cov-head:active { background: var(--gc-on-06); }
.gc-cov-title { margin-left: 8px; font-size: 13px; font-weight: 700; white-space: nowrap; }
.gc-cov-spacer { flex: 1 1 0; min-width: 6px; }
.gc-cov-pill { display: flex; align-items: center; padding: 3px 7px; margin-right: 6px; border-radius: 999px; flex: none; }
.gc-cov-pill + .gc-icon { margin-left: -4px; }
.gc-cov-pillv { margin-left: 4px; font-size: 12px; font-weight: 700; color: var(--gc-on); }
.gc-cov-pillt { font-size: 11px; color: var(--gc-onvar); }
.gc-cov-body { padding: 0 12px 12px 12px; }
.gc-cov-toolbar { display: flex; align-items: center; margin-bottom: 10px; min-height: 40px; }
.gc-cov-label { flex: 1 1 0; font-size: 12px; font-weight: 600; color: var(--gc-onvar); }
.gc-cov-tabs { flex: 1 1 0; display: flex; min-width: 0; box-shadow: inset 0 -1px 0 var(--gc-outline-var); }
.gc-cov-tab { flex: 1 1 0; display: flex; align-items: center; justify-content: center; gap: 6px; height: 40px; min-width: 0;
  color: var(--gc-onvar); font-size: 13px; font-weight: 500; pointer-events: auto; position: relative; }
.gc-cov-tab.gc-on { color: var(--gc-accent); font-weight: 600; }
.gc-cov-tab.gc-on::after { content: ''; position: absolute; left: 12px; right: 12px; bottom: 0; height: 2px;
  border-radius: 2px; background: var(--gc-accent); }
.gc-cov-tabl { white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.gc-cov-iconbtn { position: relative; display: flex; align-items: center; justify-content: center;
  width: 40px; height: 40px; flex: none; color: var(--gc-onvar); pointer-events: auto; }
.gc-cov-iconbtn::before { content: ''; position: absolute; width: 36px; height: 36px; border-radius: 50%;
  background: currentColor; opacity: 0; transition: opacity 120ms; }
.gc-cov-iconbtn:hover::before { opacity: 0.08; }
.gc-cov-iconbtn:active::before { opacity: 0.1; }
.gc-cov-list { overflow-y: auto; overscroll-behavior: contain; -webkit-overflow-scrolling: touch;
  scrollbar-width: thin; scrollbar-color: var(--gc-on-45) transparent; }
.gc-cov-line { font-size: 11px; line-height: 1.3; color: var(--gc-onvar); white-space: normal; overflow-wrap: anywhere; }
.gc-cov-warn { display: flex; align-items: flex-start; gap: 8px; padding: 8px 10px; margin-bottom: 8px;
  border-radius: 10px; border: 1px solid transparent; }
.gc-cov-warn-text { flex: 1 1 0; font-size: 11px; line-height: 1.3; color: var(--gc-on); }
.gc-cov-chiprow { display: flex; align-items: center; }
.gc-cov-chips { flex: 1 1 0; display: flex; flex-wrap: wrap; gap: 6px; }
.gc-cov-chip { padding: 4px 8px; border-radius: 999px; font-size: 11px; color: var(--gc-onvar); }
.gc-mem-row { padding-top: 4px; }
.gc-mem-tap { display: flex; align-items: center; padding: 4px 2px; border-radius: 8px; }
.gc-mem-tap:hover, .gc-mem-tap:active { background: var(--gc-on-06); }
.gc-mem-texts { flex: 1 1 0; min-width: 0; margin-left: 7px; }
.gc-mem-title { font-size: 12px; }
.gc-mem-sub { font-size: 10px; font-weight: 700; }
.gc-mem-trail { margin-left: 4px; font-size: 11px; white-space: nowrap; flex: none; }
.gc-mem-details { padding: 2px 0 6px 25px; }
.gc-cov-loading { display: flex; justify-content: center; padding: 18px 0; }
.gc-cov-msg { padding: 10px 0; font-size: 11px; color: var(--gc-onvar); }
.gc-cov-msg-list { padding: 12px 0; }
.gc-cov-stats { display: flex; align-items: center; flex-wrap: wrap; row-gap: 4px; }
.gc-cov-stat { display: flex; align-items: center; margin-right: 10px; }
.gc-cov-stat:last-child { margin-right: 0; }
.gc-cov-dot { width: 6px; height: 6px; border-radius: 50%; margin-right: 5px; }
.gc-cov-statv { font-size: 12px; font-weight: 700; color: var(--gc-on); }
.gc-cov-statl { margin-left: 4px; font-size: 10px; color: var(--gc-onvar); }
.gc-cov-filters { display: flex; gap: 6px; overflow-x: auto; padding: 8px 0; margin-top: 4px;
  scrollbar-width: none; overscroll-behavior-x: contain; }
.gc-cov-filters::-webkit-scrollbar { display: none; }
.gc-cov-filter { flex: none; height: 32px; padding: 0 12px; border-radius: 8px; font-size: 12px; white-space: nowrap;
  color: var(--gc-onvar); box-shadow: inset 0 0 0 1px rgba(255,255,255,0.12); pointer-events: auto; }
.gc-cov-filter.gc-on { color: var(--gc-accent); background: var(--gc-accent-15); box-shadow: inset 0 0 0 1px var(--gc-accent); }
.gc-lb-row { display: flex; margin: 1px 0; border-radius: 8px; overflow: hidden; }
.gc-lb-row:hover { filter: brightness(1.08); }
.gc-lb-rail { width: 3px; flex: none; }
.gc-lb-body { flex: 1 1 0; min-width: 0; padding: 5px 8px; }
.gc-lb-top { display: flex; align-items: center; }
.gc-lb-title { flex: 1 1 0; min-width: 0; font-size: 12px; font-weight: 600; }
.gc-lb-tok { margin-left: 6px; font-size: 10px; color: var(--gc-onvar); white-space: nowrap; }
.gc-lb-sub { display: flex; align-items: center; min-width: 0; margin-top: 2px; font-size: 10px; }
.gc-lb-subpart { flex: 0 1 auto; min-width: 0; font-size: 10px; }
.gc-lb-sep { flex: none; white-space: pre; }
.gc-lb-reasons { margin-top: 4px; }
.gc-lb-badges { display: flex; flex-wrap: wrap; gap: 4px; margin-top: 5px; }
.gc-badge { padding: 2px 6px; border-radius: 5px; font-size: 9px; font-weight: 700; letter-spacing: 0.2px; }

/* ---------- Header ---------- */
.gc-hdr-slot { position: absolute; top: 0; left: 0; right: 0; }
.gc-hdr { height: 56px; pointer-events: auto; --gc-fill: var(--gc-fill-header);
  transition: transform 300ms cubic-bezier(0.215, 0.61, 0.355, 1), opacity 300ms cubic-bezier(0.215, 0.61, 0.355, 1); }
.gc-hdr > .gc-glass-content { display: flex; align-items: center; height: 56px; }
.gc-hdr-lead { width: 52px; height: 56px; display: flex; align-items: center; justify-content: center; flex: none; }
.gc-hdr-lead .gc-iconbtn { width: 52px; }
.gc-hdr-title { flex: 1 1 0; min-width: 0; height: 56px; display: flex; align-items: center; }
.gc-hdr-actions { display: flex; align-items: center; padding-right: 4px; flex: none; }
.gc-char { display: flex; align-items: center; min-width: 0; flex: 1 1 0; }
.gc-char.gc-hug { flex: 0 1 auto; }
.gc-avatar { flex: none; display: flex; align-items: center; justify-content: center; overflow: hidden;
  background-size: cover; background-position: center; font-weight: 700; cursor: pointer; }
.gc-char-texts { min-width: 0; margin-left: 10px; cursor: pointer; display: flex; flex-direction: column; flex: 1 1 0; }
.gc-char.gc-hug .gc-char-texts { flex: 0 1 auto; }
.gc-char-name { font-weight: 600; line-height: 1.1; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; color: var(--gc-text); }
.gc-char-session { margin-top: 2px; font-weight: 400; line-height: 1.1; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; color: var(--gc-text2); }
.gc-hdr-searchfield { flex: 1 1 0; min-width: 0; display: flex; align-items: center; height: 40px;
  border-radius: calc(12px * var(--gc-corner, 1)); background: var(--gc-surface-high);
  box-shadow: inset 0 0 0 1px var(--gc-outline); }
/* The app's input theme stays on the field: filled, outlined, the accent
   outline while it has the focus. */
.gc-hdr-searchfield:focus-within { box-shadow: inset 0 0 0 2px var(--gc-accent); }
.gc-hdr-searchfield input { font-size: 16px; line-height: 1.5; color: var(--gc-on); padding: 8px 16px; height: 40px; }
.gc-hdr-searchfield input::placeholder { color: var(--gc-onvar-50); }
.gc-hdr-searchfield .gc-iconbtn { color: var(--gc-on); }
/* Desktop: the search toggle after the session line, and the inline field. */
.gc-hdr-desk { position: relative; display: inline-flex; align-items: center; min-height: 36px; max-width: 100%; min-width: 0; }
.gc-hdr-desk.gc-open > .gc-char { visibility: hidden; }
.gc-mini-btn { width: 28px; height: 28px; display: flex; align-items: center; justify-content: center; flex: none;
  color: var(--gc-accent); border-radius: 50%; pointer-events: auto; }
.gc-mini-btn:hover { background: var(--gc-accent-08); }
.gc-desk-field { position: absolute; inset: 0; display: flex; align-items: center; border-radius: 8px; background: var(--gc-on-06); }
.gc-desk-field input { flex: 1; min-width: 0; margin-left: 10px; font-size: 14px; line-height: 1.25; color: var(--gc-on); }
.gc-desk-field input::placeholder { color: var(--gc-onvar-50); }
.gc-desk-field .gc-mini-btn { margin-right: 2px; }

/* ---------- Composer ---------- */
.gc-cmp { position: absolute; bottom: 0; padding: 0 16px 16px 16px; pointer-events: none; }
.gc-atts { display: flex; flex-wrap: wrap; gap: 8px; margin-bottom: 8px; pointer-events: auto; }
.gc-att { position: relative; border-radius: 12px; overflow: hidden; box-shadow: inset 0 0 0 var(--gc-ui-bw) var(--gc-ui-bc); }
.gc-att.gc-single { max-width: 150px; max-height: 150px; }
.gc-att.gc-multi { width: 84px; height: 84px; }
.gc-att img { display: block; border-radius: 12px; }
.gc-att.gc-single img { max-width: 150px; max-height: 150px; object-fit: contain; }
.gc-att.gc-multi img { width: 84px; height: 84px; object-fit: cover; }
.gc-att.gc-file { display: flex; align-items: center; gap: 8px; box-sizing: border-box; max-width: 240px; height: 44px;
  padding: 0 34px 0 12px; background: var(--gc-fill-surface); color: var(--gc-text); font-size: 13px; }
.gc-file-name { min-width: 0; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
.gc-att.gc-file .gc-att-x { top: 11px; right: 8px; }
.gc-att-x { position: absolute; top: 4px; right: 4px; width: 22px; height: 22px; border-radius: 50%;
  background: rgba(0,0,0,0.6); color: #fff; display: flex; align-items: center; justify-content: center; }
.gc-pill { pointer-events: auto; --gc-fill: var(--gc-fill-surface); --gc-bw: var(--gc-ui-bw); --gc-bc: var(--gc-ui-bc); }
.gc-pill.gc-guiding { --gc-bw: var(--gc-guide-bw); --gc-bc: rgba(255,152,0,0.3); }
.gc-pill > .gc-glass-content { display: flex; flex-direction: column; }
/* Flutter's TextField takes the theme's bodyLarge, whose line is 1.5 em, and
   the app's compact visual density takes 4px off each side of the 16px
   content padding the composer asked for. */
.gc-input { min-height: 56px; padding: 12px 18px; color: var(--gc-text); overflow-y: hidden; line-height: 1.5; }
.gc-input::placeholder { color: var(--gc-text2); }
.gc-guide { background: rgba(255,152,0,0.06); box-shadow: inset 0 -1px 0 rgba(255,152,0,0.25); }
.gc-guide-head { display: flex; align-items: center; padding: 8px 8px 0 18px; }
.gc-guide-caption { flex: 1; min-width: 0; font-weight: 700; letter-spacing: 0.8px; color: rgba(255,152,0,0.8); line-height: normal; }
.gc-guide-x { padding: 6px; color: rgba(255,152,0,0.7); display: flex; }
.gc-guide-body { display: flex; align-items: flex-start; min-height: 48px; }
.gc-guide-prefix { min-width: 42px; min-height: 32px; margin-top: 8px; display: flex; align-items: center; justify-content: center; color: rgba(255,152,0,0.7); flex: none; }
.gc-guide-input { padding: 10px 18px 6px 0; margin-left: 4px; color: #FF9800; overflow-y: hidden; line-height: 1.5; }
.gc-guide-input::placeholder { color: rgba(255,152,0,0.5); }
.gc-row { display: flex; align-items: center; margin-top: 4px; }
.gc-pins { flex: 1 1 0; min-width: 0; overflow-x: auto; overflow-y: hidden; scrollbar-width: none; pointer-events: auto;
  padding: 6px 6px 0 0; -webkit-overflow-scrolling: touch; overscroll-behavior-x: contain; }
.gc-pins::-webkit-scrollbar { display: none; }
.gc-pins.gc-editing { overflow-x: hidden; touch-action: none; }
.gc-pins.gc-empty { padding: 0; height: 0; }
.gc-pins-inner { display: inline-flex; gap: 8px; vertical-align: top; }
.gc-pin { position: relative; width: 40px; height: 40px; flex: none; touch-action: manipulation; }
.gc-pins.gc-editing .gc-pin { touch-action: none; }
.gc-circle { width: 40px; height: 40px; --gc-fill: var(--gc-fill-surface); --gc-bw: var(--gc-ui-bw); --gc-bc: var(--gc-ui-bc);
  pointer-events: auto; cursor: pointer; }
.gc-circle-hit { flex: none; display: flex; pointer-events: auto; }
.gc-circle > .gc-glass-content { width: 40px; height: 40px; display: flex; align-items: center; justify-content: center; }
.gc-badge { position: absolute; border-radius: 50%; display: flex; align-items: center; justify-content: center;
  color: #fff; pointer-events: auto; cursor: pointer; z-index: 5; }
.gc-pin > .gc-badge { top: -6px; right: -6px; }
.gc-send-wrap { position: relative; margin-left: 8px; flex: none; transition: transform 120ms; pointer-events: auto; }
.gc-send-wrap.gc-candidate { transform: scale(1.15); }
.gc-send-wrap > .gc-badge { top: -6px; right: -6px; }
/* A phone held sideways (layout.wide + layout.strip): height is the scarce
   side, so the composer is one capsule, 48 tall — the field and the send
   button (composer.js moves them into .gc-line) — and the pinned buttons go
   to the strip down the side of the screen. The empty row under the pill
   goes. */
.gc-wide > .gc-row { display: none; }
.gc-line { display: flex; align-items: flex-end; min-width: 0; }
.gc-line > .gc-input { flex: 1 1 0; min-width: 0; min-height: 48px; padding: 12px 8px 12px 20px; }
.gc-line > .gc-send-wrap { margin: 4px; }
/* Typing there (composer.js typing()): the composer fills all the room above
   the keyboard, edge to edge with square corners, over a scrim that dims the
   chat. Only the text keeps clear of the status bar and the notch (--gc-st,
   --gc-sl, --gc-sr). The field takes all of the pill and scrolls; the send
   button keeps to the bottom corner, next to the keyboard.
   .gc-full: the frame is up (growing, open or shrinking back); .gc-open: it
   is fullscreen; .gc-anim: it moves between the two (FULL_MS). */
.gc-scrim { position: absolute; inset: 0; pointer-events: auto; background: rgba(0,0,0,0.6);
  -webkit-backdrop-filter: var(--gc-backdrop); backdrop-filter: var(--gc-backdrop);
  opacity: 0; transition: opacity 260ms; }
.gc-scrim.gc-on { opacity: 1; }
.gc-cmp.gc-full { display: flex; flex-direction: column; padding-left: 0; padding-right: 0; }
.gc-cmp.gc-anim { transition: top 260ms cubic-bezier(0.2, 0, 0, 1), left 260ms cubic-bezier(0.2, 0, 0, 1),
  right 260ms cubic-bezier(0.2, 0, 0, 1), padding-bottom 260ms cubic-bezier(0.2, 0, 0, 1); }
.gc-typing { flex: 1 1 0; min-height: 0; display: flex; flex-direction: column; }
.gc-typing > .gc-pill { flex: 1 1 0; min-height: 0; }
.gc-anim .gc-typing > .gc-pill { transition: border-radius 260ms cubic-bezier(0.2, 0, 0, 1); }
.gc-open .gc-typing > .gc-pill { --gc-bw: 0px; }
.gc-typing > .gc-pill > .gc-glass-content { height: 100%; }
.gc-anim .gc-typing > .gc-pill > .gc-glass-content { transition: padding 260ms cubic-bezier(0.2, 0, 0, 1); }
.gc-open .gc-typing > .gc-pill > .gc-glass-content { padding: var(--gc-st) var(--gc-sr) 0 var(--gc-sl); }
.gc-typing .gc-line { flex: 1 1 0; min-height: 0; align-items: stretch; }
.gc-typing .gc-line > .gc-input { height: auto !important; overflow-y: auto; }
.gc-anim .gc-typing .gc-line > .gc-input { transition: padding 260ms cubic-bezier(0.2, 0, 0, 1); }
.gc-open .gc-typing .gc-line > .gc-input { padding: 16px 12px 16px 24px; }
.gc-typing .gc-line > .gc-send-wrap { align-self: flex-end; }
.gc-anim .gc-typing .gc-line > .gc-send-wrap { transition: margin 260ms cubic-bezier(0.2, 0, 0, 1); }
.gc-open .gc-typing .gc-line > .gc-send-wrap { margin: 12px 16px; }

/* ---------- Strip (a phone held sideways) ---------- */
/* Full height down one side, like the app's tab rail; strip.js places it.
   Two slots on top of each other: the composer's pins and the drawer,
   cross-faded by the drawer's progress. */
.gc-strip { position: absolute; pointer-events: auto; --gc-fill: var(--gc-fill-surface);
  --gc-bw: var(--gc-ui-bw); --gc-bc: var(--gc-ui-bc); }
.gc-strip > .gc-glass-content { position: absolute; inset: 0; }
.gc-strip-slot { position: absolute; inset: 0; transition: none; }
/* The pins, spread evenly down the strip like the rail's tabs; they scroll
   when there are more than fit. Plain icons, not glass circles on glass. */
.gc-strip .gc-pins { position: absolute; inset: 0; padding: 6px 0; overflow-x: hidden; overflow-y: auto;
  overscroll-behavior-y: contain; }
.gc-strip .gc-pins.gc-empty { height: auto; }
.gc-strip .gc-pins-inner { display: flex; flex-direction: column; align-items: stretch;
  justify-content: space-evenly; gap: 4px; width: 100%; min-height: 100%; }
/* Bare icons, 28 px (composer.js renderPins), in a full-width target: no
   glass, no ring, no state circle — a press shrinks the icon (attachPress). */
.gc-strip .gc-pin { width: 100%; height: 56px; }
.gc-strip .gc-circle, .gc-strip .gc-circle > .gc-glass-content { width: 100%; height: 56px; }
.gc-strip .gc-circle { --gc-fill: transparent; --gc-bw: 0px; --gc-backdrop: none; border-radius: 0; overflow: visible; }
.gc-strip .gc-circle > .gc-noise { display: none !important; }
.gc-strip .gc-pin > .gc-badge { top: 4px; right: 10px; }
.gc-send { position: relative; width: 40px; height: 40px; border-radius: 50%; background: var(--gc-accent);
  overflow: hidden; display: block; pointer-events: auto; }
.gc-send::after { content: ''; position: absolute; inset: 0; border-radius: 50%; background: #000; opacity: 0; transition: opacity 200ms; }
.gc-send:active::after { opacity: 0.12; }
.gc-send-glyph { position: absolute; inset: 0; display: flex; align-items: center; justify-content: center; color: #000;
  transition: opacity 200ms cubic-bezier(0.215, 0.61, 0.355, 1), transform 200ms cubic-bezier(0.215, 0.61, 0.355, 1); }
.gc-send-glyph.gc-leaving, .gc-send-glyph.gc-entering { opacity: 0; transform: scale(0.8); }
.gc-bar { display: flex; align-items: center; min-height: 56px; }
.gc-bar-label { flex: 1; min-width: 0; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; color: var(--gc-text); }
.gc-bar .gc-iconbtn { color: var(--gc-text); }

/* ---------- Drawer ---------- */
.gc-drw { position: absolute; background: #1E1E1E; border-top: 1px solid var(--gc-outline-var); pointer-events: auto; overflow: hidden; }
.gc-drw-body { position: absolute; inset: 0; }
.gc-drw-tab { position: absolute; inset: 0; overflow-y: auto; overflow-x: hidden; scrollbar-width: thin;
  scrollbar-color: rgba(255,255,255,0.24) transparent; -webkit-overflow-scrolling: touch; overscroll-behavior: contain; }
.gc-drw-tab::-webkit-scrollbar { width: 3px; }
.gc-drw-tab::-webkit-scrollbar-thumb { background: rgba(255,255,255,0.24); border-radius: 3px; }
.gc-drw-tab::-webkit-scrollbar-track { background: transparent; margin-top: 66px; }
.gc-drw-tab.gc-dragging { overflow-y: hidden; touch-action: none; }
.gc-drw-edge { position: absolute; top: 0; left: 0; right: 0; height: 68px; pointer-events: none;
  -webkit-backdrop-filter: blur(24px); backdrop-filter: blur(24px);
  -webkit-mask-image: linear-gradient(to bottom, #000 50%, transparent 100%); mask-image: linear-gradient(to bottom, #000 50%, transparent 100%); }
.gc-drw-edge.gc-flat { -webkit-backdrop-filter: none; backdrop-filter: none; }
.gc-drw-tint { position: absolute; top: 0; left: 0; right: 0; height: 68px; pointer-events: none;
  background: linear-gradient(to bottom, rgba(30,30,30,0.88) 0%, rgba(30,30,30,0.88) 50%, rgba(30,30,30,0) 100%); }
.gc-drw-head { position: absolute; top: 0; left: 0; right: 0; padding: 20px 20px 0 20px; display: flex; align-items: center; }
.gc-tabs { flex: 1 1 0; min-width: 0; display: flex; align-items: center; }
.gc-tab { flex: 0 1 auto; min-width: 0; padding: 6px 0; cursor: pointer; }
.gc-tab + .gc-tab { margin-left: 22px; }
.gc-tab-inner { display: flex; align-items: center; padding-bottom: 6px; border-bottom: 2px solid transparent;
  transition: border-color 200ms cubic-bezier(0.25, 0.1, 0.25, 1), color 200ms cubic-bezier(0.25, 0.1, 0.25, 1); color: var(--gc-on-45); }
.gc-tab-label { margin-left: 7px; font-size: 15px; font-weight: 600; white-space: nowrap; overflow: hidden; text-overflow: ellipsis;
  line-height: normal; transition: color 200ms; color: var(--gc-on-45); }
.gc-tab.gc-active .gc-tab-inner { border-bottom-color: var(--gc-accent); color: var(--gc-accent); }
.gc-tab.gc-active .gc-tab-label { color: var(--gc-on); }
.gc-edit { margin-left: 10px; width: 34px; height: 34px; border-radius: 50%; flex: none; display: flex; align-items: center; justify-content: center;
  border: 1px solid transparent; background: transparent; color: var(--gc-on-55); cursor: pointer;
  transition: background-color 200ms, border-color 200ms, color 200ms; }
.gc-edit.gc-on { background: var(--gc-accent-22); border-color: var(--gc-accent-38); color: var(--gc-accent); }
.gc-handle { position: absolute; top: 0; left: 0; right: 0; height: 34px; touch-action: none; }
.gc-handle::before { content: ''; position: absolute; top: 8px; left: 50%; width: 32px; height: 4px; margin-left: -16px;
  border-radius: 2px; background: #757575; }
.gc-grid { display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); column-gap: 6px; row-gap: 8px; padding: 66px 12px 16px 12px; }
.gc-card { position: relative; border-radius: 14px; padding: 10px 8px; border: 1px solid rgba(255,255,255,0.06);
  background: rgba(255,255,255,0.04); overflow: hidden; cursor: pointer; display: flex; align-items: center;
  transition: background-color 180ms, border-color 180ms, transform 120ms cubic-bezier(0.25, 0.1, 0.25, 1), box-shadow 120ms;
  touch-action: pan-y; }
.gc-card.gc-pressed, .gc-card.gc-hovered { background: rgba(255,255,255,0.08); }
.gc-card.gc-pressed { transform: scale(0.96); }
.gc-card.gc-hovered { transform: scale(1.02); box-shadow: 0 0 14px var(--gc-accent-35); }
.gc-card.gc-editing { border-color: var(--gc-accent-55); }
.gc-card.gc-ghosted { opacity: 0.25; }
.gc-card-row { display: flex; align-items: center; width: 100%; min-width: 0; }
.gc-card-row > .gc-icon { color: rgba(255,255,255,0.85); }
.gc-card-texts { flex: 1 1 0; min-width: 0; margin-left: 8px; display: flex; flex-direction: column; }
.gc-card-label { font-size: 11px; font-weight: 600; line-height: 1; color: var(--gc-on);
  display: -webkit-box; -webkit-box-orient: vertical; -webkit-line-clamp: 2; overflow: hidden; overflow-wrap: anywhere; }
.gc-card-status { margin-top: 1px; display: flex; align-items: center; min-width: 0; font-size: 9px; line-height: 1; color: var(--gc-onvar-95); }
.gc-card-status > .gc-icon { margin-right: 3px; }
.gc-card-status span.gc-st { white-space: nowrap; overflow: hidden; text-overflow: ellipsis; min-width: 0; }
.gc-card.gc-add .gc-card-row > .gc-icon { color: var(--gc-on-60); }
.gc-card > .gc-badge { top: 2px; right: 0; }
/* The strip-only parts of the drawer, hidden on an upright phone. */
.gc-strip-tab, .gc-drw-foot { display: none; }
/* A phone held sideways: the drawer fills the strip in place of the pins
   (drawer.js place). Top: one button showing the open tab, a tap switches to
   the other; then the tools as a column of icon-and-label tiles, like the
   rail's tabs; bottom: close. */
.gc-drw.gc-in-strip { position: absolute; inset: 0; background: transparent; border: none;
  display: flex; flex-direction: column; }
.gc-drw.gc-in-strip .gc-handle, .gc-drw.gc-in-strip .gc-drw-edge, .gc-drw.gc-in-strip .gc-drw-tint,
.gc-drw.gc-in-strip .gc-tabs, .gc-drw.gc-in-strip .gc-edit { display: none; }
.gc-drw.gc-in-strip .gc-drw-head { position: static; order: 0; flex: none; padding: 6px 4px 0 4px; display: block; }
.gc-drw.gc-in-strip .gc-drw-body { position: relative; inset: auto; order: 1; flex: 1 1 0; min-height: 0;
  -webkit-mask-image: linear-gradient(to bottom, transparent 0, #000 10px, #000 calc(100% - 10px), transparent 100%);
  mask-image: linear-gradient(to bottom, transparent 0, #000 10px, #000 calc(100% - 10px), transparent 100%); }
.gc-drw.gc-in-strip .gc-drw-tab { scrollbar-width: none; }
.gc-drw.gc-in-strip .gc-drw-tab::-webkit-scrollbar { display: none; }
.gc-drw.gc-in-strip .gc-grid { grid-template-columns: minmax(0, 1fr); row-gap: 2px; padding: 8px 4px !important; }
.gc-drw.gc-in-strip .gc-card { padding: 8px 2px; border: none; background: transparent; border-radius: 14px; }
.gc-drw.gc-in-strip .gc-card.gc-pressed { background: var(--gc-on-06); }
.gc-drw.gc-in-strip .gc-card-row { flex-direction: column; }
.gc-drw.gc-in-strip .gc-card-row > .gc-icon { color: var(--gc-on); }
.gc-drw.gc-in-strip .gc-card-texts { margin: 4px 0 0 0; align-items: center; width: 100%; }
.gc-drw.gc-in-strip .gc-card-label { font-size: 10px; font-weight: 500; line-height: 1.15; text-align: center;
  color: var(--gc-on-55); }
.gc-drw.gc-in-strip .gc-card-status { display: none; }
.gc-drw.gc-in-strip .gc-strip-tab { display: flex; flex-direction: column; align-items: center; width: 100%;
  padding: 8px 2px 6px 2px; border-radius: 14px; color: var(--gc-accent); cursor: pointer;
  background: var(--gc-accent-08); box-shadow: inset 0 0 0 1px var(--gc-accent-22); }
.gc-drw.gc-in-strip .gc-strip-tab:active { background: var(--gc-accent-22); }
.gc-strip-tab-label { margin-top: 3px; font-size: 10px; font-weight: 600; line-height: 1.15; text-align: center;
  color: var(--gc-on); overflow-wrap: anywhere; }
.gc-strip-tab-dots { display: flex; gap: 4px; margin-top: 5px; }
.gc-dot { width: 5px; height: 5px; border-radius: 50%; background: var(--gc-on-25, rgba(255,255,255,0.25)); }
.gc-dot.gc-on { background: var(--gc-accent); }
.gc-drw.gc-in-strip .gc-drw-foot { display: flex; order: 2; flex: none; justify-content: center; padding: 2px 0 8px 0; }
.gc-drw-x { width: 44px; height: 44px; border-radius: 50%; display: flex; align-items: center; justify-content: center;
  color: var(--gc-on-55); cursor: pointer; }
.gc-drw-x:active { background: var(--gc-on-06); }
.gc-drw-loading { position: absolute; inset: 0; background: rgba(0,0,0,0.133); display: flex; align-items: center; justify-content: center; }
.gc-spinner { width: 28px; height: 28px; border-radius: 50%; border: 3px solid rgba(255,255,255,0.1);
  border-top-color: var(--gc-accent); animation: gc-spin 0.8s linear infinite; }
@keyframes gc-spin { to { transform: rotate(360deg); } }

/* ---------- Drag ---------- */
.gc-ghost { position: absolute; z-index: 40; pointer-events: none; opacity: 0.92; }
.gc-ghost .gc-card { cursor: default; }
`;
