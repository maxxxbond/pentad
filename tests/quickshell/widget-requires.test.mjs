import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import Ajv from 'ajv';
import { commandsToCheck, installReasonText, missingRequirements, requiresErrors } from '../../quickshell/logic/widget-requires.mjs';
import { validateManifest } from '../../quickshell/logic/plugin-manifest.mjs';

const base = { id: 'ada.download', name: 'Download', version: '1.0.0', apiVersion: 1, entry: 'View.qml', allowedSlots: ['sidebar-left'] };
const requires = [
  { command: 'yt-dlp', package: 'yt-dlp' },
  { command: 'gallery-dl', package: 'gallery-dl', optional: true, purpose: 'Picture posts and galleries' },
  { command: 'my-tool' },
];

test('requires accepts program names with optional packages and refuses anything a shell or pacman would read', () => {
  assert.deepEqual(requiresErrors(requires), []);
  assert.equal(validateManifest({ ...base, requires }).ok, true);
  for (const bad of [
    [], 'yt-dlp', [{ command: '../bin/sh' }], [{ command: 'a b' }], [{ command: '-rf' }],
    [{ command: 'yt-dlp' }, { command: 'yt-dlp' }], [{ command: 'x', package: '--overwrite' }],
    [{ command: 'x', package: 'Bad Name' }], [{ command: 'x', optional: 'yes' }], [{ command: 'x', purpose: '' }],
    [{ command: 'x', url: 'https://example.com' }], Array.from({ length: 17 }, (_, i) => ({ command: `c${i}` })),
  ]) {
    assert.notDeepEqual(requiresErrors(bad), [], JSON.stringify(bad));
    assert.equal(validateManifest({ ...base, requires: bad }).ok, false, JSON.stringify(bad));
  }
});

test('the schema and the runtime validator agree on requires', async () => {
  const schema = JSON.parse(await readFile(new URL('../../packages/widget-api/v1/manifest.schema.json', import.meta.url)));
  const check = new Ajv({ allErrors: true, schemaId: 'auto' }).compile(schema);
  assert.equal(check({ ...base, requires }), true);
  for (const bad of [[], [{ command: 'a b' }], [{ command: 'x', package: '--overwrite' }], [{ command: 'x', extra: 1 }]])
    assert.equal(check({ ...base, requires: bad }), false, JSON.stringify(bad));
});

const catalog = {
  'ada.download': { manifest: { ...base, requires } },
  'ada.other': { manifest: { ...base, id: 'ada.other', name: 'Other', requires: [{ command: 'ffmpeg', package: 'ffmpeg' }, { command: 'yt-dlp', package: 'yt-dlp' }] } },
  'pentad.clock': { manifest: { ...base, id: 'pentad.clock', name: 'Clock' }, builtin: true },
  broken: { manifest: { ...base, id: 'broken', requires: [{ command: 'a b' }] } },
};

test('every requested command is looked up once', () => {
  assert.deepEqual(commandsToCheck(catalog), ['ffmpeg', 'gallery-dl', 'my-tool', 'yt-dlp']);
  assert.deepEqual(commandsToCheck({}), []);
  assert.deepEqual(commandsToCheck(null), []);
});

test('missing commands are listed per widget with the packages to offer', () => {
  const result = missingRequirements(catalog, { 'yt-dlp': true, 'gallery-dl': false, 'my-tool': false, ffmpeg: true });
  assert.equal(result.length, 1);
  assert.equal(result[0].id, 'ada.download');
  assert.deepEqual(result[0].packages, ['gallery-dl']);
  assert.deepEqual(result[0].manual, ['my-tool']);
  assert.equal(result[0].required, true);
  assert.deepEqual(result[0].missing.map(item => item.command), ['gallery-dl', 'my-tool']);
  assert.equal(result[0].missing[0].purpose, 'Picture posts and galleries');
});

test('only optional programs missing is not a required gap, and an unanswered lookup is no alarm', () => {
  const result = missingRequirements(catalog, { 'gallery-dl': false });
  assert.equal(result.length, 1);
  assert.equal(result[0].required, false);
  assert.deepEqual(missingRequirements(catalog, {}), []);
  assert.deepEqual(missingRequirements(catalog, null), []);
});

test('install failures have words', () => {
  assert.match(installReasonText('denied'), /password/);
  assert.equal(installReasonText('weird'), 'Could not install.');
});
