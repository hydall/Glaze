/* Where the caret of a textarea is, in viewport coordinates.
 *
 * A textarea exposes no geometry for its caret, so the text up to the caret is
 * laid out again in a hidden copy that wraps exactly like the textarea, and a
 * marker placed at the caret's offset reports where that line sits. */

const MIRRORED_PROPS = [
  'boxSizing', 'width',
  'paddingTop', 'paddingRight', 'paddingBottom', 'paddingLeft',
  'borderTopWidth', 'borderRightWidth', 'borderBottomWidth', 'borderLeftWidth',
  'borderTopStyle', 'borderRightStyle', 'borderBottomStyle', 'borderLeftStyle',
  'fontFamily', 'fontSize', 'fontWeight', 'fontStyle', 'fontVariant',
  'fontStretch', 'letterSpacing', 'wordSpacing', 'lineHeight', 'textIndent',
  'textTransform', 'tabSize', 'direction',
];

let mirror = null;

/** The line box of the caret, or of the text [offset] when given, as
 * `{ top, bottom }`; null when it can't be told. */
export function textareaCaretRect(textarea, at) {
  if (!textarea || !textarea.isConnected) return null;
  const offset = at ?? (textarea.selectionDirection === 'backward'
    ? textarea.selectionStart
    : textarea.selectionEnd);
  if (offset == null) return null;

  const cs = getComputedStyle(textarea);
  if (!mirror) {
    mirror = document.createElement('div');
    mirror.setAttribute('aria-hidden', 'true');
  }
  const ms = mirror.style;
  for (const prop of MIRRORED_PROPS) ms[prop] = cs[prop];
  ms.width = textarea.getBoundingClientRect().width + 'px';
  ms.boxSizing = 'border-box';
  ms.position = 'absolute';
  ms.visibility = 'hidden';
  ms.pointerEvents = 'none';
  ms.top = '0';
  ms.left = '-10000px';
  ms.height = 'auto';
  ms.overflow = 'hidden';
  ms.whiteSpace = 'pre-wrap';
  ms.overflowWrap = 'break-word';
  ms.wordBreak = cs.wordBreak;

  mirror.textContent = textarea.value.substring(0, offset);
  const marker = document.createElement('span');
  // The rest of the word, so a word the caret sits inside wraps as it does in
  // the textarea instead of breaking at the caret.
  const rest = /^\S*/.exec(textarea.value.substring(offset))[0];
  marker.textContent = rest || '​';
  mirror.appendChild(marker);
  document.body.appendChild(mirror);

  const markerTop = marker.offsetTop;
  let lineHeight = parseFloat(cs.lineHeight);
  if (!Number.isFinite(lineHeight)) lineHeight = parseFloat(cs.fontSize) * 1.6;
  mirror.remove();

  const box = textarea.getBoundingClientRect();
  const top = box.top + (parseFloat(cs.borderTopWidth) || 0)
    + markerTop - textarea.scrollTop
    // The marker's inline box can sit a little below the line's top when the
    // line height exceeds the font's; measure from the line, not the glyphs.
    - Math.max(0, (lineHeight - marker.offsetHeight) / 2);
  return { top, bottom: top + lineHeight };
}
