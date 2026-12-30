// Personal desktop modes. Plans are write-ahead journals: persist the entire plan before
// applying a step, then persist finish(). Recovery compares both sides of each step; it never
// guesses whether an unrelated value belongs to a mode. Qt-free, also used by QML.
import { parseWallpaper, isImagePath } from './wallpaper.mjs';
import { appWindow } from './spotlight-apps.mjs';

export const MAX_MODES = 12;
export const MAX_APPS = 12;
export const icons = Object.freeze(['material/activity/target-symbolic.svg',
  'material/activity/sports-esports-symbolic.svg', 'material/coffee-symbolic.svg',
  'material/window/grid-view-symbolic.svg']);
const object = value => value !== null && typeof value === 'object' && !Array.isArray(value);
const copy = value => JSON.parse(JSON.stringify(value));
const idOk = value => typeof value === 'string' && /^[a-zA-Z0-9][a-zA-Z0-9_.-]{0,63}$/.test(value);
const textOk = (value, limit) => typeof value === 'string' && value.length <= limit && !/[\x00-\x1f\x7f]/.test(value);
const appOk = value => typeof value === 'string' && /^[A-Za-z0-9][A-Za-z0-9_.-]{0,176}\.desktop$/.test(value);
const desktopParts = ['wallpaper', 'layout'];
const parts = [...desktopParts, 'dnd'];
const own = (value, key) => Object.prototype.hasOwnProperty.call(value, key);

// Object key order is irrelevant when a document has been read again from disk.
export function equal(a, b) {
  if (a === b) return true;
  if (Array.isArray(a) || Array.isArray(b)) return Array.isArray(a) && Array.isArray(b)
    && a.length === b.length && a.every((value, i) => equal(value, b[i]));
  return object(a) && object(b) && Object.keys(a).length === Object.keys(b).length
    && Object.keys(a).every(key => own(b, key) && equal(a[key], b[key]));
}

export function parseMode(input) {
  if (!object(input) || !idOk(input.id) || !textOk(input.name, 48) || !input.name.trim())
    throw new Error('Invalid mode name or id');
  const value = Object.assign({ icon: icons[0], wallpaper: '', layout: '', dnd: 'leave', apps: [] }, input);
  if (!icons.includes(value.icon) || !textOk(value.wallpaper, 4096)
      || (value.wallpaper && (!(value.wallpaper.startsWith('/') || value.wallpaper.startsWith('~/')) || !isImagePath(value.wallpaper)))
      || !(value.layout === '' || idOk(value.layout)) || !['leave', 'on', 'off'].includes(value.dnd)
      || !Array.isArray(value.apps) || value.apps.length > MAX_APPS || !value.apps.every(appOk)
      || new Set(value.apps).size !== value.apps.length) throw new Error('Invalid mode options');
  return { id: value.id, name: value.name.trim(), icon: value.icon, wallpaper: value.wallpaper,
    layout: value.layout, dnd: value.dnd, apps: value.apps.slice() };
}

export const defaults = Object.freeze({ schemaVersion: 1, items: [
  parseMode({ id: 'work', name: 'Work', layout: 'classic' }),
  parseMode({ id: 'play', name: 'Play', icon: icons[1], layout: 'quiet', dnd: 'on' }),
  parseMode({ id: 'study', name: 'Study', icon: icons[2], layout: 'quiet', dnd: 'on' }),
] });
export function parseModes(input) {
  if (!object(input) || input.schemaVersion !== 1 || !Array.isArray(input.items) || input.items.length > MAX_MODES)
    throw new Error('Invalid modes document');
  const items = input.items.map(parseMode);
  if (new Set(items.map(item => item.id)).size !== items.length
      || new Set(items.map(item => item.name.toLowerCase())).size !== items.length) throw new Error('Duplicate mode');
  return { schemaVersion: 1, items };
}
export function withMode(document, item, duplicate = false) {
  const items = document.items.slice();
  let value = Object.assign({}, item);
  if (!value.id || duplicate) {
    let number = 1;
    while (items.some(mode => mode.id === 'mode-' + number)) number++;
    value.id = 'mode-' + number;
  }
  const index = items.findIndex(mode => mode.id === value.id);
  if (index >= 0) items[index] = value;
  else items.push(value);
  return parseModes({ schemaVersion: 1, items });
}
export const idleState = () => ({ schemaVersion: 1, activeId: '', snapshot: null, set: {}, policy: 'leave', pending: null });
function validPart(key, value) {
  if (key === 'wallpaper') { parseWallpaper(value); return; }
  if (key === 'layout' && Array.isArray(value) && value.length <= 512 && value.every(object)) return;
  if (key === 'dnd' && object(value) && typeof value.saved === 'boolean' && ['leave', 'on', 'off'].includes(value.policy)) return;
  throw new Error('Invalid mode snapshot');
}
export function parseState(input) {
  if (!object(input) || input.schemaVersion !== 1 || !(input.activeId === '' || idOk(input.activeId))
      || !object(input.set) || !['leave', 'on', 'off'].includes(input.policy)) throw new Error('Invalid mode state');
  if (input.snapshot !== null) {
    if (!object(input.snapshot)) throw new Error('Invalid mode snapshot');
    parts.forEach(key => validPart(key, input.snapshot[key]));
  }
  Object.keys(input.set).forEach(key => validPart(key, input.set[key]));
  if ((input.activeId || Object.keys(input.set).length) && !input.snapshot) throw new Error('Missing mode snapshot');
  if (!input.activeId && input.pending === null && (input.snapshot !== null || Object.keys(input.set).length || input.policy !== 'leave'))
    throw new Error('Invalid idle mode state');
  if (input.policy !== 'leave' && (!input.set.dnd || input.set.dnd.policy !== input.policy))
    throw new Error('Invalid mode notification policy');
  if (input.pending !== null) {
    const pending = input.pending;
    if (!object(pending) || !Array.isArray(pending.steps) || pending.steps.length > 3
        || new Set(pending.steps.map(step => step.part)).size !== pending.steps.length
        || !object(pending.next) || pending.next.pending !== null) throw new Error('Invalid mode journal');
    pending.steps.forEach(step => { validPart(step.part, step.before); validPart(step.part, step.after); });
    parseState(pending.next);
    if (pending.next.activeId && !equal(input.snapshot, pending.next.snapshot)) throw new Error('Changed mode snapshot');
  }
  return copy(input);
}

export function releasedPart(state, part, current) {
  return own(state.set, part) && equal(current, state.set[part]) ? state.snapshot[part] : current;
}

// resources: { wallpaper: resolved document or null, layout: resolved widgets or null,
// apps: installed app index, windows: native class rows or null if not yet known }.
export function planOn(state, mode, current, resources = {}) {
  if (state.pending) throw new Error('Recover the pending mode first');
  const target = parseMode(mode);
  if (state.activeId === target.id) return { state, apps: [], skipped: [] };
  const snapshot = state.snapshot || copy(current);
  const after = copy(current), set = {}, skipped = [], apps = [];
  // Release the previous mode before applying the next; unset parts return to their original
  // values only when still owned. A hand edit stays unless the next mode explicitly changes it.
  for (const part of desktopParts) after[part] = copy(releasedPart(state, part, current[part]));
  after.dnd.policy = 'leave';
  for (const part of desktopParts) {
    if (!target[part]) continue;
    if (!resources[part]) { skipped.push({ part, value: target[part] }); continue; }
    after[part] = copy(resources[part]);
    set[part] = copy(after[part]);
  }
  if (target.dnd !== 'leave') {
    after.dnd = { saved: after.dnd.saved, policy: target.dnd };
    set.dnd = copy(after.dnd);
  }
  for (const id of target.apps) {
    const app = (resources.apps || []).find(item => item.id === id);
    if (!app || !Array.isArray(resources.windows)) skipped.push({ part: 'apps', value: id });
    else if (!appWindow(app, resources.windows, resources.apps)) apps.push(id);
  }
  const next = { schemaVersion: 1, activeId: target.id, snapshot, set, policy: after.dnd.policy, pending: null };
  return { state: journal(state, next, current, after), apps, skipped };
}
function journal(state, next, current, after) {
  const steps = parts.filter(part => !equal(current[part], after[part]))
    .map(part => ({ part, before: copy(current[part]), after: copy(after[part]) }));
  return Object.assign({}, state, { snapshot: next.snapshot || state.snapshot,
    pending: { steps, next } });
}
export function planOff(state, current) {
  if (state.pending) throw new Error('Recover the pending mode first');
  const after = copy(current);
  for (const part of desktopParts) after[part] = copy(releasedPart(state, part, current[part]));
  after.dnd.policy = 'leave';
  return journal(state, idleState(), current, after);
}
// Manual notification switch changes also pass through the journal before the overlay is released.
export function planDndEdit(state, current, enabled) {
  if (state.pending) throw new Error('Recover the pending mode first');
  const after = copy(current);
  after.dnd = { saved: enabled, policy: 'leave' };
  const set = Object.assign({}, state.set);
  delete set.dnd;
  const next = Object.assign({}, state, { set, policy: 'leave', pending: null });
  return journal(state, next, current, after);
}
export function stepStatus(step, current) {
  return equal(current, step.after) ? 'done' : equal(current, step.before) ? 'apply' : 'changed';
}
// Use only after every step succeeded or was skipped as a hand edit. A failed write keeps the
// journal intact; retry/restart uses stepStatus to resume without overwriting competing changes.
export function finish(state, current) {
  const next = copy(state.pending.next);
  for (const part of Object.keys(next.set)) if (!equal(next.set[part], current[part])) delete next.set[part];
  next.policy = current.dnd.policy;
  return next;
}
export function summary(mode, text = source => source) {
  const labels = [];
  if (mode.wallpaper) labels.push(text('Wallpaper'));
  if (mode.layout) labels.push(text('Layout'));
  if (mode.dnd !== 'leave') labels.push(text('Do not disturb'));
  if (mode.apps.length) labels.push(text('Apps'));
  return labels.length ? labels.join(' · ') : text('No changes');
}
