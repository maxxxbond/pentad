import assert from 'node:assert/strict';
import test from 'node:test';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
import * as Activation from '../../quickshell/logic/window-activation.mjs';
import { detectIntent } from '../../quickshell/logic/spotlight-intent.mjs';
import { createSearchDispatcher, LauncherSession, moveGridSelection, parseHistory, rankResults, recordLaunch, restoreHomeTile, togglePinned } from '../../quickshell/logic/spotlight-dispatch.mjs';
import {
  createAppsProvider, createClipboardProvider, createFilesProvider, fileKind, fileKindIcons, formatFileSize, searchFileEntries, createDefaultProviders, createMathProvider, createWebSearchProvider,
  evaluateExpression, fuzzyScore, wordStartScore, layoutMatch, localMatchOrder, keyboardEmojiLayouts, parseCliphistLine, parseCliphistList, sameClipboardEntries, parseEmojiPreferences,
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
  const actionHandler = source.match(/    function handleActionKey\(event\) \{(.*?)\n    \}/s)[0];
  const Qt = { NoModifier: 0, ControlModifier: 1, ShiftModifier: 2, AltModifier: 4 };
  for (const [, key] of (handler + actionHandler).matchAll(/Qt\.(Key_\w+)/g)) if (!(key in Qt)) Qt[key] = 100 + Object.keys(Qt).length;
  const moves = [];
  const context = vm.createContext({ Qt, emojiMode: true, home: false, homeTileCount: 0, browseAll: false, guideOpen: false, guideTokens: [],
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
  context.actionSearch = { inputMethodComposing: false, selectedText: '', forceActiveFocus() {} };
  context.spotlight.menuFilterText = '';
  context.spotlight.actions = [{id:'copy-path', shortcut:'Ctrl+C'}, {id:'details', shortcut:'Ctrl+Space'}];
  context.spotlight.actionIndex = 0;
  context.spotlight.chooseMenuAction = row => moves.push(row?.id || 'empty-action');
  context.spotlight.back = () => { moves.push('back'); context.spotlight.page = 'results'; };
  vm.runInContext(actionHandler, context);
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
  assert.equal(key('Key_Tab'), true);
  assert.equal(moves.at(-1), 1);
  assert.equal(key('Key_Tab', Qt.ShiftModifier), true);
  assert.equal(moves.at(-1), -1);
  context.actionSearch.inputMethodComposing = true;
  const before = moves.length;
  assert.equal(key('Key_Return'), false, 'IME owns Enter');
  assert.equal(key('Key_Escape'), false, 'IME owns Escape');
  assert.equal(moves.length, before);
  context.actionSearch.inputMethodComposing = false;
  context.actionSearch.selectedText = 'query';
  assert.equal(key('Key_C', Qt.ControlModifier), false, 'action search owns text selection');
  context.actionSearch.selectedText = '';
  context.spotlight.menuFilterText = 'copy';
  assert.equal(key('Key_C', Qt.ControlModifier), false, 'action query remains an editor');
  assert.equal(key('Key_Return'), true);
  assert.equal(moves.at(-1), 'copy-path');
  context.spotlight.menuFilterText = '';
  context.spotlight.actions = [{id:'delete',shortcut:'Ctrl+Delete'}, {id:'pin',shortcut:'Ctrl+Shift+P'},
    {id:'launch-profiles',shortcut:'Ctrl+Shift+Enter'}];
  assert.equal(key('Key_Delete',Qt.ControlModifier),true);
  assert.equal(moves.at(-1),'delete');
  assert.equal(key('Key_P',Qt.ControlModifier|Qt.ShiftModifier),true);
  assert.equal(moves.at(-1),'pin');
  assert.equal(key('Key_Return',Qt.ControlModifier|Qt.ShiftModifier),true);
  assert.equal(moves.at(-1),'launch-profiles');
  context.spotlight.menuFilterText = 'query';
  const editMoves=moves.length;
  assert.equal(key('Key_Delete',Qt.ControlModifier),false,'editing a query must not delete clipboard data');
  assert.equal(moves.length,editMoves);
  context.spotlight.menuFilterText = '';
  assert.equal(key('Key_Escape'), true);
  assert.equal(moves.at(-1), 'back');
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

// Keep the original scorer as a differential oracle: precedence and the earliest UTF-16
// match positions matter even when all implementations agree that there is a subsequence.
function referenceFuzzyScore(query, target) {
  const q = String(query).toLowerCase().trim().slice(0, 256);
  const t = String(target).toLowerCase().trim().slice(0, 512);
  if (!q || !t) return 0;
  if (q === t) return 100;
  if (t.startsWith(q)) return 80 + q.length / t.length * 15;
  if (t.includes(q)) return 50 + q.length / t.length * 15;
  const initials = t.split(/[\s\-_]+/).map(word => word[0] || '').join('');
  if (initials.includes(q)) return 40 + q.length / initials.length * 20;
  let qi = 0, ti = 0, score = 0, last = -1;
  while (qi < q.length && ti < t.length) {
    if (q[qi] === t[ti]) {
      const previous = t[ti - 1];
      score += ti === 0 || (previous !== undefined && /[\s\-_]/.test(previous)) ? 15 : last === ti - 1 ? 8 : 4;
      last = ti++;
      qi++;
    } else ti++;
  }
  return qi === q.length ? score : 0;
}

test('fuzzy scores are exact for misses, initials, repeated letters, Unicode and caps', () => {
  const edges = ['', ' ', 'a', 'Ab', 'a--b__c', '_a_b_', 'a/b.c', 'abcd', 'aaab', 'a\u2028b\u2029c', 'a\u00a0b',
    'a\ufeffb', 'a\u0085b', 'a\u180eb', 'İ_ß', 'é e\u0301', '😀-🍎',
    '\ud800x', 'x\udc00', '𐐀𐐨', 'a'.repeat(256)+'z', 'a'.repeat(512)+'z', 'a '.repeat(300), null, 123, undefined];
  for (const q of edges) for (const target of edges)
    assert.equal(fuzzyScore(q,target),referenceFuzzyScore(q,target),JSON.stringify([q,target]));
  const pool = ['a','b','c','A','B',' ','-','_','\t','\n','é','К','😀','\ud800','\udc00','\u2003','/','.'];
  let seed=0x5ca1ab1e;
  const random=n=>{ seed ^= seed << 13; seed ^= seed >>> 17; seed ^= seed << 5; return (seed >>> 0) % n; };
  const randomText=n=>Array.from({length:n},()=>pool[random(pool.length)]).join('');
  for(let i=0;i<20000;i++){
    const target=randomText(random(80));
    const query=i%3===0 ? target.split(/[\s\-_]+/).map(word=>word[0]||'').join('').slice(0,1+random(8))
      : i%3===1 ? [...target].filter(()=>random(3)===0).join('') : randomText(random(14));
    assert.equal(fuzzyScore(query,target),referenceFuzzyScore(query,target),JSON.stringify([query,target]));
  }
});

// Preserve the original eager max calculation and ranking as an independent oracle.
function eagerAppSearch(query, apps, layoutQueries = []) {
  const clean = typeof query === 'string' ? query.trim().slice(0, 256) : '';
  if (!Array.isArray(apps)) return [];
  const scored = [];
  for (let i=0;i<Math.min(apps.length,2000);i++) {
    const app=apps[i];
    if(!app || typeof app.id !== 'string' || typeof app.name !== 'string') continue;
    if (!clean) { scored.push({app,score:0}); if(scored.length===500)break; continue; }
    const nameScore = fuzzyScore(clean,app.name)*1.5;
    const commentScore = app.comment ? wordStartScore(clean,app.comment)*0.8 : 0;
    const keywordScore = Array.isArray(app.keywords)
      ? app.keywords.reduce((best,k)=>Math.max(best,wordStartScore(clean,k)),0) : 0;
    const score=Math.round(Math.max(nameScore,commentScore,keywordScore));
    if(score>15) scored.push({app,score});
    else if(layoutQueries.length){
      const match=layoutMatch(layoutQueries,app.name);
      if(match) scored.push({app,score:match.score*1.5,layoutQuery:match.layoutQuery});
    }
  }
  if(clean) scored.sort(localMatchOrder);
  return (clean?scored.slice(0,40):scored).map(({app,score,layoutQuery})=>({
    id:'app-'+app.id,category:'app',title:app.name,subtitle:app.comment||app.exec||'',
    icon:app.iconName||'application-x-executable',score,layoutQuery,
    actions:[{id:'launch-app',label:'Launch '+app.name,shortcut:'Enter',data:{desktopId:app.id}}],
    preview:{type:'app-info',content:app.comment||app.name,
      metadata:{Name:app.name,Executable:app.exec||'',Keywords:Array.isArray(app.keywords)?app.keywords.join(', ')||'None':'None'}},
  }));
}

test('application word-start fields cannot raise a maximum at their proven bounds', () => {
  const entries = [
    {id:'prefix', name:'Photo editor', comment:'Photo',keywords:['photo','editor','media']},
    {id:'exact', name:'Photo',comment:'Photo other',keywords:['photo']},
    {id:'substring', name:'Edit photo project',comment:'Photo',keywords:['photo']},
    {id:'keyword-first', name:'Application',comment:'Photo',keywords:['photo','viewer','editor']},
    {id:'keyword-last', name:'Application 2',comment:'Photo',keywords:['viewer','editor','photo']},
    {id:'comment', name:'Application 3',comment:'Photo',keywords:['viewer']},
    {id:'fuzzy', name:'P-h-o-t-o',comment:'Photo',keywords:['photo']},
    {id:'sparse', name:'Sparse', comment:'comment',keywords:[,'target',,undefined,'']},
    {id:'unicode', name:'İstanbul Café 😀',comment:'Ångström',keywords:['漢字','😀','é','e\u0301']},
    {id:'layout',name:'Calendar',comment:'Time',keywords:['schedule']},
    {id:'non-string-data',name:'123',comment:123,keywords:[null,123,false,undefined]},
    {id:'cap',name:'a'.repeat(260),comment:'a'.repeat(520),keywords:['b'.repeat(520)]},
    null,{}, {id:'invalid',name:3}
  ];
  const queries=['p','photo','editor','target','😀','é','e\u0301','undefined','123','null','a'.repeat(260),'b'.repeat(260),'zzzz',''];
  for(const q of queries) assert.deepEqual(searchIndexedApps(q,entries,['calendar','browser']),eagerAppSearch(q,entries,['calendar','browser']));
  const pool=['Visual Studio Code','Photo','Application','Café','Календар','Browser','target','photo media','editor','😀','zzzzz','漢字'];
  let seed=0x5ca1ab1e;
  const random=n=>{ seed ^= seed << 13; seed ^= seed >>> 17; seed ^= seed << 5; return (seed >>> 0) % n; };
  for(let i=0;i<160;i++){
    const apps=Array.from({length:random(150)},(_,j)=>({id:'fixture-'+j,name:pool[random(pool.length)],comment:pool[random(pool.length)],
      keywords:Array.from({length:random(30)},()=>pool[random(pool.length)])}));
    const q=pool[random(pool.length)].slice(0,1+random(15));
    assert.deepEqual(searchIndexedApps(q,apps,['calendar','browser']),eagerAppSearch(q,apps,['calendar','browser']));
    for(const word of pool) assert.ok(wordStartScore(q,word)<=100);
  }
  assert.equal(wordStartScore('photo','photo'),100);
  assert.ok(fuzzyScore('p','Photo editor')*1.5>100);
});

test('a configured alias is a lower bound, never a ceiling on the fuzzy name score', () => {
  const alias = 'a'.repeat(32);
  const target = {id:'alias-high.desktop',name:'a/'.repeat(31)+'a',keywords:[alias],comment:alias};
  const rows = searchIndexedApps(alias,[target],[],{aliases:[{alias,id:'app-'+target.id}]});
  assert.equal(rows.length,1);
  assert.equal(rows[0].matchedAlias,alias);
  assert.equal(rows[0].score,Math.round(fuzzyScore(alias,target.name)*1.5));
  assert.ok(rows[0].score>200);
  const other = {id:'other.desktop',name:'Other app',keywords:['media'],comment:'different'};
  const direct = searchIndexedApps('fav',[other],[],{aliases:[{alias:'fav',id:'app-'+other.id}]});
  assert.equal(direct[0].score,200);
  assert.equal(direct[0].matchedAlias,'fav');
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

test('cliphist list bounds parsing at the same first 1000 valid entries, preserving exact search results', () => {
  const ordinary = Array.from({length:8500},(_,i) => i % 17 === 0 ? 'malformed' : (8500-i) + '\tfixture ' + i);
  const raw = ['', 'bad', '7\tUnicode Україна\r', '8\t[[ binary data 1920x1080 png 245 KB ]]',
    '9\t' + 'x'.repeat(8193), '7\tduplicate id', ...ordinary, '10\tno trailing newline'].join('\n');
  const previous = raw.split('\n').map(parseCliphistLine).filter(entry => entry !== null);
  const bounded = parseCliphistList(raw);
  assert.equal(bounded.length,1000);
  assert.deepEqual(bounded,previous.slice(0,1000));
  for (const q of ['', 'fixture', 'Україна', 'duplicate', 'image', 'never matches']) {
    assert.deepEqual(searchClipboardEntries(q,bounded),searchClipboardEntries(q,previous));
  }
  for(const sample of ['', '\n', 'bad', '1\tx', '1\tx\r\n', '1\t'+'x'.repeat(8193)+'\n2\ty'])
    assert.deepEqual(parseCliphistList(sample), sample.split('\n').map(parseCliphistLine).filter(Boolean));
  assert.deepEqual(parseCliphistList(null),[]);
  assert.deepEqual(parseCliphistList({text:'1\tfixture'}),[]);
});

test('clipboard snapshot comparison detects recycled IDs, metadata and ordering changes', () => {
  const entries = parseCliphistList('42\tfixture\n41\t[[ binary data 2x3 ]]');
  assert.ok(sameClipboardEntries(entries,parseCliphistList('42\tfixture\n41\t[[ binary data 2x3 ]]')));
  for (const next of [[], entries.slice().reverse(), parseCliphistList('42\tchanged\n41\t[[ binary data 2x3 ]]'),
    parseCliphistList('42\tfixture\n41\t[[ binary data 3x2 ]]'),parseCliphistList('43\tfixture\n41\t[[ binary data 2x3 ]]')])
    assert.equal(sameClipboardEntries(entries,next),false);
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

test('every file extension retains first-category classification without prototype matches', () => {
  const groups = [
    ['image','png jpg jpeg gif webp bmp svg avif tif tiff ico'],
    ['video','mp4 mkv webm mov avi m4v'],
    ['audio','mp3 flac ogg opus wav m4a aac'],
    ['pdf','pdf'],
    ['archive','zip tar gz xz zst 7z rar bz2'],
    ['text','txt md json csv log conf ini toml yaml yml xml html css js mjs ts py sh qml c h cpp rs go java lua'],
    ['document','odt doc docx rtf ods xls xlsx odp ppt pptx epub'],
  ];
  for (const [kind,list] of groups) for (const ext of list.split(' ')) {
    assert.equal(fileKind('file.'+ext),kind);
    assert.equal(fileKind('file.'+ext.toUpperCase()),kind);
    assert.equal(fileKind('.'+ext),'other');
    assert.equal(fileKind('..'+ext),kind);
    assert.equal(fileKind('file.'+ext,true),'folder');
  }
  for (const name of ['', '.', 'file', 'file.', 'file.constructor','file.__proto__',
    'file.toString','file.hasOwnProperty','file.unknown','file.İ','file.日','file.😀',
    'file.png ',null,undefined,0,false,{},['file.png']]) assert.equal(fileKind(name),'other');
  assert.equal(fileKind('file.zip','truthy'),'folder');
});

test('Quick Look uses the final path segment, preserving dotfile, trailing slash and URI rules', () => {
  const file = (path,kind='image',category='file') => ({category,preview:{path,kind,type:'file'}});
  for (const path of ['/fixture/archive.zip/notes.txt','/fixture/folder.jpg/.zip',
    '/fixture/file.zip/','/fixture/a.zip//','/fixture/a.zip//notes.txt','/fixture/a.zip/Makefile',
    '/fixture/a.zip/日%2F #.JPG']) {
    assert.equal(quickLookUri(file(path)),selectionUri(file(path)));
    assert.ok(quickLookUri(file(path)));
  }
  for(const path of ['/fixture/folder.jpg/archive.ZIP','/fixture/a.zip/word.DOCX','/fixture/a.jpg/..zip'])
    assert.equal(quickLookUri(file(path)),'');
  for(const path of ['/fixture/a/../b.jpg','/fixture/a/./b.jpg','//server/a.jpg','/bad\ud800.jpg','/bad\n.jpg'])
    assert.equal(quickLookUri(file(path)),'');
  assert.equal(quickLookUri(file('/fixture/folder.zip/a.jpg','folder')),'');
  assert.equal(quickLookUri(file('/fixture/folder.zip/a.jpg','image','source')),'');
});

test('file classification leaves ranked file results, icons and cap unchanged', () => {
  const entries = Array.from({length:61},(_,i)=>({
    path:'/fixture/photo-'+i+(i%3===0?'.JPG':i%3===1?'.zip':'.unknown'),
    name:'photo-'+i+(i%3===0?'.JPG':i%3===1?'.zip':'.unknown'),
    folder:'/fixture',size:10+i,modified:100+i,score:999-i,directory:i===5
  }));
  const rows=searchFileEntries('photo',entries,'photo');
  assert.equal(rows.length,60);
  assert.deepEqual(rows.map(x=>x.id),entries.slice(0,60).map(x=>'file-'+x.path));
  assert.deepEqual(rows.slice(0,6).map(x=>[x.preview.kind,x.icon]),[
    ['image','image-x-generic'],['archive','package-x-generic'],['other',fileKindIcons.other],
    ['image','image-x-generic'],['archive','package-x-generic'],['folder','folder']
  ]);
  assert.equal(rows[5].preview.size,-1);
  assert.equal(rows[0].score,13);
  assert.equal(rows[59].score,13-59*0.05);
  assert.deepEqual(searchFileEntries('absent',entries,'photo'),[]);
});

test('already-ranked file results keep finder order and skip local name/depth bias', () => {
  const valid = (i, overrides={}) => ({
    path:'/fixture/file-'+i+'.txt', name:'unmatched '+i+'.txt', folder:'/fixture/a/b/c/d/e/f/g/h/i/j',
    score:100-i, size:i, modified:i+10, ...overrides
  });
  const entries = Array.from({length:61},(_,i)=>valid(i));
  entries[0] = valid(0,{path:'relative'});
  entries[60] = valid(60,{score:null,name:'project.txt'});
  const rows = searchFileEntries('project',entries,'project');
  assert.equal(rows.length,59,'cap before filtering, no refill from index 60');
  assert.equal(rows[0].title,'unmatched 1.txt');
  assert.equal(rows[0].score,13);
  assert.equal(rows[58].score,13-58*0.05);
  assert.deepEqual(rows.map(row=>row.id),entries.slice(1,60).map(entry=>'file-'+entry.path));
  assert.deepEqual(searchFileEntries('kind:text',entries,'kind:text').map(row=>row.id),rows.map(row=>row.id));
  assert.deepEqual(searchFileEntries('kind:image',entries,'kind:text'),[]);
  const unranked=[valid(0,{score:null,folder:true})];
  assert.deepEqual(searchFileEntries('kind:text',unranked,'kind:text'),[],
    'an advanced query without confirmed scored results remains empty even with malformed metadata');
});

test('fallback file score preserves prefix and exact capped slash-component depth', () => {
  const folders=['', '/', '///', 'relative', '/a//b/', '日/😀', '/a/b/c/d/e/f/g/h', '/a/b/c/d/e/f/g/h/i',
    '/a/'.repeat(500), null,undefined,0,false];
  const names=['project.txt','a project.txt','a_project.txt','a-project.txt','aproject.txt'];
  const entries=folders.map((folder,i)=>({path:'/fixture/id-'+i+'.txt',name:names[i%names.length],folder,size:i,modified:100+i}));
  entries.splice(3,0,{path:'/fixture/skip.txt',name:'unmatched.txt',folder:true});
  const rows=searchFileEntries('project',entries,'different');
  assert.equal(rows.length,folders.length);
  for(let i=0;i<rows.length;i++){
    const name=names[i%names.length],start=i%5===0?3:i%5===4?0:2;
    const depth=Math.min(9,(folders[i]||'').split('/').length);
    assert.equal(rows[i].title,name);
    assert.equal(rows[i].score,10+start-depth*0.1-i*0.001);
    assert.equal(rows[i].subtitle,(folders[i]||'').slice(0,1024));
  }
});

test('folder metadata retains existing failure path and custom split/slice behavior', () => {
  const entry = {path:'/fixture/project.txt',name:'project.txt',score:1,folder:true};
  assert.throws(()=>searchFileEntries('project',[entry],'project'),TypeError);
  assert.throws(()=>searchFileEntries('project',[entry],'other'),TypeError);
  assert.deepEqual(searchFileEntries('absent',[entry],'other'),[]);
  let splits=0,slices=0;
  const folder={split(sep){assert.equal(sep,'/');splits++;return Array(12).fill('a');},
    slice(from,to){assert.equal(from,0);assert.equal(to,1024);slices++;return 'custom';}};
  const ranked=searchFileEntries('project',[{...entry,folder}],'project')[0];
  const fallback=searchFileEntries('project',[{...entry,folder}],'old')[0];
  assert.equal(ranked.score,13);
  assert.equal(fallback.score,10+3-9*0.1);
  assert.equal(ranked.subtitle,'custom');
  assert.equal(fallback.subtitle,'custom');
  assert.equal(splits,2);
  assert.equal(slices,2);
});

test('clipboard search stops reading previews after first 30 valid matches within the input cap', () => {
  const visited = new Set();
  const entries = Array.from({length:1050},(_,i)=>({id:String(i),isBinary:false,get preview() {
    visited.add(i);
    return 'synthetic match '+i;
  }}));
  const result=searchClipboardEntries('MATCH',entries);
  assert.deepEqual(result.map(x=>x.id),Array.from({length:30},(_,i)=>'clip-'+i));
  assert.deepEqual(result.map(x=>x.score),Array.from({length:30},(_,i)=>100-i));
  assert.deepEqual([...visited],Array.from({length:30},(_,i)=>i));
  visited.clear();assert.equal(searchClipboardEntries('',entries).length,30);
  assert.deepEqual([...visited],Array.from({length:30},(_,i)=>i));
  // Cap the input before matching: sparse rows at 999 count, rows after 999 never count.
  const sparse=new Array(1010);
  sparse[0]=null;
  sparse[8]={id:8,preview:'match invalid id'};
  sparse[12]={id:'12',preview:12};
  sparse[999]={id:'999',preview:'match inside cap',isBinary:false};
  sparse[1000]={id:'outside',get preview(){assert.fail('read beyond cap');}};
  assert.deepEqual(searchClipboardEntries('match',sparse).map(x=>x.id),['clip-999']);
});

test('clipboard bounded selection preserves exact metadata, full-text matches, duplicates and input order', () => {
  const longer='x'.repeat(2048)+'token';
  const entries=[
    {id:'a',preview:'https://www.example.test/token?q=x',isBinary:false},
    {id:'a',preview:'TOKEN duplicate',isBinary:false},
    {id:'b',preview:'PNG image TOKEN (10x10)',isBinary:true},
    {id:'c',preview:longer,isBinary:false},
    {id:'d',preview:'日 ї ToKeN 😀',isBinary:false},
    {id:'e',preview:'not matched',isBinary:false}
  ];
  const before=JSON.stringify(entries);
  const rows=searchClipboardEntries('  TOKEN  ',entries);
  assert.deepEqual(rows.map(x=>x.id),['clip-a','clip-a','clip-b','clip-c','clip-d']);
  assert.deepEqual(rows.map(x=>x.score),[100,99,98,97,96]);
  assert.deepEqual([rows[0].preview.kind,rows[0].preview.host],['link','example.test']);
  assert.equal(rows[2].preview.kind,'image');assert.equal(rows[2].preview.type,'image');
  assert.equal(rows[3].title.length,2048);assert.equal(rows[3].preview.content.length,2048);
  assert.deepEqual(rows[3].actions[0].data,{clipboardId:'c'});
  assert.equal(rows[4].preview.content,'日 ї ToKeN 😀');
  assert.equal(JSON.stringify(entries),before);
  assert.deepEqual(searchClipboardEntries('absent',entries),[]);
  assert.deepEqual(searchClipboardEntries('',null),[]);
});

test('clipboard provider reflects a replacement snapshot and respects cancellation', async () => {
  const provider=createClipboardProvider([{id:'old',preview:'synthetic old marker'}]);
  assert.equal((await provider.search('cb old'))[0].id,'clip-old');
  provider.setEntries([{id:'new',preview:'synthetic new marker'}]);
  assert.deepEqual(await provider.search('cb old'),[]);
  assert.equal((await provider.search('cb new'))[0].id,'clip-new');
  assert.deepEqual(await provider.search('cb new',{aborted:true}),[]);
  provider.setEntries([]);
  assert.deepEqual(await provider.search('cb'),[]);
});

test('ranking projects no new result fields and keeps priority, layout cap, references and duplicate IDs', () => {
  const ordinary = [
    {id:'app-duplicate',category:'app',title:'weak',score:40},
    {id:'app-duplicate',category:'app',title:'strong',score:100},
    {id:'file-a',category:'file',title:'file',score:90},
    {id:'calc-a',category:'calc',title:'calc',score:0},
    {id:'web-a',category:'web',title:'web',score:10000},
    {id:'assistant-a',category:'assistant',title:'ask',score:10000},
    ...Array.from({length:8},(_,i)=>({id:'suggest-'+i,category:'app',title:'suggestion '+i,score:200-i,layoutQuery:'alternate'}))
  ];
  const before=JSON.stringify(ordinary);
  const rows=rankResults(ordinary,{recent:[],pinned:[]},false,1000);
  assert.equal(rows[0],ordinary[3],'calculator priority precedes scores');
  assert.equal(rows[1],ordinary[1]);
  assert.equal(rows[2],ordinary[0],'same category stays grouped; duplicate ID does not merge rows');
  assert.equal(rows[3],ordinary[2]);
  assert.equal(rows.filter(row=>row.layoutQuery).length,5);
  assert.equal(rows.at(-2),ordinary[4],'web before assistant');
  assert.equal(rows.at(-1),ordinary[5]);
  assert.ok(rows.every(row=>ordinary.includes(row)));
  assert.equal(JSON.stringify(ordinary),before);
});

test('ranking keeps exact arithmetic and native engine order for equal and unusual scores', () => {
  const scores = [1e16,1e16-2,0.1,0.2,NaN,Infinity,-Infinity,-0,'1','5',null,undefined,10,10];
  const rows = scores.map((score,i)=>({id:'app-'+i,title:'Fixture '+i,category:'app',score}));
  const history={recent:[],pinned:['app-0','app-4','app-8','app-12']};
  const bonus=row=>history.pinned.includes(row.id)?6:0;
  const expected=rows.slice().sort((a,b)=>b.score+bonus(b)-a.score-bonus(a));
  const result=rankResults(rows,history,false,1000);
  assert.equal(result.length,expected.length);
  for(let i=0;i<result.length;i++)assert.equal(result[i],expected[i]);
  assert.deepEqual(rows.map(row=>row.score),scores);
  assert.equal(rankResults([null],history,false,1000)[0],null);
  const sparse=new Array(4);
  const baseline=Array.from(sparse.slice().sort(()=>0));
  assert.deepEqual(rankResults(sparse,history,false,1000),baseline);
});

test('scoped built-ins avoid reading irrelevant snapshots and keep reusable provider defaults', () => {
  const reads={apps:0,clipboard:0,files:0};
  function entries(key,length,row) {
    const list=new Array(length);
    for(let i=0;i<length;i++)Object.defineProperty(list,i,{get(){reads[key]++;return row;}});
    return list;
  }
  const data={apps:entries('apps',2002,{id:'fixture',name:'Fixture'}),clipboard:entries('clipboard',1002,{id:'x',preview:'fixture'}),files:entries('files',62,{path:'/fixture/a',name:'a'})};
  const check=(scope,categories,expected)=>{
    Object.keys(reads).forEach(key=>reads[key]=0);
    assert.deepEqual(createDefaultProviders(data,scope).map(p=>p.category),categories);
    assert.deepEqual(Object.values(reads),expected);
  };
  check(undefined,['calc','app','clipboard','emoji','file','web'],[2000,1000,60]);
  check('all',['calc','app','file','web'],[2000,0,60]);
  check('home',['app'],[2000,0,0]);
  check('clipboard',['clipboard'],[0,1000,0]);
  check('emoji',['emoji'],[0,0,0]);
  check('calc',['calc'],[0,0,0]);
  check('file',['file'],[0,0,60]);
  check('web',['web'],[0,0,0]);
  for(const scope of ['command','filter','assistant'])check(scope,[],[0,0,0]);
  assert.deepEqual(createDefaultProviders({options:{calculator:false}},'calc'),[]);
  assert.deepEqual(createDefaultProviders({options:{webSearch:false}},'web'),[]);
});

test('query-scoped defaults preserve dispatcher results, snapshots and cancellation', async () => {
  const data={apps:[{id:'cs2.desktop',name:'Counter-Strike 2',keywords:['cs2']}],clipboard:[{id:'1',preview:'fixture clip'}],
    emojiRecords:{en:[['😀','smile',['happy'],'smile']]},emoji:{languages:['en']},
    files:[{path:'/fixture/file.pdf',name:'file.pdf',folder:'/fixture',score:100,size:42,modified:0}],filesQuery:'kind:pdf',
    webTitle:text=>'Web '+text,options:{webEngine:'brave'}};
  function scope(query){const clean=query.trim();if(clean.length>256)return undefined;const intent=detectIntent(query);return intent.mode==='all'&&!intent.cleanQuery?'home':intent.mode;}
  for(const query of ['', ' ', 'c', 'cs2', 'cb', 'cb fixture', 'cb\tword', 'CB fixture', ':', ':smile', '=', '= 3*5', '3*5', '? text', '?x', '> fixture', '/', 'kind:', 'kind:pdf', 'ask: test', 'a longer question', 'a'.repeat(254)+'  tail']){
    const old=await createSearchDispatcher(createDefaultProviders(data)).query(query,true);
    const next=await createSearchDispatcher(createDefaultProviders(data,scope(query))).query(query,true);
    assert.deepEqual(next,old,query);
  }
  const providers=createDefaultProviders(data,'clipboard');data.clipboard.length=0;
  const dispatcher=createSearchDispatcher(providers),stale=dispatcher.query('cb',true);dispatcher.cancel();
  assert.deepEqual(await stale,[]);
  assert.equal((await dispatcher.query('cb',true))[0].id,'clip-1','relevant provider keeps its initial bounded snapshot');
});
