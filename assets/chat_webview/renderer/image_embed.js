/* How many attachments the grid has a layout for. Kept in step with
 * `maxMessageAttachments` in lib/core/models/chat_message.dart — anything past
 * this many is dropped rather than rendered into a layout that does not
 * exist. */
export const MAX_ATTACHMENTS = 4;

/* One attachment block per message, holding every image the message carries.
 *
 * It stays a single element on purpose: `updateMessage` lifts `.msg-image-
 * attachment` out of the body and puts it back around the re-rendered text,
 * the eye toggle covers the whole message (there is one `imageHidden` flag),
 * and the click handler resolves the picture the reader actually hit from the
 * `<img>` under the pointer. */
export function createImageAttachments(sources, hidden, icon) {
  const paths = (Array.isArray(sources) ? sources : [sources])
    .filter((src) => typeof src === 'string' && src)
    .slice(0, MAX_ATTACHMENTS);
  if (!paths.length) return null;

  const wrap = document.createElement('div');
  wrap.className = 'msg-image-attachment tavo-message-attachments';
  wrap.classList.add(`count-${paths.length}`);
  // The grid layouts start at two: one image keeps the free-size block it has
  // always had, so a portrait screenshot is not cropped into a square.
  if (paths.length > 1) wrap.classList.add('multi');

  for (const src of paths) {
    const img = document.createElement('img');
    img.src = src;
    img.alt = 'attachment';
    // loading="eager" (not "lazy"): an attachment sits at the bottom edge of
    // the WebView, where Android/iOS keep resizing the viewport around the
    // input bar. A lazy image there can be evaluated while the row is still
    // off-screen and never come back for it, so the picture shows as a broken
    // tag — the same reasoning as the generated and ext-block images.
    img.loading = 'eager';
    wrap.appendChild(img);
  }

  appendToggle(wrap, hidden, icon);
  return wrap;
}

/* The cards of the files a message carries, under its pictures. The model gets
 * each file as text; the page only knows the name and the size. The eye covers
 * the whole message, so it sits here only when there are no pictures to hold
 * it (`withToggle`). */
export function createFileAttachments(files, hidden, icon, withToggle) {
  const list = (Array.isArray(files) ? files : []).filter((f) => f && f.name);
  if (!list.length) return null;

  const wrap = document.createElement('div');
  wrap.className = 'msg-file-attachments';
  for (const file of list) {
    const card = document.createElement('div');
    card.className = 'msg-file';
    card.title = file.name;
    card.innerHTML = icon.doc;
    const name = document.createElement('span');
    name.className = 'msg-file-name';
    name.textContent = file.name;
    card.appendChild(name);
    const size = document.createElement('span');
    size.className = 'msg-file-size';
    size.textContent = formatSize(file.size);
    card.appendChild(size);
    wrap.appendChild(card);
  }
  if (withToggle) appendToggle(wrap, hidden, icon);
  else wrap.classList.toggle('image-hidden', !!hidden);
  return wrap;
}

function formatSize(bytes) {
  if (!(bytes > 0)) return '';
  if (bytes < 1024) return `${bytes} B`;
  if (bytes < 1024 * 1024) return `${Math.round(bytes / 1024)} KB`;
  return `${(bytes / 1024 / 1024).toFixed(1)} MB`;
}

function appendToggle(wrap, hidden, icon) {
  const toggle = document.createElement('div');
  toggle.className = 'image-ctx-toggle';
  toggle.dataset.action = 'toggle-image-hidden';
  wrap.appendChild(toggle);
  applyToggleState(wrap, toggle, hidden, icon);
}

// Re-applies the attachment's visibility state in place — used when Flutter
// pushes an `imageHidden` change through `updateMessage` instead of a full
// re-render. `hidden` means "not sent to the model"; the pictures themselves
// stay on screen either way.
export function setImageAttachmentHidden(wrap, hidden, icon) {
  if (!wrap) return;
  applyToggleState(wrap, wrap.querySelector('.image-ctx-toggle'), hidden, icon);
}

function applyToggleState(wrap, toggle, hidden, icon) {
  wrap.classList.toggle('image-hidden', !!hidden);
  if (!toggle) return;
  toggle.innerHTML = hidden ? icon.hidden : icon.eye;
  toggle.title = hidden ? 'Hidden from the model' : 'Sent to the model';
}
