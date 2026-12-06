import test from 'node:test';
import assert from 'node:assert/strict';
import { MAX_SEGMENTS, SEGMENT_GAP, ringSegments, segmentCount } from '../../quickshell/logic/progress-ring.mjs';

const close = (actual, expected) => assert.ok(Math.abs(actual - expected) < 1e-9, `${actual} != ${expected}`);

test('one job is the whole ring in either view', () => {
  assert.deepEqual(ringSegments(1, 0), [{ start: -90, sweep: 360 }]);
  assert.deepEqual(ringSegments(1, 1), [{ start: -90, sweep: 360 }]);
  assert.deepEqual(ringSegments(0, 1), [{ start: -90, sweep: 360 }]);
});

test('the progress view gives the running job the whole ring', () => {
  const arcs = ringSegments(3, 0);
  assert.equal(arcs.length, 3);
  close(arcs[0].start, -90);
  close(arcs[0].sweep, 360);
  close(arcs[1].sweep, 0);
  close(arcs[2].sweep, 0);
});

test('the queue view splits the ring into equal segments with equal gaps', () => {
  const arcs = ringSegments(4, 1);
  for (const arc of arcs) close(arc.sweep, 90 - SEGMENT_GAP);
  close(arcs[0].start, -90 + SEGMENT_GAP / 2);
  for (let k = 1; k < arcs.length; k++) close(arcs[k].start - (arcs[k - 1].start + arcs[k - 1].sweep), SEGMENT_GAP);
  const end = arcs[3].start + arcs[3].sweep + SEGMENT_GAP / 2;
  close(end, 270);
});

test('halfway between the views the segments still close the ring', () => {
  const arcs = ringSegments(3, 0.5);
  const gaps = 3 * SEGMENT_GAP * 0.5;
  close(arcs.reduce((sum, arc) => sum + arc.sweep, 0) + gaps, 360);
  assert.ok(arcs[0].sweep > arcs[1].sweep);
});

test('a long queue shows the most segments the ring has', () => {
  assert.equal(segmentCount(40), MAX_SEGMENTS);
  assert.equal(ringSegments(40, 1).length, MAX_SEGMENTS);
  assert.equal(segmentCount('x'), 1);
});
