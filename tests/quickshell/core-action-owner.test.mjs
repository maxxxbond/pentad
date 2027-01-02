import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createHash } from 'node:crypto';
import { createActionRegistry } from '../../quickshell/logic/core/actions-v1.mjs';
import { fileToolIds, quickActions, guessItems, quickActionManifest } from '../../quickshell/logic/file-tools.mjs';
import { fileToolRows, fileToolInput, providerId } from '../../quickshell/logic/spotlight-file-actions.mjs';
import { selectionUri } from '../../quickshell/logic/spotlight-providers.mjs';

const dir = new URL('../../quickshell/logic/core/', import.meta.url);
const pin = JSON.parse(readFileSync(new URL('actions-v1.json', dir), 'utf8'));
const digest = value => createHash('sha256').update(value).digest('hex');
const catalogFor = ids => Object.fromEntries(ids.map(id => [id, {builtin:true, manifest:{id, name:id, tool:{}, allowedSlots:['sidebar-left']}}]));
const hit = path => ({id:'file-'+path,category:'file',preview:{type:'file',path},actions:[{id:'open-file',data:{path}}]});
const argsFor = catalog => ({catalog,revision:7,token:{session:1,revision:2},text:(s,args)=>args?s.replace('{action}',args.action):s});

test('Core action source is pinned byte-for-byte except the host wire-length import', () => {
  const shell = readFileSync(new URL('actions-v1.mjs', dir), 'utf8');
  assert.equal(pin.repository, 'maxxxbond/pentad-core');
  assert.equal(pin.sourcePath, 'src/actions-v1.mjs');
  assert.equal(pin.license, 'GPL-3.0-only');
  assert.match(pin.sourceCommit, /^[a-f0-9]{40}$/);
  assert.equal(digest(shell),pin.shellSha256);
  assert.equal(digest(shell.replace('import { utf8Length } from "../worker-protocol.mjs";',
    'import { utf8Length } from "./worker-v1.mjs";')),pin.sourceSha256);
});

test('all installed-tool combinations and guessed file types preserve contextual preset order', () => {
  const names = ['pdf','png','jpg','jpeg','jpe','webp','avif','heic','heif','gif','bmp','tif','tiff','svg','jxl',
    'mp4','m4v','mkv','webm','mov','avi','mp3','m4a','aac','opus','ogg','flac','wav','zip','7z','rar','tar','tgz',
    'gz','xz','zst','bz2','txt','md','json','yaml','yml','csv','unknown'];
  for(let mask=0;mask<(1<<fileToolIds.length);mask++) {
    const ids=fileToolIds.filter((_,index)=>mask&(1<<index));
    const catalog=catalogFor(ids),args=argsFor(catalog);
    for (const ext of names) {
      const result=hit('/fixture/file.'+ext);
      const expected=quickActions(guessItems([{kind:'file',uri:selectionUri(result)}]),ids,100);
      const actual=fileToolRows(result,args);
      assert.deepEqual(actual.map(row=>row.id),expected.map(tile=>providerId+'/'+tile.portableId),`${mask}:${ext}`);
      for (let i=0;i<actual.length;i++) {
        const input=fileToolInput(result,actual[i].id,catalog,'fixture-output');
        assert.equal(input.preset.actionId,expected[i].actionId);
        assert.deepEqual(input.preset.options,expected[i].options);
      }
    }
  }
});

test('the portable setup registry itself cannot dispatch without host authorization', async () => {
  let probes=0,invocations=0;
  const registry=createActionRegistry();
  registry.replaceProvider(providerId,quickActionManifest(fileToolIds),{
    probe(){probes++;return {state:'ready'}},
    invoke(){invocations++;return {ok:true,value:{}}}
  });
  const row=registry.query({surface:'context',selection:[{kind:'file',mimeType:'image/png'}]}).find(x=>x.action.id==='image.convert.format.v-webp');
  assert.ok(row);
  assert.deepEqual(await registry.invoke({id:row.id,revision:row.revision,
    selection:[{kind:'file',mimeType:'image/png',ref:'synthetic'}]}),{ok:false,reason:'denied'});
  assert.equal(probes,0);
  assert.equal(invocations,0);
  const full=catalogFor(fileToolIds),result=hit('/fixture/photo.png'),id=providerId+'/image.convert.format.v-webp';
  assert.ok(fileToolRows(result,argsFor(full)).some(row=>row.id===id));
  const changed=catalogFor(['pentad.checksum']);
  assert.deepEqual(fileToolRows(result,argsFor(changed)).map(row=>row.id),[providerId+'/checksum']);
  assert.equal(fileToolInput(result,id,changed,'fixture-output'),null);
  assert.ok(fileToolRows(result,argsFor(full)).some(row=>row.id===id));
  const forged=catalogFor(['pentad.images']);
  forged['pentad.images'].builtin=false;
  assert.deepEqual(fileToolRows(result,argsFor(forged)),[]);
  assert.equal(fileToolInput(result,id,forged,'fixture-output'),null);
});
