import test from 'node:test';
import assert from 'node:assert/strict';
import { draftLink, draftMessage, linkHost, MAX_DRAFT_LINKS } from '../../quickshell/logic/assistant-attachments.mjs';
import { addUser, modelMessages, newConversation, MAX_TEXT } from '../../quickshell/logic/assistant-conversation.mjs';

test('a chat link is a single explicit web address, not a local file or a credential', () => {
  const valid = 'https://docs.example.com:443/a%20file?q=test#part';
  assert.equal(draftLink(' ' + valid + '  '), valid);
  assert.equal(linkHost(valid), 'docs.example.com:443');
  assert.equal(draftLink('http://www.example.net/a'), 'http://www.example.net/a');
  for (const invalid of [
    'file:///home/test/private.txt', 'data:image/png;base64,abc', 'javascript:alert(1)', '//example.com/a',
    'www.example.net/a', 'https://a.example.net/a b', 'https://example.net:99999/', 'https://example.net:0',
    'https://good.net\\@bad.net', 'https://user:pass@example.org/a', 'https://example.net/\\path',
    'https://example.com/a\nhttps://second.net/b', 'https://.example.com/', 'https://a..b.org',
    'http://localhost:8000', 'http://127.0.0.1/', 'http://192.168.1.1/', 'http://[::1]:8000',
    'https://printer.local/', 'http://intranet.internal/', 'https://example.com/' + 'a'.repeat(2048),
  ]) assert.equal(draftLink(invalid), '', invalid);
});

test('outgoing links are plain message text and mark the thread as outside text, not file data', () => {
  const url = 'https://example.com/guide';
  assert.equal(draftMessage('  Summarize this  ', [url]), 'Summarize this\n\n' + url);
  assert.equal(draftMessage('', [url]), url);
  assert.equal(draftMessage('  ', []), '');
  const thread = addUser(newConversation('sample', 0), draftMessage('Check the link', [url]), true);
  assert.equal(thread.tainted, true);
  const sent = modelMessages(thread, { localFileCount: 2 });
  assert.equal(sent.at(-1).content, 'Check the link\n\n' + url);
  assert.ok(sent[0].content.includes('attached 2 local files'));
  assert.ok(!JSON.stringify(sent).includes('file:///'));
});

test('the draft cannot exceed message history bounds or silently drop a link on send', () => {
  const urls = Array.from({ length: MAX_DRAFT_LINKS }, (_, i) => 'https://docs.example.com/' + i);
  const linksOnly = draftMessage('', urls);
  assert.equal(linksOnly.split('\n').length, MAX_DRAFT_LINKS);
  const words = 'x'.repeat(MAX_TEXT - linksOnly.length - 2);
  assert.equal(draftMessage(words, urls).length, MAX_TEXT);
  assert.equal(draftMessage(words + 'x', urls), null);
  assert.equal(draftMessage('hello', ['file:///tmp/private']), 'hello');
});
