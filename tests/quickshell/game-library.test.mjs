import test from 'node:test';
import assert from 'node:assert/strict';
import { HUB_TABS, weekRecap, weekStart, latestClock, captureGames, capturesOf, clampFocus, defaultTab, durationParts, featuredGame, gridRows, hubTab,
  dayBarHeight, launchCommand, libraryGames, moveFocus, sessionStats, stepTab, weekStats, achievementShowcase, percentText, steamAppId }
  from '../../quickshell/logic/game-library.mjs';

test('the hub opens on what runs now during a game, else on the library; LB and RB wrap', () => {
  assert.deepEqual(HUB_TABS, ['now', 'games', 'replays', 'stats']);
  assert.equal(defaultTab(true), 'now');
  assert.equal(defaultTab(false), 'games');
  assert.equal(stepTab('now', -1), 'stats');
  assert.equal(stepTab('stats', 1), 'now');
  assert.equal(stepTab('nope', 1), 'games');
  assert.equal(hubTab('replays'), 'replays');
  assert.equal(hubTab('x'), '');
});

test('focus walks rows of different lengths and stops at the edges', () => {
  const rows = [2, 0].concat(gridRows(7, 3));
  assert.deepEqual(gridRows(7, 3), [3, 3, 1]);
  assert.deepEqual(moveFocus(rows, { row: 0, col: 1 }, 'down'), { row: 2, col: 1 });
  assert.deepEqual(moveFocus(rows, { row: 2, col: 2 }, 'up'), { row: 0, col: 1 });
  assert.deepEqual(moveFocus(rows, { row: 3, col: 2 }, 'down'), { row: 4, col: 0 });
  assert.deepEqual(moveFocus(rows, { row: 4, col: 0 }, 'down'), { row: 4, col: 0 });
  assert.deepEqual(moveFocus(rows, { row: 2, col: 0 }, 'left'), { row: 2, col: 0 });
  assert.deepEqual(moveFocus(rows, { row: 2, col: 0 }, 'right'), { row: 2, col: 1 });
  assert.deepEqual(clampFocus(rows, { row: 1, col: 5 }), { row: 2, col: 2 });
  assert.deepEqual(clampFocus([], { row: 0, col: 0 }), { row: -1, col: 0 });
  assert.deepEqual(clampFocus([2, 0], { row: 1, col: 0 }), { row: 0, col: 0 });
});

test('the library joins the games source, game shortcuts, hours and clips', () => {
  const playTime = { games: {
    'steam-730': { title: 'Counter-Strike 2', days: { '2026-12-05': 600, '2026-11-01': 3600 } },
    'osu!': { title: 'osu!', days: { '2026-12-04': 120 } },
  }, recent: [] };
  const items = [
    { id: 'steam-730', title: 'Counter-Strike 2', subtitle: 'Steam · 10 min today', actions: [{ label: 'Play game', open: 'steam://rungameid/730' }],
      cover: '/c/730.jpg', image: '/c/header.jpg', icon: '/c/icon.jpg', logo: '/c/730/logo.png' },
    { id: 'broken', title: 'No action', actions: [] },
  ];
  const apps = [{ id: 'osu.desktop', name: 'osu!', iconName: 'osu' }, { id: 'cs2.desktop', name: 'Counter Strike 2' }];
  const captures = [{ game: 'Counter-Strike 2', path: '/v/a.mp4' }, { game: 'Counter-Strike 2', path: '/v/b.mp4' }, { game: '', path: '/v/c.mp4' }];
  const games = libraryGames(items, apps, playTime, captures, '2026-12-05');
  assert.equal(games.length, 2);
  assert.deepEqual(games[0], { id: 'steam-730', key: 'steam-730', title: 'Counter-Strike 2', store: 'Steam',
    cover: '/c/730.jpg', hero: '/c/header.jpg', logo: '/c/730/logo.png', image: '/c/header.jpg', icon: '/c/icon.jpg', iconName: '',
    launch: { kind: 'open', target: 'steam://rungameid/730' }, total: 4200, week: 600, today: 600, clips: 2 });
  assert.equal(games[1].store, '');
  assert.equal(games[1].logo, '', 'a desktop entry has no logo: the hub shows its name');
  assert.equal(games[1].week, 120);
  assert.deepEqual(games[1].launch, { kind: 'app', desktopId: 'osu.desktop' });
  assert.deepEqual(launchCommand(games[1]).slice(-3), ['gtk-launch', '--', 'osu.desktop']);
  assert.deepEqual(launchCommand(games[0]).slice(-2), ['xdg-open', 'steam://rungameid/730']);
  assert.deepEqual(launchCommand({}), []);
  assert.equal(featuredGame(games, { recent: [{ title: 'osu!', ended: 1 }] }).id, 'app-osu.desktop');
  assert.equal(featuredGame(games, { recent: [] }).id, 'steam-730');
  assert.equal(featuredGame([], {}), null);
});

test('replays filter by game folder', () => {
  const captures = [{ game: 'Dota 2' }, { game: 'CS2' }, { game: 'CS2' }, { game: '' }];
  assert.deepEqual(captureGames(captures), [{ game: 'CS2', count: 2 }, { game: 'Dota 2', count: 1 }]);
  assert.equal(capturesOf(captures, 'CS2').length, 2);
  assert.equal(capturesOf(captures, '').length, 4);
});

test('the week sums play time per day and per game, with last week to compare', () => {
  const stats = weekStats({ games: {
    a: { title: 'Alpha', days: { '2026-12-05': 3600, '2026-12-01': 1800, '2026-11-27': 600, '2026-11-01': 9999 } },
    b: { title: 'Beta', days: { '2026-11-29': 7200 } },
  } }, '2026-12-05');
  assert.equal(stats.days.length, 7);
  assert.equal(stats.days[0].day, '2026-11-29');
  assert.equal(stats.days[6].seconds, 3600);
  assert.equal(stats.total, 3600 + 1800 + 7200);
  assert.equal(stats.lastWeek, 600);
  assert.equal(stats.peak, 7200);
  assert.deepEqual(stats.top.map(game => game.title), ['Beta', 'Alpha']);
  const sessions = sessionStats([
    { title: 'Alpha', played: 3600, ended: new Date(2026, 11, 5, 20).getTime(), fps: 140 },
    { title: 'Beta', played: 600, ended: new Date(2026, 11, 4, 20).getTime(), fps: 60 },
    { title: 'Old', played: 9000, ended: new Date(2026, 10, 1).getTime() },
  ], '2026-12-05');
  assert.deepEqual(sessions, { count: 2, longest: { title: 'Alpha', played: 3600 }, fps: 100 });
  assert.deepEqual(durationParts(3720), { hours: 1, minutes: 2 });
});

test('the focus moves to what lies that way on screen', async () => {
  const { spatialMove } = await import('../../quickshell/logic/game-library.mjs');
  // Chips on the left of one line, two buttons on the right of it, a grid of tiles below.
  const boxes = [
    { x: 0, y: 0, width: 60, height: 30 }, { x: 70, y: 0, width: 120, height: 30 },
    { x: 700, y: 0, width: 150, height: 30 }, { x: 860, y: 0, width: 120, height: 30 },
    { x: 0, y: 60, width: 300, height: 170 }, { x: 320, y: 60, width: 300, height: 170 }, { x: 640, y: 60, width: 300, height: 170 },
    null,
  ];
  assert.equal(spatialMove(boxes, 1, 'right'), 2, 'the buttons on the same line come next, not a row below');
  assert.equal(spatialMove(boxes, 2, 'down'), 6, 'down goes to the tile under it');
  assert.equal(spatialMove(boxes, 5, 'up'), 2, 'up from the middle tile goes to the nearest item above');
  assert.equal(spatialMove(boxes, 4, 'left'), 4, 'nothing to the left: it stays');
  assert.equal(spatialMove(boxes, 4, 'right'), 5);
  assert.equal(spatialMove(boxes, 6, 'up'), 2);
  assert.equal(spatialMove(boxes, 7, 'down'), 0, 'a focus on nothing starts at the first item');
});

test('a game with no art gets a cover of its own', async () => {
  const { coverTitle, recentClipsOf } = await import('../../quickshell/logic/game-library.mjs');
  assert.deepEqual(coverTitle('World of Tanks (Alt / Gamescope)'), { name: 'World of Tanks', detail: 'Alt / Gamescope' });
  assert.deepEqual(coverTitle('ASTRONEER'), { name: 'ASTRONEER', detail: '' });
  const captures = [{ game: 'Counter-Strike 2', kind: 'clip', path: '/a' }, { game: 'Counter-Strike 2', kind: 'screenshot', path: '/s' },
    { game: 'Other', kind: 'clip', path: '/o' }, { game: 'counter-strike 2', kind: 'recording', path: '/b' }];
  assert.deepEqual(recentClipsOf(captures, 'Counter-Strike 2').map(c => c.path), ['/a', '/b']);
  assert.deepEqual(recentClipsOf(captures, 'Counter-Strike 2', 1).map(c => c.path), ['/a']);
});

test('down from a wide cover lands on the first button under it', async () => {
  const { spatialMove } = await import('../../quickshell/logic/game-library.mjs');
  const boxes = [{ x: 8, y: 8, width: 168, height: 224 }, { x: 0, y: 528, width: 86, height: 44 }, { x: 98, y: 528, width: 85, height: 44 }];
  assert.equal(spatialMove(boxes, 0, 'down'), 1);
});

test('a clip tile says when the clip was saved and what it is', async () => {
  const { clipWhen, clipFacts } = await import('../../quickshell/logic/game-library.mjs');
  const now = new Date(2026, 11, 6, 16, 0).getTime();
  assert.equal(clipWhen(null, new Date(2026, 11, 6, 14, 32).getTime(), now), 'Today · 14:32');
  assert.equal(clipWhen(null, new Date(2026, 11, 5, 9, 5).getTime(), now), 'Yesterday · 09:05');
  assert.equal(clipWhen(null, new Date(2026, 11, 2, 21, 40).getTime(), now), 'Wednesday · 21:40');
  assert.equal(clipWhen(null, new Date(2026, 10, 20, 12, 0).getTime(), now), 'November 20');
  assert.equal(clipWhen(null, new Date(2025, 2, 5, 12, 0).getTime(), now), 'March 5, 2025');
  assert.equal(clipWhen(null, 0, now), '');
  assert.equal(clipFacts(null, { kind: 'clip', bytes: 48e6 }), 'Replay · 48 MB');
  assert.equal(clipFacts(null, { kind: 'recording', bytes: 1.2e9 }), 'Recording · 1.2 GB');
  assert.equal(clipFacts(null, { kind: 'clip', bytes: 0 }), 'Replay');
});

test('Fortnite names what Easy Anti-Cheat misses, Secure Boot first', async () => {
  const { anticheatProblem, anticheatStep, needsAnticheat } = await import('../../quickshell/logic/game-library.mjs');
  const fortnite = { title: 'Fortnite' };
  const report = { ready: false, checks: [
    { id: 'tpm', state: 'ok', label: 'TPM 2.0 chip' },
    { id: 'lockdown', state: 'missing', label: 'Kernel lockdown' },
    { id: 'kernel', state: 'missing', label: 'Kernel signed for Easy Anti-Cheat' },
    { id: 'secure-boot', state: 'missing', label: 'Secure Boot' }] };
  assert.ok(needsAnticheat({ title: 'FORTNITE' }));
  assert.ok(!needsAnticheat({ title: 'Hades II' }));
  assert.equal(anticheatProblem(null, fortnite, report),
    "Fortnite can't start yet. Missing: Secure Boot, Kernel signed for Easy Anti-Cheat");
  assert.equal(anticheatProblem(null, { title: 'Hades II' }, report), '');
  assert.equal(anticheatProblem(null, fortnite, { ready: true, checks: [] }), '');
  assert.equal(anticheatProblem(null, fortnite, { ready: null, checks: [{ id: 'lockdown', state: 'unknown', label: 'x' }] }), '');
  const kernelOnly = { ready: false, checks: [{ id: 'kexec', state: 'missing', label: 'kexec switched off' },
    { id: 'lockdown', state: 'missing', label: 'Kernel lockdown' }] };
  assert.equal(anticheatProblem(null, fortnite, kernelOnly), "Fortnite can't start yet. Missing: kexec switched off");
  const many = { ready: false, checks: ['uefi', 'secure-boot', 'tpm', 'iommu', 'kexec'].map(id => ({ id, state: 'missing', label: id })) };
  assert.equal(anticheatProblem(null, fortnite, many), "Fortnite can't start yet. Missing: secure-boot, uefi, tpm +2 more");
});

test('achievements: only what Steam records, rarest and latest unlocked, then the nearest locked', () => {
  assert.equal(steamAppId({ key: 'steam-730' }), '730');
  assert.equal(steamAppId({ key: 'heroic-x' }), '');
  assert.equal(achievementShowcase(null), null);
  assert.equal(achievementShowcase({ total: 0, unlocked: 0, items: [] }), null, 'a game without achievements');
  const item = (name, unlocked, time, percent, hidden = false) => ({ name, icon: name + '.jpg', gray: name + '-gray.jpg', unlocked, time, percent, hidden });
  const show = achievementShowcase({ total: 6, unlocked: 3, items: [
    item('Common', true, 1000, 75.3), item('Rare', true, 2000, 5.4), item('Newest', true, 3000, 40),
    item('Near', false, 0, 60), item('Far', false, 0, 3.5), item('Secret', false, 0, 50, true)] }, 5);
  assert.equal(show.share, 0.5);
  assert.equal(show.rarest.name, 'Rare');
  assert.equal(show.latest.name, 'Newest');
  assert.deepEqual(show.shelf.map(entry => entry.name), ['Newest', 'Rare', 'Common', 'Near', 'Far'], 'a hidden locked one keeps its secret');
  assert.deepEqual(achievementShowcase({ total: 6, unlocked: 3, items: [item('A', true, 3, 1), item('B', true, 2, 1), item('C', true, 1, 1),
    item('X', false, 0, 9), item('Y', false, 0, 8)] }, 4).shelf.map(entry => entry.name), ['A', 'B', 'X', 'Y'], 'half and half');
  const bare = achievementShowcase({ total: 1, unlocked: 1, items: [item('Only', true, 0, -1)] });
  assert.equal(bare.rarest, null, 'no rarity known');
  assert.equal(bare.latest, null, 'no unlock time kept');
  assert.equal(percentText(null, 5.43), '5.4%');
  assert.equal(percentText(null, 0.04), '<0.1%');
  assert.equal(percentText(null, -1), '');
});

test('moment tags come from the clip-moments file and follow a clip to its exports', async () => {
  const { parseMoments, tagOf, captureTags, groupsTagged } = await import('../../quickshell/logic/game-library.mjs');
  const moments = parseMoments(JSON.stringify({ 'Replay_1.mp4': '3 kills', 'Replay_2.mp4': 'Ace', 'Replay_3.mp4': '3 kills',
    'bad/name.mp4': 'x', 'Replay_4.mp4': '  \u0001 ', 'Replay_5.mp4': 7 }));
  assert.deepEqual(moments, { 'Replay_1.mp4': '3 kills', 'Replay_2.mp4': 'Ace', 'Replay_3.mp4': '3 kills' });
  assert.deepEqual(parseMoments('nope'), {});
  const groups = [
    { lead: { path: '/c/CS2/Replay_1-vertical.mp4' }, versions: [{ path: '/c/CS2/Replay_1-vertical.mp4' }, { path: '/c/CS2/Replay_1.mp4' }] },
    { lead: { path: '/c/CS2/Replay_2.mp4' }, versions: [{ path: '/c/CS2/Replay_2.mp4' }] },
    { lead: { path: '/c/CS2/Replay_3.mp4' }, versions: [{ path: '/c/CS2/Replay_3.mp4' }] },
    { lead: { path: '/c/CS2/Replay_9.mp4' }, versions: [{ path: '/c/CS2/Replay_9.mp4' }] },
  ];
  assert.equal(tagOf(groups[0], moments), '3 kills');
  assert.equal(tagOf(groups[3], moments), '');
  assert.deepEqual(captureTags(groups, moments), [{ tag: '3 kills', count: 2 }, { tag: 'Ace', count: 1 }]);
  assert.equal(groupsTagged(groups, moments, 'Ace').length, 1);
  assert.equal(groupsTagged(groups, moments, '').length, 4);
});

test('the launch advice turns the helper answer into facts and a tip', async () => {
  const { launchAdvice, toolName } = await import('../../quickshell/logic/game-library.mjs');
  assert.deepEqual(['proton_9', 'proton_experimental', 'GE-Proton9-20', 'proton_hotfix'].map(toolName), ['9.0', 'Experimental', 'GE 9-20', 'Hotfix']);
  const good = launchAdvice({ tool: '', toolDefault: 'proton_9', options: '', rating: { tier: 'platinum', trending: 'platinum', total: 900 } });
  assert.deepEqual(good.facts.map(fact => [fact.value, fact.label]), [['Platinum', 'on ProtonDB'], ['9.0', 'Proton']]);
  assert.equal(good.tip, '');
  const own = launchAdvice({ tool: 'GE-Proton9-20', toolDefault: 'proton_9', options: '%command% -novid', rating: null });
  assert.deepEqual(own.facts, [{ value: 'GE 9-20', label: 'Proton for it' }]);
  assert.equal(own.options, '%command% -novid');
  assert.match(launchAdvice({ rating: { tier: 'bronze' } }).tip, /GE-Proton/);
  assert.match(launchAdvice({ rating: { tier: 'borked' } }).tip, /does not start/);
  assert.match(launchAdvice({ rating: { tier: 'platinum', trending: 'silver' } }).tip, /Recent reports/);
  assert.deepEqual(launchAdvice({ rating: { tier: 'pending' } }).facts, []);
  assert.deepEqual(launchAdvice(null), { facts: [], tip: '', options: '' });
});

test('the week card sums the last finished week, Monday to Sunday', () => {
  const at = (day, hour, minute = 0) => { const [y, m, d] = day.split('-').map(Number); return new Date(y, m - 1, d, hour, minute).getTime(); };
  const playTime = {
    games: {
      'steam-730': { title: 'Counter-Strike 2', days: { '2026-12-07': 3600, '2026-12-09': 7200, '2026-12-13': 1800, '2026-12-14': 999, '2026-12-01': 600 } },
      'steam-570': { title: 'Dota 2', days: { '2026-12-10': 1800 } },
    },
    recent: [
      { title: 'Counter-Strike 2', played: 7200, ended: at('2026-12-09', 23, 10), captures: 2, highlights: 3 },
      { title: 'Dota 2', played: 1800, ended: at('2026-12-10', 20), captures: 1 },
      { title: 'Counter-Strike 2', played: 1800, ended: at('2026-12-14', 1, 30) },
      { title: 'Counter-Strike 2', played: 999, ended: at('2026-12-16', 21) },
      { title: 'Old', played: 600, ended: at('2026-12-07', 2) },
    ],
  };
  assert.equal(weekStart('2026-12-17'), '2026-12-14');
  assert.equal(weekStart('2026-12-14'), '2026-12-14');
  const recap = weekRecap(playTime, '2026-12-17');
  assert.equal(recap.from, '2026-12-07');
  assert.equal(recap.to, '2026-12-13');
  assert.equal(recap.total, 14400);
  assert.equal(recap.previous, 600);
  assert.equal(recap.games, 2);
  assert.deepEqual(recap.top, { title: 'Counter-Strike 2', seconds: 12600, share: 12600 / 14400 });
  assert.deepEqual(recap.days, [3600, 0, 7200, 1800, 0, 0, 1800]);
  assert.equal(recap.busiest, 2);
  assert.equal(recap.sessions, 3);
  assert.deepEqual(recap.longest, { title: 'Counter-Strike 2', played: 7200 });
  assert.equal(recap.captures, 3);
  assert.equal(recap.highlights, 3);
  assert.equal(latestClock(recap.latest), '01:30');
  assert.equal(weekRecap({ games: {} }, '2026-12-17'), null);
});

test('the weekly chart does not convert an empty day into play time', () => {
  assert.equal(dayBarHeight(0, 90, 160, 4), 0);
  assert.equal(dayBarHeight(0, 0, 160, 4), 0);
  assert.equal(dayBarHeight(1, 90, 160, 4), 4);
  assert.equal(dayBarHeight(45, 90, 160, 4), 80);
  assert.equal(dayBarHeight(90, 90, 160, 4), 160);
  assert.equal(dayBarHeight(1, 90, 2, 4), 2);
});

test('the anti-cheat step follows eac-setup, and only restarts ask twice', async () => {
  const { anticheatStep } = await import('../../quickshell/logic/game-library.mjs');
  assert.equal(anticheatStep(null, { ready: false, checks: [] }), null, 'no eac-setup, only the guide');
  assert.equal(anticheatStep(null, { setup: { stage: 'unheard-of' } }), null);
  const at = (stage, needs = []) => anticheatStep(null, { setup: { stage, needs } });
  assert.deepEqual(['legacy', 'firmware', 'setup-mode', 'setup', 'secure-boot', 'restart', 'ready'].map(stage => at(stage).action),
    ['', 'firmware', 'firmware', 'setup', 'firmware', 'restart', '']);
  assert.deepEqual([at('setup').restarts, at('restart').restarts, at('secure-boot').restarts], [false, true, true]);
  assert.match(at('firmware', ['iommu']).help, /IOMMU/);
  assert.doesNotMatch(at('firmware', ['iommu']).help, /TPM/);
  assert.match(at('firmware', ['tpm', 'iommu']).help, /TPM.*IOMMU/);
  for (const stage of ['setup-mode', 'setup']) assert.match(at(stage).help, /BitLocker/, stage + ' warns before keys change');
  assert.equal(at('ready').done, true);
});
