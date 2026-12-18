import assert from 'node:assert/strict';
import { test } from 'node:test';
import { MAX_ENTRIES, MAX_TEXT_LENGTH, addEntry, emptyHistory, parseHistory, pruneMissing, pendingText, queryTokens,
  removeEntry, searchHistory, setText, snippet } from '../../quickshell/logic/capture-history.mjs';

const entry = (name, time, text) => Object.assign({ path: `/pictures/${name}.png`, time, width: 800, height: 500 },
  text === undefined ? {} : { text });

test('parsing drops what it cannot trust and orders newest first', () => {
  assert.deepEqual(parseHistory(null), emptyHistory());
  assert.deepEqual(parseHistory({ version: 2, entries: [] }), emptyHistory());
  const parsed = parseHistory({ version: 1, entries: [entry('a', 10), { path: 'relative.png', time: 5 }, entry('b', 30, 'hi'),
    entry('a', 99), { path: '/x.png', time: -1 }, 'junk', { path: '/y.png', time: 20, width: -4, height: 1e9 }] });
  assert.deepEqual(parsed.entries.map(item => item.path), ['/pictures/b.png', '/y.png', '/pictures/a.png']);
  assert.deepEqual(parsed.entries[1], { path: '/y.png', time: 20, width: 0, height: 0 });
  assert.equal(parsed.entries[0].text, 'hi');
  assert.equal('text' in parsed.entries[2], false);
});

test('adding puts the newest first, replaces a repeated path and caps the list', () => {
  let history = addEntry(addEntry(emptyHistory(), entry('a', 10, 'old')), entry('b', 20));
  assert.deepEqual(history.entries.map(item => item.path), ['/pictures/b.png', '/pictures/a.png']);
  history = addEntry(history, entry('a', 30));
  assert.deepEqual(history.entries.map(item => item.path), ['/pictures/a.png', '/pictures/b.png']);
  assert.equal('text' in history.entries[0], false);
  assert.equal(addEntry(history, { path: 'nope', time: 1 }), history);
  let full = emptyHistory();
  for (let i = 0; i < MAX_ENTRIES + 5; i++) full = addEntry(full, entry('n' + i, i));
  assert.equal(full.entries.length, MAX_ENTRIES);
  assert.equal(full.entries[0].path, `/pictures/n${MAX_ENTRIES + 4}.png`);
});

test('recognised text is stored once, clipped, and pending captures are listed', () => {
  let history = addEntry(addEntry(emptyHistory(), entry('a', 10)), entry('b', 20, ''));
  assert.deepEqual(pendingText(history), ['/pictures/a.png']);
  history = setText(history, '/pictures/a.png', 'x'.repeat(MAX_TEXT_LENGTH + 10));
  assert.equal(history.entries[1].text.length, MAX_TEXT_LENGTH);
  assert.deepEqual(pendingText(history), []);
  assert.equal(setText(history, '/missing.png', 'text'), history);
  assert.equal(setText(history, '/pictures/a.png', 5), history);
});

test('entries leave with their files', () => {
  const history = addEntry(addEntry(emptyHistory(), entry('a', 10)), entry('b', 20));
  assert.deepEqual(removeEntry(history, '/pictures/a.png').entries.map(item => item.path), ['/pictures/b.png']);
  assert.equal(removeEntry(history, '/missing.png'), history);
  assert.deepEqual(pruneMissing(history, history.entries, '0\n').entries.map(item => item.path), ['/pictures/a.png']);
  assert.equal(pruneMissing(history, history.entries, ''), history);
});

test('a late probe cannot prune a new or re-saved capture, even in the same millisecond', () => {
  let history = addEntry(addEntry(emptyHistory(), entry('old', 7)), entry('gone', 8));
  const checked = history.entries;
  history = addEntry(addEntry(history, entry('new', 7)), entry('old', 7));
  assert.equal(pruneMissing(history, checked, '1\n'), history);
  assert.deepEqual(pruneMissing(history, checked, '0\n1\n').entries.map(item => item.path),
    ['/pictures/old.png', '/pictures/new.png']);
  for (const bad of ['0\nnot an index\n', '-1', '2']) assert.equal(pruneMissing(history, checked, bad), history);
});

test('search needs every word, ignores case and also reads the file name', () => {
  let history = emptyHistory();
  history = addEntry(history, entry('invoice', 10, 'Total due: 1 250 EUR\nInvoice No. 2026-118'));
  history = addEntry(history, entry('chat', 20, 'see the invoice I sent'));
  history = addEntry(history, entry('Pentad-20261202', 30));
  assert.deepEqual(searchHistory(history, '').map(item => item.path),
    ['/pictures/Pentad-20261202.png', '/pictures/chat.png', '/pictures/invoice.png']);
  assert.deepEqual(searchHistory(history, 'INVOICE').map(item => item.path), ['/pictures/chat.png', '/pictures/invoice.png']);
  assert.deepEqual(searchHistory(history, 'invoice total').map(item => item.path), ['/pictures/invoice.png']);
  assert.deepEqual(searchHistory(history, '20261202').map(item => item.match), ['']);
  assert.deepEqual(searchHistory(history, 'nothing here'), []);
  assert.equal(searchHistory(history, 'due')[0].match, 'Total due: 1 250 EUR Invoice No. 2026-118');
  assert.equal(searchHistory(history, 'eur', 6)[0].match, '…1 250 EUR Invoi…');
});

test('query words are folded and limited; a snippet marks what it cut', () => {
  assert.deepEqual(queryTokens('  Ｆｕｌｌ  Width '), ['full', 'width']);
  assert.equal(queryTokens('a b c d e f g h i j').length, 8);
  const text = 'alpha '.repeat(20) + 'needle ' + 'omega '.repeat(20);
  const cut = snippet(text, 'needle', 12);
  assert.ok(cut.startsWith('…') && cut.endsWith('…') && cut.includes('needle'));
  assert.equal(snippet('short text', 'missing'), '');
});
