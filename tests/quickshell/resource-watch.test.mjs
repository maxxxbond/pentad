import test from 'node:test';
import assert from 'node:assert/strict';
import { parseSensors, sample, step, emptyState, warningMessage, sustainMs, cooldownMs } from '../../quickshell/logic/resource-watch.mjs';

const meminfo = (totalKb, availableKb) => `MemTotal:       ${totalKb} kB\nMemFree:          1000 kB\nMemAvailable:   ${availableKb} kB\n`;

test('a reading turns memory, video memory and sensors into ratios and degrees', () => {
  assert.deepEqual(sample({ meminfo: meminfo(1000, 50), vramUsed: '950\n', vramTotal: '1000', gpuTemp: '91000', cpuTemp: '45500' }),
    { memory: 0.95, vram: 0.95, 'cpu-temp': 45.5, 'gpu-temp': 91 });
  assert.deepEqual(sample({}), { memory: null, vram: null, 'cpu-temp': null, 'gpu-temp': null });
  assert.deepEqual(sample({ meminfo: meminfo(1000, 2000), vramUsed: '5', vramTotal: '0', gpuTemp: '-1', cpuTemp: '999999' }),
    { memory: null, vram: null, 'cpu-temp': null, 'gpu-temp': null });
});

test('only sysfs files from the helper are read', () => {
  assert.deepEqual(parseSensors('{"vramUsed":"/sys/class/drm/card1/device/mem_info_vram_used","vramTotal":"/etc/passwd","gpuTemp":3}'),
    { vramUsed: '/sys/class/drm/card1/device/mem_info_vram_used', vramTotal: '', gpuTemp: '', cpuTemp: '' });
  assert.deepEqual(parseSensors('not json'), { vramUsed: '', vramTotal: '', gpuTemp: '', cpuTemp: '' });
});

test('a value has to stay over the limit for a minute before it warns', () => {
  let state = emptyState(), result;
  result = step(state, { memory: 0.95 }, 0); state = result.state;
  assert.deepEqual(result.warnings, []);
  result = step(state, { memory: 0.93 }, sustainMs - 1); state = result.state;
  assert.deepEqual(result.warnings, []);
  result = step(state, { memory: 0.92 }, sustainMs); state = result.state;
  assert.deepEqual(result.warnings, [{ kind: 'memory', value: 0.92 }]);
  result = step(state, { memory: 0.95 }, sustainMs + 15000);
  assert.deepEqual(result.warnings, [], 'no second warning inside the half hour');
});

test('a short spike or a value that only hovers does not warn twice', () => {
  let state = emptyState();
  state = step(state, { 'gpu-temp': 92 }, 0).state;
  state = step(state, { 'gpu-temp': 80 }, 30000).state;
  assert.deepEqual(step(state, { 'gpu-temp': 92 }, 61000).warnings, [], 'the spike ended below 85 °C, so the minute starts again');
  state = emptyState();
  state = step(state, { 'cpu-temp': 91 }, 0).state;
  state = step(state, { 'cpu-temp': 88 }, 30000).state;
  const warned = step(state, { 'cpu-temp': 89 }, 61000);
  assert.deepEqual(warned.warnings, [{ kind: 'cpu-temp', value: 89 }], 'between 85 and 90 °C it still counts as hot');
  state = warned.state;
  state = step(state, { 'cpu-temp': 80 }, 70000).state;
  state = step(state, { 'cpu-temp': 95 }, 80000).state;
  assert.deepEqual(step(state, { 'cpu-temp': 95 }, 80000 + sustainMs).warnings, [], 'the half hour still holds');
  assert.equal(step(state, { 'cpu-temp': 95 }, 61000 + cooldownMs).warnings.length, 1);
});

test('missing readings never warn and each kind keeps its own clock', () => {
  let state = emptyState();
  state = step(state, { memory: null, vram: 0.99, 'gpu-temp': undefined }, 0).state;
  const result = step(state, { vram: 0.99, memory: 0.99 }, sustainMs);
  assert.deepEqual(result.warnings, [{ kind: 'vram', value: 0.99 }]);
});

test('the warning texts say what ran short and by how much', () => {
  const memory = warningMessage({ kind: 'memory', value: 0.934 });
  assert.equal(memory.title, 'Memory almost full');
  assert.match(memory.body, /^93% of the memory/);
  assert.match(warningMessage({ kind: 'gpu-temp', value: 91.6 }).body, /^92 °C for a minute/);
  assert.equal(warningMessage({ kind: 'other', value: 1 }), null);
  const words = [];
  warningMessage({ kind: 'vram', value: 0.9 }, (source) => { words.push(source); return source; });
  assert.deepEqual(words, ['Video memory almost full', '{percent} of the video memory has been in use for a minute. Games and video may stutter until some is free.']);
});
