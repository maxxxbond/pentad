import test from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { readFileSync } from 'node:fs';
import * as Activation from '../../quickshell/logic/window-activation.mjs';
import * as Apps from '../../quickshell/logic/spotlight-apps.mjs';
import * as Sources from '../../quickshell/logic/spotlight-sources.mjs';
import * as Policy from '../../quickshell/logic/notifications.mjs';
import * as Niri from '../../quickshell/logic/compositor-niri.mjs';
import * as Sway from '../../quickshell/logic/compositor-sway.mjs';
import * as Mango from '../../quickshell/logic/compositor-mango.mjs';
import { addressForId } from '../../quickshell/logic/compositor.mjs';

const file = name => readFileSync(new URL('../../quickshell/' + name + '.qml', import.meta.url), 'utf8');
function methods(fileName, names, context) {
  const source = file(fileName);
  for (const name of names) {
    const lines = source.split('\n'), start = lines.findIndex(line => line.startsWith('    function ' + name + '('));
    assert.notEqual(start, -1, name);
    const end = lines[start].trimEnd().endsWith('}') ? start : lines.findIndex((line,i) => i > start && line === '    }');
    assert.ok(end >= start, name); vm.runInContext(lines.slice(start,end+1).join('\n'),context);
  }
  return context;
}
const row = (n, cls, ws = '7', output = 'HDMI-A-1') => ({
  address: addressForId(n), instanceId: 'generation-1/' + n, title: 'Document ' + n,
  appClass: cls, workspaceId: ws, monitorId: output,
});
const origin = row(10, 'editor', '1', 'eDP-1'), target = row(22, 'org.one.Viewer');
const app = { id: 'org.one.Viewer.desktop', name: 'Viewer', exec: 'viewer-one', startupClass: 'OneViewer' };
const other = { id: 'com.two.Viewer.desktop', name: 'Other viewer', exec: 'viewer-two' };
const result = { id: 'app-' + app.id, category: 'app', icon: 'image-viewer', title: app.name, actions: [{ data: { desktopId: app.id } }] };
const snapshot = clients => ({ kind: 'ready', value: { clients, activeAddress: origin.address,
  desktop: { outputs: [{ id: '0', name: 'eDP-1' }, { id: '1', name: 'HDMI-A-1' }],
    workspaces: [{ id: '1', monitor: 'eDP-1' }, { id: '7', monitor: 'HDMI-A-1' }] },
  mru: [origin.instanceId, ...clients.filter(c => c !== origin).map(c => c.instanceId)] } });

function fixture(clients = [origin, target], backend = 'hyprland') {
  const events = [], later = [], state = snapshot(clients);
  const qs = { screens: [{ name: 'eDP-1' }, { name: 'HDMI-A-1' }] };
  const hostKey = JSON.stringify(['eDP-1', 'right']);
  const popups = methods('shell/PopupManager', ['needsFocusGrab','afterHostHidden','settleHandoff','hostVisibility'], vm.createContext({
    hosts: [{ visibilityKey: hostKey, barWindow: {} }], children: [], visibleHosts: { spotlight: true },
    desktopHandoff: null, finishCapturePreparation() {}, close() {}, Qt: { callLater: cb => later.push(cb) },
  }));
  const backendCtx = vm.createContext({ preview: false, safeMode: false, foreign: backend !== 'hyprland',
    serial: 0, currentOverviewSnapshot: () => state, unavailableOverviewSnapshot: () => ({kind:'unavailable'}), canonicalAddress: a => a, finish() {}, addPending() {},
    dispatch(lua, legacy) { events.push(legacy); },
    compositor: { activationReady: true, focusWindow(address) {
      if (backend === 'denied') return false;
      const lib = backend === 'niri' ? Niri : backend === 'mango' ? Mango : Sway;
      events.push(...lib.focusWindowCommands(address).map(a => a.join(' '))); return true;
    } },
  });
  backendCtx.root = backendCtx;
  const hyprland = methods('services/Hyprland', ['newRequestId','activateWindow','dispatchExactFocus','findClient','activationSnapshot'], backendCtx);
  const services = { preview: false, safeMode: false, popups, hyprland, compositor: { capabilities: { desktop: true } } };
  const spot = vm.createContext({ services, Activation, Apps, Sources, Quickshell: qs,
    catalog: [app, other], outputName: 'eDP-1', visible: true, pending: false, session: { session: 1 },
    tr: key => key, error: '', close() { spot.visible = false; spot.session.session++; },
    remember() {}, reportFailure() {},
    launchCommand(argv, done) { events.push(argv.slice(-3).join(' ')); done({ ok: true }); },
    chooseWindows(theResult, windows) { spot.choices = Sources.windowChoiceResults(windows,theResult,id => 'Workspace ' + id); return true; },
  });
  methods('services/Spotlight', ['currentWindows','matchesFor','activateApp','handOff','switchToWindow','focusWindow'], spot);
  spot.openWindows = spot.currentWindows();
  const entry = { id: 'org.one.Viewer', startupClass: 'OneViewer', execute() { events.push('entry.execute'); } };
  const notification = vm.createContext({ preview: false, safeMode: false, hyprland, Policy, Activation, applicationCatalog: [app, other],
    DesktopEntries: { byId(id) { return entry.id === id ? entry : null; } },
    state: { history: [], popups: [] }, invoke(key, action) { events.push('sender.' + action); return true; },
    dismiss(key) { events.push('dismiss:' + key); },
  });
  notification.root = notification;
  methods('services/Notifications', ['desktopEntry','activationFor','activateSource'], notification);
  return { events, state, services, spot, notification, popups, qs, hostKey,
    hide(key = 'spotlight') { popups.hostVisibility(key, false); this.flush(); },
    flush() { while (later.length) later.shift()(); } };
}

for (const [backend, expected] of [['hyprland', 'focuswindow address:' + target.address],
  ['niri', Niri.focusWindowCommands(target.address)[0].join(' ')], ['sway', Sway.focusWindowCommands(target.address)[0].join(' ')],
  ['mango', Mango.focusWindowCommands(target.address)[0].join(' ')]]) {
  test(backend + ': one existing app on the second output receives exactly one directed focus after the overlay closes', () => {
    const f = fixture([origin, target], backend);
    assert.equal(f.popups.needsFocusGrab(), false, 'Spotlight owns its own grab, the bars must not compete');
    assert.equal(f.spot.activateApp(result, false), true);
    assert.deepEqual(f.events, []);
    f.flush(); assert.deepEqual(f.events, [], 'still fading');
    f.hide(); assert.deepEqual(f.events, [expected]); f.hide(); assert.deepEqual(f.events, [expected]);
  });
}
test('already on the exact active window: no compositor command or launch', () => {
  const f = fixture(); f.state.value.activeAddress = target.address;
  f.spot.activateApp(result, false); f.hide(); assert.deepEqual(f.events, []);
});
test('new application and explicit new window: one desktop launch, no workspace command', () => {
  for (const [rows, force] of [[[origin], false], [[origin, target], true]]) {
    const f = fixture(rows); f.spot.activateApp(result, force); f.hide();
    assert.deepEqual(f.events, ['gtk-launch -- ' + app.id]);
  }
});
test('two instances of the same app open a local choice; clicking a result focuses that instance, even if it moved', () => {
  const second = row(31, 'org.one.Viewer','1','eDP-1'), f = fixture([origin,target,second]);
  f.spot.activateApp(result, false); assert.deepEqual(f.events, []);
  assert.equal(f.spot.choices.length, 2);
  assert.match(f.spot.choices[0].subtitle, /HDMI-A-1 · Workspace 7/);
  const picked = f.spot.choices[1].actions[0].data;
  f.spot.switchToWindow(result, picked);
  second.workspaceId = '7'; second.monitorId = 'HDMI-A-1'; f.hide();
  assert.deepEqual(f.events, ['focuswindow address:' + second.address]);
});
test('same last component is not an identity: two Viewer desktop files, one foreign ID and ambiguous short classes', () => {
  const foreign = fixture([origin,row(22,'com.two.Viewer')]);
  foreign.spot.activateApp(result,false); foreign.hide();
  assert.deepEqual(foreign.events,['gtk-launch -- ' + app.id], 'launch requested app; never focus unrelated Viewer');
  const uncertain = fixture([origin,row(22,'Viewer')]);
  assert.equal(uncertain.spot.activateApp(result,false),false); uncertain.hide(); assert.deepEqual(uncertain.events,[]);
});
for (const kind of ['reused','unmapped','removed output','reopen','safe mode','closed','newer menu','offline','denied']) {
  test('drop a pending handoff without fallback: ' + kind, () => {
    const ref = {...target}; const f = fixture([origin,ref], kind === 'denied' ? 'denied' : 'hyprland');
    f.spot.activateApp(result,false);
    if (kind === 'reused') ref.instanceId = 'second-generation';
    if (kind === 'unmapped') ref.mapped = false;
    if (kind === 'removed output') f.state.value.desktop.outputs.pop();
    if (kind === 'reopen') { f.spot.visible = true; f.spot.session.session++; }
    if (kind === 'safe mode') f.services.safeMode = true;
    if (kind === 'closed') f.state.value.clients.pop();
    if (kind === 'offline') f.services.hyprland.compositor.activationReady = false;
    if (kind === 'newer menu') f.popups.hostVisibility(f.hostKey,true);
    f.hide(); assert.deepEqual(f.events,[]);
  });
}
test('a late-arriving app cancels a default launch; a missing cached instance does not become a launch', () => {
  const f = fixture([origin]); f.spot.activateApp(result,false); f.state.value.clients.push(target); f.hide(); assert.deepEqual(f.events,[]);
  const g = fixture(); g.state.value.clients.pop(); assert.equal(g.spot.activateApp(result,false),false);
  g.hide(); assert.deepEqual(g.events,[]);
});
test('a disconnected compositor retaining an old scene does not authorize an app launch', () => {
  const f = fixture([origin]); f.spot.activateApp(result, false);
  f.services.hyprland.compositor.activationReady = false; f.hide(); assert.deepEqual(f.events, []);
  const n = note({wireId:null}); assert.equal(f.notification.activateSource(n, null, ''),false);
  assert.deepEqual(f.events, []);
});
const note = additions => ({ key:'notice', receivedAt:55, app:'Viewer', desktopEntry:'org.one.Viewer',
  wireId:34,title:'Document 10',actions:[],...additions });
test('notification: live default is the only activation; follows the sender even with multiple browser windows', () => {
  const f = fixture([origin,target,row(31,'org.one.Viewer','1','eDP-1')]);
  f.popups.hostVisibility('spotlight',false); f.popups.hostVisibility(f.hostKey,true);
  const n = note({actions:[{key:'default'}]}); f.notification.state.history = [n];
  assert.equal(f.notification.activateSource(n,f.popups,f.hostKey),true);
  f.flush(); assert.deepEqual(f.events,[]); f.hide(f.hostKey);
  assert.deepEqual(f.events,['sender.default','dismiss:notice']);
});
test('notification with no action: one exact native instance, or exact installed desktop entry when genuinely absent', () => {
  for (const [rows, expected] of [[[origin,target], 'focuswindow address:' + target.address], [[origin], 'entry.execute']]) {
    const f=fixture(rows); const n=note({wireId:null}); f.notification.state.history=[n];
    assert.equal(f.notification.activateSource(n,null,''),true); assert.deepEqual(f.events,[expected,'dismiss:notice']);
  }
});
test('notification ties, foreign titles, unavailable source and spoofed entry/name never guess or launch', () => {
  const f=fixture([origin,target,row(31,'org.one.Viewer','1','eDP-1')]); const n=note({title:'Document 31'});
  assert.equal(f.notification.activateSource(n,null,''),false);
  assert.equal(f.notification.activateSource(note({desktopEntry:'no.such.ID',app:'editor'}),null,''),false);
  f.state.value.desktop.outputs.pop(); f.state.value.clients.pop();
  assert.equal(f.notification.activateSource(n,null,''),false);
  assert.equal(Activation.notificationTarget(n,null,{id:'org.one.Viewer'}),null);
  assert.deepEqual(f.events,[]);
});
test('notification closed/replaced or instance recycled during drawer exit: no action and no fallback', () => {
  for (const change of ['closed','replaced','instance','denied']) {
    const w={...target}, f=fixture([origin,w],change==='denied'?'denied':'hyprland'), n=note();
    f.popups.hostVisibility('spotlight',false); f.popups.hostVisibility(f.hostKey,true);
    f.notification.state.history=[n]; f.notification.activateSource(n,f.popups,f.hostKey);
    if (change==='closed') f.notification.state.history=[];
    if (change==='replaced') f.notification.state.history=[{...n,receivedAt:56}];
    if (change==='instance') w.instanceId+='-new';
    f.hide(f.hostKey); assert.deepEqual(f.events,[]);
  }
});
test('desktop lookup validates exact ID including names that actually end in .desktop; never executes a heuristic entry', () => {
  const id='org.telegram.desktop', entry={id}; assert.equal(Activation.exactDesktopEntry(id, () => entry),entry);
  assert.equal(Activation.exactDesktopEntry('org.telegram.desktop.desktop', () => entry),entry);
  assert.equal(Activation.exactDesktopEntry('Viewer', () => entry),null);
  assert.equal(Activation.exactDesktopEntry('../demo', () => entry),null);
});
