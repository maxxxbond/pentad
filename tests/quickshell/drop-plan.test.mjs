import test from 'node:test';
import assert from 'node:assert/strict';
import { dropPlan, dropPreview, heldSummary, resultName, runsOnDrop } from '../../quickshell/logic/drop-plan.mjs';
import { guessItems } from '../../quickshell/logic/file-tools.mjs';
import { classifyText } from '../../quickshell/logic/tool-catalog.mjs';

const tool = (id, accepts, extra = {}) => ({ manifest: { id, name: id, tool: Object.assign({ category: 'Convert', accepts, maxItems: 20, multiple: true, maxBytes: 1 << 30 }, extra) } });
const LOCAL = 'application/x-pentad-local-file';
const ENTRIES = [tool('pentad.pdf', ['application/pdf']), tool('pentad.images', ['image/*']), tool('pentad.image-text', ['image/*']),
  tool('pentad.media', ['video/*', 'audio/*']), tool('pentad.archive', [LOCAL]), tool('pentad.checksum', [LOCAL]),
  tool('pentad.translate', ['text/plain']), tool('pentad.text-case', ['text/plain']), tool('pentad.json', ['application/json']),
  tool('pentad.units', ['text/x-unit'])];
const files = (...names) => guessItems(names.map(name => ({ kind: 'file', uri: 'file:///tmp/' + encodeURIComponent(name) })));

test('result names follow the file helpers', () => {
  const [png] = files('holiday.png');
  assert.equal(resultName('image.convert', { format: 'webp' }, png), 'holiday.webp');
  assert.equal(resultName('image.resize', { size: '1920' }, png), 'holiday-1920.png');
  assert.equal(resultName('image.resize', { size: '50%' }, png), 'holiday-half.png');
  assert.equal(resultName('pdf.compress', {}, files('Q3 report.pdf')[0]), 'Q3 report-compressed.pdf');
  assert.equal(resultName('media.video', {}, files('clip.mp4')[0]), 'clip-compressed.mp4');
  assert.equal(resultName('media.video', {}, files('clip.mov')[0]), 'clip.mp4');
  assert.equal(resultName('archive.extract', {}, files('backup.tar.gz')[0]), 'backup');
  assert.equal(resultName('image.ocr', {}, png), '');
  assert.equal(resultName('media.subtitles', {}, files('talk.mp4')[0]), 'talk.srt');
  assert.equal(resultName('media.subtitles', { format: 'vtt' }, files('talk.mp4')[0]), 'talk.vtt');
  assert.equal(resultName('media.subtitles', { burn: 'yes' }, files('talk.mov')[0]), 'talk-subtitled.mp4');
  assert.equal(resultName('media.silence', {}, files('talk.mov')[0]), 'talk-cut.mov');
});

test('an image keeps only the tools that take it and gets one-step targets with their result', () => {
  const items = files('holiday.png');
  const plan = dropPlan(items, ENTRIES);
  assert.deepEqual(plan.tools, ['pentad.images', 'pentad.image-text', 'pentad.archive', 'pentad.checksum']);
  assert.equal(plan.hidden, ENTRIES.length - 4);
  assert.equal(plan.best.length, 4);
  assert.deepEqual(plan.best.map(tile => tile.actionId), ['image.convert', 'image.resize', 'image.compress', 'image.ocr']);
  assert.deepEqual(plan.best[0].hint, { source: '{name}', args: { name: 'holiday.jpg' } });
  assert.equal(plan.best[0].runs, true);
  const ocr = plan.best.find(tile => tile.actionId === 'image.ocr');
  assert.equal(ocr.hint.source, 'Text');
});

test('text gets its tools as targets and hides file tools', () => {
  const plan = dropPlan([classifyText('hello world')], ENTRIES, { names: { 'pentad.translate': 'Translate' } });
  assert.deepEqual(plan.tools, ['pentad.translate', 'pentad.text-case']);
  assert.deepEqual(plan.best.map(tile => tile.toolId), ['pentad.translate', 'pentad.text-case']);
  assert.equal(plan.best[0].label, 'Translate');
  assert.equal(plan.best[0].runs, false);
});

test('an offer that cannot be read yet rules nothing out', () => {
  const plan = dropPlan([], ENTRIES);
  assert.equal(plan.unknown, true);
  assert.equal(plan.tools.length, ENTRIES.length);
  assert.equal(plan.hidden, 0);
});

test('actions that need input do not start on drop', () => {
  const pdf = files('a.pdf');
  assert.equal(runsOnDrop({ toolId: 'pentad.pdf', actionId: 'pdf.text' }, pdf), true);
  // A choice the target leaves open (how much to compress) is made before anything runs.
  assert.equal(runsOnDrop({ toolId: 'pentad.pdf', actionId: 'pdf.compress' }, pdf), false);
  assert.equal(runsOnDrop({ toolId: 'pentad.images', actionId: 'image.compress' }, files('a.png')), false);
  assert.equal(runsOnDrop({ toolId: 'pentad.images', actionId: 'image.convert', options: { format: 'webp' } }, files('a.png')), true);
  assert.equal(runsOnDrop({ toolId: 'pentad.images', actionId: 'image.strip' }, files('a.png')), true);
  assert.equal(runsOnDrop({ toolId: 'pentad.image-text', actionId: 'image.ocr' }, files('a.png')), true);
  assert.equal(runsOnDrop({ toolId: 'pentad.pdf', actionId: 'pdf.extract' }, pdf), false);
  assert.equal(runsOnDrop({ toolId: 'pentad.pdf', actionId: 'pdf.lock' }, pdf), false);
  assert.equal(runsOnDrop({ toolId: 'pentad.media', actionId: 'media.trim' }, files('a.mp4')), false);
  assert.equal(runsOnDrop({ toolId: 'pentad.pdf', actionId: 'pdf.merge' }, pdf), false);
  assert.equal(runsOnDrop({ toolId: 'pentad.pdf' }, pdf), false);
});

test('the preview names what a release produces', () => {
  const items = files('holiday.png');
  const tile = { toolId: 'pentad.images', actionId: 'image.convert', options: { format: 'webp' }, label: 'To WebP' };
  const preview = dropPreview(items, { kind: 'action', tile }, { 'pentad.images': 'Image converter' });
  assert.deepEqual(preview.from.title.args, { name: 'holiday.png' });
  assert.deepEqual(preview.to.title.args, { name: 'holiday.webp' });
  assert.equal(preview.release.source, 'Release to start');
  const pages = dropPreview(files('a.pdf'), { kind: 'action', tile: { toolId: 'pentad.pdf', actionId: 'pdf.extract', label: 'Pick pages' } }, {});
  assert.equal(pages.release.source, 'Release to set up');
  assert.equal(dropPreview(items, { kind: 'stash' }).release.source, 'Release to keep');
  assert.deepEqual(dropPreview(items, { kind: 'tool', toolId: 'pentad.checksum' }, { 'pentad.checksum': 'Checksum' }).to.title.args, { name: 'Checksum' });
  assert.equal(dropPreview([], { kind: 'stash' }), null);
  const many = dropPreview(files('a.png', 'b.png'), { kind: 'action', tile }, {});
  assert.deepEqual(many.to.title, { source: '{count} files', args: { count: 2 } });
});

test('the held summary reads type and size when known', () => {
  assert.deepEqual(heldSummary(files('holiday.png')).detail, { source: '{type} file', args: { type: 'PNG' } });
  const known = [{ kind: 'file', name: 'a.pdf', sizeBytes: 2048 }];
  assert.deepEqual(heldSummary(known).detail, { source: '{type} · {size}', args: { type: 'PDF', size: '2.0 KB' } });
  assert.equal(heldSummary([classifyText('abc')]).detail.args.count, 3);
  assert.equal(heldSummary([]).title.source, 'Dragged content');
  assert.equal(heldSummary(files('a.png', 'b.png')).title.args.count, 2);
});
