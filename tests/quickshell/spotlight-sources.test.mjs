import assert from 'node:assert/strict';
import test from 'node:test';
import { detectIntent } from '../../quickshell/logic/spotlight-intent.mjs';
import { fuzzyScore, compileFuzzyScorer } from '../../quickshell/logic/spotlight-providers.mjs';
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

// The previous eager source projection, used as an order/shape oracle.
function eagerSourceResult(source, item, score) {
  return {
    id: item.id, category: 'source', source: source.id, group: source.title, title: item.title,
    subtitle: item.subtitle, icon: item.icon || source.icon, score,
    actions: item.actions.map((entry, index) => ({ id: 'source-' + index, label: entry.label, shortcut: index === 0 ? 'Enter' : '', data: entry })),
    preview: { type: 'source', content: item.content || item.subtitle || item.title, image: item.image || '', metadata: { Source: source.title } },
  };
}

function eagerSearchSource(query, source, items, answered = '') {
  const raw = typeof query === 'string' ? query.trim().slice(0, 256) : '';
  if (!source || !Array.isArray(items)) return [];
  if (source.query) {
    const typed = sourceQueryText(raw, source);
    if (!typed || typed !== answered) return [];
    return items.slice(0, 100).map((item, index) => eagerSourceResult(source, item, 110 - index * 0.01));
  }
  const command = commandQuery(raw);
  let text, own = false;
  if (source.commands) {
    if (command === null) return [];
    text = command;
  } else {
    if (command !== null) return [];
    if (source.keyword && (raw === source.keyword || raw.startsWith(source.keyword + ' '))) {
      text = raw.slice(source.keyword.length).trim(); own = true;
    } else if (source.global && raw.length >= 2) text = raw;
    else return [];
  }
  const results = [];
  for (const item of items) {
    if (!text) {
      if (own || source.commands) results.push(eagerSourceResult(source, item, 60 - results.length * 0.01));
      continue;
    }
    const score = Math.max(fuzzyScore(text, item.title), item.subtitle ? fuzzyScore(text, item.subtitle) * 0.6 : 0,
      item.keywords.reduce((best, word) => Math.max(best, fuzzyScore(text, word) * 0.9), 0));
    if (score > 15) results.push(eagerSourceResult(source, item, own ? score + 50 : score * 0.7));
  }
  return results.sort((a,b) => b.score - a.score).slice(0, own || source.commands ? 100 : 8);
}

test('source projection after ranking preserves full eager rows, order and all query modes', () => {
  const source = parseSourceDeclaration({id:'fixture',title:'Fixture',keyword:'fx',list:['fixture'],icon:'folder'});
  const commands = parseSourceDeclaration({id:'fixture',title:'Fixture',commands:true,list:['fixture']});
  const live = parseSourceDeclaration({id:'fixture',title:'Fixture',keyword:'pkg',query:true,list:['fixture']});
  const restricted = parseSourceDeclaration({id:'fixture',title:'Fixture',keyword:'fx',global:false,list:['fixture']});
  const items = parseSourceItems(Array.from({length:500},(_,i)=>({
    id:'item-'+i,title:i < 300 ? 'Image photo' : 'Photo',
    subtitle:i%2 ? 'Synthetic' : '',image:'/fixture/photo.png',icon:'picture',
    keywords:['photo','media','editor'],
    actions:[{label:'Copy',copy:'synthetic-'+i},{label:'Show',open:'/fixture/photo.png'},
      {label:'Inspect',run:['fixture','preview']},{label:'Terminal',terminal:['fixture']}],
  })),source.id).map((item,i)=>Object.assign({},item,{content:i%3===0?'Snippet '+i:''}));
  const cases=[
    ['photo',source,items,''],['fx photo',source,items,''],['fx',source,items,''],
    ['> photo',commands,items,''],['>',commands,items,''],['pkg photo',live,items,'photo'],
    ['pkg photo',live,items,'old'],['pkg',live,items,''],['photo',restricted,items,''],
    ['fx photo',restricted,items,''],['missing.zz',source,items,''],['v',source,items,''],
    ['photo',source,[], ''],['photo',null,items,''],['photo',source,null,''],
  ];
  for (const [q,s,rows,answered] of cases)
    assert.deepEqual(searchSource(q,s,rows,answered),eagerSearchSource(q,s,rows,answered));
  const result=searchSource('photo',source,items);
  // Node's stable sort keeps the first equal-scoring items. QV4 parity is checked separately.
  assert.deepEqual(result.map(r=>r.id),items.slice(300,308).map(r=>r.id));
  assert.equal(result[0].actions[0].data,items[300].actions[0]);
  assert.equal(result[0].preview.content,items[300].content);
  let seed=0x5ca1ab1e;
  const random=n=>{ seed ^= seed << 13; seed ^= seed >>> 17; seed ^= seed << 5; return (seed >>> 0) % n; };
  const names=['photo','image','editor','media','zzz','image photo','ph','фото','Café','😀'];
  for(let i=0;i<200;i++){
    const count=random(501), q=names[random(names.length)];
    const rows=items.slice(0,count).map((item,j)=>Object.assign({},item,{title:names[random(names.length)],subtitle:names[random(names.length)],keywords:[names[random(names.length)]]}));
    const target=[source,commands,live,restricted][random(4)];
    const typed=target.commands?'> '+q:target.query?'pkg '+q:i%2===0?'fx '+q:q;
    const answered=i%3===0?q:'old';
    assert.deepEqual(searchSource(typed,target,rows,answered),eagerSearchSource(typed,target,rows,answered));
  }
});

test('source only projects action rows for the retained results after validation', () => {
  const source=parseSourceDeclaration({id:'fixture',title:'Fixture',keyword:'fx',list:['fixture']});
  const parsed=parseSourceItems(Array.from({length:500},(_,i)=>({id:'id-'+i,title:'Photo',actions:[{label:'Copy',copy:'synthetic'}]})),source.id);
  let reads=0;
  const rows=parsed.map(item=>{
    const row=Object.assign({},item),actions=item.actions;
    Object.defineProperty(row,'actions',{get(){reads++;return actions;}});
    return row;
  });
  for (const [query,count] of [['photo',8],['fx photo',100],['fx',100],['missing.zz',0]]) {
    reads=0;
    assert.equal(searchSource(query,source,rows).length,count);
    assert.equal(reads,count);
  }
  const live=parseSourceDeclaration({id:'fixture',title:'Fixture',keyword:'pkg',query:true,list:['fixture']});
  reads=0;assert.deepEqual(searchSource('pkg photo',live,rows,'stale'),[]);assert.equal(reads,0);
  reads=0;assert.equal(searchSource('pkg photo',live,rows,'photo').length,100);assert.equal(reads,100);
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

test('many game links use exact suffixes without changing the original first-occurrence predicate', () => {
  const links = Array.from({length: 80}, (_, i) => 'steam://rungameid/' + (10000 + i));
  const items = links.map(target => ({actions: [{kind: 'open', target}]}));
  const link = links[0], other = links[1];
  const commands = [
    'steam '+link, 'steam '+link+'1', 'steam '+link+'1 '+link, 'steam --url='+link,
    'steam "'+link+'"', 'steam '+other+'\t'+link, 'steam '+link+'\u00a0argument',
    'steam '+link+'-suffix', 'x'.repeat(5000)+link, '', 'not steam',
  ];
  const apps = commands.map((exec, i) => ({id: String(i), exec}));
  const expected = apps.filter(app => {
    const exec = String(app.exec || '').replace(/["']/g, ' ');
    return !links.some(l => { const at = exec.indexOf(l); return at >= 0 && /^\s?$/.test(exec.charAt(at + l.length)); });
  });
  assert.deepEqual(withoutSourceDuplicates(apps, [items]), expected);
  assert.ok(expected.some(app => app.exec === 'steam '+link+'1 '+link), 'preserves existing first-occurrence behavior');
});

test('compiled fuzzy scorer retains exact scoring and bounds long subsequences', () => {
  const long = 'abcdefghijk';
  const interleaved = long.split('').join(' x ');
  assert.equal(fuzzyScore(long, interleaved), 165);
  assert.ok(fuzzyScore(long, interleaved) * 0.9 > 100, 'long fuzzy scores can exceed an exact match');
  const inputs = ['', 'photo', ' PHOTO ', 'Café', 'İ', '😀', 'a_b-c', 'фото', long, interleaved, 'x'.repeat(300)];
  for (const query of inputs) {
    const scorer = compileFuzzyScorer(query);
    for (const target of inputs.concat([undefined, null, 42])) {
      const score = scorer.score(target);
      assert.equal(score, fuzzyScore(query, target));
      assert.ok(score <= scorer.upperBound);
    }
  }
});

test('source score prunes only fields that cannot improve the maximum', () => {
  const source = parseSourceDeclaration({id: 'bounded', title: 'Bounded source', keyword: 'fx', list: ['fixture']});
  const parse = row => parseSourceItems([{id: 'row', actions: [{label: 'Copy', copy: 'fixture'}], ...row}], source.id)[0];
  const long = 'abcdefghijk', interleaved = long.split('').join(' x ');
  const row = parse({title: long, subtitle: 'fixture', keywords: [interleaved, 'other']});
  assert.equal(searchSource('fx ' + long, source, [row])[0].score, 198.5, 'weighted keyword can beat exact title');
  const longSubtitle = parse({title: 'other', subtitle: interleaved, keywords: []});
  assert.equal(searchSource('fx ' + long, source, [longSubtitle])[0].score, 149, 'weighted long subtitle may exceed 60');
  const keyword = parse({title: 'Other', subtitle: 'fixture', keywords: ['photo', 'irrelevant', 'irrelevant']});
  let reads = 0;
  for (let i = 0; i < keyword.keywords.length; i++) {
    const word = keyword.keywords[i];
    Object.defineProperty(keyword.keywords, i, {get() {reads++; return word;}});
  }
  assert.equal(searchSource('fx photo', source, [keyword])[0].score, 140);
  assert.equal(reads, 1, 'a maximum-weight keyword makes remaining terms unnecessary');
  const exact = parse({title: 'Photo', subtitle: 'photo', keywords: ['one', 'two']});
  for (let i = 0; i < exact.keywords.length; i++) Object.defineProperty(exact.keywords, i, {get() {reads++; return 'photo';}});
  reads = 0;
  assert.equal(searchSource('fx photo', source, [exact])[0].score, 150);
  assert.equal(reads, 0, 'exact short title cannot be improved by weighted fields');
  const sparse = parse({title: 'Other', keywords: ['one', 'photo']});
  delete sparse.keywords[0];
  assert.equal(searchSource('fx photo', source, [sparse])[0].score, 140, 'sparse keyword arrays keep reduce semantics');
  assert.throws(() => searchSource('fx photo', source, [{...exact, keywords: null}]));
  assert.equal(searchSource('fx', source, [exact])[0].score, 60, 'browse does not depend on score');
});

test('source provider precheck follows keyword, command and current live-answer routes', async () => {
  const declare = options => parseSourceDeclaration({id: 'fixture', title: 'Fixture', keyword: 'pkg', list: ['fixture'], ...options});
  const rows = parseSourceItems([{id: 'alpha', title: 'Alpha', actions: [{label: 'Copy', copy: 'generated'}]}], 'fixture');
  const global = declare({global: true}), restricted = declare({global: false});
  const live = declare({query: true}), commands = declare({commands: true});
  const cases = [
    [global, '', [['', false], ['a', false], ['alpha', true], ['pkg', true], ['pkg alpha', true], ['> alpha', false], ['PKG alpha', true]]],
    [restricted, '', [['alpha', false], ['pkg', true], [' pkg  alpha ', true], ['pkg\talpha', false], ['PKG alpha', false], ['> alpha', false]]],
    [live, 'alpha', [['pkg', false], ['pkg alpha', true], ['pkg  alpha ', true], ['pkg old', false], ['alpha', false], ['> alpha', false], ['pkg\talpha', false]]],
    [commands, '', [['>', true], ['> alpha', true], [' \t> alpha ', true], ['pkg alpha', false], ['alpha', false], ['', false]]],
  ];
  for (const [source, answered, queries] of cases) {
    const provider = createSourceProvider(source, rows, answered);
    for (const [query, expected] of queries) {
      assert.equal(provider.matches(query), expected, source.id + ' ' + query);
      if (!expected) assert.deepEqual(await provider.search(query), []);
    }
    assert.equal(provider.matches(null), false);
    assert.deepEqual(await provider.search('pkg alpha', {aborted: true}), []);
  }
  const mutable = createSourceProvider(global, rows);
  assert.equal(mutable.matches('alpha'), true);
  global.global = false;
  assert.deepEqual(await mutable.search('alpha'), [], 'search rechecks routing instead of reusing a stale positive match');
  global.global = true;
  assert.equal((await mutable.search('alpha')).length, 1, 'direct search is independent of precheck');
});

test('dispatcher avoids scheduling sources with no route and preserves ordered results', async () => {
  const sources = Array.from({length: 128}, (_, i) => parseSourceDeclaration({
    id: 'plugin-' + i, title: 'Fixture ' + i, keyword: 'p' + i, list: ['fixture'],
    commands: i % 8 === 1, query: i % 8 === 2 || i % 8 === 3, global: i % 8 === 0,
  }));
  let calls = 0;
  const actual = [], eager = [];
  for (let i = 0; i < sources.length; i++) {
    const source = sources[i], answered = i % 8 === 2 ? 'alpha' : 'old';
    const items = parseSourceItems([{id: 'alpha', title: 'Alpha fixture', actions: [{label: 'Copy', copy: 'generated'}]}], source.id);
    const provider = createSourceProvider(source, items, answered);
    const search = provider.search.bind(provider);
    actual.push({...provider, search(query, signal) {calls++; return search(query, signal);}});
    eager.push({...provider, matches: query => typeof query === 'string' && query.trim().length > 0});
  }
  const dispatcher = createSearchDispatcher(actual), baseline = createSearchDispatcher(eager);
  for (const [query, count] of [['alpha', 16], ['p2 alpha', 17], ['p3 alpha', 16], ['p4 alpha', 17], ['p4', 17], ['> alpha', 16], ['c', 0], ['', 0]]) {
    calls = 0;
    assert.deepEqual(await dispatcher.query(query, true), await baseline.query(query, true), query);
    assert.equal(calls, count, query);
  }
  calls = 0;
  const pending = dispatcher.query('alpha', true);
  dispatcher.cancel();
  assert.deepEqual(await pending, []);
  assert.equal(calls, 0, 'cancelled dispatch schedules no source search');
});

test('window icons preserve first catalog match, suffix case, fallback and sparse entries', () => {
  const long = 'x'.repeat(127);
  const catalog = [
    {id: 'org.first.App.desktop', iconName: ''},
    {id: 'org.exact.APP.desktop', iconName: 'later-match'},
    {id: 'org.UP.DESKTOP', iconName: 'upper-suffix'},
    {id: 'org.example.bar.desktop', iconName: 'bar-icon'},
    {id: long + '.desktop', iconName: 'bounded-icon'},
    {id: 'constructor.desktop', iconName: 'constructor-icon'},
    {id: '__proto__.desktop', iconName: 'proto-icon'},
  ];
  assert.equal(windowIcon('  org.exact.APP  ', catalog), 'org.exact.APP', 'earlier suffix match without an icon wins over later full match');
  assert.equal(windowIcon('Desktop', catalog), 'upper-suffix', 'strip only the original case-sensitive .desktop suffix');
  assert.equal(windowIcon('UP', catalog), 'UP');
  assert.equal(windowIcon('different.BAR', catalog), 'bar-icon');
  assert.equal(windowIcon('constructor', catalog), 'constructor-icon');
  assert.equal(windowIcon('__proto__', catalog), 'proto-icon');
  assert.equal(windowIcon('', catalog), 'application-x-executable');
  const sparse = [, {id: 'example.', iconName: 'later-empty-key'}];
  assert.equal(windowIcon('example.', sparse), 'example.', 'find visits sparse slots and first empty key wins');
  const windows = ['org.exact.APP', 'Other.App', 'Desktop', 'UP', 'different.BAR', long + ' Z', 'constructor', '__proto__', '', 'missing.'].map((cls, i) => ({
    address: '0x' + (i + 1).toString(16), instanceId: 'w' + i, title: 'Fixture', class: cls, workspace: i,
  }));
  const rows = searchWindows('fixture', windows, catalog);
  for (const row of rows) {
    assert.equal(row.icon, windowIcon(row.subtitle, catalog));
    assert.equal(row.actions[0].data.instanceId, windows.find(w => w.address === row.actions[0].data.address).instanceId);
  }
  assert.equal(rows.find(row => row.subtitle === long + ' ').icon, 'bounded-icon', 'bounded class can end with a space; icon lookup re-trims');
  const sparseWindows = [{address: '0x1', title: 'Fixture', class: 'example.'}, {address: '0x2', title: 'Fixture', class: 'other.'}];
  assert.deepEqual(searchWindows('fixture', sparseWindows, sparse).map(row => row.icon), ['example.', 'other.']);
});

test('retained window icons scan each catalog entry once and never persist lookup state', () => {
  let reads = 0;
  const catalog = Array.from({length: 2000}, (_, i) => ({get id() {reads++; return 'org.fixture.App' + i + '.desktop';}, iconName: 'icon-' + i}));
  const windows = Array.from({length: 10}, (_, i) => ({address: '0x' + (i + 1).toString(16), instanceId: 'id-' + i, title: 'Fixture', class: 'org.fixture.App' + (1999 - i)}));
  const result = searchWindows('fixture', windows, catalog);
  assert.equal(result.length, 10);
  assert.equal(reads, 2000, 'ten distinct late matches share exactly one catalog scan');
  assert.ok(result.every(row => row.icon === 'icon-' + (1999 - Number(row.actions[0].data.instanceId.slice(3)))));
  reads = 0;
  catalog[1999].iconName = 'changed-icon';
  assert.equal(searchWindows('fixture', windows, catalog).find(row => row.actions[0].data.instanceId === 'id-0').icon, 'changed-icon');
  assert.equal(reads, 2000, 'a new query starts a fresh local lookup');
  reads = 0;
  assert.deepEqual(searchWindows('missing', windows, catalog), []);
  assert.equal(reads, 0, 'no retained windows means no catalog scan');
  reads = 0;
  const emptyClass = windows.slice(0, 2).map(window => ({...window, class: ''}));
  assert.ok(searchWindows('fixture', emptyClass, catalog).every(row => row.icon === 'application-x-executable'));
  assert.equal(reads, 0, 'empty classes require no icon lookups');
});

test('window and command scoring preserve long subsequence wins and exact action metadata', () => {
  const long = 'abcdefghijk';
  const interleaved = long.split('').join(' x ');
  const window = {address: '0x1', instanceId: 'fixture-window', title: long, class: interleaved, workspace: 3};
  const result = searchWindows(long, [window])[0];
  assert.equal(result.score, 165 * 0.9 * 0.9, 'the class can beat a perfect title for a long query');
  assert.deepEqual(result.actions[0].data, {address: '0x1', instanceId: 'fixture-window'});
  const command = {id: 'cmd-fixture', title: long, keywords: [interleaved], icon: 'fixture', run: {kind: 'settings', page: 'fixture'}};
  const rows = searchCommands('> ' + long, [command]);
  assert.equal(rows[0].score, 165 * 0.8, 'a long weighted keyword can beat a perfect title');
  assert.deepEqual(rows[0].run, command.run);
  assert.deepEqual(rows.slice(-2).map(row => [row.id, row.score, row.run]), [
    ['cmd-run', 12, {kind: 'shell', argv: ['sh', '-c', long], terminal: false}],
    ['cmd-run-terminal', 11, {kind: 'shell', argv: ['sh', '-c', long], terminal: true}],
  ]);
  assert.deepEqual(searchWindows('> ' + long, [window]), []);
  assert.deepEqual(searchCommands(long, [command]), []);
});

test('command score skips safely bounded dense terms but preserves sparse and legacy fallback semantics', () => {
  const make = (id, title, keywords) => ({id, title, keywords, icon: 'fixture', run: {kind: 'settings', page: 'fixture'}});
  let reads = 0;
  const terms = Array.from({length: 16}, (_, i) => 'irrelevant ' + i);
  for (let i = 0; i < terms.length; i++) Object.defineProperty(terms, i, {get() {reads++; return 'alpha';}});
  const exact = make('cmd-exact', 'Alpha', terms);
  assert.equal(searchCommands('> alpha', [exact])[0].score, 100);
  assert.equal(reads, 0, 'short exact title cannot be improved by a weighted keyword');
  const early = make('cmd-early', 'Other', terms);
  assert.equal(searchCommands('> alpha', [early])[0].score, 80);
  assert.equal(reads, 1, 'first maximum-weight keyword makes later scores unnecessary');
  const sparse = make('cmd-sparse', 'Alpha', [, 'alpha']);
  assert.equal(searchCommands('> alpha', [sparse]).some(row => row.id === sparse.id), false, 'map/spread of a sparse array produced NaN, even for an exact title');
  const inherited = ['other', 'alpha'];
  delete inherited[0];
  Object.setPrototypeOf(inherited, Object.assign(Object.create(Array.prototype), {0: 'alpha'}));
  assert.equal(searchCommands('> alpha', [make('cmd-inherited', 'Other', inherited)])[0].score, 80, 'Array.map checks inherited present elements');
  const large = Array.from({length: 17}, (_, i) => i === 16 ? 'alpha' : 'other');
  assert.equal(searchCommands('> alpha', [make('cmd-large', 'Other', large)])[0].score, 80);
  const custom = ['other']; custom.map = fn => [fn('alpha')];
  assert.equal(searchCommands('> alpha', [make('cmd-custom', 'Other', custom)])[0].score, 80);
  assert.throws(() => searchCommands('> alpha', [make('cmd-bad', 'Other', 'alpha')]));
  assert.equal(searchCommands('>', [exact])[0].score, 50, 'listing does not score keyword fields');
  assert.equal(reads, 1);
});
