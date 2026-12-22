import test from 'node:test';
import assert from 'node:assert/strict';
import { playHistoryLabel } from '../../quickshell/logic/game-library.mjs';

test('precision of the library time distinguishes missing, measured zero, under a minute and whole minutes', () => {
  for (const [value, tracking, expected] of [[undefined, true, '—'], [-1, true, '—'], [0, false, '—'], [0, true, '0 min'],
    [1, true, '<1 min'], [20, false, '<1 min'], [59, true, '<1 min'], [60, true, '1 min'], [90, true, '1 min'], [3660, false, '1 h 1 min']])
    assert.equal(playHistoryLabel(null, value, tracking), expected);
});
