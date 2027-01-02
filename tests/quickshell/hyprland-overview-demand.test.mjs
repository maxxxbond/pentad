import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
import * as Overview from '../../quickshell/logic/overview.mjs';
import * as OverviewLayout from '../../quickshell/logic/overview-layout.mjs';
import * as HyprlandPreview from '../../quickshell/logic/hyprland-preview.mjs';
import * as NotificationFocus from '../../quickshell/logic/notification-focus.mjs';

const source = readFileSync(new URL('../../quickshell/services/Hyprland.qml', import.meta.url), 'utf8');
const methods = [...source.matchAll(/^    function \w+\([^\n]*\) \{.*?^    \}/gms)].map(match => match[0]).join('\n');
const rawEventHandler = source.match(/^        function onRawEvent\(event\) \{.*?^        \}/ms)[0];

function nativeDesktop() {
  const monitor = { id: 0, name: 'DP-1', scale: 1, width: 1920, height: 1080, x: 0, y: 0,
    lastIpcObject: { reserved: [0, 0, 0, 0], transform: 0 } };
  const workspace = { id: 1, name: '1', monitor, active: true, toplevels: { values: [] } };
  monitor.activeWorkspace = workspace;
  const window = (address, x) => ({ address, title: address, workspace, monitor,
    lastIpcObject: { class: 'editor', at: [x, 40], size: [800, 600], mapped: true } });
  const toplevels = [window('0xa', 0), window('0xb', 900)];
  workspace.toplevels.values = toplevels;
  const counts = { monitors: 0, workspaces: 0, toplevels: 0 };
  const hyprland = {
    monitors: { values: [monitor] }, workspaces: { values: [workspace] }, toplevels: { values: toplevels },
    focusedMonitor: monitor, activeToplevel: toplevels[0],
    refreshMonitors() { counts.monitors++; }, refreshWorkspaces() { counts.workspaces++; },
    refreshToplevels() { counts.toplevels++; },
  };
  return { hyprland, workspace, window, counts };
}

function fixture() {
  const native = nativeDesktop();
  const deferred = [];
  const timer = () => ({ running: false, restart() { this.running = true; }, start() { this.running = true; },
    stop() { this.running = false; } });
  const c = vm.createContext({
    Overview, OverviewLayout, HyprlandPreview, NotificationFocus, compositor: native.hyprland,
    Qt: { callLater(callback) { deferred.push(callback); } },
    preview: false, safeMode: false, serial: 0, overviewDemanded: false,
    identityTracker: Overview.createOverviewIdentityTracker(128),
    overviewCache: { dirty: true, state: null, revision: 0, publishQueued: false,
      identityQueued: false, identities: { byAddress: {}, mru: [] }, lastActiveInstanceId: '' },
    pendingCommands: [], settleRefreshesLeft: 0, settleSignature: null, placementRun: null,
    nativeRefreshTimer: timer(), settleRefreshTimer: timer(), fullscreenRead: timer(),
    fullscreenOutputs: [],
  });
  c.root = c;
  vm.runInContext(methods, c, { timeout: 1000 });
  c.nativeOverviewState = c.unavailableOverviewSnapshot();
  // The QML bindings: `snapshot` follows the native model, `overviewSnapshot` the published state.
  Object.defineProperty(c, 'snapshot', { get() { return c.nativeDesktopSnapshot(); } });
  Object.defineProperty(c, 'overviewSnapshot', { get() { return c.nativeOverviewState; } });
  const stats = { builds: 0, identitySyncs: 0, publishes: 0 };
  const build = c.buildNativeOverviewSnapshot;
  c.buildNativeOverviewSnapshot = (...args) => { stats.builds++; return build(...args); };
  const sync = c.refreshNativeIdentities;
  c.refreshNativeIdentities = (...args) => { stats.identitySyncs++; return sync(...args); };
  const handler = vm.runInContext(`(${rawEventHandler.replace(/^\s*function onRawEvent/, 'function')})`, c);
  return {
    c, native, stats,
    raw(name, data) { handler({ name, data }); },
    flush() {
      while (deferred.length) deferred.shift()();
    },
    publishCount() {
      let last = c.nativeOverviewState;
      let count = 0;
      Object.defineProperty(c, 'nativeOverviewState', { configurable: true,
        get() { return last; }, set(value) { count++; last = value; } });
      return () => count;
    },
  };
}

test('a burst of raw events resyncs identities once and builds nothing without demand', () => {
  const { c, stats, raw, flush } = fixture();
  for (const name of ['activewindow', 'activewindowv2', 'workspacev2', 'focusedmon', 'openlayer'])
    raw(name);
  assert.equal(stats.identitySyncs, 0, 'identity sync is deferred to the end of the turn');
  flush();
  assert.equal(stats.identitySyncs, 1);
  assert.equal(stats.builds, 0, 'nobody asked for the overview model');
  assert.equal(c.overviewCache.dirty, true);
});

test('title-only events skip identity sync but still invalidate the overview model', () => {
  const { c, stats, raw, flush } = fixture();
  const first = c.currentOverviewSnapshot();
  const syncsBefore = stats.identitySyncs;
  for (const name of ['windowtitle', 'windowtitlev2', 'windowtitlev2', 'urgent'])
    raw(name);
  flush();
  assert.equal(stats.identitySyncs, syncsBefore);
  assert.equal(c.overviewCache.identityQueued, false);
  c.compositor.toplevels.values[1].title = 'renamed';
  const second = c.currentOverviewSnapshot();
  assert.notEqual(second, first);
  assert.equal(second.value.clients.find(client => client.address === '0xb').title, 'renamed');
});

test('the on-demand accessor builds once per change and keeps stable instance ids', () => {
  const { c, stats } = fixture();
  const first = c.currentOverviewSnapshot();
  assert.equal(first.kind, 'ready');
  assert.equal(stats.builds, 1);
  assert.equal(c.currentOverviewSnapshot(), first, 'unchanged model is served from cache');
  assert.equal(stats.builds, 1);
  const ids = first.value.clients.map(client => client.instanceId);
  assert.ok(ids.every(Boolean));
  assert.equal(first.value.mru[0], ids[0], 'the active window leads the MRU');
  c.invalidateOverview();
  const second = c.currentOverviewSnapshot();
  assert.equal(stats.builds, 2);
  assert.deepEqual(second.value.clients.map(client => client.instanceId), ids);
  assert.ok(second.value.revision > first.value.revision);
});

test('a window that appeared before its identity sync ran still gets an instance id', () => {
  const { c, native } = fixture();
  c.currentOverviewSnapshot();
  const added = native.window('0xc', 1800);
  native.workspace.toplevels.values = native.workspace.toplevels.values.concat([added]);
  native.hyprland.toplevels.values = native.workspace.toplevels.values;
  c.invalidateOverview();
  const snapshot = c.currentOverviewSnapshot();
  const client = snapshot.value.clients.find(item => item.address === '0xc');
  assert.ok(client && client.instanceId, 'missing identity is synced before the build');
});

test('with demand, a burst publishes one fresh snapshot per turn', () => {
  const { c, stats, raw, flush, publishCount } = fixture();
  const publishes = publishCount();
  c.overviewDemanded = true;
  for (let i = 0; i < 20; i++) raw(i % 2 ? 'windowtitlev2' : 'activewindowv2');
  assert.equal(publishes(), 0, 'publishing waits for the end of the turn');
  flush();
  assert.equal(publishes(), 1);
  assert.equal(stats.builds, 1);
  assert.equal(c.overviewSnapshot.kind, 'ready');
  flush();
  assert.equal(publishes(), 1, 'no change, no republish');
  c.overviewDemanded = false;
  raw('activewindowv2');
  flush();
  assert.equal(publishes(), 1, 'released demand stops publishing');
  assert.equal(stats.builds, 1);
});

test('without outputs the overview is unavailable', () => {
  const { c } = fixture();
  c.compositor.monitors.values = [];
  c.invalidateOverview();
  assert.deepEqual({ ...c.currentOverviewSnapshot() }, { kind: 'unavailable', reason: 'disconnected' });
});

test('geometry settle stops once two consecutive reads agree', () => {
  const { c, native } = fixture();
  c.refreshNavigationCatalog();
  assert.equal(c.settleRefreshesLeft, 3);
  c.refreshNativeCatalogNow();
  c.settleRefreshTick();
  c.settleRefreshTick();
  assert.equal(c.settleRefreshTimer.running, false);
  assert.equal(native.counts.toplevels, 2, 'the first read plus one confirming read');
});

test('geometry settle keeps re-reading while the layout still moves, up to three rounds', () => {
  const { c, native } = fixture();
  c.refreshNavigationCatalog();
  c.refreshNativeCatalogNow();
  for (let round = 0; round < 5; round++) {
    native.hyprland.toplevels.values[0].lastIpcObject = { ...native.hyprland.toplevels.values[0].lastIpcObject,
      at: [round * 10, 40] };
    c.settleRefreshTick();
  }
  assert.equal(native.counts.toplevels, 4, 'never more rounds than before');
  assert.equal(c.settleRefreshTimer.running, false);
});

test('a new geometry event restarts the settle comparison', () => {
  const { c } = fixture();
  c.refreshNavigationCatalog();
  c.settleRefreshTick();
  assert.notEqual(c.settleSignature, null);
  c.refreshNavigationCatalog();
  assert.equal(c.settleSignature, null);
  assert.equal(c.settleRefreshesLeft, 3);
});

test('layout signatures ignore titles and see geometry, workspace and output changes', () => {
  const rows = [{ address: '0xa', workspace: { id: '1' }, monitor: 'DP-1', at: [0, 0], size: [10, 10], title: 'a' }];
  const outputs = [{ id: '0', x: 0, y: 0, width: 1920, height: 1080, scale: 1, transform: 0,
    reserved: [0, 40, 0, 0], activeWorkspaceId: '1' }];
  const base = Overview.nativeLayoutSignature(rows, outputs);
  assert.equal(Overview.nativeLayoutSignature([{ ...rows[0], title: 'b' }], outputs), base);
  assert.notEqual(Overview.nativeLayoutSignature([{ ...rows[0], at: [1, 0] }], outputs), base);
  assert.notEqual(Overview.nativeLayoutSignature([{ ...rows[0], workspace: { id: '2' } }], outputs), base);
  assert.notEqual(Overview.nativeLayoutSignature(rows, [{ ...outputs[0], reserved: [0, 0, 0, 0] }]), base);
  assert.equal(Overview.nativeLayoutSignature(null, undefined), '[[],[]]');
});

test('only title-like events are identity neutral', () => {
  for (const name of ['windowtitle', 'windowtitlev2', 'urgent', 'activelayout', 'submap', 'bell'])
    assert.equal(Overview.nativeIdentityEvent(name), false, name);
  for (const name of ['openwindow', 'closewindow', 'activewindow', 'activewindowv2', 'movewindowv2',
    'monitorremoved', 'workspacev2', '', undefined])
    assert.equal(Overview.nativeIdentityEvent(name), true, String(name));
});

test('a maximised window does not count as fullscreen; a window covering the screen does', () => {
  const { c, native } = fixture();
  const [first] = native.hyprland.toplevels.values;
  native.hyprland.focusedWorkspace = native.workspace;
  c.activeFullscreen = false;

  // Hyprland flags the workspace for a maximised window too; its own state says 1.
  native.workspace.hasFullscreen = true;
  first.lastIpcObject.fullscreen = 1;
  c.readActiveFullscreen();
  assert.equal(native.counts.toplevels, 1, 'the window state is read again from Hyprland first');
  assert.equal(c.fullscreenRead.running, true);
  c.resolveActiveFullscreen();
  assert.equal(c.activeFullscreen, false);
  assert.deepEqual([...c.fullscreenOutputs], []);

  first.lastIpcObject.fullscreen = 2;
  c.resolveActiveFullscreen();
  assert.equal(c.activeFullscreen, true);
  assert.deepEqual([...c.fullscreenOutputs], ['DP-1'], 'the output under the window is named');

  // Leaving fullscreen is known at once, whatever the last read of the window still says.
  native.workspace.hasFullscreen = false;
  c.readActiveFullscreen();
  assert.equal(c.activeFullscreen, false);
  assert.equal(c.fullscreenRead.running, false);
  assert.equal(native.counts.toplevels, 1);
  assert.deepEqual([...c.fullscreenOutputs], []);
});

test('a fullscreen game on a screen without focus still names that screen', () => {
  const { c, native } = fixture();
  const [first] = native.hyprland.toplevels.values;
  const desk = { id: 2, name: '2', hasFullscreen: false };
  const other = { id: 1, name: 'HDMI-A-1', activeWorkspace: desk };
  native.hyprland.monitors.values.push(other);
  native.hyprland.focusedWorkspace = desk;
  native.workspace.hasFullscreen = true;
  first.lastIpcObject.fullscreen = 2;
  c.readActiveFullscreen();
  assert.equal(c.fullscreenRead.running, true, 'another screen shows a fullscreen window');
  c.resolveActiveFullscreen();
  assert.equal(c.activeFullscreen, false, 'the focused screen has none');
  assert.deepEqual([...c.fullscreenOutputs], ['DP-1']);
});

test('a same-turn native model notice cannot dispatch to a replacement with the same address', () => {
  const { c, native, flush } = fixture();
  const old = c.activationSnapshot().value.clients[1];
  const events = [];
  c.compositor.dispatch = command => events.push(command);
  c.commandFinished = () => {};
  native.hyprland.toplevels.values[1] = native.window(old.address, 900); // a new native object
  c.scheduleIdentityRefresh(); // Quickshell emitted valuesChanged but no rawEvent yet.
  assert.equal(c.overviewCache.dirty, false);
  assert.equal(c.overviewCache.identityQueued, true);
  assert.equal(c.activateWindow(old), false);
  assert.deepEqual(events, []);
  const fresh = c.activationSnapshot().value.clients[1];
  assert.notEqual(fresh.instanceId, old.instanceId);
  assert.equal(c.activateWindow(fresh), true);
  flush();
  assert.deepEqual(events, ['focuswindow address:' + fresh.address]);
});


test('keyboard layout events do not dirty or republish a clean demanded overview', () => {
  const { c, stats, raw, flush, publishCount } = fixture();
  c.overviewDemanded = true;
  c.invalidateOverview();
  flush();
  const first = c.overviewSnapshot;
  assert.equal(first.kind, 'ready');
  const before = { ...stats };
  const publishes = publishCount();
  const notices = [];
  const note = c.noteFocusEvent;
  c.noteFocusEvent = (name, data) => { notices.push([name, data]); note(name, data); };
  for (let i = 0; i < 60; i++) { raw('activelayout', 'keyboard,English'); flush(); }
  for (let i = 0; i < 60; i++) raw('activelayout', 'keyboard,Ukrainian');
  flush();
  assert.equal(notices.length, 120);
  assert.deepEqual(notices.at(-1), ['activelayout', 'keyboard,Ukrainian']);
  assert.equal(c.overviewCache.dirty, false);
  assert.equal(c.overviewCache.identityQueued, false);
  assert.equal(c.overviewSnapshot, first);
  assert.equal(c.currentOverviewSnapshot(), first);
  assert.equal(stats.builds, before.builds);
  assert.equal(stats.identitySyncs, before.identitySyncs);
  assert.equal(publishes(), 0);
});

test('layout-only events retain on-demand caching and metadata repair', () => {
  const { c, native, stats, raw, flush } = fixture();
  const first = c.currentOverviewSnapshot();
  flush();
  const before = stats.builds;
  raw('activelayout');
  flush();
  assert.equal(c.currentOverviewSnapshot(), first);
  assert.equal(stats.builds, before);
  assert.equal(c.nativeRefreshTimer.running, false);
  native.hyprland.toplevels.values[0].lastIpcObject.at = [];
  raw('activelayout');
  flush();
  assert.equal(c.nativeRefreshTimer.running, true, 'incomplete native metadata still schedules repair');
  assert.equal(stats.builds, before);
  c.safeMode = true;
  assert.equal(c.activationSnapshot().kind, 'unavailable');
});

test('layout interleave leaves title, minimized, and unknown event invalidation intact', () => {
  const { c, native, stats, raw, flush, publishCount } = fixture();
  c.overviewDemanded = true;
  c.invalidateOverview();
  flush();
  const publishes = publishCount();
  const first = c.overviewSnapshot;
  const before = stats.builds;
  native.hyprland.toplevels.values[0].title = 'Updated title';
  raw('windowtitlev2');
  raw('activelayout');
  assert.equal(c.overviewCache.dirty, true);
  flush();
  assert.equal(publishes(), 1);
  assert.equal(c.overviewSnapshot.value.clients[0].title, 'Updated title');
  native.hyprland.toplevels.values[0].lastIpcObject.hidden = true;
  raw('minimized');
  raw('activelayout');
  flush();
  assert.equal(publishes(), 2);
  assert.equal(c.overviewSnapshot.value.clients[0].hidden, true);
  raw('unrecognized');
  raw('activelayout');
  flush();
  assert.equal(publishes(), 3);
  assert.equal(stats.builds, before + 3);
  assert.notEqual(c.overviewSnapshot, first);
});

test('keyboard layout cannot cancel structural refresh or authorize a recycled address', () => {
  const { c, native, raw, flush } = fixture();
  c.overviewDemanded = true;
  c.invalidateOverview();
  flush();
  const old = c.overviewSnapshot.value.clients[0];
  const replacement = native.window(old.address, 40);
  native.workspace.toplevels.values = [replacement, native.workspace.toplevels.values[1]];
  native.hyprland.toplevels.values = native.workspace.toplevels.values;
  native.hyprland.activeToplevel = replacement;
  raw('closewindow');
  raw('openwindow');
  raw('activelayout');
  assert.equal(c.overviewCache.identityQueued, true);
  assert.equal(c.overviewCache.dirty, true);
  const fresh = c.activationSnapshot();
  const next = fresh.value.clients.find(client => client.address === old.address);
  assert.notEqual(next.instanceId, old.instanceId);
  assert.equal(c.findClient(old, fresh.value), null);
  flush();
  assert.equal(c.overviewSnapshot.value.clients[0].instanceId, next.instanceId);
  native.hyprland.monitors.values = [];
  raw('monitorremoved');
  raw('activelayout');
  flush();
  assert.equal(c.activationSnapshot().kind, 'unavailable');
});

test('identity-only refresh reads no row metadata and preserves the full row filter', () => {
  const { c, native } = fixture();
  const valid = native.hyprland.toplevels.values;
  const duplicate = native.window(' 0XA ', 300);
  const special = native.window('c', 700);
  special.workspace = { id: -10, name: 'special:notes' };
  const withoutWorkspace = native.window('0xd', 200);
  withoutWorkspace.workspace = null;
  const invalid = native.window('not-an-address', 200);
  native.hyprland.toplevels.values = [null, valid[0], invalid, withoutWorkspace, duplicate, valid[1], special];
  let reads = 0;
  for (const window of [...valid, duplicate, special, invalid, withoutWorkspace]) {
    const details = window.lastIpcObject;
    Object.defineProperty(window, 'lastIpcObject', { get() { reads++; return details; } });
  }
  const full = c.nativeClientRows();
  assert.equal(reads, 5, 'full row gathering retains the original metadata read order');
  reads = 0;
  const identity = c.nativeClientRows(true);
  assert.equal(reads, 0);
  assert.deepEqual([...identity.rows], []);
  assert.deepEqual([...identity.addresses], ['0xa', '0xa', '0xb', '0xc']);
  assert.deepEqual([...identity.addresses], [...full.addresses]);
  assert.deepEqual([...identity.objects], [...full.objects]);
  assert.equal(full.rows[3].workspace.id, 'special:notes');
  c.refreshNativeIdentities();
  assert.equal(reads, 0);
  assert.ok(c.overviewCache.identities.byAddress['0xa']);
  assert.ok(c.overviewCache.identities.byAddress['0xb']);
  assert.ok(c.overviewCache.identities.byAddress['0xc']);
  assert.equal(c.overviewCache.identities.byAddress['0xd'], undefined);
  const again = c.nativeClientRows();
  assert.equal(JSON.stringify(again.rows), JSON.stringify(full.rows));
});

test('precomputed full rows are reused and identity refresh keeps recycled targets distinct', () => {
  const { c, native } = fixture();
  const full = c.nativeClientRows();
  const before = c.nativeClientRows;
  let collections = 0;
  c.nativeClientRows = (...args) => { collections++; return before(...args); };
  c.refreshNativeIdentities(full);
  assert.equal(collections, 0);
  const original = c.overviewCache.identities.byAddress['0xa'];
  const replacement = native.window('0xa', 570);
  native.hyprland.toplevels.values = [replacement, native.hyprland.toplevels.values[1]];
  native.hyprland.activeToplevel = replacement;
  native.workspace.toplevels.values = native.hyprland.toplevels.values;
  c.refreshNativeIdentities();
  assert.equal(collections, 1);
  assert.notEqual(c.overviewCache.identities.byAddress['0xa'], original);
  const visible = c.currentOverviewSnapshot();
  assert.equal(collections, 2);
  assert.equal(visible.value.clients.find(client => client.address === '0xa').instanceId, c.overviewCache.identities.byAddress['0xa']);
  assert.equal(visible.value.clients.find(client => client.address === '0xa').x, 570);
});
