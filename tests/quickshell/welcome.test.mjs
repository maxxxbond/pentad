import test from 'node:test';
import assert from 'node:assert/strict';
import { clampStep, shortcuts, shouldWelcome, stepItems, steps } from '../../quickshell/logic/welcome.mjs';
import { pages } from '../../quickshell/logic/settings-catalog.mjs';
import { parseDocument } from '../../quickshell/logic/config.mjs';

const ready = { kind: 'ready' };
const fresh = () => ({
  documentStates: { interface: ready, theme: ready, layout: ready },
  revisions: { interface: null, theme: null, layout: null },
  documents: { interface: {} },
});

test('the tour opens only on a fresh start', () => {
  assert.equal(shouldWelcome(fresh()), true);
  const loading = fresh();
  loading.documentStates.theme = { kind: 'loading' };
  assert.equal(shouldWelcome(loading), false, 'waits until every file is read');
  const existing = fresh();
  existing.revisions.layout = 'abc';
  assert.equal(shouldWelcome(existing), false, 'an existing setup never sees it');
  const done = fresh();
  done.documents.interface = { welcomed: true };
  assert.equal(shouldWelcome(done), false);
  assert.equal(shouldWelcome(null), false);
});

test('every setting a step shows exists in the settings catalog', () => {
  for (const step of steps) assert.equal(stepItems(step, pages).length, step.items.length, step.id);
  assert.deepEqual(stepItems(steps[1], pages).map(item => item.key), ['appearance', 'lightFrom', 'darkFrom', 'accent']);
  assert.equal(clampStep(99), steps.length - 1);
  assert.equal(clampStep(-1), 0);
  assert.ok(shortcuts.every(item => item.keys.length > 0 && item.label));
});

test('the interface document accepts the welcome flag', () => {
  assert.equal(parseDocument('interface', JSON.stringify({ welcomed: true })).ok, true);
  assert.equal(parseDocument('interface', JSON.stringify({ welcomed: 'yes' })).ok, false);
});
