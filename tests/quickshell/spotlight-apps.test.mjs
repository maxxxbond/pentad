import assert from 'node:assert/strict';
import test from 'node:test';
import { appWindow, appWindows, catalogPreferenceKey, iconCandidates, indexApplications, prepareApplicationCatalog, resolveIcon } from '../../quickshell/logic/spotlight-apps.mjs';
import { createAppSearchCache, createAppsProvider, searchIndexedApps } from '../../quickshell/logic/spotlight-providers.mjs';
import { parseHistory, rankResults } from '../../quickshell/logic/spotlight-dispatch.mjs';

test('native app index supports sequences, filters hidden entries and keeps launch identities', () => {
  const entries = { length: 6,
    0: { id: 'firefox', name: 'Firefox', icon: 'firefox', genericName: 'Web Browser', keywords: { length: 1, 0: 'internet' } },
    1: { id: 'hidden', name: 'Hidden', noDisplay: true },
    2: { id: 'terminal', name: 'Terminal', comment: 'Command line' },
    3: { id: 'firefox', name: 'Duplicate' },
    4: { id: '', name: 'Invalid' }, 5: null };
  const index = indexApplications(entries);
  assert.deepEqual(index.map(app => app.id), ['firefox.desktop', 'terminal.desktop']);
  assert.equal(searchIndexedApps('browser', index)[0].actions[0].data.desktopId, 'firefox.desktop');
  assert.equal(searchIndexedApps('internet', index)[0].icon, 'firefox');
  assert.deepEqual(searchIndexedApps('unmatchable', index), []);
  assert.equal(searchIndexedApps('', index).length, 2);
  assert.deepEqual(indexApplications(null), []);
});

test('desktop IDs retain pins and usage ranking with the native Quickshell catalog', () => {
  const apps = indexApplications([{ id: 'firefox', name: 'Firefox' }, { id: 'terminal', name: 'Terminal' }]);
  const history = parseHistory(JSON.stringify({ version: 1, pinned: ['app-terminal.desktop'],
    recent: [{ id: 'app-firefox.desktop', count: 30, used: 100 }] }));
  assert.equal(rankResults(searchIndexedApps('', apps), history, true)[0].id, 'app-terminal.desktop');
  const results = searchIndexedApps('', apps).map(result => ({ ...result, score: 100 }));
  assert.equal(rankResults(results, { ...history, pinned: [] })[0].id, 'app-firefox.desktop');
});

test('copies of one desktop entry collapse, keeping the pinned or canonical copy', () => {
  const code = id => ({ id, name: 'Code - OSS', execString: 'code-oss %F', icon: 'code-oss' });
  const entries = [code('vscode'), code('com.visualstudio.code'), code('code-oss'), code('code'),
    { id: 'code-oss-new', name: 'Code - OSS', execString: 'code-oss --new-window %F' },
    { id: 'settings-a', name: 'Settings', execString: 'gnome-control-center' },
    { id: 'settings-b', name: 'Settings', execString: 'systemsettings' },
    { id: 'no-exec-a', name: 'Same' }, { id: 'no-exec-b', name: 'Same' }];
  assert.deepEqual(indexApplications(entries).map(app => app.id), ['code-oss-new.desktop', 'code-oss.desktop',
    'no-exec-a.desktop', 'no-exec-b.desktop', 'settings-a.desktop', 'settings-b.desktop']);
  assert.deepEqual(indexApplications(entries, ['app-vscode.desktop']).filter(app => app.exec === 'code-oss %F').map(app => app.id),
    ['vscode.desktop'], 'a pinned or recent copy keeps its identity');
  assert.equal(indexApplications([code('zz-copy'), code('a')])[0].id, 'a.desktop', 'otherwise the shortest id wins');
});

test('Spotlight tries Chromium theme aliases and extensionless names without rewriting file paths', () => {
  const generic = 'application-x-executable';
  assert.deepEqual(iconCandidates('chromium'), ['chromium', 'chromium-browser', generic]);
  assert.deepEqual(iconCandidates('chromium-browser'), ['chromium-browser', 'chromium', generic]);
  assert.deepEqual(iconCandidates('Chromium.png'), ['Chromium.png', 'Chromium', 'chromium', 'chromium-browser', generic]);
  assert.deepEqual(iconCandidates('org.example.Editor.svg'), ['org.example.Editor.svg', 'org.example.Editor', generic]);
  assert.deepEqual(iconCandidates('/icons/My App.png'), ['/icons/My App.png', generic]);
});

test('Spotlight recovers from missing theme entries and failed images before using its bundled glyph', () => {
  const png = 'file:///data/icons/hicolor/48x48/apps/chromium.png';
  const locate = path => path === 'icons/hicolor/48x48/apps/chromium.png' ? png : '';
  const theme = name => 'image://icon/' + name;
  const missing = () => '';
  assert.equal(resolveIcon('chromium', {}, theme, locate), theme('chromium'));
  assert.equal(resolveIcon('chromium', {}, missing, locate), png);
  assert.equal(resolveIcon('chromium', {}, theme, locate, [theme('chromium'), png]), theme('chromium-browser'));
  assert.equal(resolveIcon('chromium', {}, missing, locate, [png]), '');
  assert.equal(resolveIcon('steam_icon_7', { 7: '/cache/a #1.png' }, missing, locate), 'file:///cache/a%20%231.png');
  for (const name of ['', '../outside', 'application-x-executable']) {
    assert.equal(resolveIcon(name, {}, missing, () => assert.fail('unexpected disk lookup')), '');
  }
});

test('icon candidates fall back from a Steam game icon to the Steam icon, then to a generic one', () => {
  assert.deepEqual(iconCandidates('steam_icon_730'), ['steam_icon_730', 'steam', 'application-x-executable']);
  assert.deepEqual(iconCandidates('firefox'), ['firefox', 'application-x-executable']);
  assert.deepEqual(iconCandidates(''), ['application-x-executable']);
  assert.deepEqual(iconCandidates(null), ['application-x-executable']);
});

test('a Steam game uses its cached icon between the theme icon and the Steam icon', () => {
  const steamIcons = { 730: '/steam/730/icon.jpg', 440: 'relative.jpg', 570: 42 };
  assert.deepEqual(iconCandidates('steam_icon_730', steamIcons),
    ['steam_icon_730', '/steam/730/icon.jpg', 'steam', 'application-x-executable']);
  assert.deepEqual(iconCandidates('steam_icon_440', steamIcons), ['steam_icon_440', 'steam', 'application-x-executable']);
  assert.deepEqual(iconCandidates('steam_icon_570', steamIcons), ['steam_icon_570', 'steam', 'application-x-executable']);
  assert.deepEqual(iconCandidates('steam_icon_1', null), ['steam_icon_1', 'steam', 'application-x-executable']);
  assert.deepEqual(iconCandidates('steam_icon_constructor', steamIcons), ['steam_icon_constructor', 'application-x-executable']);
  assert.deepEqual(iconCandidates('firefox', steamIcons), ['firefox', 'application-x-executable']);
});

test('apps keep their categories and the command Quickshell reports as a list', async () => {
  const { indexApplications } = await import('../../quickshell/logic/spotlight-apps.mjs');
  const [app] = indexApplications([{ id: 'astro', name: 'ASTRONEER', command: ['steam', 'steam://rungameid/361420'], categories: ['Game'] }]);
  assert.equal(app.exec, 'steam steam://rungameid/361420');
  assert.deepEqual(app.categories, ['Game']);
  const [older] = indexApplications([{ id: 'x', name: 'X', execString: 'x --a' }]);
  assert.equal(older.exec, 'x --a');
  assert.deepEqual(older.categories, []);
});

test('an app result finds its open window so the launcher switches to it instead of launching again', () => {
  const apps = indexApplications([
    { id: 'org.gnome.Nautilus', name: 'Files', command: ['nautilus', '--new-window'] },
    { id: 'org.mozilla.firefox', name: 'Firefox', command: ['firefox', '%u'] },
    { id: 'code-oss', name: 'Code', command: ['code-oss'], startupClass: 'Code' },
    { id: 'kitty', name: 'kitty', command: ['kitty'] },
    { id: 'chromium', name: 'Chromium', command: ['chromium'] },
    { id: 'chrome-abc-Default', name: 'Web app', command: ['chromium', '--app-id=abc'] },
    { id: 'steam', name: 'Steam', command: ['steam'] },
    { id: 'Counter-Strike 2', name: 'Counter-Strike 2', command: ['steam', 'steam://rungameid/730'] },
  ]);
  const app = name => apps.find(entry => entry.name === name);
  const windows = [
    { address: '0x1', class: 'org.gnome.Nautilus', focusHistoryID: 3 },
    { address: '0x2', class: 'org.gnome.Nautilus', focusHistoryID: 1 },
    { address: '0x3', class: 'firefox', focusHistoryID: 0 },
    { address: '0x4', class: 'Code', focusHistoryID: 2 },
    { address: '0x5', class: 'kitty', focusHistoryID: 4 },
    { address: '0x6', class: 'steam', focusHistoryID: 5 },
    { address: '0x7', class: 'chromium', focusHistoryID: 6 },
  ];
  assert.equal(appWindow(app('Files'), windows, apps).address, '0x2', 'the most recently focused window wins');
  assert.equal(appWindow(app('Firefox'), windows, apps).address, '0x3');
  assert.equal(appWindow(app('Code'), windows, apps).address, '0x4');
  assert.equal(appWindow(app('kitty'), windows, apps).address, '0x5');
  assert.equal(appWindow(app('Steam'), windows, apps).address, '0x6');
  assert.equal(appWindow(app('Chromium'), windows, apps).address, '0x7');
  assert.equal(appWindow(app('Web app'), windows, apps), null, 'a web app does not take over its browser window');
  assert.equal(appWindow(app('Counter-Strike 2'), windows, apps), null, 'a Steam game still launches while Steam is open');
  assert.equal(appWindow(app('Files'), [{ address: '0x9', class: 'firefox' }], apps), null);
  assert.equal(appWindow(app('Files'), [{ address: 'bad', class: 'org.gnome.Nautilus' }], apps), null);
  assert.equal(appWindow(app('Files'), [{ address: '0xa', class: '', initialClass: 'org.gnome.Nautilus' }], apps).address, '0xa');
  assert.equal(appWindow(null, windows, apps), null);
  assert.equal(appWindow(app('Files'), null, apps), null);
  assert.deepEqual(appWindows(app('Files'), windows, apps).map(window => window.address), ['0x2', '0x1'],
    'every window of the app, most recently focused first');
  assert.deepEqual(appWindows(app('Web app'), windows, apps), []);
  assert.deepEqual(appWindows(null, windows, apps), []);
});


test('owned app search cache preserves exact scores across edits and replacements', async () => {
  const apps = Array.from({length: 100}, (_, i) => ({ id: 'fixture-' + i + '.desktop', name: 'Fixture ' + i,
    comment: 'View application', keywords: ['editor', 'tools'], exec: 'fixture' }));
  const cache = createAppSearchCache(apps);
  const search = (query, layout = []) => searchIndexedApps(query, apps, layout, {}, cache);
  const parity = (query, layout = []) => assert.deepEqual(search(query, layout), searchIndexedApps(query, apps, layout));
  parity('');
  assert.deepEqual(cache.stats(), { entries: 0, slots: 0, units: 0, waves: 0 });
  parity('editor');
  assert.equal(cache.stats().entries, 0, 'first typed query is cold');
  parity('editor');
  assert.ok(cache.stats().entries > 0);
  parity('шду', ['editor', 'fixture']);
  apps[0].name = 'Café';
  apps[0].comment = 'new comment';
  apps[0].keywords[0] = 'unique mutation';
  parity('unique'); parity('café'); parity('new comment');
  apps[0].keywords = [null, 42, undefined, {toString: () => 'object word'}, 'x'.repeat(513)];
  delete apps[0].keywords[1];
  parity('object'); parity('undefined'); parity('42');
  apps[0] = { id: apps[0].id, name: 'Replacement', keywords: ['replacement'] };
  parity('replacement'); parity('unique');
  apps[1].id = '__proto__';
  apps[1].keywords = ['__proto__'];
  parity('__proto__');
  apps[2].id = apps[1].id;
  apps[2].keywords = ['duplicate'];
  parity('duplicate'); parity('__proto__');
  const provider = createAppsProvider(apps, [], {}, cache);
  const before = cache.stats();
  assert.deepEqual(await provider.search('editor', {aborted:true}), []);
  assert.deepEqual(cache.stats(), before);
  cache.dispose();
  assert.deepEqual(cache.stats(), {entries:0, slots:0, units:0, waves:0});
  parity('replacement');
  assert.deepEqual(cache.stats(), {entries:0, slots:0, units:0, waves:0});
});

test('app search cache admission stays bounded under unique and oversized fields', () => {
  const apps = Array.from({length: 2000}, (_, i) => ({id: 'p-' + i, name: 'Fixture ' + i,
    keywords: Array.from({length: 24}, (_, j) => 'X'.repeat(490) + i + ' ' + j)}));
  const cache = createAppSearchCache(apps);
  const search = query => searchIndexedApps(query, apps, [], {}, cache);
  assert.deepEqual(search('absent'), searchIndexedApps('absent', apps));
  assert.deepEqual(search('absent'), searchIndexedApps('absent', apps));
  assert.deepEqual(search('never'), searchIndexedApps('never', apps));
  const stats = cache.stats();
  assert.ok(stats.entries <= 2000 && stats.slots <= 24000 && stats.units <= 524288);
  apps[1999].keywords[0] = 'budget exhausted';
  assert.deepEqual(search('budget'), searchIndexedApps('budget', apps));
});

test('catalog preferences depend only on exact application ID membership', () => {
  const a = { pinned: ['app-code.desktop', 'app-café.desktop', 'app-code.desktop'],
    recent: [{ id: 'app-a.desktop', count: 3, used: 1 }, { id: 'cmd-test' }, { id: 'app-code.desktop' }] };
  const b = { pinned: ['app-a.desktop'], recent: [{ id: 'app-café.desktop', count: 99, used: 100 },
    { id: 'src-games-steam-730' }, { id: 'app-code.desktop', count: 50, used: 300 }] };
  assert.equal(catalogPreferenceKey(a), catalogPreferenceKey(b));
  assert.deepEqual(JSON.parse(catalogPreferenceKey(a)), ['app-a.desktop', 'app-café.desktop', 'app-code.desktop']);
  assert.notEqual(catalogPreferenceKey(a), catalogPreferenceKey({ pinned: b.pinned, recent: b.recent.slice(1) }));
  assert.equal(catalogPreferenceKey(null), '[]');
  assert.equal(catalogPreferenceKey({pinned: [null, 12, 'source', 'APP-Case'], recent: [null, {id: 55}, {}]}), '[]');
  assert.notEqual(catalogPreferenceKey({ pinned: ['app-a,b', 'app-c'] }), catalogPreferenceKey({ pinned: ['app-a', 'app-b,c'] }));
  assert.deepEqual(JSON.parse(catalogPreferenceKey({ pinned: ['app-😀\n\0.desktop', 'app-__proto__', 'app-Case.desktop', 'app-case.desktop'] })),
    ['app-Case.desktop', 'app-__proto__', 'app-case.desktop', 'app-😀\n\0.desktop']);
});

test('catalog preference key preserves duplicate selection for reordered and non-app history', () => {
  const code = id => ({id, name:'Code - OSS', execString:'code-oss %F'});
  const entries = [code('vscode'),code('com.visualstudio.code'),code('code-oss'),code('code'),
    {id:'z',name:'Z',execString:'z'}, {id:'hidden',name:'Hidden',noDisplay:true}];
  const histories = [
    { pinned: [], recent: [] },
    { pinned: ['app-vscode.desktop'], recent:[{id:'src-x'}, {id:'app-code.desktop'}] },
    { pinned: ['app-code.desktop','app-vscode.desktop'], recent:[{id:'cmd-x'}] },
    { pinned: [], recent:[{id:'app-com.visualstudio.code.desktop'}, {id:'file-/fixture'}] },
    { pinned: ['app-z.desktop'], recent:[{id:'app-code-oss.desktop'}] },
  ];
  for (const history of histories)
    assert.deepEqual(indexApplications(entries, JSON.parse(catalogPreferenceKey(history))),
      indexApplications(entries, history.pinned.concat(history.recent.map(item=>item.id))));
});

test('prepared catalog ignores history IDs outside actual duplicate groups', () => {
  const entries = [
    {id:'code-oss',name:'Code - OSS',execString:'code-oss %F',keywords:['editor'],categories:['Utility']},
    {id:'vscode',name:' code - oss ',execString:' code-oss %U ',keywords:['code']},
    {id:'separate',name:'Code - OSS',execString:'code-oss --new-window %F'},
    {id:'unique',name:'Unique',execString:'unique'},
    {id:'unique',name:'Hidden duplicate ID',execString:'code-oss'},
    {id:'hidden',name:'Code - OSS',execString:'code-oss',noDisplay:true},
    {id:'empty',name:'No Exec',execString:''}, {id:'collider',name:'id',execString:'empty.desktop'},
  ];
  const plan=prepareApplicationCatalog(entries);
  assert.equal(plan.prepared,true);
  const unique={pinned:['app-unique.desktop','app-separate.desktop','app-hidden.desktop','app-missing.desktop'],recent:[{id:'cmd-test'}]};
  assert.equal(plan.preferenceKey(unique),'[]');
  for(const id of ['app-code-oss.desktop','app-vscode.desktop','app-empty.desktop','app-collider.desktop']) {
    const history={pinned:[id],recent:[]};
    assert.deepEqual(plan.resolve(JSON.parse(plan.preferenceKey(history))),indexApplications(entries,[id]));
  }
  const both={pinned:['app-code-oss.desktop','app-vscode.desktop'],recent:[{id:'app-unique.desktop'}]};
  const key=plan.preferenceKey(both), before=indexApplications(entries,both.pinned);
  const delivered=plan.resolve(JSON.parse(key));assert.deepEqual(delivered,before);
  delivered[0].name='changed';delivered[0].keywords.push('changed');delivered[0].categories.push('changed');delivered.reverse();
  assert.deepEqual(plan.resolve(JSON.parse(key)),before,'published rows and child arrays are detached');
  entries[0].name='Native rename';
  assert.deepEqual(plan.resolve(JSON.parse(key)),before,'snapshot owns plain source copies');
  const next=prepareApplicationCatalog(entries);
  assert.deepEqual(next.resolve(JSON.parse(next.preferenceKey(both))),indexApplications(entries,both.pinned));
});
test('prepared catalog falls back when extra retained metadata exceeds either budget', () => {
  for(const entries of [
    [{id:'big',name:'Big',comment:'x'.repeat(1048577)}],
    Array.from({length:400},(_,i)=>({id:'fixture-'+i,name:'Fixture '+i,keywords:Array(100).fill(''),categories:['']})),
  ]) {
    const plan=prepareApplicationCatalog(entries);
    assert.equal(plan.prepared,false);
    const history={pinned:['app-fixture-1.desktop','app-missing.desktop'],recent:[]};
    assert.equal(plan.preferenceKey(history),catalogPreferenceKey(history));
    assert.equal(plan.resolve,undefined);
    assert.deepEqual(indexApplications(entries,JSON.parse(plan.preferenceKey(history))),indexApplications(entries,history.pinned));
  }
});

test('prepared winner key ignores changes to losing preferred copies and default winner preferences', () => {
  const code=id=>({id,name:'Code - OSS',execString:'code-oss %F',keywords:['editor'],categories:['Utility']});
  const entries=[code('vscode'),code('other-code'),code('code-oss'),code('a-very-long-copy')];
  const plan=prepareApplicationCatalog(entries);
  const key=pinned=>plan.preferenceKey({pinned,recent:[]});
  const k0=key([]),canonical='app-code-oss.desktop',alternate='app-vscode.desktop',lower='app-other-code.desktop';
  assert.equal(k0,'[]');
  assert.equal(key([canonical]),k0);
  assert.equal(key([canonical,alternate,lower]),k0);
  const k1=key([alternate]);
  assert.notEqual(k1,k0);
  assert.equal(key([alternate,lower]),k1);
  assert.equal(plan.preferenceKey({pinned:[lower],recent:[{id:alternate,count:99,used:100}]}),k1);
  for(const pinned of [[],[canonical],[canonical,alternate],[alternate],[alternate,lower],[lower]]) {
    assert.deepEqual(plan.resolve(JSON.parse(key(pinned))),indexApplications(entries,pinned));
  }
  // Existing resolve still accepts exact preferred IDs, including both contenders.
  assert.deepEqual(plan.resolve([alternate,canonical]),indexApplications(entries,[alternate,canonical]));
  const changed=plan.resolve(JSON.parse(k1));changed[0].name='changed';changed[0].keywords.push('changed');
  assert.deepEqual(plan.resolve(JSON.parse(k1)),indexApplications(entries,[alternate]));
});

test('winner key preserves exact duplicate ties, field codes, and group identities', () => {
  const entries=[
    {id:'z',name:'Name',execString:'unknown %F'},
    {id:'A',name:' name ',execString:' unknown   %U '},
    {id:'a',name:'Name',execString:'unknown'},
    {id:'odd,\n',name:'Another',execString:'different'},
    {id:'other',name:'Another',execString:'different'},
    {id:'empty',name:'Unique',execString:''},
    {id:'collider',name:'id',execString:'empty.desktop'},
  ];
  const plan=prepareApplicationCatalog(entries);
  for(let mask=0;mask<(1<<entries.length);mask++) {
    const pinned=entries.filter((_,i)=>mask&(1<<i)).map(row=>'app-'+row.id+'.desktop');
    const key=plan.preferenceKey({pinned,recent:[]});
    assert.deepEqual(plan.resolve(JSON.parse(key)),indexApplications(entries,pinned));
  }
  assert.equal(plan.preferenceKey({pinned:['app-z.desktop','app-A.desktop'],recent:[]}),
    plan.preferenceKey({pinned:['app-A.desktop'],recent:[]}));
});

test('ambiguous copied duplicate IDs reject the winner projection and use the direct fallback', () => {
  function unusual(raw, name, command) {
    let calls=0;
    return {get id(){return ++calls<=4?raw:'same';},name,execString:command};
  }
  const plan=prepareApplicationCatalog([
    unusual('a','Group A','program-a'),{id:'a-other',name:'Group A',execString:'program-a'},
    unusual('b','Group B','program-b'),{id:'b-other',name:'Group B',execString:'program-b'},
  ]);
  assert.equal(plan.prepared,false);
  assert.equal(plan.resolve,undefined);
  const history={pinned:['app-same.desktop','app-missing.desktop'],recent:[]};
  assert.equal(plan.preferenceKey(history),catalogPreferenceKey(history));
});
