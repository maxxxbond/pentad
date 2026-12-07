import test from 'node:test';
import assert from 'node:assert/strict';
import { CELL, GAP, defaultLayout, normalizeLayout, packBand, panelLayout }
  from '../../quickshell/logic/center-panel.mjs';

const box = (layout, id) => layout.cards.find(card => card.id === id);

test('the default panel is four bands of three rows: the player beside the Stash', () => {
  const panel = panelLayout(defaultLayout(), null, 2000);
  assert.equal(panel.columns, 9);
  assert.equal(panel.rows, 3);
  assert.equal(panel.width, 9 * CELL + 8 * GAP);
  assert.equal(panel.height, 3 * CELL + 2 * GAP);
  assert.deepEqual(box(panel, 'stash'), { id: 'stash', size: 'XL', column: 5, row: 0, x: 5 * (CELL + GAP), y: 0,
    width: 2 * CELL + GAP, height: 3 * CELL + 2 * GAP });
  assert.deepEqual([box(panel, 'music').column, box(panel, 'music').row, box(panel, 'music').size], [2, 0, 'XXL']);
  assert.deepEqual([box(panel, 'music').width, box(panel, 'music').height], [3 * CELL + 2 * GAP, 3 * CELL + 2 * GAP]);
  assert.deepEqual([box(panel, 'focus').column, box(panel, 'focus').row], [0, 0]);
  assert.deepEqual([box(panel, 'send').column, box(panel, 'send').row], [1, 0]);
  assert.deepEqual([box(panel, 'sound-mix').column, box(panel, 'sound-mix').row], [0, 1]);
  assert.deepEqual([box(panel, 'calendar').column, box(panel, 'calendar').row], [7, 0]);
  assert.deepEqual([box(panel, 'weather').column, box(panel, 'event').column], [7, 8]);
});

test('every card sits on whole cells and no two overlap', () => {
  const panel = panelLayout(defaultLayout(), null, 2000);
  const taken = new Set();
  for (const card of panel.cards) {
    assert.equal(card.x % (CELL + GAP), 0);
    assert.equal(card.y % (CELL + GAP), 0);
    const w = (card.width + GAP) / (CELL + GAP);
    const h = (card.height + GAP) / (CELL + GAP);
    for (let c = 0; c < w; c++) for (let r = 0; r < h; r++) {
      const key = (card.column + c) + ':' + (card.row + r);
      assert.equal(taken.has(key), false, key + ' is taken twice');
      taken.add(key);
    }
  }
});

test('a card with nothing to show gives its cells to the cards below it', () => {
  const panel = panelLayout(defaultLayout(), { music: false }, 2000);
  assert.equal(box(panel, 'music'), undefined);
  assert.deepEqual([box(panel, 'focus').row, box(panel, 'send').row, box(panel, 'sound-mix').row], [0, 0, 1]);
  assert.equal(panel.rows, 3);
});

test('a band left empty is gone and the panel narrows by a whole band', () => {
  const panel = panelLayout(defaultLayout(), { music: false, focus: false, send: false, 'sound-mix': false }, 2000);
  assert.equal(panel.columns, 4);
  assert.equal(box(panel, 'stash').column, 0);
});

test('a narrow screen drops the outermost bands first, the Stash always stays', () => {
  const layout = { left: [[{ id: 'sound-mix' }], [{ id: 'focus' }]], right: [[{ id: 'calendar' }]] };
  const wide = panelLayout(layout, null, 5000);
  assert.equal(wide.columns, 8);
  const narrow = panelLayout(layout, null, 6 * CELL + 5 * GAP);
  assert.equal(narrow.columns, 6);
  assert.equal(box(narrow, 'focus'), undefined);
  assert.ok(box(narrow, 'sound-mix') && box(narrow, 'calendar'));
  // The player's band is three cells wide and counts as such.
  const player = panelLayout({ left: [[{ id: 'music' }]], right: [[{ id: 'calendar' }]] }, null, 6 * CELL + 5 * GAP);
  assert.deepEqual(player.cards.map(card => card.id).sort(), ['calendar', 'stash']);
  const tiny = panelLayout(layout, null, 300);
  assert.equal(tiny.columns, 2);
  assert.deepEqual(tiny.cards.map(card => card.id), ['stash']);
});

test('small cards pair up; a wide card after a lone small one starts a new row', () => {
  const band = packBand([{ id: 'focus', size: 'S' }, { id: 'music', size: 'M' }, { id: 'send', size: 'S' }]);
  assert.deepEqual(band.cards.map(card => [card.id, card.column, card.row]), [['focus', 0, 0], ['music', 0, 1], ['send', 0, 2]]);
  assert.equal(band.rows, 3);
});

test('stored layouts are cleaned: unknown cards, repeats, the Stash and bad sizes', () => {
  const clean = normalizeLayout({ left: [[{ id: 'focus', size: 'XL' }, { id: 'focus' }, { id: 'stash' }, { id: 'nope' }, 7], []],
    right: 'x' });
  assert.deepEqual(clean, { left: [[{ id: 'focus', size: 'S' }]], right: [] });
  assert.deepEqual(normalizeLayout(null), defaultLayout());
  assert.deepEqual(normalizeLayout({}), defaultLayout());
});

test('rows grow past the Stash when a band is taller', () => {
  const layout = { left: [[{ id: 'calendar' }, { id: 'sound-mix' }, { id: 'focus' }]], right: [] };
  const panel = panelLayout(layout, null, 2000);
  assert.equal(panel.rows, 4);
  assert.equal(panel.height, 4 * CELL + 3 * GAP);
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

import { resize, eventWhen } from '../../quickshell/logic/center-panel.mjs';

test('a card grows only to a size it allows', () => {
  const grown = resize(null, { 'sound-mix': 'L', focus: 'XL' });
  assert.equal(grown.left[1].find(card => card.id === 'sound-mix').size, 'L');
  assert.equal(grown.left[1].find(card => card.id === 'focus').size, 'S');
  const panel = panelLayout(grown, null, 2000);
  assert.equal(box(panel, 'sound-mix').height, 2 * CELL + GAP);
});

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
});

test('interface.sendFiles defaults to auto and keeps only known methods', () => {
  assert.equal(configDefaults.interface.sendFiles, 'auto');
  assert.equal(parseDocument('interface', '{}').value.sendFiles, 'auto');
  for (const method of SEND_METHODS)
    assert.equal(parseDocument('interface', JSON.stringify({ ...configDefaults.interface, sendFiles: method })).value.sendFiles, method);
  assert.equal(parseDocument('interface', '{"sendFiles":"bluetooth"}').ok, false);
});
