import test from 'node:test';
import assert from 'node:assert/strict';
import { headerLayout } from '../../quickshell/logic/center-card-header.mjs';

test('short folded statuses keep their intrinsic width; stack only past the exact fit', () => {
    assert.deepEqual(headerLayout(160, 26, 8, 60, 66, true), {stacked: false, titleWidth: 60, valueWidth: 66});
    assert.deepEqual(headerLayout(159, 26, 8, 60, 66, true), {stacked: true, titleWidth: 133, valueWidth: 159});
    assert.deepEqual(headerLayout(140, 26, 8, 60, 120, true), {stacked: true, titleWidth: 114, valueWidth: 140});
    assert.deepEqual(headerLayout(140, 26, 8, 60, 0, true), {stacked: false, titleWidth: 114, valueWidth: 0});
});

test('one-row or very short header never gives the name a negative width', () => {
    assert.deepEqual(headerLayout(140, 26, 8, 60, 120, false), {stacked: false, titleWidth: 57, valueWidth: 49});
    assert.deepEqual(headerLayout(10, 26, 8, 60, 120, false), {stacked: false, titleWidth: 0, valueWidth: 0});
    assert.deepEqual(headerLayout(140, 0, 8, 16, 200, false), {stacked: false, titleWidth: 16, valueWidth: 116});
});
