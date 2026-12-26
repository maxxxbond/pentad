import test from 'node:test';
import assert from 'node:assert/strict';
import { adjacentPreview, previewFiles, previewKind, previewUri, stashPreviewFile } from '../../quickshell/logic/quick-look.mjs';

test('Quick Look content follows a successful, usable helper reply', () => {
  for (const kind of ['image', 'pdf', 'video', 'audio'])
    assert.equal(previewKind({ available: true, kind, image: 'data:image/png;base64,eA==' }), 'picture');
  for (const kind of ['audio', 'video'])
    assert.equal(previewKind({ available: true, kind, playable: true }), kind);
  assert.equal(previewKind({ available: true, kind: 'text', text: '' }), 'text');
  for (const reply of [null, { available: false, kind: 'text', text: 'hidden' },
    { available: true, kind: 'text' }, { available: true, kind: 'pdf', reason: 'too-large' },
    { available: true, kind: 'video' }, { available: true, reason: 'unsupported-format' }])
    assert.equal(previewKind(reply), '');
});

test('preview navigation uses visible local files in order without wrapping', () => {
  const files = [
    { id: 'notes', uri: 'file:///samples/notes.txt' },
    { id: 'link', uri: 'https://example.test/clip.mp4' },
    { id: 'folder', uri: 'file:///samples/archive', folder: true },
    { id: 'missing', uri: 'file:///samples/missing.txt', available: false },
    { id: 'photo', uri: 'file:///samples/sea%20view.png' },
    { id: 'remote', uri: 'file://nas/clip.mp4' },
  ];
  assert.equal(adjacentPreview(files, 'notes', 1), files[4]);
  assert.equal(adjacentPreview(files, 'photo', -1), files[0]);
  assert.equal(adjacentPreview(files, 'photo', 1), null);
  assert.equal(adjacentPreview(files, 'notes', -1), null);
  assert.equal(adjacentPreview(files, 'gone', 1), null);
  assert.equal(adjacentPreview([], 'notes', 1), null);
  assert.equal(previewUri({ uri: 'file:////nas/clip.mp4' }), '');
  assert.equal(previewUri({ uri: 'file:///samples/clip.mp4?query' }), '');
  assert.equal(previewUri({ uri: 'file:///samples/clip.mp4#part' }), '');
  assert.equal(previewUri({ uri: 'file://localhost/samples/clip.mp4' }), 'file://localhost/samples/clip.mp4');
});

test('Stash and file jobs share the same local-file eligibility', () => {
  const uri = 'file:///samples/saved.png';
  assert.equal(previewUri(stashPreviewFile({ id: 'image', kind: 'image', localUri: uri }, null, true)), uri);
  assert.equal(previewUri(stashPreviewFile({ id: 'note', kind: 'text' })), '');
  assert.equal(previewUri(stashPreviewFile({ id: 'folder', uri }, { folder: true })), '');
  assert.deepEqual(previewFiles([{ uri, name: 'First' }, { uri, name: 'Second' }], 'job:demo'), [
    { id: 'job:demo:0', uri, title: 'First' },
    { id: 'job:demo:1', uri, title: 'Second' },
  ]);
});
