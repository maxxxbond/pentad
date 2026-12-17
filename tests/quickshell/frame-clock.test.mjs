import test from 'node:test';
import assert from 'node:assert/strict';
import { frameStep, maxStep, nextPace, paceStep, startPace } from '../../quickshell/logic/frame-clock.mjs';

const frameInterval = rate => 1 / rate;

test('a frame steps by the screen interval and leans toward the wall clock', () => {
  const frame = frameInterval(300);
  assert.ok(Math.abs(frame - 1 / 300) < 1e-12);
  assert.equal(frameStep(frame, 0), frame);
  assert.ok(frameStep(frame, 0.001) > frame && frameStep(frame, 0.001) < frame + 0.001);
  assert.ok(frameStep(frame, -0.001) < frame && frameStep(frame, -0.001) > 0);
});

test('missed frames are paid at once, early frames are skipped, pauses are capped', () => {
  const frame = frameInterval(300);
  assert.equal(frameStep(frame, 0.02), 0.02);
  assert.equal(frameStep(frame, -0.003), 0);
  assert.equal(frameStep(frame, 2), maxStep);
});

test('whole-millisecond clock readings never make the motion run fast or slow for long', () => {
  // Frames every 3.4 ms on a screen that says 300 Hz, the wall clock read in whole milliseconds.
  const frame = frameInterval(300);
  let stepped = 0;
  for (let n = 1; n <= 3000; n++) {
    const wall = Math.floor(n * 3.4) / 1000;
    const step = frameStep(frame, wall - stepped);
    assert.ok(step <= frame * 1.6, 'no visible catch-up jump');
    stepped += step;
  }
  assert.ok(Math.abs(stepped - 3000 * 0.0034) < 0.004);
});

test('the frame interval is measured from whole-millisecond readings', () => {
  let pace = startPace;
  let last = 0;
  for (let n = 1; n <= 200; n++) {
    const wall = Math.floor(n * 1000 / 300);
    pace = nextPace(pace, (wall - last) / 1000);
    last = wall;
  }
  assert.ok(Math.abs(pace.interval - 1 / 300) < 0.0003, String(pace.interval));
  // One hitch changes nothing; a slower screen is learned after three frames of it.
  assert.equal(nextPace(pace, 0.03).interval, pace.interval);
  for (let n = 0; n < 12; n++) pace = nextPace(pace, 0.0167);
  assert.ok(Math.abs(pace.interval - 0.0167) < 1e-9);
  assert.equal(nextPace(pace, 0), pace);
  assert.equal(nextPace(pace, 3), pace);
});

test('before the pace is known a frame pays what the wall clock says is owed', () => {
  assert.equal(paceStep(startPace, 0.004), 0.004);
  assert.equal(paceStep(startPace, -1), 0);
  assert.equal(paceStep({ interval: 0.004, frames: 9, odd: 0 }, 0), 0.004);
});

test('a run on a 300 Hz screen steps every frame evenly once the pace is known', () => {
  let pace = startPace;
  let last = 0;
  let stepped = 0;
  for (let n = 1; n <= 600; n++) {
    const wall = Math.floor(n * 1000 / 300);
    pace = nextPace(pace, (wall - last) / 1000);
    last = wall;
    const step = paceStep(pace, wall / 1000 - stepped);
    if (n > 30) assert.ok(step > 0.002 && step < 0.005, `frame ${n} stepped ${step}`);
    stepped += step;
  }
  assert.ok(Math.abs(stepped - 2) < 0.004);
});
