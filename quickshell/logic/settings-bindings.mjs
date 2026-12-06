import { defaults, parseDocument } from './config.mjs';
import { keepOwnAccent } from './theme.mjs';

const segments = (path) => String(path).split('.');
const isObject = (value) => value !== null && typeof value === 'object';
const own = (value, key) => isObject(value) && Object.prototype.hasOwnProperty.call(value, key);
const setOwn = (value, key, entry) => Object.defineProperty(value, key, {
  value: entry, writable: true, enumerable: true, configurable: true,
});

export function readValue(documents, item) {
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
  setOwn(node, parts[parts.length - 1], clone(value));
  return { name, document };
}

// Theme edits remember the accent the user had before a wallpaper colour took its place
// (logic/theme.mjs keepOwnAccent): the Accent color field is the user's own pick, the wallpaper
// swatches are not.
const accentSources = { accent: 'own', wallpaperAccent: 'wallpaper' };

export function commitCheck(documents, item, value) {
  const written = writeValue(documents, item, value);
  const name = written.name;
  let document = written.document;
  if (name === 'theme') {
    const before = own(documents, 'theme') && isObject(documents.theme) ? documents.theme : defaults.theme;
    const wallpaper = own(documents, 'wallpaper') && isObject(documents.wallpaper) ? documents.wallpaper : defaults.wallpaper;
    document = keepOwnAccent(before, document, accentSources[item.key], !!(wallpaper && wallpaper.accentFromWallpaper === true));
  }
  const parsed = parseDocument(name, JSON.stringify(document));
  return parsed.ok ? { ok: true, name, document } : { ok: false, message: parsed.message };
}
