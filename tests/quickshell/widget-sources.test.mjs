import test from 'node:test';
import assert from 'node:assert/strict';
import { candidatesFrom, parseLink, reasonText, shortCommit, validLink } from '../../quickshell/logic/widget-sources.mjs';

const manifest = { id: 'example.greeting', name: 'Greeting', version: '1.0.0', apiVersion: 1, entry: 'View.qml', allowedSlots: ['sidebar-left'] };

test('links are https only, and a page link names the branch and folder', () => {
  assert.equal(validLink('https://github.com/a/b'), true);
  assert.equal(validLink('git@github.com:a/b.git'), false);
  assert.equal(validLink('http://example.org/a'), false);
  assert.deepEqual(parseLink('https://github.com/a/widgets/tree/main/clock'), { url: 'https://github.com/a/widgets', ref: 'main', path: 'clock' });
  assert.deepEqual(parseLink('https://gitlab.com/a/w/-/tree/dev'), { url: 'https://gitlab.com/a/w', ref: 'dev', path: '' });
  assert.deepEqual(parseLink(' https://example.org/w.git/ '), { url: 'https://example.org/w.git', ref: '', path: '' });
});

test('candidates are checked with the registry rules before installing', () => {
  const reply = { ok: true, token: 'clone-abc123', widgets: [
    { path: 'greeting', manifest },
    { path: 'broken', manifest: { id: 'x', entry: '../escape.qml' } },
    { path: 'clock', manifest: Object.assign({}, manifest, { id: 'pentad.clock', name: 'Clock' }) },
  ] };
  const catalog = { 'pentad.clock': { builtin: true }, 'example.greeting': { builtin: false } };
  const found = candidatesFrom(reply, catalog);
  assert.deepEqual(found.map(item => [item.id, item.problem, item.installed]), [
    ['example.greeting', '', true], ['x', 'invalid-manifest', false], ['pentad.clock', 'builtin', false]]);
  assert.ok(found[1].errors.length > 0);
  assert.deepEqual(candidatesFrom(reply, catalog, 'clock').map(item => item.id), ['pentad.clock']);
  assert.deepEqual(candidatesFrom({ ok: false }, catalog), []);
});

test('reasons have words and commits are shortened', () => {
  assert.match(reasonText('exists-local'), /by hand/);
  assert.equal(reasonText('anything'), 'Something went wrong.');
  assert.equal(shortCommit('0123456789abcdef'), '0123456');
});
