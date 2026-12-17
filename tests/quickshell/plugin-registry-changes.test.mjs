import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
import { parseCatalog } from '../../quickshell/logic/i18n.mjs';
import * as Catalogs from '../../quickshell/logic/widget-catalog.mjs';

const source = readFileSync(new URL('../../quickshell/services/Plugins.qml', import.meta.url), 'utf8');
const registerManifest = /^    function registerManifest\([^\n]*\) \{.*?^    \}/ms.exec(source)[0];
const setWidgetCatalog = /^    function setWidgetCatalog\([^\n]*\) \{.*?^    \}/ms.exec(source)[0];
const loadText = /^    function loadText\([^\n]*\) \{.*?^    \}/ms.exec(source)[0];

function registry() {
  const events = [];
  const warnings = [];
  const context = vm.createContext({
    console: { warn: message => warnings.push(message) },
    safeMode: false, builtinEntries: [], controllers: {}, services: {}, sourceRevision: 0, sources: [], catalog: {}, errors: {}, revision: 0, widgetCatalogs: {}, Catalogs,
    Rules: { validateManifest: () => ({ ok: true }) },
    changeNotice: { restart: () => events.push('restart') },
    changed: () => events.push('changed'),
    pluginLoadFailed: (id, message) => events.push({ id, message }),
  });
  context.registry = context;
  const extra = [...source.matchAll(/^    function (?:entryFor|reconcile|refreshSources|removeSource)\([^\n]*\) \{.*?^    \}/gms)].map(match => match[0]);
  vm.runInContext(extra.join('\n'), context, { timeout: 1000 });
  vm.runInContext(registerManifest, context, { timeout: 1000 });
  vm.runInContext(loadText, context, { timeout: 1000 });
  vm.runInContext(setWidgetCatalog, context, { timeout: 1000 });
  return { context, events, warnings };
}

test('a burst of manifest loads schedules one change notice instead of emitting per manifest', () => {
  const { context, events } = registry();
  for (const id of ['pentad.clock', 'pentad.telemetry', 'pentad.tools'])
    assert.equal(context.registerManifest({ id, controller: '' }, 'file:///' + id + '/', true).ok, true);
  assert.equal(context.revision, 3);
  assert.deepEqual(Object.keys(context.catalog), ['pentad.clock', 'pentad.telemetry', 'pentad.tools']);
  assert.deepEqual(events, ['restart', 'restart', 'restart']);
});

test('the change notice is a single-shot timer that emits changed()', () => {
  const timer = /property Timer changeNotice: Timer \{([^}]*)\}/.exec(source)?.[1] || '';
  assert.match(timer, /onTriggered: registry\.changed\(\)/);
  assert.doesNotMatch(timer, /repeat: true/);
});

test('a rejected manifest neither changes the catalog nor schedules a notice', () => {
  const { context, events } = registry();
  context.Rules.validateManifest = () => ({ ok: false, errors: ['bad'] });
  assert.equal(context.registerManifest({ id: 'pentad.bad' }, 'file:///bad/', true).ok, false);
  assert.equal(context.revision, 0);
  assert.deepEqual(events, []);
});

test('fixing a manifest clears only that plugin error and registers the recovered widget', () => {
  const { context, warnings } = registry();
  context.loadText('{broken', 'file:///broken/', false);
  assert.equal(warnings.length, 1, 'the log names the folder and the reason');
  assert.match(warnings[0], /^Widget manifest file:\/\/\/broken\/manifest\.json: \S/);
  context.loadText('{broken', 'file:///builtin/', true);
  assert.equal(warnings.length, 1, 'built-in manifests are checked by the build');
  delete context.errors['file:///builtin/'];
  context.loadText('{other', 'file:///other/', false);
  assert.ok(context.errors['file:///broken/']);
  assert.ok(context.errors['file:///other/']);
  context.loadText(JSON.stringify({ id: 'example.fixed' }), 'file:///broken/', false);
  assert.equal(context.errors['file:///broken/'], undefined);
  assert.ok(context.errors['file:///other/']);
  assert.equal(context.catalog['example.fixed'].baseUrl, 'file:///broken/');
});

// An external widget's own translations: the catalog file and the manifest load in either order.
const greeting = { id: 'example.greeting', name: 'Greeting', controller: '', settingsFields: [{ key: 'name', kind: 'text', label: 'Name' }] };
const pseudo = parseCatalog('xx', JSON.stringify({ messages: { Greeting: '[Greeting]', Name: '[Name]' } }));

test("an external widget's catalog translates its manifest whichever file loads first", () => {
  for (const catalogFirst of [true, false]) {
    const { context } = registry();
    const base = 'file:///plugins/example.greeting/';
    if (catalogFirst) context.setWidgetCatalog(base, pseudo);
    assert.equal(context.registerManifest(greeting, base, false).ok, true);
    if (!catalogFirst) {
      assert.equal(context.catalog['example.greeting'].manifest.name, 'Greeting');
      assert.equal(context.catalog['example.greeting'].catalog, null);
      context.setWidgetCatalog(base, pseudo);
    }
    const entry = context.catalog['example.greeting'];
    assert.equal(entry.manifest.name, '[Greeting]', `catalog first: ${catalogFirst}`);
    assert.equal(entry.manifest.settingsFields[0].label, '[Name]');
    assert.equal(entry.source, greeting, 'the manifest as written is kept');
    assert.equal(greeting.name, 'Greeting');
    assert.equal(entry.catalog, pseudo);
    // A manifest edited while the shell runs keeps its translations.
    assert.equal(context.registerManifest(Object.assign({}, greeting, { version: '1.0.1' }), base, false).ok, true);
    assert.equal(context.catalog['example.greeting'].manifest.name, '[Greeting]');
  }
});

test('switching back to English drops the translations and notifies once per change', () => {
  const { context, events } = registry();
  const base = 'file:///plugins/example.greeting/';
  context.registerManifest(greeting, base, false);
  context.setWidgetCatalog(base, null);
  assert.equal(context.revision, 1, 'no catalog before and none now: nothing changed');
  context.setWidgetCatalog(base, pseudo);
  context.setWidgetCatalog(base, null);
  assert.equal(context.catalog['example.greeting'].manifest.name, 'Greeting');
  assert.equal(context.catalog['example.greeting'].catalog, null);
  assert.equal(context.revision, 3);
  assert.deepEqual(events, ['restart', 'restart', 'restart']);
});

test('built-in widgets and other folders never take a widget catalog', () => {
  const { context } = registry();
  context.setWidgetCatalog('file:///builtin/clock/', pseudo);
  context.registerManifest(Object.assign({}, greeting, { id: 'pentad.clock' }), 'file:///builtin/clock/', true);
  context.registerManifest(Object.assign({}, greeting, { id: 'example.other' }), 'file:///plugins/other/', false);
  assert.equal(context.catalog['pentad.clock'].manifest.name, 'Greeting');
  assert.equal(context.catalog['pentad.clock'].catalog, null);
  context.setWidgetCatalog('file:///builtin/clock/', pseudo);
  assert.equal(context.catalog['pentad.clock'].manifest.name, 'Greeting');
  assert.equal(context.catalog['example.other'].manifest.name, 'Greeting');
});

test('a valid rename retires the old external id and routes translation changes to the new one', () => {
  const { context } = registry();
  const base = 'file:///widgets/greeting/';
  context.registerManifest(greeting, base, false);
  context.registerManifest({ ...greeting, id: 'example.neighbor' }, 'file:///widgets/neighbor/', false);
  context.loadText('{unfinished', base, false);
  assert.ok(context.catalog[greeting.id], 'keep the last valid copy while an edit is incomplete');
  context.loadText(JSON.stringify({ ...greeting, id: 'example.hello' }), base, false);
  assert.deepEqual(Object.keys(context.catalog).sort(), ['example.hello', 'example.neighbor']);
  context.setWidgetCatalog(base, pseudo);
  assert.equal(context.catalog['example.hello'].manifest.name, '[Greeting]');
  assert.equal(context.catalog['example.neighbor'].manifest.name, 'Greeting');
});

test('a bundled id wins regardless of the order in which the readers finish', () => {
  const builtin = { ...greeting, controller: 'Clock.qml' };
  for (const first of ['external', 'index', 'builtin']) {
    const { context } = registry();
    const register = () => context.registerManifest(builtin, 'file:///builtin/', true);
    const external = () => context.registerManifest(greeting, 'file:///widgets/old/', false);
    if (first === 'external') assert.equal(external().ok, true);
    if (first === 'builtin') assert.equal(register().ok, true);
    context.builtinEntries = [{ id: greeting.id, path: 'widgets/example/manifest.json' }];
    assert.equal(external().ok, false, first);
    assert.equal(register().ok, true, first);
    assert.equal(context.catalog[greeting.id].builtin, true);
    assert.equal(context.registerManifest({ ...builtin, controller: 'Next.qml' }, 'file:///builtin/', true).ok, false);
    assert.equal(context.catalog[greeting.id].manifest.controller, 'Clock.qml');
  }
});

test('a delayed list response cannot restore outdated sources after refresh', () => {
  const { context } = registry();
  const replies = [];
  context.sourceRequest = (payload, done) => {
    assert.ok(['list', 'remove'].includes(payload.operation));
    replies.push(done);
  };
  context.refreshSources();
  context.refreshSources();
  replies[1]({ ok: true, widgets: [{ id: 'example.new' }] });
  replies[0]({ ok: true, widgets: [{ id: 'example.old' }] });
  assert.deepEqual(context.sources, [{ id: 'example.new' }]);
  context.refreshSources();
  replies[2]({ ok: false, reason: 'timeout' });
  assert.deepEqual(context.sources, [{ id: 'example.new' }]);
  context.refreshSources();
  replies[3]({ ok: true, widgets: [{ id: 'example.new' }, { id: 'example.remove' }] });
  context.removeSource('example.remove');
  replies[4]({ ok: true });
  replies[5]({ ok: false, reason: 'timeout' });
  assert.deepEqual(context.sources, [{ id: 'example.new' }]);
  context.refreshSources();
  replies[6]({ ok: true, widgets: [] });
  assert.equal(context.sources.length, 0);
});

test('controller reconciliation retires replaced owners once and retries failed creation', () => {
  const { context } = registry();
  const destroyed = [];
  const placement = { instanceId: 'clock-1', moduleId: 'example.clock', slot: 'system', enabled: true, settings: {} };
  const manifest = { ...greeting, id: placement.moduleId, controller: 'Controller.qml' };
  context.Rules.validateSettings = (_manifest, settings) => ({ ok: true, settings });
  context.Component = { Ready: 1 };
  const ready = { status: 1, createObject: (_owner, props) => ({ ...props, destroy() { destroyed.push(this); } }) };
  context.Qt = { createComponent: () => ready };
  context.registerManifest(manifest, 'file:///old/', false);
  context.reconcile([placement]);
  const first = context.controllers[placement.instanceId];
  context.reconcile([{ ...placement, settings: { size: 2 } }]);
  assert.equal(context.controllers[placement.instanceId], first);
  assert.equal(first.settings.size, 2);
  context.registerManifest(manifest, 'file:///bundle/', true);
  context.reconcile([placement]);
  const next = context.controllers[placement.instanceId];
  assert.equal(next.entry.baseUrl, 'file:///bundle/');
  assert.deepEqual(destroyed, [first]);
  const other = { ...placement, moduleId: 'example.other' };
  context.registerManifest({ ...manifest, id: other.moduleId }, 'file:///other/', false);
  context.Qt.createComponent = () => ({ status: 3 });
  context.reconcile([other]);
  assert.deepEqual(destroyed, [first, next]);
  context.Qt.createComponent = () => ({ status: 1, createObject: () => null });
  context.reconcile([other]);
  assert.deepEqual(Object.keys(context.controllers), []);
  context.Qt.createComponent = () => ready;
  context.reconcile([other]);
  const recovered = context.controllers[other.instanceId];
  assert.equal(recovered.moduleId, other.moduleId);
  context.reconcile([]);
  context.reconcile([]);
  assert.deepEqual(destroyed, [first, next, recovered]);
});
