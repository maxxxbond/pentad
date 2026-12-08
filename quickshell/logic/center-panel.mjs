// The center panel: the island's menu, one sheet with no cards. Qt-free.
//
// The sheet has three floors, divided by hairlines that run through from top to bottom. The top floor
// holds the regions: list widgets (290 wide) and the player (420 wide) in the middle of them. Under the
// player sits either the song text or up to two small widgets. The second floor is the band of small
// widgets; its cells follow the regions above, so a divider below continues the one above: a list
// region gives one cell, the player gives two halves. The bottom floor is the Stash shelf. A widget
// with nothing to show takes no room, so the sheet narrows by whole regions and stays centred under
// the island.

export const LIST_WIDTH = 290;
export const PLAYER_WIDTH = 420;
export const HALF_WIDTH = PLAYER_WIDTH / 2;
export const LIST_HEIGHT = 252;
export const PLAYER_HEIGHT = 138;
export const UNDER_HEIGHT = LIST_HEIGHT - PLAYER_HEIGHT;
// A list beside a player with nothing under it is short: its header and two rows.
export const LIST_SHORT = 146;
export const LIST_HEADER = 44;
export const LIST_ROW = 48;

// The rows a list of `height` pixels holds under its header.
export function listRows(height) {
  return Math.max(1, Math.floor((Number(height) - LIST_HEADER) / LIST_ROW));
}
export const BAND_HEIGHT = 124;
export const SHELF_HEIGHT = 70;
// How many folded one-line widgets share one band cell.
export const LINES_PER_CELL = 3;

// The built-in widgets and the kind of place each takes.
export const WIDGETS = Object.freeze({
  agenda: 'list',
  focus: 'small',
  weather: 'small',
  send: 'small',
  'sound-mix': 'small',
});

export function defaultSheet() {
  return { left: [], right: ['agenda'], band: ['focus', 'weather', 'send'], under: ['sound-mix'] };
}

// A stored sheet made safe: unknown widgets, widgets in a place of the wrong kind and repeats are
// dropped. Anything that is not a sheet is the default sheet.
export function normalizeSheet(value) {
  if (!value || typeof value !== 'object' || !['left', 'right', 'band', 'under'].some(key => Array.isArray(value[key]))) return defaultSheet();
  const seen = {};
  const take = (list, kind) => (Array.isArray(list) ? list : []).filter(id => {
    if (typeof id !== 'string' || WIDGETS[id] !== kind || seen[id]) return false;
    seen[id] = true;
    return true;
  });
  return { left: take(value.left, 'list'), right: take(value.right, 'list'), band: take(value.band, 'small'), under: take(value.under, 'small') };
}

// The lists that fit in `room` pixels beside the player: the outermost go first, taking turns from the
// side with more lists so the player stays as central as it can.
function fitLists(left, right, fixed, room) {
  let l = left.slice();
  let r = right.slice();
  while (l.length + r.length > 0 && fixed + (l.length + r.length) * LIST_WIDTH > room) {
    if (l.length >= r.length) l = l.slice(1);
    else r = r.slice(0, -1);
  }
  return { left: l, right: r };
}

// The sheet to draw. `available` says which widgets have something to show (one missing from it is
// shown; `music` is the player, `stash` the shelf); `options.lyrics` puts the song text under the
// player; `options.underHeight` is the room the widgets under the player ask for, when it is more than
// the floor leaves; `options.listsEmpty` says the lists have no rows to show; `options.maxWidth` is the
// room in pixels. Every box is in pixels from the sheet's corner.
export function sheetLayout(sheet, available, options) {
  const shown = id => !available || available[id] !== false;
  const clean = normalizeSheet(sheet);
  const player = shown('music');
  const room = options && Number.isFinite(options.maxWidth) && options.maxWidth > 0 ? options.maxWidth : Infinity;
  const lists = fitLists(clean.left.filter(shown), clean.right.filter(shown), player ? PLAYER_WIDTH : 0, room);
  const regions = [];
  let x = 0;
  const add = (id, kind, width) => {
    regions.push({ id, kind, x, width });
    x += width;
  };
  // Without the player a lone list takes its width, so the band under it keeps two whole cells
  // instead of folding its widgets into lines.
  const lone = !player && lists.left.length + lists.right.length === 1 && room >= PLAYER_WIDTH;
  const listWidth = lone ? PLAYER_WIDTH : LIST_WIDTH;
  lists.left.forEach(id => add(id, 'list', listWidth));
  if (player) add('music', 'player', PLAYER_WIDTH);
  lists.right.forEach(id => add(id, 'list', listWidth));

  // The band's cells continue the dividers above; with no region at all the band stands alone.
  // The room under the player always has something for the song text to cover: its own widgets
  // (the sound mix), or else the first two widgets of the band move up into it.
  let small = clean.band.filter(shown);
  let underWidgets = clean.under.filter(shown).slice(0, 2);
  if (player && !underWidgets.length) {
    underWidgets = small.slice(0, 2);
    small = small.slice(underWidgets.length);
  }
  const slots = [];
  regions.forEach(region => {
    if (region.kind === 'player' || region.width === PLAYER_WIDTH) slots.push({ x: region.x, width: HALF_WIDTH }, { x: region.x + HALF_WIDTH, width: HALF_WIDTH });
    else slots.push({ x: region.x, width: region.width });
  });
  if (!slots.length) small.slice(0, 4).forEach((id, index) => slots.push({ x: index * HALF_WIDTH, width: HALF_WIDTH }));
  // With nothing else to show the sheet is still as wide as the player, for the shelf.
  const width = slots.length ? slots[slots.length - 1].x + slots[slots.length - 1].width : shown('stash') ? PLAYER_WIDTH : 0;
  const cells = [];
  if (small.length && slots.length) {
    const whole = small.length > slots.length ? slots.length - 1 : small.length;
    for (let index = 0; index < whole; index++) {
      // The last widget takes the cells nobody else needs.
      const last = index === small.length - 1;
      cells.push({ id: small[index], x: slots[index].x, width: last ? width - slots[index].x : slots[index].width, lines: [] });
    }
    if (small.length > slots.length) {
      const slot = slots[slots.length - 1];
      cells.push({ id: '', x: slot.x, width: slot.width, lines: small.slice(whole, whole + LINES_PER_CELL) });
    }
  }

  const listShown = regions.some(region => region.kind === 'list');
  const playerRegion = regions.find(region => region.kind === 'player') || null;
  const underKind = !playerRegion ? 'none' : options && options.lyrics ? 'lyrics' : underWidgets.length ? 'cells' : 'none';
  const wanted = underKind === 'cells' && underWidgets.includes('sound-mix') && options && Number.isFinite(options.underHeight) ? options.underHeight : 0;
  const underHeight = underKind !== 'none' ? Math.max(UNDER_HEIGHT, wanted) : 0;
  // Lists with nothing to show stand as low as their header and two rows, not a floor of empty room.
  const listHeight = options && options.listsEmpty ? LIST_SHORT : LIST_HEIGHT;
  const topHeight = playerRegion ? Math.max(PLAYER_HEIGHT + underHeight, listShown ? LIST_SHORT : 0) : listShown ? listHeight : 0;
  const under = { kind: underKind, x: playerRegion ? playerRegion.x : 0, y: PLAYER_HEIGHT, width: PLAYER_WIDTH, height: underHeight,
    cells: underKind === 'cells' ? underWidgets.map((id, index) => ({ id, x: playerRegion.x + (underWidgets.length === 1 ? 0 : index * HALF_WIDTH),
      width: underWidgets.length === 1 ? PLAYER_WIDTH : HALF_WIDTH })) : [] };
  const bandHeight = cells.length ? BAND_HEIGHT : 0;
  const shelfHeight = shown('stash') && width > 0 ? SHELF_HEIGHT : 0;

  // Hairlines: between regions, between the floors, under the player and between the cells.
  const dividers = [];
  regions.slice(1).forEach(region => dividers.push({ x: region.x, y: 0, width: 1, height: topHeight }));
  if (underKind !== 'none') dividers.push({ x: under.x, y: PLAYER_HEIGHT, width: PLAYER_WIDTH, height: 1 });
  under.cells.slice(1).forEach(cell => dividers.push({ x: cell.x, y: PLAYER_HEIGHT, width: 1, height: underHeight }));
  if (bandHeight && topHeight) dividers.push({ x: 0, y: topHeight, width, height: 1 });
  cells.slice(1).forEach(cell => dividers.push({ x: cell.x, y: topHeight, width: 1, height: bandHeight }));
  if (shelfHeight && topHeight + bandHeight) dividers.push({ x: 0, y: topHeight + bandHeight, width, height: 1 });

  return {
    width,
    height: topHeight + bandHeight + shelfHeight,
    regions: regions.map(region => Object.assign({ y: 0, height: region.kind === 'player' ? PLAYER_HEIGHT : topHeight }, region)),
    under,
    band: { y: topHeight, height: bandHeight, cells },
    shelf: { x: 0, y: topHeight + bandHeight, width, height: shelfHeight },
    dividers,
  };
}

const pad2 = value => String(value).padStart(2, '0');

// The agenda list, tab by tab. Today: the timed events still ahead today (the running one first) and
// the day's all-day events. Soon: what starts within a week, today included. Each row is
// `{ id, title, start, end, allDay, next }`; `next` marks the one to notice.
export function agendaRows(events, now, tab, limit) {
  const at = now instanceof Date ? now : new Date(now);
  const dayStart = new Date(at.getFullYear(), at.getMonth(), at.getDate()).getTime();
  const span = tab === 'soon' ? 7 : 1;
  const until = new Date(at.getFullYear(), at.getMonth(), at.getDate() + span).getTime();
  const rows = (Array.isArray(events) ? events : [])
    .filter(event => event && typeof event === 'object')
    .map(event => ({ id: String(event.id || event.title || ''), title: String(event.title || ''), allDay: event.allDay === true,
      start: eventTime(event.start, event.allDay === true), end: eventTime(event.end, event.allDay === true) }))
    .filter(row => Number.isFinite(row.start) && Number.isFinite(row.end) && row.start < until
      && (row.allDay ? row.end > dayStart : row.end > at.getTime()))
    .sort((a, b) => a.start - b.start || Number(b.allDay) - Number(a.allDay));
  const first = rows.find(row => !row.allDay);
  const count = Number.isFinite(limit) && limit > 0 ? limit : rows.length;
  return rows.slice(0, count).map(row => Object.assign(row, { next: row === first }));
}

// What stands in a row's time column: `{ source, args }` for the shell's text(), or an empty source
// with the clock time in `args.time`. The clock time today, the weekday on another day, "All day" for
// an all-day event of today.
export const WEEKDAYS = Object.freeze(['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat']);
export function agendaTime(row, now) {
  const at = now instanceof Date ? now : new Date(now);
  const start = new Date(row.start);
  const today = start.getFullYear() === at.getFullYear() && start.getMonth() === at.getMonth() && start.getDate() === at.getDate();
  if (!today && row.start > at.getTime()) return { source: WEEKDAYS[start.getDay()], args: {} };
  if (row.allDay) return { source: 'All day', args: {} };
  return { source: '', args: { time: pad2(start.getHours()) + ':' + pad2(start.getMinutes()) } };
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

// The focus widget's band: pulling its knob to the right picks a length, a tick for every step.
export const PULL = Object.freeze({ min: 5, max: 90, step: 5, slack: 6 });
export const PULL_TICKS = (PULL.max - PULL.min) / PULL.step + 1;

// The minutes a pull of `distance` pixels along a band of `travel` pixels picks, or 0 when the knob
// barely moved: that is a press, and a press starts the usual length.
export function pullMinutes(distance, travel) {
  const moved = Number(distance), room = Number(travel);
  if (!(moved > PULL.slack) || !(room > 0)) return 0;
  const share = Math.min(1, (moved - PULL.slack) / Math.max(1, room - PULL.slack));
  const steps = Math.round(share * (PULL_TICKS - 1));
  return PULL.min + steps * PULL.step;
}

// Where along the band `minutes` stand, 0 to 1: the knob's place while pulling, and the lit part of
// the band while the session runs down.
export function pullShare(minutes) {
  const value = Number(minutes);
  if (!Number.isFinite(value) || value <= 0) return 0;
  return Math.max(0, Math.min(1, (value - PULL.min) / (PULL.max - PULL.min)));
}
