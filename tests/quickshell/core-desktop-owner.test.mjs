import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createHash } from 'node:crypto';
import * as owner from '../../quickshell/logic/core/shell-desktop-model.mjs';
import * as legacy from '../../quickshell/logic/compositor.mjs';

const dir = new URL('../../quickshell/logic/core/', import.meta.url);
const pin = JSON.parse(readFileSync(new URL('shell-desktop-model.json', dir), 'utf8'));

test('the Shell uses the exact pinned Core desktop model, without a second normalizer', () => {
  assert.equal(pin.schemaVersion, 1);
  assert.equal(pin.repository, 'maxxxbond/pentad-core');
  assert.equal(pin.sourcePath, 'src/shell-desktop-model.mjs');
  assert.equal(pin.license, 'GPL-3.0-only');
  assert.match(pin.sourceCommit, /^[a-f0-9]{40}$/);
  assert.equal(createHash('sha256').update(readFileSync(new URL('shell-desktop-model.mjs', dir))).digest('hex'), pin.sha256);
  assert.deepEqual(Object.keys(legacy), Object.keys(owner));
  for (const key of Object.keys(owner)) assert.equal(legacy[key], owner[key], key);
});
