import test from 'node:test';
import assert from 'node:assert/strict';
import { transform, preview, KINDS } from '../../quickshell/logic/instant-text.mjs';
import { feedbackFor, workingTitle } from '../../quickshell/logic/tool-feedback.mjs';
import { ACTIONS } from '../../quickshell/logic/hotkeys.mjs';

test('every text hotkey names a known kind', () => {
  for (const item of ACTIONS.filter(entry => entry.instant)) assert.ok(KINDS.includes(item.instant), item.id);
});

test('text tools transform the selection and say what they copied', () => {
  assert.deepEqual(transform('upper', 'hello world'), { ok: true, value: 'HELLO WORLD', title: 'Converted text copied' });
  assert.equal(transform('title', 'hello world').value, 'Hello World');
  assert.equal(transform('clean', 'a  \r\nb\t\n\n').value, 'a\nb');
  assert.equal(transform('decode', 'aGVsbG8=').value, 'hello');
  assert.equal(transform('json', '{"a":1}').value, '{\n  "a": 1\n}');
  assert.equal(transform('color', '#ff0000').value, 'rgb(255, 0, 0)');
  assert.equal(transform('color', 'rgb(255, 0, 0)').value, '#ff0000');
  assert.equal(transform('timestamp', '2024-01-01T00:00:00Z').value, '1704067200');
  assert.ok(transform('timestamp', '1704067200').value.startsWith('2024-01-01') || transform('timestamp', '1704067200').value.startsWith('2023-12-31'));
});

test('empty, oversized and unreadable input fail with a reason', () => {
  assert.deepEqual(transform('upper', '   '), { ok: false, reason: 'Select some text first' });
  assert.equal(transform('upper', 'x'.repeat(262145)).reason, 'The text is too long');
  assert.equal(transform('json', '{nope').reason, 'This is not valid JSON');
  assert.equal(transform('color', 'banana').reason, 'This is not a colour');
  assert.equal(transform('nope', 'x').ok, false);
});

test('the island shows a short look at the result, and the failure reason', () => {
  assert.equal(preview('  first line  \nsecond'), 'first line');
  assert.equal(preview('x'.repeat(60), 10), 'xxxxxxxxx…');
  assert.deepEqual(feedbackFor('instant-text', { ok: true, title: 'Colour copied', detail: '#fff' }),
    { tone: 'success', title: 'Colour copied', detail: '#fff' });
  assert.deepEqual(feedbackFor('instant-text', { ok: false, reason: 'instant', message: 'Select some text first' }),
    { tone: 'error', title: 'Select some text first', detail: '' });
  assert.equal(workingTitle('text-translate'), 'Translating…');
});
