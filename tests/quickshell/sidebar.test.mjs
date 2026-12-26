import test from 'node:test';
import assert from 'node:assert/strict';
import { toolPlacement } from '../../quickshell/logic/sidebar.mjs';
import { placementsForSlot } from '../../quickshell/logic/placement.mjs';
import { defaults } from '../../quickshell/logic/config.mjs';
import { validateManifest } from '../../quickshell/logic/plugin-manifest.mjs';
import { readFile, readdir } from 'node:fs/promises';

const widgetsDir = new URL('../../quickshell/widgets/', import.meta.url);
const catalog = {};
for (const name of await readdir(widgetsDir)) {
  const manifest = JSON.parse(await readFile(new URL(`${name}/manifest.json`, widgetsDir), 'utf8'));
  catalog[manifest.id] = { manifest };
}

test('the left panel draws no widget on a clean install, nor from an older or edited layout', () => {
  assert.deepEqual(placementsForSlot(defaults.layout.widgets, catalog, 'sidebar-left'), []);
  const old = ['workspaces', 'weather', 'chat', 'telemetry', 'unknown'].flatMap(name => [
    { instanceId: name + '-1', moduleId: 'pentad.' + name, slot: 'sidebar-left', enabled: true, settings: {} },
    { instanceId: name + '-2', moduleId: 'pentad.' + name, slot: 'sidebar-left', enabled: true, settings: { _zones: ['left-menu'] } },
  ]);
  assert.deepEqual(placementsForSlot(old, catalog, 'sidebar-left'), []);
});

test('an open tool reads its own stored settings, from the placement that is on first', () => {
  const widgets = [
    { instanceId: 'chat-off', moduleId: 'pentad.chat', slot: 'sidebar-left', enabled: false },
    { instanceId: 'chat-main', moduleId: 'pentad.chat', slot: 'sidebar-left', enabled: true },
    { instanceId: 'units-off', moduleId: 'pentad.units', slot: 'sidebar-left', enabled: false },
  ];
  assert.equal(toolPlacement(widgets, 'pentad.chat').instanceId, 'chat-main');
  assert.equal(toolPlacement(widgets, 'pentad.units').instanceId, 'units-off');
  assert.equal(toolPlacement(widgets, 'pentad.json'), null);
  assert.equal(toolPlacement(widgets, ''), null);
  assert.equal(toolPlacement(undefined, 'pentad.chat'), null);
});

test('the workspaces widget has a menu to stand in', () => {
  const { manifest } = catalog['pentad.workspaces'];
  assert.equal(validateManifest(manifest, { slot: 'sidebar-right' }).ok, true);
});
