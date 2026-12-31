import assert from 'node:assert/strict';
import test from 'node:test';
import { aboutSummary, appOptions, categoryLabel, formatBytes, formatMemory, formatUptime, idleTimeoutOptions, systemError, timezoneOptions } from '../../quickshell/logic/settings-system.mjs';
import { catalogTranslator, englishText, markedText } from './i18n-helpers.mjs';

const en = source => source;
const tr = catalogTranslator({ 'decimal mark|.': ',', GB: 'Gx', d: 'dx', h: 'hx', min: 'mx' }).text;

test('memory reads in binary units with the language decimal mark', () => {
  assert.equal(formatBytes(32768000 * 1024, en), '31.3 GB');
  assert.equal(formatBytes(32768000 * 1024, tr), '31,3 Gx');
  assert.equal(formatBytes(16 * 1024 ** 3, en), '16 GB');
  assert.equal(formatBytes(512, en), '512 B');
  assert.equal(formatBytes(null, markedText), '[Unknown]');
});

test('memory shows the installed size with what the kernel keeps available', () => {
  const memory = catalogTranslator({ 'decimal mark|.': ',', GB: 'Gx',
    '{total} ({available} available)': '{total} ({available} avx)' }).text;
  assert.equal(formatMemory(31939876 * 1024, englishText), '32 GB (30.5 GB available)');
  assert.equal(formatMemory(31939876 * 1024, memory), '32 Gx (30,5 Gx avx)');
  assert.equal(formatMemory(23.4 * 1024 ** 3, englishText), '24 GB (23.4 GB available)');
  assert.equal(formatMemory(7.6 * 1024 ** 3, englishText), '8 GB (7.6 GB available)');
  assert.equal(formatMemory(16 * 1024 ** 3, englishText), '16 GB');
  assert.equal(formatMemory(null, markedText), '[Unknown]');
});

test('uptime keeps the two largest units', () => {
  assert.equal(formatUptime(3725, en), '1 h 2 min');
  assert.equal(formatUptime(2 * 86400 + 5 * 3600 + 60, tr), '2 dx 5 hx');
  assert.equal(formatUptime(86400, en), '1 d');
  assert.equal(formatUptime(59, en), '0 min');
  assert.equal(formatUptime(undefined, en), 'Unknown');
});

test('time zone options keep the current zone and read without underscores', () => {
  assert.deepEqual(timezoneOptions(['America/New_York', 'Europe/Kyiv'], 'Europe/Kyiv').map(option => option.label),
    ['America/New York', 'Europe/Kyiv']);
  assert.deepEqual(timezoneOptions([], 'Europe/Kyiv'), [{ value: 'Europe/Kyiv', label: 'Europe/Kyiv' }]);
  assert.deepEqual(timezoneOptions(undefined, ''), []);
});

test('default-app options list candidates and keep an unknown current choice', () => {
  assert.deepEqual(appOptions({ current: 'custom.desktop', candidates: [{ id: 'firefox.desktop', name: 'Firefox' }] }),
    [{ value: 'custom.desktop', label: 'custom' }, { value: 'firefox.desktop', label: 'Firefox' }]);
  assert.deepEqual(appOptions({ current: '', candidates: [] }), []);
  assert.deepEqual(appOptions(null), []);
  const qtList = { length: 1, 0: { id: 'loupe.desktop', name: 'Loupe' } };
  assert.deepEqual(appOptions({ current: 'loupe.desktop', candidates: qtList }), [{ value: 'loupe.desktop', label: 'Loupe' }]);
});

test('categories and failures read as words', () => {
  assert.equal(categoryLabel('web', en), 'Web browser');
  assert.equal(categoryLabel('video', markedText), '[Video]');
  assert.equal(categoryLabel('fax', en), 'fax');
  assert.equal(systemError('denied', en), 'The system did not allow the change.');
  assert.equal(systemError('weird', markedText), '[Failed] (weird)');
});

test('idle timers preserve custom seconds and offer independent Never values', () => {
  assert.deepEqual(idleTimeoutOptions(330, en).find(option => option.value === 330), { value: 330, label: '330 s' });
  assert.equal(idleTimeoutOptions(900, tr).find(option => option.value === 900).label, '15 mx');
  assert.equal(idleTimeoutOptions(0, markedText)[0].label, '[Never]');
  const values = idleTimeoutOptions(900, en).map(option => option.value);
  assert.equal(new Set(values).size, values.length);
  assert.deepEqual(values, [...values].sort((a, b) => a - b));
  assert.equal(systemError('idle-config-complex', en), 'Edit these hypridle rules by hand.');
  assert.equal(systemError('conflict', markedText), '[Configuration changed. Check the values and try again.]');
});

test('About previews only selected device details for copying', () => {
  assert.equal(aboutSummary(null, en), '');
  const info = { hostname: 'private', uptime: 306, pentadVersion: '1.2.3', kernel: '6.9', desktop: 'Test\nSession', extra: 'private' };
  assert.equal(aboutSummary(info, en), 'Pentad · 1.2.3\nKernel · 6.9\nSession · Test Session');
});
