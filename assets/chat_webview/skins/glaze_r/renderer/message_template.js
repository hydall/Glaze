export function roleKey(role) {
  if (role === 'user') return 'user';
  if (role === 'system') return 'system';
  return 'char';
}

export function isUserRole(role) {
  return role === 'user';
}

export function memoryStatusClass(status) {
  const s = (status || '').toLowerCase();
  if (s === 'mem') return 'covered';
  if (s === 'pending') return 'pending';
  if (s === 'draft') return 'draft-memory';
  if (s === 'stale') return 'stale';
  if (s === 'rebuild') return 'needs-rebuild';
  return 'covered';
}

export function defaultName(role) {
  if (role === 'user') return 'You';
  if (role === 'system') return 'System';
  return 'Character';
}

export function formatTime(timestamp) {
  if (!timestamp) return '';
  const d = new Date(timestamp);
  const hh = String(d.getHours()).padStart(2, '0');
  const mm = String(d.getMinutes()).padStart(2, '0');
  return `${hh}:${mm}`;
}

export function formatDate(timestamp) {
  if (!timestamp) return null;
  const d = new Date(timestamp);
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
}

export function formatDateDisplay(dateStr) {
  const date = new Date(dateStr + 'T00:00:00');
  const today = new Date();
  const yesterday = new Date(today); yesterday.setDate(yesterday.getDate() - 1);
  if (date.toDateString() === today.toDateString()) return 'Today';
  if (date.toDateString() === yesterday.toDateString()) return 'Yesterday';
  const months = ['Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec'];
  return `${months[date.getMonth()]} ${date.getDate()}, ${date.getFullYear()}`;
}

export function parseGenTimeSeconds(genTime) {
  if (!genTime || typeof genTime !== 'string') return 0;
  const trimmed = genTime.trim();
  if (!trimmed || trimmed === '0s') return 0;
  const minMatch = trimmed.match(/(\d+(?:\.\d+)?)\s*m\b/i);
  const secMatch = trimmed.match(/(\d+(?:\.\d+)?)\s*s\b/i);
  if (!minMatch && !secMatch) return 0;
  const mins = minMatch ? parseFloat(minMatch[1]) : 0;
  const secs = secMatch ? parseFloat(secMatch[1]) : 0;
  const total = mins * 60 + secs;
  return Number.isFinite(total) && total > 0 ? total : 0;
}

export function formatTpsValue(tps) {
  if (!Number.isFinite(tps) || tps <= 0) return '';
  return `${tps.toFixed(1)} t/s`;
}

/* Tokens per second, counted from the first token: `ttftMs` (the wait for
 * the model to start, part of `genTime`) is left out so a slow start does not
 * read as slow generation. Without a usable `ttftMs` — older messages, or a
 * time that was not measured from a stream — the whole `genTime` is used. */
export function computeTps(genTime, tokenCount, ttftMs) {
  if (!tokenCount || tokenCount <= 0) return '';
  const total = parseGenTimeSeconds(genTime);
  if (total <= 0) return '';
  const wait = Number.isFinite(ttftMs) && ttftMs > 0 ? ttftMs / 1000 : 0;
  const streaming = total - wait;
  const seconds = streaming >= 0.1 ? streaming : total;
  return formatTpsValue(tokenCount / seconds);
}
