import test from 'node:test';
import assert from 'node:assert/strict';
import { FLASH_MS, captureKinds, exportFeedback, feedbackFor, wordCount, workingTitle }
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
    { tone: 'success', title: 'Recording saved', detail: 'a.mp4' });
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
