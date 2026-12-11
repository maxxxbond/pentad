import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import * as Zram from '../../quickshell/logic/zram.mjs';

const GIB = 1024 * 1024 * 1024;
const text = (source, args = {}) => String(source).replace(/\{(\w+)\}/g, (_, key) => String(args[key]));
const reply = overrides => ({ ok: true, generator: true, pacman: true, active: true, source: 'pentad', size: 'half',
  ram: 31.3 * GIB, disksize: 15.6 * GIB, stored: 0, used: 0, algorithm: 'zstd', diskSwap: true, ...overrides });

test('a failed or missing reply is unavailable with its reason', () => {
  assert.deepEqual(Zram.parseStatus(null), { kind: 'unavailable', reason: 'io' });
  assert.deepEqual(Zram.parseStatus({ ok: false, reason: 'timeout' }), { kind: 'unavailable', reason: 'timeout' });
  assert.equal(Zram.canChange(Zram.parseStatus(null)), false);
});

test('unknown sizes, sources and counts are dropped', () => {
  const state = Zram.parseStatus(reply({ size: 'huge', source: 'someone', ram: -5, stored: 'x' }));
  assert.equal(state.size, '');
  assert.equal(state.source, '');
  assert.equal(state.ram, 0);
  assert.equal(state.stored, 0);
});

test('sizes name their share of the installed memory, in whole gigabytes', () => {
  const options = Zram.sizeOptions(Zram.parseStatus(reply()), text);
  assert.deepEqual(options.map(option => option.value), ['quarter', 'half', 'full']);
  assert.deepEqual(options.map(option => option.label), ['8 GB', '16 GB', '32 GB']);
  assert.deepEqual(Zram.sizeOptions(Zram.parseStatus(reply({ ram: 0 })), text).map(option => option.label),
    ['Quarter of RAM', 'Half of RAM', 'All of RAM']);
  assert.equal(Zram.sizeLabel(2 * GIB, text), '2 GB');
});

test('the chosen size is the reported one, the default while off, none for a size Pentad does not offer', () => {
  assert.equal(Zram.sizeChoice(Zram.parseStatus(reply())), 'half');
  assert.equal(Zram.sizeChoice(Zram.parseStatus(reply({ active: false, size: '' }))), Zram.DEFAULT_SIZE);
  assert.equal(Zram.sizeChoice(Zram.parseStatus(reply({ size: '' }))), '');
});

test('zram set up by another tool, or with no way to get zram-generator, cannot be changed here', () => {
  assert.equal(Zram.canChange(Zram.parseStatus(reply())), true);
  assert.equal(Zram.canChange(Zram.parseStatus(reply({ source: 'system' }))), true);
  assert.equal(Zram.canChange(Zram.parseStatus(reply({ source: 'other' }))), false);
  assert.equal(Zram.canChange(Zram.parseStatus(reply({ active: false, generator: false, pacman: true }))), true);
  assert.equal(Zram.canChange(Zram.parseStatus(reply({ active: false, generator: false, pacman: false }))), false);
});

test('the note says who set zram up or what turning it on does', () => {
  assert.equal(Zram.note(Zram.parseStatus(reply())), '');
  assert.match(Zram.note(Zram.parseStatus(reply({ source: 'system' }))), /your system/);
  assert.match(Zram.note(Zram.parseStatus(reply({ source: 'other' }))), /another tool/);
  assert.match(Zram.note(Zram.parseStatus(reply({ active: false, generator: false }))), /installs zram-generator/);
  assert.equal(Zram.note(Zram.parseStatus(reply({ active: false, generator: false, pacman: false }))), 'Needs zram-generator.');
});

test('usage shows what zram holds and how much smaller it is', () => {
  assert.equal(Zram.usageText(Zram.parseStatus(reply()), text), 'Nothing yet');
  assert.equal(Zram.ratioText(Zram.parseStatus(reply()), text), '');
  const busy = Zram.parseStatus(reply({ stored: 2.4 * GIB, used: 0.75 * GIB }));
  assert.equal(Zram.usageText(busy, text), '2.4 GB in 768 MB of memory');
  assert.equal(Zram.ratioText(busy, text), '3.2× smaller');
  assert.equal(Zram.usageText(Zram.parseStatus(reply({ active: false })), text), '');
});

test('every helper failure has its own sentence', () => {
  for (const reason of ['denied', 'busy', 'install-failed', 'no-generator', 'not-ours', 'timeout', 'unavailable', 'preview', 'safe-mode'])
    assert.notEqual(Zram.errorText(reason), Zram.errorText('something-else'), reason);
});

test('the sample is a running zram that Pentad set up', () => {
  const state = Zram.sampleState();
  assert.equal(state.kind, 'ready');
  assert.equal(state.active, true);
  assert.equal(Zram.canChange(state), true);
});

test('Settings → System has the compressed memory panel, and the helper offers the same sizes', () => {
  const catalog = readFileSync(new URL('../../quickshell/logic/settings-catalog.mjs', import.meta.url), 'utf8');
  assert.match(catalog, /panel: 'zram'/);
  const helper = readFileSync(new URL('../../tools/pentad_zram.py', import.meta.url), 'utf8');
  for (const size of Zram.SIZES) assert.match(helper, new RegExp(`'${size.id}': `));
});
