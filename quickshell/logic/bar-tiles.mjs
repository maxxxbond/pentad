// Control center tiles the user pinned to the bar (layout.barTiles): a list of tile keys, in the order
// they were pinned. The level sliders (brightness, volume, microphone) already have their own bar
// icons, and Capture is a bar tool, so those cannot be pinned.
export const PINNABLE = Object.freeze(['network', 'bluetooth', 'vpn', 'airplane', 'inhibit', 'overnight', 'night',
  'dnd', 'energy', 'appearance', 'tailscale']);
export const MAX_TILES = 6;
// Tiles whose state comes from the quick settings service, which refreshes only while someone holds it.
const POLLED = Object.freeze(['bluetooth', 'vpn', 'airplane', 'night']);

export function canPin(key) {
  return PINNABLE.includes(String(key));
}

// A saved list, cleaned: known keys only, once each, at most MAX_TILES. Anything else is [].
export function parseBarTiles(value) {
  if (!Array.isArray(value)) return [];
  const result = [];
  for (const key of value) {
    if (typeof key === 'string' && canPin(key) && !result.includes(key)) result.push(key);
    if (result.length === MAX_TILES) break;
  }
  return result;
}

// Pins the tile at the end, or unpins it. A full bar pins nothing more.
export function toggleBarTile(list, key) {
  const current = parseBarTiles(list);
  if (!canPin(key)) return current;
  if (current.includes(key)) return current.filter(item => item !== key);
  return current.length >= MAX_TILES ? current : current.concat([key]);
}

export function needsPolling(list) {
  return parseBarTiles(list).some(key => POLLED.includes(key));
}
