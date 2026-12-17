import test from 'node:test';
import assert from 'node:assert/strict';
import { byKey, itemKey, keyedSteps, signature, uniqueKeys } from '../../quickshell/logic/live-lists.mjs';

function apply(current, steps) {
  const rows = current.slice();
  for (const step of steps) {
    if (step.op === 'remove') rows.splice(step.index, 1);
    else if (step.op === 'move') rows.splice(step.to, 0, rows.splice(step.from, 1)[0]);
    else rows.splice(step.index, 0, step.key);
  }
  return rows;
}

test('keyed steps turn any key list into any other and keep surviving rows', () => {
  const cases = [
    [[], ['a', 'b']], [['a', 'b'], []], [['a', 'b', 'c'], ['a', 'b', 'c']],
    [['a', 'b', 'c'], ['c', 'b', 'a']], [['a', 'b'], ['a', 'x', 'b']], [['a', 'b', 'c', 'd'], ['d', 'x', 'b']],
  ];
  for (const [from, to] of cases) {
    const steps = keyedSteps(from, to);
    assert.deepEqual(apply(from, steps), to);
    assert.equal(steps.filter((step) => step.op === 'insert').length, to.filter((key) => !from.includes(key)).length);
  }
  assert.deepEqual(keyedSteps(['a', 'b', 'c'], ['a', 'b', 'c']), []);
  // A device found during a search adds one row; the paired rows above it stay as they are.
  assert.deepEqual(keyedSteps(['phone', 'buds'], ['phone', 'buds', 'watch']), [{ op: 'insert', index: 2, key: 'watch' }]);
});

test('random key lists always reach their target', () => {
  let seed = 7;
  const random = () => (seed = (seed * 1103515245 + 12345) % 2147483648) / 2147483648;
  const pool = 'abcdefghij'.split('');
  const pick = () => pool.filter(() => random() < 0.5).sort(() => random() - 0.5);
  for (let i = 0; i < 300; i++) {
    const from = pick(); const to = pick();
    assert.deepEqual(apply(from, keyedSteps(from, to)), to);
  }
});

test('signature ignores skipped fields and live handles but sees real changes', () => {
  class Handle {}
  const a = { kind: 'ready', value: { list: [{ id: 'x', bars: 3, network: new Handle() }] } };
  const b = { kind: 'ready', value: { list: [{ id: 'x', bars: 3, network: new Handle() }] } };
  assert.equal(signature(a, ['network']), signature(b, ['network']));
  assert.equal(signature(a), signature(b));
  assert.notEqual(signature(a), signature({ kind: 'ready', value: { list: [{ id: 'x', bars: 2 }] } }));
  assert.equal(signature(undefined), signature(null));
});

test('keys come from the id field or the string itself, each once', () => {
  assert.equal(itemKey('output'), 'output');
  assert.equal(itemKey({ id: 12 }), '12');
  assert.equal(itemKey({ uuid: 'u' }, 'uuid'), 'u');
  assert.deepEqual(uniqueKeys([{ id: 'a' }, { id: 'b' }, { id: 'a' }, { label: 'no id' }]), ['a', 'b']);
  assert.deepEqual(byKey([{ id: 'a', n: 1 }, { id: 'a', n: 2 }]), { a: { id: 'a', n: 1 } });
});
