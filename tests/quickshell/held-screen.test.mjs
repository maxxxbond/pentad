import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
import * as Workspaces from '../../quickshell/logic/workspaces.mjs';

const source = readFileSync(new URL('../../quickshell/shell/HeldScreen.qml', import.meta.url), 'utf8');
const methods = [...source.matchAll(/^    function \w+\([^\n]*\) \{.*?^    \}/gms)].map(match => match[0]).join('\n');
const target = source.match(/readonly property var target: (.*)/)[1];

test('a dialog pins the fallback output after unplug, including replacement under the same name', () => {
  const [a, b, c] = ['A', 'B', 'C'].map(name => ({ name, id: name }));
  const state = { kind: 'ready', value: { focusedOutputId: 'A', outputs: [a, b, c] } };
  const hold = vm.createContext({ Workspaces, outputs: [a, b, c], active: true, held: null, hyprland: { state } });
  vm.runInContext(methods, hold, { timeout: 1000 });
  const screen = () => vm.runInContext(target, hold, { timeout: 1000 });
  hold.sync();
  state.value.focusedOutputId = 'B';
  assert.equal(screen(), a);
  hold.outputs = [b, c]; hold.sync();
  state.value.focusedOutputId = 'C';
  assert.equal(screen(), b);
  const replacement = { name: 'C', id: 'C' };
  hold.outputs = [replacement, b]; hold.sync();
  assert.equal(screen(), b);
  hold.outputs = [replacement]; hold.sync();
  assert.equal(screen(), replacement);
  hold.outputs = []; hold.sync();
  assert.equal(screen(), null);
  hold.outputs = [b, c]; hold.sync();
  state.value.focusedOutputId = 'B';
  assert.equal(screen(), c);
  hold.active = false; hold.sync();
  assert.equal(screen(), b);
  hold.active = true; hold.sync();
  assert.equal(screen(), b);
});
