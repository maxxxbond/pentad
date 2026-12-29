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

// About how tall a section's card is, in rows, to share cards among columns before they are drawn:
// a heading, a row per setting, a list panel's ceiling, a few rows for any other panel or editor.
export function sectionRows(section) {
  const items = listOf(section && section.items);
  const room = bodyRoom(items);
  if (room.max > 0) return 1 + room.max / ROW;
  let rows = 1;
  const tiles = section && section.tiles === true
    ? items.filter(item => item.control === 'toggle' && item.icon !== undefined).length : 0;
  if (tiles) rows += 2 * Math.ceil(tiles / 3);
  for (const item of items) {
    if (tiles && item.control === 'toggle' && item.icon !== undefined) continue;
    if (item.rare === true) continue;
    rows += item.control === 'panel' ? 4 : ['chips', 'cards', 'steps', 'costCards', 'swatches', 'color'].includes(item.control) ? 2 : 1;
  }
  return rows;
}

// The page's cards in reading order as blocks: a card with its own grid (`wide(section)`) spans the
// frame on its own, and the cards between two of them are shared among `columns` columns, each card
// to the column that is shortest so far (the leftmost on a tie), so the columns end close together
// and no card is stretched to its neighbour's height. Within a column the order stays the page's.
export function masonry(sections, columns, wide) {
  const count = Math.max(1, Math.floor(columns) || 1);
  const isWide = typeof wide === 'function' ? wide : () => false;
  const blocks = [];
  let open = null;
  for (const section of listOf(sections)) {
    if (isWide(section)) {
      open = null;
      blocks.push({ wide: true, sections: [section] });
      continue;
    }
    if (!open) {
      open = { wide: false, columns: Array.from({ length: count }, () => []), heights: Array(count).fill(0) };
      blocks.push(open);
    }
    let target = 0;
    for (let i = 1; i < count; i++) if (open.heights[i] < open.heights[target]) target = i;
    open.columns[target].push(section);
    open.heights[target] += sectionRows(section.source || section) + 0.4;
  }
  return blocks.map(block => block.wide ? block : { wide: false, columns: block.columns });
}
