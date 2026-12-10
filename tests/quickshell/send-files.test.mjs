import test from 'node:test';
import assert from 'node:assert/strict';
import { sendTarget, sendTargets, targetTakes, SEND_METHODS } from '../../quickshell/logic/send-files.mjs';
import { defaults as configDefaults, parseDocument } from '../../quickshell/logic/config.mjs';

test('a drop to send goes the chosen way, or the way that works', () => {
  assert.equal(sendTarget('auto', true, true), 'phone');
  assert.equal(sendTarget('auto', false, true), 'localsend');
  assert.equal(sendTarget('auto', false, false), '');
  assert.equal(sendTarget('localsend', true, true), 'localsend');
  assert.equal(sendTarget('localsend', true, false), 'phone');
  assert.equal(sendTarget('kdeconnect', false, true), 'localsend');
  assert.equal(sendTarget('ask', true, true), 'ask');
  assert.equal(sendTarget('ask', false, true), 'localsend');
  assert.equal(sendTarget('anything', true, false), 'phone');
});

test('interface.sendFiles defaults to auto and keeps only known methods', () => {
  assert.equal(configDefaults.interface.sendFiles, 'auto');
  assert.equal(parseDocument('interface', '{}').value.sendFiles, 'auto');
  for (const method of SEND_METHODS)
    assert.equal(parseDocument('interface', JSON.stringify({ ...configDefaults.interface, sendFiles: method })).value.sendFiles, method);
  assert.equal(parseDocument('interface', '{"sendFiles":"bluetooth"}').ok, false);
});

test('the drawer offers one send target per way, and both for "Ask each time"', () => {
  assert.deepEqual(sendTargets('auto', true, true), ['phone']);
  assert.deepEqual(sendTargets('ask', true, true), ['phone', 'localsend']);
  assert.deepEqual(sendTargets('ask', false, true), ['localsend']);
  assert.deepEqual(sendTargets('localsend', true, true), ['localsend']);
  assert.deepEqual(sendTargets('auto', false, false), []);
});

test('the phone takes files and links, LocalSend only files', () => {
  const file = { kind: 'file', uri: 'file:///tmp/a.png' };
  const link = { kind: 'url', value: 'https://example.org' };
  const text = { kind: 'text', value: 'hello' };
  assert.equal(targetTakes('phone', [file, link]), true);
  assert.equal(targetTakes('phone', [text]), false);
  assert.equal(targetTakes('localsend', [file]), true);
  assert.equal(targetTakes('localsend', [file, link]), false);
  // Not read yet: some sources hand their data over only on release.
  assert.equal(targetTakes('phone', []), true);
  assert.equal(targetTakes('stash', [file]), false);
});
