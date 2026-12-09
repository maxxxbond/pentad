import assert from 'node:assert/strict';
import test from 'node:test';
import { appWindow, appWindows, iconCandidates, indexApplications } from '../../quickshell/logic/spotlight-apps.mjs';
import { searchIndexedApps } from '../../quickshell/logic/spotlight-providers.mjs';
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
