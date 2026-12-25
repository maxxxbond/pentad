import test from 'node:test';
import assert from 'node:assert/strict';
import { MAX_SNIPPETS, defaults, parseSnippets, problem, problemText, spotlightItems, withSnippet, withoutSnippet }
  from '../../quickshell/logic/snippets.mjs';
import { parseDocument } from '../../quickshell/logic/config.mjs';
import { searchSource } from '../../quickshell/logic/spotlight-sources.mjs';
import { journaledDocuments } from '../../quickshell/logic/change-journal.mjs';

const items = [{ keyword: ';mail', text: 'me@example.com' }, { keyword: ';sig', text: 'Best,\nSam' }];
const doc = { schemaVersion: 1, enabled: true, items };

test('the document starts empty and on, and rejects junk without repeating its text', () => {
  assert.deepEqual(parseDocument('snippets', '{}'), { ok: true, value: { schemaVersion: 1, enabled: true, items: [] } });
  assert.deepEqual(parseSnippets(defaults), { schemaVersion: 1, enabled: true, items: [] });
  assert.deepEqual(parseSnippets(doc), doc);
  assert.equal(parseSnippets({ enabled: false }).enabled, false);
  for (const value of [[], { schemaVersion: 2 }, { enabled: 1 }, { items: {} }, { items: [null] }, { items: [{ keyword: ';a' }] },
    { items: [items[0], items[0]] }, { items: new Array(MAX_SNIPPETS + 1).fill(items[0]) }])
    assert.throws(() => parseSnippets(value), JSON.stringify(value).slice(0, 60));
  assert.throws(() => parseSnippets({ items: [{ keyword: 'private words', text: 'secret' }] }),
    error => !/private|secret/.test(error.message));
});

test('a keyword is short, starts with a sign and never hides another', () => {
  const check = (keyword, text = 'x', index = -1) => problem(items, index, keyword, text);
  assert.equal(check(';addr'), '');
  assert.equal(check(';'), 'short');
  assert.equal(check(';' + 'a'.repeat(32)), 'long');
  assert.equal(check(';my mail'), 'space');
  for (const word of ['mail', '1st', 'éa']) assert.equal(check(word), 'sign', word);
  assert.equal(check(';mail'), 'taken');
  assert.equal(check(';mail', 'new', 0), '', 'a snippet keeps its own keyword');
  assert.equal(check(';ma'), 'overlap');
  assert.equal(check(';mailwork'), 'overlap');
  assert.equal(check(';addr', ' \n'), 'empty');
  assert.equal(check(';addr', 'é'.repeat(2000)), '');
  assert.equal(check(';addr', 'é'.repeat(2001)), 'text-long');
  for (const reason of ['short', 'long', 'space', 'sign', 'taken', 'overlap', 'empty', 'text-long', 'full', 'failed'])
    assert.match(problemText(reason), /\.$/, reason);
});

test('the editor adds, changes and removes without touching the given document', () => {
  const added = withSnippet(doc, -1, ';addr', 'Main St 1\r\nKyiv');
  assert.deepEqual(added.items.map(item => item.keyword), [';addr', ';mail', ';sig']);
  assert.equal(added.items[0].text, 'Main St 1\nKyiv');
  assert.equal(withSnippet(added, 1, ';post', 'a').items.length, 3);
  assert.deepEqual(withoutSnippet(doc, 0).items, [items[1]]);
  assert.equal(withoutSnippet({ ...doc, enabled: false }, 0).enabled, false);
  assert.throws(() => withSnippet(doc, -1, ';sig', 'x'));
  assert.equal(doc.items.length, 2);
});

test('Spotlight finds a snippet by keyword or text and pastes the whole of it', () => {
  const source = { id: 'snippets', title: 'Snippets', keyword: 'snip', global: true, commands: false, query: false, icon: '' };
  const found = (query, pastes = true) => searchSource(query, source, spotlightItems(doc, pastes));
  assert.deepEqual(found('snip').map(item => item.title), [';mail', ';sig']);
  assert.equal(found(';mail')[0].title, ';mail');
  const [sig] = found('best');
  assert.equal(sig.subtitle, 'Best, Sam');
  assert.equal(sig.preview.content, 'Best,\nSam');
  assert.deepEqual(sig.actions.map(action => [action.label, action.data.paste, action.data.text]),
    [['Paste', true, 'Best,\nSam'], ['Copy', false, 'Best,\nSam']]);
  assert.deepEqual(found('best', false)[0].actions.map(action => action.label), ['Copy']);
});

test('snippet texts stay out of the settings journal', () => {
  assert.ok(!journaledDocuments.includes('snippets'));
});
