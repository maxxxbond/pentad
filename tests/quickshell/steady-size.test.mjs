import test from 'node:test';
import assert from 'node:assert/strict';
import { keptSize } from '../../quickshell/logic/steady-size.mjs';

test('a held window grows with what it wants and never shrinks', () => {
  let kept = 0;
  const sizes = [41, 320, 180, 41, 360, 200].map(wanted => {
    kept = keptSize(kept, wanted, true);
    return keptSize(kept, wanted, true);
  });
  assert.deepEqual(sizes, [41, 320, 320, 320, 360, 360]);
});

test('a window nobody sees takes what it wants and gives the kept room back', () => {
  let kept = keptSize(0, 320, true);
  assert.equal(keptSize(kept, 0, false), 0);
  kept = keptSize(kept, 0, false);
  assert.equal(kept, 0);
  kept = keptSize(kept, 41, true);
  assert.equal(keptSize(kept, 41, true), 41);
});

test('a size that is not a number counts as none', () => {
  assert.equal(keptSize(100, NaN, true), 100);
  assert.equal(keptSize(NaN, 50, true), 50);
  assert.equal(keptSize(0, -5, true), 0);
  assert.equal(keptSize(0, undefined, false), 0);
});
