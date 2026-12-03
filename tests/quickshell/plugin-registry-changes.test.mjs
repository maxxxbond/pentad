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
    safeMode: false, catalog: {}, errors: {}, revision: 0, widgetCatalogs: {}, Catalogs,
    Rules: { validateManifest: () => ({ ok: true }) },
    changeNotice: { restart: () => events.push('restart') },
    changed: () => events.push('changed'),
    pluginLoadFailed: (id, message) => events.push({ id, message }),
  });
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
