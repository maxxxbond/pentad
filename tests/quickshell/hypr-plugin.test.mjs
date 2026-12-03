import test from 'node:test';
import assert from 'node:assert/strict';
import { canRetry, fromReply, idle, isError, statusText, working } from '../../quickshell/logic/hypr-plugin.mjs';

test('a successful reply maps to on or off', () => {
  assert.deepEqual(fromReply({ ok: true, state: 'on' }), { phase: 'on', reason: '', detail: '' });
  assert.equal(fromReply({ ok: true, state: 'off' }).phase, 'off');
});

test('a failed or broken reply keeps its reason and detail', () => {
  assert.deepEqual(fromReply({ ok: false, reason: 'no-cmake', detail: '' }), { phase: 'failed', reason: 'no-cmake', detail: '' });
  assert.deepEqual(fromReply(null), { phase: 'failed', reason: 'io', detail: '' });
  assert.equal(fromReply({ ok: false, reason: 'build-failed', detail: 'error: x' }).detail, 'error: x');
});

test('every phase has a line, unknown reasons fall back', () => {
  assert.equal(statusText(idle()), '');
  assert.match(statusText(working()), /Building/);
  assert.match(statusText({ phase: 'on' }), /Running/);
  assert.match(statusText({ phase: 'failed', reason: 'crashed' }), /stopped soon after/);
  assert.match(statusText({ phase: 'failed', reason: 'weird' }), /went wrong/);
});

test('retry is offered for fixable failures and crashes only', () => {
  assert.equal(canRetry({ phase: 'failed', reason: 'crashed' }), true);
  assert.equal(canRetry({ phase: 'failed', reason: 'no-hyprland' }), false);
  assert.equal(canRetry({ phase: 'on' }), false);
  assert.equal(isError({ phase: 'failed', reason: 'no-cmake' }), true);
});
