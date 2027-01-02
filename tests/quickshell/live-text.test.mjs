import test from 'node:test';
import assert from 'node:assert/strict';
import { placeWords, indexLines, lineBoxes, wordAt, selectRange, sameRange, allRange, selectionText, selectionBoxes, redactionBoxes, statusCardPosition, MAX_WORDS }
  from '../../quickshell/logic/live-text.mjs';

const raw = [
  { text: 'Hello', x: 10, y: 20, width: 60, height: 30, line: '1.1.1' },
  { text: 'world', x: 80, y: 20, width: 70, height: 30, line: '1.1.1' },
  { text: ' ', x: 160, y: 20, width: 5, height: 30, line: '1.1.1' },
  { text: 'second', x: 10, y: 70, width: 90, height: 28, line: '2.1.1' },
  { text: 'line', x: 110, y: 72, width: 40, height: 26, line: '2.1.1' },
  { text: 'bad', x: 0, y: 0, width: 0, height: 10, line: '3.1.1' },
];
const words = placeWords(raw, { x: 100, y: 200 }, 2);

test('words move into the frame, numbered in reading order with their line', () => {
  assert.equal(words.length, 4);
  assert.deepEqual(words[0], { index: 0, row: 0, text: 'Hello', x: 105, y: 210, width: 30, height: 15 });
  assert.deepEqual(words.map(word => word.row), [0, 0, 1, 1]);
  assert.deepEqual(words.map(word => word.index), [0, 1, 2, 3]);
  assert.deepEqual(placeWords(null), []);
  const many = Array.from({ length: MAX_WORDS + 5 }, (_, i) => ({ text: 'w', x: i, y: 0, width: 1, height: 1, line: 'a' }));
  assert.equal(placeWords(many).length, MAX_WORDS);
});

test('a line box wraps its words', () => {
  assert.deepEqual(lineBoxes(words), [
    { x: 105, y: 210, width: 70, height: 15, row: 0 },
    { x: 105, y: 235, width: 70, height: 14, row: 1 },
  ]);
});

test('a point picks the word under it or the nearest one on the nearest line', () => {
  assert.equal(wordAt(words, { x: 110, y: 215 }), 0);
  assert.equal(wordAt(words, { x: 170, y: 215 }), 1);
  assert.equal(wordAt(words, { x: 400, y: 240 }), 3, 'right of the second line');
  assert.equal(wordAt(words, { x: 0, y: 0 }), 0, 'above everything');
  assert.equal(wordAt(words, { x: 170, y: 900 }), 3, 'below everything');
  assert.equal(wordAt([], { x: 0, y: 0 }), -1);
  assert.equal(wordAt(words, null), -1);
});

test('a drag selects in reading order either way, and its text keeps the lines', () => {
  const range = selectRange(words, { x: 170, y: 215 }, { x: 110, y: 240 });
  assert.deepEqual(range, { start: 1, end: 2 });
  assert.equal(selectionText(words, range), 'world\nsecond');
  assert.equal(selectionText(words, allRange(words)), 'Hello world\nsecond line');
  assert.equal(selectionText(words, null), '');
  assert.equal(allRange([]), null);
  assert.equal(selectRange([], { x: 0, y: 0 }, { x: 1, y: 1 }), null);
});

test('selection and redaction boxes', () => {
  const range = { start: 1, end: 2 };
  assert.deepEqual(selectionBoxes(words, range), [
    { x: 140, y: 210, width: 35, height: 15 },
    { x: 105, y: 235, width: 45, height: 14 },
  ]);
  assert.deepEqual(redactionBoxes(words, range, 2, { x: 100, y: 200, width: 74, height: 100 }), [
    { x: 138, y: 208, width: 36, height: 19 },
    { x: 103, y: 233, width: 49, height: 18 },
  ]);
  assert.deepEqual(redactionBoxes(words, range, 0, { x: 500, y: 500, width: 10, height: 10 }), []);
});

test('right-edge OCR card stays in the view and prefers keeping the selected crop clear', () => {
  const view = { width: 320, height: 560 }, crop = { x: 160, y: 84, width: 144, height: 302 };
  const toolbar = { x: 116, y: 100, width: 36, height: 285 };
  assert.deepEqual(statusCardPosition(view, crop, { width: 264, height: 100 }, toolbar, 8), { x: 48, y: 394 });
  assert.deepEqual(statusCardPosition(view, crop, { width: 264, height: 36 }, toolbar, 8), { x: 48, y: 394 });
  const lowerBar = { x: 8, y: 397, width: 304, height: 40 };
  assert.deepEqual(statusCardPosition(view, crop, { width: 264, height: 100 }, lowerBar, 8), { x: 48, y: 445 });
  assert.deepEqual(statusCardPosition(view, crop, { width: 264, height: 36 }, lowerBar, 8), { x: 48, y: 445 });
  assert.deepEqual(statusCardPosition(view, null, { width: 264, height: 36 }, toolbar, 8), { x: 0, y: 0 });
});

test('OCR status moves away from a toolbar near the crop, with a contained fallback on short views', () => {
  const crop = { x: 15, y: 84, width: 189, height: 160 }, size = { width: 204, height: 66 };
  assert.deepEqual(statusCardPosition({ width: 220, height: 420 }, crop, size,
    { x: 8, y: 250, width: 204, height: 36 }, 8), { x: 8, y: 294 });
  const fallback = statusCardPosition({ width: 220, height: 145 }, { ...crop, y: 9 }, size,
    { x: 8, y: 8, width: 204, height: 129 }, 8);
  assert.equal(fallback.x, 8);
  assert.ok(fallback.y >= 8 && fallback.y + size.height <= 137);
});

test('prepared line geometry preserves reading-order ties, reversed drags and replacement snapshots', () => {
  const overlap = placeWords([
    { text: 'first', x: 10, y: 10, width: 10, height: 20, line: 'a' },
    { text: 'second', x: 30, y: 10, width: 10, height: 20, line: 'a' },
    { text: 'overlapping', x: 25, y: 15, width: 10, height: 20, line: 'b' },
    { text: 'last', x: 15, y: 45, width: 20, height: 10, line: 'a' },
  ], { x: 0, y: 0 }, 1);
  const index = indexLines(overlap);
  assert.deepEqual(index.map(line => [line.start, line.end]), [[0, 2], [2, 3], [3, 4]]);
  assert.deepEqual(lineBoxes(overlap, index), lineBoxes(overlap));
  assert.equal(wordAt(overlap, { x: 25, y: 18 }, index), 0, 'first row and first word win equal-distance ties');
  const range = selectRange(overlap, { x: 25, y: 52 }, { x: 35, y: 18 }, index);
  assert.deepEqual(range, { start: 1, end: 3 });
  assert.equal(selectionText(overlap, range), 'second\noverlapping\nlast');
  const replacement = overlap.slice(2);
  assert.equal(wordAt(replacement, { x: 25, y: 18 }, indexLines(replacement)), 2);
  assert.deepEqual(indexLines([]), []);
  assert.equal(selectRange([], { x: 10, y: 10 }, { x: 20, y: 20 }, []), null);
});

test('equivalent drag ranges keep the same selection, changed endpoints and clearing do not', () => {
  assert.equal(sameRange(null, null), true);
  assert.equal(sameRange({ start: 2, end: 5 }, { start: 2, end: 5 }), true);
  assert.equal(sameRange({ start: 2, end: 5 }, { start: 2, end: 6 }), false);
  assert.equal(sameRange({ start: 2, end: 5 }, { start: 1, end: 5 }), false);
  assert.equal(sameRange({ start: 0, end: 0 }, null), false);
  assert.equal(sameRange(null, { start: 0, end: 0 }), false);
});

test('indexed selection boxes equal the original per-word geometry across complete and partial lines', () => {
  const many = placeWords(Array.from({ length: 60 }, (_, i) => ({
    text: 'w' + i, x: (i % 5) * 13 + (i % 2 ? 0.1 : 0.3),
    y: Math.floor(i / 5) * 17 + (i % 3), width: 10 + (i % 7), height: 12 + (i % 4),
    line: Math.floor(i / 5),
  })), { x: 0.13, y: 0.37 }, 1.31);
  const index = indexLines(many);
  for (let start = -2; start <= many.length + 2; start++) {
    for (let end = -2; end <= many.length + 2; end++) {
      const range = { start, end };
      assert.deepEqual(selectionBoxes(many, range, index), selectionBoxes(many, range));
    }
  }
  assert.deepEqual(selectionBoxes(many, null, index), []);
  assert.deepEqual(selectionBoxes(many, { start: 0.2, end: 5 }, index), []);
  assert.deepEqual(selectionBoxes([], { start: 0, end: 1 }, []), []);
});
