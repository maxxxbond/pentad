// Text tools that answer at once, without opening the Tools panel: a hotkey takes the selected text
// (or the clipboard), the result goes to the clipboard and the island says what happened.
// Translation goes through the file tool helper instead (a network request), see services/InstantText.qml.
// Qt-free; English source text, translated by the caller.
import { autoDecode, convertCase, convertColor, convertTimestamp } from './text-tools.mjs';
import { cleanText, formatJson, utf8Length } from './tool-catalog.mjs';

export const MAX_BYTES = 262144;
export const KINDS = Object.freeze(['translate', 'clean', 'upper', 'lower', 'title', 'decode', 'json', 'color', 'timestamp']);

const fail = reason => ({ ok: false, reason: reason });

// { ok: true, value, title } with the text to copy and the island's line, or { ok: false, reason }.
export function transform(kind, input, now) {
  const text = typeof input === 'string' ? input : '';
  if (!text.trim()) return fail('Select some text first');
  if (utf8Length(text) > MAX_BYTES) return fail('The text is too long');
  switch (kind) {
    case 'clean': return { ok: true, value: cleanText(text), title: 'Cleaned text copied' };
    case 'upper': case 'lower': case 'title': {
      const r = convertCase(kind, text);
      return r.ok ? { ok: true, value: r.value, title: 'Converted text copied' } : fail(r.reason);
    }
    case 'decode': {
      const r = autoDecode(text, now);
      return r.ok ? { ok: true, value: r.value, title: 'Decoded text copied' } : fail('Could not detect an encoding');
    }
    case 'json': {
      const r = formatJson(text);
      return r.ok ? { ok: true, value: r.value, title: 'Formatted JSON copied' } : fail('This is not valid JSON');
    }
    case 'color': {
      const r = convertColor(text.trim());
      if (!r.ok) return fail('This is not a colour');
      return { ok: true, value: /^#/.test(text.trim()) ? r.value.rgb : r.value.hex, title: 'Colour copied' };
    }
    case 'timestamp': {
      const r = convertTimestamp(text.trim(), now);
      if (!r.ok) return fail('This is not a date or Unix time');
      const pick = id => (r.value.find(row => row.id === id) || {}).value || '';
      return { ok: true, value: /^[+-]?\d+(\.\d+)?$/.test(text.trim()) ? pick('local') : pick('seconds'), title: 'Time copied' };
    }
    default: return fail('Unknown text tool');
  }
}

// A one-line look at a result for the island: the first line, at most `limit` characters.
export function preview(value, limit = 48) {
  const line = String(value || '').split('\n').map(part => part.trim()).filter(Boolean)[0] || '';
  return line.length > limit ? line.slice(0, limit - 1).replace(/\s+$/, '') + '…' : line;
}
