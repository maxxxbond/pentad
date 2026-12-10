import test from 'node:test';
import assert from 'node:assert/strict';
import { SETTLE_MS, screencastEvent, screencastSharing, screencastSettleIn } from '../../quickshell/logic/screencast.mjs';

function run(events) {
  let state = null;
  for (const [name, data, at] of events) state = screencastEvent(state, name, data, at);
  return state;
}

test('a still preview (one frame, stopped half a second later) never counts as sharing', () => {
  const state = run([['screencast', '1,1', 0], ['screencastv2', '1,1,Firefox', 0],
    ['screencast', '0,1', 520], ['screencastv2', '0,1,Firefox', 520]]);
  assert.equal(screencastSharing(state, 520), false);
  assert.equal(screencastSharing(state, 10_000), false);
  assert.equal(screencastSettleIn(state, 520), -1);
});

test('a share counts once it has run for the settle time', () => {
  const state = run([['screencastv2', '1,0,DP-1', 1000]]);
  assert.equal(screencastSharing(state, 1000), false);
  assert.equal(screencastSettleIn(state, 1000), SETTLE_MS);
  assert.equal(screencastSharing(state, 1000 + SETTLE_MS), true);
  const stopped = screencastEvent(state, 'screencastv2', '0,0,DP-1', 9000);
  assert.equal(screencastSharing(stopped, 9000), false);
});

test('a preview ending during a share does not end the share', () => {
  let state = run([['screencastv2', '1,0,DP-1', 0]]);
  state = screencastEvent(state, 'screencastv2', '1,1,Kitty', 4000);
  state = screencastEvent(state, 'screencastv2', '0,1,Kitty', 4500);
  assert.equal(screencastSharing(state, 4500), true);
});

test('two sessions of the same source are counted, and the older start is kept', () => {
  let state = run([['screencastv2', '1,1,Notes, draft', 0]]);
  state = screencastEvent(state, 'screencastv2', '1,1,Notes, draft', 3000);
  state = screencastEvent(state, 'screencastv2', '0,1,Notes, draft', 3500);
  assert.equal(screencastSharing(state, 3500), true);
  state = screencastEvent(state, 'screencastv2', '0,1,Notes, draft', 4000);
  assert.equal(screencastSharing(state, 4000), false);
});

test('v1 is used alone on older Hyprland and ignored once v2 arrives', () => {
  const old = run([['screencast', '1,0', 0]]);
  assert.equal(screencastSharing(old, SETTLE_MS), true);
  let state = screencastEvent(old, 'screencastv2', '1,0,DP-1', 2000);
  state = screencastEvent(state, 'screencast', '1,0', 2000);
  assert.deepEqual(Object.keys(state.sessions), ['v2:0,DP-1']);
  assert.equal(screencastSharing(state, 2000), false);
});

test('other events and malformed data leave the state alone', () => {
  const state = run([['screencastv2', '1,0,DP-1', 0]]);
  assert.equal(screencastEvent(state, 'fullscreen', '1', 10), state);
  assert.equal(screencastEvent(state, 'screencastv2', 'nonsense', 10), state);
  assert.equal(screencastEvent(state, 'screencastv2', '2,0,DP-1', 10), state);
  assert.equal(screencastEvent(state, 'screencastv2', '0,0,HDMI-A-1', 10).sessions['v2:0,DP-1'].count, 1);
});
