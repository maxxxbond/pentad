import assert from 'node:assert/strict';
import test from 'node:test';
import { detectIntent } from '../../quickshell/logic/spotlight-intent.mjs';
import { createSearchDispatcher, frecency, parseHistory, rankResults, recordLaunch, remembered } from '../../quickshell/logic/spotlight-dispatch.mjs';
import {
  barAction, commandQuery, createCommandsProvider, createSourceProvider, createWindowsProvider, parseSourceAction,
  parseSourceDeclaration, parseSourceItems, pictureIcon, searchCommands, searchSource, searchWindows, shellCommands, sourceQueryText, windowIcon,
  withoutSourceDuplicates,
} from '../../quickshell/logic/spotlight-sources.mjs';

const ssh = parseSourceDeclaration({ id: 'ssh', title: 'SSH hosts', keyword: 'ssh', list: ['python3', 'x.py', 'ssh'] });
const hosts = parseSourceItems([
  { id: 'box', title: 'box', subtitle: 'me@10.0.0.2', actions: [{ label: 'Connect', terminal: ['ssh', 'box'] }] },
  { id: 'build', title: 'build-server', actions: [{ label: 'Connect', terminal: ['ssh', 'build'] }, { label: 'Copy', copy: 'ssh build' }] },
], ssh.id);

test('">" starts the command mode', () => {
  assert.equal(detectIntent('> lock').mode, 'command');
  assert.equal(detectIntent('>').cleanQuery, '');
  assert.equal(commandQuery('  > restart '), 'restart');
  assert.equal(commandQuery('firefox'), null);
});

test('source actions accept argv, safe links and text only', () => {
  assert.deepEqual(parseSourceAction({ label: 'Go', run: ['code', '/tmp/x'] }), { label: 'Go', kind: 'run', argv: ['code', '/tmp/x'] });
  assert.deepEqual(parseSourceAction({ label: 'Open', open: 'obsidian://open?vault=a' }).kind, 'open');
  assert.deepEqual(parseSourceAction({ label: 'Copy', copy: 'x' }), { label: 'Copy', kind: 'copy', text: 'x' });
  for (const bad of [{ label: 'X', run: 'rm -rf ~' }, { label: 'X', open: 'javascript:alert(1)' }, { label: 'X', open: 'relative/path' },
    { label: '', copy: 'x' }, { label: 'X', run: ['a\u0000b'] }, { label: 'X', terminal: [] }, null])
    assert.equal(parseSourceAction(bad), null);
});

test('source items are validated, deduplicated and bounded', () => {
  const items = parseSourceItems({ items: [
    { title: 'A\nB', actions: [{ label: 'Copy', copy: 'a' }] },
    { title: 'A\nB', actions: [{ label: 'Copy', copy: 'again' }] },
    { title: 'No action' },
    { title: 'Bad action only', actions: [{ label: 'X', open: 'data:text/html,x' }] },
  ] }, 'demo');
  assert.deepEqual(items.map(item => [item.id, item.title]), [['src-demo-A B', 'A B']]);
  const many = parseSourceItems(Array.from({ length: 900 }, (_, n) => ({ title: `n${n}`, actions: [{ label: 'C', copy: 'x' }] })), 'demo');
  assert.equal(many.length, 500);
});

test('source declarations need an id, a title and an argv list', () => {
  assert.equal(parseSourceDeclaration({ id: 'Bad Id', title: 'x', list: ['a'] }), null);
  assert.equal(parseSourceDeclaration({ id: 'x', title: 'x', list: 'a b' }), null);
  const source = parseSourceDeclaration({ id: 'hosts', title: 'Hosts', list: ['./list'], keyword: 'SSH!', cacheSeconds: 1e9 }, 'example.ssh');
  assert.deepEqual([source.id, source.keyword, source.cacheSeconds, source.global, source.commands], ['example.ssh.hosts', '', 86400, true, false]);
});

test('a keyword lists the whole source; plain text joins the general search below apps', () => {
  assert.deepEqual(searchSource('ssh', ssh, hosts).map(item => item.title), ['box', 'build-server']);
  const own = searchSource('ssh bui', ssh, hosts);
  assert.deepEqual(own.map(item => item.title), ['build-server']);
  assert.ok(own[0].score > 100);
  const global = searchSource('build', ssh, hosts);
  assert.equal(global[0].title, 'build-server');
  assert.ok(global[0].score <= 70);
  assert.equal(global[0].group, 'SSH hosts');
  assert.deepEqual(global[0].actions.map(item => [item.id, item.label]), [['source-0', 'Connect'], ['source-1', 'Copy']]);
  assert.deepEqual(searchSource('b', ssh, hosts), []);
  assert.deepEqual(searchSource('> build', ssh, hosts), []);
  const quiet = parseSourceDeclaration({ id: 'quiet', title: 'Quiet', keyword: 'q', global: false, list: ['x'] });
  assert.deepEqual(searchSource('build', quiet, hosts), []);
});

test('command sources answer only after ">" and go through the command category', async () => {
  const source = parseSourceDeclaration({ id: 'deploy', title: 'Deploy', commands: true, list: ['x'] });
  const items = parseSourceItems([{ title: 'Deploy staging', actions: [{ label: 'Run', run: ['make', 'deploy'] }] }], source.id);
  assert.deepEqual(searchSource('deploy', source, items), []);
  assert.equal(searchSource('> depl', source, items)[0].title, 'Deploy staging');
  const results = await createSearchDispatcher([createSourceProvider(source, items)]).query('> depl');
  assert.equal(results.length, 1);
});

test('open windows match by title or class and focus by address', () => {
  const windows = [
    { address: '0xabc', title: 'Pull request — Firefox', class: 'firefox', workspace: 2 },
    { address: '0xdef', title: '~/src', class: 'kitty', workspace: 1 },
    { address: 'not-an-address', title: 'Firefox', class: 'firefox' },
  ];
  const apps = [{ id: 'org.mozilla.firefox.desktop', iconName: 'firefox-icon' }];
  const found = searchWindows('firefox', windows, apps);
  assert.deepEqual(found.map(item => item.id), ['window-0xabc']);
  assert.equal(found[0].icon, 'firefox-icon');
  assert.deepEqual(found[0].actions[0].data, { address: '0xabc' });
  assert.deepEqual(searchWindows('kitty', windows).map(item => item.subtitle), ['kitty']);
  assert.deepEqual(searchWindows('> kitty', windows), []);
  assert.equal(windowIcon('Some.App'), 'Some.App');
});

test('commands list settings pages, bar tools and session actions, plus running typed text', () => {
  const commands = shellCommands({
    pages: [{ id: 'sound', label: 'Sound', icon: 'tabler/volume-symbolic.svg', keywords: ['audio'] }],
    tools: [{ id: 'night', kind: 'toggle', label: 'Night light', icon: 'moon.svg' }, { id: 'imageSearch', kind: 'action', label: 'Search by image' }],
  });
  assert.deepEqual(searchCommands('> audio', commands)[0].run, { kind: 'settings', page: 'sound' });
  assert.equal(searchCommands('> night', commands)[0].title, 'Toggle night light');
  assert.deepEqual(searchCommands('> lock', commands)[0].run, { kind: 'session', action: 'lock' });
  assert.deepEqual(searchCommands('> search by', commands)[0].run, { kind: 'bar', action: 'image-search' });
  const typed = searchCommands('> htop', commands);
  assert.deepEqual(typed.slice(-2).map(item => item.run), [
    { kind: 'shell', argv: ['sh', '-c', 'htop'], terminal: false }, { kind: 'shell', argv: ['sh', '-c', 'htop'], terminal: true }]);
  assert.ok(searchCommands('>', commands).length >= 6);
  assert.deepEqual(searchCommands('lock', commands), []);
  assert.equal(barAction('qrScan'), 'qr-scan');
});

test('the dispatcher keeps ">" for commands and leaves windows out of it', async () => {
  const commands = shellCommands();
  const dispatcher = createSearchDispatcher([createCommandsProvider(commands),
    createWindowsProvider([{ address: '0x1', title: 'Lock notes', class: 'editor' }])]);
  const results = await dispatcher.query('> lock');
  assert.ok(results.every(item => item.category === 'command'));
  assert.ok((await dispatcher.query('lock')).every(item => item.category === 'window'));
});

test('frecency favours recent use and fades with time', () => {
  const day = 24 * 3600 * 1000, now = 100 * day;
  assert.equal(frecency(undefined, now), 0);
  assert.ok(frecency({ count: 10, used: now }, now) > frecency({ count: 10, used: now - 30 * day }, now));
  assert.ok(frecency({ count: 3, used: now }, now) > frecency({ count: 40, used: now - 60 * day }, now));
  assert.ok(frecency({ count: 1e4, used: now }, now) <= 8);
});

test('every kind of result is remembered except windows and typed commands', () => {
  assert.ok(['app-a', 'cmd-lock', 'src-ssh-box', 'file-/x'].every(remembered));
  assert.ok(!['window-0x1', 'cmd-run', 'cmd-run-terminal', 'calc-2', 'web-x'].some(remembered));
  let history = parseHistory('{"version":1,"pinned":[],"recent":[]}');
  history = recordLaunch(history, 'src-ssh-build', 1000);
  history = recordLaunch(history, 'window-0x1', 1000);
  assert.deepEqual(history.recent.map(item => item.id), ['src-ssh-build']);
  const results = [{ id: 'src-ssh-box', category: 'source', title: 'box', score: 40 },
    { id: 'src-ssh-build', category: 'source', title: 'build', score: 39 }];
  assert.deepEqual(rankResults(results, history, false, 1000).map(item => item.id), ['src-ssh-build', 'src-ssh-box']);
});

test('a query source is asked with the text after its keyword and keeps the order it printed', () => {
  const source = parseSourceDeclaration({ id: 'pkg', title: 'Packages', keyword: 'pkg', query: true, list: ['./search'] });
  assert.equal(source.query, true);
  assert.equal(source.global, false);
  assert.equal(sourceQueryText('pkg fire fox ', source), 'fire fox');
  assert.equal(sourceQueryText('pkg', source), '');
  assert.equal(sourceQueryText('pkgs fire', source), null);
  assert.equal(sourceQueryText('fire', source), null);
  assert.equal(sourceQueryText('> pkg fire', source), null);
  const items = parseSourceItems([
    { title: 'zebra', actions: [{ label: 'Copy', copy: 'zebra' }] },
    { title: 'firefox', actions: [{ label: 'Copy', copy: 'firefox' }] },
  ], source.id);
  // The source matched by itself: nothing is filtered or re-ordered here.
  assert.deepEqual(searchSource('pkg fire', source, items, 'fire').map(result => result.title), ['zebra', 'firefox']);
  // Items printed for other text, or text without the keyword, show nothing.
  assert.deepEqual(searchSource('pkg fired', source, items, 'fire'), []);
  assert.deepEqual(searchSource('zebra', source, items, 'fire'), []);
  assert.deepEqual(searchSource('pkg', source, items, ''), []);
  // A query source needs a keyword and is not a command source.
  assert.equal(parseSourceDeclaration({ id: 'a', title: 'A', query: true, list: ['./a'] }), null);
  assert.equal(parseSourceDeclaration({ id: 'a', title: 'A', keyword: 'a', commands: true, query: true, list: ['./a'] }), null);
});

test('game items bring a colour picture icon and preview art; their links replace launcher shortcuts', () => {
  const games = parseSourceDeclaration({ id: 'games', title: 'Games', keyword: 'game', list: ['python3', 'x.py', 'games'] });
  const items = parseSourceItems([
    { id: 'steam-730', title: 'Counter-Strike 2', subtitle: 'Steam', icon: '/home/u/.steam/cache/730/a.jpg',
      image: '/home/u/.steam/cache/730/header.jpg', actions: [{ label: 'Play game', open: 'steam://rungameid/730' }] },
    { id: 'heroic', title: 'Alan Wake', image: 'relative/art.jpg', actions: [{ label: 'Play game', open: 'heroic://launch?appName=Quail&runner=legendary' }] },
    { id: 'lutris', title: 'osu!', image: '/a/../etc/x.png', actions: [{ label: 'Play game', open: 'lutris:rungameid/3' }] },
    { id: 'doc', title: 'A note', actions: [{ label: 'Open', open: '/home/u/notes.txt' }] },
  ], games.id);
  assert.equal(items.length, 4);
  assert.deepEqual(items.map(item => item.image), ['/home/u/.steam/cache/730/header.jpg', '', '', '']);
  const [result] = searchSource('game counter', games, items);
  assert.equal(result.preview.image, '/home/u/.steam/cache/730/header.jpg');
  assert.equal(result.actions[0].data.target, 'steam://rungameid/730');
  assert.equal(pictureIcon(result.icon), true);
  for (const icon of ['steam', '/usr/share/icons/x.svg', 'asset:spotlight/game.svg', '', undefined]) assert.equal(pictureIcon(icon), false, String(icon));

  const apps = [
    { id: 'Counter-Strike 2.desktop', exec: 'steam steam://rungameid/730' },
    { id: 'Portal.desktop', exec: 'steam steam://rungameid/7300' },
    { id: 'Alan Wake.desktop', exec: 'xdg-open "heroic://launch?appName=Quail&runner=legendary"' },
    { id: 'osu.desktop', exec: 'env LUTRIS_SKIP_INIT=1 lutris lutris:rungameid/3' },
    { id: 'gedit.desktop', exec: 'gedit /home/u/notes.txt' },
  ];
  assert.deepEqual(withoutSourceDuplicates(apps, [items]).map(app => app.id), ['Portal.desktop', 'gedit.desktop']);
  assert.equal(withoutSourceDuplicates(apps, []), apps);
  assert.equal(withoutSourceDuplicates(apps, [undefined]), apps);
});

test('the games mode lists games only: no launchers, settings panels or second copies', async () => {
  const { gamesQueryText, gameApps, createGameAppsProvider } = await import('../../quickshell/logic/spotlight-sources.mjs');
  assert.equal(gamesQueryText('game'), '');
  assert.equal(gamesQueryText('  Game  Astro '), 'astro');
  assert.equal(gamesQueryText('gamer'), null);
  assert.equal(gamesQueryText('cb game'), null);
  const apps = [
    { id: 'steam.desktop', name: 'Steam', exec: '/usr/bin/steam %U', categories: ['Network', 'FileTransfer', 'Game'] },
    ...['pentad-epic-games-launcher', 'io.github.Faugus.faugus-launcher', 'io.github.benjamimgois.goverlay',
      'net.lutris.Lutris', 'com.heroicgameslauncher.hgl'].map(id => ({ id: id + '.desktop', name: id, exec: id, categories: ['Game'] })),
    { id: 'tool.desktop', name: 'Box', exec: 'box gui', categories: ['Game', 'Settings', 'Utility'] },
    { id: 'tank-main.desktop', name: 'Tanks (Main)', exec: 'box run tanks main', categories: ['Game'] },
    { id: 'Counter-Strike 2.desktop', name: 'Counter-Strike 2', exec: 'steam steam://rungameid/730', categories: ['Game'] },
    { id: 'Astro.desktop', name: 'ASTRONEER', exec: 'other-launcher astro', categories: ['Game'] },
    { id: 'editor.desktop', name: 'Game Editor Notes', exec: 'notes', categories: ['Office'] },
    { id: 'old.desktop', name: 'Old', exec: 'old' },
  ];
  const items = [
    { title: 'Counter-Strike 2', actions: [{ kind: 'open', target: 'steam://rungameid/730' }] },
    { title: 'Astroneer', actions: [{ kind: 'open', target: 'steam://rungameid/361420' }] },
  ];
  assert.deepEqual(gameApps(apps, items).map(app => app.id), ['tank-main.desktop'],
    'Steam is a launcher, a Game+Settings entry is a tool, the link and the title find the copies');
  assert.deepEqual(gameApps(apps, []).map(app => app.id), ['tank-main.desktop', 'Counter-Strike 2.desktop', 'Astro.desktop']);
  const provider = createGameAppsProvider(gameApps(apps, items), 'Games');
  assert.equal(provider.matches('game'), true);
  assert.equal(provider.matches('steam'), false);
  const all = await provider.search('game');
  assert.deepEqual(all.map(result => [result.title, result.group, result.score]), [['Tanks (Main)', 'Games', 60]]);
  assert.equal((await provider.search('game tan'))[0].score > 60, true, 'a typed name ranks like the source items');
  assert.deepEqual(await provider.search('game zzzz'), []);
});
