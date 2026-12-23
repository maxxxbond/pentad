// Translations an external widget ships with itself. Qt-free.
//
// A widget folder may hold catalogs/<code>.json in the format of the interface catalogs
// (logic/i18n.mjs): { "plural": "one-other", "messages": { "English text": "translation" } }.
// The host reads the one for the interface language and uses it for that widget alone: for its
// services.text and services.plural, and for the name, labels and help text of its manifest.
// A message the widget's catalog lacks goes to the interface catalog, then stays English.
import { isLanguageCode, plural, sourceLanguage, translate } from './i18n.mjs';

// Where the widget's catalog for `language` is, or '' when there is nothing to read.
export function catalogPath(baseUrl, language) {
  if (typeof baseUrl !== 'string' || !baseUrl || language === sourceLanguage || !isLanguageCode(language)) return '';
  return baseUrl + (baseUrl.endsWith('/') ? '' : '/') + 'catalogs/' + language + '.json';
}

function usable(catalog) {
  return !!catalog && !!catalog.messages && typeof catalog.messages === 'object' && Object.keys(catalog.messages).length > 0;
}

// What the widget's catalog holds for an English text: a string, plural forms, or nothing.
function found(catalog, source, args) {
  const context = args && typeof args.context === 'string' ? args.context : '';
  const specific = context ? catalog.messages[context + '|' + source] : undefined;
  return specific !== undefined && specific !== '' ? specific : catalog.messages[source];
}

// services.text / services.plural for one widget: `name` is 'text' or 'plural', `args` the
// call's arguments, `host(...args)` the interface's own function.
export function widgetText(catalog, name, args, host) {
  if (usable(catalog)) {
    if (name === 'text') {
      const value = found(catalog, String(args[0]), args[1]);
      if (typeof value === 'string' && value !== '') return translate(catalog, args[0], args[1]);
    } else if (name === 'plural') {
      const value = found(catalog, String(args[1]), args[3]);
      if (value && typeof value === 'object') return plural(catalog, args[0], args[1], args[2], args[3]);
    }
  }
  return host(args[0], args[1], args[2], args[3]);
}

// The manifest as the host shows it: `name` and the settings fields' `label`, `help`, `group`
// and option labels translated by the widget's catalog. Text the catalog lacks stays English,
// so the interface catalog can still translate it where it is shown. The manifest itself is
// not changed; without a usable catalog it is returned as it is.
export function localizeManifest(manifest, catalog) {
  if (!usable(catalog) || !manifest || typeof manifest !== 'object') return manifest;
  const tr = value => (typeof value === 'string' && value !== '' ? translate(catalog, value) : value);
  const copy = Object.assign({}, manifest, { name: tr(manifest.name) });
  if (Array.isArray(manifest.settingsFields)) {
    copy.settingsFields = manifest.settingsFields.map(field => {
      if (!field || typeof field !== 'object') return field;
      const next = Object.assign({}, field);
      for (const key of ['label', 'help', 'group']) if (typeof field[key] === 'string') next[key] = tr(field[key]);
      if (Array.isArray(field.options)) next.options = field.options.map(option =>
        (option && typeof option === 'object' && typeof option.label === 'string' ? Object.assign({}, option, { label: tr(option.label) }) : option));
      return next;
    });
  }
  if (Array.isArray(manifest.requires)) {
    copy.requires = manifest.requires.map(item =>
      (item && typeof item === 'object' && typeof item.purpose === 'string' ? Object.assign({}, item, { purpose: tr(item.purpose) }) : item));
  }
  return copy;
}
