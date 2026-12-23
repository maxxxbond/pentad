import test from 'node:test';
import assert from 'node:assert/strict';
import { parseCatalog, translator } from '../../quickshell/logic/i18n.mjs';
import { autoHint, englishName, faceText, filterChoices, filterFrom, languageChoices } from '../../quickshell/logic/language-picker.mjs';

// A bracketed pseudo-language stands in for a real translation.
const pseudo = translator(parseCatalog('xx', JSON.stringify({
  messages: {
    Auto: '[Auto]', German: '[German]', English: '[English]',
    'Auto · {language}': '[Auto] · {language}', '{language} is not translated yet': '[{language} untranslated]',
  },
})));
const languages = [{ code: 'xx', name: 'Pseudo' }, { code: 'de', name: 'Deutsch' }, { code: 'pt-BR', name: 'Português' }, { code: 'zz', name: 'Zed' }];
const shippedCodes = ['xx', 'de'];

test('englishName reads the base tag and keeps the region', () => {
  assert.equal(englishName('de'), 'German');
  assert.equal(englishName('pt-BR'), 'Portuguese (BR)');
  assert.equal(englishName('zh_TW'), 'Chinese (TW)');
  assert.equal(englishName('zz'), '');
  assert.equal(englishName(''), '');
  assert.equal(englishName(undefined), '');
});

test('choices are Auto, English, then the catalogs by their own names, own files marked', () => {
  const choices = languageChoices({ languages, shippedCodes, systemLocale: 'de_DE.UTF-8', systemName: 'Deutsch' });
  assert.deepEqual(choices.map(choice => choice.value), ['auto', 'en', 'de', 'pt-BR', 'xx', 'zz']);
  assert.deepEqual(choices.map(choice => choice.label), ['Auto', 'English', 'Deutsch', 'Português', 'Pseudo', 'Zed']);
  const byValue = Object.fromEntries(choices.map(choice => [choice.value, choice]));
  assert.equal(byValue.de.hint, 'German');
  assert.equal(byValue['pt-BR'].hint, 'Portuguese (BR)');
  assert.equal(byValue.en.hint, '', 'no hint repeats the name');
  assert.equal(byValue.zz.hint, '', 'an unknown tag has no hint');
  assert.equal(byValue.de.own, false);
  assert.equal(byValue.zz.own, true);
  assert.equal(byValue['pt-BR'].own, true);
  assert.equal(byValue.auto.hint, 'Deutsch');
  assert.equal(byValue.auto.resolved, 'Deutsch');
});

test('hints and Auto follow the interface language', () => {
  const choices = languageChoices({ languages, shippedCodes, systemLocale: 'de_DE', systemName: 'Deutsch', tr: pseudo });
  const byValue = Object.fromEntries(choices.map(choice => [choice.value, choice]));
  assert.equal(byValue.auto.label, '[Auto]');
  assert.equal(byValue.de.hint, '[German]');
  assert.equal(byValue.en.label, 'English', 'English keeps its own name');
  assert.equal(byValue.en.hint, '[English]');
});

test('Auto says which language it shows, or that the system language is not translated', () => {
  assert.equal(autoHint(languages, 'de_DE.UTF-8', 'Deutsch'), 'Deutsch');
  assert.equal(autoHint(languages, 'fr_FR', 'français'), 'français is not translated yet');
  assert.equal(autoHint(languages, 'fr_FR', ''), 'French is not translated yet');
  assert.equal(autoHint(languages, 'fr_FR', '', pseudo), '[French untranslated]');
  assert.equal(autoHint(languages, 'en_GB', 'British English'), 'English');
  assert.equal(autoHint(languages, 'C', ''), 'English');
  assert.equal(autoHint([], '', ''), 'English');
});

test('the closed picker shows the own name, or Auto with the language it resolves to', () => {
  const de = languageChoices({ languages, shippedCodes, systemLocale: 'de_DE', systemName: 'Deutsch' });
  assert.equal(faceText(de, 'auto'), 'Auto · Deutsch');
  assert.equal(faceText(de, 'xx'), 'Pseudo');
  assert.equal(faceText(de, 'en'), 'English');
  const fr = languageChoices({ languages, shippedCodes, systemLocale: 'fr_FR', systemName: 'français', tr: pseudo });
  assert.equal(faceText(fr, 'auto', pseudo), '[Auto] · English');
  assert.equal(faceText(fr, 'gone'), 'gone', 'a saved language without a catalog still shows');
  assert.equal(faceText([], undefined), '');
});

test('the filter matches the own name, the hint, the English name and the code', () => {
  const choices = languageChoices({ languages, shippedCodes, systemLocale: 'de_DE', systemName: 'Deutsch', tr: pseudo });
  const values = query => filterChoices(choices, query).map(choice => choice.value);
  assert.deepEqual(values(''), choices.map(choice => choice.value));
  assert.deepEqual(values('  DEUT '), ['auto', 'de'], 'Auto resolves to Deutsch, so it matches too');
  assert.deepEqual(values('german'), ['de'], 'the untranslated English name is searched');
  assert.deepEqual(values('[german]'), ['de']);
  assert.deepEqual(values('pt-br'), ['pt-BR']);
  assert.deepEqual(values('portuguese'), ['pt-BR']);
  assert.deepEqual(values('nothing like it'), []);
  assert.ok(filterFrom > 3, 'a short list needs no filter');
});
