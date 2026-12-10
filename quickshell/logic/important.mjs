// Important notifications: the few that light the notch until you look at them. A notification is
// important when it comes from a person you listed, from an app you listed (optionally only with
// one of its own words), when it holds one of your words, or when it is a call or critical and those
// stay on. The rules live in the interface document:
//
//   importantNotifications {
//     people   [{ name, tone }]       a sender name, matched as whole words in the title; tone 0-7
//                                     picks the light's colour, -1 derives one from the name
//     apps     [{ key, words }]       an app key (logic/notification-focus.mjs appKey); with words,
//                                     only its notifications holding one of them
//     words    [string]               whole words or phrases anywhere in the title or body
//     calls    bool                   a call (category "call", "call.incoming"…) is important
//     critical bool                   a critical notification is important
//     breakThrough bool               the light shows during Do not disturb, games and focus
//     sound    bool                   the light plays a sound during Do not disturb
//     hideWhileSharing bool           no names or text while the screen is shared
//   }
//
// "Seen" is the record's own `read` flag: the notification center marks what it shows as read, and
// the notch sheet does the same for its rows. A record the app closes leaves the history and so the
// light. Nothing here touches Qt; services/Notifications.qml applies it.

import { appKey } from './notification-focus.mjs';

export const toneCount = 8;
export const maxPeople = 50;
export const maxApps = 50;
export const maxWords = 50;
const maxText = 80;
// The sheet lists this many rows; the rest is behind "All notifications".
export const sheetRows = 5;

export const importantDefaults = Object.freeze({
  people: [], apps: [], words: [], calls: true, critical: true,
  breakThrough: true, sound: false, hideWhileSharing: true,
});

const isObject = value => value !== null && typeof value === 'object' && !Array.isArray(value);
const flags = ['calls', 'critical', 'breakThrough', 'sound', 'hideWhileSharing'];
const cleanText = value => typeof value === 'string' && value.trim() !== '' && value.length <= maxText;
const validWords = value => Array.isArray(value) && value.length <= maxWords && value.every(cleanText);

// A valid rules object as stored; missing keys fall back to the defaults.
export function validImportant(value) {
  if (value === undefined) return true;
  if (!isObject(value)) return false;
  for (const key of flags) if (value[key] !== undefined && typeof value[key] !== 'boolean') return false;
  if (value.words !== undefined && !validWords(value.words)) return false;
  if (value.people !== undefined && !(Array.isArray(value.people) && value.people.length <= maxPeople
    && value.people.every(person => isObject(person) && cleanText(person.name)
      && Number.isInteger(person.tone) && person.tone >= -1 && person.tone < toneCount))) return false;
  if (value.apps !== undefined && !(Array.isArray(value.apps) && value.apps.length <= maxApps
    && value.apps.every(app => isObject(app) && cleanText(app.key) && (app.words === undefined || validWords(app.words)))))
    return false;
  return true;
}

// The rules with defaults filled in; anything invalid gives the defaults.
export function importantSettings(preferences) {
  const value = isObject(preferences) && validImportant(preferences.importantNotifications)
    ? (preferences.importantNotifications || {}) : {};
  const settings = {};
  for (const key of flags) settings[key] = typeof value[key] === 'boolean' ? value[key] : importantDefaults[key];
  settings.people = (value.people || []).map(person => ({ name: person.name.trim(), tone: person.tone }));
  settings.apps = (value.apps || []).map(app => ({ key: app.key.trim().toLowerCase(),
    words: (app.words || []).map(word => word.trim()) }));
  settings.words = (value.words || []).map(word => word.trim());
  return settings;
}

const isWordChar = ch => ch !== '' && (ch.toLowerCase() !== ch.toUpperCase() || (ch >= '0' && ch <= '9') || ch === '_');

// Whether `phrase` stands in `text` as whole words, ignoring case: "prod" matches "prod is down"
// and "#prod" but not "production". Letters of every script count as word characters.
export function containsWord(text, phrase) {
  const haystack = String(text || '').toLowerCase(), needle = String(phrase || '').trim().toLowerCase();
  if (!needle) return false;
  let from = 0;
  for (;;) {
    const at = haystack.indexOf(needle, from);
    if (at < 0) return false;
    const before = at > 0 ? haystack.charAt(at - 1) : '';
    const after = haystack.charAt(at + needle.length);
    if (!(isWordChar(needle.charAt(0)) && isWordChar(before)) && !(isWordChar(needle.charAt(needle.length - 1)) && isWordChar(after)))
      return true;
    from = at + 1;
  }
}

const isCall = record => /(^|[.-])call([.-]|$)/i.test(String(record.category || ''));

// A colour index for a name when the person has none: the same name always gets the same tone.
export function toneOf(name) {
  let hash = 0;
  const text = String(name || '').toLowerCase();
  for (let i = 0; i < text.length; ++i) hash = (hash * 31 + text.charCodeAt(i)) >>> 0;
  return hash % toneCount;
}

// Why a record is important, or null. `reason` is person | app | word | call | critical, `match` the
// person, app key or word that matched, `tone` the light's colour index.
export function importance(record, settings) {
  if (!isObject(record) || !isObject(settings)) return null;
  const title = String(record.title || ''), text = title + '\n' + String(record.body || '');
  for (const person of settings.people || []) {
    if (containsWord(title, person.name))
      return { reason: 'person', match: person.name, tone: person.tone >= 0 ? person.tone : toneOf(person.name) };
  }
  if (settings.calls && isCall(record)) return { reason: 'call', match: '', tone: toneOf(title) };
  if (settings.critical && record.urgency === 'critical') return { reason: 'critical', match: '', tone: -1 };
  const key = appKey(record);
  const app = key ? (settings.apps || []).find(entry => entry.key === key) : null;
  if (app) {
    if (!app.words.length) return { reason: 'app', match: key, tone: toneOf(key) };
    const word = app.words.find(candidate => containsWord(text, candidate));
    if (word) return { reason: 'word', match: word, tone: toneOf(key) };
  }
  const word = (settings.words || []).find(candidate => containsWord(text, candidate));
  return word ? { reason: 'word', match: word, tone: toneOf(word) } : null;
}

// The rows the notch sheet lists: unread important records, one row per sender (a person writing
// three times is one row with a count), newest first, at most `sheetRows`.
export function importantQueue(history, settings) {
  const rows = [], byGroup = new Map();
  const records = (Array.isArray(history) ? history : []).filter(record => isObject(record) && !record.read)
    .slice().sort((a, b) => b.receivedAt - a.receivedAt || String(a.key).localeCompare(String(b.key)));
  for (const record of records) {
    const why = importance(record, settings);
    if (!why) continue;
    const group = appKey(record) + '\n' + String(record.title || '');
    const row = byGroup.get(group);
    if (row) { row.count += Math.max(1, record.repeat || 1); row.keys.push(record.key); continue; }
    const next = { key: record.key, keys: [record.key], count: Math.max(1, record.repeat || 1), title: String(record.title || ''),
      body: String(record.body || ''), app: String(record.app || ''), receivedAt: record.receivedAt,
      reason: why.reason, match: why.match, tone: why.tone, urgency: record.urgency };
    byGroup.set(group, next);
    rows.push(next);
  }
  return rows;
}

// What the light shows: nothing, a dot in the newest row's tone, or the number of waiting rows.
export function importantLight(queue) {
  const rows = Array.isArray(queue) ? queue : [];
  if (!rows.length) return { visible: false, count: 0, tone: -1, critical: false };
  return { visible: true, count: rows.length, tone: rows[0].tone,
    critical: rows.some(row => row.urgency === 'critical' || row.reason === 'critical') };
}

// The rows as the sheet may draw them. While the screen is shared and the rule holds, no names, no
// text and no colours: a neutral "Important" row per entry.
export function sheetRowsFor(queue, { sharing = false, settings = importantDefaults } = {}) {
  const rows = (Array.isArray(queue) ? queue : []).slice(0, sheetRows);
  if (!(sharing && settings.hideWhileSharing)) return rows.map(row => Object.assign({ hidden: false }, row));
  return rows.map(row => ({ key: row.key, keys: row.keys, count: row.count, receivedAt: row.receivedAt,
    title: '', body: '', app: '', reason: row.reason, match: '', tone: -1, urgency: row.urgency, hidden: true }));
}

// Whether the light shows at all under automatic or manual Do not disturb.
export function lightAllowed(settings, quiet) {
  return !quiet || !isObject(settings) || settings.breakThrough !== false;
}

// The sender a record names, when its title looks like a name (a few short words), else ''.
export function senderName(record) {
  const title = String((record && record.title) || '').trim();
  return title && title.length <= 40 && title.split(/\s+/).length <= 3 ? title : '';
}

// What "Mark as important" offers for a record: its sender as a person (when the title looks like a
// name) and its app.
export function markChoices(record) {
  const choices = [];
  const name = senderName(record);
  if (name) choices.push({ kind: 'person', name });
  const key = appKey(record);
  if (key) choices.push({ kind: 'app', key, name: String((record && record.app) || key) });
  return choices;
}

// The rules after "Mark as important" on a record: kind 'person' adds its sender, 'app' its app;
// without a kind, the sender when the title looks like a name, else the app. Returns the stored
// object, ready for the interface document.
export function markImportant(stored, record, kind) {
  const value = validImportant(stored) && isObject(stored) ? stored : {};
  const next = Object.assign({}, value);
  const name = kind === 'app' ? '' : senderName(record);
  const key = appKey(record);
  const people = (value.people || []).slice(), apps = (value.apps || []).slice();
  if (name) {
    if (!people.some(person => person.name.toLowerCase() === name.toLowerCase()) && people.length < maxPeople)
      people.push({ name, tone: -1 });
    next.people = people;
  } else if (key && kind !== 'person') {
    if (!apps.some(app => app.key === key) && apps.length < maxApps) apps.push({ key });
    next.apps = apps;
  }
  return next;
}

// The rules after "Not important": the person or app that made the record important leaves the list.
export function unmarkImportant(stored, record, settings) {
  const value = validImportant(stored) && isObject(stored) ? stored : {};
  const why = importance(record, settings);
  if (!why) return value;
  const next = Object.assign({}, value);
  if (why.reason === 'person') next.people = (value.people || []).filter(person => person.name.trim() !== why.match);
  else if (why.reason === 'app' || why.reason === 'word') {
    const key = appKey(record);
    if ((value.apps || []).some(app => app.key.trim().toLowerCase() === key))
      next.apps = (value.apps || []).filter(app => app.key.trim().toLowerCase() !== key);
    else next.words = (value.words || []).filter(word => word.trim() !== why.match);
  }
  return next;
}

// Whether an app (logic/notification-focus.mjs appKey) is on the important list.
export function isImportantApp(settings, key) {
  const wanted = String(key || '').trim().toLowerCase();
  return !!wanted && isObject(settings) && (settings.apps || []).some(app => app.key === wanted);
}

// The rules with an app put on or taken off the important list, from Settings → Notifications →
// Applications. Words already kept for the app stay with it while it is on the list.
export function withImportantApp(stored, key, on) {
  const value = validImportant(stored) && isObject(stored) ? stored : {};
  const wanted = String(key || '').trim().toLowerCase();
  if (!wanted) return value;
  const apps = (value.apps || []).filter(app => app.key.trim().toLowerCase() !== wanted);
  const kept = (value.apps || []).find(app => app.key.trim().toLowerCase() === wanted);
  if (on && apps.length < maxApps) apps.push(kept || { key: wanted });
  return Object.assign({}, value, { apps });
}

// The hue of a tone, turned from the accent's around the colour wheel, so every tone keeps the
// palette's saturation and lightness and follows the wallpaper. -1 for no tone (the accent itself).
export function toneHue(baseHue, tone) {
  if (!Number.isInteger(tone) || tone < 0) return -1;
  const base = Number.isFinite(baseHue) && baseHue >= 0 ? baseHue : 0;
  return (base + tone / toneCount) % 1;
}
