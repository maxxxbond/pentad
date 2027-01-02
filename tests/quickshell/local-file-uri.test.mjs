import test from 'node:test';
import assert from 'node:assert/strict';
import { fileUri } from '../../quickshell/logic/local-file-uri.mjs';
import { fileUrl, selectionUri, quickLookUri, fileRevealCommands } from '../../quickshell/logic/spotlight-providers.mjs';
import { fileUri as toolsFileUri } from '../../quickshell/logic/bar-tools.mjs';

const original = path => 'file://' + String(path).split('/').map(segment => encodeURIComponent(segment)).join('/');

test('local URI preserves only the existing component character set and real slash separators', () => {
  for (const path of ['', '/', '///', '/a//b/', 'relative', '/-._~!\'()*', '/photo #?&=@;+,:%2F%2f%252F%',
    '/a\\b', '/fixture/ї/日/😀.png', '/a\n', '/a\r', '/a\u2028', '/a\u2029', '/x\u0000y', '/a/../b', '/a/./b']) {
    assert.equal(fileUri(path), original(path), JSON.stringify(path));
  }
  assert.equal(fileUri('/a%2Fb/c'), 'file:///a%252Fb/c');
  assert.equal(fileUri('/a%252Fb/c'), 'file:///a%25252Fb/c');
  assert.equal(fileUri('/a\n'), 'file:///a%0A', 'a newline cannot take the unescaped fast path');
  assert.equal(fileUri('/a//b/'), 'file:///a//b/');
  for (let cp = 0; cp < 128; cp++) {
    const path = '/a/' + String.fromCharCode(cp) + '/b';
    assert.equal(fileUri(path), original(path));
  }
});

test('local URI conversion runs once and malformed UTF-16 still throws', () => {
  for (const path of [null, undefined, true, false, 42, -0, NaN, Infinity, [], ['a','b'], Symbol('fixture')]) {
    assert.equal(fileUri(path), original(path));
  }
  let conversions = 0;
  assert.equal(fileUri({ toString() { conversions++; return '/fixture/x #.png'; } }), 'file:///fixture/x%20%23.png');
  assert.equal(conversions, 1);
  const marker = new Error('fixture conversion error');
  assert.throws(() => fileUri({ toString() { throw marker; } }), error => error === marker);
  for (const path of ['/\ud800', '/\udc00', '/\ud800/\udc00', '/\udc00\ud800', '/a\ud800b']) {
    assert.throws(() => original(path), URIError);
    assert.throws(() => fileUri(path), URIError);
  }
  assert.equal(fileUri('/\ud83d\ude00'), 'file:///%F0%9F%98%80');
});

test('shared Spotlight and tool adapters keep original URI identity and validation', () => {
  assert.equal(fileUrl, fileUri);
  assert.equal(toolsFileUri, fileUri);
  const row = path => ({category:'file', preview:{type:'file',kind:'image',path}});
  for (const path of ['/fixture/photo #.png','/fixture/a%2F.png','/fixture/日😀.jpg','/fixture/a//b.png']) {
    const uri = original(path);
    assert.equal(selectionUri(row(path)),uri);
    assert.equal(quickLookUri(row(path)),uri);
    assert.ok(fileRevealCommands(row(path)).showItems.includes('array:string:'+uri));
  }
  for (const path of ['//host/a.jpg','relative.png','/a/../b.jpg','/a/./b.jpg','/a\n.png','/bad\ud800.jpg',
    '/fixture/'+'日'.repeat(1000)+'.png','/fixture/'+'x'.repeat(8192)+'.png']) {
    assert.equal(selectionUri(row(path)),'');
    assert.equal(quickLookUri(row(path)),'');
    assert.equal(fileRevealCommands(row(path)),null);
  }
  assert.equal(selectionUri({...row('/fixture/a.png'),category:'source'}),'');
  assert.equal(selectionUri({category:'file',preview:{type:'file',kind:'folder',path:'/fixture/a.png'}}),'');
});
