// Interface translations.
//
// English is the source language: every user-visible string is written in English in
// the code, and that English text is the key in a translation catalog. A catalog is a
// JSON file in quickshell/catalogs/<code>.json:
//
//   {
//     "name": "Native name of the language",
//     "locale": "xx_XX",             // Qt locale for dates and numbers
//     "plural": "one-other",          // plural rule, see pluralRules below
//     "messages": {
//       "Settings": "...",
//       "{count} file": { "one": "...", "few": "...", "many": "...", "other": "..." },
//       "api key|None": "..."         // "context|source" when one English word needs two translations
//     },
//     "keywords": { "page:sound": "...", "item:dnd": "..." }   // extra search words for Settings
//   }
//
// The language is the one the user chose in Settings, or the system language when the
// choice is "auto". A language without a catalog, a missing message and an empty
// translation all fall back to English.

export const sourceLanguage = 'en';
export const sourceLocale = 'en_US';

// CLDR plural categories for the rule families catalogs can name. English uses one-other.
export const pluralRules = Object.freeze({
  'one-other': n => (n === 1 ? 'one' : 'other'),
  'zero-one-other': n => (n === 0 || n === 1 ? 'one' : 'other'),
  'east-slavic': n => {
    const ten = n % 10, hundred = n % 100;
    if (!Number.isInteger(n)) return 'other';
    if (ten === 1 && hundred !== 11) return 'one';
    if (ten >= 2 && ten <= 4 && (hundred < 12 || hundred > 14)) return 'few';
    return 'many';
  },
  'west-slavic': n => (n === 1 ? 'one' : Number.isInteger(n) && n >= 2 && n <= 4 ? 'few' : 'other'),
  polish: n => {
    const ten = n % 10, hundred = n % 100;
    if (n === 1) return 'one';
    if (!Number.isInteger(n)) return 'other';
    if (ten >= 2 && ten <= 4 && (hundred < 12 || hundred > 14)) return 'few';
    return 'many';
  },
  none: () => 'other',
});

const codePattern = /^[a-z]{2,3}(?:[_-][A-Za-z0-9]{2,8})*$/;

export function isLanguageCode(value) {
  return typeof value === 'string' && codePattern.test(value);
}

export const emptyCatalog = Object.freeze({ code: sourceLanguage, name: 'English', locale: sourceLocale, plural: 'one-other', messages: Object.freeze({}), keywords: Object.freeze({}) });

// Reads a catalog file. Returns the empty (English) catalog when the text is not a valid catalog.
export function parseCatalog(code, text) {
  let value;
  try { value = JSON.parse(text); } catch (_) { return emptyCatalog; }
  if (!value || typeof value !== 'object' || !value.messages || typeof value.messages !== 'object') return emptyCatalog;
  return Object.freeze({
    code,
    name: typeof value.name === 'string' && value.name ? value.name : code,
    locale: typeof value.locale === 'string' && value.locale ? value.locale : code,
    plural: pluralRules[value.plural] ? value.plural : 'one-other',
    messages: value.messages,
    keywords: value.keywords && typeof value.keywords === 'object' ? value.keywords : {},
  });
}

// The language list in catalogs/index.json: [{ code, name }].
export function parseIndex(text) {
  let value;
  try { value = JSON.parse(text); } catch (_) { return []; }
  if (!Array.isArray(value)) return [];
  return value.filter(entry => entry && isLanguageCode(entry.code) && entry.code !== sourceLanguage
    && typeof entry.name === 'string' && entry.name !== '')
    .map(entry => Object.freeze({ code: entry.code, name: entry.name }));
}

// A catalog from the user's folder ($XDG_CONFIG_HOME/pentad/catalogs/<code>.json) layered over the
// shipped one for the same language: its messages and keywords win one by one, and the shipped
// catalog keeps its locale and plural rule. For a language Pentad does not ship, the user's
// catalog stands alone.
export function mergeCatalogs(shipped, user) {
  const base = shipped && shipped !== emptyCatalog ? shipped : null;
  const extra = user && user !== emptyCatalog && user.messages ? user : null;
  if (!extra) return base || emptyCatalog;
  if (!base || base.code !== extra.code) return extra;
  return Object.freeze({
    code: base.code, name: base.name, locale: base.locale, plural: base.plural,
    messages: Object.assign({}, base.messages, extra.messages),
    keywords: Object.assign({}, base.keywords, extra.keywords),
  });
}

// The languages Settings lists: the shipped index, then the user's catalogs ({ code: catalog })
// for languages the index does not have, sorted by code.
export function mergeLanguages(shipped, userCatalogs) {
  const list = Array.isArray(shipped) ? shipped.slice() : [];
  const known = new Set(list.map(entry => entry.code));
  const user = userCatalogs && typeof userCatalogs === 'object' ? userCatalogs : {};
  for (const code of Object.keys(user).sort()) {
    const catalog = user[code];
    if (known.has(code) || code === sourceLanguage || !isLanguageCode(code) || !catalog || catalog === emptyCatalog) continue;
    list.push(Object.freeze({ code, name: catalog.name || code }));
  }
  return list;
}

// The language to show. `choice` is the interface.language setting ("auto", "en" or a
// catalog code), `systemLocale` a Qt locale name such as "de_DE", `available` the codes
// that have a catalog.
export function resolveLanguage(choice, systemLocale, available) {
  const codes = Array.isArray(available) ? available : [];
  if (choice !== 'auto') return codes.includes(choice) ? choice : sourceLanguage;
  const locale = String(systemLocale || '').replace(/\..*$/, '').replace(/@.*$/, '');
  if (!locale || locale === 'C' || locale === 'POSIX') return sourceLanguage;
  const dashed = locale.replace(/_/g, '-');
  const candidates = [locale, dashed, locale.split(/[_-]/)[0].toLowerCase()];
  return candidates.find(code => codes.includes(code)) || sourceLanguage;
}

function lookup(messages, source, context) {
  if (!messages) return undefined;
  if (context) {
    const specific = messages[context + '|' + source];
    if (specific !== undefined && specific !== '') return specific;
  }
  return messages[source];
}

// Replaces {name} with args.name. Unknown names stay as they are.
export function format(text, args) {
  if (!args || typeof text !== 'string' || text.indexOf('{') < 0) return text;
  return text.replace(/\{([A-Za-z0-9_]+)\}/g, (whole, name) =>
    Object.prototype.hasOwnProperty.call(args, name) && args[name] !== undefined && args[name] !== null ? String(args[name]) : whole);
}

// translate(catalog, 'Open {name}', { name }) or translate(catalog, 'None', { context: 'api key' }).
export function translate(catalog, source, args) {
  const english = source === undefined || source === null ? '' : String(source);
  const context = args && typeof args.context === 'string' ? args.context : '';
  const found = lookup(catalog && catalog.messages, english, context);
  const text = typeof found === 'string' && found !== '' ? found : english;
  return format(text, args);
}

// plural(catalog, count, '{count} file', '{count} files', args). The catalog key is the
// singular English form; its value is an object of plural categories.
export function plural(catalog, count, one, other, args) {
  const n = Number(count);
  const values = Object.assign({ count: n }, args || {});
  const context = args && typeof args.context === 'string' ? args.context : '';
  const found = lookup(catalog && catalog.messages, one, context);
  if (found && typeof found === 'object') {
    const rule = pluralRules[catalog.plural] || pluralRules['one-other'];
    const form = found[rule(n)] || found.other;
    if (typeof form === 'string' && form !== '') return format(form, values);
  }
  return format(n === 1 ? one : other, values);
}

// Extra search words a catalog gives for a Settings page ("page:<id>") or item ("item:<key>").
export function keywords(catalog, id) {
  const value = catalog && catalog.keywords ? catalog.keywords[id] : undefined;
  return typeof value === 'string' && value ? value.split(',').map(word => word.trim()).filter(Boolean) : [];
}

// A translator for logic modules: { text(source, args), plural(count, one, other, args), keywords(id) }.
// services.i18n has the same methods; `english` is the fallback when none is given.
export function translator(catalog) {
  return Object.freeze({
    text: (source, args) => translate(catalog, source, args),
    plural: (count, one, other, args) => plural(catalog, count, one, other, args),
    keywords: id => keywords(catalog, id),
  });
}
export const english = translator(emptyCatalog);
export function orEnglish(tr) {
  return tr && typeof tr.text === 'function' && typeof tr.plural === 'function' ? tr : english;
}

// "6.6" with the decimal mark of the language ("decimal mark|." in a catalog).
export function decimal(tr, text) {
  const mark = orEnglish(tr).text('.', { context: 'decimal mark' });
  return mark === '.' ? String(text) : String(text).replace('.', mark);
}

// Month and weekday names for dates written without Qt (the QML JavaScript engine has no Intl).
export const monthNames = Object.freeze(['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August',
  'September', 'October', 'November', 'December']);
export const monthShortNames = Object.freeze(['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec']);
export const weekdayNames = Object.freeze(['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday']);

// "March 5" / "March 5, 2024"; a catalog reorders and translates both ("date|March" is the
// month as it stands in a date). `short` uses the abbreviated month.
export function formatDate(tr, date, withYear, short) {
  const t = orEnglish(tr);
  const index = date.getMonth();
  const name = short ? monthShortNames[index] : monthNames[index];
  const month = t.text(name, { context: short ? 'short date' : 'date' });
  const args = { month, day: date.getDate(), year: date.getFullYear() };
  return withYear ? t.text('{month} {day}, {year}', args) : t.text('{month} {day}', args);
}
