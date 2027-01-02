import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
import { keyboardLayoutState, otherLayoutQueries } from '../../quickshell/logic/keyboard-layout.mjs';
import * as GameIdentity from '../../quickshell/logic/spotlight-game-identity.mjs';
import * as Personalization from '../../quickshell/logic/spotlight-personalization.mjs';
import * as Search from '../../quickshell/logic/spotlight-providers.mjs';
import * as Sources from '../../quickshell/logic/spotlight-sources.mjs';
import * as Intent from '../../quickshell/logic/spotlight-intent.mjs';
import * as Dispatch from '../../quickshell/logic/spotlight-dispatch.mjs';

const keyboard = (index, layout = 'us,ua', variant = '') => keyboardLayoutState(JSON.stringify({
  keyboards: [{ main: true, layout, variant, active_layout_index: index }],
}));
const text = 'ашкуащч';
const browser = { name: 'Firefox', id: 'firefox.desktop', exec: 'firefox' };
const window = { address: '0x123', title: 'Docs | Firefox', class: 'firefox' };

test('same key positions in both directions, only across configured standard layouts', () => {
  assert.deepEqual(otherLayoutQueries(text.toUpperCase(), keyboard(1)), ['firefox']);
  assert.deepEqual(otherLayoutQueries('ghbdsn', keyboard(0)), ['привіт']);
  assert.deepEqual(otherLayoutQueries('ghbdSn 2', keyboard(0)), ['привіт 2']);
  assert.deepEqual(otherLayoutQueries('yoom', keyboard(1, 'us,de')), ['zoom']);
  assert.deepEqual(otherLayoutQueries('ашкуащч', keyboard(2, 'us,gb,ru,de')), ['firefox']);
  assert.deepEqual(otherLayoutQueries('кув', keyboard(1, 'us,ua,de')), ['red']);
  assert.deepEqual(otherLayoutQueries('gthtrkfl', keyboard(0, 'us,ua,ru')), ['переклад']);
  for (const state of [null, keyboard(0, 'us'), keyboard(1, 'us,ua', ',phonetic'),
    keyboard(1, 'us,ua', 'dvorak,'), keyboard(1, 'us,fr'), keyboard(0)]) {
    assert.deepEqual(otherLayoutQueries(text, state), []);
  }
  for (const q of ['', 'ш', 'fш', '123', 'https://abc', '/home', 'f'.repeat(65)]) {
    assert.deepEqual(otherLayoutQueries(q, keyboard(0)), []);
  }
});

test('layout fallback skips commands, clipboard, calculator, web, emoji, games and provider keywords', () => {
  const sources = ['ssh', 'code', 'game', 'pkg'].map(keyword => ({ keyword }));
  for (const q of ['> exit', 'cb', 'cb notes', ':smile', '= 2', '? fire', 'ssh srv', 'game app', 'code', 'pkg foo']) {
    assert.deepEqual(Sources.layoutSearchQueries(q, keyboard(0), sources), [], q);
  }
  assert.deepEqual(Sources.layoutSearchQueries(text, keyboard(1), sources), ['firefox']);
});

test('wrong-layout hits get normal launch and focus actions but no fuzzy, keyword or duplicate matches', () => {
  const apps = [browser, { name: 'Word', id: 'word', keywords: ['firefox'] },
    { name: 'Someone Firefox', id: 'both', keywords: [text] }, { name: 'Wildfirefox', id: 'wild' }];
  const hits = Search.searchIndexedApps(text, apps, ['firefox']);
  assert.deepEqual(hits.map(item => [item.title, item.layoutQuery]), [['Someone Firefox', undefined], ['Firefox', 'firefox']]);
  assert.deepEqual(hits[1].actions, Search.searchIndexedApps('firefox', apps)[0].actions);
  const win = Sources.searchWindows(text, [window], apps, ['firefox'])[0];
  assert.equal(win.layoutQuery, 'firefox');
  assert.deepEqual(win.actions[0].data, { address: window.address });
  assert.equal(Search.searchIndexedApps(text, apps).length, 1);
  assert.deepEqual(Sources.searchWindows(text, [window]), []);
});

test('window suggestions batch icon lookup for the retained rows', () => {
  let lookups = 0;
  const apps = [{ get id() { lookups++; return 'firefox.desktop'; } }];
  const windows = Array.from({ length: 200 }, (_, i) => ({ ...window, address: '0x' + i.toString(16) }));
  const rows = Sources.searchWindows(text, windows, apps, ['firefox']);
  assert.equal(rows.length, 10);
  assert.equal(lookups, 1, 'ten retained windows of one class share the first catalog lookup');
});

test('pinned suggestions never outrank direct matches or crowd them out of provider limits', () => {
  const apps = Array.from({ length: 60 }, (_, i) => ({ ...browser, id: String(i) }));
  apps.push({ id: 'typed', name: 'Other', comment: text + ' details' });
  const hits = Search.searchIndexedApps(text, apps, ['firefox']);
  assert.equal(hits[0].id, 'app-typed');
  const results = [...hits, { category: 'file', id: 'file-direct', score: 1 },
    { category: 'web', id: 'web', score: 100 }, { category: 'source', id: 'src', score: 2 }];
  const ranked = Dispatch.rankResults(results, { pinned: ['app-1'], recent: [] });
  assert.deepEqual(ranked.slice(0, 4).map(r => r.id), ['app-typed', 'src', 'file-direct', 'app-1']);
  assert.equal(ranked.filter(r => r.layoutQuery).length, 5);
  assert.equal(ranked.at(-1).id, 'web');
});

// Use the service's actual provider wiring. Record I/O boundaries, never open a file or a window.
const service = readFileSync(new URL('../../quickshell/services/Spotlight.qml', import.meta.url), 'utf8');
const body = ['accept', 'settleQuery', 'search'].map(name =>
  service.match(new RegExp('^    function ' + name + '\\(.*?^    }', 'ms'))[0]).join('\n');
async function run(layoutFallback, windowsEnabled = true) {
  const calls = [];
  const ctx = vm.createContext({
    Search, Sources, Dispatch, Intent, appSearchCache: null, Personalization, GameIdentity, steamRoutes:null, rankingHistory:Dispatch.emptyHistory(), aliasIndex: Personalization.compileAliasIndex([]), dedupCatalog: null, askDraftAvailable: false, console, query: text, visible: true, choosingWindowsFor: null,
    session: new Dispatch.LauncherSession(), dispatcher: Dispatch.createSearchDispatcher([]),
    services: { config: { documents: { spotlight: { layoutFallback } } }, desktop: { keyboardLayoutValue: keyboard(1) } },
    windows: [window], windowsEnabled, catalog: [browser], commands: [], toolCommands: [], clipboard: [], emojiRecords: {}, emojiOptions: {},
    files: [], filesQuery: '', sources: [], sourceItems: {}, snippetItems: [], results: [], history: Dispatch.emptyHistory(),
    selectedIndex: 0, rankedQuery: '', tr: (source, args) => args?.query || source,
    findFiles: q => calls.push(['files', q]), askSources: q => calls.push(['sources', q]),
  });
  ctx.session.open();
  vm.runInContext(body + '\nsearch();', ctx);
  await new Promise(resolve => setImmediate(resolve));
  return { calls, items: ctx.results, query: ctx.query };
}

test('the option changes only in-memory matches, never what providers or web search receive', async () => {
  const off = await run(undefined), on = await run(true), withoutWindows = await run(true, false);
  assert.deepEqual(off.items.map(r => r.category), ['web']);
  assert.deepEqual(on.items.map(r => r.category), ['app', 'window', 'web']);
  assert.deepEqual(withoutWindows.items.map(r => r.category), ['app', 'web']);
  assert.equal(on.query, text);
  assert.deepEqual(on.items.at(-1), off.items[0]);
  assert.deepEqual(on.calls, off.calls);
  assert.deepEqual(on.calls, [['files', text], ['sources', text]]);
});


test('compiled layout scoring preserves exact words, alias weighting, ties and fallback shapes', () => {
  const values = ['Firefox', '  FIREFOX  ', 'Wildfirefox', 'An Editor', 'Café', 'İmage', '😀 photo', 'a'.repeat(513), '', null];
  const lists = [['firefox'], [' firefox ', 'FIREFOX'], ['editor', 'café', 'photo'], [], ['ı', 'i'], ['a', 'b', 'c', 'd'], [undefined, 'firefox'], new Set(['firefox']), Array(2)];
  const custom = ['unrelated'];
  custom[Symbol.iterator] = function* () { yield 'firefox'; };
  lists.push(custom);
  for (const queries of lists) {
    const compiled = Search.compileLayoutMatcher(queries);
    for (const title of values)
      for (const alias of values)
        assert.deepEqual(compiled(title, alias), Search.layoutMatch(queries, title, alias));
  }
  const input = ['firefox'];
  const compiled = Search.compileLayoutMatcher(input);
  input[0] = 'editor';
  assert.deepEqual(compiled('Firefox'), { layoutQuery: 'firefox', score: 100 });
  assert.equal(compiled('Editor'), null);
});

test('app layout score is recomputed on the next search after catalog edits and replacement', () => {
  const apps = [{ id: 'fixture.desktop', name: 'Firefox', keywords: ['fixture'] }];
  assert.equal(Search.searchIndexedApps('zzz', apps, ['firefox'])[0].layoutQuery, 'firefox');
  apps[0].name = 'Editor';
  assert.deepEqual(Search.searchIndexedApps('zzz', apps, ['firefox']), []);
  assert.equal(Search.searchIndexedApps('zzz', apps, ['editor'])[0].title, 'Editor');
  apps[0] = { id: 'fixture.desktop', name: 'Photo', keywords: ['zzz'] };
  assert.equal(Search.searchIndexedApps('zzz', apps, ['firefox'])[0].layoutQuery, undefined);
});
