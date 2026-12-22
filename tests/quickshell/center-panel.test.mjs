import test from 'node:test';
import assert from 'node:assert/strict';
import { LIST_WIDTH, PLAYER_WIDTH, HALF_WIDTH, LIST_HEIGHT, PLAYER_HEIGHT, BAND_HEIGHT, SHELF_HEIGHT,
  defaultSheet, normalizeSheet, sheetLayout, agendaRows, agendaTime }
  from '../../quickshell/logic/center-panel.mjs';
import * as Panel from '../../quickshell/logic/center-panel.mjs';

const all = { left: ['agenda'], right: [], band: ['focus', 'weather', 'send'], under: ['sound-mix'] };

test('the default sheet is the player beside the agenda, a band of three and the shelf', () => {
  const sheet = sheetLayout(defaultSheet(), null, { lyrics: true });
  assert.deepEqual(sheet.regions.map(region => [region.id, region.x, region.width]), [['music', 0, PLAYER_WIDTH], ['agenda', PLAYER_WIDTH, LIST_WIDTH]]);
  assert.equal(sheet.width, PLAYER_WIDTH + LIST_WIDTH);
  assert.equal(sheet.height, LIST_HEIGHT + BAND_HEIGHT + SHELF_HEIGHT);
  assert.equal(sheet.under.kind, 'lyrics');
  assert.deepEqual(sheet.band.cells.map(cell => [cell.id, cell.x, cell.width]),
    [['focus', 0, HALF_WIDTH], ['weather', HALF_WIDTH, HALF_WIDTH], ['send', PLAYER_WIDTH, LIST_WIDTH]]);
});

test('every divider of the band continues a divider above it', () => {
  const sheet = sheetLayout({ left: ['agenda'], right: [], band: ['focus', 'weather', 'send'], under: ['sound-mix'] }, null, {});
  const upright = sheet.dividers.filter(line => line.width === 1);
  const top = upright.filter(line => line.y < sheet.band.y).map(line => line.x);
  const band = upright.filter(line => line.y === sheet.band.y).map(line => line.x);
  // The agenda's edge runs through; the player's middle is continued by the widget under it.
  assert.deepEqual(band, [LIST_WIDTH, LIST_WIDTH + HALF_WIDTH]);
  assert.ok(top.includes(LIST_WIDTH));
});

test('without the song text the small widgets stand under the player', () => {
  const one = sheetLayout(all, null, { lyrics: false });
  assert.equal(one.under.kind, 'cells');
  assert.deepEqual(one.under.cells, [{ id: 'sound-mix', x: LIST_WIDTH, width: PLAYER_WIDTH }]);
  // Three sound roles ask for more room: the whole floor grows, the list with it.
  const tall = sheetLayout(all, null, { lyrics: false, underHeight: 164 });
  assert.equal(tall.under.height, 164);
  assert.equal(tall.regions[0].height, PLAYER_HEIGHT + 164);
  assert.equal(tall.band.y, PLAYER_HEIGHT + 164);
  // Without the sound mix the first two band widgets move up under the player, so the song text
  // always has something to cover and the floor never collapses.
  const moved = sheetLayout(all, { 'sound-mix': false }, { lyrics: false });
  assert.equal(moved.under.kind, 'cells');
  assert.deepEqual(moved.under.cells.map(cell => [cell.id, cell.width]), [['focus', HALF_WIDTH], ['weather', HALF_WIDTH]]);
  assert.deepEqual(moved.band.cells.map(cell => cell.id), ['send']);
  assert.equal(moved.regions.find(region => region.kind === 'list').height, LIST_HEIGHT);
  const covered = sheetLayout(all, { 'sound-mix': false }, { lyrics: true });
  assert.equal(covered.under.kind, 'lyrics');
  assert.equal(covered.height, moved.height);
  assert.equal(Panel.listRows(Panel.LIST_SHORT), 2);
  assert.equal(Panel.listRows(LIST_HEIGHT), 4);
  // A single band widget moves up too and the band is gone.
  const bare = sheetLayout({ left: [], right: [], band: ['focus'], under: [] }, null, { lyrics: false });
  assert.deepEqual(bare.under.cells.map(cell => [cell.id, cell.width]), [['focus', PLAYER_WIDTH]]);
  assert.equal(bare.band.height, 0);
});

test('a widget with nothing to show takes no room', () => {
  const noPlayer = sheetLayout(defaultSheet(), { music: false }, { lyrics: true });
  assert.deepEqual(noPlayer.regions.map(region => region.id), ['agenda']);
  // Alone, the list takes the player's width, so the band keeps two cells instead of folding.
  assert.equal(noPlayer.width, PLAYER_WIDTH);
  assert.equal(noPlayer.under.kind, 'none');
  assert.deepEqual(noPlayer.band.cells.map(cell => cell.id), ['focus', '']);
  assert.deepEqual(noPlayer.band.cells[1].lines, ['weather', 'send']);
  assert.equal(noPlayer.regions[0].height, LIST_HEIGHT);
  const quiet = sheetLayout(defaultSheet(), { music: false, weather: false }, { listsEmpty: true });
  assert.deepEqual(quiet.band.cells.map(cell => [cell.id, cell.x, cell.width]), [['focus', 0, HALF_WIDTH], ['send', HALF_WIDTH, HALF_WIDTH]]);
  assert.equal(quiet.regions[0].height, Panel.LIST_SHORT);
  // With no room for the player's width the lone list keeps its own.
  assert.equal(sheetLayout(defaultSheet(), { music: false }, { maxWidth: 300 }).width, LIST_WIDTH);
  const bare = sheetLayout(defaultSheet(), { agenda: false, focus: false, weather: false, send: false, 'sound-mix': false }, {});
  assert.equal(bare.width, PLAYER_WIDTH);
  assert.equal(bare.height, PLAYER_HEIGHT + SHELF_HEIGHT);
  assert.equal(bare.band.height, 0);
  const nothing = sheetLayout(defaultSheet(), { music: false, agenda: false, focus: false, weather: false, send: false }, {});
  assert.equal(nothing.width, PLAYER_WIDTH);
  assert.equal(nothing.height, SHELF_HEIGHT);
  assert.equal(sheetLayout(defaultSheet(), { music: false, agenda: false, focus: false, weather: false, send: false, stash: false }, {}).width, 0);
});

test('fewer widgets than cells: the last one takes the rest; more: the extra fold into lines', () => {
  const two = sheetLayout(defaultSheet(), { send: false, music: false }, {});
  assert.deepEqual(two.band.cells.map(cell => [cell.id, cell.x, cell.width]),
    [['focus', 0, HALF_WIDTH], ['weather', HALF_WIDTH, HALF_WIDTH]]);
  const folded = sheetLayout({ left: ['agenda'], right: [], band: ['focus', 'weather', 'send'], under: [] }, { music: false }, {});
  assert.deepEqual(folded.band.cells.map(cell => cell.id), ['focus', '']);
  assert.deepEqual(folded.band.cells[1].lines, ['weather', 'send']);
});

test('lists leave from the outside when the screen is narrow', () => {
  const wide = { left: ['agenda'], right: [], band: [], under: [] };
  assert.equal(sheetLayout(wide, null, { maxWidth: 2000 }).width, LIST_WIDTH + PLAYER_WIDTH);
  assert.equal(sheetLayout(wide, null, { maxWidth: 600 }).width, PLAYER_WIDTH);
});

test('a stored sheet is made safe', () => {
  assert.deepEqual(normalizeSheet(null), defaultSheet());
  assert.deepEqual(normalizeSheet({ left: ['agenda', 'agenda', 'focus', 7], band: ['weather', 'agenda', 'nope'] }),
    { left: ['agenda'], right: [], band: ['weather'], under: [] });
});

test('the agenda lists what is ahead today, or within a week', () => {
  const now = new Date(2026, 11, 7, 16, 37);
  const at = (d, h, m) => new Date(2026, 11, d, h, m).toISOString();
  const events = [
    { id: 'past', title: 'Past', start: at(7, 9, 0), end: at(7, 10, 0) },
    { id: 'day', title: 'Release day', allDay: true, start: '2026-12-07', end: '2026-12-08' },
    { id: 'gym', title: 'Gym', start: at(7, 21, 0), end: at(7, 22, 0) },
    { id: 'review', title: 'Review', start: at(7, 17, 0), end: at(7, 17, 30) },
    { id: 'wed', title: 'Dentist', start: at(9, 14, 30), end: at(9, 15, 30) },
    { id: 'far', title: 'Far', start: at(20, 9, 0), end: at(20, 10, 0) },
  ];
  const today = agendaRows(events, now, 'today');
  assert.deepEqual(today.map(row => row.id), ['day', 'review', 'gym']);
  assert.deepEqual(today.map(row => row.next), [false, true, false]);
  assert.deepEqual(agendaRows(events, now, 'soon').map(row => row.id), ['day', 'review', 'gym', 'wed']);
  assert.equal(agendaRows(events, now, 'soon', 2).length, 2);
  assert.deepEqual(agendaRows(null, now, 'today'), []);
  assert.deepEqual(agendaTime(today[1], now), { source: '', args: { time: '17:00' } });
  assert.deepEqual(agendaTime(today[0], now), { source: 'All day', args: {} });
  assert.deepEqual(agendaTime(agendaRows(events, now, 'soon')[3], now), { source: 'Wed', args: {} });
});

import { weatherSettings, nextEvent } from '../../quickshell/logic/center-panel.mjs';

test('the weather card reads the first enabled weather widget', () => {
  const doc = { widgets: [{ moduleId: 'pentad.weather', enabled: false, settings: { city: 'Off' } },
    { moduleId: 'pentad.clock', settings: {} }, { moduleId: 'pentad.weather', settings: { city: 'Berlin' } }] };
  assert.deepEqual(weatherSettings(doc), { city: 'Berlin' });
  assert.equal(weatherSettings({ widgets: [] }), null);
  assert.equal(weatherSettings(null), null);
});

test('the event card shows the running or next timed event within two days', () => {
  const now = new Date(2026, 11, 7, 16, 37);
  const at = (d, h, m) => new Date(2026, 11, d, h, m).toISOString();
  const events = [
    { title: 'Past', start: at(7, 9, 0), end: at(7, 10, 0) },
    { title: 'All day', allDay: true, start: '2026-12-07', end: '2026-12-08' },
    { title: 'Gym', start: at(7, 19, 0), end: at(7, 20, 30) },
    { title: 'Review', start: at(7, 17, 0), end: at(7, 17, 30), url: 'https://meet.example/x' },
  ];
  assert.deepEqual(nextEvent(events, now), { title: 'Review', start: new Date(2026, 11, 7, 17, 0).getTime(),
    end: new Date(2026, 11, 7, 17, 30).getTime(), running: false, url: 'https://meet.example/x' });
  assert.equal(nextEvent([{ title: 'Now', start: at(7, 16, 0), end: at(7, 17, 0) }], now).running, true);
  assert.equal(nextEvent([{ title: 'Later', start: at(10, 9, 0), end: at(10, 10, 0) }], now), null);
  assert.equal(nextEvent(null, now), null);
});

import { eventWhen } from '../../quickshell/logic/center-panel.mjs';

test('the event card says when its event is', () => {
  const now = new Date(2026, 11, 7, 16, 37);
  const event = start => ({ start: start.getTime(), end: start.getTime() + 3600000, running: false });
  assert.deepEqual(eventWhen({ running: true }, now), { source: 'Now', args: {} });
  assert.deepEqual(eventWhen(event(new Date(2026, 11, 7, 17, 0)), now), { source: 'In {count} min', args: { count: 23 } });
  assert.deepEqual(eventWhen(event(new Date(2026, 11, 7, 19, 5)), now), { source: 'At {time}', args: { time: '19:05' } });
  assert.deepEqual(eventWhen(event(new Date(2026, 11, 8, 9, 0)), now), { source: 'Tomorrow, {time}', args: { time: '09:00' } });
  assert.deepEqual(eventWhen(null, now), { source: '', args: {} });
});

import { sendTarget, SEND_METHODS } from '../../quickshell/logic/center-panel.mjs';
import { defaults as configDefaults, parseDocument } from '../../quickshell/logic/config.mjs';

test('a drop on the send card goes the chosen way, or the way that works', () => {
  assert.equal(sendTarget('auto', true, true), 'phone');
  assert.equal(sendTarget('auto', false, true), 'localsend');
  assert.equal(sendTarget('auto', false, false), '');
  assert.equal(sendTarget('localsend', true, true), 'localsend');
  assert.equal(sendTarget('localsend', true, false), 'phone');
  assert.equal(sendTarget('kdeconnect', false, true), 'localsend');
  assert.equal(sendTarget('ask', true, true), 'ask');
  assert.equal(sendTarget('ask', false, true), 'localsend');
  assert.equal(sendTarget('anything', true, false), 'phone');
  // A firewall that keeps KDE Connect out shows the way to let it in, unless LocalSend was chosen.
  assert.equal(sendTarget('auto', false, true, true), 'blocked');
  assert.equal(sendTarget('auto', false, false, true), 'blocked');
  assert.equal(sendTarget('kdeconnect', false, true, true), 'blocked');
  assert.equal(sendTarget('localsend', false, true, true), 'localsend');
  assert.equal(sendTarget('auto', true, true, true), 'phone');
});

test('interface.sendFiles defaults to auto and keeps only known methods', () => {
  assert.equal(configDefaults.interface.sendFiles, 'auto');
  assert.equal(parseDocument('interface', '{}').value.sendFiles, 'auto');
  for (const method of SEND_METHODS)
    assert.equal(parseDocument('interface', JSON.stringify({ ...configDefaults.interface, sendFiles: method })).value.sendFiles, method);
  assert.equal(parseDocument('interface', '{"sendFiles":"bluetooth"}').ok, false);
});

test('pulling the focus band picks minutes in steps, a short move is a press', () => {
  assert.equal(Panel.pullMinutes(0, 150), 0);
  assert.equal(Panel.pullMinutes(Panel.PULL.slack, 150), 0);
  assert.equal(Panel.pullMinutes(7, 150), Panel.PULL.min);
  assert.equal(Panel.pullMinutes(78, 150), 50);
  assert.equal(Panel.pullMinutes(150, 150), Panel.PULL.max);
  assert.equal(Panel.pullMinutes(900, 150), Panel.PULL.max);
  assert.equal(Panel.pullMinutes(40, 0), 0);
  assert.equal(Panel.pullMinutes(40, 150) % Panel.PULL.step, 0);
});

test('the band shows minutes as a share of its length', () => {
  assert.equal(Panel.pullShare(Panel.PULL.min), 0);
  assert.equal(Panel.pullShare(Panel.PULL.max), 1);
  assert.equal(Panel.pullShare(200), 1);
  assert.equal(Panel.pullShare(0), 0);
  assert.equal(Panel.pullShare(NaN), 0);
});

test('cards: content sets the size and the columns end on one line', async () => {
  const { cardLayout, defaultSheet, listHeight, GAP } = await import('../../quickshell/logic/center-panel.mjs');
  const byId = layout => Object.fromEntries(layout.cards.map(card => [card.id, card]));
  // Song text on, empty calendar: two small widgets stand exactly beside the player, nothing stretched,
  // and the empty calendar is a small widget in the row below.
  const { LYRICS_HEIGHT, SMALL_HEIGHT } = await import('../../quickshell/logic/center-panel.mjs');
  const lyrics = cardLayout(defaultSheet(), { 'sound-mix': false }, { lyricsHeight: LYRICS_HEIGHT, listRows: { agenda: 0 } });
  const a = byId(lyrics);
  assert.equal(a.focus.x, a.weather.x);
  assert.equal(a.weather.y + a.weather.height, a.music.y + a.music.height);
  assert.equal(a.focus.height, SMALL_HEIGHT, 'a small widget keeps its one size');
  assert.equal(a.agenda.height, SMALL_HEIGHT);
  assert.equal(a.agenda.width, a.send.width);
  assert.equal(a.stash.width, lyrics.width);
  // No song text: nothing fits beside the player, so the widgets make one row under it.
  const plain = byId(cardLayout(defaultSheet(), { 'sound-mix': false }, { listRows: { agenda: 3 } }));
  assert.equal(plain.agenda.height, plain.music.height);
  assert.equal(plain.focus.y, plain.music.height + GAP);
  // Many events show four rows at most.
  assert.equal(listHeight(10), listHeight(4));
  // Cards never overlap.
  for (const layout of [lyrics, cardLayout(defaultSheet(), {}, { underHeight: 164, listRows: { agenda: 1 } })]) {
    for (const p of layout.cards) for (const q of layout.cards) {
      if (p === q) continue;
      const apart = p.x + p.width <= q.x || q.x + q.width <= p.x || p.y + p.height <= q.y || q.y + q.height <= p.y;
      assert.ok(apart, `${p.id} overlaps ${q.id}`);
    }
  }
});

test('cards: on a sheet that is itself a card, every drawn card stands in from its edge', async () => {
  const { cardLayout, nowSheet, defaultSheet, PLAYER_WIDTH, PLAYER_HEIGHT, LIST_WIDTH, GAP } = await import('../../quickshell/logic/center-panel.mjs');
  const byId = layout => Object.fromEntries(layout.cards.map(card => [card.id, card]));
  // A focus session beside the idle player: as far from the top and the right as the sheet keeps under it.
  const beside = cardLayout(nowSheet(), { 'sound-mix': false, weather: false, send: false, stash: false }, { inset: 12 });
  const a = byId(beside);
  assert.deepEqual([a.music.x, a.music.y, a.music.height], [0, 0, PLAYER_HEIGHT], 'the player lies on the sheet bare');
  assert.deepEqual([a.focus.x, a.focus.y, a.focus.width], [PLAYER_WIDTH + GAP, 12, LIST_WIDTH]);
  assert.equal(beside.width - (a.focus.x + a.focus.width), 12);
  assert.equal(a.focus.y + a.focus.height, PLAYER_HEIGHT);
  // Rows under the player keep the same distance from both sides.
  const rows = cardLayout(defaultSheet(), {}, { inset: 12, underHeight: 164, listRows: { agenda: 0 } });
  for (const card of rows.cards) {
    if (card.id === 'music') continue;
    assert.ok(card.x >= 12 && card.x + card.width <= rows.width - 12, `${card.id} keeps off the sides`);
    assert.ok(card.y >= 12, `${card.id} keeps off the top`);
  }
});

test('cards: without music the list takes the player width', async () => {
  const { cardLayout, defaultSheet, PLAYER_WIDTH } = await import('../../quickshell/logic/center-panel.mjs');
  const layout = cardLayout(defaultSheet(), { music: false, 'sound-mix': false }, { listRows: { agenda: 2 } });
  assert.equal(layout.width, PLAYER_WIDTH);
  assert.equal(layout.cards.find(card => card.id === 'agenda').width, PLAYER_WIDTH);
});

test('cards: with the song text on, no widget is left alone in a row', async () => {
  const { cardLayout, defaultSheet, LYRICS_HEIGHT } = await import('../../quickshell/logic/center-panel.mjs');
  const layout = cardLayout(defaultSheet(), { 'sound-mix': false, send: false }, { lyricsHeight: LYRICS_HEIGHT, listRows: { agenda: 0 } });
  const byId = Object.fromEntries(layout.cards.map(card => [card.id, card]));
  assert.deepEqual([byId.focus.x, byId.weather.x, byId.agenda.x], [byId.focus.x, byId.focus.x, byId.focus.x]);
  assert.equal(byId.music.height, byId.agenda.y + byId.agenda.height, 'the player grows to the side column');
});

test('the panel by default shows what goes on now: no agenda and no Stash shelf', async () => {
  const { cardLayout, nowSheet, normalizeSheet, PLAYER_WIDTH } = await import('../../quickshell/logic/center-panel.mjs');
  assert.deepEqual(normalizeSheet(nowSheet()), nowSheet());
  const idle = cardLayout(nowSheet(), { focus: false, 'sound-mix': false, stash: false }, {});
  assert.deepEqual(idle.cards.map(card => card.id), ['music']);
  assert.equal(idle.cards[0].width, PLAYER_WIDTH);
  // A running focus session is a process: it takes the first place beside the player.
  const focusing = cardLayout(nowSheet(), { focus: true, 'sound-mix': false, stash: false }, {});
  assert.equal(focusing.cards[1].id, 'focus');
  assert.ok(!focusing.cards.some(card => card.id === 'agenda' || card.id === 'stash'));
});

test('the notch lists what runs now, music first, and shows one scene with its actions', async () => {
  const logic = await import('../../quickshell/logic/center-panel.mjs');
  const list = logic.centerProcesses([
    { kind: 'downloads', count: 1 }, { kind: 'focus' }, { kind: 'recording', elapsedSeconds: 4 },
    { kind: 'charging', percent: 50 }, { kind: 'timer', status: 'running' }, { kind: 'file-jobs', count: 2 },
    { kind: 'tool', tool: 'ocr' }]);
  assert.deepEqual(list.map(item => item.kind), ['recording', 'focus', 'timer', 'tool']);
  assert.deepEqual(logic.centerProcesses(null), []);
  assert.equal(logic.opensScene({ kind: 'recording' }), true);
  assert.equal(logic.opensScene({ kind: 'tool-result' }), false);

  const tabs = logic.notchTabs([{ kind: 'downloads', progress: 0.5 }, { kind: 'recording', elapsedSeconds: 9 }], true);
  assert.deepEqual(tabs.map(tab => tab.key), ['music', 'recording', 'downloads']);
  assert.deepEqual(logic.notchTabs([], false), []);
  const light = { visible: true, count: 2, tone: 3, critical: false };
  const lit = logic.notchTabs([{ kind: 'recording', elapsedSeconds: 9 }], true, light);
  assert.deepEqual(lit.map(tab => tab.key), ['music', 'recording', 'important'], 'the light is always the last item');
  assert.equal(lit[2].light, light);
  assert.deepEqual(logic.notchTabs([], false, light).map(tab => tab.key), ['important']);
  assert.deepEqual(logic.notchTabs([], true, { visible: false, count: 0 }).map(tab => tab.key), ['music']);
  assert.equal(logic.notchScene(lit, 'important'), 'important');
  assert.equal(logic.notchScene(tabs, 'downloads'), 'downloads');
  assert.equal(logic.notchScene(tabs, 'timer'), 'music', 'a finished scene falls back to the music');
  assert.equal(logic.notchScene(tabs.slice(1), ''), 'recording');
  assert.equal(logic.notchScene([], ''), 'music');

  // Starters fill the row beside what runs; they step aside while theirs runs; a pressed one opens its scene.
  const all = { focus: true, timer: true, recording: true };
  const idle = logic.withStarters(logic.notchTabs([], true), all);
  assert.deepEqual(idle.map(tab => tab.key), ['music', 'start-focus', 'start-timer', 'start-recording']);
  assert.equal(idle[1].kind, 'start');
  assert.equal(logic.notchScene(idle, ''), 'music', 'a starter is never shown by itself');
  assert.deepEqual(logic.withStarters(logic.notchTabs([{ kind: 'timer', remainingSeconds: 9 }], true), all, { focus: true })
    .map(tab => tab.key), ['music', 'timer', 'start-recording'], 'running things drop their starter');
  assert.deepEqual(logic.withStarters(logic.notchTabs([{ kind: 'recording' }, { kind: 'downloads' }], true, light), all)
    .map(tab => tab.key), ['music', 'recording', 'downloads', 'important'], 'the row stays at four items, the light last');
  assert.deepEqual(logic.withStarters(logic.notchTabs([], true, light), all).map(tab => tab.key),
    ['music', 'start-focus', 'start-timer', 'important']);
  assert.deepEqual(logic.withStarters(logic.notchTabs([], true), { timer: true }).map(tab => tab.key), ['music', 'start-timer'],
    'only what this shell can start');
  assert.deepEqual(logic.withStarters([], all), [], 'nothing runs, nothing to offer');

  const rec = logic.sceneView({ kind: 'recording', elapsedSeconds: 754, source: 'screen', audio: 'both' }, { stopRecording: true });
  assert.equal(rec.hero, '12:34');
  assert.equal(rec.title, 'Recording the screen');
  assert.equal(rec.detail, 'With the system sound and the microphone');
  assert.equal(rec.wave, true);
  assert.equal(logic.sceneView({ kind: 'recording', elapsedSeconds: 1, source: 'game', audio: 'none' }).wave, false);
  assert.deepEqual(rec.actions.map(action => [action.id, action.tone]), [['stop-recording', 'danger']]);
  const download = logic.sceneView({ kind: 'downloads', count: 1, title: 'Cyberpunk 2077', art: '/c.jpg', progress: 0.624 }, {});
  assert.equal(download.hero, '62%');
  assert.equal(download.progress, 0.624);
  assert.equal(download.title, 'Cyberpunk 2077');
  assert.equal(download.art, '/c.jpg');
  assert.deepEqual(download.actions, []);
  assert.deepEqual(logic.sceneView({ kind: 'downloads', count: 1, title: 'X', progress: 0.1 }, { steam: true }).actions.map(a => a.id), ['open-steam-downloads']);
  const timer = logic.sceneView({ kind: 'timer', status: 'paused', remainingSeconds: 300, totalSeconds: 600 }, { timer: true });
  assert.equal(timer.progress, 0.5);
  assert.equal(timer.layout, 'band');
  assert.deepEqual(timer.actions.map(action => action.id), ['timer-resume', 'timer-reset']);
  const game = logic.sceneView({ kind: 'game', elapsedSeconds: 3725 }, { replay: true, resume: true });
  assert.equal(game.hero, '01:02:05');
  assert.deepEqual(game.actions.map(action => action.tone), ['primary', '']);
  assert.equal(game.layout, 'centre');
  assert.equal(game.actions[0].label, 'Save last 30 s');
  assert.equal(logic.sceneView({ kind: 'charging' }), null);
  assert.equal(logic.nowSheet().band.includes('now'), false);
});

test('a focus session is a row item with its own band, not a card beside the player', async () => {
  const Panel = await import('../../quickshell/logic/center-panel.mjs');
  const focus = { kind: 'focus', remainingSeconds: 1498, totalSeconds: 1500 };
  const tabs = Panel.notchTabs([focus], true, null);
  assert.deepEqual(tabs.map(tab => tab.key), ['music', 'focus']);
  const row = Panel.withStarters(tabs, { focus: true, timer: true, recording: true }, { focus: true });
  assert.ok(!row.some(tab => tab.key === 'start-focus'), 'no starter while the session runs');
  const view = Panel.sceneView(focus, { focus: true });
  assert.equal(view.layout, 'band');
  assert.equal(view.hero, '24:58');
  assert.deepEqual(view.actions.map(action => action.id), ['end-focus']);
  assert.equal(Panel.sceneView({ kind: 'focus-break', remainingSeconds: 60, totalSeconds: 300 }, { focus: true }).actions[0].label, 'End break');
});

test('a starter in the row opens its scene with a Start button instead of starting at once', async () => {
  const Panel = await import('../../quickshell/logic/center-panel.mjs');
  const row = Panel.withStarters(Panel.notchTabs([], true, null), { focus: true, timer: true, recording: true }, {});
  assert.deepEqual(row.map(tab => tab.key), ['music', 'start-focus', 'start-timer', 'start-recording']);
  assert.equal(Panel.notchScene(row, ''), 'music', 'a starter is never shown by itself');
  assert.equal(Panel.notchScene(row, 'start-timer'), 'start-timer');
  const timer = Panel.sceneView(Object.assign({}, row[2].activity, { totalSeconds: 600 }), { timer: true });
  assert.equal(timer.title, 'Timer');
  assert.equal(timer.hero, '10:00');
  assert.deepEqual(timer.actions.map(action => action.id), ['start-timer']);
  assert.equal(timer.layout, 'band');
  assert.equal(Panel.sceneView(Object.assign({}, row[1].activity, { totalSeconds: 1500 }), { focus: true }).layout, 'band',
    'focus is set on its band too');
  const record = Panel.sceneView(row[3].activity, { recording: true });
  assert.deepEqual(record.actions.map(action => action.id), ['start-recording']);
});

test('the island makes room ahead of the card and the row follows it', () => {
  assert.equal(Panel.notchLead(0, 480), 0);
  assert.equal(Panel.notchLead(480 / Panel.NOTCH_LEAD, 480), 1);
  assert.equal(Panel.notchLead(480, 480), 1);
  assert.equal(Panel.notchLead(10, 0), 1);
  assert.ok(Panel.notchLead(100, 480) > 0.4 && Panel.notchLead(100, 480) < 0.5);
  assert.equal(Panel.rowFace(0.5), 0);
  assert.equal(Panel.rowFace(0.75), 0.5);
  assert.equal(Panel.rowFace(1), 1);
  assert.equal(Panel.rowShare(0, 400), 0);
  assert.equal(Panel.rowShare(160, 400), 0);
  assert.ok(Math.abs(Panel.rowShare(240, 400) - 0.5) < 1e-9);
  assert.equal(Panel.rowShare(400, 400), 1);
});

test('the row shows on the bar only as wide as the island has made room', () => {
  assert.equal(Panel.barReveal(1, 440, 18, 575), -1);
  assert.equal(Panel.barReveal(0.5, 0, 18, 575), -1);
  assert.equal(Panel.barReveal(0, 240, 18, 575), 204);
  assert.equal(Panel.barReveal(0.5, 20, 18, 575), 0);
  assert.equal(Panel.barReveal(0.9, 900, 18, 575), 575);
});

test('the Soon glance counts omitted rows and opens the first omitted occurrence day', () => {
  const now=new Date(2026,11,21,8,0);
  const rows=Array.from({length:7},(_,i)=>({title:'Entry '+i,allDay:false,
    start:new Date(2026,11,21+i,9,0).toISOString(),end:new Date(2026,11,21+i,10,0).toISOString()}));
  for (const n of [0,3,4,7]) {
    const page=Panel.agendaPreview(rows.slice(0,n),now,'soon');
    assert.deepEqual([page.rows.length,page.total,page.hidden],[Math.min(4,n),n,Math.max(0,n-4)]);
    assert.equal(page.targetDay,n>4?'2026-12-25':'');
  }
  assert.equal(Panel.agendaPreview(rows,now,'today').total,1);
});
