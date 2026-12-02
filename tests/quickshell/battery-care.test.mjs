import test from 'node:test';
import assert from 'node:assert/strict';
import { levelFor, step, warningMessage, screenOffSeconds, parseLimit, limitLabel }
  from '../../quickshell/logic/battery-care.mjs';

const on = percent => ({ percent, state: 'discharging' });

test('levels follow the charge', () => {
  assert.equal(levelFor(50), '');
  assert.equal(levelFor(20), 'low');
  assert.equal(levelFor(9.6), 'critical');
  assert.equal(levelFor(3), 'empty');
  assert.equal(levelFor(null), '');
});

test('each level warns once per discharge, in order', () => {
  let warned = '';
  const fired = [];
  for (const percent of [40, 21, 20, 19, 15, 10, 10, 6, 5, 4]) {
    const next = step(on(percent), warned);
    warned = next.warned;
    if (next.warn) fired.push(`${next.warn.id}@${percent}`);
  }
  assert.deepEqual(fired, ['low@20', 'critical@10', 'empty@5']);
});

test('plugging in resets the warnings; starting low warns once at the deepest level', () => {
  assert.deepEqual(step({ percent: 8, state: 'charging' }, 'critical'), { warned: '', warn: null });
  assert.equal(step(on(8), '').warn.id, 'critical');
  assert.equal(step(on(8), 'critical').warn, null);
  assert.equal(step({ percent: null, state: 'discharging' }, '').warn, null);
  assert.equal(step(null, 'low').warned, '');
});

test('warning messages carry the charge and urgency', () => {
  assert.deepEqual(warningMessage('low', 19.6, null), { title: 'Battery low', body: '20% left.', urgency: 'normal' });
  assert.equal(warningMessage('critical', 9, null).urgency, 'critical');
  assert.match(warningMessage('empty', 4, null).body, /^4% left/);
});

test('screen-off choice in seconds, anything unknown adds nothing', () => {
  assert.equal(screenOffSeconds('same'), 0);
  assert.equal(screenOffSeconds('2'), 120);
  assert.equal(screenOffSeconds('10'), 600);
  assert.equal(screenOffSeconds('7'), 0);
  assert.equal(screenOffSeconds(undefined), 0);
});

test('charge limit reading', () => {
  assert.deepEqual(parseLimit({ ok: true, supported: true, enabled: true, start: 75, end: 80 }),
    { supported: true, enabled: true, start: 75, end: 80, reason: '' });
  assert.equal(parseLimit({ ok: true, supported: false }).supported, false);
  assert.equal(parseLimit({ ok: false, reason: 'unavailable' }).reason, 'unavailable');
  assert.equal(parseLimit({ ok: true, supported: true, start: 300, end: -1 }).end, 0);
  assert.equal(limitLabel({ end: 80 }, null), 'Stop charging at 80%');
  assert.equal(limitLabel({ end: 0 }, null), 'Limit charging');
});
