// The Settings window's sizes and the page grid inside it. Settings opens at one of a few standard
// window sizes and lays its page out at fixed breakpoints: cards keep one width, and whatever room a
// window has beyond a breakpoint becomes equal margins on both sides of the page, never wider cards.

// One card column, and the gap between cards across and down.
export const CARD_WIDTH = 440;
export const CARD_GAP = 16;
// The least margin on each side of the page.
export const PAGE_MARGIN = 24;
// The one-column layout is wider than a card: a single column of 440 would leave a narrow strip in a
// compact window, and one column never sits beside another, so nothing has to line up with it.
export const SINGLE_WIDTH = 640;

// The page breakpoints, widest first.
export const FRAMES = Object.freeze([
  Object.freeze({ columns: 3, width: 3 * CARD_WIDTH + 2 * CARD_GAP }),
  Object.freeze({ columns: 2, width: 2 * CARD_WIDTH + CARD_GAP }),
  Object.freeze({ columns: 1, width: SINGLE_WIDTH }),
]);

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

// The page's frame in a page area `pageWidth` wide: the widest breakpoint that fits with the least
// margin on both sides, its column count and the margin that centres it. A page that never shows more
// than `wanted` cards side by side takes no wider a frame than that, so a page of one card is one
// column in the middle of the window, not one card at the left of three empty columns. Below the
// one-column breakpoint the single column takes what is left, so a narrow window still shows the page.
export function pageFrame(pageWidth, wanted) {
  const width = Number.isFinite(pageWidth) ? Math.max(0, pageWidth) : 0;
  const most = Number.isFinite(wanted) && wanted >= 1 ? Math.floor(wanted) : Infinity;
  for (const frame of FRAMES) {
    if (frame.columns > most && frame.columns > 1) continue;
    if (frame.width + 2 * PAGE_MARGIN <= width)
      return { columns: frame.columns, width: frame.width, margin: Math.floor((width - frame.width) / 2) };
  }
  const single = Math.max(0, width - 2 * PAGE_MARGIN);
  return { columns: 1, width: single, margin: Math.floor((width - single) / 2) };
}

// The width of a card spanning `span` of the frame's columns.
export function cardWidth(frame, span) {
  if (!frame || frame.columns <= 1) return frame ? frame.width : 0;
  const count = Math.max(1, Math.min(frame.columns, Math.round(span) || 1));
  return count * CARD_WIDTH + (count - 1) * CARD_GAP;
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

// The body room of a section card, `{ min, max }` in pixels (0 for no limit): set only for a card
// that holds one list panel and nothing else, so rows of ordinary settings never scroll.
export function bodyRoom(items) {
<<<<<<< HEAD
  const list = Array.isArray(items) ? items : [];
  if (list.length !== 1 || list[0].control !== 'panel') return { min: 0, max: 0 };
  const room = PANEL_ROOM[list[0].panel];
=======
  // QML hands a delegate's list over as a sequence, which Array.isArray does not take for an array.
  const count = items && typeof items.length === 'number' ? items.length : 0;
  if (count !== 1 || !items[0] || items[0].control !== 'panel') return { min: 0, max: 0 };
  const room = PANEL_ROOM[items[0].panel];
>>>>>>> feat/settings-breakpoints
  return room ? { min: room[0] * ROW, max: room[1] * ROW } : { min: 0, max: 0 };
}
