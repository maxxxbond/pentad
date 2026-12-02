import test from 'node:test';
import assert from 'node:assert/strict';
import { mode, parsePlan, windowCount, shouldOffer, expectations, workspaceSelector, windowSelector, match, MATCH_WINDOW_MS }
  from '../../quickshell/logic/session-restore.mjs';

const reply = { ok: true, savedAt: '2026-12-01T20:00:00+00:00', apps: [
  { command: ['firefox'], class: 'firefox', workspaces: ['1', '3'] },
  { command: ['kitty'], class: 'kitty', workspaces: ['web'] },
  { command: [], class: 'bad', workspaces: ['1'] },
  { command: ['x'], class: 'x', workspaces: [] }] };

test('mode defaults to ask', () => {
  assert.equal(mode('auto'), 'auto');
  assert.equal(mode('nope'), 'ask');
});

test('plan keeps only launchable apps with workspaces', () => {
  const plan = parsePlan(reply);
  assert.deepEqual(plan.apps.map(app => app.appClass), ['firefox', 'kitty']);
  assert.equal(windowCount(plan), 3);
  assert.equal(plan.savedAt, Date.parse('2026-12-01T20:00:00Z'));
  assert.deepEqual(parsePlan({ ok: false }), { apps: [], savedAt: 0 });
});

test('restore is offered only on an empty desktop with a saved session', () => {
  const plan = parsePlan(reply);
  assert.equal(shouldOffer('ask', 0, plan), true);
  assert.equal(shouldOffer('auto', 2, plan), false);
  assert.equal(shouldOffer('off', 0, plan), false);
  assert.equal(shouldOffer('ask', 0, parsePlan(null)), false);
});

test('windows go to the saved workspaces in order, by class, until the deadline', () => {
  const expected = expectations(parsePlan(reply), 1000);
  assert.equal(expected.length, 3);
  const first = match(expected, [{ address: '0xa', appClass: 'Firefox' }, { address: '0xb', appClass: 'other' }], 2000);
  assert.deepEqual(first.moves, [{ address: '0xa', workspace: '1' }]);
  const second = match(first.expected, [{ address: '0xc', appClass: 'kitty' }, { address: '0xd', appClass: 'firefox' }], 3000);
  assert.deepEqual(second.moves, [{ address: '0xc', workspace: 'name:web' }, { address: '0xd', workspace: '3' }]);
  assert.equal(second.expected.length, 0);
  assert.equal(match(expected, [{ address: '0xe', appClass: 'firefox' }], 1000 + MATCH_WINDOW_MS).moves.length, 0);
});

test('workspace selector', () => {
  assert.equal(workspaceSelector('4'), '4');
  assert.equal(workspaceSelector('chat'), 'name:chat');
});

test('a window selector always carries the 0x Hyprland expects', () => {
  assert.equal(windowSelector('55d0c1a2b3f0'), 'address:0x55d0c1a2b3f0');
  assert.equal(windowSelector('0x55D0C1A2B3F0'), 'address:0x55d0c1a2b3f0');
  assert.equal(windowSelector(''), '');
  assert.equal(windowSelector('title:x'), '');
});
