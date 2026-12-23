import { defaults, parseDocument } from './config.mjs';
import { keepOwnAccent, rememberAccent } from './theme.mjs';

const segments = (path) => String(path).split('.');
const isObject = (value) => value !== null && typeof value === 'object';
const own = (value, key) => isObject(value) && Object.prototype.hasOwnProperty.call(value, key);
const setOwn = (value, key, entry) => Object.defineProperty(value, key, {
  value: entry, writable: true, enumerable: true, configurable: true,
});

export function readValue(documents, item) {
  // A choice that also stands for a switch (`combined`): the switch turned on reads as `combinedValue`.
  if (item.combined !== undefined) {
    const doc = own(documents, item.document) ? documents[item.document] : undefined;
    if (own(doc, item.combined) && doc[item.combined] === true) return item.combinedValue;
  }
  let node = own(documents, item.document) ? documents[item.document] : undefined;
  for (const segment of segments(item.path)) {
    if (!own(node, segment)) { node = undefined; break; }
    node = node[segment];
  }
  return node === undefined ? item.default : node;
}

// JSON clone: the QML JavaScript engine has no structuredClone, and documents are plain JSON.
const clone = value => value === undefined ? undefined : JSON.parse(JSON.stringify(value));

export function writeValue(documents, item, value) {
  const name = item.document;
  const source = own(documents, name) && isObject(documents[name]) ? documents[name] : own(defaults, name) ? defaults[name] : undefined;
  const document = isObject(source) ? clone(source) : {};
  const parts = segments(item.path);
  let node = document;
  for (const part of parts.slice(0, -1)) {
    if (!own(node, part) || !isObject(node[part])) setOwn(node, part, {});
    node = node[part];
  }
  // A combined choice: its switch value turns the switch on and keeps the choice behind it, any other
  // value turns the switch off.
  if (item.combined !== undefined) {
    setOwn(document, item.combined, value === item.combinedValue);
    if (value === item.combinedValue) return { name, document };
  }
  setOwn(node, parts[parts.length - 1], clone(value));
  return { name, document };
}

// Theme edits remember the accent the user had before a wallpaper colour took its place
// (logic/theme.mjs keepOwnAccent): the user's colour field is their own pick, and goes on their list of
// colours; the wallpaper swatches are not.
const accentSources = { accent: 'own', wallpaperAccent: 'wallpaper' };

export function commitCheck(documents, item, value) {
  const written = writeValue(documents, item, value);
  const name = written.name;
  let document = written.document;
  if (name === 'theme') {
    const before = own(documents, 'theme') && isObject(documents.theme) ? documents.theme : defaults.theme;
    document = keepOwnAccent(before, document, accentSources[item.key], false);
    if (accentSources[item.key] === 'own') document.savedAccents = rememberAccent(document.savedAccents, document.accent);
  }
  const parsed = parseDocument(name, JSON.stringify(document));
  return parsed.ok ? { ok: true, name, document } : { ok: false, message: parsed.message };
}

// A visibleWhen condition: { key, equals } compares another item's value; { all: [...] } and
// { any: [...] } combine conditions. `read(key)` gives an item's current value, or undefined when the
// page has no such item (a missing item never hides anything).
export function conditionHolds(condition, read) {
  if (!isObject(condition)) return true;
  if (Array.isArray(condition.all)) return condition.all.every(part => conditionHolds(part, read));
  if (Array.isArray(condition.any)) return condition.any.length === 0 || condition.any.some(part => conditionHolds(part, read));
  const value = read(condition.key);
  return value === undefined || value === condition.equals;
}

// The item keys a condition refers to, for the catalog check.
export function conditionKeys(condition) {
  if (!isObject(condition)) return [];
  // No flatMap: the QML JavaScript engine lacks it.
  const parts = Array.isArray(condition.all) ? condition.all : Array.isArray(condition.any) ? condition.any : null;
  if (!parts) return [condition.key];
  return parts.reduce((keys, part) => keys.concat(conditionKeys(part)), []);
}
