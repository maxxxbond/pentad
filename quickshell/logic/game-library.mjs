// The game hub's screen (shell/GameOverlayHost.qml, features/gamecapture/GameHubView.qml): four
// tabs over the whole screen, opened by Alt+Z or the gamepad's guide button. Qt-free.
//
//   now       the game that runs: back to it, saves of the replay, the sound mix, Steam downloads;
//   games     the library: Steam, Heroic and Lutris games (tools/pentad_sources.py games) and the
//             desktop entries that are games, with their hours and clips;
//   replays   clips, recordings and screenshots, by game, with the editor;
//   stats     the week's play time per day and per game, sessions and frame rates.
//
// A gamepad, the arrow keys or the mouse move one focus through a tab: `moveFocus` walks rows of
// different lengths, so a row of buttons above a grid of tiles works the same way as the grid.

import { decimal, formatDate, orEnglish, weekdayNames } from './i18n.mjs';
import { formatBytes } from './instant-replay.mjs';

export const HUB_TABS = Object.freeze(['now', 'games', 'replays', 'stats']);
// The guide button held this long opens Steam Big Picture instead of the hub.
export const GUIDE_HOLD_MS = 800;
export const BIG_PICTURE_URL = 'steam://open/bigpicture';

const isObject = value => value !== null && typeof value === 'object' && !Array.isArray(value);
const whole = value => Math.max(0, Math.floor(Number(value) || 0));
const text = (value, max) => typeof value === 'string' ? value.trim().slice(0, max) : '';
const picture = value => {
  const path = text(value, 1024);
  return path.startsWith('/') && !path.includes('/../') ? path : '';
};
export const normalTitle = title => String(title || '').toLocaleLowerCase().replace(/[\s\-_:.,;'"’!?™®©()[\]]+/g, '');

// --- Tabs ------------------------------------------------------------------------------------------

export function hubTab(value) { return HUB_TABS.includes(value) ? value : ''; }

// The tab the hub opens on: what runs now while a game is open, else the library.
export function defaultTab(gameOpen) { return gameOpen ? 'now' : 'games'; }

// The tab LB (-1) or RB (1) leads to; the row wraps around.
export function stepTab(tab, step) {
  const index = Math.max(0, HUB_TABS.indexOf(tab));
  return HUB_TABS[(index + (step < 0 ? HUB_TABS.length - 1 : 1)) % HUB_TABS.length];
}

// --- Focus -----------------------------------------------------------------------------------------

// Row lengths for `count` tiles in rows of `columns`.
export function gridRows(count, columns) {
  const rows = [];
  const across = Math.max(1, whole(columns));
  for (let left = whole(count); left > 0; left -= across) rows.push(Math.min(across, left));
  return rows;
}

// The focus after one move. `rows` lists how many items each row holds (empty rows are skipped),
// `position` is { row, col }; a move past an edge stays where it is.
export function moveFocus(rows, position, direction) {
  const lengths = (Array.isArray(rows) ? rows : []).map(whole);
  const here = clampFocus(lengths, position);
  if (here.row < 0) return here;
  if (direction === 'left' || direction === 'right') {
    const col = here.col + (direction === 'left' ? -1 : 1);
    return col >= 0 && col < lengths[here.row] ? { row: here.row, col } : here;
  }
  if (direction !== 'up' && direction !== 'down') return here;
  const step = direction === 'up' ? -1 : 1;
  for (let row = here.row + step; row >= 0 && row < lengths.length; row += step)
    if (lengths[row] > 0) return { row, col: Math.min(here.col, lengths[row] - 1) };
  return here;
}

// The focus after one move by where things are on screen: `boxes` are the focusable items' rectangles
// ({ x, y, width, height }, null for one not shown) and `from` the index of the focused one. The move
// goes to the nearest item that lies in that direction, preferring one in line with the focus (one
// that overlaps it across the move); a move with nothing that way stays put. Returns an index.
export function spatialMove(boxes, from, direction) {
  const list = Array.isArray(boxes) ? boxes : [];
  const here = list[from];
  if (!isObject(here)) {
    const first = list.findIndex(isObject);
    return first;
  }
  const horizontal = direction === 'left' || direction === 'right';
  if (!horizontal && direction !== 'up' && direction !== 'down') return from;
  const sign = direction === 'left' || direction === 'up' ? -1 : 1;
  const near = box => horizontal ? [box.x, box.x + box.width] : [box.y, box.y + box.height];
  const across = box => horizontal ? [box.y, box.y + box.height] : [box.x, box.x + box.width];
  const [hereStart, hereEnd] = near(here);
  const [hereLow, hereHigh] = across(here);
  const hereMiddle = (hereLow + hereHigh) / 2;
  let best = from, bestScore = Infinity;
  list.forEach((box, index) => {
    if (index === from || !isObject(box)) return;
    const [start, end] = near(box);
    // How far it lies ahead, edge to edge.
    const gap = sign > 0 ? start - hereEnd : hereStart - end;
    const ahead = sign > 0 ? (start + end) / 2 > (hereStart + hereEnd) / 2 + 1 : (start + end) / 2 < (hereStart + hereEnd) / 2 - 1;
    // Wholly that way, give or take a few pixels of overlap: a chip above a tile is not "left" of it.
    if (!ahead || gap < -8) return;
    const [low, high] = across(box);
    const overlap = Math.min(high, hereHigh) - Math.max(low, hereLow);
    const offset = overlap > 0 ? 0 : Math.min(Math.abs(low - hereHigh), Math.abs(high - hereLow));
    // Among items in line, the one whose leading edge is nearest: down from a wide cover lands on
    // the first button under it, not on whichever middle is a pixel closer.
    const drift = Math.abs(low - hereLow) + Math.abs((low + high) / 2 - hereMiddle) / 1000;
    // In line first; then the nearest ahead, a sideways step counting double.
    const score = (overlap > 0 ? 0 : 1e6) + Math.max(0, gap) + 2 * offset + drift / 100;
    if (score < bestScore) { bestScore = score; best = index; }
  });
  return best;
}

// A focus that exists in `rows`: the nearest item, or { row: -1, col: 0 } when there is none.
export function clampFocus(rows, position) {
  const lengths = (Array.isArray(rows) ? rows : []).map(whole);
  const wanted = isObject(position) ? position : {};
  let row = Math.min(Math.max(0, whole(wanted.row)), lengths.length - 1);
  if (row < 0) return { row: -1, col: 0 };
  if (!lengths[row]) {
    const below = lengths.findIndex((length, index) => index > row && length > 0);
    const above = lengths.slice(0, row).map((length, index) => length > 0 ? index : -1).filter(index => index >= 0).pop();
    row = below >= 0 ? below : above === undefined ? -1 : above;
    if (row < 0) return { row: -1, col: 0 };
  }
  return { row, col: Math.min(whole(wanted.col), lengths[row] - 1) };
}

// --- Library ---------------------------------------------------------------------------------------

// Per-library-build lookup state only. The history remains read-only, with exact
// key preference and first normalized-title fallback as before.
function libraryStats(playTime, captures, today) {
  const history = isObject(playTime) && isObject(playTime.games) ? playTime.games : {};
  const clips = clipCounter(captures);
  let byTitle = null, from = null, fallbackTotals = null;
  let entries = null, next = 0;

  function namedEntry(wanted) {
    if (!wanted) return null;
    if (!byTitle) {
      byTitle = new Map();
      entries = Object.values(history);
    }
    if (byTitle.has(wanted)) return byTitle.get(wanted);
    // Preserve find()'s first title match and stop at it. Resume the same
    // history scan for later names instead of normalizing existing entries again.
    while (next < entries.length) {
      const game = entries[next++];
      if (!isObject(game)) continue;
      const title = normalTitle(game.title);
      if (!title || byTitle.has(title)) continue;
      byTitle.set(title, game);
      if (title === wanted) return game;
    }
    return null;
  }
  return (key, wanted) => {
    const direct = key && isObject(history[key]) ? history[key] : null;
    const entry = direct || namedEntry(wanted);
    // Duplicate fallback titles (and missing history) may resolve to the same entry.
    // Keyed source IDs are distinct, so avoid building a totals cache for that path.
    if (!direct) {
      if (!fallbackTotals) fallbackTotals = new Map();
      const cached = fallbackTotals.get(entry);
      if (cached) return { total: cached.total, week: cached.week, today: cached.today, clips: clips(wanted) };
    }
    if (from === null) from = shiftDay(today, -6);
    const days = entry && isObject(entry.days) ? entry.days : {};
    let total = 0, week = 0;
    for (const [day, seconds] of Object.entries(days)) {
      const amount = whole(seconds);
      total += amount;
      if (day >= from && day <= today) week += amount;
    }
    const current = whole(days[today]);
    if (!direct) fallbackTotals.set(entry, { total, week, today: current });
    return { total, week, today: current, clips: clips(wanted) };
  };
}

// A stopped counter can still have a real recorded history; an unobserved zero isn't a claim
// that the game was never played. The ordinary duration labels retain their rounding.
export function playHistoryLabel(tr, seconds, tracking) {
  if (!Number.isFinite(seconds) || seconds < 0 || (seconds === 0 && !tracking)) return '—';
  const t = orEnglish(tr);
  if (seconds > 0 && seconds < 60) return t.text('<1 min');
  const parts = durationParts(seconds);
  return parts.hours > 0 ? t.text('{hours} h {minutes} min', parts) : t.text('{minutes} min', parts);
}

// The capture list is already bounded. Normalize each title once per library build.
function clipCounter(captures) {
  let counts = null;
  return wanted => {
    if (!wanted) return 0;
    if (!counts) {
      counts = new Map();
      for (const capture of Array.isArray(captures) ? captures : []) {
        if (!isObject(capture)) continue;
        const title = normalTitle(capture.game);
        if (title) counts.set(title, (counts.get(title) || 0) + 1);
      }
    }
    return counts.get(wanted) || 0;
  };
}

// The library: the games source's items (last played first) and then the game desktop entries
// (`apps`, logic/spotlight-sources.mjs gameApps), each as
//   { id, key, title, store, cover, hero, icon, iconName, launch: { kind: 'open', target } |
//     { kind: 'app', desktopId }, total, week, today, clips }.
// `store` is '' for a desktop entry; the view names it.
export function libraryGames(items, apps, playTime, captures, today) {
  const games = [];
  const seen = new Set(), titles = new Set();
  const stats = libraryStats(playTime, captures, today);
  for (const raw of Array.isArray(items) ? items.slice(0, 400) : []) {
    if (!isObject(raw)) continue;
    const title = text(raw.title, 256);
    const action = Array.isArray(raw.actions) ? raw.actions.find(item => isObject(item) && typeof item.open === 'string') : null;
    const target = action ? text(action.open, 2048) : '';
    const id = text(raw.id, 200) || title;
    if (!title || !target || seen.has(id)) continue;
    seen.add(id);
    const wanted = normalTitle(title);
    titles.add(wanted);
    const icon = picture(raw.icon);
    const image = picture(raw.image);
    games.push(Object.assign({
      id, key: id, title, store: text(String(raw.subtitle || '').split(' · ')[0], 64),
      cover: picture(raw.cover), hero: picture(raw.hero) || image, logo: picture(raw.logo), image, icon, iconName: '',
      launch: { kind: 'open', target },
    }, stats(id, wanted)));
  }
  const shortcuts = (Array.isArray(apps) ? apps : []).filter(app => isObject(app) && typeof app.id === 'string' && text(app.name, 256)
    && !titles.has(normalTitle(app.name)));
  for (const app of shortcuts.slice(0, 200)) {
    const title = text(app.name, 256);
    games.push(Object.assign({
      id: 'app-' + app.id, key: '', title, store: '', cover: '', hero: '', logo: '', image: '', icon: '',
      iconName: text(app.iconName, 256), launch: { kind: 'app', desktopId: app.id },
    }, stats('', normalTitle(title))));
  }
  return games;
}

// --- Stores and anti-cheat ------------------------------------------------------------------------

// Games protected by Easy Anti-Cheat for Linux (version 2), which closes them at start on a PC
// that misses one of its boot requirements (tools/pentad_anticheat.py).
const ANTICHEAT_GAMES = new Set(['fortnite']);
const KERNEL_CHECKS = new Set(['kernel', 'lockdown', 'module-signatures', 'kexec']);
export const needsAnticheat = game => isObject(game) && ANTICHEAT_GAMES.has(normalTitle(game.title));

// What such a game is missing, as a short list ("Secure Boot, Kernel signed for Easy Anti-Cheat"),
// or '' when nothing is known to be missing.
// `report` is the helper's JSON: { ready, checks: [{ id, state, label, detail }] }.
function unmetChecks(game, report) {
  if (!needsAnticheat(game) || !isObject(report) || report.ready !== false || !Array.isArray(report.checks)) return [];
  let missing = report.checks.filter(check => isObject(check) && check.state === 'missing');
  // The related kernel checks describe the same requirement. Prefer its representative label.
  const kernel = missing.filter(check => KERNEL_CHECKS.has(check.id));
  if (kernel.length) {
    const named = kernel.find(check => check.id === 'kernel') || kernel[0];
    missing = missing.filter(check => !KERNEL_CHECKS.has(check.id) || check === named);
  }
  return missing.filter(check => check.id === 'secure-boot').concat(missing.filter(check => check.id !== 'secure-boot'));
}

// The disclosure lists each distinct unmet requirement. The compact launch notice below keeps
// its existing bounded wording; expanding a name must never change launch or system state.
export function unmetRequirementNames(game, report) {
  return unmetChecks(game, report).map(check => typeof check.label === 'string' && check.label.trim() || text(check.id, 120)).filter(Boolean);
}

export function anticheatMissing(tr, game, report) {
  const missing = unmetChecks(game, report);
  if (!missing.length) return '';
  const t = orEnglish(tr);
  const names = missing.slice(0, 3).map(check => text(check.label, 60)).join(', ');
  const more = missing.length > 3 ? ' ' + t.text('+{count} more', { count: missing.length - 3 }) : '';
  return names + more;
}

// Why such a game cannot start yet, in one line, or ''.
export function anticheatProblem(tr, game, report) {
  const list = anticheatMissing(tr, game, report);
  return list ? orEnglish(tr).text("{game} can't start yet. Missing: {list}", { game: text(game.title, 120), list }) : '';
}

// What the person does next to get such games running, where CachyOS's eac-setup can do the work
// (`report.setup` of tools/pentad_anticheat.py): { stage, action, label, help, restarts, done }.
// `action` is the helper's command ('' when nothing can be started from here); an action that restarts
// the computer asks for a second press. null without eac-setup: then only the written guide helps.
export function anticheatStep(tr, report) {
  const setup = isObject(report) && isObject(report.setup) ? report.setup : null;
  if (!setup) return null;
  const t = orEnglish(tr);
  const step = (action, label, help) => ({ stage: setup.stage, action, label, help, restarts: action === 'restart' || action === 'firmware', done: setup.stage === 'ready' });
  const needs = Array.isArray(setup.needs) ? setup.needs : [];
  switch (setup.stage) {
  case 'legacy':
    return step('', '', t.text('This PC started in the old BIOS mode. CachyOS has to be installed in UEFI mode for these games.'));
  case 'firmware':
    return step('firmware', t.text('Open firmware settings'), needs.length > 1
      ? t.text('Turn on the TPM (fTPM or PTT) and the IOMMU (AMD-Vi or VT-d) in the firmware settings.')
      : needs[0] === 'iommu' ? t.text('Turn on the IOMMU (AMD-Vi or VT-d) in the firmware settings.')
        : t.text('Turn on the TPM (fTPM or PTT) in the firmware settings.'));
  case 'setup-mode':
    return step('firmware', t.text('Open firmware settings'),
      t.text('In the firmware settings, delete the Secure Boot keys (Setup Mode) and leave Secure Boot off. With Windows on this PC, save its BitLocker recovery key first.'));
  case 'setup':
    return step('setup', t.text('Set up'),
      t.text('CachyOS installs its signed kernel beside yours and adds its key. It opens in a terminal and asks before each change. With Windows on this PC, save its BitLocker recovery key first.'));
  case 'secure-boot':
    return step('firmware', t.text('Open firmware settings'), t.text('Everything is installed. Now turn on Secure Boot in the firmware settings.'));
  case 'restart':
    return step('restart', t.text('Restart to play'),
      t.text('Everything is ready. These games run after a restart into the Easy Anti-Cheat kernel. The next restart brings your usual one back.'));
  case 'ready':
    return step('', '', t.text('This PC runs the Easy Anti-Cheat kernel. Restart when you are done playing to go back to your usual one.'));
  }
  return null;
}

// A title split for a made cover: { name, detail }, "World of Tanks (Main)" → "World of Tanks", "Main".
export function coverTitle(title) {
  const text = String(title || '').trim();
  const match = /^(.*\S)\s*\(([^()]+)\)$/.exec(text);
  return match ? { name: match[1], detail: match[2] } : { name: text, detail: '' };
}

// The newest clips of a game (by title, as the clips folder names it), at most `limit`.
// When a clip was saved, for its tile: "Today · 14:32", "Yesterday · 09:05", the weekday within
// the last week ("Friday · 21:40"), else the date ("March 5", with the year when it is another one).
export function clipWhen(tr, modified, now = Date.now()) {
  if (!Number.isFinite(modified) || modified <= 0) return '';
  const t = orEnglish(tr);
  const saved = new Date(modified);
  const today = new Date(now);
  today.setHours(0, 0, 0, 0);
  const day = new Date(modified);
  day.setHours(0, 0, 0, 0);
  const daysAgo = Math.round((today - day) / 86400000);
  const time = String(saved.getHours()).padStart(2, '0') + ':' + String(saved.getMinutes()).padStart(2, '0');
  if (daysAgo <= 0) return t.text('Today') + ' · ' + time;
  if (daysAgo === 1) return t.text('Yesterday') + ' · ' + time;
  if (daysAgo < 7) return t.text(weekdayNames[saved.getDay()]) + ' · ' + time;
  return formatDate(tr, saved, saved.getFullYear() !== today.getFullYear());
}

// What kind of capture a clip is and how big, for its tile: "Replay · 48 MB", "Recording · 1.2 GB".
export function clipFacts(tr, capture) {
  if (!capture || typeof capture !== 'object') return '';
  const t = orEnglish(tr);
  const kind = t.text(capture.kind === 'recording' ? 'Recording' : 'Replay');
  return capture.bytes > 0 ? kind + ' · ' + formatBytes(capture.bytes) : kind;
}

export function recentClipsOf(captures, title, limit = 3) {
  const wanted = normalTitle(title);
  if (!wanted) return [];
  return (Array.isArray(captures) ? captures : [])
    .filter(capture => isObject(capture) && capture.kind !== 'screenshot' && capture.kind !== 'gif' && normalTitle(capture.game) === wanted)
    .slice(0, Math.max(0, limit));
}

// The game the library's banner shows: the one played most recently this week, else the first.
export function featuredGame(games, playTime) {
  const list = Array.isArray(games) ? games : [];
  if (!list.length) return null;
  const recent = isObject(playTime) && Array.isArray(playTime.recent) ? playTime.recent : [];
  for (let index = recent.length - 1; index >= 0; index--) {
    const wanted = normalTitle(recent[index].title);
    const found = list.find(game => (recent[index].key && game.key === recent[index].key) || normalTitle(game.title) === wanted);
    if (found) return found;
  }
  return list.find(game => game.week > 0) || list[0];
}

// The command that starts a library game.
export function launchCommand(game) {
  if (!isObject(game) || !isObject(game.launch)) return [];
  const quiet = ['sh', '-c', 'exec "$@" </dev/null >/dev/null 2>&1', 'sh'];
  if (game.launch.kind === 'open' && game.launch.target) return quiet.concat(['xdg-open', game.launch.target]);
  if (game.launch.kind === 'app' && game.launch.desktopId) return quiet.concat(['gtk-launch', '--', game.launch.desktopId]);
  return [];
}

// --- Replays ---------------------------------------------------------------------------------------

// The games that have captures, most first: [{ game, count }].
export function captureGames(captures) {
  const counts = new Map();
  for (const capture of Array.isArray(captures) ? captures : [])
    if (isObject(capture) && capture.game) counts.set(capture.game, (counts.get(capture.game) || 0) + 1);
  return [...counts.entries()].map(([game, count]) => ({ game, count }))
    .sort((a, b) => b.count - a.count || a.game.localeCompare(b.game));
}

// The captures of one game ('' for all).
export function capturesOf(captures, game) {
  const list = Array.isArray(captures) ? captures.filter(isObject) : [];
  return game ? list.filter(capture => capture.game === game) : list;
}

// --- How it starts ----------------------------------------------------------------------------------
// tools/pentad_launch_advice.py's answer for a Steam game ({ tool, toolDefault, options, rating }), as
// facts for the game page ({ value, label } in English source text) and one tip, or ''.

const tierNames = Object.freeze({ platinum: 'Platinum', gold: 'Gold', silver: 'Silver', bronze: 'Bronze', borked: 'Borked', native: 'Native' });
const tierRank = Object.freeze({ borked: 0, bronze: 1, silver: 2, gold: 3, platinum: 4, native: 5 });

// "9.0", "Experimental", "GE 9-20" for Steam's name of a compatibility tool.
export function toolName(name) {
  const value = String(name || '');
  let match = /^proton_(\d+)$/.exec(value);
  if (match) return match[1] + '.0';
  match = /^proton_(experimental|hotfix|next)$/.exec(value);
  if (match) return match[1].charAt(0).toUpperCase() + match[1].slice(1);
  match = /^GE-Proton(.+)$/.exec(value);
  if (match) return 'GE ' + match[1];
  return value.slice(0, 16);
}

export function launchAdvice(info) {
  const value = isObject(info) ? info : {};
  const facts = [];
  const rating = isObject(value.rating) && tierNames[value.rating.tier] ? value.rating : null;
  if (rating) facts.push({ value: tierNames[rating.tier], label: 'on ProtonDB', tier: rating.tier });
  const tool = typeof value.tool === 'string' && value.tool ? value.tool : typeof value.toolDefault === 'string' ? value.toolDefault : '';
  if (tool) facts.push({ value: toolName(tool), label: value.tool ? 'Proton for it' : 'Proton' });
  let tip = '';
  if (rating && rating.tier === 'borked') tip = 'Reports on ProtonDB say it does not start on Linux.';
  else if (rating && rating.tier === 'bronze') tip = 'It runs poorly for many; Proton Experimental or GE-Proton may help.';
  else if (rating && tierNames[rating.trending] && tierRank[rating.trending] + 2 <= tierRank[rating.tier])
    tip = 'Recent reports are worse than older ones; a recent update may have broken something.';
  const options = typeof value.options === 'string' ? value.options.trim() : '';
  return { facts, tip, options };
}

// --- Moment tags ----------------------------------------------------------------------------------
// What a game adapter caught in a clip ('3 kills', 'Ace'), as tools/pentad_clip_brand.py `note` keeps it
// in $XDG_STATE_HOME/pentad/clip-moments.json: { "<clip file name>": "<text>" }. A clip's exports carry
// the tag of the clip they were made from (logic/instant-replay.mjs groupVersions()).

export function parseMoments(text) {
  let data = null;
  try { data = JSON.parse(String(text || '')); } catch (error) { return {}; }
  if (!isObject(data)) return {};
  const moments = {};
  for (const [name, value] of Object.entries(data)) {
    const tag = typeof value === 'string' ? value.replace(/[\u0000-\u001f\u007f]/g, ' ').replace(/\s+/g, ' ').trim().slice(0, 48) : '';
    if (name && !name.includes('/') && tag) moments[name] = tag;
  }
  return moments;
}

const fileName = path => String(path || '').split('/').pop();

// The tag of a group of versions (or of one capture): its first version that has one, or ''.
export function tagOf(group, moments) {
  // A list that went through a QML property is array-like, not an Array.
  const versions = isObject(group) ? group.versions : null;
  const list = versions && typeof versions === 'object' && typeof versions.length === 'number' ? Array.prototype.slice.call(versions) : [group];
  const known = isObject(moments) ? moments : {};
  for (const item of list) {
    const tag = isObject(item) ? known[fileName(item.path)] : '';
    if (tag) return tag;
  }
  return '';
}

// The tags among groups, most common first, at most `limit`.
export function captureTags(groups, moments, limit = 8) {
  const counts = new Map();
  for (const group of Array.isArray(groups) ? groups : []) {
    const tag = tagOf(group, moments);
    if (tag) counts.set(tag, (counts.get(tag) || 0) + 1);
  }
  return [...counts.entries()].map(([tag, count]) => ({ tag, count }))
    .sort((a, b) => b.count - a.count || a.tag.localeCompare(b.tag)).slice(0, limit);
}

// The groups with one tag ('' for all).
export function groupsTagged(groups, moments, tag) {
  const list = Array.isArray(groups) ? groups : [];
  return tag ? list.filter(group => tagOf(group, moments) === tag) : list;
}

// --- Stats -----------------------------------------------------------------------------------------

export function dayOf(date) {
  return date.getFullYear() + '-' + String(date.getMonth() + 1).padStart(2, '0') + '-' + String(date.getDate()).padStart(2, '0');
}
export function shiftDay(day, delta) {
  const [year, month, date] = String(day).split('-').map(Number);
  return dayOf(new Date(year, month - 1, date + delta));
}

// The week up to `today`: { days: [{ day, seconds }] oldest first, total, lastWeek, peak,
// top: [{ key, title, seconds }] (at most five) }.
export function weekStats(playTime, today) {
  const games = isObject(playTime) && isObject(playTime.games) ? playTime.games : {};
  const days = [];
  for (let back = 6; back >= 0; back--) days.push({ day: shiftDay(today, -back), seconds: 0 });
  const from = days[0].day, lastFrom = shiftDay(today, -13);
  // Only the first matching slot receives the day's seconds, including duplicate local dates.
  const slots = new Map();
  for (const slot of days) if (!slots.has(slot.day)) slots.set(slot.day, slot);
  let lastWeek = 0;
  const top = [];
  for (const [key, game] of Object.entries(games)) {
    if (!isObject(game) || !isObject(game.days)) continue;
    let seconds = 0;
    // Enumerate the same own date keys without allocating a key/value pair for every day.
    for (const day of Object.keys(game.days)) {
      const amount = whole(game.days[day]);
      if (day >= from && day <= today) {
        seconds += amount;
        const slot = slots.get(day);
        if (slot) slot.seconds += amount;
      } else if (day >= lastFrom && day < from) lastWeek += amount;
    }
    if (seconds > 0) top.push({ key, title: String(game.title || key), seconds });
  }
  top.sort((a, b) => b.seconds - a.seconds || a.title.localeCompare(b.title));
  const total = days.reduce((sum, item) => sum + item.seconds, 0);
  return { days, total, lastWeek, peak: Math.max(0, ...days.map(item => item.seconds)), top: top.slice(0, 5) };
}

// A zero day is a baseline tick, not a played bar. A positive duration stays visible at small scales.
export function dayBarHeight(seconds, peak, space, minimum) {
  if (!(seconds > 0 && peak > 0 && space > 0)) return 0;
  return Math.min(space, Math.max(minimum, space * seconds / peak));
}

// Sessions of the week from the play-time file's `recent` list: { count, longest: { title, played }
// or null, fps (the average of the sessions that measured it, 0 without) }.
export function sessionStats(recent, today) {
  const from = shiftDay(today, -6);
  const list = (Array.isArray(recent) ? recent : []).filter(item => isObject(item) && item.ended > 0
    && dayOf(new Date(item.ended)) >= from);
  const longest = list.reduce((best, item) => !best || item.played > best.played ? item : best, null);
  const measured = list.filter(item => item.fps > 0);
  return {
    count: list.length,
    longest: longest ? { title: longest.title, played: longest.played } : null,
    fps: measured.length ? Math.round(measured.reduce((sum, item) => sum + item.fps, 0) / measured.length) : 0,
  };
}

// Hours and minutes of a length in seconds, for "{hours} h {minutes} min".
export function durationParts(seconds) {
  const minutes = Math.floor(whole(seconds) / 60);
  return { hours: Math.floor(minutes / 60), minutes: minutes % 60 };
}

// --- Quests --------------------------------------------------------------------------------------

// Hour marks a game's total heads for, in hours.
// The Steam app id of a library game (its key is steam-<id>), or ''.
export function steamAppId(game) {
  const match = /^steam-(\d{1,12})$/.exec(isObject(game) ? String(game.key || '') : '');
  return match ? match[1] : '';
}

// A game's Steam achievements for the hub's Games page, only what Steam itself records (no goals of
// Pentad's own). `achievements` is tools/pentad_game_art.py achievements output:
//   { total, unlocked, items: [{ name, description, icon, gray, unlocked, time, percent, hidden }] }
// with `icon`/`gray` the cached pictures (colour/grey), `time` the unlock in ms (0 when Steam keeps
// none), `percent` the share of all players that have it (-1 when unknown). Returns
//   { total, unlocked, share, rarest, latest, shelf }
// rarest: the unlocked one fewest players have (or null); latest: the last one unlocked (or null);
// shelf: up to `count` pictures, half the newest unlocked, then the locked ones most players have
// (the nearest to get); a hidden locked one keeps its secret, as in Steam, and is left out.
// A game without Steam achievements gets null.
export function achievementShowcase(achievements, count = 12) {
  const steam = isObject(achievements) && whole(achievements.total) > 0 ? achievements : null;
  if (!steam) return null;
  const total = whole(steam.total);
  const unlocked = Math.min(whole(steam.unlocked), total);
  const items = (Array.isArray(steam.items) ? steam.items : []).filter(item => isObject(item) && text(item.name, 120))
    .map(item => ({ name: text(item.name, 120), description: text(item.description, 200), icon: text(item.icon, 400), gray: text(item.gray, 400),
      unlocked: !!item.unlocked, time: whole(item.time), percent: Number.isFinite(Number(item.percent)) ? Number(item.percent) : -1, hidden: !!item.hidden }));
  const open = items.filter(item => item.unlocked);
  const known = open.filter(item => item.percent >= 0).sort((x, y) => x.percent - y.percent);
  const timed = open.filter(item => item.time > 0).sort((x, y) => y.time - x.time);
  const locked = items.filter(item => !item.unlocked && !item.hidden).sort((x, y) => y.percent - x.percent);
  const newest = open.slice().sort((x, y) => y.time - x.time);
  return {
    total, unlocked, share: unlocked / total,
    rarest: known.length ? known[0] : null,
    latest: timed.length ? timed[0] : null,
    shelf: shelfOf(newest, locked, Math.max(0, count)),
  };
}

// Half the shelf for the newest unlocked, the rest for the nearest locked; a side with too few
// leaves its places to the other.
function shelfOf(unlocked, locked, count) {
  const lockedPart = Math.min(locked.length, Math.max(count - Math.ceil(count / 2), count - unlocked.length));
  const unlockedPart = Math.min(unlocked.length, count - lockedPart);
  return unlocked.slice(0, unlockedPart).concat(locked.slice(0, count - unlockedPart));
}

// "5.4%" with the locale's decimal sign, at most one decimal; under 0.1 says "<0.1%".
export function percentText(tr, percent) {
  if (!Number.isFinite(percent) || percent < 0) return '';
  if (percent < 0.1) return '<0.1%';
  return decimal(tr, String(Math.round(percent * 10) / 10)) + '%';
}

// --- The week card ---------------------------------------------------------------------------------

// The Monday that starts the week a day belongs to.
export function weekStart(day) {
  const [year, month, date] = String(day).split('-').map(Number);
  const weekday = (new Date(year, month - 1, date).getDay() + 6) % 7;
  return shiftDay(day, -weekday);
}

// The last finished week (Monday to Sunday) before `today`, for the card the hub offers each Monday:
// { week (its Monday), from, to, total, previous (the week before it), games (how many), top
// { title, seconds, share }, days (seconds per day, Monday first), busiest (index of the day played
// most), sessions, longest { title, played } | null, captures, highlights, latest (the latest a
// session ended, minutes after 18:00 counted past midnight, so 01:30 is 450) | -1 }; null when less
// than ten minutes were played that week.
export function weekRecap(playTime, today) {
  const to = shiftDay(weekStart(today), -1), from = shiftDay(to, -6);
  const previousFrom = shiftDay(from, -7);
  const games = isObject(playTime) && isObject(playTime.games) ? playTime.games : {};
  const days = [0, 0, 0, 0, 0, 0, 0];
  let previous = 0, count = 0, top = null;
  let dayKeys = null;
  for (const [key, game] of Object.entries(games)) {
    if (!isObject(game) || !isObject(game.days)) continue;
    let seconds = 0;
    for (const [day, value] of Object.entries(game.days)) {
      const amount = whole(value);
      if (day >= from && day <= to) {
        seconds += amount;
        // Calculate the seven local calendar dates once, not once for every recorded day.
        // Compare all slots: a skipped local date can give two slots the same key.
        if (!dayKeys) dayKeys = days.map((_, index) => shiftDay(from, index));
        for (let index = 0; index < 7; index++) if (dayKeys[index] === day) days[index] += amount;
      } else if (day >= previousFrom && day < from) previous += amount;
    }
    if (seconds <= 0) continue;
    count++;
    const title = String(game.title || key);
    if (!top || seconds > top.seconds || (seconds === top.seconds && title.localeCompare(top.title) < 0)) top = { title, seconds };
  }
  const total = days.reduce((sum, value) => sum + value, 0);
  if (total < 600 || !top) return null;
  const recent = isObject(playTime) && Array.isArray(playTime.recent) ? playTime.recent : [];
  const after = shiftDay(to, 1);
  let sessions = 0, longest = null, captures = 0, highlights = 0, latest = -1;
  for (const item of recent) {
    if (!isObject(item) || !(item.ended > 0)) continue;
    const end = new Date(item.ended), day = dayOf(end), hour = end.getHours();
    if (!(day >= from && day <= after)) continue;
    // A session that ended before five on the Monday after still belongs to Sunday night.
    if (!(day <= to || hour < 5) || (day === from && hour < 5)) continue;
    sessions++;
    if (!longest || item.played > longest.played) longest = item;
    captures += whole(item.captures);
    highlights += whole(item.highlights);
    const minutes = (hour + (hour < 5 ? 24 : 0)) * 60 + end.getMinutes() - 18 * 60;
    if (minutes >= 0) latest = Math.max(latest, minutes);
  }
  return {
    week: from, from, to, total, previous, games: count,
    top: { title: top.title, seconds: top.seconds, share: total > 0 ? top.seconds / total : 0 },
    days, busiest: days.indexOf(Math.max(...days)),
    sessions,
    longest: longest ? { title: longest.title, played: whole(longest.played) } : null,
    captures, highlights,
    latest,
  };
}

// "01:30" for a weekRecap's `latest`.
export function latestClock(minutes) {
  const value = (whole(minutes) + 18 * 60) % (24 * 60);
  return String(Math.floor(value / 60)).padStart(2, '0') + ':' + String(value % 60).padStart(2, '0');
}
