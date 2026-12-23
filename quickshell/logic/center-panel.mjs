// The center panel: the island's menu, one sheet with no cards. Qt-free.
//
// The sheet has three floors, divided by hairlines that run through from top to bottom. The top floor
// holds the regions: list widgets (290 wide) and the player (420 wide) in the middle of them. Under the
// player sits either the song text or up to two small widgets. The second floor is the band of small
// widgets; its cells follow the regions above, so a divider below continues the one above: a list
// region gives one cell, the player gives two halves. The bottom floor is the Stash shelf. A widget
// with nothing to show takes no room, so the sheet narrows by whole regions and stays centred under
// the island.

import { formatTimer } from './clock.mjs';
import { causeText } from './game-diagnostics.mjs';
import { dayKey } from './organizer.mjs';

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

// What the island's panel shows by default: only what goes on now (the player, the sound mix, a running
// focus session). The calendar and tasks live in the right panel, the Stash and sending in the left one;
// a sheet can still place the agenda, the weather or the send widget.
export function nowSheet() {
  return { left: [], right: [], band: ['focus'], under: ['sound-mix'] };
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
// LocalSend app opens with the files, the user picks the device there), 'ask' (the card offers both),
// 'blocked' (no phone because the firewall keeps KDE Connect out: the card offers to let it in) or ''
// (nothing can send, so the card is hidden). A choice that cannot work right now falls back to the one
// that can, so a drop never lands nowhere.
export function sendTarget(method, phoneCanShare, localSendInstalled, phoneBlocked) {
  const phone = !!phoneCanShare;
  const local = !!localSendInstalled;
  const chosen = SEND_METHODS.indexOf(method) >= 0 ? method : SEND_DEFAULT;
  if (chosen === 'ask' && phone && local) return 'ask';
  if (chosen === 'localsend' && local) return 'localsend';
  if (chosen === 'kdeconnect' && phone) return 'phone';
  if (phone) return 'phone';
  if (phoneBlocked && chosen !== 'localsend') return 'blocked';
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

// ---------------------------------------------------------------------------------------------------
// Cards (2026-12-09): the island's menu is built from the control center's own parts, one card per
// widget on the panel, 8 px apart. The content sets the size instead of a fixed grid:
// - the player card stands in the middle and grows by the song text when that is on;
// - a list card is as tall as its rows (an empty list is its header and one line);
// - small widgets first fill the room left beside the player under the lists, then make rows of up to
//   four below; the last card of a side column grows to the player's bottom so the edges line up;
// - the Stash runs along the bottom.
// Nothing is shown for a widget with nothing to show, and the panel shrinks with it.
export const GAP = 8;
export const SMALL_HEIGHT = 124;
export const LIST_EMPTY = LIST_HEADER + 40;
export const LIST_MAX_ROWS = 4;

// Keep the full count distinct from the rows in the glance. The overflow route lands on
// the first omitted occurrence's day; a still-running event from yesterday lands on today.
export function agendaPreview(events, now, tab) {
  const all = agendaRows(events, now, tab);
  const rows = all.slice(0, LIST_MAX_ROWS);
  const next = all[rows.length];
  const targetDay = next ? dayKey(new Date(Math.max(next.start, new Date(now).getTime()))) : '';
  return {rows, total:all.length, hidden:all.length - rows.length, targetDay};
}

// The song text inside the player: as tall as makes the player two small widgets high, so two of them
// stand beside it exactly.
export const LYRICS_HEIGHT = 2 * SMALL_HEIGHT + GAP - PLAYER_HEIGHT;
export const BAND_COLUMNS = 4;

// The island's activities that get a scene of their own in the notch, most urgent first: what needs
// you, then a recording or a shared screen, a running game, a focus session, the timer, then work (a
// tool, colours, downloads, file jobs). Music has its player, and passing notices (a result, a device)
// stay on the island.
export const PROCESS_MAX = 4;
const PROCESS_ORDER = Object.freeze(['game-crash', 'game-lag', 'game-missed', 'recording', 'screen-share', 'game', 'focus', 'focus-break', 'timer', 'tool', 'recolor',
  'downloads', 'file-jobs']);
export function centerProcesses(activities) {
  const list = Array.isArray(activities) ? activities : [];
  return list.filter(item => item && PROCESS_ORDER.includes(item.kind))
    .map((item, index) => ({ item, index }))
    .sort((a, b) => PROCESS_ORDER.indexOf(a.item.kind) - PROCESS_ORDER.indexOf(b.item.kind) || a.index - b.index)
    .slice(0, PROCESS_MAX)
    .map(entry => entry.item);
}
export function opensScene(activity) {
  return !!activity && PROCESS_ORDER.includes(activity.kind);
}

// The row at the top of the notch: everything that runs now, the music first (also idle, while the
// player is kept to start music), then the processes most urgent first. One of them is shown below as
// its scene; the row lets you switch without closing anything. Keys are kinds: the island lists one
// activity of a kind.
export const TAB_HEIGHT = 32;
// The room between the notch's row items and between an item's foot and the card under it.
export const NOTCH_GAP = 8;
// `important` is the light of important notifications (logic/important.mjs importantLight): while
// something waits it is the row's last item, after everything that runs, and opens its own scene.
export function notchTabs(activities, music, important) {
  const tabs = music ? [{ key: 'music', kind: 'music', activity: null }] : [];
  for (const item of centerProcesses(activities)) tabs.push({ key: item.kind, kind: item.kind, activity: item });
  if (important && important.visible) tabs.push({ key: 'important', kind: 'important', activity: null, light: important });
  return tabs;
}
// What the notch can start, offered in the row after what runs, so the row is never one lonely tab:
// a press only opens it, as any item does, with its length and a Start button; Start starts it, and its
// own item (the session's, the timer's, the recording's) takes over. `runs` is the kind that shows once it runs; a starter steps aside while that runs.
export const NOTCH_STARTERS = Object.freeze([
  Object.freeze({ start: 'focus', label: 'Focus', icon: 'focus', runs: 'focus' }),
  Object.freeze({ start: 'timer', label: 'Timer', icon: 'activity/timer', runs: 'timer' }),
  Object.freeze({ start: 'recording', label: 'Record', icon: 'radio-button-checked', runs: 'recording' }),
]);
// The row holds at most this many items with its starters, so it never grows wider than the player.
export const NOTCH_ITEMS_MAX = 4;

// The notch on its way out of the bar and back. `shown` of `whole` px of it (the tab's part on the bar
// and the card) are out so far.
// The island makes room for the row ahead of the card: all of it by the time under half the notch is
// out, slowly enough that its neighbours are seen to step aside.
export const NOTCH_LEAD = 2.2;
const share = value => Math.max(0, Math.min(1, Number.isFinite(value) ? value : 0));
export function notchLead(shown, whole) {
    return whole > 0 ? share(NOTCH_LEAD * shown / whole) : 1;
}
// The row takes over from the island's own face in the second half of that lead (the face goes in the
// first), so the two never show through each other.
export function rowFace(lead) {
    return share(2 * lead - 1);
}
// The row's other items come in while the card passes the middle of its way, and go the same way back.
export function rowShare(shown, height) {
    return height > 0 ? share((shown / height - 0.4) / 0.4) : 1;
}
// How wide the row may show on the bar, centred, in px (-1: all of it): the room the island has made
// (`room` px wide, its capsule's ends `inset` px round), until the lead is whole.
export function barReveal(lead, room, inset, width) {
    if (!(lead < 1) || !(room > 0) || !(width > 0)) return -1;
    return Math.max(0, Math.min(width, room - 2 * Math.max(0, inset || 0)));
}
// The row with its starters: those this shell can start (`can[start]`) and that do not run now
// (`running[start]`, or an item of their kind), in the room left up to NOTCH_ITEMS_MAX. They stand
// before the important light, which stays last. A row with nothing that runs gets none.
export function withStarters(tabs, can = {}, running = {}) {
  const list = Array.isArray(tabs) ? tabs : [];
  if (!list.length) return list;
  const kinds = list.map(tab => tab.kind);
  const room = NOTCH_ITEMS_MAX - list.length;
  const starters = NOTCH_STARTERS
    .filter(item => can && can[item.start] && !(running && running[item.start]) && kinds.indexOf(item.runs) < 0)
    .slice(0, Math.max(0, room))
    .map(item => ({ key: `start-${item.start}`, kind: 'start', start: item.start, label: item.label, icon: item.icon,
      activity: { kind: 'start', start: item.start } }));
  if (!starters.length) return list;
  const last = list[list.length - 1].kind === 'important' ? list.length - 1 : list.length;
  return list.slice(0, last).concat(starters, list.slice(last));
}
// Which scene the notch shows: the one asked for while it is still in the row (a starter too, once
// pressed), else the music, else the most urgent process. A starter is never shown by itself.
export function notchScene(tabs, requested) {
  const all = Array.isArray(tabs) ? tabs : [];
  if (requested && all.some(tab => tab.key === requested)) return requested;
  const list = all.filter(tab => tab.kind !== 'start');
  return list.length ? list[0].key : 'music';
}

const sceneEnglish = source => String(source);
// What a recording takes in, by capture.mjs recordingAudioModes.
const RECORDING_SOUND = Object.freeze({ system: 'With the system sound', microphone: 'With the microphone',
  both: 'With the system sound and the microphone', none: 'Without sound' });

const percent = value => `${Math.round(Math.max(0, Math.min(1, value)) * 100)}%`;

// A process's scene: the big number, how far along it is (0..1 or null) and up to three actions as
// { id, label, icon, tone } with tone 'primary', 'danger' or ''. `can` says which services are there:
// { replay, resume, stopRecording, timer, activity, notifications, steam }. Labels are English source
// text; `title` and `detail` (translated through `text`) replace the island's when set; `layout` is
// 'row', 'band' (focus or a timer, set and run down on a band) or 'centre' (a game); `art` a picture on disk; `wave` the live sound;
// `note` a line or two of small print under the row (a crash's line from the game's log).
export function sceneView(activity, can = {}, text = sceneEnglish) {
  if (!activity) return null;
  const actions = [];
  let hero = '', progress = null, title = '', detail = '', layout = 'row', art = '', wave = false, note = '';
  switch (activity.kind) {
    case 'recording':
      hero = formatTimer(activity.elapsedSeconds);
      title = activity.source === 'game' ? text('Recording the game') : text('Recording the screen');
      detail = RECORDING_SOUND[activity.audio] ? text(RECORDING_SOUND[activity.audio]) : '';
      // The sound going into the recording, live, so a silent take shows before it is too late.
      wave = activity.audio !== 'none';
      if (can.stopRecording) actions.push({ id: 'stop-recording', label: 'Stop', icon: 'activity/stop-circle', tone: 'danger' });
      break;
    case 'screen-share':
      hero = 'Live';
      break;
    case 'game':
      // The game in the middle with its clock, the replay first: what a person reaches for mid-match.
      layout = 'centre';
      hero = formatTimer(activity.elapsedSeconds);
      if (can.replay) actions.push({ id: 'save-replay', label: 'Save last 30 s', icon: 'activity/replay', tone: 'primary' });
      if (can.resume) actions.push({ id: 'resume-game', label: 'Back to the game', icon: 'activity/sports-esports', tone: can.replay ? '' : 'primary' });
      break;
    case 'game-crash':
      // The cause under the game's name, then the line of the log that gave it away.
      detail = causeText(activity.cause, activity.name, text);
      note = activity.evidence || '';
      if (can.report && activity.reportPath) {
        actions.push({ id: 'copy-game-report', label: 'Copy for report', icon: 'screenshot/content-copy', tone: 'primary' });
        actions.push({ id: 'open-game-report', label: 'Show log', icon: 'stash/open-in-new', tone: '' });
      }
      if (can.report) actions.push({ id: 'dismiss-game-report', label: 'Dismiss', icon: 'close', tone: '' });
      break;
    case 'game-lag':
      detail = causeText(activity.cause, activity.name, text);
      note = [activity.share > 0 && activity.share < 1 ? text('{percent}% of the stutters', { percent: Math.round(activity.share * 100) }) : '',
        activity.worstMs > 0 ? text('Worst frame {ms} ms', { ms: activity.worstMs }) : ''].filter(Boolean).join(' · ');
      if (can.report && activity.reportPath) {
        actions.push({ id: 'open-game-report', label: 'Show each stutter', icon: 'stash/open-in-new', tone: 'primary' });
        actions.push({ id: 'copy-game-report', label: 'Copy', icon: 'screenshot/content-copy', tone: '' });
      }
      if (can.report) actions.push({ id: 'dismiss-game-report', label: 'Dismiss', icon: 'close', tone: '' });
      break;
    case 'game-missed':
      hero = String(activity.count || 0);
      if (can.notifications) actions.push({ id: 'show-notifications', label: 'Show notifications', icon: 'notifications', tone: 'primary' });
      break;
    case 'timer': {
      // The same band as focus: the time left lights it and runs down with it, the knob pauses it.
      layout = 'band';
      hero = formatTimer(activity.remainingSeconds);
      const total = Number(activity.totalSeconds);
      if (total > 0) progress = 1 - Math.max(0, Number(activity.remainingSeconds) || 0) / total;
      if (can.timer && activity.status === 'paused') actions.push({ id: 'timer-resume', label: 'Resume', icon: 'media/play-arrow', tone: 'primary' });
      else if (can.timer && activity.status === 'running') actions.push({ id: 'timer-pause', label: 'Pause', icon: 'media/pause', tone: '' });
      if (can.timer) actions.push({ id: 'timer-reset', label: 'Stop', icon: 'activity/stop-circle', tone: '' });
      break;
    }
    case 'focus':
    case 'focus-break': {
      // Focus keeps its own band: the time left lights it and runs down with it, the knob ends it.
      layout = 'band';
      hero = formatTimer(activity.remainingSeconds);
      const total = Number(activity.totalSeconds);
      if (total > 0) progress = 1 - Math.max(0, Number(activity.remainingSeconds) || 0) / total;
      if (can.focus) actions.push({ id: 'end-focus', label: activity.kind === 'focus' ? 'End focus' : 'End break', icon: 'activity/stop-circle', tone: '' });
      break;
    }
    case 'start': {
      // Something the notch can start, shown before it starts: its length on a band, or what a
      // recording will do, and one button that starts it.
      const name = { focus: 'Focus', timer: 'Timer', recording: 'Record the screen' }[activity.start];
      if (!name) return null;
      title = text(name);
      if (activity.start === 'recording') {
        if (can.recording) actions.push({ id: 'start-recording', label: 'Record', icon: 'radio-button-checked', tone: 'primary' });
        break;
      }
      // Set on a band: pull the knob to a length and let go to start, or press it for the usual length.
      layout = 'band';
      hero = formatTimer(Math.max(0, Number(activity.totalSeconds) || 0));
      progress = 0;
      if (can[activity.start]) actions.push({ id: `start-${activity.start}`, label: 'Start', icon: 'media/play-arrow', tone: 'primary' });
      break;
    }
    case 'downloads':
      // One game: its name and cover lead; the speed and the time left come with the detail.
      if (activity.count === 1 && activity.title && !activity.shaders) title = activity.title;
      art = activity.art || '';
      if (Number.isFinite(activity.progress)) { progress = Math.max(0, Math.min(1, activity.progress)); hero = percent(progress); }
      if (can.steam && !activity.shaders) actions.push({ id: 'open-steam-downloads', label: 'Open in Steam', icon: 'stash/open-in-new', tone: '' });
      break;
    case 'file-jobs':
    case 'tool':
    case 'recolor':
      if (Number.isFinite(activity.progress)) { progress = Math.max(0, Math.min(1, activity.progress)); hero = percent(progress); }
      if (can.activity && (activity.kind === 'tool' || activity.kind === 'file-jobs'))
        actions.push({ id: 'show-activity', label: 'Show in Tools', icon: 'activity/sync', tone: '' });
      break;
    default:
      return null;
  }
  return { hero, progress, actions: actions.slice(0, 3), title, detail, layout, art, wave, note };
}

export function listHeight(rows) {
  const count = Math.max(0, Math.min(LIST_MAX_ROWS, Math.floor(Number(rows) || 0)));
  return count ? LIST_HEADER + count * LIST_ROW : LIST_EMPTY;
}

// `available` and the sheet as for sheetLayout. options: `lyricsHeight` (the song text under the
// player, 0 when off), `underHeight` (what the sound mix asks for), `listRows` (rows each list has to
// show, by id), `maxWidth`, `inset` (how far a drawn card keeps from the sheet's own edge when the
// sheet is itself a card, as the notch is: the player lies on it bare, every other card stands in
// from its top and sides by that much). Returns { width, height, cards: [{ id, kind, x, y, width, height }] }.
// Columns end on one line. A small widget keeps its one size, so the slack goes to the column's list
// (more room for rows) or, in the player's column, to its last card.
function lineUp(columns) {
  if (!columns.length) return;
  const top = Math.max(...columns.map(col => col.height));
  for (const col of columns) {
    const extra = top - col.height;
    if (extra <= 0) continue;
    const grow = col.cards.find(card => card.kind === 'list') || col.cards[col.cards.length - 1];
    if (!grow) continue;
    grow.height += extra;
    col.cards.forEach(card => { if (card.y > grow.y) card.y += extra; });
    col.height = top;
  }
}

export function cardLayout(sheet, available, options) {
  const opts = options || {};
  const shown = id => !available || available[id] !== false;
  const clean = normalizeSheet(sheet);
  const player = shown('music');
  const room = Number.isFinite(opts.maxWidth) && opts.maxWidth > 0 ? opts.maxWidth : Infinity;
  const lists = fitLists(clean.left.filter(shown), clean.right.filter(shown), player ? PLAYER_WIDTH : 0, room);
  const rowsOf = id => opts.listRows && Number.isFinite(opts.listRows[id]) ? opts.listRows[id] : LIST_MAX_ROWS;
  const cards = [];
  const columns = [];
  const inset = Number.isFinite(opts.inset) && opts.inset > 0 ? opts.inset : 0;
  let x = 0;
  const column = (kind, width) => {
    // A column of drawn cards at the sheet's left edge starts in from it.
    if (!columns.length && kind !== 'player') x = inset;
    const item = { kind, x, width, height: 0, top: kind === 'player' ? 0 : inset, cards: [] };
    columns.push(item);
    x += width + GAP;
    return item;
  };
  const put = (col, id, kind, height) => {
    const card = { id, kind, x: col.x, y: col.height ? col.height + GAP : col.top, width: col.width, height };
    col.cards.push(card);
    col.height = card.y + height;
    cards.push(card);
    return card;
  };

  // Small widgets in the order they are meant to appear: those placed under the player first. A list
  // with nothing in it is a small widget too, after the others: its header and one line.
  const empty = id => rowsOf(id) <= 0;
  let small = clean.under.filter(shown).concat(clean.band.filter(shown));
  small = small.concat(lists.left.filter(empty), lists.right.filter(empty));
  lists.left = lists.left.filter(id => !empty(id));
  lists.right = lists.right.filter(id => !empty(id));
  const lone = !player && lists.left.length + lists.right.length === 1 && room >= PLAYER_WIDTH;
  const listWidth = lone ? PLAYER_WIDTH : LIST_WIDTH;
  const sides = [];
  lists.left.forEach(id => { const col = column('list', listWidth); put(col, id, 'list', listHeight(rowsOf(id))); sides.push(col); });
  let main = null;
  if (player) {
    // The notch may be wider than the player for its row of running things; the player takes it all.
    main = column('player', Math.max(PLAYER_WIDTH, Number(opts.playerWidth) || 0));
    // The full player sets its own height (its card, the song text and its tools); the compact one
    // is PLAYER_HEIGHT and the song text under it.
    const fullHeight = Number(opts.playerHeight);
    put(main, 'music', 'player', fullHeight > 0 ? fullHeight : PLAYER_HEIGHT + Math.max(0, Number(opts.lyricsHeight) || 0));
    // The sound mix stays with the player while the song text is off: it is about what plays.
    if (!(opts.lyricsHeight > 0) && small.includes('sound-mix')) {
      const wanted = Number.isFinite(opts.underHeight) ? opts.underHeight : 0;
      const mix = put(main, 'sound-mix', 'small', Math.max(SMALL_HEIGHT, wanted));
      mix.x += inset;
      mix.width -= 2 * inset;
      small = small.filter(id => id !== 'sound-mix');
    }
  }
  lists.right.forEach(id => { const col = column('list', listWidth); put(col, id, 'list', listHeight(rowsOf(id))); sides.push(col); });
  // With no list beside the player, small widgets still get a column there when the panel has room.
  if (main && !sides.length && small.some(id => id !== 'sound-mix') && x + LIST_WIDTH <= room) sides.push(column('side', LIST_WIDTH));

  // Room beside the player: small widgets fill the side columns, nearest the player first.
  if (main) {
    const order = sides.slice().sort((a, b) => Math.abs(a.x - main.x) - Math.abs(b.x - main.x));
    // With the song text on, the player grows with its column, so the side column also takes a widget
    // that would otherwise stand alone in a row of its own.
    const grows = opts.lyricsHeight > 0;
    for (const col of order) {
      while (small.length && ((col.height ? col.height + GAP : col.top) + SMALL_HEIGHT <= main.height
          || grows && small.length === 1 && small[0] !== 'sound-mix')) put(col, small.shift(), 'small', SMALL_HEIGHT);
    }
    // The edges line up: the last card of a shorter column reaches the player's bottom, and a taller
    // column makes the player's last card grow instead.
    for (const col of sides.filter(item => !item.cards.length)) {
      columns.splice(columns.indexOf(col), 1);
      x -= col.width + GAP;
    }
    lineUp(columns);
  } else {
    lineUp(sides);
  }

  let width = columns.length ? x - GAP : 0;
  // A column of drawn cards at the right edge keeps the same distance from it.
  if (columns.length && columns[columns.length - 1].kind !== 'player') width += inset;
  if (!width && (small.length || shown('stash'))) width = PLAYER_WIDTH;
  let y = columns.length ? Math.max(...columns.map(col => col.height)) : 0;
  // What is left makes rows of up to four equal cards across the whole width.
  for (let start = 0; start < small.length; start += BAND_COLUMNS) {
    const row = small.slice(start, start + BAND_COLUMNS);
    const top = y ? y + GAP : 0;
    const cardWidth = (width - 2 * inset - GAP * (row.length - 1)) / row.length;
    row.forEach((id, index) => cards.push({ id, kind: 'small', x: inset + Math.round(index * (cardWidth + GAP)), y: top,
      width: Math.round((index + 1) * (cardWidth + GAP) - GAP) - Math.round(index * (cardWidth + GAP)), height: SMALL_HEIGHT }));
    y = top + SMALL_HEIGHT;
  }
  if (shown('stash') && width > 0) {
    const top = y ? y + GAP : 0;
    cards.push({ id: 'stash', kind: 'shelf', x: inset, y: top, width: width - 2 * inset, height: SHELF_HEIGHT });
    y = top + SHELF_HEIGHT;
  }
  return { width, height: y, cards };
}
