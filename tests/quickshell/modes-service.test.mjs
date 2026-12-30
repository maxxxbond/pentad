// Exercise the adapter's actual JavaScript with revision-checked Config-shaped fakes. This
// runs no Qt, compositor, helper or app. The QML fixture separately checks object bindings.
import test from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { readFileSync, readdirSync } from 'node:fs';
import * as Model from '../../quickshell/logic/modes.mjs';
import * as Presets from '../../quickshell/logic/layout-presets.mjs';
import { defaults, parseDocument } from '../../quickshell/logic/config.mjs';

const source = readFileSync(new URL('../../quickshell/services/Modes.qml', import.meta.url), 'utf8');
const notificationsSource = readFileSync(new URL('../../quickshell/services/Notifications.qml', import.meta.url), 'utf8');
const clone = value => JSON.parse(JSON.stringify(value));
function methodAt(offset, qml = source) {
  const start = qml.indexOf('function ', offset), open = qml.indexOf('{', start);
  let end = open + 1, depth = 1;
  for (; depth && end < qml.length; end++) {
    if (qml[end] === '{') depth++;
    if (qml[end] === '}') depth--;
  }
  return qml.slice(start, end);
}

function notificationMethod(name, root) {
  return vm.runInNewContext('(' + methodAt(notificationsSource.indexOf('function ' + name + '('), notificationsSource) + ')', root);
}
function harness() {
  const queue = [], writes = [], launches = [], reports = [], reloads = [];
  let serial = 0, failure = 0, uncertain = false;
  const docs = clone(defaults);
  docs.layout = parseDocument('layout', JSON.stringify(docs.layout)).value;
  docs.notifications.dnd = true;
  docs.modes.items.push(Model.parseMode({ id: 'desk', name: 'Desk', wallpaper: '/pictures/desk.png',
    layout: 'quiet', dnd: 'off', apps: ['org.example.Editor.desktop'] }));
  const catalog = {};
  const directory = new URL('../../quickshell/widgets/', import.meta.url);
  for (const name of readdirSync(directory)) {
    const manifest = JSON.parse(readFileSync(new URL(name + '/manifest.json', directory), 'utf8'));
    catalog[manifest.id] = { manifest };
  }
  const root = {
    Model, Presets, Date, Object, Array, JSON, Qt: { callLater: callback => queue.push(callback) },
    config: { documents: docs, preview: false, settled: true, documentStates: {},
      reload(name) { reloads.push(name); }, save(name, value) {
        const id = 'write-' + (++serial), fail = serial === failure;
        const parsed = parseDocument(name, JSON.stringify(value));
        assert.equal(parsed.ok, true, name + ': ' + parsed.message);
        writes.push({ name, value: clone(parsed.value) });
        queue.push(() => {
          if (!fail || uncertain) this.documents[name] = clone(parsed.value);
          root.afterWrite?.(name);
          root.reply(id, { ok: !fail, reason: fail ? 'conflict' : 'ok' });
        });
        return id;
      } },
    plugins: { catalog }, i18n: { text: source => source },
    preview: false, safeMode: false, pendingId: '', pendingKind: '', preparing: false,
    nativeBusy: false, waitingDnd: false, waitingForDocuments: false, startupChecked: false, lastError: '', skipped: [], launchPending: [],
    queuedDnd: null, workers: [], runState: null, pictureExists: true,
    commandFinished(ok) { reports.push(ok); queue.push(() => root.drainDnd()); },
    notifications: { savedDnd: true, modeDnd: 'leave', restoreComplete: true, saving: false,
      applyModeDnd(value) { this.savedDnd = value.saved; this.modeDnd = value.policy; },
      persistModeDnd(enabled) { return root.config.save('notifications', Object.assign({}, root.config.documents.notifications, { dnd: enabled })); },
      reportModeProblem() {} },
  };
  root.wallpaper = { save: value => root.config.save('wallpaper', value) };
  root.root = root;
  Object.defineProperties(root, {
    document: { get: () => root.config.documents.modes }, items: { get: () => root.document.items },
    state: { get: () => root.config.documents['mode-state'] }, activeId: { get: () => root.state.activeId },
    layouts: { get: () => Presets.allPresets(root.config.documents.layout.presets) },
    allowed: { get: () => !root.preview && !root.safeMode && !root.config.preview },
    loadingDocuments: { get: () => !!root.loading },
    writable: { get: () => root.allowed && !root.loading },
    busy: { get: () => !!root.pendingId || root.preparing || root.nativeBusy || root.waitingDnd || root.waitingForDocuments },
    recovering: { get: () => !!root.state.pending },
  });
  const context = vm.createContext(root);
  for (const match of source.matchAll(/^    function (\w+)\(/gm))
    root[match[1]] = vm.runInContext('(' + methodAt(match.index) + ')', context);
  root.reply = vm.runInContext('(' + methodAt(source.indexOf('function onCommandFinished')) + ')', context);
  root.manualDndRequested = vm.runInContext('(' + methodAt(source.indexOf('function onManualDndRequested')) + ')', context);
  root.installed = () => [{ id: 'org.example.Editor.desktop', exec: 'example-editor' }];
  root.windows = () => [];
  root.request = (payload, done) => queue.push(() => {
    if (payload.operation === 'launch') launches.push(...payload.apps);
    done(payload.operation === 'picture' ? { ok: root.pictureExists } : { ok: true, skipped: [] });
  });
  function flush() {
    let remaining = 100;
    while (queue.length) {
      assert.ok(remaining-- > 0, 'adapter settles without a loop');
      queue.shift()();
    }
  }
  return { root, flush, writes, launches, reports, reloads,
    failAt(index, lostReply = false) { failure = index; uncertain = lostReply; } };
}

test('adapter journals before effects and restores through parsed Config documents', () => {
  const h = harness(), r = h.root, original = clone(r.current());
  assert.equal(r.turnOn('desk'), true);
  assert.equal(h.writes.length, 0, 'the picture check precedes the journal');
  h.flush();
  assert.deepEqual(h.writes.map(write => write.name), ['mode-state', 'wallpaper', 'layout', 'mode-state']);
  assert.equal(r.activeId, 'desk');
  assert.deepEqual(clone(r.state.snapshot), original);
  assert.ok(r.state.set.layout, 'Config normalization must keep the expected layout');
  assert.deepEqual(h.launches, ['org.example.Editor.desktop']);
  r.turnOff(); h.flush();
  assert.deepEqual(clone(r.current()), original);
  assert.deepEqual(clone(r.state), Model.idleState());
  assert.deepEqual(h.launches, ['org.example.Editor.desktop'], 'off never launches or closes apps');
});

test('every failed write and lost reply leaves a recoverable original snapshot', () => {
  for (const lostReply of [false, true]) for (const edge of [1, 2, 3, 4]) {
    const h = harness(), r = h.root, original = clone(r.current());
    h.failAt(edge, lostReply);
    r.turnOn('desk'); h.flush();
    assert.ok(r.lastError);
    assert.equal(r.busy, false);
    if (r.recovering || r.activeId) {
      // Reconstruct the ephemeral overlay exactly as a shell restart does.
      r.notifications.modeDnd = 'leave';
      r.startupChecked = false;
      r.startup(); h.flush();
      assert.equal(r.recovering, false);
      r.turnOff(); h.flush();
    }
    assert.deepEqual(clone(r.current()), original, 'write edge ' + edge + ', lost reply ' + lostReply);
    assert.deepEqual(h.launches, [], 'recovery never launches twice');
  }
});

test('off failures can resume after a restart without losing the snapshot or hand edits', () => {
  for (const edge of [1, 2, 3, 4]) {
    const h = harness(), r = h.root, original = clone(r.current());
    r.turnOn('desk'); h.flush();
    r.config.documents.wallpaper = Object.assign({}, r.config.documents.wallpaper, { fill: 'fit' });
    const handPicture = clone(r.config.documents.wallpaper);
    h.failAt(h.writes.length + edge);
    r.turnOff(); h.flush();
    if (r.state.pending) { r.notifications.modeDnd = 'leave'; r.startupChecked = false; r.startup(); h.flush(); }
    else if (r.activeId) { r.turnOff(); h.flush(); }
    assert.deepEqual(clone(r.current()), Object.assign({}, original, { wallpaper: handPicture }));
  }
});

test('manual DND edits wait for the notification archive before committing', () => {
  const h = harness(), r = h.root;
  r.turnOn('study'); h.flush();
  const before = h.writes.length;
  r.saveState(Model.planDndEdit(r.state, r.current(), false), 'journal'); h.flush();
  assert.deepEqual(h.writes.slice(before).map(write => write.name), ['mode-state', 'notifications', 'mode-state']);
  assert.equal(r.state.policy, 'leave');
  assert.equal(r.config.documents.notifications.dnd, false);
  r.turnOff(); h.flush();
  assert.equal(r.notifications.savedDnd, false);
});

test('a DND switch request is retained during a configuration reload', () => {
  const { root, flush } = harness();
  root.turnOn('study'); flush();
  root.loading = true;
  root.manualDndRequested(false);
  assert.equal(root.queuedDnd, false);
  assert.equal(root.notifications.modeDnd, 'on');
  root.loading = false;
  root.drainDnd(); flush();
  assert.equal(root.config.documents.notifications.dnd, false);
  assert.equal(root.notifications.modeDnd, 'leave');
});

test('a concurrent notification history save finishes before the mode writes the manual switch', () => {
  const h = harness(), r = h.root;
  r.turnOn('study'); h.flush();
  r.notifications.saving = true;
  r.saveState(Model.planDndEdit(r.state, r.current(), false), 'journal'); h.flush();
  assert.equal(r.waitingDnd, true);
  assert.equal(r.busy, true);
  assert.equal(r.state.pending.next.policy, 'leave');
  r.notifications.saving = false;
  r.reply('unrelated-history-save', { ok: true }); h.flush();
  assert.equal(r.busy, false);
  assert.equal(r.state.pending, null);
  assert.equal(r.config.documents.notifications.dnd, false);
});

test('a failed DND archive write keeps the switch and can recover a lost successful reply', () => {
  const h = harness(), r = h.root;
  r.turnOn('study'); h.flush();
  h.failAt(h.writes.length + 2, true);
  r.saveState(Model.planDndEdit(r.state, r.current(), false), 'journal');
  h.flush();
  assert.equal(r.notifications.savedDnd, true);
  assert.equal(r.notifications.modeDnd, 'on');
  assert.equal(r.config.documents.notifications.dnd, false);
  assert.ok(h.reloads.includes('notifications'));
  assert.equal(r.retry(), true);
  h.flush();
  assert.equal(r.state.pending, null);
  assert.equal(r.notifications.savedDnd, false);
});

test('a DND retry after an archive conflict preserves the reloaded notification history', () => {
  const reloaded = { dnd: true, records: [{ key: 'other' }] };
  let written;
  const notices = { saving: false, persistenceDisabled: true, restoreComplete: true, preview: false, safeMode: false,
    saveDebounce: { stop() {} }, saveQueued: false, modeDndPending: false, localRevision: 1, saveRevision: 0, expectedSaveId: '',
    controller: { archive: () => ({ dnd: true, records: [] }) },
    config: { documentStates: { notifications: { kind: 'ready' } }, documents: { notifications: reloaded },
      save(name, value) { assert.equal(name, 'notifications'); written = clone(value); return 'write'; } } };
  notices.saveArchive = notificationMethod('saveArchive', notices);
  assert.equal(notificationMethod('persistModeDnd', notices)(false), 'write');
  assert.deepEqual(written, { dnd: false, records: reloaded.records });
});

test('a mode pausing the saved switch does not swallow snoozing an automatic DND reason', () => {
  for (const reason of ['game', 'focus-session', 'schedule']) {
    const requests = [];
    const notices = { controller: {}, modeDnd: 'off', state: { focus: true }, focus: { reason },
      snoozed: '', manualDndRequested: enabled => requests.push(enabled) };
    notices.root = notices;
    notificationMethod('toggleDnd', notices)(false);
    assert.equal(notices.snoozed, reason);
    assert.deepEqual(requests, [false]);
  }
});

test('an externally replaced journal stops further effects and leaves the new state alone', () => {
  const h = harness(), r = h.root;
  r.afterWrite = name => {
    if (name === 'wallpaper') r.config.documents['mode-state'] = Model.idleState();
  };
  r.turnOn('desk'); h.flush();
  assert.deepEqual(h.writes.map(write => write.name), ['mode-state', 'wallpaper']);
  assert.deepEqual(r.state, Model.idleState());
});

test('a file watcher reload between effects pauses the journal without dropping the activation', () => {
  const { root, flush, reports, launches } = harness();
  root.afterWrite = name => {
    if (name === 'wallpaper') root.loading = true;
  };
  root.turnOn('desk'); flush();
  assert.equal(root.waitingForDocuments, true);
  assert.equal(root.recovering, true);
  assert.deepEqual(reports, []);
  root.loading = false;
  root.advance(); flush();
  assert.deepEqual(reports, [true]);
  assert.deepEqual(launches, ['org.example.Editor.desktop']);
});

test('preview and safe mode deny writes, apps and resource probes', () => {
  for (const flag of ['preview', 'safeMode']) {
    const h = harness(), r = h.root;
    r[flag] = true;
    assert.equal(r.turnOn('desk'), false);
    assert.equal(r.turnOff(), false);
    assert.equal(r.put(Model.defaults.items[0]), false);
    assert.equal(r.retry(), false);
    h.flush();
    assert.equal(h.writes.length, 0);
    assert.equal(h.launches.length, 0);
  }
});

test('an exact mode ID wins over another mode’s name', () => {
  const h = harness(), r = h.root;
  r.config.documents.modes.items[0].name = 'study';
  r.config.documents.modes.items[2].name = 'Reading';
  assert.equal(r.turnOn('study'), true);
  h.flush();
  assert.equal(r.activeId, 'study');
});

test('switching layouts applies the next preset to the released arrangement', () => {
  const { root, flush } = harness();
  const original = clone(root.current().layout);
  root.config.documents.modes.items.find(mode => mode.id === 'work').layout = 'monitor';
  root.turnOn('work'); flush();
  assert.notDeepEqual(clone(root.current().layout), original);
  root.turnOn('study'); flush();
  const expected = Presets.applyPreset(original, root.plugins.catalog, 'quiet', []);
  assert.deepEqual(clone(root.current().layout), expected);
});

test('off restores per-output pictures even after active definitions and presets are replaced', () => {
  const { root, flush } = harness();
  root.config.documents.wallpaper = Object.assign({}, root.config.documents.wallpaper,
    { path: '/pictures/original.png', outputs: { 'Output-1': '/pictures/other.png' }, rotate: '1d', fill: 'fit' });
  root.config.documents.modes.items.find(mode => mode.id === 'desk').layout = 'saved-1';
  const preset = { id: 'saved-1', name: 'Desk', zones: { right: [{ moduleId: 'pentad.clock' }] } };
  const layout = root.config.documents.layout;
  root.config.documents.layout = parseDocument('layout', JSON.stringify({ ...layout, presets: [preset] })).value;
  const original = clone(root.current());
  root.turnOn('desk'); flush();
  assert.deepEqual(clone(root.current().wallpaper.outputs), {});
  root.config.documents.modes = { schemaVersion: 1, items: [] };
  const restored = { ...preset, id: 'saved-2', name: 'Restored' };
  root.config.documents.layout = parseDocument('layout', JSON.stringify({ ...root.config.documents.layout, presets: [restored] })).value;
  const presets = clone(root.config.documents.layout.presets);
  root.turnOff(); flush();
  assert.deepEqual(clone(root.current()), original);
  assert.deepEqual(clone(root.config.documents.layout.presets), presets);
});

test('missing resources are named independently and the available parts still apply', () => {
  const h = harness(), r = h.root, original = clone(r.current());
  r.pictureExists = false;
  r.installed = () => [];
  r.config.documents.modes.items.find(item => item.id === 'desk').layout = 'removed-preset';
  r.turnOn('desk'); h.flush();
  assert.deepEqual(clone(r.skipped).map(item => item.part), ['wallpaper', 'layout', 'apps']);
  assert.deepEqual(clone(r.current().wallpaper), original.wallpaper);
  assert.deepEqual(clone(r.current().layout), original.layout);
  assert.equal(r.notifications.modeDnd, 'off');
  assert.equal(r.activeId, 'desk');
  assert.deepEqual(h.launches, []);
});
