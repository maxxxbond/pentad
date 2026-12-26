// Moving Pentad to a new computer: one file with the settings, the wallpapers and the list of apps,
// written and read by tools/pentad_backup.py. Restoring parses every document with the shell's own
// parser (config.mjs parseDocument), which migrates documents saved by older Pentad versions, and
// saves them through the usual writes, so a document that does not parse is skipped and named.
// Qt-free.

// The setting documents a backup carries; monitor profiles and state documents stay on one computer.
export const DOCUMENTS = Object.freeze(['theme', 'layout', 'interface', 'session', 'spotlight', 'screenshots',
  'wallpaper', 'models', 'input', 'calendars', 'hotkeys', 'ring', 'snippets', 'modes', 'sound']);

const isObject = value => value !== null && typeof value === 'object' && !Array.isArray(value);

// The same whole-word test as models.mjs and the helper: a value under such a key is emptied again
// on restore, in case the file was written by something other than Pentad.
function secretLike(key) {
  const words = String(key).replace(/([a-z0-9])([A-Z])/g, '$1 $2').toLowerCase().split(/[^a-z0-9]+/).filter(Boolean);
  return words.some((word, index) => ['password', 'passwd', 'secret', 'token', 'apikey', 'bearer', 'authorization'].includes(word)
    || (word === 'api' && words[index + 1] === 'key'));
}
export function scrub(value, depth = 0) {
  if (depth > 32) return null;
  if (Array.isArray(value)) return value.map(item => scrub(item, depth + 1));
  if (isObject(value)) {
    const result = {};
    for (const [key, item] of Object.entries(value))
      result[key] = secretLike(key) && typeof item === 'string' ? '' : scrub(item, depth + 1);
    return result;
  }
  if (typeof value === 'string') return value.startsWith('secret://') ? '' : value.replace(/^([a-z][a-z0-9+.-]*:\/\/)[^/@\s]*@/i, '$1');
  return value;
}

// The paths in the wallpaper document after the helper copied the files: moved maps each old path to
// the new one. A path the backup did not carry stays as it was (the picture may exist here too).
export function movedWallpaper(document, moved) {
  if (!isObject(document) || !isObject(moved)) return document;
  const map = path => (typeof path === 'string' && Object.prototype.hasOwnProperty.call(moved, path) ? moved[path] : path);
  const outputs = {};
  for (const [name, path] of Object.entries(isObject(document.outputs) ? document.outputs : {})) outputs[name] = map(path);
  return Object.assign({}, document, { path: map(document.path), outputs });
}

// The documents to save, in DOCUMENTS order, and the ones skipped with the parser's reason.
// texts: { name: JSON text } from the helper's inspect; parse(name, text) is config.mjs parseDocument.
export function restorePlan(texts, moved, parse) {
  const save = [];
  const skipped = [];
  for (const name of DOCUMENTS) {
    if (!isObject(texts) || typeof texts[name] !== 'string') continue;
    let value;
    try { value = JSON.parse(texts[name]); } catch (error) { skipped.push({ name, reason: 'invalid' }); continue; }
    if (!isObject(value)) { skipped.push({ name, reason: 'invalid' }); continue; }
    value = scrub(value);
    if (name === 'wallpaper') value = movedWallpaper(value, moved);
    if (name === 'modes' && Array.isArray(value.items)) value.items = value.items.map(mode => isObject(mode)
      ? Object.assign({}, mode, { wallpaper: movedWallpaper({ path: mode.wallpaper }, moved).path }) : mode);
    const parsed = parse(name, JSON.stringify(value));
    if (parsed && parsed.ok) save.push({ name, value: parsed.value });
    else skipped.push({ name, reason: parsed && parsed.message ? parsed.message : 'invalid' });
  }
  return { save, skipped };
}

// The helper's inspect reply, for the confirmation: when it was made, how much it holds.
export function summary(reply) {
  if (!isObject(reply) || reply.ok !== true) return null;
  const apps = isObject(reply.apps) ? reply.apps : {};
  const count = key => (Number.isInteger(apps[key]) && apps[key] > 0 ? apps[key] : 0);
  const created = Date.parse(reply.created);
  return {
    created: Number.isFinite(created) ? created : 0,
    documents: isObject(reply.documents) ? DOCUMENTS.filter(name => typeof reply.documents[name] === 'string').length : 0,
    wallpapers: Number.isInteger(reply.wallpapers) && reply.wallpapers > 0 ? reply.wallpapers : 0,
    apps: count('repo') + count('aur') + count('flatpak'),
  };
}

const reasons = Object.freeze({
  'not-a-backup': 'This file is not a Pentad backup.',
  'too-new': 'This backup comes from a newer Pentad. Update Pentad first.',
  'not-found': 'The file is gone.',
  'no-folder': 'The folder for the backup does not exist.',
  'no-terminal': 'No terminal found. Set $TERMINAL or install one.',
  timeout: 'This took too long and was stopped.',
  preview: 'Preview only',
  'safe-mode': 'Read only in safe mode',
});
export function failure(reason, text) {
  const t = typeof text === 'function' ? text : source => source;
  return t(reasons[reason] || 'Something went wrong. Nothing was changed.');
}
