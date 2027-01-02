import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
import * as Ring from '../../quickshell/logic/ring.mjs';
import * as Drops from '../../quickshell/logic/ring-drop.mjs';
import * as DropLogic from '../../quickshell/logic/drag-drop.mjs';
import * as Tools from '../../quickshell/logic/tool-catalog.mjs';
import * as Shelf from '../../quickshell/logic/shelf.mjs';
import { allActions } from '../../quickshell/logic/hotkeys.mjs';
import { chipItems } from '../../quickshell/logic/drag-chip.mjs';

const tool = (id, type) => ({ manifest: { id, name: id, allowedSlots: ['sidebar-left'],
  tool: { accepts: [type], maxItems: 5, multiple: true, maxBytes: 1000000 } } });
const entries = [tool('pentad.images', 'image/*'), tool('pentad.pdf', 'application/pdf'), tool('example.photo', 'image/*')];
const actions = allActions(entries);
const uri = 'file:///tmp/one%20photo.png';
const image = chipItems([uri]);
const slots = Drops.dropSlots(Ring.DEFAULT_SLOTS, actions, entries, image, true, []);
const piece = slots.find(item => item?.preset?.actionId === 'image.convert');

test('Ring shares Tools suggestions and filters incompatible extensions and non-drop actions', () => {
  assert.ok(piece.hint.source.startsWith('Release to '));
  assert.equal(piece.toolId, 'pentad.images');
  assert.equal(slots[4].stash, true);
  assert.ok(slots.some(item => item?.toolId === 'example.photo'));
  assert.ok(!slots.some(item => item?.toolId === 'pentad.pdf'));
  assert.ok(!slots.some(item => item?.kind === 'action'));
  assert.equal(Ring.describe(piece, actions).label, piece.preset.label);
  const unknown = Drops.dropSlots([], actions, entries, [], false, []);
  assert.deepEqual(unknown.filter(Boolean).map(item => item.toolId), ['']);
});

test('configured groups keep compatible tools and drops require a visible sector', () => {
  const group = { kind: 'group', items: [{ kind: 'command', command: 'ignored' },
    { kind: 'action', id: 'tool-example.photo' }, { kind: 'action', id: 'tool-pdf' }] };
  const grouped = Drops.dropSlots([group], actions, entries, image, true, []);
  const at = (x, y) => Drops.dropTarget(Ring.pick(x, y, grouped, 0), grouped, x, y);
  assert.equal(at(42, -142), null);
  assert.equal(at(0, -148).toolId, 'example.photo');
  for (const y of [0, -75, -195]) assert.equal(at(0, y), null);
  assert.equal(Drops.dropTarget({ slot: 4, sub: -1 }, slots, 0, 76).stash, true);
  assert.equal(Drops.dropTarget({ slot: 4, sub: -1 }, slots, 0, 320), null);
});

test('release validates the real offer and binds the preset to the receiving output', () => {
  const offer = { ok: true, mime: 'text/uri-list', value: uri };
  assert.deepEqual(Drops.toolInput(offer, piece, 'A'), {
    outputId: 'A', targetId: 'pentad.images', preset: piece.preset, uris: [uri] });
  for (const value of ['', 'file://remote/private', 'javascript:alert(1)'])
    assert.equal(Drops.toolInput({ ...offer, value }, piece, 'A'), null);
  assert.equal(Drops.toolInput(offer, piece, ''), null);
  assert.equal(Drops.toolInput(offer, slots[4], 'A'), null);
});

test('RingWindow suppresses shortcut release during a drag, enqueues once and rechecks the recipient', () => {
  const source = readFileSync(new URL('../../quickshell/shell/RingWindow.qml', import.meta.url), 'utf8');
  const workspace = {};
  const catalog = { images: entries[0] };
  const calls = [];
  const window = { dropMode: true, ring: { writable: true }, outputId: 'A', dragItems: image,
    services: { toolWorkspace: workspace, plugins: { catalog }, popups: { open: (...args) => calls.push(args) },
      shelf: { ready: true, writable: true, addUris: uris => calls.push(uris) },
      phone: { active: true, primary: { id: 'new' }, share() { assert.fail(); } } } };
  const context = vm.createContext({ window, Ring, Tools, DropLogic, Drops, Shelf, Qt: { CopyAction: 1 } });
  for (const match of source.matchAll(/^    function (\w+)\(([^\n]*)\) \{(.*?)^    \}/gms))
    window[match[1]] = vm.runInContext(`(function(${match[2]}) {${match[3]}})`, context);
  const event = { formats: ['text/uri-list'], supportedActions: 1, getDataAsString: () => uri };
  window.letGo();
  assert.equal(window.receiveDrop(event, piece), true);
  assert.equal(window.receiveDrop(event, piece), false);
  assert.deepEqual(calls, [['left', 'A']]);
  assert.equal(workspace.picked.targetId, 'pentad.images');
  workspace.picked = null;
  delete catalog.images;
  assert.equal(window.receiveDrop(event, piece), false);
  assert.equal(window.receiveDrop(event, { send: 'send-phone', device: 'old' }), false);
  assert.equal(window.receiveDrop(event, slots[4]), true);
  assert.deepEqual(calls[1], [uri]);
  window.ring.writable = false;
  assert.equal(window.receiveDrop(event, slots[4]), false);
});

test('only the destination sidebar consumes the offer and preserves the quick action', () => {
  const source = readFileSync(new URL('../../quickshell/features/sidebar/SidebarView.qml', import.meta.url), 'utf8');
  const body = source.match(/^    function consumePicked\(\) \{(.*?)^    \}/ms)[1];
  const calls = [];
  const input = { outputId: 'B', uris: [uri], targetId: piece.toolId, preset: piece.preset };
  const root = { outputId: 'A', toolState: { picked: input }, cancelFileRead() {}, loadUris: (...args) => calls.push(args) };
  const consume = vm.runInNewContext(`(function() {${body}})`, { root });
  consume();
  assert.equal(root.toolState.picked, input);
  root.outputId = 'B';
  consume();
  consume();
  assert.equal(root.toolState.picked, null);
  assert.deepEqual(calls, [[[uri], piece.toolId, piece.preset]]);
});

test('Tools fans out to compatible tools while the centre of its piece still opens the catalog', () => {
  const index = slots.findIndex(item => item?.drop?.toolId === '');
  assert.ok(index >= 0);
  const parent = slots[index];
  assert.equal(Ring.describe(parent, actions).label, 'Tools');
  assert.deepEqual(parent.items.map(item => item.toolId), ['pentad.images', 'example.photo']);
  const angle = Ring.slotAngle(index);
  const x = 76 * Math.cos(angle), y = 76 * Math.sin(angle);
  const choice = Ring.pick(x, y, slots, -1);
  assert.equal(choice.group, index);
  assert.equal(Drops.dropTarget(choice, slots, x, y).toolId, '');
  assert.equal(Ring.chosen(choice, slots), null);
  const back = Ring.pick(0, 0, slots, index);
  assert.equal(back.group, -1);
  assert.equal(Drops.dropTarget(back, slots, 0, 0), null);
});

test('pinned Images keeps its direction and accepts either the file or an outer preset', () => {
  const pinned = Drops.dropSlots([{ kind: 'action', id: 'tool-images' }], actions, entries, image, true, []);
  const first = Ring.pick(0, -76, pinned, -1);
  const target = Drops.dropTarget(first, pinned, 0, -76);
  assert.equal(target.toolId, 'pentad.images');
  assert.equal(target.preset, undefined);
  const fan = pinned[0].items;
  assert.ok(fan.length <= Ring.MAX_GROUP);
  assert.ok(fan.some(item => item.preset.actionId === 'image.resize'));
  const webp = fan.findIndex(item => item.preset.options.format === 'webp');
  assert.ok(webp >= 0);
  const angle = Ring.subAngle(0, webp, fan.length);
  const x = 148 * Math.cos(angle), y = 148 * Math.sin(angle);
  const outer = Ring.pick(x, y, pinned, first.group);
  const selected = Drops.dropTarget(outer, pinned, x, y);
  assert.equal(selected.preset.options.format, 'webp');
  assert.equal(selected.toolId, target.toolId);
  assert.equal(Drops.dropTarget(Ring.pick(0, -115, pinned, 0), pinned, 0, -115), null);
});

test('scaled window coordinates keep the drop hit gate aligned with the visible sectors', () => {
  const source=readFileSync(new URL('../../quickshell/shell/RingWindow.qml',import.meta.url),'utf8');
  const group={kind:'group',items:[{kind:'action',id:'tool-example.photo'}]};
  const grouped=Drops.dropSlots([group],actions,entries,image,true,[]);
  for(const [w,h] of [[1920,1080],[320,200],[360,800],[800,320]]) {
    const geometryScale=Ring.geometryScaleFor(w,h);
    const centre=Ring.centreFor(w/2,h/2,w,h,geometryScale);
    const window={width:w,height:h,geometryScale,centre,origin:centre,placed:true,armed:true,
      dropMode:true,interacted:false,choice:{slot:0,sub:-1,group:0},slots:grouped};
    const context=vm.createContext({window,Ring,Drops,Qt:{point:(x,y)=>({x,y})}});
    for(const match of source.matchAll(/^    function (\w+)\(([^\n]*)\) \{(.*?)^    \}/gms))
      window[match[1]]=vm.runInContext(`(function(${match[2]}) {${match[3]}})`,context);
    for(const [x,y] of [[0,-148],[42,-142],[0,0],[0,-75],[0,-195],[0,-115],[0,-175],[0,-177]]) {
      window.choice={slot:0,sub:-1,group:0};
      const expected=Drops.dropTarget(Ring.pick(x,y,grouped,0),grouped,x,y);
      const result=window.targetAt({x:centre.x+x*geometryScale,y:centre.y+y*geometryScale});
      assert.equal(result,expected,JSON.stringify({w,h,x,y,geometryScale}));
    }
  }
});

test('pointer and drop movement publish only distinct final choices, retaining exact hit testing', () => {
  const source = readFileSync(new URL('../../quickshell/shell/RingWindow.qml', import.meta.url), 'utf8');
  const none = { slot: -1, sub: -1, group: -1 };
  const drop = { kind: 'drop', toolId: 'pentad.images' };
  const fixtureSlots = [drop, null, { kind: 'group', drop, items: [drop, { kind: 'drop', toolId: 'pentad.pdf' }] },
    null, { kind: 'drop', stash: true }, null, null, null];
  for (const [w,h] of [[1920,1080], [320,200], [360,800], [800,320]]) {
    const geometryScale = Ring.geometryScaleFor(w,h);
    const centre = Ring.centreFor(w/2,h/2,w,h,geometryScale);
    for (const isDrop of [false,true]) {
      let choice = none, publications = 0;
      const window = { width:w, height:h, centre, origin:centre, geometryScale, placed:true, armed:true,
        interacted:false, dropMode:isDrop, slots:fixtureSlots, fired:null,
        get choice() { return choice; }, set choice(value) { publications++; choice=value; } };
      const context = vm.createContext({ window, Ring, Drops, Qt:{ point:(x,y)=>({x,y}) } });
      for (const match of source.matchAll(/^    function (\w+)\(([^\n]*)\) \{(.*?)^    \}/gms))
        window[match[1]] = vm.runInContext(`(function(${match[2]}) {${match[3]}})`,context);
      let expected=none, expectedPublications=0;
      const coordinates = [[0,0],[0,-75],[1,-74],[-1,-77],[0,-130],[0,-129],[0,-310],[0,-75],
        [76,0],[148,-20],[148,20],[176,0],[230,0],[0,0],[0,76],[0,77],[0,320],[0,321],
        [0,0],[0,0],[-100,0]];
      // Repeat sectors, cross boundaries, open/close groups, move outside a drop target,
      // and return to it. Calculate against the unchanged owner and actual hit gate.
      for (let repeat=0;repeat<40;repeat++) for (const [dx,dy] of coordinates) {
        const x=centre.x+dx*geometryScale,y=centre.y+dy*geometryScale;
        let next=Ring.pick((x-centre.x)/geometryScale,(y-centre.y)/geometryScale,fixtureSlots,expected.group);
        const hit=isDrop?Drops.dropTarget(next,fixtureSlots,(x-centre.x)/geometryScale,(y-centre.y)/geometryScale):null;
        if(isDrop&&!hit&&next.group<0) next=none;
        if(next.slot!==expected.slot||next.sub!==expected.sub||next.group!==expected.group) expectedPublications++;
        expected=next;
        if(isDrop) assert.equal(window.targetAt({x,y}),hit);
        else window.point(x,y);
        assert.deepEqual(JSON.parse(JSON.stringify(window.choice)),expected);
      }
      assert.equal(publications,expectedPublications,`${w}x${h} ${isDrop?'drop':'pointer'}`);
      const saved=window.choice;
      window.fired={slot:0,sub:-1};
      if(!isDrop) { window.point(centre.x,centre.y-75*geometryScale);assert.equal(window.choice,saved); }
    }
  }
});
