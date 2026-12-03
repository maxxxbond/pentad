// Captures pinned on top of the desktop. A pin is a picture in its own small layer window on one
// output, placed where the area was taken, which can be moved, zoomed and closed. Pins live for the
// session only: the picture is a private file in the runtime directory, removed when the pin closes.
export const MAX_PINS = 12;
export const MIN_SCALE = 0.25;
export const MAX_SCALE = 4;
// How much of a pin always stays on its output, so it can be dragged back.
export const KEEP_VISIBLE = 48;

const PIN_FILE = /\/pentad-pins\/pin-[0-9a-f]{32}\.png$/;
const isObject = value => value !== null && typeof value === 'object' && !Array.isArray(value);
const finite = value => typeof value === 'number' && Number.isFinite(value);

export function isPinFile(path) {
  return typeof path === 'string' && path.startsWith('/') && !path.includes('\0') && path.length <= 4096
    && !path.includes('/../') && PIN_FILE.test(path);
}

function clamp(value, low, high) {
  return Math.min(high, Math.max(low, value));
}

// Keeps at least KEEP_VISIBLE pixels (or the whole pin, when smaller) inside the output.
export function placePin(pin, screen) {
  const width = pin.width * pin.scale;
  const height = pin.height * pin.scale;
  if (!isObject(screen) || !(screen.width > 0) || !(screen.height > 0)) return Object.assign({}, pin);
  const keepX = Math.min(KEEP_VISIBLE, width);
  const keepY = Math.min(KEEP_VISIBLE, height);
  return Object.assign({}, pin, {
    x: Math.round(clamp(pin.x, keepX - width, screen.width - keepX)),
    y: Math.round(clamp(pin.y, 0, screen.height - keepY)),
  });
}

// `entry`: { id, path, output, x, y, width, height } in the output's logical pixels. The newest pin
// is last, so it is drawn on top; past MAX_PINS the oldest gives way. Returns the same list when
// the entry is unusable.
export function addPin(pins, entry, screen) {
  const list = Array.isArray(pins) ? pins : [];
  if (!isObject(entry) || typeof entry.id !== 'string' || !entry.id || !isPinFile(entry.path)
      || typeof entry.output !== 'string' || !entry.output
      || !finite(entry.x) || !finite(entry.y) || !(entry.width >= 1) || !(entry.height >= 1)
      || list.some(pin => pin.id === entry.id || pin.path === entry.path)) return list;
  const pin = placePin({ id: entry.id, path: entry.path, output: entry.output, x: entry.x, y: entry.y,
    width: Math.round(entry.width), height: Math.round(entry.height), scale: 1 }, screen);
  return list.concat([pin]).slice(-MAX_PINS);
}

// The pins that fall out when one more is added (the caller removes their files).
export function overflow(pins) {
  const list = Array.isArray(pins) ? pins : [];
  return list.length >= MAX_PINS ? list.slice(0, list.length - MAX_PINS + 1) : [];
}

function update(pins, id, change) {
  const list = Array.isArray(pins) ? pins : [];
  const index = list.findIndex(pin => pin.id === id);
  if (index < 0) return list;
  const next = change(list[index]);
  if (!next) return list;
  const copy = list.slice();
  copy[index] = next;
  return copy;
}

export function movePin(pins, id, x, y, screen) {
  if (!finite(x) || !finite(y)) return Array.isArray(pins) ? pins : [];
  return update(pins, id, pin => placePin(Object.assign({}, pin, { x, y }), screen));
}

// Zooms by `factor` around the point (ax, ay) inside the pin, so what is under the pointer stays put.
export function zoomPin(pins, id, factor, ax, ay, screen) {
  if (!finite(factor) || factor <= 0) return Array.isArray(pins) ? pins : [];
  return update(pins, id, pin => {
    const scale = clamp(Math.round(pin.scale * factor * 100) / 100, MIN_SCALE, MAX_SCALE);
    if (scale === pin.scale) return null;
    const px = finite(ax) ? clamp(ax, 0, pin.width * pin.scale) : pin.width * pin.scale / 2;
    const py = finite(ay) ? clamp(ay, 0, pin.height * pin.scale) : pin.height * pin.scale / 2;
    const ratio = scale / pin.scale;
    return placePin(Object.assign({}, pin, { scale, x: pin.x + px - px * ratio, y: pin.y + py - py * ratio }), screen);
  });
}

// Back to the size it was taken at.
export function resetZoom(pins, id, screen) {
  return update(pins, id, pin => pin.scale === 1 ? null : placePin(Object.assign({}, pin, { scale: 1 }), screen));
}

export function removePin(pins, id) {
  const list = Array.isArray(pins) ? pins : [];
  const next = list.filter(pin => pin.id !== id);
  return next.length === list.length ? list : next;
}

// The pins of an output that is gone move to the first output still there, keeping their place.
export function rehome(pins, outputs) {
  const list = Array.isArray(pins) ? pins : [];
  const names = Array.isArray(outputs) ? outputs.filter(name => typeof name === 'string' && name) : [];
  if (!names.length) return list;
  let changed = false;
  const next = list.map(pin => {
    if (names.includes(pin.output)) return pin;
    changed = true;
    return Object.assign({}, pin, { output: names[0] });
  });
  return changed ? next : list;
}
