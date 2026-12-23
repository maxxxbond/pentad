// The interface language picker in Settings → Language & region (SettingsLanguageField.qml).
//
// Each language is listed by its own name, the way its speakers look for it, with its English name
// as a hint, translated into the current interface language when the catalog has it ("Deutsch ·
// German", or "Deutsch · Німецька" in Ukrainian). "Auto" says which language it resolves to. The
// list can hold any number of languages, so it filters by either name or by the code.
import { orEnglish, resolveLanguage, sourceLanguage } from './i18n.mjs';

// English names by language tag, for the hint and for search. A tag not listed here shows no hint.
export const languageNames = Object.freeze({
  af: 'Afrikaans', am: 'Amharic', ar: 'Arabic', az: 'Azerbaijani', be: 'Belarusian', bg: 'Bulgarian',
  bn: 'Bengali', bs: 'Bosnian', ca: 'Catalan', cs: 'Czech', cy: 'Welsh', da: 'Danish', de: 'German',
  el: 'Greek', en: 'English', eo: 'Esperanto', es: 'Spanish', et: 'Estonian', eu: 'Basque', fa: 'Persian',
  fi: 'Finnish', fil: 'Filipino', fr: 'French', ga: 'Irish', gl: 'Galician', gu: 'Gujarati', he: 'Hebrew',
  hi: 'Hindi', hr: 'Croatian', hu: 'Hungarian', hy: 'Armenian', id: 'Indonesian', is: 'Icelandic',
  it: 'Italian', ja: 'Japanese', ka: 'Georgian', kk: 'Kazakh', km: 'Khmer', kn: 'Kannada', ko: 'Korean',
  ky: 'Kyrgyz', lo: 'Lao', lt: 'Lithuanian', lv: 'Latvian', mk: 'Macedonian', ml: 'Malayalam',
  mn: 'Mongolian', mr: 'Marathi', ms: 'Malay', my: 'Burmese', nb: 'Norwegian Bokmål', ne: 'Nepali',
  nl: 'Dutch', nn: 'Norwegian Nynorsk', no: 'Norwegian', pa: 'Punjabi', pl: 'Polish', pt: 'Portuguese',
  ro: 'Romanian', ru: 'Russian', si: 'Sinhala', sk: 'Slovak', sl: 'Slovenian', sq: 'Albanian',
  sr: 'Serbian', sv: 'Swedish', sw: 'Swahili', ta: 'Tamil', te: 'Telugu', tg: 'Tajik', th: 'Thai',
  tk: 'Turkmen', tr: 'Turkish', uk: 'Ukrainian', ur: 'Urdu', uz: 'Uzbek', vi: 'Vietnamese', zh: 'Chinese',
});

// The filter field appears once the list is longer than a glance.
export const filterFrom = 8;

// "German" for "de", "Portuguese (BR)" for "pt-BR" or "pt_BR", "" for a tag the table lacks.
export function englishName(code) {
  if (typeof code !== 'string' || code === '') return '';
  const parts = code.split(/[_-]/);
  const base = languageNames[parts[0].toLowerCase()];
  if (!base) return '';
  return parts.length > 1 ? base + ' (' + parts.slice(1).join(' ').toUpperCase() + ')' : base;
}

function nameOf(languages, code) {
  if (code === sourceLanguage) return 'English';
  const found = languages.find(entry => entry.code === code);
  return found ? found.name : code;
}

// The hint under "Auto": the language it resolves to, or, when the system language has no
// catalog, that it is not translated yet (so English shows). `systemName` is the system
// language's own name (Qt's nativeLanguageName); its English name is the fallback.
export function autoHint(languages, systemLocale, systemName, tr) {
  const t = orEnglish(tr);
  const list = Array.isArray(languages) ? languages : [];
  const resolved = resolveLanguage('auto', systemLocale, list.map(entry => entry.code));
  if (resolved !== sourceLanguage) return nameOf(list, resolved);
  const locale = String(systemLocale || '').replace(/[.@].*$/, '');
  const base = locale.split(/[_-]/)[0].toLowerCase();
  if (!base || base === 'c' || base === 'posix' || base === sourceLanguage) return 'English';
  const name = typeof systemName === 'string' && systemName !== '' ? systemName : englishName(base) || base;
  return t.text('{language} is not translated yet', { language: name });
}

// The rows of the picker, in order: Auto, English, then every catalog by its own name.
// `languages` is services.i18n.languages ([{ code, name }]); `shippedCodes` the codes Pentad
// ships, so a catalog from the user's own folder is marked `own`.
export function languageChoices(options) {
  const o = options || {};
  const t = orEnglish(o.tr);
  const languages = Array.isArray(o.languages) ? o.languages : [];
  const shipped = Array.isArray(o.shippedCodes) ? o.shippedCodes : [];
  const hintFor = (code, label) => {
    const english = englishName(code);
    if (!english) return '';
    const shown = t.text(english);
    return shown === label ? '' : shown;
  };
  const rest = languages.filter(entry => entry && entry.code !== sourceLanguage).map(entry => ({
    value: entry.code,
    label: entry.name,
    hint: hintFor(entry.code, entry.name),
    own: !shipped.includes(entry.code),
  })).sort((a, b) => a.label.localeCompare(b.label));
  const resolved = resolveLanguage('auto', o.systemLocale, languages.map(entry => entry.code));
  return [
    { value: 'auto', label: t.text('Auto'), hint: autoHint(languages, o.systemLocale, o.systemName, t), own: false,
      resolved: nameOf(languages, resolved) },
    { value: sourceLanguage, label: 'English', hint: hintFor(sourceLanguage, 'English'), own: false },
  ].concat(rest);
}

// What the closed picker shows: the language's own name, or "Auto · Українська".
export function faceText(choices, value, tr) {
  const list = Array.isArray(choices) ? choices : [];
  const found = list.find(choice => choice.value === value);
  if (!found) return value === undefined || value === null ? '' : String(value);
  if (value === 'auto' && found.resolved) return orEnglish(tr).text('Auto · {language}', { language: found.resolved });
  return found.label;
}

// Rows whose own name, hint, English name or code contain the query (case and spaces ignored).
export function filterChoices(choices, query) {
  const list = Array.isArray(choices) ? choices : [];
  const needle = String(query || '').trim().toLowerCase();
  if (needle === '') return list;
  return list.filter(choice => [choice.label, choice.hint, englishName(choice.value), choice.value]
    .some(text => typeof text === 'string' && text.toLowerCase().indexOf(needle) >= 0));
}

// Where "Help translate" in Settings leads: the translators' guide, with how to add a language on
// your own computer and how to send it to Pentad.
export const translateGuide = 'https://github.com/maxxxbond/pentad/blob/main/docs/development/translations.md';
