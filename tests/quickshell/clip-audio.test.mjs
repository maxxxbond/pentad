import test from 'node:test';
import assert from 'node:assert/strict';
import { readTracks, trackName, trackNote, initialLevels, gainOf, selection, route } from '../../quickshell/logic/clip-audio.mjs';
const t = (s, a) => a ? s.replace('{number}', a.number) : s;
const pair = readTracks([{index:4,ordinal:1,role:'mic'}, {index:1,ordinal:0,role:'system'}]);
test('indexed streams from ffprobe, audio-only ordinals for native playback', () => {
  assert.deepEqual(pair.map(track => trackName(track, t)), ['System audio','Microphone']);
  assert.deepEqual(selection(pair, {}), [{index:1,gain:1},{index:4,gain:1}]);
  assert.deepEqual(route(pair, {}), {mode:'mix',ordinal:0,gain:1});
  assert.deepEqual(route(pair, {1:0,4:0.35}), {mode:'direct',ordinal:1,gain:0.35});
  assert.deepEqual(route(pair, {1:0,4:0}), {mode:'silent',ordinal:-1,gain:0});
  assert.deepEqual(selection(pair,{1:0,4:0.35}), [{index:1,gain:0},{index:4,gain:0.35}]);
});
test('unknown tracks have no invented device labels; no streams, a combined track, and a known system-only capture differ', () => {
  const unknown = readTracks([{index:0,ordinal:0,role:'arbitrary'}]);
  assert.equal(trackName(unknown[0], t), 'Audio track 1');
  assert.match(trackNote(unknown), /sources cannot be edited separately/);
  assert.match(trackNote([]), /no audio tracks/);
  assert.match(trackNote([pair[0]]), /No separate microphone track/);
  assert.equal(trackNote(pair), '');
  const old = readTracks([{index:1,ordinal:0,role:''},{index:3,ordinal:1,role:''}]);
  assert.deepEqual(old.map(x => trackName(x,t)), ['Audio track 1','Audio track 2']);
  assert.deepEqual(initialLevels(old), {1:1,3:0});
  assert.equal(route(old, initialLevels(old)).mode, 'direct');
  assert.deepEqual(initialLevels(readTracks([{index:1,ordinal:0},{index:3,ordinal:1,default:true}])), {1:0,3:1});
  assert.deepEqual(initialLevels([...pair,{index:8,ordinal:2,role:''}]), {1:1,4:1,8:0});
});
test('reject invalid and duplicate indexes or ordinals, not as a fabricated silent clip', () => {
  for (const bad of [null, [{}], [{index:'3',ordinal:0}], [{index:1,ordinal:0},{index:1,ordinal:1}], [{index:3,ordinal:0},{index:4,ordinal:0}]])
    assert.equal(readTracks(bad),null);
  assert.deepEqual(readTracks([]), []);
  assert.equal(gainOf({1:Infinity},1),1);
  assert.equal(gainOf({1:-3},1),0);
});
