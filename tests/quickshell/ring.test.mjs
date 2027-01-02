import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
import * as Ring from '../../quickshell/logic/ring.mjs';
import {
  SLOTS, MAX_GROUP, GEOMETRY, ICONS, DEFAULT_SLOTS, defaults, parseRing, slotsOf, withSlot, withChild, blank, complete,
  ringActions, describe, slotAngle, subAngle, slotPath, subPath, pick, placeAt, chosen, centreFor, cursorOnScreen, placementFor, labelPlace, sendKeys,
} from '../../quickshell/logic/ring.mjs';
import { ACTIONS } from '../../quickshell/logic/hotkeys.mjs';
import { parseDocument } from '../../quickshell/logic/config.mjs';

const at = (angle, radius) => [radius * Math.cos(angle), radius * Math.sin(angle)];

test('cursor replies use the target screen logical geometry, before the layer is configured', () => {
  for (const screen of [
    { x: 0, y: 0, width: 1920, height: 1080 },
    { x: -2560, y: -200, width: 2560, height: 1440 },
    // 3840x2160 at scale 2, and a rotated 2560x1440 output at scale 1.25.
    { x: 1920, y: 0, width: 1920, height: 1080, scale: 2 },
    { x: 3840, y: -400, width: 1152, height: 2048, scale: 1.25, transform: 1 },
  ]) {
    assert.deepEqual(cursorOnScreen({ x: screen.x + 900, y: screen.y + 700 }, screen), { x: 900, y: 700 });
    assert.deepEqual(cursorOnScreen({ x: screen.x, y: screen.y }, screen), { x: 0, y: 0 });
    for (const [x, y] of [[-1, 100], [100, -1], [screen.width, 100], [100, screen.height]])
      assert.equal(cursorOnScreen({ x: screen.x + x, y: screen.y + y }, screen), null);
  }
  assert.equal(cursorOnScreen({ x: NaN, y: 0 }, { x: 0, y: 0, width: 1920, height: 1080 }), null);
  assert.equal(cursorOnScreen({ x: 0, y: 0 }, null), null);
});

test('a late layer resize corrects placement until the person starts using the ring', () => {
  const origin = { x: 450, y: 450 };
  assert.deepEqual(placementFor(origin, 500, 500, false), { centre: { x: 316, y: 316 }, armed: false });
  assert.deepEqual(placementFor(origin, 1920, 500, false), { centre: { x: 450, y: 316 }, armed: false });
  assert.deepEqual(placementFor(origin, 1920, 1080, false), { centre: origin, armed: true });
  assert.equal(placementFor(origin, 1920, 1080, true), null);
  assert.equal(placementFor(null, 1920, 1080, false), null);
  assert.equal(placementFor(origin, 0, 1080, false), null);
});

test('RingWindow handles delayed width and height changes and freezes after pointer or keyboard use', () => {
  const source = readFileSync(new URL('../../quickshell/shell/RingWindow.qml', import.meta.url), 'utf8');
  function fixture() {
    const window = { width: 500, height: 500, placed: false, interacted: false, fired: null, geometryScale: 1,
      slots: DEFAULT_SLOTS, choice: { slot: -1, sub: -1, group: -1 }, ring: { held: true, actions: ACTIONS, sendsKeys: true } };
    const context = vm.createContext({ window, Ring, Qt: { point: (x, y) => ({ x, y }) }, placeFallback: { stop() {} } });
    for (const match of source.matchAll(/^    function (\w+)\(([^\n]*)\) \{(.*?)^    \}/gms)) {
      window[match[1]] = vm.runInContext(`(function(${match[2]}) {${match[3]}})`, context);
      context[match[1]] = window[match[1]];
    }
    const pressed = source.match(/onPressed: function \(mouse\) \{(.*?)^        \}/ms);
    window.press = vm.runInContext(`(function(mouse) {${pressed ? pressed[1] : ''}})`, context);
    function resize(dimension, value) {
      window[dimension] = value;
      const handler = source.match(new RegExp(`on${dimension[0].toUpperCase() + dimension.slice(1)}Changed: ([^\\n]+)`));
      if (handler) vm.runInContext(handler[1], context, { timeout: 1000 });
    }
    return { window, resize };
  }
  for (const use of [window => window.point(460, 450), window => window.press({ x: 450, y: 450 }),
    window => window.step(1), window => window.enter()]) {
    const { window, resize } = fixture();
    window.place(450, 450);
    assert.deepEqual(window.centre, { x: 316, y: 316 });
    resize('width', 1920);
    resize('height', 1080);
    assert.deepEqual(window.centre, { x: 450, y: 450 });
    use(window);
    resize('width', 500);
    resize('height', 500);
    assert.deepEqual(window.centre, { x: 450, y: 450 });
  }
  const { window, resize } = fixture();
  window.step(1); // A key can beat the socket reply and the fallback timer too.
  assert.equal(window.placed, true);
  assert.deepEqual(window.centre, { x: 250, y: 250 });
  resize('width', 1920);
  window.place(900, 600);
  assert.deepEqual(window.centre, { x: 250, y: 250 });
  // A tiny configure fits the ring first, expands on the real configure
  // until input arrives, then keeps both geometry scale and centre frozen.
  const small=fixture();
  small.resize('width',320);small.resize('height',200);
  small.window.place(310,190);
  const fitted=small.window.geometryScale;
  assert.ok(fitted<1);
  small.resize('width',960);small.resize('height',540);
  assert.equal(small.window.geometryScale,1);
  small.resize('width',320);small.resize('height',200);
  assert.equal(small.window.geometryScale,fitted);
  const centre=small.window.centre;
  small.window.step(1);
  small.resize('width',960);small.resize('height',540);
  assert.equal(small.window.geometryScale,fitted);
  assert.deepEqual(small.window.centre,centre);
});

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

test('Ring interaction snapshot is pinned and the Shell uses the owner exports', async () => {
    const { createHash } = await import('node:crypto');
    const owner = await import('../../quickshell/logic/vendor/ring-interaction-v1.mjs');
    const host = await import('../../quickshell/logic/ring.mjs');
    const pin = JSON.parse(readFileSync(new URL('../../quickshell/logic/vendor/ring-interaction-v1.json', import.meta.url), 'utf8'));
    const bytes = readFileSync(new URL('../../quickshell/logic/vendor/ring-interaction-v1.mjs', import.meta.url));
    assert.equal(pin.owner, 'maxxxbond/pentad-ring');
    assert.equal(pin.sourcePath, 'shell/logic/interaction-v1.mjs');
    assert.match(pin.sourceCommit, /^[0-9a-f]{40}$/);
    assert.equal(createHash('sha256').update(bytes).digest('hex'), pin.sha256);
    for (const name of ['SLOTS','MAX_GROUP','GEOMETRY','slotAngle','subAngle','piecePath','slotPath','subPath','rimPath','pick','placeAt','chosen','centreFor','geometryScaleFor','labelPlace','keyboardBack'])
        assert.equal(host[name], owner[name], name);
});

test('shared Ring keyboard traversal respects Shell action and compositor readiness', async () => {
    const host = await import('../../quickshell/logic/ring.mjs');
    const actions = [{id:'search', label:'Search', group:'desktop'}, {id:'tools',label:'Tools',group:'tools'}];
    const slots = host.parseRing({slots:[
        {kind:'action',id:'missing'},
        {kind:'keys',combo:'Ctrl+C'},
        {kind:'command',command:''},
        {kind:'group',items:[{kind:'action',id:'missing'},{kind:'action',id:'tools'}]},
        {kind:'action',id:'search'}
    ]}).slots;
    const none={slot:-1,sub:-1,group:-1};
    const group={slot:3,sub:-1,group:3};
    assert.deepEqual(host.keyboardStep(none,slots,1,actions,false),group);
    assert.deepEqual(host.keyboardStep(none,slots,1,actions,true),{slot:1,sub:-1,group:-1});
    const child=host.keyboardEnterGroup(group,slots,actions,false);
    assert.deepEqual(child,{slot:3,sub:1,group:3});
    assert.deepEqual(host.keyboardBack(child,slots),group);
    assert.deepEqual(host.keyboardStep(group,slots,1,actions,false),{slot:4,sub:-1,group:-1});
    assert.equal(host.keyboardReady(slots[0],actions,false),false);
    assert.equal(host.keyboardReady(slots[1],actions,false),false);
    assert.equal(host.keyboardReady(slots[4],actions,false),true);
});

test('pinned Ring label layout stays inside the logical viewport', async () => {
    const owner = await import('../../quickshell/logic/vendor/ring-interaction-v1.mjs');
    const viewport = { x: -0.75, y: 0.25, width: 800, height: 360 };
    for (const centre of [{ x: 184, y: 180 }, { x: 616, y: 180 }]) {
        for (let i = 0; i < 8; i++) {
            const place = owner.labelPlace(owner.slotAngle(i), owner.GEOMETRY.subOuter);
            const label = owner.labelLayout(centre, place, owner.GEOMETRY.subOuter, 700, 32, viewport);
            assert.ok(label.width <= 360);
            assert.ok(label.x >= viewport.x + 4 && label.y >= viewport.y + 4);
            assert.ok(label.x + label.width <= viewport.x + viewport.width - 4);
            assert.ok(label.y + label.height <= viewport.y + viewport.height - 4);
        }
    }
});

test('narrow Settings preview edits the visually scaled main and child pieces', async () => {
    const Geometry = await import('../../quickshell/logic/vendor/ring-interaction-v1.mjs');
    const source=readFileSync(new URL('../../quickshell/features/settings/SettingsRing.qml',import.meta.url),'utf8');
    const body=source.match(/onClicked: mouse => \{\n\s*const dx = \(mouse.x - width \/ 2\)(.*?)^                \}/ms);
    assert.ok(body);
    const root={slots:[{kind:'group',items:[{kind:'action',id:'search'},{kind:'action',id:'tools'}]}],selected:0};
    const editor={child:-1};
    const width=220,height=376;
    const preview={geometryScale:Geometry.geometryScaleFor(width,height),openGroup:0};
    const context=vm.createContext({root,editor,width,height,preview,Geometry});
    const click=vm.runInContext('(function(mouse){const dx = (mouse.x - width / 2)'+body[1]+'})',context);
    const angle=Geometry.subAngle(0,1,2),scale=preview.geometryScale;
    click({x:width/2+148*scale*Math.cos(angle),y:height/2+148*scale*Math.sin(angle)});
    assert.equal(editor.child,1);
    click({x:width/2+76*scale,y:height/2});
    assert.equal(root.selected,2);
    assert.equal(editor.child,-1);
});
