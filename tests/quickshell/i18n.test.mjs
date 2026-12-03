import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, readdirSync } from 'node:fs';
import {
  decimal, emptyCatalog, english, format, formatDate, isLanguageCode, keywords, mergeCatalogs, mergeLanguages, orEnglish, parseCatalog, parseIndex,
  plural, pluralRules, resolveLanguage, translate, translator,
} from '../../quickshell/logic/i18n.mjs';

const catalogRoot = new URL('../../quickshell/catalogs/', import.meta.url);
const read = name => readFileSync(new URL(name, catalogRoot), 'utf8');

const sample = {
  code: 'xx', name: 'Test', locale: 'xx_XX', plural: 'east-slavic',
  messages: {
    Settings: 'Zettings',
    'Open {name}': '{name} zopen',
    None: 'Nul',
    'api key|None': 'No key',
    Empty: '',
    '{count} file': { one: '{count} fl', few: '{count} fls', many: '{count} flz' },
    '{count} line': { one: '{count} ln' },
  },
  keywords: { 'item:dnd': 'quiet, silence ,', 'page:sound': '' },
};

test('translate looks up English text and falls back to English', () => {
  assert.equal(translate(sample, 'Settings'), 'Zettings');
  assert.equal(translate(sample, 'Not in the catalog'), 'Not in the catalog');
  assert.equal(translate(sample, 'Empty'), 'Empty', 'an empty translation is a missing one');
  assert.equal(translate(emptyCatalog, 'Settings'), 'Settings');
  assert.equal(translate(null, 'Settings'), 'Settings');
  assert.equal(translate(sample, undefined), '');
});

test('placeholders are filled in the translation and in the English fallback', () => {
  assert.equal(translate(sample, 'Open {name}', { name: 'Files' }), 'Files zopen');
  assert.equal(translate(sample, 'Close {name}', { name: 'Files' }), 'Close Files');
  assert.equal(format('{a} and {b}', { a: 1 }), '1 and {b}', 'an unknown name stays as it is');
  assert.equal(format('{a}', { a: 0 }), '0');
  assert.equal(format('{a}', { a: null }), '{a}');
  assert.equal(format('no braces', { a: 1 }), 'no braces');
});

test('a context picks its own translation and falls back to the plain one', () => {
  assert.equal(translate(sample, 'None', { context: 'api key' }), 'No key');
  assert.equal(translate(sample, 'None', { context: 'something else' }), 'Nul');
  assert.equal(translate(sample, 'None'), 'Nul');
  assert.equal(translate(emptyCatalog, 'None', { context: 'api key' }), 'None');
});

test('plural forms follow the rule the catalog names', () => {
  const forms = [0, 1, 2, 4, 5, 11, 12, 14, 21, 22, 25, 111].map(n => plural(sample, n, '{count} file', '{count} files'));
  assert.deepEqual(forms, ['0 flz', '1 fl', '2 fls', '4 fls', '5 flz', '11 flz', '12 flz', '14 flz', '21 fl', '22 fls', '25 flz', '111 flz']);
  // A form the catalog leaves out falls back to `other`, then to English.
  assert.equal(plural(sample, 3, '{count} line', '{count} lines'), '3 lines');
  assert.equal(plural(sample, 1, '{count} line', '{count} lines'), '1 ln');
  assert.equal(plural(emptyCatalog, 1, '{count} file', '{count} files'), '1 file');
  assert.equal(plural(emptyCatalog, 0, '{count} file', '{count} files'), '0 files');
  assert.equal(plural(emptyCatalog, 2, '{count} file in {place}', '{count} files in {place}', { place: 'Stash' }), '2 files in Stash');
});

test('every plural rule family returns CLDR categories', () => {
  const categories = new Set(['zero', 'one', 'two', 'few', 'many', 'other']);
  for (const [name, rule] of Object.entries(pluralRules))
    for (let n = 0; n <= 200; n++) assert.ok(categories.has(rule(n)), `${name}(${n})`);
  assert.equal(pluralRules['one-other'](1), 'one');
  assert.equal(pluralRules['zero-one-other'](0), 'one');
  assert.equal(pluralRules['west-slavic'](3), 'few');
  assert.equal(pluralRules.polish(22), 'few');
  assert.equal(pluralRules.polish(12), 'many');
  assert.equal(pluralRules.none(1), 'other');
});

test('the language is the user choice, else the system language, else English', () => {
  const available = ['de', 'pt-BR', 'zh_TW'];
  assert.equal(resolveLanguage('de', 'fr_FR.UTF-8', available), 'de');
  assert.equal(resolveLanguage('fr', 'de_DE.UTF-8', available), 'en', 'a chosen language without a catalog is English');
  assert.equal(resolveLanguage('en', 'de_DE.UTF-8', available), 'en');
  assert.equal(resolveLanguage('auto', 'de_DE.UTF-8', available), 'de');
  assert.equal(resolveLanguage('auto', 'de_AT@euro', available), 'de');
  assert.equal(resolveLanguage('auto', 'pt_BR.UTF-8', available), 'pt-BR');
  assert.equal(resolveLanguage('auto', 'zh_TW', available), 'zh_TW');
  assert.equal(resolveLanguage('auto', 'fr_FR.UTF-8', available), 'en');
  assert.equal(resolveLanguage('auto', 'C', available), 'en');
  assert.equal(resolveLanguage('auto', 'POSIX', available), 'en');
  assert.equal(resolveLanguage('auto', '', available), 'en');
  assert.equal(resolveLanguage('auto', 'de_DE', undefined), 'en');
});

test('language codes are short tags', () => {
  for (const code of ['de', 'pt-BR', 'zh_TW', 'sr-Latn', 'fil']) assert.equal(isLanguageCode(code), true, code);
  for (const code of ['', 'German', 'de-', 'd', '../x', 'de DE', 7, null]) assert.equal(isLanguageCode(code), false, String(code));
});

test('parseCatalog keeps a well-formed catalog and turns anything else into English', () => {
  const parsed = parseCatalog('xx', JSON.stringify(sample));
  assert.equal(parsed.code, 'xx');
  assert.equal(parsed.plural, 'east-slavic');
  assert.equal(translate(parsed, 'Settings'), 'Zettings');
  assert.equal(parseCatalog('xx', JSON.stringify({ messages: {}, plural: 'klingon' })).plural, 'one-other');
  assert.equal(parseCatalog('xx', JSON.stringify({ messages: {} })).name, 'xx');
  assert.equal(parseCatalog('xx', '{ broken'), emptyCatalog);
  assert.equal(parseCatalog('xx', '[]'), emptyCatalog);
  assert.equal(parseCatalog('xx', '{"messages": 3}'), emptyCatalog);
});

test('parseIndex lists valid entries only', () => {
  const entries = [{ code: 'de', name: 'Deutsch' }, { code: 'bad code', name: 'x' }, { code: 'fr' }, { code: 'en', name: 'English' }, 'x'];
  assert.deepEqual(parseIndex(JSON.stringify(entries)), [{ code: 'de', name: 'Deutsch' }]);
  assert.deepEqual(parseIndex('nope'), []);
});

test("the user's catalog is layered over the shipped one, or stands alone for a new language", () => {
  const shipped = parseCatalog('xx', JSON.stringify(sample));
  const user = parseCatalog('xx', JSON.stringify({ name: 'Mine', locale: 'yy_YY', messages: { Settings: 'My settings', Extra: 'Mine' }, keywords: { 'item:dnd': 'hush' } }));
  const merged = mergeCatalogs(shipped, user);
  assert.equal(translate(merged, 'Settings'), 'My settings', "the user's message wins");
  assert.equal(translate(merged, 'Extra'), 'Mine');
  assert.equal(translate(merged, 'Open {name}', { name: 'x' }), 'x zopen', 'the shipped messages stay');
  assert.deepEqual([merged.code, merged.name, merged.locale, merged.plural], ['xx', 'Test', 'xx_XX', 'east-slavic'], 'the shipped catalog keeps its locale and plural rule');
  assert.equal(plural(merged, 2, '{count} file', '{count} files'), '2 fls');
  assert.deepEqual(keywords(merged, 'item:dnd'), ['hush']);
  assert.equal(translate(shipped, 'Settings'), 'Zettings', 'the shipped catalog is not changed');
  assert.equal(mergeCatalogs(shipped, null), shipped);
  assert.equal(mergeCatalogs(shipped, emptyCatalog), shipped);
  assert.equal(mergeCatalogs(null, user), user);
  assert.equal(mergeCatalogs(emptyCatalog, user), user);
  assert.equal(mergeCatalogs(null, null), emptyCatalog);
  const other = parseCatalog('zz', JSON.stringify({ messages: { Settings: 'Z' } }));
  assert.equal(mergeCatalogs(shipped, other), other, 'catalogs of two languages are never mixed');
});

test("Settings lists the shipped languages, then the user's own", () => {
  const shipped = [{ code: 'xx', name: 'Test' }];
  const user = {
    zz: parseCatalog('zz', JSON.stringify({ name: 'Zed', messages: { a: 'b' } })),
    'pt-BR': parseCatalog('pt-BR', JSON.stringify({ messages: { a: 'b' } })),
    xx: parseCatalog('xx', JSON.stringify({ name: 'Other name', messages: { a: 'b' } })),
    en: parseCatalog('en', JSON.stringify({ messages: { a: 'b' } })),
    'not a code': parseCatalog('q', JSON.stringify({ messages: { a: 'b' } })),
    broken: emptyCatalog,
  };
  assert.deepEqual(mergeLanguages(shipped, user), [{ code: 'xx', name: 'Test' }, { code: 'pt-BR', name: 'pt-BR' }, { code: 'zz', name: 'Zed' }]);
  assert.deepEqual(mergeLanguages(shipped, {}), shipped);
  assert.deepEqual(mergeLanguages(undefined, undefined), []);
  assert.equal(resolveLanguage('auto', 'zz_ZZ.UTF-8', mergeLanguages(shipped, user).map(entry => entry.code)), 'zz');
});

test('keywords are a comma list per Settings page or item', () => {
  assert.deepEqual(keywords(sample, 'item:dnd'), ['quiet', 'silence']);
  assert.deepEqual(keywords(sample, 'page:sound'), []);
  assert.deepEqual(keywords(sample, 'item:none'), []);
  assert.deepEqual(keywords(null, 'item:dnd'), []);
});

test('a translator bundles text, plural and keywords; english and orEnglish are the fallback', () => {
  const tr = translator(sample);
  assert.equal(tr.text('Settings'), 'Zettings');
  assert.equal(tr.plural(2, '{count} file', '{count} files'), '2 fls');
  assert.deepEqual(tr.keywords('item:dnd'), ['quiet', 'silence']);
  assert.equal(english.text('Open {name}', { name: 'x' }), 'Open x');
  assert.equal(orEnglish(undefined), english);
  assert.equal(orEnglish('de'), english);
  assert.equal(orEnglish(tr), tr);
});

test('numbers and dates use the catalog decimal mark and word order', () => {
  const tr = translator({ code: 'xx', plural: 'one-other', messages: {
    'decimal mark|.': ',', 'date|March': 'Mzr', 'short date|Mar': 'mz', '{month} {day}': '{day}. {month}', '{month} {day}, {year}': '{day}. {month} {year}',
  }, keywords: {} });
  assert.equal(decimal(tr, '6.6'), '6,6');
  assert.equal(decimal(undefined, '6.6'), '6.6');
  const date = new Date(2026, 2, 7);
  assert.equal(formatDate(undefined, date, false, false), 'March 7');
  assert.equal(formatDate(undefined, date, true, true), 'Mar 7, 2026');
  assert.equal(formatDate(tr, date, false, false), '7. Mzr');
  assert.equal(formatDate(tr, date, true, true), '7. mz 2026');
});

// Every catalog in quickshell/catalogs/ is listed in index.json and is well formed, so a
// contributor's translation fails here rather than in the running shell.
const index = JSON.parse(read('index.json'));
const placeholders = text => new Set([...String(text).matchAll(/\{([A-Za-z0-9_]+)\}/g)].map(match => match[1]));

test('index.json and the catalog files list the same languages, and English has no file', () => {
  assert.ok(Array.isArray(index));
  const listed = index.map(entry => entry.code);
  const files = readdirSync(catalogRoot).filter(name => name.endsWith('.json') && name !== 'index.json').map(name => name.slice(0, -5));
  assert.deepEqual([...listed].sort(), [...files].sort());
  assert.ok(!listed.includes('en'), 'English is the source text in the code, not a catalog');
  assert.equal(new Set(listed).size, listed.length);
  for (const entry of index) {
    assert.ok(isLanguageCode(entry.code), entry.code);
    assert.ok(typeof entry.name === 'string' && entry.name.trim(), entry.code);
  }
  assert.deepEqual(parseIndex(read('index.json')).map(entry => entry.code), listed);
});

for (const { code } of index) {
  test(`catalog ${code} is well formed`, () => {
    const raw = JSON.parse(read(`${code}.json`));
    assert.ok(typeof raw.name === 'string' && raw.name.trim(), 'name');
    assert.ok(typeof raw.locale === 'string' && /^[a-z]{2,3}(_[A-Z]{2})?$/.test(raw.locale), 'locale');
    assert.ok(Object.hasOwn(pluralRules, raw.plural), `plural rule ${raw.plural}`);
    const rule = pluralRules[raw.plural];
    const categories = new Set(Array.from({ length: 200 }, (_, n) => rule(n)).concat(['other']));
    const problems = [];
    for (const [key, value] of Object.entries(raw.messages)) {
      const source = key.includes('|') ? key.slice(key.indexOf('|') + 1) : key;
      if (!source.trim()) problems.push(`empty source: ${key}`);
      if (typeof value === 'string') {
        for (const name of placeholders(value)) if (!placeholders(source).has(name)) problems.push(`${key}: unknown {${name}}`);
      } else if (value && typeof value === 'object' && !Array.isArray(value)) {
        if (!placeholders(source).has('count')) problems.push(`${key}: plural key without {count}`);
        for (const [category, form] of Object.entries(value)) {
          if (!categories.has(category)) problems.push(`${key}: category ${category} is not used by ${raw.plural}`);
          if (typeof form !== 'string' || !form.trim()) problems.push(`${key}.${category}: empty form`);
          else for (const name of placeholders(form)) if (name !== 'count' && !placeholders(source).has(name)) problems.push(`${key}.${category}: unknown {${name}}`);
        }
      } else problems.push(`${key}: not a string or plural object`);
    }
    for (const [key, value] of Object.entries(raw.keywords || {})) {
      if (!/^(page|item):[\w.-]+$/.test(key)) problems.push(`keywords ${key}: not page:<id> or item:<key>`);
      if (typeof value !== 'string') problems.push(`keywords ${key}: not a string`);
    }
    assert.deepEqual(problems, []);
  });
}
