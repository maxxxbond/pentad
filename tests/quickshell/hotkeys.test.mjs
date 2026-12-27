import test from 'node:test';
import assert from 'node:assert/strict';
import {
  ACTIONS, GROUPS, allActions, toolActions, toolActionId, canonical, hyprKeys, bindCombo, parseHotkeys,
  effectiveKeys, withKey, withSafeKey, describe, ownerOf, conflictFor, safeConflictFor, plan, commands, MOUSE_BUTTONS,
} from '../../quickshell/logic/hotkeys.mjs';
import { parseDocument } from '../../quickshell/logic/config.mjs';

const bind = (modmask, key, dispatcher, arg, description = '', extra = {}) =>
  Object.assign({ modmask, key, keycode: 0, dispatcher, arg, description, submap: '', mouse: false, release: false }, extra);
const find = id => ACTIONS.find(item => item.id === id);

test('every action has a known group, a unique id and a valid default', () => {
  const ids = new Set();
  for (const item of ACTIONS) {
    assert.ok(GROUPS.some(group => group.id === item.group), item.id);
    assert.ok(!ids.has(item.id), item.id);
    ids.add(item.id);
    assert.ok(item.defaultKeys === '' || canonical(item.defaultKeys) === item.defaultKeys, item.id + ' ' + item.defaultKeys);
  }
  const defaults = ACTIONS.filter(item => item.defaultKeys).map(item => item.defaultKeys);
  assert.equal(new Set(defaults).size, defaults.length, 'two actions share a default');
});

test('combinations have one spelling and map to Hyprland keysyms', () => {
  assert.equal(canonical('Shift+Super+s'), 'Super+Shift+S');
  assert.equal(canonical('Super+Shift+?'), 'Super+Shift+/');
  assert.equal(canonical('Print'), 'Print');
  assert.equal(canonical('S'), '');
  assert.equal(canonical('Super+Super+S'), '');
  assert.equal(canonical('Hyper+S'), '');
  assert.deepEqual(hyprKeys('Super+.'), { mods: ['SUPER'], key: 'period' });
  assert.deepEqual(hyprKeys('Alt+PageUp'), { mods: ['ALT'], key: 'Page_Up' });
  assert.equal(hyprKeys('nonsense'), null);
});

test('binds read back as combinations, and odd binds are skipped', () => {
  assert.equal(bindCombo(bind(64, 'Space', 'global', 'pentad:search')), 'Super+Space');
  assert.equal(bindCombo(bind(65, 'slash', 'exec', 'x')), 'Super+Shift+/');
  assert.equal(bindCombo(bind(8, 'code:49', 'global', 'x')), 'Alt+`');
  assert.equal(bindCombo(bind(64, 'q', 'exec', 'kitty')), 'Super+Q');
  assert.equal(bindCombo(bind(64, 'SUPER_L', 'global', 'pentad:search-release')), '');
  assert.equal(bindCombo(bind(64, 'mouse:272', 'movewindow', '')), '');
  assert.equal(bindCombo(bind(64, 'R', 'exec', 'x', '', { submap: 'resize' })), '');
  assert.equal(bindCombo(bind(66, 'S', 'exec', 'x')), '', 'Caps in the mask');
});

test('a mouse button is a key of its own, with or without a modifier', () => {
  assert.equal(canonical('Mouse4'), 'Mouse4');
  assert.equal(canonical('super+mouse5'), 'Super+Mouse5');
  for (const value of ['Mouse1', 'Mouse2', 'Mouse9', 'Mouse', 'Mouse44']) assert.equal(canonical(value), '', value);
  assert.deepEqual(hyprKeys('Mouse3'), { mods: [], key: 'mouse:274' });
  assert.deepEqual(hyprKeys('Super+Mouse5'), { mods: ['SUPER'], key: 'mouse:276' });
  assert.equal(bindCombo(bind(0, 'mouse:275', 'global', 'pentad:ring-button')), 'Mouse4');
  assert.equal(bindCombo(bind(64, 'mouse:276', 'exec', 'x')), 'Super+Mouse5');
  // The main buttons, and a drag bind on any button, are never read as a key.
  assert.equal(bindCombo(bind(64, 'mouse:273', 'resizewindow', '')), '');
  assert.equal(bindCombo(bind(0, 'mouse:275', 'movewindow', '', '', { mouse: true })), '');
  assert.deepEqual(MOUSE_BUTTONS, ['Mouse3', 'Mouse4', 'Mouse5', 'Mouse6', 'Mouse7', 'Mouse8']);
  assert.equal(parseHotkeys({ keys: { 'ring-button': 'mouse4' } }).keys['ring-button'], 'Mouse4');
});

test('the ring has a key and a mouse button, and the shelf a key', () => {
  assert.equal(find('ring').defaultKeys, 'Super+`');
  assert.equal(find('ring-button').defaultKeys, '');
  assert.equal(find('ring-button').pointer, true);
  assert.ok(!find('ring').pointer);
  assert.equal(find('shelf').defaultKeys, 'Super+Shift+B');
  const effective = effectiveKeys(ACTIONS, { keys: { 'ring-button': 'Mouse4' } }, {});
  assert.ok(plan(ACTIONS, effective, [], false).lines.includes('keyword bindd ,mouse:275,Pentad: Ring on a mouse button,global,pentad:ring-button'));
  assert.ok(plan(ACTIONS, effective, [], true).lines.some(line => line.startsWith('hl.bind("mouse:275", hl.dsp.global("pentad:ring-button")')));
  // Once bound, nothing is bound again.
  const bound = [bind(0, 'mouse:275', 'global', 'pentad:ring-button', 'Pentad: Ring on a mouse button')];
  assert.ok(!plan(ACTIONS, effective, bound, false).lines.some(line => line.includes('ring-button')));
});

test('the document keeps choices and offs, and rejects junk', () => {
  const parsed = parseHotkeys({ schemaVersion: 1, keys: { stash: 'super+z', dnd: '', 'tool-json': 'Super+Alt+J' } });
  assert.deepEqual(parsed.keys, { stash: 'Super+Z', dnd: '', 'tool-json': 'Super+Alt+J' });
  for (const value of [[], { keys: [] }, { keys: { stash: 'Z' } }, { keys: { 'Bad Id': 'Super+Z' } },
    { schemaVersion: 2 }, { keys: { stash: 'S"); os.execute("x' } }])
    assert.throws(() => parseHotkeys(value));
  assert.deepEqual(parseDocument('hotkeys', '{}'), { ok: true, value: { schemaVersion: 1, keys: {} } });
  assert.equal(parseDocument('hotkeys', '{"keys":{"stash":"Z"}}').ok, false);
});

test('effective keys: choice, older screenshot setting, then default', () => {
  const doc = withKey(withKey({ keys: {} }, 'stash', 'Super+Z'), 'dnd', '');
  const effective = effectiveKeys(ACTIONS, doc, { screenshots: { globalKeys: { edit: 'Super+Shift+E', copy: '' } } });
  assert.deepEqual(effective.stash, { combo: 'Super+Z', explicit: true });
  assert.deepEqual(effective.dnd, { combo: '', explicit: true });
  assert.deepEqual(effective['screenshot-edit'], { combo: 'Super+Shift+E', explicit: false });
  assert.deepEqual(effective['screenshot-copy'], { combo: '', explicit: false });
  assert.deepEqual(effective.search, { combo: 'Super+Space', explicit: false });
  assert.deepEqual(withKey(doc, 'stash', null).keys, { dnd: '' });
});

test('tools get stable ids, and optional features only when present', () => {
  assert.equal(toolActionId('pentad.json'), 'tool-json');
  assert.equal(toolActionId('org.example.My Tool'), 'tool-org.example.my-tool');
  const tools = toolActions([{ manifest: { id: 'pentad.json', name: 'JSON' } }, { manifest: { id: 'pentad.json', name: 'dup' } }, {}]);
  assert.deepEqual(tools.map(item => [item.id, item.tool, item.group]), [['tool-json', 'pentad.json', 'tools']]);
  assert.equal(allActions([], {}).some(item => item.id === 'layout-edit'), false);
  assert.equal(allActions([], { layoutEdit: true }).some(item => item.id === 'layout-edit'), true);
});

test('our binds are recognised by argument or by description', () => {
  assert.equal(ownerOf(bind(64, 'Space', 'global', 'pentad:search'), ACTIONS), 'search');
  assert.equal(ownerOf(bind(64, 'Space', 'HL.Dispatcher(global)', '12', describe(find('search'))), ACTIONS), 'search');
  assert.equal(ownerOf(bind(64, 'Space', 'HL.Dispatcher(global)', '12', 'Pentad: Search apps'), ACTIONS), '',
    'the bare-Super release bind keeps its own description');
  assert.equal(ownerOf(bind(64, 'Space', 'exec', 'rofi'), ACTIONS), '');
});

test('conflicts name the other Pentad action or the Hyprland bind', () => {
  const effective = effectiveKeys(ACTIONS, { keys: {} }, {});
  const binds = [bind(64, 'Q', 'exec', 'kitty', 'Launch: Terminal')];
  assert.deepEqual(conflictFor('stash', 'Super+Space', ACTIONS, effective, binds), { kind: 'pentad', id: 'search', label: 'Search apps and files' });
  assert.deepEqual(conflictFor('stash', 'Super+Q', ACTIONS, effective, binds), { kind: 'hyprland', label: 'Launch: Terminal' });
  assert.equal(conflictFor('stash', 'Super+K', ACTIONS, effective, binds), null);
});

test('plan: defaults take free keys, never a key the user bound elsewhere', () => {
  const actions = [find('search'), find('stash'), find('lock'), find('window-next')];
  const effective = effectiveKeys(actions, { keys: {} }, {});
  const binds = [
    bind(64, 'Space', 'HL.Dispatcher(global)', '3', ''),
    bind(64, 'Space', 'global', 'pentad:search'),
    bind(64, 'L', 'exec', 'hyprlock', 'Lock'),
  ];
  const result = plan(actions, effective, binds, true);
  assert.equal(result.status.search.state, 'bound');
  assert.equal(result.status.stash.state, 'bound');
  assert.deepEqual(result.status.lock, { state: 'taken', combo: 'Super+L', label: 'Lock' });
  assert.equal(result.status['window-next'].state, 'fixed');
  assert.deepEqual(result.lines, ['hl.bind("SUPER + B", hl.dsp.global("pentad:stash"), { description = "Pentad: Stash" })']);
});

test('plan: a chosen key moves the bind and takes the key over', () => {
  const actions = [find('search'), find('lock')];
  const doc = withKey(withKey({ keys: {} }, 'search', 'Super+K'), 'lock', 'Super+L');
  const binds = [bind(64, 'Space', 'global', 'pentad:search'), bind(64, 'L', 'exec', 'hyprlock')];
  const result = plan(actions, effectiveKeys(actions, doc, {}), binds, false);
  assert.deepEqual(result.lines, [
    'keyword unbind SUPER,Space',
    'keyword bindd SUPER,K,Pentad: Search apps and files,global,pentad:search',
    'keyword unbind SUPER,L',
    'keyword bindd SUPER,L,Pentad: Lock screen,global,pentad:lock',
  ]);
  assert.equal(result.status.lock.label, 'exec hyprlock');
  assert.deepEqual(commands(result.lines, false)[0].slice(0, 2), ['hyprctl', '--batch']);
  assert.deepEqual(commands([], true), []);
});

test('plan: a key turned off is unbound, a second action on one key is refused', () => {
  const actions = [find('search'), find('stash'), find('tools')];
  const doc = withKey(withKey({ keys: {} }, 'search', ''), 'tools', 'Super+B');
  const binds = [bind(64, 'Space', 'global', 'pentad:search')];
  const result = plan(actions, effectiveKeys(actions, doc, {}), binds, true);
  assert.equal(result.status.search.state, 'off');
  assert.equal(result.status.tools.state, 'bound');
  assert.deepEqual(result.status.stash, { state: 'duplicate', combo: 'Super+B', label: 'Tools panel' });
  assert.deepEqual(result.lines, ['hl.unbind("SUPER + Space")', 'hl.unbind("SUPER+Space")',
    'hl.bind("SUPER + B", hl.dsp.global("pentad:tools"), { description = "Pentad: Tools panel" })']);
  // Applying it and reading the binds back needs nothing more.
  const after = [bind(64, 'B', 'HL.Dispatcher(global)', '9', 'Pentad: Tools panel')];
  assert.deepEqual(plan(actions, effectiveKeys(actions, doc, {}), after, true).lines, []);
});

test('Lua unbinds every spelling, since Hyprland matches the text literally', () => {
  const actions = [find('stash')];
  const doc = withKey({ keys: {} }, 'stash', 'Super+Ctrl+S');
  const binds = [bind(68, 's', 'exec', 'scratchpad')];
  const lines = plan(actions, effectiveKeys(actions, doc, {}), binds, true).lines;
  for (const spelling of ['SUPER + CTRL + S', 'CTRL + SUPER + S', 'CTRL+SUPER+S', 'SUPER + CTRL + s', 'CTRL+SUPER+s'])
    assert.ok(lines.includes(`hl.unbind("${spelling}")`), spelling);
  assert.equal(lines[lines.length - 1], 'hl.bind("SUPER + CTRL + S", hl.dsp.global("pentad:stash"), { description = "Pentad: Stash" })');
});

 test('safe conflict repair checks live and configured owners; does not take their keys on reload', () => {
  const actions=ACTIONS, id='screenshot-edit', chosen='Super+U';
  const old=bind(65,'S','HL.Dispatcher(exec_cmd)','12','Flameshot');
  const terminal=bind(64,'K','exec','kitty','Terminal');
  const doc={schemaVersion:1,keys:{}};
  const current=effectiveKeys(actions,doc,{});
  assert.equal(safeConflictFor(id,'Super+K',actions,current,[old,terminal]).kind,'hyprland');
  assert.equal(safeConflictFor(id,'Super+Space',actions,current,[old]).kind,'pentad');
  assert.equal(safeConflictFor(id,chosen,actions,current,[old,terminal]),null);
  const saved=withSafeKey(doc,id,chosen);
  assert.deepEqual(parseHotkeys(saved),saved);
  const effective=effectiveKeys(actions,saved,{});
  const pending=plan(actions,effective,[old,terminal],false);
  assert.equal(pending.status[id].state,'pending');
  assert.ok(pending.lines.includes('keyword bindd SUPER,U,Pentad: Region and editor,global,pentad:screenshot-edit'));
  assert.ok(!pending.lines.some(line=>line.includes('unbind SUPER SHIFT,S')));
  const acknowledged=bind(64,'U','global','pentad:'+id);
  assert.equal(plan(actions,effective,[old,terminal,acknowledged],false).status[id].state,'bound');
  const foreign=bind(64,'U','exec','other');
  const conflicted=plan(actions,effective,[old,foreign,acknowledged],false);
  assert.equal(conflicted.status[id].state,'taken');
  assert.ok(!conflicted.lines.some(line=>line.includes('unbind SUPER,U')));
  assert.ok(!conflicted.lines.some(line=>line.includes('global,pentad:'+id)));
  for(const clear of [withSafeKey(saved,id,''),withSafeKey(saved,id,null)]) {
    assert.deepEqual(parseHotkeys(clear),clear);
    const value=plan(actions,effectiveKeys(actions,clear,{}),[old,foreign,acknowledged],false);
    assert.ok(!value.lines.some(line=>line.includes('unbind SUPER,U')));
  }
});
