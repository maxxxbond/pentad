import assert from 'node:assert/strict';
import { existsSync } from 'node:fs';
import { test } from 'node:test';
import { captureAction, captureActions, captureBar } from '../../quickshell/logic/capture.mjs';
import { regionActions } from '../../quickshell/logic/bar-tools.mjs';

test('capture actions have unique ids, an icon on disk and a label', () => {
  assert.equal(new Set(captureActions.map(action => action.id)).size, captureActions.length);
  for (const action of captureActions) {
    assert.ok(action.label);
    assert.ok(existsSync(new URL(`../../quickshell/assets/icons/material/${action.icon}`, import.meta.url)), action.icon);
  }
});

test('copy leads the bar and every command is an area tool', () => {
  assert.equal(captureActions[0].id, 'copy');
  for (const action of captureActions)
    if (action.command) assert.ok(regionActions.includes(action.command), action.command);
  for (const id of ['copy', 'save', 'stash', 'edit']) assert.equal(captureAction(id).command, undefined);
  assert.equal(captureAction('missing'), null);
});

test('the bar divides groups', () => {
  const bar = captureBar();
  assert.deepEqual(bar.filter(action => action.divided).map(action => action.id), ['ocr', 'record']);
  assert.equal(bar.length, captureActions.length);
});
