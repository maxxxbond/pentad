import { test } from 'node:test';
import assert from 'node:assert/strict';
import { parseTime, formatTime, stepTime, timeAt, bandSegments, rangeLength, DAY } from '../../quickshell/logic/day-band.mjs';

test('times read and write as HH:MM', () => {
  assert.equal(parseTime('07:00'), 420);
  assert.equal(parseTime('7:30'), 450);
  assert.equal(parseTime('24:00', -1), -1);
  assert.equal(parseTime('soon', 5), 5);
  assert.equal(formatTime(0), '00:00');
  assert.equal(formatTime(1439), '23:59');
  assert.equal(formatTime(DAY + 60), '01:00');
});

test('steps wrap round midnight and land on the grid', () => {
  assert.equal(stepTime(23 * 60 + 45, 15), 0);
  assert.equal(stepTime(0, -15), 23 * 60 + 45);
  assert.equal(stepTime(427, 0), 420);
  assert.equal(timeAt(0.5), 720);
  assert.equal(timeAt(1), 0);
  assert.equal(timeAt(-3), 0);
});

test('a range across midnight fills both ends of the band', () => {
  assert.deepEqual(bandSegments(420, 1140), [[420 / DAY, 1140 / DAY]]);
  assert.deepEqual(bandSegments(1320, 420), [[0, 420 / DAY], [1320 / DAY, 1]]);
  assert.deepEqual(bandSegments(0, 600), [[0, 600 / DAY]]);
  assert.deepEqual(bandSegments(600, 0), [[600 / DAY, 1]]);
  assert.deepEqual(bandSegments(300, 300), []);
  assert.equal(rangeLength(1320, 420), 9 * 60);
});
