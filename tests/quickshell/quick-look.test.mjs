import test from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { readFileSync } from 'node:fs';
import { quickLookUri } from '../../quickshell/logic/spotlight-providers.mjs';
import { adjacentPreview, adjacentPreviewAt, previewFiles, previewKind, previewUri, stashPreviewFile } from '../../quickshell/logic/quick-look.mjs';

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


test('directional preview projects only visited results and uses the same local URI checks', () => {
  const raw = [
    {path:'/fixture/first.jpg'}, {path:'/fixture/folder',kind:'folder'}, {path:'//remote/a.jpg'},
    {path:'/fixture/notes.txt'}, {path:'/fixture/archive.zip'}, {path:'/fixture/last #.png'},
  ];
  const visits = [];
  const project = (item, index) => {
    visits.push(index);
    return {id:index, uri:quickLookUri({category:'file',preview:{type:'file',path:item.path,kind:item.kind}})};
  };
  assert.deepEqual(adjacentPreviewAt(raw,0,1,project),{id:3,uri:'file:///fixture/notes.txt'});
  assert.deepEqual(visits.splice(0),[1,2,3]);
  assert.deepEqual(adjacentPreviewAt(raw,5,-1,project),{id:3,uri:'file:///fixture/notes.txt'});
  assert.deepEqual(visits.splice(0),[4,3]);
  for (const [at,step] of [[5,1],[0,-1],[-1,1],[raw.length,-1],[0,2],[0.5,1]]) {
    assert.equal(adjacentPreviewAt(raw,at,step,project),null);
    assert.deepEqual(visits,[]);
  }
});

test('Spotlight preview navigation preserves current ID, selection, pending, and stale-result behavior', () => {
  const source = readFileSync(new URL('../../quickshell/shell/SpotlightHost.qml',import.meta.url),'utf8');
  const body = source.match(/    function movePreview\(step\) \{(.*?)\n    \}/s)[1];
  const file = (id,path,kind='image') => ({id,category:'file',preview:{type:'file',path,kind}});
  const a=file('a','/fixture/a.jpg'),b=file('b','/fixture/b #.png'),c=file('c','/fixture/c.zip'),
    bad=file('bad','/fixture/../unsafe.jpg'),dir=file('dir','/fixture/d.jpg','folder');
  const duplicate=file('b','/fixture/duplicate.jpg');
  const results=[a,c,bad,dir,b,duplicate];
  const original=JSON.stringify(results);
  let calls=0,reveals=0;
  const context=vm.createContext({
    Preview:{adjacentPreviewAt}, Search:{quickLookUri(result){calls++;return quickLookUri(result);}},
    previewFile:a,spotlight:{pending:false,results,selectedIndex:0},
    activeContent:{resultList:{revealSelection(){reveals++;}}},
    step:1
  });
  const move=step=>{context.step=step;vm.runInContext('(function(step){'+body+'})(step)',context,{timeout:1000});};
  move(1);assert.equal(context.previewFile,b);assert.equal(context.spotlight.selectedIndex,4);
  assert.equal(calls,4);assert.equal(reveals,1);
  move(-1);assert.equal(context.previewFile,a);assert.equal(context.spotlight.selectedIndex,0);
  assert.equal(calls,8);assert.equal(reveals,2);
  move(-1);assert.equal(calls,8);assert.equal(reveals,2);
  context.spotlight.pending=true;move(1);assert.equal(calls,8);assert.equal(reveals,2);
  context.spotlight.pending=false;context.spotlight.results=[b];move(1);
  assert.equal(context.previewFile,a);assert.equal(calls,8);assert.equal(reveals,2);
  context.spotlight.results=[b,a];move(-1);
  assert.equal(context.previewFile,b);assert.equal(context.spotlight.selectedIndex,0);
  assert.equal(calls,9);assert.equal(reveals,3);
  // A replaced result with the same ID is not a cached eligibility decision.
  const replaced=file('a','/fixture/a/../replacement.jpg'),fresh=file('fresh','/fixture/fresh.png');
  context.spotlight.results=[b,replaced,fresh,duplicate];move(1);
  assert.equal(context.previewFile,fresh);assert.equal(context.spotlight.selectedIndex,2);
  assert.equal(calls,11);assert.equal(reveals,4);
  // Duplicate current IDs resolve to the first visual match as before.
  context.spotlight.results=[b,fresh,duplicate];context.previewFile=duplicate;context.spotlight.selectedIndex=2;move(1);
  assert.equal(context.previewFile,fresh);assert.equal(context.spotlight.selectedIndex,1);
  assert.equal(calls,12);assert.equal(reveals,5);
  assert.equal(JSON.stringify(results),original);
});
