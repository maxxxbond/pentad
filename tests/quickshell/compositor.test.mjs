import test from 'node:test';
import assert from 'node:assert/strict';
import {
  KINDS, detectKind, detectKindWith, capabilities, addressForId, idForAddress, workspaceNumber,
  createDesktopModel, rowsSignature,
} from '../../quickshell/logic/compositor.mjs';
import * as Niri from '../../quickshell/logic/compositor-niri.mjs';
import * as Sway from '../../quickshell/logic/compositor-sway.mjs';
import * as Mango from '../../quickshell/logic/compositor-mango.mjs';
import * as Binds from '../../quickshell/logic/compositor-binds.mjs';
import { ACTIONS, parseHotkeys, effectiveKeys } from '../../quickshell/logic/hotkeys.mjs';

test('the session environment names the compositor', () => {
  assert.equal(detectKind({ HYPRLAND_INSTANCE_SIGNATURE: 'abc' }), 'hyprland');
  assert.equal(detectKind({ NIRI_SOCKET: '/run/niri.sock' }), 'niri');
  assert.equal(detectKind({ SWAYSOCK: '/run/sway.sock' }), 'sway');
  assert.equal(detectKind({ MANGO_INSTANCE_SIGNATURE: 'x' }), 'mango');
  assert.equal(detectKind({ XDG_CURRENT_DESKTOP: 'Unity:mango' }), 'mango');
  assert.equal(detectKind({}), 'unknown');
  assert.equal(detectKind(null), 'unknown');
  // A nested test compositor leaves the outer socket set; the override says which one is meant.
  assert.equal(detectKind({ SWAYSOCK: '/a', NIRI_SOCKET: '/b', PENTAD_COMPOSITOR: 'sway' }), 'sway');
  assert.equal(detectKind({ SWAYSOCK: '/a', PENTAD_COMPOSITOR: 'windows' }), 'sway');
  assert.equal(detectKindWith(name => (name === 'NIRI_SOCKET' ? '/b' : null)), 'niri');
});

test('only Hyprland keeps the Hyprland-only abilities', () => {
  const hyprland = capabilities('hyprland');
  for (const name of ['globalShortcuts', 'focusGrab', 'runtimeConfig', 'windowCapture', 'placement'])
    assert.equal(hyprland[name], true, name);
  for (const kind of KINDS.filter(item => item !== 'hyprland')) {
    const other = capabilities(kind);
    assert.equal(other.desktop, true, kind);
    for (const name of ['globalShortcuts', 'focusGrab', 'runtimeConfig', 'windowCapture', 'placement'])
      assert.equal(other[name], false, kind + ' ' + name);
  }
  assert.equal(capabilities('niri').dynamicWorkspaces, true);
  assert.equal(capabilities('sway').dynamicWorkspaces, false);
  assert.equal(capabilities('unknown').desktop, false);
});

test('window ids travel as the hex addresses the shell already uses', () => {
  assert.equal(addressForId(12), '0xc');
  assert.equal(idForAddress('0xc'), 12);
  assert.equal(idForAddress('nonsense'), -1);
  assert.equal(workspaceNumber(0, 3), 3);
  assert.equal(workspaceNumber(1, 2), 102);
});

const niriEvents = [
  '{"WorkspacesChanged":{"workspaces":[{"id":1,"idx":1,"name":null,"output":"DP-1","is_urgent":false,"is_active":true,"is_focused":true,"active_window_id":2},{"id":2,"idx":2,"name":null,"output":"DP-1","is_urgent":false,"is_active":false,"is_focused":false,"active_window_id":null}]}}',
  '{"WindowsChanged":{"windows":[]}}',
  '{"KeyboardLayoutsChanged":{"keyboard_layouts":{"names":["English (US)","German"],"current_idx":0}}}',
  '{"WindowOpenedOrChanged":{"window":{"id":2,"title":"Terminal one","app_id":"foot","pid":1635,"workspace_id":1,"is_focused":true,"is_floating":false,"is_urgent":false,"layout":{"pos_in_scrolling_layout":[1,1],"tile_size":[936.0,1048.0],"window_size":[936,1048],"tile_pos_in_workspace_view":null,"window_offset_in_tile":[0.0,0.0]},"focus_timestamp":{"secs":310,"nanos":514607994}}}}',
  '{"WindowOpenedOrChanged":{"window":{"id":3,"title":"Web","app_id":"browser","pid":1648,"workspace_id":1,"is_focused":true,"is_floating":false,"is_urgent":false,"layout":{"pos_in_scrolling_layout":[2,1],"tile_size":[936.0,1048.0],"window_size":[936,1048],"tile_pos_in_workspace_view":null,"window_offset_in_tile":[0.0,0.0]},"focus_timestamp":{"secs":312,"nanos":14591023}}}}',
  '{"WindowFocusChanged":{"id":3}}',
];
const niriOutputs = '{"DP-1":{"name":"DP-1","make":"a","model":"b","serial":null,"physical_size":null,"modes":[],"current_mode":0,"vrr_supported":false,"vrr_enabled":false,"logical":{"x":0,"y":0,"width":1920,"height":1080,"scale":1.0,"transform":"Normal"}}}';

function niriState(lines) {
  let state = Niri.initialState();
  for (const line of lines) state = Niri.reduce(state, line).state;
  state.outputs = Niri.parseOutputs(niriOutputs);
  return state;
}

test('a Niri event stream becomes the desktop the shell reads', () => {
  const desktop = createDesktopModel().sync(Niri.rows(niriState(niriEvents)));
  assert.deepEqual(desktop.monitors.map(item => [item.name, item.width, item.height]), [['DP-1', 1920, 1080]]);
  assert.deepEqual(desktop.workspaces.map(item => [item.id, item.active]), [[1, true], [2, false]]);
  assert.deepEqual(desktop.toplevels.map(item => [item.address, item.title, item.activated]),
    [['0x2', 'Terminal one', false], ['0x3', 'Web', true]]);
  assert.equal(desktop.activeToplevel.title, 'Web');
  assert.equal(desktop.focusedWorkspace.id, 1);
  const web = desktop.toplevels[1].lastIpcObject;
  assert.equal(web.class, 'browser');
  assert.equal(web.workspace.id, 1);
  assert.equal(web.focusHistoryID, 0);
  assert.deepEqual(web.size, [936, 1048]);
});

test('Niri events that fail to parse leave the state alone', () => {
  const state = niriState(niriEvents);
  const next = Niri.reduce(state, '{"WindowClosed":');
  assert.equal(next.changed, false);
  assert.equal(Niri.rows(next.state).windows.length, 2);
  const closed = Niri.reduce(state, '{"WindowClosed":{"id":2}}');
  assert.equal(closed.changed, true);
  assert.deepEqual(Niri.rows(closed.state).windows.map(item => item.id), [3]);
});

test('the desktop model keeps one object per window, workspace and output', () => {
  const model = createDesktopModel();
  const first = model.sync(Niri.rows(niriState(niriEvents)));
  const retitled = niriEvents.concat(['{"WindowOpenedOrChanged":{"window":{"id":3,"title":"Docs","app_id":"browser","pid":1648,"workspace_id":2,"is_focused":true,"is_floating":false,"is_urgent":false,"layout":{"pos_in_scrolling_layout":[1,1],"tile_size":[936.0,1048.0],"window_size":[936,1048],"tile_pos_in_workspace_view":null,"window_offset_in_tile":[0.0,0.0]},"focus_timestamp":{"secs":320,"nanos":0}}}}']);
  const rows = Niri.rows(niriState(retitled));
  assert.notEqual(rowsSignature(rows), rowsSignature(Niri.rows(niriState(niriEvents))));
  const second = model.sync(rows);
  assert.equal(second.toplevels.find(item => item.address === '0x3'), first.toplevels.find(item => item.address === '0x3'));
  assert.equal(second.workspaces[0], first.workspaces[0]);
  assert.equal(second.monitors[0], first.monitors[0]);
  assert.equal(second.toplevels.find(item => item.address === '0x3').title, 'Docs');
  assert.equal(second.toplevels.find(item => item.address === '0x3').lastIpcObject.workspace.id, 2);
});

test('Niri actions name windows by id and workspaces by output and index', () => {
  const desktop = createDesktopModel().sync(Niri.rows(niriState(niriEvents)));
  assert.deepEqual(Niri.focusWindowCommands('0x3'), [['niri', 'msg', 'action', 'focus-window', '--id', '3']]);
  assert.deepEqual(Niri.focusWorkspaceCommands(desktop.workspaces[1]), [
    ['niri', 'msg', 'action', 'focus-monitor', 'DP-1'], ['niri', 'msg', 'action', 'focus-workspace', '2']]);
  assert.deepEqual(Niri.moveWindowCommands('0x3', desktop.workspaces[1]).map(item => item[3]),
    ['move-window-to-monitor', 'move-window-to-workspace']);
  assert.deepEqual(Niri.windowActionCommands({ kind: 'close' }, '0x3'), [['niri', 'msg', 'action', 'close-window', '--id', '3']]);
  assert.deepEqual(Niri.focusWindowCommands('; rm -rf'), []);
  assert.deepEqual(Niri.keyboardLayoutCommands(1), [['niri', 'msg', 'action', 'switch-layout', '1']]);
});

const view = (id, name, appId, focused, rect) => ({ id, type: 'con', name, app_id: appId, pid: 100 + id, focused,
  rect, nodes: [], floating_nodes: [], focus: [], fullscreen_mode: 0, visible: true });
const swayTree = {
  id: 1, type: 'root', nodes: [
    { id: 2, type: 'output', name: '__i3', nodes: [], floating_nodes: [], focus: [] },
    { id: 3, type: 'output', name: 'HEADLESS-1', rect: { x: 0, y: 0, width: 1920, height: 1080 }, scale: 1, transform: 'normal',
      current_workspace: '1', focus: [4], floating_nodes: [], nodes: [
        { id: 4, type: 'workspace', name: '1', num: 1, output: 'HEADLESS-1', focus: [6, 5], floating_nodes: [], nodes: [
          view(5, 'Terminal one', 'foot', false, { x: 0, y: 40, width: 960, height: 1040 }),
          view(6, 'Web page', 'browser', true, { x: 960, y: 40, width: 960, height: 1040 })] },
        { id: 7, type: 'workspace', name: 'mail', num: -1, output: 'HEADLESS-1', focus: [], nodes: [], floating_nodes: [
          view(8, 'Inbox', 'mail', false, { x: 100, y: 100, width: 400, height: 300 })] }] }],
  floating_nodes: [], focus: [3],
};

test('a Sway tree becomes the same desktop', () => {
  const desktop = createDesktopModel().sync(Sway.rows(swayTree));
  assert.deepEqual(desktop.monitors.map(item => item.name), ['HEADLESS-1']);
  assert.deepEqual(desktop.workspaces.map(item => [item.name, item.active]), [['1', true], ['mail', false]]);
  assert.equal(desktop.workspaces[0].id, 1);
  assert.ok(desktop.workspaces[1].id < 0, 'a named workspace has no number');
  assert.equal(desktop.activeToplevel.title, 'Web page');
  assert.equal(desktop.activeToplevel.address, '0x6');
  const mail = desktop.toplevels.find(item => item.title === 'Inbox').lastIpcObject;
  assert.equal(mail.floating, true);
  assert.equal(mail.workspace.name, 'mail');
  assert.equal(Sway.rows(null), null, 'an unreadable tree keeps the last desktop');
});

test('Sway actions address containers by con_id', () => {
  const desktop = createDesktopModel().sync(Sway.rows(swayTree));
  assert.deepEqual(Sway.focusWindowCommands('0x6'), [['swaymsg', '--', '[con_id=6] focus']]);
  assert.deepEqual(Sway.focusWorkspaceCommands(desktop.workspaces[0]), [['swaymsg', '--', 'workspace number 1']]);
  assert.deepEqual(Sway.focusWorkspaceCommands(3), [['swaymsg', '--', 'workspace number 3']]);
  assert.deepEqual(Sway.moveWindowCommands('0x6', 3), [['swaymsg', '--', '[con_id=6] move container to workspace number 3']]);
  assert.deepEqual(Sway.windowActionCommands({ kind: 'float', on: true }, '0x6'), [['swaymsg', '--', '[con_id=6] floating enable']]);
  assert.deepEqual(Sway.windowActionCommands({ kind: 'close' }, '0x6'), [['swaymsg', '--', '[con_id=6] kill']]);
  assert.deepEqual(Sway.windowActionCommands({ kind: 'close' }, 'x'), []);
  assert.equal(Sway.focusWorkspaceCommands(desktop.workspaces[1])[0][2].includes('"mail"'), true);
});

test('MangoWC monitors and clients become the same desktop', () => {
  const monitors = Mango.parseMonitors(JSON.stringify({ monitors: [{ name: 'DP-1', active: true, x: 0, y: 0, width: 2560, height: 1440,
    scale: 1, layout: 'tile', tags: [{ index: 1, is_active: true, is_urgent: false, client_count: 2 },
      { index: 2, is_active: false, is_urgent: false, client_count: 1 }] }] }));
  const clients = Mango.parseClients(JSON.stringify({ clients: [
    { id: 11, title: 'Terminal', appid: 'foot', pid: 5, monitor: 'DP-1', tags: [1], x: 0, y: 0, width: 1280, height: 1440,
      is_floating: false, is_fullscreen: false, is_focused: true },
    { id: 12, title: 'Web', appid: 'browser', pid: 6, monitor: 'DP-1', tags: [1], x: 1280, y: 0, width: 1280, height: 1440,
      is_floating: false, is_fullscreen: false, is_focused: false }] }));
  const desktop = createDesktopModel().sync(Mango.rows(monitors, clients, 0));
  assert.deepEqual(desktop.monitors.map(item => item.name), ['DP-1']);
  assert.deepEqual(desktop.workspaces.map(item => [item.id, item.active]), [[1, true], [2, false]]);
  assert.deepEqual(desktop.toplevels.map(item => item.address), ['0xb', '0xc']);
  assert.equal(desktop.activeToplevel.title, 'Terminal');
  assert.equal(Mango.parseMonitors('not json'), null);
  // Empty tags are not workspaces, so the Board's "new workspace" is the first empty tag.
  const sparse = Mango.rows([{ name: 'DP-1', active: true, width: 100, height: 100, tags: [1, 2, 3, 4, 5, 6, 7, 8, 9].map(index =>
    ({ index, is_active: index === 1, client_count: index === 4 ? 1 : 0 })) }], [], 0);
  assert.deepEqual(sparse.workspaces.map(item => item.id), [1, 4]);
  assert.deepEqual(Mango.moveWindowCommands('0xb', 10), [], 'a tag past the last would strand the window');
  assert.deepEqual(Mango.focusWorkspaceCommands(10), []);
  assert.deepEqual(Mango.focusWorkspaceCommands(102), [['mmsg', 'dispatch', 'view,2']]);
  assert.deepEqual(Mango.focusWindowCommands('0xb'), [['mmsg', 'dispatch', 'focusid', 'client,11']]);
  assert.deepEqual(Mango.moveWindowCommands('0xb', 2), [['mmsg', 'dispatch', 'tagsilent,2', 'client,11']]);
  assert.deepEqual(Mango.windowActionCommands({ kind: 'float', on: false }, '0xb', { floating: false }), []);
  assert.deepEqual(Mango.windowActionCommands({ kind: 'float', on: true }, '0xb', { floating: false }),
    [['mmsg', 'dispatch', 'togglefloating', 'client,11']]);
});

test('hotkeys become compositor binds that run the launcher', () => {
  const effective = effectiveKeys(ACTIONS, parseHotkeys({}), {});
  const entries = Binds.bindEntries(ACTIONS, effective);
  const search = entries.find(item => item.id === 'search');
  assert.ok(search, 'search has a key');
  assert.deepEqual(Binds.hotkeyCommand(['/opt/pentad/bin/pentad', '--development'], 'search'),
    ['/opt/pentad/bin/pentad', 'hotkey', 'search', '--development']);
  assert.deepEqual(Binds.hotkeyCommand(['bad\nname'], 'search'), ['pentad', 'hotkey', 'search']);
  const combos = entries.map(item => Binds.swayCombo(item));
  assert.equal(new Set(combos).size, combos.length, 'no key is bound twice');
  const sway = Binds.swayLines([search], ['pentad']);
  assert.deepEqual(sway, ['bindsym --no-warn ' + Binds.swayCombo(search) + ' exec pentad hotkey search']);
  assert.deepEqual(Binds.swayUnbindLines([search]), ['unbindsym ' + Binds.swayCombo(search)]);
  const niri = Binds.configText('niri', [search], ['/home/a b/pentad']);
  assert.match(niri, /^binds \{$/m);
  assert.match(niri, /spawn "\/home\/a b\/pentad" "hotkey" "search"/);
  const mango = Binds.configText('mango', [search], ['pentad']);
  assert.match(mango, /^bind[a-z]*=.*,spawn_shell,pentad hotkey search$/m);
  assert.equal(Binds.configFileName('niri'), 'niri-binds.kdl');
  assert.equal(Binds.configFileName('mango'), 'mango-binds.conf');
  assert.equal(Binds.configFileName('sway'), 'sway-binds.conf');
  assert.deepEqual(Binds.bindEntries([{ id: 'bad id', label: 'x' }], {}), []);
});

const niriCast = (id, fields = {}) => ({ stream_id: id, session_id: 50, kind: 'PipeWire',
  target: { Output: { name: 'DP-1' } }, is_dynamic_target: false, is_active: true,
  pid: null, pw_node_id: null, ...fields });
const applyCast = (state, event) => Niri.reduce(state, JSON.stringify(event)).state;

test('Niri tracks simultaneous streams independently of the session', () => {
  let state = applyCast(Niri.initialState(), { CastStartedOrChanged: { cast: niriCast(1) } });
  state = applyCast(state, { CastStartedOrChanged: { cast: niriCast(2) } });
  assert.equal(state.casts, 2);
  state = applyCast(state, { CastStopped: { stream_id: 1 } });
  assert.equal(state.casts, 1);
  assert.equal(applyCast(state, { CastStopped: { stream_id: 99 } }), state);
  assert.equal(applyCast(state, { CastStopped: { stream_id: 2 } }).casts, 0);
});

test('Niri ignores repeated start, follows resume, and replaces the snapshot', () => {
  let state = applyCast(Niri.initialState(), { CastsChanged: { casts: [niriCast(0), niriCast(0)] } });
  assert.deepEqual(state.castStreams, [{ id: 0, sharing: true }]);
  state = applyCast(state, { CastStartedOrChanged: { cast: niriCast(0, { is_active: false }) } });
  assert.equal(state.casts, 0);
  state = applyCast(state, { CastStartedOrChanged: { cast: niriCast(0) } });
  assert.equal(state.casts, 1);
  assert.equal(applyCast(state, { CastsChanged: { casts: [] } }).casts, 0);
});

test('Niri ignores non-content streams, but keeps unfamiliar active kinds conservative', () => {
  const casts = [
    niriCast(1), niriCast(2, { kind: 'ExtImageCopyCaptureCursor' }),
    niriCast(3, { target: { Nothing: {} } }), niriCast(4, { is_active: false }),
    niriCast(5, { kind: 'FutureKind', target: { Window: { id: 3 } } }),
  ];
  const state = applyCast(Niri.initialState(), { CastsChanged: { casts } });
  assert.equal(state.castStreams.length, 5);
  assert.equal(state.casts, 2);
});

test('Niri malformed cast updates cannot clear a known active stream', () => {
  const state = applyCast(Niri.initialState(), { CastStartedOrChanged: { cast: niriCast(1) } });
  for (const input of [
    { CastsChanged: { casts: null } },
    { CastsChanged: { casts: [niriCast(2), {}] } },
    { CastStartedOrChanged: { cast: {} } },
    { CastStartedOrChanged: { cast: niriCast(1, { is_active: 'false' }) } },
    { CastStartedOrChanged: { cast: niriCast(1, { target: { Output: {} } }) } },
    { CastStopped: { stream_id: '1' } },
  ]) assert.equal(applyCast(state, input), state);
  assert.equal(state.casts, 1);
});

test('Niri active casts match the independent stream map through 1000 events', () => {
  let state = Niri.initialState();
  const expected = new Map();
  let seed = 49211;
  for (let i = 0; i < 1000; i++) {
    seed = (1664525 * seed + 1013904223) >>> 0;
    const id = seed % 13;
    if (seed % 7 === 0) {
      state = applyCast(state, { CastStopped: { stream_id: id } });
      expected.delete(id);
    } else if (seed % 11 === 0) {
      state = applyCast(state, { CastsChanged: { casts: [] } });
      expected.clear();
    } else {
      const active = seed % 3 !== 0;
      const cursor = seed % 5 === 0;
      state = applyCast(state, { CastStartedOrChanged: { cast: niriCast(id,
        { is_active: active, kind: cursor ? 'ExtImageCopyCaptureCursor' : 'PipeWire' }) } });
      expected.set(id, active && !cursor);
    }
    assert.equal(state.casts, [...expected.values()].filter(Boolean).length, 'event ' + i);
  }
});
