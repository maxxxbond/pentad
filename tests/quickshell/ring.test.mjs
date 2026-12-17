import test from 'node:test';
import assert from 'node:assert/strict';
import {
  SLOTS, MAX_GROUP, GEOMETRY, ICONS, DEFAULT_SLOTS, defaults, parseRing, slotsOf, withSlot, withChild, blank, complete,
  ringActions, describe, slotAngle, subAngle, slotPath, subPath, pick, placeAt, chosen, centreFor, labelPlace, sendKeys,
} from '../../quickshell/logic/ring.mjs';
import { ACTIONS } from '../../quickshell/logic/hotkeys.mjs';
import { parseDocument } from '../../quickshell/logic/config.mjs';

const at = (angle, radius) => [radius * Math.cos(angle), radius * Math.sin(angle)];

test('the ring Pentad ships holds only actions the registry has, and never itself', () => {
  const ids = ACTIONS.map(item => item.id);
  const allowed = ringActions(ACTIONS).map(item => item.id);
  assert.equal(DEFAULT_SLOTS.length, SLOTS);
  for (const slot of DEFAULT_SLOTS)
    for (const item of slot.kind === 'group' ? slot.items : [slot]) {
      assert.ok(ids.includes(item.id), item.id);
      assert.ok(allowed.includes(item.id), item.id);
    }
  for (const id of ['ring', 'ring-button', 'window-next', 'application-previous']) assert.ok(!allowed.includes(id), id);
  assert.deepEqual(parseRing(defaults), { schemaVersion: 1, slots: slotsOf(defaults) });
});

test('the document keeps eight places and rejects junk', () => {
  assert.deepEqual(parseDocument('ring', '{}'), { ok: true, value: parseRing({}) });
  assert.equal(slotsOf(parseRing({})).length, SLOTS);
  const doc = parseRing({ slots: [{ kind: 'app', id: 'org.gnome.Nautilus.desktop' }, null,
    { kind: 'command', command: 'kitty -e htop', label: 'Top', icon: 'code' }, { kind: 'keys', combo: 'ctrl+shift+t', label: '' }] });
  assert.equal(doc.slots.length, SLOTS);
  assert.equal(doc.slots[1], null);
  assert.equal(doc.slots[3].combo, 'Ctrl+Shift+T');
  assert.equal(doc.slots[7], null);
  for (const value of [[], { schemaVersion: 2 }, { slots: {} }, { slots: new Array(9).fill(null) },
    { slots: [{ kind: 'spell' }] }, { slots: [{ kind: 'action', id: 'Bad Id' }] }, { slots: [{ kind: 'app', id: '../x' }] },
    { slots: [{ kind: 'keys', combo: 'T' }] }, { slots: [{ kind: 'command', command: 'x'.repeat(5000), label: '' }] },
    { slots: [{ kind: 'group', label: 'A', items: [{ kind: 'group', label: 'B', items: [] }] }] },
    { slots: [{ kind: 'group', label: 'A', items: new Array(MAX_GROUP + 1).fill({ kind: 'action', id: 'search' }) }] }])
    assert.throws(() => parseRing(value), JSON.stringify(value).slice(0, 60));
  assert.equal(parseDocument('ring', '{"slots":[{"kind":"spell"}]}').ok, false);
  assert.equal(parseRing({ slots: [{ kind: 'command', command: 'x', label: '', icon: 'nope' }] }).slots[0].icon, undefined);
});

test('the editor replaces a place, a piece of a group, and knows a draft', () => {
  const doc = withSlot(defaults, 0, { kind: 'app', id: 'firefox.desktop' });
  assert.deepEqual(doc.slots[0], { kind: 'app', id: 'firefox.desktop' });
  assert.equal(withSlot(doc, 0, null).slots[0], null);
  assert.throws(() => withSlot(doc, 0, { kind: 'app', id: '' }));
  const group = blank('group');
  const one = withChild(group, 0, { kind: 'action', id: 'search' });
  assert.equal(one.items.length, 1);
  assert.equal(withChild(one, 0, { kind: 'action', id: 'dnd' }).items[0].id, 'dnd');
  assert.equal(withChild(one, 0, null).items.length, 0);
  let full = group;
  for (let i = 0; i < MAX_GROUP + 2; i++) full = withChild(full, full.items.length, { kind: 'action', id: 'search' });
  assert.equal(full.items.length, MAX_GROUP);
  assert.equal(group.items.length, 0, 'the group given is not changed');
  assert.equal(complete(blank('app')), false);
  assert.equal(complete({ kind: 'app', id: 'firefox.desktop' }), true);
  assert.equal(complete(blank('command')), true);
  assert.equal(complete(null), true);
  assert.equal(complete(Object.assign(blank('group'), { items: [blank('app')] })), false);
  for (const kind of ['action', 'command', 'keys', 'group']) assert.doesNotThrow(() => withSlot(defaults, 1, blank(kind)), kind);
});

test('a piece is named and drawn from what it runs', () => {
  assert.deepEqual(describe({ kind: 'action', id: 'search' }, ACTIONS).ready, true);
  assert.equal(describe({ kind: 'action', id: 'gone' }, ACTIONS).ready, false);
  assert.equal(describe({ kind: 'command', command: 'kitty', label: '' }, ACTIONS).label, 'kitty');
  assert.equal(describe({ kind: 'command', command: 'kitty', label: 'Terminal', icon: 'bolt' }, ACTIONS).icon, ICONS.bolt);
  assert.equal(describe({ kind: 'keys', combo: 'Ctrl+Shift+T', label: '' }, ACTIONS).label, 'Ctrl + Shift + T');
  assert.equal(describe({ kind: 'keys', combo: '', label: '' }, ACTIONS).ready, false);
  assert.equal(describe({ kind: 'group', label: '', icon: 'apps', items: [] }, ACTIONS).ready, false);
  assert.equal(describe(null, ACTIONS).label, '');
  for (const slot of DEFAULT_SLOTS) assert.notEqual(describe(slot, ACTIONS).icon, '');
});

test('only the direction picks a place; the middle picks nothing', () => {
  const slots = slotsOf(defaults);
  assert.deepEqual(pick(3, -4, slots, -1), { slot: -1, sub: -1, group: -1 });
  for (let i = 0; i < SLOTS; i++) {
    for (const radius of [GEOMETRY.dead + 2, GEOMETRY.iconRadius, GEOMETRY.outer]) {
      const [dx, dy] = at(slotAngle(i), radius);
      assert.equal(pick(dx, dy, slots, -1).slot, i, i + ' at ' + radius);
      assert.equal(placeAt(dx, dy), i);
    }
  }
  // Far past the ring a plain piece is still chosen: no need to stop on it.
  assert.equal(pick(...at(slotAngle(0), 600), slots, -1).slot, 0);
  const empty = slots.slice();
  empty[2] = null;
  assert.equal(pick(...at(slotAngle(2), 80), empty, -1).slot, -1);
  assert.equal(placeAt(...at(slotAngle(2), 80)), 2, 'the editor picks an empty place too');
  assert.equal(placeAt(1, 1), -1);
});

test('a group opens on its place and keeps the pointer on its second ring', () => {
  const slots = slotsOf(defaults);
  const g = slots.findIndex(item => item && item.kind === 'group');
  const count = slots[g].items.length;
  assert.deepEqual(pick(...at(slotAngle(g), GEOMETRY.iconRadius), slots, -1), { slot: g, sub: -1, group: g });
  assert.equal(chosen({ slot: g, sub: -1, group: g }, slots), null, 'a group itself runs nothing');
  for (let i = 0; i < count; i++) {
    const picked = pick(...at(subAngle(g, i, count), GEOMETRY.subIconRadius), slots, g);
    assert.deepEqual(picked, { slot: g, sub: i, group: g });
    assert.equal(chosen(picked, slots), slots[g].items[i]);
  }
  // The fan is wider than the group's own place: its ends lie over the neighbours' directions.
  assert.ok(Math.abs(subAngle(g, 0, count) - slotAngle(g)) > Math.PI / SLOTS);
  // Back inside the first ring the neighbour is chosen and the group closes.
  const next = (g + 1) % SLOTS;
  assert.equal(pick(...at(slotAngle(next), GEOMETRY.iconRadius), slots, g).slot, next);
  // Far outside the fan nothing of the group is chosen, and it stays open.
  assert.deepEqual(pick(...at(slotAngle(g) + Math.PI, GEOMETRY.subIconRadius), slots, g), { slot: g, sub: -1, group: g });
  assert.equal(chosen({ slot: 0, sub: -1, group: -1 }, slots), slots[0]);
  assert.equal(chosen({ slot: -1, sub: -1, group: -1 }, slots), null);
});

test('pieces are closed paths, and the ring stays on the screen', () => {
  for (let i = 0; i < SLOTS; i++) assert.match(slotPath(i), /^M [-\d. ]+.* Z$/);
  assert.match(subPath(1, 0, 5), /^M [-\d. ]+.* Z$/);
  assert.notEqual(slotPath(0), slotPath(1));
  const reach = GEOMETRY.subOuter;
  assert.deepEqual(centreFor(960, 540, 1920, 1080), { x: 960, y: 540 });
  for (const [x, y] of [[0, 0], [1919, 0], [0, 1079], [1919, 1079], [5, 500]]) {
    const centre = centreFor(x, y, 1920, 1080);
    assert.ok(centre.x >= reach && centre.x <= 1920 - reach && centre.y >= reach && centre.y <= 1080 - reach, x + ',' + y);
  }
  // A screen smaller than the ring: the middle.
  assert.deepEqual(centreFor(10, 10, 300, 200), { x: 150, y: 100 });
  assert.equal(labelPlace(slotAngle(0), GEOMETRY.outer).side, 'above');
  assert.equal(labelPlace(slotAngle(2), GEOMETRY.outer).side, 'right');
  assert.equal(labelPlace(slotAngle(4), GEOMETRY.outer).side, 'below');
  assert.equal(labelPlace(slotAngle(6), GEOMETRY.outer).side, 'left');
});

test('keys to press become modifiers and a key code', () => {
  assert.deepEqual(sendKeys('Ctrl+Shift+T'), { mods: 'CTRL SHIFT', key: 'code:28' });
  assert.deepEqual(sendKeys('Alt+F4'), { mods: 'ALT', key: 'code:70' });
  assert.equal(sendKeys(''), null);
  assert.equal(sendKeys('Mouse4'), null);
  assert.equal(sendKeys('Super+NoSuchKey'), null);
});
