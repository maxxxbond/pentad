import test from 'node:test';
import assert from 'node:assert/strict';
import { LIST_WIDTH, PLAYER_WIDTH, HALF_WIDTH, LIST_HEIGHT, PLAYER_HEIGHT, BAND_HEIGHT, SHELF_HEIGHT,
  defaultSheet, normalizeSheet, sheetLayout }
  from '../../quickshell/logic/center-panel.mjs';
import * as Panel from '../../quickshell/logic/center-panel.mjs';
import { weatherSettings, sendTarget, SEND_METHODS } from '../../quickshell/logic/center-panel.mjs';
import { defaults as configDefaults, parseDocument } from '../../quickshell/logic/config.mjs';

// A full sheet for the layout engine: a list beside the player and every small widget. The island's
// menu itself no longer shows the agenda or focus (see defaultSheet), but the engine still lays out lists.
const full = { left: [], right: ['agenda'], band: ['focus', 'weather', 'send'], under: ['sound-mix'] };
const all = { left: ['agenda'], right: [], band: ['focus', 'weather', 'send'], under: ['sound-mix'] };

test('a full sheet is the player beside the agenda, a band of three and the shelf', () => {
  const sheet = sheetLayout(full, null, { lyrics: true });
  assert.deepEqual(sheet.regions.map(region => [region.id, region.x, region.width]), [['music', 0, PLAYER_WIDTH], ['agenda', PLAYER_WIDTH, LIST_WIDTH]]);
  assert.equal(sheet.width, PLAYER_WIDTH + LIST_WIDTH);
  assert.equal(sheet.height, LIST_HEIGHT + BAND_HEIGHT + SHELF_HEIGHT);
  assert.equal(sheet.under.kind, 'lyrics');
  assert.deepEqual(sheet.band.cells.map(cell => [cell.id, cell.x, cell.width]),
    [['focus', 0, HALF_WIDTH], ['weather', HALF_WIDTH, HALF_WIDTH], ['send', PLAYER_WIDTH, LIST_WIDTH]]);
});

test('the default sheet shows what is happening now: no agenda, no focus', () => {
  assert.deepEqual(defaultSheet(), { left: [], right: [], band: ['weather', 'send'], under: ['sound-mix'] });
  const sheet = sheetLayout(defaultSheet(), null, { lyrics: true });
  assert.deepEqual(sheet.regions.map(region => region.id), ['music']);
  assert.ok(sheet.band.cells.every(cell => cell.id !== 'focus' && cell.id !== 'agenda'));
  const cards = Panel.cardLayout(defaultSheet(), { 'sound-mix': false }, {}).cards.map(card => card.id);
  assert.ok(cards.indexOf('agenda') < 0 && cards.indexOf('focus') < 0);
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
  const noPlayer = sheetLayout(full, { music: false }, { lyrics: true });
  assert.deepEqual(noPlayer.regions.map(region => region.id), ['agenda']);
  // Alone, the list takes the player's width, so the band keeps two cells instead of folding.
  assert.equal(noPlayer.width, PLAYER_WIDTH);
  assert.equal(noPlayer.under.kind, 'none');
  assert.deepEqual(noPlayer.band.cells.map(cell => cell.id), ['focus', '']);
  assert.deepEqual(noPlayer.band.cells[1].lines, ['weather', 'send']);
  assert.equal(noPlayer.regions[0].height, LIST_HEIGHT);
  const quiet = sheetLayout(full, { music: false, weather: false }, { listsEmpty: true });
  assert.deepEqual(quiet.band.cells.map(cell => [cell.id, cell.x, cell.width]), [['focus', 0, HALF_WIDTH], ['send', HALF_WIDTH, HALF_WIDTH]]);
  assert.equal(quiet.regions[0].height, Panel.LIST_SHORT);
  // With no room for the player's width the lone list keeps its own.
  assert.equal(sheetLayout(full, { music: false }, { maxWidth: 300 }).width, LIST_WIDTH);
  const bare = sheetLayout(full, { agenda: false, focus: false, weather: false, send: false, 'sound-mix': false }, {});
  assert.equal(bare.width, PLAYER_WIDTH);
  assert.equal(bare.height, PLAYER_HEIGHT + SHELF_HEIGHT);
  assert.equal(bare.band.height, 0);
  const nothing = sheetLayout(full, { music: false, agenda: false, focus: false, weather: false, send: false }, {});
  assert.equal(nothing.width, PLAYER_WIDTH);
  assert.equal(nothing.height, SHELF_HEIGHT);
  assert.equal(sheetLayout(full, { music: false, agenda: false, focus: false, weather: false, send: false, stash: false }, {}).width, 0);
});

test('fewer widgets than cells: the last one takes the rest; more: the extra fold into lines', () => {
  const two = sheetLayout(full, { send: false, music: false }, {});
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

test('the weather card reads the first enabled weather widget', () => {
  const doc = { widgets: [{ moduleId: 'pentad.weather', enabled: false, settings: { city: 'Off' } },
    { moduleId: 'pentad.clock', settings: {} }, { moduleId: 'pentad.weather', settings: { city: 'Berlin' } }] };
  assert.deepEqual(weatherSettings(doc), { city: 'Berlin' });
  assert.equal(weatherSettings({ widgets: [] }), null);
  assert.equal(weatherSettings(null), null);
});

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
});

test('interface.sendFiles defaults to auto and keeps only known methods', () => {
  assert.equal(configDefaults.interface.sendFiles, 'auto');
  assert.equal(parseDocument('interface', '{}').value.sendFiles, 'auto');
  for (const method of SEND_METHODS)
    assert.equal(parseDocument('interface', JSON.stringify({ ...configDefaults.interface, sendFiles: method })).value.sendFiles, method);
  assert.equal(parseDocument('interface', '{"sendFiles":"bluetooth"}').ok, false);
});

test('cards: content sets the size and the columns end on one line', async () => {
  const { cardLayout, defaultSheet, listHeight, GAP } = await import('../../quickshell/logic/center-panel.mjs');
  const byId = layout => Object.fromEntries(layout.cards.map(card => [card.id, card]));
  // Song text on, empty calendar: two small widgets stand exactly beside the player, nothing stretched,
  // and the empty calendar is a small widget in the row below.
  const { LYRICS_HEIGHT, SMALL_HEIGHT } = await import('../../quickshell/logic/center-panel.mjs');
  const lyrics = cardLayout(full, { 'sound-mix': false }, { lyricsHeight: LYRICS_HEIGHT, listRows: { agenda: 0 } });
  const a = byId(lyrics);
  assert.equal(a.focus.x, a.weather.x);
  assert.equal(a.weather.y + a.weather.height, a.music.y + a.music.height);
  assert.equal(a.focus.height, SMALL_HEIGHT, 'a small widget keeps its one size');
  assert.equal(a.agenda.height, SMALL_HEIGHT);
  assert.equal(a.agenda.width, a.send.width);
  assert.equal(a.stash.width, lyrics.width);
  // No song text: nothing fits beside the player, so the widgets make one row under it.
  const plain = byId(cardLayout(full, { 'sound-mix': false }, { listRows: { agenda: 3 } }));
  assert.equal(plain.agenda.height, plain.music.height);
  assert.equal(plain.focus.y, plain.music.height + GAP);
  // Many events show four rows at most.
  assert.equal(listHeight(10), listHeight(4));
  // Cards never overlap.
  for (const layout of [lyrics, cardLayout(full, {}, { underHeight: 164, listRows: { agenda: 1 } })]) {
    for (const p of layout.cards) for (const q of layout.cards) {
      if (p === q) continue;
      const apart = p.x + p.width <= q.x || q.x + q.width <= p.x || p.y + p.height <= q.y || q.y + q.height <= p.y;
      assert.ok(apart, `${p.id} overlaps ${q.id}`);
    }
  }
});

test('cards: without music the list takes the player width', async () => {
  const { cardLayout, defaultSheet, PLAYER_WIDTH } = await import('../../quickshell/logic/center-panel.mjs');
  const layout = cardLayout(full, { music: false, 'sound-mix': false }, { listRows: { agenda: 2 } });
  assert.equal(layout.width, PLAYER_WIDTH);
  assert.equal(layout.cards.find(card => card.id === 'agenda').width, PLAYER_WIDTH);
});

test('cards: with the song text on, no widget is left alone in a row', async () => {
  const { cardLayout, defaultSheet, LYRICS_HEIGHT } = await import('../../quickshell/logic/center-panel.mjs');
  const layout = cardLayout(full, { 'sound-mix': false, send: false }, { lyricsHeight: LYRICS_HEIGHT, listRows: { agenda: 0 } });
  const byId = Object.fromEntries(layout.cards.map(card => [card.id, card]));
  assert.deepEqual([byId.focus.x, byId.weather.x, byId.agenda.x], [byId.focus.x, byId.focus.x, byId.focus.x]);
  assert.equal(byId.music.height, byId.agenda.y + byId.agenda.height, 'the player grows to the side column');
});
