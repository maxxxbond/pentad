import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, readdirSync } from 'node:fs';
import { searchClipboardEntries } from '../../quickshell/logic/spotlight-providers.mjs';
import { sameOffer } from '../../quickshell/logic/spotlight-contributions.mjs';
import { prefix, textToolRows, textToolRequest, textToolInput, localTextTool } from '../../quickshell/logic/spotlight-text-actions.mjs';

const widgetRoot = new URL('../../quickshell/widgets/', import.meta.url);
const catalog = Object.fromEntries(readdirSync(widgetRoot, { withFileTypes:true }).filter(entry => entry.isDirectory()).flatMap(entry => {
  try {
    const manifest = JSON.parse(readFileSync(new URL(entry.name + '/manifest.json', widgetRoot)));
    return [[manifest.id, {manifest, builtin:true}]];
  } catch (error) { return []; }
}));
const text = (source, args) => source.replace(/\{(\w+)\}/g, (_, key) => args?.[key] ?? '');
const args = {catalog, revision:9, token:{session:1,revision:7},text};
const result = searchClipboardEntries('', [{id:'42',preview:'synthetic PRIVATE PREVIEW',isBinary:false}])[0];
const qr = prefix + 'pentad.qr', json = prefix + 'pentad.json';

test('clipboard menu exposes local, built-in text destinations; preview never leaves the row', () => {
  const rows = textToolRows(result,args);
  assert.deepEqual(rows.map(row => row.id), ['pentad.qr','pentad.codec','pentad.text-cleaner','pentad.text-case','pentad.json','pentad.yaml'].map(id => prefix+id));
  assert.ok(!JSON.stringify(rows).includes('PRIVATE PREVIEW'));
  assert.ok(rows.every(row => row.fields.length === 0 && row.glyph.endsWith('-symbolic.svg')));
  assert.ok(!sameOffer(rows[0],textToolRows(result,{...args,revision:10})[0]));
  assert.ok(!sameOffer(rows[0],textToolRows(result,{...args,token:{session:2,revision:7}})[0]));
});

test('read only the exact selected history identity, with the current tool byte limit', () => {
  assert.deepEqual(textToolRequest(result,qr,catalog),{operation:'tool-clip',id:'42',maxBytes:4096});
  assert.deepEqual(textToolRequest(result,json,catalog),{operation:'tool-clip',id:'42',maxBytes:262144});
  const binary = searchClipboardEntries('', [{id:'42',preview:'[image]',isBinary:true}])[0];
  const forged = {...result, actions:[{id:'copy-to-clipboard',data:{clipboardId:'43'}}]};
  for (const bad of [binary,forged,{...result,id:'clip-43'},{...result,category:'source'}]) {
    assert.deepEqual(textToolRows(bad,args),[]);
    assert.equal(textToolRequest(bad,qr,catalog),null);
  }
  for (const id of ['pentad.translate','pentad.chat','pentad.file','evil.tool'])
    assert.equal(textToolRequest(result,prefix+id,catalog),null);
  for (const replacement of [
    {...catalog['pentad.qr'],builtin:false},
    {...catalog['pentad.qr'],manifest:{...catalog['pentad.qr'].manifest,tool:{...catalog['pentad.qr'].manifest.tool,execution:'network'}}}
  ]) {
    const changed = {...catalog,'pentad.qr':replacement};
    assert.equal(localTextTool(changed,'pentad.qr'),null);
    assert.equal(textToolRequest(result,qr,changed),null);
  }
  assert.equal(localTextTool({...catalog,duplicate:catalog['pentad.qr']},'pentad.qr'),null);
});

test('full Unicode text is staged unchanged; oversized, empty, missing and binary replies fail', () => {
  const value = '  https://example.invalid/шлях\n' + 'x'.repeat(8000);
  assert.equal(textToolInput(result,qr,catalog,'A',9,{ok:true,text:value}),null);
  assert.deepEqual(textToolInput(result,json,catalog,'A',9,{ok:true,text:value}),{
    outputId:'A',targetId:'pentad.json',text:value,localTextRevision:9
  });
  assert.equal(textToolInput(result,qr,catalog,'A',9,{ok:true,text:'😀'.repeat(1025)}),null);
  assert.ok(textToolInput(result,qr,catalog,'A',9,{ok:true,text:'😀'.repeat(1024)}));
  for (const reply of [{ok:false},{ok:true,text:''},{ok:true,text:'a\0b'},{ok:true,text:3}])
    assert.equal(textToolInput(result,qr,catalog,'A',9,reply),null);
  assert.equal(textToolInput(result,qr,catalog,'',9,{ok:true,text:'ok'}),null);
});

test('host action loses authority when the session, output or tool revision changes', async () => {
  const { runInNewContext } = await import('node:vm');
  const TextActions = await import('../../quickshell/logic/spotlight-text-actions.mjs');
  const source = readFileSync(new URL('../../quickshell/services/Spotlight.qml', import.meta.url), 'utf8');
  const method = source.match(/^    function openClipboardTool\(.*?^    }/ms)[0];
  const setup = () => {
    const calls = [];
    let complete, handoff;
    const workspace = {picked:null,canRequestToolSetup:()=>true};
    const c = {TextActions, visible:true,pending:false,choosingWindowsFor:false,query:'cb',rankedQuery:'cb',
      outputName:'B',selectedResult:result,error:'',status:'',actionPending:false,
      session:{beginAction:()=>({}),endAction:()=>true,live:()=>true,actionPending:false},
      services:{preview:false,safeMode:false,toolWorkspace:workspace,plugins:{catalog,revision:9},
        popups:{open:(panel,output)=>{calls.push([panel,output]);return true;}}},
      request:(payload,cb)=>{calls.push(payload);complete=cb;},
      handOff:cb=>{handoff=cb;},tr:s=>s};
    return {c,calls,workspace,open:runInNewContext('(' + method + ')',c),
      reply:()=>complete({ok:true,text:'full synthetic value'}),hide:()=>handoff?.()};
  };
  const clean=setup();
  assert.ok(clean.open(result,qr,9));
  assert.equal(clean.workspace.picked,null);
  clean.reply();clean.hide();
  assert.equal(clean.workspace.picked.text,'full synthetic value');
  assert.equal(clean.workspace.picked.outputId,'B');
  assert.deepEqual(clean.calls[1],['left','B']);
  for (const change of [
    c=>{c.services.safeMode=true;}, c=>{c.services.plugins.revision++;},
    c=>{c.outputName='A';}, c=>{c.session.live=()=>false;},
    c=>{c.selectedResult={...result,id:'clip-43'};},c=>{c.query='cb new';}
  ]) {
    const stale=setup();assert.ok(stale.open(result,qr,9));change(stale.c);
    stale.reply();stale.hide();
    assert.equal(stale.calls.length,1);
    assert.equal(stale.workspace.picked,null);
  }
  const late=setup();assert.ok(late.open(result,qr,9));late.reply();
  late.c.services.plugins.revision++;late.hide();assert.equal(late.workspace.picked,null);
});

test('clipboard handoff cannot consume on another screen or overwrite a pending ingress', async () => {
  const { runInNewContext } = await import('node:vm');
  const TextActions = await import('../../quickshell/logic/spotlight-text-actions.mjs');
  const ToolLogic = await import('../../quickshell/logic/tool-catalog.mjs');
  const source = readFileSync(new URL('../../quickshell/features/sidebar/SidebarView.qml', import.meta.url),'utf8');
  const body = source.match(/^    function consumePicked\(\) \{(.*?)^    }/ms)[1];
  const input = textToolInput(result,qr,catalog,'B',9,{ok:true,text:'selected text'});
  const calls = [];
  const root = {outputId:'A',services:{plugins:{catalog,revision:9}},
    toolState:{picked:input,canRequestToolSetup:()=>true},cancelFileRead(){},
    routeItems:(...args)=>calls.push(args)};
  const consume = runInNewContext('(function(){'+body+'})',{root,TextActions,ToolLogic});
  consume();assert.equal(root.toolState.picked,input);assert.equal(calls.length,0);
  root.outputId='B';root.toolState.canRequestToolSetup=()=>false;
  consume();assert.equal(root.toolState.picked,null);assert.equal(calls.length,0);
  root.toolState.picked=input;root.toolState.canRequestToolSetup=()=>true;
  consume();consume();assert.equal(calls.length,1);
  assert.equal(calls[0][0][0].value,'selected text');
  assert.equal(calls[0][1],'pentad.qr');assert.equal(calls[0][3],9);
});
