import { test } from 'node:test';
import assert from 'node:assert/strict';
import { sourceLabels } from '../../quickshell/logic/media-source-labels.mjs';

test('friendly names stay short and duplicate browser families use distinct reported identities', () => {
  const names = sourceLabels([
    { id: 'b', name: 'firefox.instance9123', identity: 'Firefox — Evening Listening' },
    { id: 'a', name: 'firefox.instance5123', identity: 'Work & Research' },
    { id: 'c', name: 'org.mpris.MediaPlayer2.spotify', identity: 'Spotify' },
  ]);
  assert.deepEqual(names, [
    { id: 'b', label: 'Firefox — Evening Listening' },
    { id: 'a', label: 'Firefox · Work & Research' },
    { id: 'c', label: 'Spotify' },
  ]);
});

test('unlabelled same-family instances have stable ordinal labels across provider reordering', () => {
  const a = { id: 'firefox.instance4', name: 'firefox.instance4', identity: 'Firefox' };
  const b = { id: 'firefox.instance3', name: 'firefox.instance3', identity: 'FireFox' };
  assert.deepEqual(sourceLabels([a, b]), [{id:a.id,label:'Firefox · 2'},{id:b.id,label:'Firefox · 1'}]);
  assert.deepEqual(sourceLabels([b, a]), sourceLabels([a, b]).reverse());
  assert.deepEqual(sourceLabels([]), []);
});

test('ordinal fallbacks do not collide with labels an app actually reports', () => {
  const entries = sourceLabels([
    { id: 'a', name: 'firefox.instance1', identity: 'Firefox' },
    { id: 'b', name: 'firefox.instance2', identity: 'Firefox · 1' },
    { id: 'c', name: 'firefox.instance3', identity: 'Work' },
    { id: 'd', name: 'firefox.instance4', identity: 'Firefox · Work' },
  ]);
  assert.deepEqual(entries.map(row => row.label), ['Firefox · 2', 'Firefox · 1', 'Firefox · 3', 'Firefox · 4']);
});
