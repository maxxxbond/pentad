import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { LOCAL_FILE, outcome, actionSymbol, shownOptions, requestedOption, actionsFor, availableActions, defaultOptions, dragSummary, findAction, formatBytes, sizeChange, resultFacts, guessItems, guessMime,
  languageChoices, mergeFiles, outputItems, parentUri, pickAction, quickActions, requestFor, runLabel, validate } from '../../quickshell/logic/file-tools.mjs';

const ALL_TOOLS = ['pentad.pdf', 'pentad.images', 'pentad.image-text', 'pentad.media', 'pentad.archive', 'pentad.checksum'];
const dragged = (...names) => guessItems(names.map(name => ({ kind: 'file', uri: 'file:///tmp/' + encodeURIComponent(name) })));

test('guesses dragged file types from names before the reader runs', () => {
  assert.equal(guessMime('Scan.PDF'), 'application/pdf');
  assert.equal(guessMime('clip.mkv'), 'video/x-matroska');
  assert.equal(guessMime('noext'), 'application/octet-stream');
  const [item] = dragged('my photo.HEIC');
  assert.equal(item.name, 'my photo.HEIC');
  assert.deepEqual(item.compatibleTypes, ['image/heic', LOCAL_FILE]);
});

test('offers curated quick actions that fit the whole dragged set', () => {
  const ids = items => quickActions(items, ALL_TOOLS).map(tile => tile.toolId + ' ' + tile.actionId + ' ' + JSON.stringify(tile.options));
  assert.deepEqual(quickActions(dragged('a.pdf'), ALL_TOOLS).map(tile => tile.label),
    ['Compress PDF', 'Pick pages', 'PDF to images', 'PDF to text', 'Protect PDF', 'Zip']);
  assert.equal(quickActions(dragged('a.pdf', 'b.pdf'), ALL_TOOLS)[0].label, 'Merge PDFs');
  assert.ok(ids(dragged('a.png'))[0].startsWith('pentad.images image.convert {"format":"jpg"}'));
  assert.deepEqual(quickActions(dragged('a.png', 'b.pdf'), ALL_TOOLS).map(tile => tile.label), ['Zip', 'Checksum']);
  assert.deepEqual(quickActions(dragged('song.flac'), ALL_TOOLS).map(tile => tile.label), ['To MP3', 'Trim', 'Subtitles', 'Zip', 'Checksum']);
  // A dropped video can become a 9:16 one in one step, the whole picture over a blurred copy of itself.
  assert.deepEqual(ids(dragged('clip.mp4')).slice(0, 4), ['pentad.media media.video {}', 'pentad.media media.gif {}',
    'pentad.media media.vertical {"fit":"blur"}', 'pentad.media media.audio {"format":"mp3"}']);
  assert.equal(quickActions(dragged('backup.zip'), ALL_TOOLS)[0].label, 'Extract here');
  assert.deepEqual(quickActions(dragged('a.pdf'), ['pentad.checksum']).map(tile => tile.label), ['Checksum']);
  assert.deepEqual(quickActions([{ kind: 'text', value: 'hi', mimeType: 'text/plain' }], ALL_TOOLS), []);
});

test('maps file kinds to fallback symbols', async () => {
  const { symbolForMime } = await import('../../quickshell/logic/file-tools.mjs');
  assert.equal(symbolForMime('application/pdf'), 'tools/picture-as-pdf');
  assert.equal(symbolForMime('video/webm'), 'tools/movie');
  assert.equal(symbolForMime('application/x-7z-compressed'), 'tools/folder-zip');
  assert.equal(symbolForMime('inode/directory'), 'tools/folder-open');
  assert.equal(symbolForMime('application/x-unknown'), 'media/description');
});

test('summarizes what is being dragged in a few words', () => {
  assert.equal(dragSummary(dragged('report.pdf')), 'report.pdf');
  assert.equal(dragSummary(dragged('a.pdf', 'b.pdf')), '2 PDFs');
  assert.equal(dragSummary(dragged('a.png', 'b.jpg', 'c.webp')), '3 images');
  assert.equal(dragSummary(dragged('a.png', 'b.pdf')), '2 files');
  assert.equal(dragSummary([{ kind: 'url', value: 'https://x.test' }]), 'Link');
});

const pdf = (name = 'a.pdf') => ({ kind: 'file', uri: `file:///tmp/${encodeURIComponent(name)}`, name, mimeType: 'application/pdf', sizeBytes: 10 });
const video = { kind: 'file', uri: 'file:///tmp/v.mkv', name: 'v.mkv', mimeType: 'video/x-matroska', sizeBytes: 5e9 };
const song = { kind: 'file', uri: 'file:///tmp/s.flac', name: 's.flac', mimeType: 'audio/flac', sizeBytes: 9 };

test('every action maps to an operation the helper implements', async () => {
  const helper = await readFile(new URL('../../tools/pentad_file_tool.py', import.meta.url), 'utf8');
  for (const tool of ['pentad.pdf', 'pentad.images', 'pentad.image-text', 'pentad.media', 'pentad.archive', 'pentad.checksum'])
    for (const action of actionsFor(tool)) assert.match(helper, new RegExp(`'${action.id.replace('.', '\\.')}': \\(`), action.id);
});

test('filters actions by file count and type and keeps a still-valid choice', () => {
  assert.deepEqual(availableActions('pentad.pdf', [pdf()]).map(action => action.id).includes('pdf.merge'), false);
  assert.equal(availableActions('pentad.pdf', [pdf(), pdf('b.pdf')]).some(action => action.id === 'pdf.extract'), false);
  assert.deepEqual(availableActions('pentad.media', [song]).map(action => action.id), ['media.audio', 'media.trim', 'media.subtitles', 'media.silence']);
  // Speech actions take a talking clip; trimming silence works on one file at a time.
  assert.equal(availableActions('pentad.media', [song, { ...song, name: 'b.flac' }]).some(action => action.id === 'media.silence'), false);
  assert.equal(pickAction('pentad.media', [video], 'media.gif'), 'media.gif');
  assert.equal(pickAction('pentad.media', [song], 'media.gif'), 'media.audio');
  assert.equal(pickAction('pentad.archive', [{ ...pdf(), mimeType: 'application/zip', name: 'a.zip' }], ''), 'archive.extract');
  assert.equal(pickAction('pentad.archive', [pdf()], ''), 'archive.create');
});

test('validates required, patterned and password options before running', () => {
  const extract = findAction('pentad.pdf', 'pdf.extract');
  assert.equal(validate(extract, [pdf()], { pages: '' }).ok, false);
  assert.equal(validate(extract, [pdf()], { pages: '1-3; rm' }).ok, false);
  assert.equal(validate(extract, [pdf()], { pages: '1-3, 5, 8-z' }).ok, true);
  assert.equal(validate(extract, [], { pages: '1' }).reason, 'Add files first');
  assert.equal(validate(findAction('pentad.pdf', 'pdf.lock'), [pdf()], { password: 'a\nb' }).ok, false);
  assert.equal(validate(findAction('pentad.media', 'media.gif'), [song], defaultOptions(findAction('pentad.media', 'media.gif'))).ok, false);
});

test('builds helper requests without empty options and keeps passwords verbatim', () => {
  const rotate = findAction('pentad.pdf', 'pdf.rotate');
  assert.deepEqual(requestFor(rotate, [pdf()], { angle: '180', pages: '  ' }),
    { operation: 'pdf.rotate', inputs: ['file:///tmp/a.pdf'], options: { angle: '180' }, timeoutMs: 300000 });
  assert.equal(requestFor(findAction('pentad.pdf', 'pdf.unlock'), [pdf()], { password: ' x ' }).options.password, ' x ');
  assert.equal(runLabel(findAction('pentad.images', 'image.convert'), 3), 'Convert 3 files');
  assert.equal(runLabel(findAction('pentad.pdf', 'pdf.merge'), 3), 'Merge');
});

test('owner password and expected checksum bounds match Shell validation', () => {
  const lock = findAction('pentad.pdf', 'pdf.lock');
  assert.equal(validate(lock, [pdf()], { password: '   ' }).ok, true);
  assert.equal(requestFor(lock, [pdf()], { password: '   ' }).options.password, '   ');
  assert.equal(validate(lock, [pdf()], { password: 'я'.repeat(63) + 'x' }).ok, true);
  assert.equal(validate(lock, [pdf()], { password: 'я'.repeat(64) }).ok, false);
  assert.equal(validate(lock, [pdf()], { password: 'a\0b' }).ok, false);
  assert.equal(validate(lock, [pdf()], { password: '\ud800' }).ok, false);
  const sum = findAction('pentad.checksum', 'checksum');
  assert.equal(validate(sum, [pdf()], { algorithm: 'sha256', expected: 'deadbeef' }).ok, false);
  assert.equal(validate(sum, [pdf()], { algorithm: 'sha256', expected: '0'.repeat(64) }).ok, true);
  assert.equal(validate(sum, [pdf()], { algorithm: 'md5', expected: '0'.repeat(32) }).ok, true);
});

test('merges local file references and rejects text or unsupported files', () => {
  assert.equal(mergeFiles([], [{ kind: 'text', value: 'hi', mimeType: 'text/plain' }], ['application/pdf']).ok, false);
  assert.equal(mergeFiles([], [video], ['application/pdf']).ok, false);
  const first = mergeFiles([], [pdf()], ['application/pdf']);
  assert.equal(first.ok, true);
  assert.ok(first.files[0].compatibleTypes.includes(LOCAL_FILE));
  assert.equal(mergeFiles(first.files, [pdf('b.pdf')], ['application/pdf']).reason, 'choose-replace-or-append');
  assert.equal(mergeFiles(first.files, [pdf(), pdf('b.pdf')], ['application/pdf'], 'append').files.length, 2);
  assert.equal(mergeFiles(first.files, [pdf('b.pdf')], ['application/pdf'], 'replace').files[0].name, 'b.pdf');
  assert.equal(mergeFiles([], [{ ...pdf(), compatibleTypes: ['text/plain', LOCAL_FILE] }], [LOCAL_FILE]).ok, true);
});

test('formats sizes, parents, languages and hand-off items', () => {
  assert.equal(formatBytes(512), '512 B');
  assert.equal(sizeChange(3040870, 101376), '2.9 MB → 99 KB · 97% smaller');
  assert.equal(sizeChange(1000, 2000), '1000 B → 2.0 KB');
  assert.equal(sizeChange(0, 10), '');
  assert.deepEqual(resultFacts({ outputs: [{ sizeBytes: 101376 }], inputBytes: 3040870, outputBytes: 101376 }),
    { count: 1, outputBytes: 101376, inputBytes: 3040870, saved: 97, size: '99 KB', before: '2.9 MB' });
  assert.equal(resultFacts({ outputs: [{ sizeBytes: 2048 }, { sizeBytes: 2048 }], inputBytes: 1024 }).saved, 0);
  assert.equal(resultFacts({ outputs: [{ sizeBytes: 2048 }, { sizeBytes: 2048 }] }).size, '4.0 KB');
  assert.equal(resultFacts(null).count, 0);
  assert.equal(formatBytes(1536), '1.5 KB');
  assert.equal(formatBytes(50 * 1024 * 1024), '50 MB');
  assert.equal(formatBytes(-1), '');
  assert.equal(parentUri('file:///home/a/b.pdf'), 'file:///home/a');
  assert.deepEqual(languageChoices(['ukr', 'afr', 'eng']).map(item => item.id), ['eng', 'afr', 'ukr']);
  assert.deepEqual(outputItems({ outputs: [{ kind: 'folder', uri: 'file:///x' }, { kind: 'file', uri: 'file:///y.pdf', name: 'y.pdf', mimeType: 'application/pdf', sizeBytes: 3 }] }),
    [{ kind: 'file', uri: 'file:///y.pdf', name: 'y.pdf', mimeType: 'application/pdf', sizeBytes: 3, compatibleTypes: ['application/pdf', LOCAL_FILE] }]);
});

test('an archive password field appears only once the archive asks for it', () => {
  const extract = findAction('pentad.archive', 'archive.extract');
  assert.deepEqual(shownOptions(extract, []).map(option => option.id), []);
  assert.equal(requestedOption(extract, 'backup.zip is encrypted; enter its password'), 'password');
  assert.equal(requestedOption(extract, 'Wrong password'), 'password');
  assert.equal(requestedOption(extract, 'backup.zip is empty'), '');
  assert.deepEqual(shownOptions(extract, ['password']).map(option => option.id), ['password']);
  assert.deepEqual(shownOptions(extract, [], { password: 'x' }).map(option => option.id), ['password']);
  // Other actions show every option as before.
  const unlock = findAction('pentad.pdf', 'pdf.unlock');
  assert.deepEqual(shownOptions(unlock, []).map(option => option.id), ['password']);
  assert.equal(requestedOption(findAction('pentad.pdf', 'pdf.merge'), 'Wrong password'), '');
});

test('the action preview states what an action will make of the files', () => {
  const photo = [{ uri: 'file:///p/wall.jpeg', name: 'wall.jpeg', mimeType: 'image/jpeg', sizeBytes: 3_000_000 }];
  const resize = findAction('pentad.images', 'image.resize');
  const known = outcome(resize, { size: '1280' }, photo, [6016, 3384]);
  assert.equal(known.before, '6016 × 3384');
  assert.equal(known.after, '1280 × 720');
  assert.ok(Math.abs(known.scale - 1280 / 6016) < 1e-9);
  assert.equal(outcome(resize, { size: '3840' }, photo, [1000, 500]).after, '1000 × 500', 'never enlarges');
  assert.equal(outcome(resize, { size: '50%' }, photo, null).after, 'Half size');
  assert.equal(outcome(resize, { size: '640' }, photo, null).after, 'Longest side 640');
  const convert = outcome(findAction('pentad.images', 'image.convert'), { format: 'webp' }, photo, null);
  assert.deepEqual([convert.before, convert.after], ['JPG', 'WebP']);
  const rotate = findAction('pentad.images', 'image.rotate');
  assert.equal(outcome(rotate, { transform: '270' }, photo, null).turn, 270);
  assert.equal(outcome(rotate, { transform: 'flip-h' }, photo, null).mirror, 'h');
  assert.equal(outcome(findAction('pentad.images', 'image.strip'), {}, photo, null).after, 'Remove metadata');
  const two = outcome(findAction('pentad.images', 'image.compress'), {}, photo.concat(photo), [10, 10]);
  assert.equal(two.before, '2 files · 5.7 MB');
  assert.equal(two.after, 'Balanced');
  assert.equal(outcome(null, {}, photo, null).after, '');
});

test('every file action has its own dial icon in the bundled packs', async () => {
  for (const toolId of ['pentad.pdf', 'pentad.images', 'pentad.image-text', 'pentad.media', 'pentad.archive', 'pentad.checksum']) {
    for (const action of actionsFor(toolId)) {
      const symbol = actionSymbol(action);
      assert.notEqual(symbol, 'tools/pages', action.id);
      await readFile(new URL('../../quickshell/assets/icons/material/' + symbol + '-symbolic.svg', import.meta.url));
    }
  }
});
