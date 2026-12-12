import test from 'node:test';
import assert from 'node:assert/strict';
import { parseEvent, begin, update, progress, settlesOpen, SWIPE_DISTANCE } from '../../quickshell/logic/board-gesture.mjs';

test('only Pentad gesture events are read', () => {
  assert.deepEqual(parseEvent('pentad-gesture,board,start'), { gesture: 'board', phase: 'start' });
  assert.deepEqual(parseEvent('pentad-gesture,board,update,-12.5,1040'), { gesture: 'board', phase: 'update', dy: -12.5, time: 1040 });
  assert.deepEqual(parseEvent('pentad-gesture,board,finish,true'), { gesture: 'board', phase: 'finish', cancelled: true });
  assert.deepEqual(parseEvent('pentad-gesture,board,finish,false'), { gesture: 'board', phase: 'finish', cancelled: false });
  assert.equal(parseEvent('something,else'), null);
  assert.equal(parseEvent('pentad-gesture,board,update,nan,1'), null);
  assert.equal(parseEvent('pentad-gesture,board,wiggle'), null);
  assert.equal(parseEvent(undefined), null);
});

test('the Board follows the fingers both ways and stays inside closed and open', () => {
  let state = begin(false);
  state = update(state, -SWIPE_DISTANCE / 4, 10);
  assert.equal(progress(state), 0.25);
  state = update(state, -SWIPE_DISTANCE, 20);
  assert.equal(progress(state), 1);
  let closing = update(begin(true), SWIPE_DISTANCE / 2, 10);
  assert.equal(progress(closing), 0.5);
  closing = update(closing, SWIPE_DISTANCE * 2, 20);
  assert.equal(progress(closing), 0);
});

test('letting go early closes, past the middle opens, a flick decides by its way', () => {
  const slow = (from, dy) => {
    let state = begin(from);
    for (let i = 1; i <= 20; i++) state = update(state, dy / 20, i * 100);
    return state;
  };
  assert.equal(settlesOpen(slow(false, -SWIPE_DISTANCE * 0.3), false), false);
  assert.equal(settlesOpen(slow(false, -SWIPE_DISTANCE * 0.7), false), true);
  assert.equal(settlesOpen(slow(true, SWIPE_DISTANCE * 0.3), false), true);
  assert.equal(settlesOpen(slow(true, SWIPE_DISTANCE * 0.7), false), false);
  let flick = begin(false);
  flick = update(flick, -20, 10);
  flick = update(flick, -40, 20);
  flick = update(flick, -40, 30);
  assert.ok(progress(flick) < 0.5);
  assert.equal(settlesOpen(flick, false), true);
  assert.equal(settlesOpen(slow(false, -SWIPE_DISTANCE * 0.9), true), false);
  assert.equal(settlesOpen(slow(true, SWIPE_DISTANCE * 0.9), true), true);
});
