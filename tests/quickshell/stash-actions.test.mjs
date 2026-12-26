import test from 'node:test';
import assert from 'node:assert/strict';
import { sendableUris, localUris, routeActions } from '../../quickshell/logic/stash-actions.mjs';
import { sampleState, primaryDevice } from '../../quickshell/logic/phone.mjs';

const phone = primaryDevice(sampleState());
const file = { id: 'f', kind: '', uri: 'file:///home/u/a.png' };
const savedImage = { id: 'i', kind: 'image', localUri: 'file:///home/u/.local/state/pentad/b.png', imageUrl: 'https://x.test/b.png' };
const link = { id: 'l', kind: 'link', uri: 'https://example.com/page' };
const note = { id: 'n', kind: 'text', text: 'hello' };

test('a selection goes out as local files and web addresses; notes and duplicates are left out', () => {
  assert.deepEqual(sendableUris([file, link, note, file]), ['file:///home/u/a.png', 'https://example.com/page']);
  assert.deepEqual(sendableUris(null), []);
});

test('a saved image whose file is gone falls back to its web address', () => {
  assert.deepEqual(sendableUris([savedImage], () => ({ available: false })), ['https://x.test/b.png']);
  assert.deepEqual(sendableUris([savedImage]), ['file:///home/u/.local/state/pentad/b.png']);
});

test('localUris keeps files only', () => {
  assert.deepEqual(localUris(['file:///a', 'https://b', 'FILE:///c']), ['file:///a', 'FILE:///c']);
});

test('with a phone that can share, the menu sends to it by name', () => {
  const uris = sendableUris([file, link]);
  const rows = routeActions({ uris, count: 2, phone, phoneAvailable: true, method: 'auto' });
  assert.deepEqual(rows, [{ text: 'Send to Pixel 9', action: 'send-phone', enabled: true, description: '' }]);
});

test('notes in the selection are named as staying behind; a note alone cannot be sent', () => {
  const mixed = routeActions({ uris: sendableUris([file, note, note]), count: 3, phone, method: 'auto' });
  assert.equal(mixed[0].enabled, true);
  assert.equal(mixed[0].description, '2 notes stay here.');
  const alone = routeActions({ uris: [], count: 1, phone, method: 'auto' });
  assert.equal(alone[0].enabled, false);
  assert.equal(alone[0].description, 'A note cannot be sent. Copy it instead.');
});

test('the Stash follows Sending files: LocalSend, or both with "Ask each time"', () => {
  const uris = sendableUris([file, link]);
  const local = routeActions({ uris, count: 2, phone, method: 'localsend', localSendInstalled: true });
  assert.deepEqual(local.map(row => row.action), ['send-localsend']);
  assert.equal(local[0].description, '1 link stays here.');
  const ask = routeActions({ uris, count: 2, phone, method: 'ask', localSendInstalled: true });
  assert.deepEqual(ask.map(row => row.action), ['send-phone', 'send-localsend']);
});

test('LocalSend takes no links', () => {
  const rows = routeActions({ uris: ['https://example.com/'], count: 1, phone: null, method: 'localsend', localSendInstalled: true });
  assert.equal(rows[0].enabled, false);
  assert.equal(rows[0].description, 'LocalSend takes files only.');
});

test('a choice that cannot work falls back to the way that can', () => {
  const rows = routeActions({ uris: [file.uri], count: 1, phone: null, method: 'kdeconnect', localSendInstalled: true });
  assert.deepEqual(rows.map(row => row.action), ['send-localsend']);
});

test('KDE Connect without a phone in reach shows a disabled row; nothing to send with shows none', () => {
  const away = routeActions({ uris: [file.uri], count: 1, phone: null, phoneAvailable: true, method: 'auto' });
  assert.deepEqual(away, [{ text: 'Send to phone', action: 'send-phone', enabled: false, description: 'No phone connected' }]);
  const unreachable = Object.assign({}, phone, { reachable: false });
  assert.equal(routeActions({ uris: [file.uri], count: 1, phone: unreachable, phoneAvailable: true }).length, 1);
  assert.deepEqual(routeActions({ uris: [file.uri], count: 1, phone: null, phoneAvailable: false }), []);
});

test('more than KDE Connect takes at once is refused, never sent in part', () => {
  const uris = Array.from({ length: 65 }, (_, index) => `file:///tmp/${index}`);
  const rows = routeActions({ uris, count: 65, phone, method: 'auto' });
  assert.equal(rows[0].enabled, false);
  assert.equal(rows[0].description, 'Send at most 64 items at once.');
});

test('a translator is used when given', () => {
  const tr = { text: source => `[${source}]`, plural: (count, one) => `[${one}]` };
  const rows = routeActions({ uris: [file.uri], count: 1, phone, method: 'auto' }, tr);
  assert.equal(rows[0].text, '[Send to {name}]');
});
