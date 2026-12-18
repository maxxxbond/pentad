import assert from 'node:assert/strict';
import test from 'node:test';
import { english } from '../../quickshell/logic/i18n.mjs';
import { clipFacts, clipKind, kind, windowsFact } from '../../quickshell/logic/spotlight-presentation.mjs';

function recordingText() {
  return {
    calls: [],
    text(source) {
      this.calls.push(source);
      return '[' + source + ']';
    },
  };
}

test('result kinds look up only the displayed label; source groups and Emoji are already display text', () => {
  const tr = recordingText();
  for (const [result, expected] of [
    [{ category: 'app' }, '[App]'], [{ category: 'calc' }, '[Calculation]'],
    [{ category: 'clipboard' }, '[Clipboard]'], [{ category: 'web' }, '[Web search]'],
    [{ category: 'window' }, '[Window]'], [{ category: 'command' }, '[Command]'],
    [{ category: 'file', preview: { kind: 'folder' } }, '[Folder]'], [{ category: 'file' }, '[File]'],
    [{ category: 'source', group: 'My tools' }, 'My tools'], [{ category: 'emoji' }, 'Emoji'],
    [{ category: 'unknown' }, ''], [null, ''],
  ]) assert.equal(kind(tr, result), expected);
  assert.deepEqual(tr.calls, ['App', 'Calculation', 'Clipboard', 'Web search', 'Window', 'Command', 'Folder', 'File']);
  assert.equal(kind(tr, { category: 'source' }), '');
});

test('clipboard kinds make a single lookup for a known, absent or unrecognized kind', () => {
  const tr = recordingText();
  for (const [input, name] of [
    ['image', 'Image'], ['link', 'Link'], ['color', 'Color'], ['path', 'Path'],
    ['text', 'Text'], ['unknown', 'Text'], [undefined, 'Text'],
  ]) assert.equal(clipKind(tr, { preview: { kind: input } }), '[' + name + ']');
  assert.deepEqual(tr.calls, ['Image', 'Link', 'Color', 'Path', 'Text', 'Text', 'Text']);
});

test('image facts preserve dimensions, optional format details and malformed cliphist fallback', () => {
  const image = content => ({ preview: { kind: 'image', content } });
  assert.deepEqual(clipFacts(english, image('PNG image (128x32, 2 KiB)'), { length: 5, lines: 2 }),
    [['Kind', 'Image'], ['Size', '128 × 32'], ['Format', 'PNG · 2 KiB']]);
  assert.deepEqual(clipFacts(english, image('JPEG image (80x42)')),
    [['Kind', 'Image'], ['Size', '80 × 42'], ['Format', 'JPEG']]);
  assert.deepEqual(clipFacts(english, image('PNG image'), { length: 5, lines: 2 }), [['Kind', 'Image']]);
});

test('clipboard facts omit absent site and selection; preserve zero characters and multiline order', () => {
  assert.deepEqual(clipFacts(english, null), [['Kind', 'Text']]);
  assert.deepEqual(clipFacts(english, { preview: { kind: 'link' } }), [['Kind', 'Link']]);
  assert.deepEqual(clipFacts(english, { preview: { kind: 'link', host: 'example.org' } }, { length: 30, lines: 3 }),
    [['Kind', 'Link'], ['Site', 'example.org'], ['Characters', '30'], ['Lines', '3']]);
  assert.deepEqual(clipFacts(english, {}, { length: 0, lines: 1 }), [['Kind', 'Text'], ['Characters', '0']]);
});

test('window facts localize the full count and at most three distinct workspace labels, in first-seen order', () => {
  const tr = {
    calls: [],
    text(source, args) {
      this.calls.push([source, args]);
      return '[' + args.list + ']';
    },
    plural(n, one, other, args) {
      this.calls.push([n, one, other, args]);
      return '#' + n;
    },
  };
  assert.equal(windowsFact(tr, [2, '', '2', undefined, 'code', 0, 7].map(workspace => ({ workspace }))),
    '#7 · [2, code, 0]');
  assert.deepEqual(tr.calls, [[7, '{count} window', '{count} windows', { count: 7 }],
    ['workspace {list}', { list: '2, code, 0' }]]);
  assert.equal(windowsFact(english, []), '0 windows');
  assert.equal(windowsFact(english, [{}]), '1 window');
  assert.equal(windowsFact({ text: english.text }, [{ workspace: 4 }]), '1 windows · workspace 4');
});
