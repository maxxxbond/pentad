// Settings window sizes and the reserved body room for settings list panels.

// The standard window sizes, in logical pixels, smallest first. Each one gives the page exactly one
// breakpoint with the navigation open: compact one column, regular two, large three.
export const WINDOW_SIZES = Object.freeze([
  Object.freeze({ id: 'compact', width: 960, height: 640 }),
  Object.freeze({ id: 'regular', width: 1200, height: 800 }),
  Object.freeze({ id: 'large', width: 1640, height: 960 }),
]);
// A window opens at the largest standard size that leaves this share of the screen free around it.
export const SCREEN_SHARE = 0.9;

// The standard size Settings opens at on a screen `{ width, height }` (logical pixels): the largest one
// that fits in 90 % of the screen, or on a screen too small for any, the compact size cut to the screen.
export function windowSize(screen) {
  if (!screen || !Number.isFinite(screen.width) || !Number.isFinite(screen.height)
      || screen.width <= 0 || screen.height <= 0) return null;
  const roomWidth = screen.width * SCREEN_SHARE;
  const roomHeight = screen.height * SCREEN_SHARE;
  let chosen = null;
  for (const size of WINDOW_SIZES)
    if (size.width <= roomWidth && size.height <= roomHeight) chosen = size;
  if (chosen) return { id: chosen.id, width: chosen.width, height: chosen.height };
  const smallest = WINDOW_SIZES[0];
  return { id: smallest.id, width: Math.min(smallest.width, Math.floor(screen.width)),
    height: Math.min(smallest.height, Math.floor(screen.height)) };
}

// Card heights are counted in rows: a single-line settings row is 44 px (Metrics.settingsRowMinHeight).
export const ROW = 44;

// The room a list panel's body keeps and the most it takes, in rows. The least is what the panel
// shows nearly empty (its empty or off state, or one or two entries), so the card does not jump when
// a list fills in; the most is a full list at a glance. Past that the list scrolls inside its card.
// A panel that is not here sizes to its content.
export const PANEL_ROOM = Object.freeze({
  wifi: [4, 8],
  'network-known-wifi': [2, 6],
  'network-vpn': [2, 5],
  'network-apps': [3, 8],
  'network-tethering': [2, 5],
  'bluetooth-devices': [2, 5],
  'bluetooth-nearby': [3, 6],
  'sound-outputs': [2, 5],
  mixer: [2, 6],
  'music-sources': [2, 5],
  'notification-apps': [3, 8],
  'important-notifications': [3, 8],
  'default-apps': [3, 8],
  'recommended-apps': [3, 8],
  calendars: [2, 6],
  snippets: [4, 10],
  modes: [4, 10],
  extensions: [3, 10],
  'hotkeys-shell': [0, 10],
  'hotkeys-capture': [0, 10],
  'hotkeys-text': [0, 10],
  'hotkeys-system': [0, 10],
  'hotkeys-tools': [0, 10],
  'ring-keys': [0, 10],
  'ring-pieces': [0, 10],
  'game-apps': [0, 8],
  'game-stores': [0, 8],
  'game-profiles': [0, 8],
  'game-adapters': [0, 8],
});

// A list of items as QML hands it over: a delegate's list arrives as a sequence, which
// Array.isArray does not take for an array.
function listOf(items) {
  if (!items || typeof items.length !== 'number') return [];
  const out = [];
  for (let i = 0; i < items.length; i++) if (items[i]) out.push(items[i]);
  return out;
}

// The body room of a section card, `{ min, max }` in pixels (0 for no limit): set for a card that
// holds one list panel, alone or after a few ordinary rows (a switch above the list), which count
// one row each. Cards of ordinary settings never scroll.
export function bodyRoom(items) {
  const list = listOf(items);
  const panels = list.filter(item => item.control === 'panel' && PANEL_ROOM[item.panel] !== undefined);
  if (panels.length !== 1 || list.some(item => item.control === 'panel' && item !== panels[0])) return { min: 0, max: 0 };
  const room = PANEL_ROOM[panels[0].panel];
  const rows = list.length - 1;
  return { min: (room[0] + (room[0] > 0 ? rows : 0)) * ROW, max: (room[1] + rows) * ROW };
}
