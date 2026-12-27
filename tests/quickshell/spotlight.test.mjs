import assert from 'node:assert/strict';
import test from 'node:test';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
import * as Activation from '../../quickshell/logic/window-activation.mjs';
import { detectIntent } from '../../quickshell/logic/spotlight-intent.mjs';
import { createSearchDispatcher, LauncherSession, moveGridSelection, parseHistory, rankResults, recordLaunch, restoreHomeTile, togglePinned } from '../../quickshell/logic/spotlight-dispatch.mjs';
import {
  createAppsProvider, createClipboardProvider, createFilesProvider, fileKind, formatFileSize, searchFileEntries, createDefaultProviders, createMathProvider, createWebSearchProvider,
  evaluateExpression, fuzzyScore, keyboardEmojiLayouts, parseCliphistLine, parseEmojiPreferences,
  resolveEmojiLanguages, searchClipboardEntries, searchEmojiRecords, clipboardKind, pasteKeys, parseSpotlightOptions,
  searchIndexedApps, fileRevealCommands, quickLookUri, selectionUri,
} from '../../quickshell/logic/spotlight-providers.mjs';

const app = (name, score = 100) => ({ id: `app-${name}`, category: 'app', title: name, score, actions: [] });

test('emoji grid navigation handles empty data, boundaries and a partial final row', () => {
  assert.equal(moveGridSelection(0, 0, 5, 'down'), 0);
  assert.equal(moveGridSelection(0, 12, 5, 'down'), 5);
  assert.equal(moveGridSelection(8, 12, 5, 'down'), 11);
  assert.equal(moveGridSelection(11, 12, 5, 'down'), 11);
  assert.equal(moveGridSelection(11, 12, 5, 'up'), 6);
  assert.equal(moveGridSelection(3, 12, 5, 'up'), 3);
  assert.equal(moveGridSelection(0, 12, 5, 'left'), 0);
  assert.equal(moveGridSelection(11, 12, 5, 'right'), 11);
  assert.equal(moveGridSelection(4, 12, 5, 'right'), 5);
  assert.equal(moveGridSelection(5, 12, 5, 'left'), 4);
});

test('Spotlight keys route emoji navigation while preserving text editing and other pages', () => {
  const source = readFileSync(new URL('../../quickshell/shell/SpotlightHost.qml', import.meta.url), 'utf8');
  const handler = source.match(/    function handleKey\(event\) \{(.*?)\n    \}/s)[1];
  const Qt = { NoModifier: 0, ControlModifier: 1, ShiftModifier: 2, AltModifier: 4 };
  for (const [, key] of handler.matchAll(/Qt\.(Key_\w+)/g)) if (!(key in Qt)) Qt[key] = 100 + Object.keys(Qt).length;
  const moves = [];
  const context = vm.createContext({ Qt, emojiMode: true, home: false, homeTileCount: 0, browseAll: false,
    Dispatch: { restoreHomeTile }, homeTileBookmark: { id: '', index: 0 },
    activeContent: { resultList: { positionViewAtBeginning() {}, revealSelection() {} } },
    openMenu() { moves.push('menu'); },
    Search: { quickLookUri }, previewFile: null,
    resultKeys: { activeFocus: false, forceActiveFocus() { this.activeFocus = true; } },
    search: { cursorPosition: 3, length: 3, selectedText: '', forceActiveFocus() { context.resultKeys.activeFocus = false; } },
    spotlight: {
      pending: false, page: 'results', results: Array.from({ length: 12 }, (_, i) => app(String(i))), selectedIndex: 0,
      move(delta) { moves.push(delta); if (this.page === 'results') this.selectedIndex += delta; },
      showDetails() { moves.push('preview'); },
    },
    emojiGrid: { move(direction) { moves.push(direction); } },
  });
  function key(name, modifiers = 0) {
    context.event = { key: Qt[name], modifiers, accepted: false };
    vm.runInContext(`(function(event) { ${handler} })(event)`, context, { timeout: 1000 });
    return context.event.accepted;
  }
  assert.equal(key('Key_Down'), true);
  assert.equal(key('Key_Right'), true);
  assert.deepEqual(moves, ['down', 'right']);
  assert.equal(key('Key_Left', Qt.ControlModifier), false, 'Ctrl+Left edits the query');
  assert.equal(key('Key_Left', Qt.ShiftModifier), false, 'Shift+Left selects query text');
  context.search.cursorPosition = 1;
  assert.equal(key('Key_Left'), false, 'arrows inside the query retain caret movement');
  context.search.cursorPosition = 3;
  context.search.selectedText = 'по';
  assert.equal(key('Key_Left'), false, 'selected query text retains caret movement');
  context.emojiMode = false;
  context.spotlight.page = 'actions';
  key('Key_Down');
  assert.deepEqual(moves, ['down', 'right', 1], 'action-list navigation stays linear');
  // Home stays in the same list, including when crossing the old nine-item cutoff.
  Object.assign(context, { home: true, homeTileCount: 6 });
  context.spotlight.page = 'results';
  context.spotlight.selectedIndex = 0;
  assert.equal(key('Key_Right'), true);
  assert.equal(context.spotlight.selectedIndex, 1);
  context.spotlight.selectedResult = context.spotlight.results[1];
  key('Key_Down');
  assert.equal(context.spotlight.selectedIndex, 6, 'from the tiles ↓ goes to the first row');
  context.spotlight.selectedIndex = 8;
  key('Key_Down');
  assert.equal(context.spotlight.selectedIndex, 9);
  assert.equal(context.browseAll, false);
  context.spotlight.selectedIndex = 11;
  key('Key_Down');
  assert.equal(context.spotlight.selectedIndex, 11, 'Down on the last result does not wrap');
  context.spotlight.selectedIndex = 6;
  key('Key_Up');
  assert.equal(context.spotlight.selectedIndex, 1, 'Up returns to the tile the keyboard left');
  key('Key_Up');
  assert.equal(context.spotlight.selectedIndex, 1, 'Up on a tile does not wrap');
  assert.equal(key('Key_Tab'), true);
  assert.equal(moves.at(-1), 'menu', 'Tab opens the actions menu');
  context.home = false;
  context.spotlight.selectedResult = { category: 'file', preview: { kind: 'pdf', type: 'file', path: '/sample.pdf' } };
  assert.equal(key('Key_Space'), false, 'a matched file alone must not steal a query space');
  key('Key_Down');
  assert.equal(key('Key_Space'), true);
  assert.equal(moves.at(-1), 'preview');
  assert.equal(key('Key_Left'), false);
  assert.equal(key('Key_Space'), false, 'caret movement returns to the query');
  context.fileSelection = {
    visible: true, toggle(result) { moves.push(result.preview.path); },
    clear() { moves.push('clear'); }, stash() { moves.push('batch'); },
  };
  assert.equal(key('Key_M', Qt.ControlModifier), true);
  assert.equal(moves.at(-1), '/sample.pdf');
  assert.equal(key('Key_S', Qt.ControlModifier), true);
  assert.equal(moves.at(-1), 'batch');
  context.previewFile = context.spotlight.selectedResult;
  context.quickLook = { stash() { moves.push('single'); } };
  context.spotlight.page = 'details';
  assert.equal(key('Key_S', Qt.ControlModifier), true);
  assert.equal(moves.at(-1), 'single');
  context.spotlight.page = 'results';
  assert.equal(key('Key_M', Qt.ControlModifier | Qt.ShiftModifier), true);
  assert.equal(moves.at(-1), 'clear');
});

test('returning to Spotlight home preserves identity before using the nearest column', () => {
  const tiles = ['one', 'two', 'three', 'four', 'five', 'six', 'seven'].map(name => app(name));
  const fourth = { id: tiles[3].id, index: 3 };
  assert.equal(restoreHomeTile(tiles, 6, fourth), 3);
  assert.equal(restoreHomeTile([tiles[3], ...tiles], 6, fourth), 0);
  assert.equal(restoreHomeTile(tiles.filter(tile => tile.id !== fourth.id), 6, fourth), 3);
  assert.equal(restoreHomeTile(tiles.slice(0, 2), 2, fourth), 1);
  assert.equal(restoreHomeTile([], 0, fourth), 0);
});

test('indexed-file reveal passes the exact encoded sibling and a separate parent fallback', () => {
  const result = path => ({ category: 'file', preview: { path, type: 'file', kind: 'text' } });
  const a = fileRevealCommands(result('/fixture/Résumé #,1.txt'));
  const b = fileRevealCommands(result('/fixture/Résumé #,2.txt'));
  assert.equal(a.showItems[6], 'org.freedesktop.FileManager1.ShowItems');
  assert.equal(a.showItems[7], 'array:string:file:///fixture/R%C3%A9sum%C3%A9%20%23%2C1.txt');
  assert.equal(b.showItems[7], 'array:string:file:///fixture/R%C3%A9sum%C3%A9%20%23%2C2.txt');
  assert.deepEqual(a.openFolder, b.openFolder);
  assert.deepEqual(a.openFolder.slice(-2), ['xdg-open', '/fixture']);
  const subfolder = { category: 'file', preview: { path: '/fixture/child/', type: 'file', kind: 'folder' } };
  assert.equal(fileRevealCommands(subfolder).openFolder.at(-1), '/fixture');
  assert.equal(selectionUri(subfolder), '', 'revealing a folder does not make it selectable for Stash');
  for (const path of ['relative.md', '//host/file', '/fixture/../file', '/fixture/danger\nname'])
    assert.equal(fileRevealCommands(result(path)), null);
  assert.equal(fileRevealCommands({ ...result('/fixture/a.txt'), category: 'source' }), null);
});

test('intent precedence, clean queries and input length are bounded', () => {
  assert.deepEqual(detectIntent(' :fire '), { mode: 'emoji', cleanQuery: 'fire', isMathExpression: false });
  assert.equal(detectIntent('cb token').mode, 'clipboard');
  assert.equal(detectIntent('? arch').cleanQuery, 'arch');
  assert.equal(detectIntent('= 24 * 7').mode, 'calc');
  assert.equal(detectIntent('120 / 4 + 5').isMathExpression, true);
  assert.equal(detectIntent('firefox').mode, 'all');
  assert.equal(detectIntent('x'.repeat(400)).cleanQuery.length, 256);
});

test('app fuzzy matching preserves acronym, prefix and bounded browse behavior', () => {
  assert.ok(fuzzyScore('fire', 'Firefox Web Browser') > 60);
  assert.ok(fuzzyScore('vsc', 'Visual Studio Code') > 30);
  assert.equal(fuzzyScore('kitty', 'GIMP Image Editor'), 0);
  const results = searchIndexedApps('web', [
    { id: 'firefox.desktop', name: 'Firefox', exec: 'firefox', comment: 'Web Browser', keywords: ['internet'] },
    { id: 'editor.desktop', name: 'Editor', exec: 'editor', keywords: [] },
  ]);
  assert.deepEqual(results.map(item => item.title), ['Firefox']);
  assert.equal(results[0].actions[0].data.desktopId, 'firefox.desktop');
  assert.equal(searchIndexedApps('', Array.from({ length: 501 }, (_, index) => ({ id: `${index}`, name: `App ${index}`, keywords: [] }))).length, 500);
  assert.equal(createAppsProvider([]).matches('  '), false);
});

test('home app browsing stops after filling its slice without scoring unseen entries', () => {
  let scannedTail = false;
  const entries = Array.from({ length: 501 }, (_, index) => ({ id: String(index), name: `App ${index}` }));
  Object.defineProperty(entries[500], 'name', { get() { scannedTail = true; return 'Unseen'; } });
  const result = searchIndexedApps('   ', [null, ...entries]);
  assert.equal(result.length, 500);
  assert.equal(result[499].id, 'app-499');
  assert.equal(result[499].score, 0);
  assert.equal(scannedTail, false);
});

const spotlightQml = readFileSync(new URL('../../quickshell/services/Spotlight.qml', import.meta.url), 'utf8');
function spotlightFunction(name, context) {
  const match = spotlightQml.match(new RegExp(`    function ${name}\\(([^)]*)\\) \\{(.*?)\\n    \\}`, 's'));
  return vm.runInNewContext(`(function ${name}(${match[1]}) {${match[2]}})`, context);
}

test('Spotlight focuses a still-live compositor instance rather than dispatching a raw address', () => {
  const calls = [], ref = { address: '0xa', instanceId: 'original' };
  const ctx = { Activation, services: { hyprland: { activateWindow(r) { calls.push([r.address, r.instanceId]); return true; } } },
    currentWindows: () => [{ ...ref, available: true }] };
  const focus = spotlightFunction('focusWindow', ctx);
  assert.equal(focus({ ...ref, instanceId: 'stale' }), false);
  assert.equal(focus('0xa'), false);
  assert.equal(focus(ref), true);
  assert.deepEqual(calls, [['0xa', 'original']]);
});

test('Spotlight foreign sessions still exclude the focused window without advertising paste', () => {
  const active = { address: '0xa', class: 'editor' };
  const context = vm.createContext({
    visible: false, choosingWindowsFor: null, Workspaces: { focusedOutput: () => ({ name: 'DP-1' }) },
    Quickshell: { screens: [{ name: 'DP-1' }] },
    services: {
      compositor: { hyprland: false }, preview: true,
      hyprland: { activeWindow: () => active },
      navigation: { cancel() {} }, popups: { close() {} },
    },
    resetTimer: {}, pasteTimer: { stop() {} }, windowsEnabled: true,
    session: { open() {} }, search() {}, loadHistory() {}, loadSources() {}, fileIndexAvailable: false,
    currentWindows: () => [active, { address: '0xb' }], steamIconsRequested: true,
  });
  const toggle = spotlightFunction('toggle', context);
  toggle();
  assert.equal(context.pasteTarget, null);
  assert.deepEqual(Array.from(context.windows, row => row.address), ['0xb']);
  context.visible = false;
  context.services.compositor.hyprland = true;
  toggle();
  assert.equal(context.pasteTarget, active);
});

test('a late unavailable index reply does not retry the old query or lose the current fallback', () => {
  const index = [], fallback = [], accepted = [];
  const context = vm.createContext({
    fileIndexAvailable: true, services: {},
    session: { current: token => token === 'current' },
    fileIndex: { request(payload, reply) { index.push({ payload, reply }); } },
    requestLatest(key, payload, reply) { fallback.push({ key, payload, reply }); },
    accept(token) { accepted.push(token); },
  });
  const findFiles = spotlightFunction('findFiles', context);
  findFiles('old', 'old');
  findFiles('new', 'current');
  index[0].reply({ ok: false, reason: 'unavailable' });
  assert.equal(fallback.length, 0);
  // An overlapping status probe may mark the live index unavailable first.
  context.fileIndexAvailable = false;
  index[1].reply({ ok: false, reason: 'unavailable' });
  assert.equal(fallback.length, 1);
  assert.equal(fallback[0].payload.query, 'new');
  fallback[0].reply({ ok: true, files: ['/sample'] });
  assert.deepEqual(context.files, ['/sample']);
  assert.deepEqual(accepted, ['current']);
});

test('app search ignores letters scattered through descriptions and keywords', () => {
  const apps = [
    { id: 'discord.desktop', name: 'Discord', comment: 'All-in-one cross-platform voice and text chat for gamers', keywords: ['chat'] },
    { id: 'firefox.desktop', name: 'Firefox', comment: 'Browse the World Wide Web', keywords: ['Internet', 'WWW'] },
    { id: 'kitty.desktop', name: 'kitty', comment: 'Fast, feature-rich, GPU based terminal', keywords: ['shell'] },
    { id: 'org.gnome.Console.desktop', name: 'Console', comment: 'Terminal Emulator', keywords: ['command', 'prompt'] },
    { id: 'telegram.desktop', name: 'Telegram', comment: 'Official desktop version of Telegram messaging app', keywords: [] },
  ];
  const titles = searchIndexedApps('ter', apps).map(item => item.title);
  assert.deepEqual(titles.slice(0, 2).sort(), ['Console', 'kitty']);
  assert.ok(!titles.includes('Discord'));
  assert.ok(!titles.includes('Firefox'));
  assert.ok(searchIndexedApps('www', apps).some(item => item.title === 'Firefox'));
  assert.ok(searchIndexedApps('chat', apps).some(item => item.title === 'Discord'));
});

test('math parser is bounded and never evaluates arbitrary JavaScript', async () => {
  assert.equal(evaluateExpression('2 + 3 * 4').result, 14);
  assert.equal(evaluateExpression('(2 + 3) * 4').result, 20);
  assert.equal(evaluateExpression('2 ^ 10').result, 1024);
  assert.equal(evaluateExpression('sqrt(144) + pi').success, true);
  assert.equal(evaluateExpression('1 / 0').success, false);
  assert.equal(evaluateExpression('1.2.3 + 4').success, false);
  assert.equal(evaluateExpression('globalThis.process.exit()').success, false);
  assert.equal(evaluateExpression('1'.repeat(300)).success, false);
  const provider = createMathProvider();
  assert.equal(provider.matches('= 25 * 4'), true);
  assert.equal((await provider.search('25 * 4'))[0].title, '100');
});

test('cliphist parsing rejects unsafe IDs and clipboard results stay bounded', async () => {
  assert.deepEqual(parseCliphistLine('42\thello world'), { id: '42', isBinary: false, preview: 'hello world' });
  assert.deepEqual(parseCliphistLine('99\t[[ binary data 1920x1080 png 245 KB ]]'), {
    id: '99', isBinary: true, preview: 'PNG image (1920x1080, 245 KB)',
  });
  assert.equal(parseCliphistLine('1;touch /tmp/x\tbad'), null);
  const entries = Array.from({ length: 35 }, (_, index) => ({ id: String(index), isBinary: false, preview: `token ${index}` }));
  assert.equal(searchClipboardEntries('token', entries).length, 30);
  const provider = createClipboardProvider(entries);
  assert.equal(provider.matches('cb'), true);
  assert.equal((await provider.search('cb token')).length, 30);
});

test('clipboard entries are classified for their glyph and preview', () => {
  const kind = preview => clipboardKind({ id: '1', isBinary: false, preview });
  assert.equal(clipboardKind({ id: '1', isBinary: true, preview: 'PNG image' }), 'image');
  assert.equal(kind('https://www.example.org/a?b=1'), 'link');
  assert.equal(kind('see https://example.org'), 'text');
  assert.equal(kind('#1e88e5'), 'color');
  assert.equal(kind('#1e8'), 'color');
  assert.equal(kind('rgb(30, 136, 229)'), 'text');
  assert.equal(kind('#notacolor'), 'text');
  assert.equal(kind('~/Documents/report.pdf'), 'path');
  assert.equal(kind('/ not  a path'), 'text');
  assert.equal(kind('ИГРЫ ПК'), 'text');
  const [link] = searchClipboardEntries('', [{ id: '5', isBinary: false, preview: 'https://www.example.org/x' }]);
  assert.deepEqual([link.preview.kind, link.preview.host], ['link', 'example.org']);
});

test('paste keys follow the setting and pick Ctrl+Shift+V for terminals on auto', () => {
  assert.deepEqual(pasteKeys('auto', 'firefox'), { mods: 'CTRL', key: 'code:55' });
  assert.deepEqual(pasteKeys('auto', 'kitty'), { mods: 'CTRL SHIFT', key: 'code:55' });
  assert.deepEqual(pasteKeys('auto', 'org.wezfurlong.wezterm'), { mods: 'CTRL SHIFT', key: 'code:55' });
  assert.deepEqual(pasteKeys('auto', ''), { mods: 'CTRL', key: 'code:55' });
  assert.deepEqual(pasteKeys('ctrl-v', 'kitty'), { mods: 'CTRL', key: 'code:55' });
  assert.deepEqual(pasteKeys('shift-insert', 'firefox'), { mods: 'SHIFT', key: 'code:118' });
  assert.deepEqual(pasteKeys('nonsense', 'foot'), { mods: 'CTRL SHIFT', key: 'code:55' });
});

test('clipboard options default to paste on Enter and reject unknown values', () => {
  assert.deepEqual([parseSpotlightOptions({}).clipboardEnter, parseSpotlightOptions({}).pasteShortcut], ['paste', 'auto']);
  assert.equal(parseSpotlightOptions({ clipboardEnter: 'copy' }).clipboardEnter, 'copy');
  assert.equal(parseSpotlightOptions({ pasteShortcut: 'ctrl-shift-v' }).pasteShortcut, 'ctrl-shift-v');
  assert.throws(() => parseSpotlightOptions({ clipboardEnter: 'type' }), /clipboardEnter/);
  assert.throws(() => parseSpotlightOptions({ pasteShortcut: 'ctrl-x' }), /pasteShortcut/);
});

test('web provider creates an encoded bounded action preview', async () => {
  const results = await createWebSearchProvider().search('? arch & linux');
  assert.equal(results[0].preview.metadata.Engine, 'DuckDuckGo');
  assert.match(results[0].preview.content, /arch%20%26%20linux/);
  assert.equal(results[0].actions[0].data.url, results[0].preview.content);
  assert.equal((await createWebSearchProvider().search('   ')).length, 0);
});

test('emoji search uses selected languages, deduplicates glyphs and honors cancellation', () => {
  const data = {
    uk: [['🔥', 'вогонь', ['палає'], 'fire'], ['🐈️', 'кіт', ['тварина'], 'cat']],
    en: [['🔥', 'fire', ['hot'], 'fire'], ['🎉', 'party popper', ['tada'], 'tada']],
    de: [['🔥', 'Feuer', ['brand'], 'fire']],
  };
  const results = searchEmojiRecords(':fire', data, { languages: ['uk', 'en', 'de'], displayLocale: 'uk_UA.UTF-8' });
  assert.equal(results.filter(item => item.preview.content === '🔥').length, 1);
  assert.equal(results[0].subtitle, 'вогонь');
  assert.equal(searchEmojiRecords(':fire', data, { languages: ['uk', 'en'], displayLocale: 'de' })[0].subtitle, 'вогонь');
  assert.equal(searchEmojiRecords(':feur', data, { languages: ['de'] })[0].preview.content, '🔥');
  assert.equal(searchEmojiRecords(':вогонь', data, { languages: ['en'] }).length, 0);
  assert.deepEqual(searchEmojiRecords(':fire', data, {}, { aborted: true }), []);
  assert.ok(searchEmojiRecords(':', data).length <= 60);
});

test('emoji language preferences remain bounded and derive language from configured layouts', () => {
  assert.deepEqual(parseEmojiPreferences('{}'), { languages: 'auto' });
  assert.deepEqual(parseEmojiPreferences('{"emoji":{"languages":["uk_UA","zh-HK","uk"]}}'), { languages: ['uk', 'zh-hant'] });
  assert.throws(() => parseEmojiPreferences('{"emoji":{"languages":["unsupported"]}}'));
  assert.deepEqual(keyboardEmojiLayouts({ keyboards: [{ layout: 'us,ua' }, { xkb_layout: 'de' }, null] }), ['us,ua', 'de']);
  assert.deepEqual(resolveEmojiLanguages({ locales: ['uk_UA.UTF-8'], layouts: ['de,us'] }), ['uk', 'de', 'en']);
});

test('dispatcher routes by intent, isolates provider errors, browses only on request and drops stale work', async () => {
  let release;
  const pending = new Promise(resolve => { release = resolve; });
  const dispatcher = createSearchDispatcher([
    { category: 'app', matches: () => true, search: async () => [app('Firefox', 40)], browse: async () => [app('Firefox')] },
    { category: 'calc', matches: query => query.startsWith('=') || /^\d.*[+*/-]/.test(query), search: async () => [{ id: 'math', category: 'calc', title: '9', score: 100 }] },
    { category: 'web', matches: () => true, search: async () => { throw new Error('offline'); } },
    { category: 'app', matches: () => { throw new Error('bad provider'); }, search: async () => [] },
    { category: 'app', matches: query => query === 'slow query', search: async () => { await pending; return [app('stale')]; } },
  ]);
  assert.deepEqual(await dispatcher.query(''), []);
  assert.equal((await dispatcher.query('', true)).length, 1);
  const routed = await dispatcher.query('=2 + 7');
  assert.deepEqual(routed.map(item => item.id), ['math']);
  const stale = dispatcher.query('slow query');
  dispatcher.cancel();
  release();
  assert.deepEqual(await stale, []);
});

test('history is bounded and ranked without promoting an unrelated app above exact match', () => {
  let history = parseHistory('{"version":1,"pinned":["app-secret","clipboard-x"],"recent":[]}');
  assert.deepEqual(history.pinned, ['app-secret']);
  history = recordLaunch(history, 'app-Z', 2);
  history = recordLaunch(history, 'app-Z', 3);
  history = togglePinned(history, 'app-B');
  assert.equal(history.recent[0].count, 2);
  const results = [app('weak', 80), { ...app('web', 500), category: 'web' }, app('exact', 150)];
  const ranked = rankResults(results, history);
  assert.deepEqual(ranked.map(item => item.id), ['app-exact', 'app-weak', 'app-web']);
  assert.equal(parseHistory('x'.repeat(300000)).recent.length, 0);
});

test('ranking keeps each kind of result together so a heading appears once', () => {
  const window = (name, score) => ({ id: `window-${name}`, category: 'window', title: name, score });
  const source = (name, group, score) => ({ id: `src-${name}`, category: 'source', group, title: name, score });
  const results = [app('terminal', 200), window('terminal-a', 150), app('kitty', 120), source('box', 'SSH', 140),
    window('terminal-b', 100), source('note', 'Notes', 110), app('xterm', 90), source('build', 'SSH', 80)];
  const ranked = rankResults(results, { pinned: [], recent: [] });
  assert.deepEqual(ranked.map(item => item.id), ['app-terminal', 'app-kitty', 'app-xterm', 'window-terminal-a',
    'window-terminal-b', 'src-box', 'src-build', 'src-note']);
  assert.equal(rankResults(results, { pinned: [], recent: [] }, true).length, results.length);
});

test('launcher session rejects stale updates and preserves selected identity', () => {
  const session = new LauncherSession();
  session.open();
  const old = session.beginQuery(), current = session.beginQuery();
  assert.equal(session.accept(current, [app('A'), app('B')]), true);
  session.move(1);
  assert.equal(session.accept(old, [app('old')]), false);
  assert.equal(session.accept(session.beginQuery(), [app('B'), app('A')]), true);
  assert.equal(session.selectedResult.id, 'app-B');
  session.move(-5);
  assert.equal(session.selectedResult.id, 'app-A');
  session.move(5);
  assert.equal(session.selectedResult.id, 'app-B');
  const action = session.beginAction();
  assert.ok(action);
  assert.equal(session.actionPending, true);
  assert.equal(session.beginAction(), null);
  const newerQuery = session.beginQuery();
  assert.equal(session.endAction(action), false);
  assert.equal(session.actionPending, false);
  assert.equal(session.accept(newerQuery, session.results), true);
  const closedAction = session.beginAction();
  assert.ok(closedAction);
  session.close();
  session.open();
  assert.equal(session.endAction(closedAction), false);
});

test('default provider factory yields all pure provider categories', () => {
  assert.deepEqual(createDefaultProviders().map(provider => provider.category), ['calc', 'app', 'clipboard', 'emoji', 'file', 'web']);
});

test('file results match every word of the name and rank between applications and web search', async () => {
  const entries = [
    { path: '/home/u/Pictures/Trip/Sea Sunset.png', name: 'Sea Sunset.png', folder: '~/Pictures/Trip', directory: false, size: 2048, modified: 1 },
    { path: '/home/u/Documents/sunset-notes.md', name: 'sunset-notes.md', folder: '~/Documents', directory: false, size: 10, modified: 2 },
    { path: '/home/u/Music/Sunsets', name: 'Sunsets', folder: '~/Music', directory: true, size: 4096, modified: 3 },
    { path: 'relative/sunset.png', name: 'sunset.png', folder: '~', size: 1, modified: 1 },
  ];
  const results = searchFileEntries('sunset', entries);
  assert.deepEqual(results.map(item => item.title), ['Sea Sunset.png', 'sunset-notes.md', 'Sunsets']);
  assert.deepEqual(results.map(item => item.preview.kind), ['image', 'text', 'folder']);
  assert.ok(results[1].score > results[0].score, 'a name that starts with the query ranks first');
  assert.ok(results.every(item => item.score > 0 && item.score <= 15));
  assert.equal(results[2].preview.size, -1, 'folders carry no size');
  assert.deepEqual(searchFileEntries('sea notes', entries).map(item => item.title), [], 'every word must be in the name');
  assert.deepEqual(searchFileEntries('sea sunset', entries).map(item => item.title), ['Sea Sunset.png']);
  // The live index ranks its files itself and sends a score with each: for the text they answer
  // they are kept as they came, including ones found by a folder name or by letters in order.
  const scored = [
    { path: '/home/u/pentad/README.md', name: 'README.md', folder: '~/pentad', size: 1, modified: 1, score: 65.6 },
    { path: '/home/u/Notes/pentad-readme.txt', name: 'pentad-readme.txt', folder: '~/Notes', size: 1, modified: 1, score: 40 },
  ];
  assert.deepEqual(searchFileEntries('pentad readme', scored, 'Pentad readme ').map(item => item.title), ['README.md', 'pentad-readme.txt']);
  const rankedScores = searchFileEntries('pentad readme', scored, 'pentad readme').map(item => item.score);
  assert.ok(rankedScores[0] > rankedScores[1] && rankedScores.every(score => score > 0 && score <= 15), 'the order they came in is kept, below applications');
  assert.deepEqual(searchFileEntries('pentad readme q', scored, 'pentad readme').map(item => item.title), [],
    'for other text the names are filtered here until the next answer arrives');
  assert.deepEqual(searchFileEntries('readme', scored, 'pentad readme').map(item => item.title), ['README.md', 'pentad-readme.txt']);
  assert.deepEqual(searchFileEntries('sunset', entries, 'sunset').map(item => item.title), ['Sea Sunset.png', 'sunset-notes.md', 'Sunsets'],
    'entries without scores (plocate, fd) are filtered and ranked here');
  const provider = createFilesProvider(entries);
  assert.equal(provider.matches('s'), false);
  const dispatched = await createSearchDispatcher([createAppsProvider([{ id: 'sunset.desktop', name: 'Sunset', exec: 'sunset' }]),
    provider, createWebSearchProvider()]).query('sunset');
  const ranked = rankResults(dispatched, { pinned: [], recent: [] });
  assert.deepEqual(ranked.map(item => item.category), ['app', 'file', 'file', 'file', 'web']);
  assert.deepEqual(await createSearchDispatcher([provider]).query('= sunset'), [], 'other modes leave files out');
});

test('Quick Look encodes local previewable files with the exact Stash URI', () => {
  const file = (path, kind = 'image') => ({ category: 'file', preview: { path, kind, type: 'file' } });
  assert.equal(quickLookUri(file('/tmp/Sea #3%?.JPG')), 'file:///tmp/Sea%20%233%25%3F.JPG');
  assert.equal(quickLookUri(file('/tmp/notes.pdf', 'pdf')), 'file:///tmp/notes.pdf');
  assert.equal(quickLookUri(file('/tmp/notes.py', 'text')), 'file:///tmp/notes.py');
  assert.equal(quickLookUri(file('/tmp/video.mp4', 'video')), 'file:///tmp/video.mp4');
  assert.equal(quickLookUri(file('/tmp/music.ogg', 'audio')), 'file:///tmp/music.ogg');
  assert.equal(quickLookUri(file('/tmp/Makefile', 'other')), 'file:///tmp/Makefile');
  assert.equal(quickLookUri(file('/tmp/backup.zip', 'archive')), '');
  assert.equal(quickLookUri(file('/tmp/' + 'a'.repeat(540) + '.png')).length, 556);
  for (const path of ['//host/share.jpg', 'file:///tmp/a.jpg', 'relative.jpg', '/tmp/../doc.jpg',
    '/tmp/\0.png', '/tmp/\n.png', '/tmp/\ud800.png', 'https://host/example.png'])
    assert.equal(quickLookUri(file(path)), '', path);
  for (const category of ['source', 'clipboard', 'app'])
    assert.equal(quickLookUri({ ...file('/tmp/file.jpg'), category }), '');
  assert.equal(quickLookUri(file('/tmp/folder.jpg', 'folder')), '');
  assert.equal(quickLookUri(null), '');
});

test('file kinds and sizes read naturally', () => {
  assert.equal(fileKind('photo.JPEG'), 'image');
  assert.equal(fileKind('archive.tar.zst'), 'archive');
  assert.equal(fileKind('.bashrc'), 'other');
  assert.equal(fileKind('Photos', true), 'folder');
  assert.equal(formatFileSize(999), '999 B');
  assert.equal(formatFileSize(1530), '1.5 KB');
  assert.equal(formatFileSize(25_000_000), '25 MB');
  assert.equal(formatFileSize(-1), '');
});

test('Spotlight options drop the calculator or web row and pick the web engine', async () => {
  assert.deepEqual(createDefaultProviders({ options: { calculator: false, webSearch: false } }).map(provider => provider.category),
    ['app', 'clipboard', 'emoji', 'file']);
  const web = createDefaultProviders({ options: { webEngine: 'brave' } }).find(provider => provider.category === 'web');
  const [result] = await web.search('pentad shell');
  assert.equal(result.subtitle, 'https://search.brave.com/search?q=pentad%20shell');
  assert.equal(result.preview.metadata.Engine, 'Brave Search');
});

test('only local file results are markable and their URI is stable across re-ranking', () => {
  const local = path => ({ category: 'file', title: 'short', preview: { kind: 'other', type: 'file', path } });
  const doc = local('/home/demo/notes #1?%23.txt');
  assert.equal(selectionUri(doc), 'file:///home/demo/notes%20%231%3F%2523.txt');
  assert.equal(selectionUri({ ...doc, title: 'renamed label' }), selectionUri(doc));
  for (const path of ['relative', '//server/f', '/a/../b', '/a/./b', '/a\nb', '/bad\ud800', '/α'.repeat(3000)])
    assert.equal(selectionUri(local(path)), '');
  for (const category of ['clipboard', 'source', 'app', 'web'])
    assert.equal(selectionUri({ ...doc, category }), '');
  assert.equal(selectionUri({ ...doc, preview: { ...doc.preview, kind: 'folder' } }), '');
});
