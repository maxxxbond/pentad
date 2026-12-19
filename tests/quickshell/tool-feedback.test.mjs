import test from 'node:test';
import assert from 'node:assert/strict';
import { FLASH_MS, SCAN_MIN_MS, areaOnScreen, captureKinds, exportFeedback, feedbackFor, scanFinishDelay, scanKinds, wordCount, workingTitle }
  from '../../quickshell/logic/tool-feedback.mjs';
import { regionActions } from '../../quickshell/logic/bar-tools.mjs';

test('words are counted across lines and spaces', () => {
  assert.equal(wordCount(' One  capture\nbutton '), 3);
  assert.equal(wordCount(''), 0);
  assert.equal(wordCount(null), 0);
});

test('a successful tool says what it did, with the word count for text', () => {
  assert.deepEqual(feedbackFor('ocr', { ok: true, reason: 'ok', words: 43 }), { tone: 'success', title: 'Text copied', detail: '43 words' });
  assert.deepEqual(feedbackFor('ocr', { ok: true, reason: 'ok', words: 1 }).detail, '1 word');
  assert.equal(feedbackFor('ocr', { ok: true, reason: 'ok' }).detail, '');
  assert.equal(feedbackFor('translate', { ok: true }).title, 'Translation copied');
  assert.equal(feedbackFor('image-search', { ok: true, reason: 'opened' }).title, 'Opened in the browser');
});

test('a recording says so when it stops, not when it starts', () => {
  assert.equal(feedbackFor('record', { ok: true, reason: 'ok', message: 'Recording started' }), null);
  assert.deepEqual(feedbackFor('record', { ok: true, reason: 'ok', message: 'Recording stopped', path: '/home/u/Pictures/Pentad/a.mp4' }),
    { tone: 'success', title: 'Recording saved', detail: 'a.mp4', path: '/home/u/Pictures/Pentad/a.mp4' });
});

test('failures explain themselves; a cancel or an engine choice stays quiet', () => {
  assert.deepEqual(feedbackFor('ocr', { ok: false, reason: 'no-text' }), { tone: 'error', title: 'No text found', detail: 'Try a larger area' });
  assert.equal(feedbackFor('qr-scan', { ok: false, reason: 'no-text' }).title, 'No code found');
  assert.equal(feedbackFor('translate', { ok: false, reason: 'missing-key' }).title, 'No API key');
  assert.equal(feedbackFor('ocr', { ok: false, reason: 'whatever' }).tone, 'error');
  assert.equal(feedbackFor('ocr', { ok: false, reason: 'cancelled' }), null);
  assert.equal(feedbackFor('image-search', { ok: true, reason: 'choose' }), null);
  assert.equal(feedbackFor('ocr', null), null);
});

test('text goes through the translation functions', () => {
  const text = (source, args) => '[' + source.replace(/\{(\w+)\}/g, (m, k) => args[k]) + ']';
  const plural = (count, one, other) => '<' + (count === 1 ? one : other).replace('{count}', count) + '>';
  assert.deepEqual(feedbackFor('ocr', { ok: true, words: 2 }, text, plural), { tone: 'success', title: '[Text copied]', detail: '<2 words>' });
  assert.equal(workingTitle('ocr', text), '[Reading text…]');
  assert.equal(workingTitle('unknown'), 'Working…');
});

test('overlay exports report the saved file or the copy', () => {
  assert.deepEqual(exportFeedback({ saved: true, path: '/p/shot.png', copied: true }), { tone: 'success', title: 'Screenshot saved', detail: 'shot.png' });
  assert.equal(exportFeedback({ copied: true }).title, 'Screenshot copied');
  assert.equal(exportFeedback({}), null);
  assert.equal(exportFeedback(null), null);
});

test('Capture stands for area tools only, and a flash is short', () => {
  for (const kind of captureKinds) if (kind !== 'screenshot') assert.ok(regionActions.includes(kind), kind);
  assert.ok(FLASH_MS >= 1000 && FLASH_MS <= 2500);
});

test('the scanner covers the tools that read the chosen area', () => {
  assert.deepEqual([...scanKinds].sort(), ['image-search', 'ocr', 'qr-scan', 'translate']);
  for (const kind of scanKinds) assert.ok(captureKinds.includes(kind), kind);
});

test('a result waits until the beam has crossed the area once', () => {
  assert.equal(scanFinishDelay(1000, 1000), SCAN_MIN_MS);
  assert.equal(scanFinishDelay(1000, 1300), SCAN_MIN_MS - 300);
  assert.equal(scanFinishDelay(1000, 5000), 0);
  assert.equal(scanFinishDelay(1000, 500), SCAN_MIN_MS);
  assert.equal(scanFinishDelay(NaN, 1000), 0);
});

test('the scanned area is drawn only on the output it is on, in that output\'s coordinates', () => {
  const left = { x: 0, y: 0, width: 1920, height: 1080 };
  const right = { x: 1920, y: 0, width: 2560, height: 1440 };
  const area = { x: 2000, y: 100, width: 300, height: 200 };
  assert.equal(areaOnScreen(area, left), null);
  assert.deepEqual(areaOnScreen(area, right), { x: 80, y: 100, width: 300, height: 200 });
  // An area across the seam belongs to the output holding its centre.
  assert.deepEqual(areaOnScreen({ x: 1800, y: 0, width: 100, height: 50 }, left), { x: 1800, y: 0, width: 100, height: 50 });
  assert.equal(areaOnScreen({ x: 10, y: 10, width: 0, height: 20 }, left), null);
  assert.equal(areaOnScreen(null, left), null);
  assert.equal(areaOnScreen(area, null), null);
});

test('a translation card sits over the area it was read from, inside its screen', async () => {
  const { cardPlacement, screenFor } = await import('../../quickshell/logic/tool-feedback.mjs');
  const screens = [{ x: 0, y: 0, width: 1920, height: 1080 }, { x: 1920, y: 0, width: 2560, height: 1440 }];
  assert.equal(screenFor({ x: 2000, y: 100, width: 400, height: 80 }, screens), 1);
  assert.equal(screenFor({ x: 100, y: 100, width: 400, height: 80 }, screens), 0);
  assert.equal(screenFor(null, screens), -1);
  assert.equal(screenFor({ x: 9000, y: 9000, width: 10, height: 10 }, screens), -1);
  assert.deepEqual(cardPlacement({ x: 2000, y: 100, width: 400, height: 80 }, screens[1], { height: 120 }), { x: 80, y: 100, width: 400 });
  assert.deepEqual(cardPlacement({ x: 10, y: 1050, width: 60, height: 20 }, screens[0], { height: 200 }), { x: 16, y: 864, width: 280 },
    'a narrow area near the bottom left gets a readable card moved up into the screen');
  assert.deepEqual(cardPlacement({ x: 0, y: 0, width: 1900, height: 500 }, screens[0], { height: 100 }), { x: 16, y: 16, width: 560 });
  assert.deepEqual(cardPlacement({ x: 0, y: 0, width: 200, height: 100 }, { x: 0, y: 0, width: 240, height: 400 }, { height: 50 }),
    { x: 16, y: 16, width: 208 }, 'a screen narrower than the card leaves the margins');
  assert.equal(cardPlacement(null, screens[0]), null);
});
