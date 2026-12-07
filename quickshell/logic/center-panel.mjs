// The center panel: the island's menu, one surface with cards on a grid of square cells. Qt-free.
//
// The Stash sits in the middle, two cells wide and three tall. Beside it stand bands, each two cells
// wide: the left bands grow outward to the left, the right bands to the right. A band stacks its
// cards from the top: a small card takes one cell and the next small card fills the cell beside it,
// every other card spans the band. A card whose source is missing (no player, nothing to send with) takes
// no cells, the cards below it move up, and a band left empty is gone. The panel is the box of all
// the cells, so it widens and shrinks by whole bands and stays centred under the island.

export const CELL = 144;
export const GAP = 12;
export const BAND = 2;
export const STASH_ROWS = 3;

export const SIZES = Object.freeze({
  S: Object.freeze({ width: 1, height: 1 }),
  M: Object.freeze({ width: 2, height: 1 }),
  L: Object.freeze({ width: 2, height: 2 }),
  XL: Object.freeze({ width: 2, height: 3 }),
  // The full player: three cells square, its band three cells wide.
  XXL: Object.freeze({ width: 3, height: 3 }),
});

// Every built-in card and the sizes it can be drawn at; the first one is its default.
export const CARDS = Object.freeze({
  stash: Object.freeze(['XL']),
  music: Object.freeze(['XXL']),
  focus: Object.freeze(['S']),
  send: Object.freeze(['S']),
  'sound-mix': Object.freeze(['M', 'L']),
  calendar: Object.freeze(['L']),
  weather: Object.freeze(['S']),
  event: Object.freeze(['S']),
});

export function defaultLayout() {
  return {
    left: [[{ id: 'music', size: 'XXL' }], [{ id: 'focus', size: 'S' }, { id: 'send', size: 'S' }, { id: 'sound-mix', size: 'M' }]],
    right: [[{ id: 'calendar', size: 'L' }, { id: 'weather', size: 'S' }, { id: 'event', size: 'S' }]],
  };
}

function cleanCard(item, seen) {
  if (!item || typeof item !== 'object' || typeof item.id !== 'string') return null;
  const sizes = CARDS[item.id];
  if (!sizes || item.id === 'stash' || seen[item.id]) return null;
  seen[item.id] = true;
  return { id: item.id, size: sizes.indexOf(item.size) >= 0 ? item.size : sizes[0] };
}

// The layout with some cards drawn at another size they allow, as `{ id: size }`. A card that needs
// more room for what it shows right now (three sound roles do not fit one row of cells) asks here.
export function resize(layout, sizes) {
  const clean = normalizeLayout(layout);
  const swap = band => band.map(card => {
    const wanted = sizes && sizes[card.id];
    return wanted && CARDS[card.id].indexOf(wanted) >= 0 ? { id: card.id, size: wanted } : card;
  });
  return { left: clean.left.map(swap), right: clean.right.map(swap) };
}

// A stored layout made safe: unknown cards, the Stash and repeats are dropped, unknown sizes fall back
// to the card's default, empty bands go. Anything that is not a layout is the default layout.
export function normalizeLayout(value) {
  if (!value || typeof value !== 'object' || (!Array.isArray(value.left) && !Array.isArray(value.right))) return defaultLayout();
  const seen = {};
  const side = bands => (Array.isArray(bands) ? bands : [])
    .map(band => (Array.isArray(band) ? band : []).map(item => cleanCard(item, seen)).filter(Boolean))
    .filter(band => band.length > 0);
  return { left: side(value.left), right: side(value.right) };
}

// Cells of one band, top to bottom: { id, size, column (0 or 1), row, width, height } in cells.
export function packBand(cards) {
  const placed = [];
  let row = 0;
  let halfOpen = false;
  for (const card of cards) {
    const size = SIZES[card.size] || SIZES.S;
    if (size.width === 1) {
      placed.push({ id: card.id, size: card.size, column: halfOpen ? 1 : 0, row, width: 1, height: size.height });
      if (halfOpen) row += size.height;
      halfOpen = !halfOpen;
      continue;
    }
    if (halfOpen) {
      row += 1;
      halfOpen = false;
    }
    placed.push({ id: card.id, size: card.size, column: 0, row, width: size.width, height: size.height });
    row += size.height;
  }
  return { cards: placed, rows: row + (halfOpen ? 1 : 0) };
}

const bandColumns = band => band.reduce((most, card) => Math.max(most, (SIZES[card.size] || SIZES.S).width), BAND);
const cellsWidth = cells => cells * CELL + Math.max(0, cells - 1) * GAP;

// The bands that fit in `room` pixels beside the Stash: the outermost ones go first, taking turns
// from the side with more bands so the Stash stays as central as it can.
function fitBands(left, right, room) {
  let l = left.slice();
  let r = right.slice();
  const width = () => cellsWidth(BAND + l.concat(r).reduce((sum, band) => sum + bandColumns(band), 0));
  while (l.length + r.length > 0 && width() > room) {
    if (l.length >= r.length) l = l.slice(0, -1);
    else r = r.slice(0, -1);
  }
  return { left: l, right: r };
}

// The panel to draw. `available` says which cards have something to show (a card missing from it is
// shown); `maxWidth` is the room for the grid in pixels. Returns the grid size in cells and pixels and
// every card's box in pixels, the Stash included.
export function panelLayout(layout, available, maxWidth) {
  const shown = id => !available || available[id] !== false;
  const clean = normalizeLayout(layout);
  const keep = bands => bands.map(band => band.filter(card => shown(card.id))).filter(band => band.length > 0);
  const room = Number.isFinite(maxWidth) && maxWidth > 0 ? maxWidth : Infinity;
  const fitted = fitBands(keep(clean.left), keep(clean.right), room);
  const order = fitted.left.slice().reverse().concat([null], fitted.right);
  // A band is two cells wide, or as wide as its widest card.
  const widths = order.map(band => band ? bandColumns(band) : BAND);
  const starts = widths.map((width, index) => widths.slice(0, index).reduce((sum, w) => sum + w, 0));
  const columns = widths.reduce((sum, w) => sum + w, 0);
  const packed = order.map(band => band ? packBand(band) : { cards: [{ id: 'stash', size: 'XL', column: 0, row: 0, width: 2, height: STASH_ROWS }], rows: STASH_ROWS });
  const rows = packed.reduce((most, band) => Math.max(most, band.rows), STASH_ROWS);
  const px = cells => cells * CELL + Math.max(0, cells - 1) * GAP;
  const cards = [];
  packed.forEach((band, index) => {
    band.cards.forEach(card => {
      const column = starts[index] + card.column;
      cards.push({
        id: card.id,
        size: card.size,
        column,
        row: card.row,
        x: column * (CELL + GAP),
        y: card.row * (CELL + GAP),
        width: px(card.width),
        height: px(card.height),
      });
    });
  });
  return { columns, rows, width: px(columns), height: px(rows), cards };
}

// The weather card follows the first weather widget the user placed: its settings carry the city.
export function weatherSettings(layoutDocument) {
  const widgets = layoutDocument && Array.isArray(layoutDocument.widgets) ? layoutDocument.widgets : [];
  const item = widgets.find(widget => widget && widget.moduleId === 'pentad.weather' && widget.enabled !== false
    && widget.settings && typeof widget.settings === 'object');
  return item ? item.settings : null;
}

function eventTime(value, allDay) {
  if (allDay && typeof value === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(value)) {
    const parts = value.split('-').map(Number);
    return new Date(parts[0], parts[1] - 1, parts[2]).getTime();
  }
  const time = new Date(value).getTime();
  return Number.isFinite(time) ? time : NaN;
}

// The event the event card shows: the one going on now, else the next one that starts today or
// tomorrow. All-day events never take the card. `null` when there is none.
export function nextEvent(events, now) {
  const at = now instanceof Date ? now : new Date(now);
  const limit = new Date(at.getFullYear(), at.getMonth(), at.getDate() + 2).getTime();
  const timed = (Array.isArray(events) ? events : [])
    .filter(event => event && !event.allDay)
    .map(event => ({ event, start: eventTime(event.start, false), end: eventTime(event.end, false) }))
    .filter(item => Number.isFinite(item.start) && Number.isFinite(item.end) && item.end > at.getTime() && item.start < limit)
    .sort((a, b) => a.start - b.start);
  if (!timed.length) return null;
  const item = timed[0];
  return { title: String(item.event.title || ''), start: item.start, end: item.end,
    running: item.start <= at.getTime(), url: typeof item.event.url === 'string' ? item.event.url : '' };
}

// How the event card says when its event is: `{ source, args }` for the shell's text(), so the words
// stay translatable. Going on now, within the hour in minutes, later today at its time, else tomorrow.
export function eventWhen(event, now) {
  if (!event) return { source: '', args: {} };
  const at = now instanceof Date ? now : new Date(now);
  if (event.running) return { source: 'Now', args: {} };
  const minutes = Math.max(1, Math.ceil((event.start - at.getTime()) / 60000));
  if (minutes < 60) return { source: 'In {count} min', args: { count: minutes } };
  const start = new Date(event.start);
  const time = String(start.getHours()).padStart(2, '0') + ':' + String(start.getMinutes()).padStart(2, '0');
  return start.getDate() === at.getDate() ? { source: 'At {time}', args: { time } } : { source: 'Tomorrow, {time}', args: { time } };
}

// How files dropped on the send card leave the computer (interface.sendFiles).
export const SEND_METHODS = Object.freeze(['auto', 'kdeconnect', 'localsend', 'ask']);
export const SEND_DEFAULT = 'auto';

// Where a drop on the send card goes: 'phone' (KDE Connect to the paired phone), 'localsend' (the
// LocalSend app opens with the files, the user picks the device there), 'ask' (the card offers both)
// or '' (nothing can send, so the card is hidden). A choice that cannot work right now falls back to
// the one that can, so a drop never lands nowhere.
export function sendTarget(method, phoneCanShare, localSendInstalled) {
  const phone = !!phoneCanShare;
  const local = !!localSendInstalled;
  const chosen = SEND_METHODS.indexOf(method) >= 0 ? method : SEND_DEFAULT;
  if (chosen === 'ask' && phone && local) return 'ask';
  if (chosen === 'localsend' && local) return 'localsend';
  if (chosen === 'kdeconnect' && phone) return 'phone';
  if (phone) return 'phone';
  return local ? 'localsend' : '';
}
