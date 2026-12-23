import test from 'node:test';
import assert from 'node:assert/strict';
import { appName, liveShareHidden, menuEntries, shortcutHint, updateShareHidden, windowDispatch, workspaceTargets } from '../../quickshell/logic/app-menu.mjs';
import { parseBinds } from '../../quickshell/logic/keybinds.mjs';

const window = { address: '0x1a2b', floating: false, pinned: false, workspaceId: 2 };
const ids = entries => entries.map(entry => entry.id);

test('no focused window, no menu', () => {
  assert.deepEqual(menuEntries({}), []);
  assert.deepEqual(menuEntries({ window: { address: 'nope' } }), []);
});

test('the app part holds a new window and the .desktop actions', () => {
  const entries = menuEntries({ entryName: 'Firefox', appClass: 'firefox', hasEntry: true,
    desktopActions: [{ name: 'New Private Window' }, { name: '  ' }], window, appWindows: ['0x1a2b'], workspaceIds: [1, 2, 3] });
  assert.deepEqual(ids(entries), ['section-app', 'new-window', 'desktop-action-0', 'separator-app', 'section-window',
    'float', 'pin', 'move', 'separator-close', 'close']);
  assert.equal(entries[0].text, 'Firefox');
  assert.equal(entries[2].translate, false);
  assert.deepEqual(entries[2].action, { kind: 'desktop-action', index: 0 });
});

test('an app without a .desktop file starts at the window part', () => {
  const entries = menuEntries({ appClass: 'weird.app', window });
  assert.equal(entries[0].id, 'section-window');
  assert.equal(appName({ appClass: 'weird.app' }), 'weird.app');
});

test('float flips to tile, pin needs a floating window', () => {
  const tiled = menuEntries({ window });
  assert.equal(tiled.find(e => e.id === 'float').text, 'Float');
  assert.equal(tiled.find(e => e.id === 'pin').enabled, false);
  const floating = menuEntries({ window: { ...window, floating: true, pinned: true } });
  assert.equal(floating.find(e => e.id === 'float').text, 'Tile');
  const pin = floating.find(e => e.id === 'pin');
  assert.equal(pin.enabled, true);
  assert.equal(pin.text, 'Show on this workspace only');
  assert.deepEqual(pin.action, { kind: 'pin', on: false });
});

test('quit appears only with more than one window of the app', () => {
  const entries = menuEntries({ entryName: 'Firefox', window, appWindows: ['0x1a2b', '0x3c', '0x4d'] });
  const quit = entries.find(e => e.id === 'quit');
  assert.equal(quit.danger, true);
  assert.deepEqual(quit.args, { app: 'Firefox', count: 3 });
  assert.equal(menuEntries({ window, appWindows: ['0x1a2b'] }).find(e => e.id === 'quit'), undefined);
});

test('shortcuts entry only when a cheatsheet knows the app', () => {
  assert.ok(menuEntries({ window, hasSheet: true }).some(e => e.id === 'shortcuts'));
  assert.ok(!menuEntries({ window }).some(e => e.id === 'shortcuts'));
});

test('move targets skip the own, special and game workspaces', () => {
  assert.deepEqual(workspaceTargets([3, 1, 2, -98, 9001, 3], 2).map(e => e.id), ['workspace-1', 'workspace-3', 'workspace-new']);
});

test('dispatches are graceful and address-bound', () => {
  assert.deepEqual(windowDispatch({ kind: 'close' }, '0x1a2b'),
    ['hl.dsp.window.close({ window = "address:0x1a2b" })', 'closewindow address:0x1a2b']);
  assert.deepEqual(windowDispatch({ kind: 'float', on: true }, '0x1a2b'),
    ['hl.dsp.window.float({ window = "address:0x1a2b", action = "on" })', 'setfloating address:0x1a2b']);
  assert.deepEqual(windowDispatch({ kind: 'pin', on: true }, '0x1a2b'),
    ['hl.dsp.window.pin({ window = "address:0x1a2b", action = "on" })', 'pin address:0x1a2b']);
  assert.deepEqual(windowDispatch({ kind: 'move', workspace: 'empty' }, '0x1a2b'),
    ['hl.dsp.window.move({ window = "address:0x1a2b", workspace = "empty", follow = false })', 'movetoworkspacesilent empty,address:0x1a2b']);
  assert.equal(windowDispatch({ kind: 'move', workspace: '1; exec rm' }, '0x1a2b'), null);
  assert.equal(windowDispatch({ kind: 'close' }, 'address:0x1'), null);
  assert.equal(windowDispatch({ kind: 'kill' }, '0x1a2b'), null);
});

test('shortcut hints come from legacy binds', () => {
  const parsed = parseBinds([{ modmask: 64, key: 'Q', dispatcher: 'killactive', arg: '' },
    { modmask: 64, key: 'V', dispatcher: 'togglefloating', arg: '' }]);
  assert.match(shortcutHint(parsed.groups, ['killactive', 'closewindow']), /Q$/);
  assert.match(shortcutHint(parsed.groups, 'togglefloating'), /V$/);
  assert.equal(shortcutHint(parsed.groups, 'pin'), '');
});

test('hiding from screen sharing is offered only where the compositor can do it', () => {
  assert.ok(!menuEntries({ window }).some(e => e.id === 'share-hidden'));
  const shown = menuEntries({ window, shareHiding: true }).find(e => e.id === 'share-hidden');
  assert.equal(shown.text, 'Hide from screen sharing');
  assert.deepEqual(shown.action, { kind: 'share-hidden', on: true });
  const hidden = menuEntries({ window: { ...window, shareHidden: true }, shareHiding: true }).find(e => e.id === 'share-hidden');
  assert.equal(hidden.text, 'Show in screen sharing');
  assert.deepEqual(hidden.action, { kind: 'share-hidden', on: false });
});

test('the share property is set on the one window, in both config syntaxes', () => {
  assert.deepEqual(windowDispatch({ kind: 'share-hidden', on: true }, '0x1a2b'),
    ['hl.dsp.window.set_prop({ prop = "no_screen_share", value = "1", window = "address:0x1a2b" })',
      'setprop address:0x1a2b no_screen_share 1']);
  assert.equal(windowDispatch({ kind: 'share-hidden', on: false }, '0x1a2b')[1], 'setprop address:0x1a2b no_screen_share 0');
  assert.equal(windowDispatch({ kind: 'share-hidden', on: true }, '0x1a2b; exec x'), null);
});

test('the hidden list follows the open windows and keeps each window once', () => {
  assert.deepEqual(liveShareHidden(['0x1a', '0x2b', '0x1a', 'bad'], ['0x2B', '0x1a', '0x3c']), ['0x1a', '0x2b']);
  assert.deepEqual(liveShareHidden(['0x1a'], []), []);
  assert.deepEqual(updateShareHidden(['0x1a'], '0x2b', true), ['0x1a', '0x2b']);
  assert.deepEqual(updateShareHidden(['0x1a', '0x2b'], '0x1A', false), ['0x2b']);
  assert.deepEqual(updateShareHidden(['0x1a'], '0x1a', true), ['0x1a']);
});
