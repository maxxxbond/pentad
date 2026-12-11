export function trayAvailability(items) {
  if (!Array.isArray(items)) return { kind: 'unavailable', reason: 'binding-missing' };
  return { kind: 'ready', value: { items } };
}

export function trayIconMode(value) {
  return value === 'color' || value === 'monochrome' || value === 'soft' ? value : 'soft';
}

export function trayTooltip(item) {
  if (!item) return '';
  return [item.tooltipTitle, item.tooltipDescription].filter(function(part) {
    return typeof part === 'string' && part.length > 0;
  }).join('\n');
}

// The tray drawer (layout.trayHidden): ids of tray icons the user moved behind the bar's arrow. Nothing is
// hidden on a clean install, so the bar shows every icon until the user moves the first one.
export const MAX_HIDDEN = 64;
// An icon that only changed its picture comes out of the drawer this long, and at most once per cooldown,
// so an icon that animates (a spinning sync arrow) cannot keep the bar moving.
export const CHANGE_POP_MS = 8000;
export const CHANGE_COOLDOWN_MS = 60000;

export function parseTrayHidden(value) {
  if (!Array.isArray(value)) return [];
  const result = [];
  for (const id of value) {
    if (typeof id === 'string' && id.length > 0 && id.length <= 256 && !result.includes(id)) result.push(id);
    if (result.length === MAX_HIDDEN) break;
  }
  return result;
}

// Moves the icon into the drawer, or back into the bar.
export function toggleTrayHidden(list, id) {
  const current = parseTrayHidden(list);
  if (typeof id !== 'string' || id.length === 0) return current;
  if (current.includes(id)) return current.filter(item => item !== id);
  return current.length >= MAX_HIDDEN ? current : current.concat([id]);
}

// Splits the tray into what the bar shows. items: [{ id, attention }] in tray order; popped: ids whose picture
// changed a moment ago. A hidden icon that asks for attention, or was just popped, stands outside the drawer
// next to the arrow; the rest of the hidden ones are the drawer. Returns ids in tray order:
// { drawer, out, shown } where `out` sits between the drawer and the arrow.
export function trayPartition(items, hidden, popped) {
  const hiddenIds = parseTrayHidden(hidden);
  const poppedIds = Array.isArray(popped) ? popped : [];
  const result = { drawer: [], out: [], shown: [] };
  for (const item of Array.isArray(items) ? items : []) {
    if (!item || typeof item.id !== 'string') continue;
    if (!hiddenIds.includes(item.id)) result.shown.push(item.id);
    else if (item.attention === true || poppedIds.includes(item.id)) result.out.push(item.id);
    else result.drawer.push(item.id);
  }
  return result;
}

// When an icon's picture changed at `now`: record is { until, last } from the previous pop (or null).
// Returns the new record, or the old one when the icon popped out less than a cooldown ago.
export function popOnChange(record, now) {
  const last = record && Number.isFinite(record.last) ? record.last : -Infinity;
  if (now - last < CHANGE_COOLDOWN_MS) return record || null;
  return { until: now + CHANGE_POP_MS, last: now };
}
