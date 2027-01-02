import test from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import fs from 'node:fs';
import * as Files from '../../quickshell/logic/file-tools.mjs';

const widgetRoot=new URL('../../quickshell/widgets/',import.meta.url);
const catalog=Object.fromEntries(fs.readdirSync(widgetRoot,{withFileTypes:true}).filter(x=>x.isDirectory()).flatMap(x=>{
  try {const manifest=JSON.parse(fs.readFileSync(new URL(x.name+'/manifest.json',widgetRoot)));return [[manifest.id,{manifest,builtin:true}]];}
  catch(error){return [];}
}));
const file={kind:'file',uri:'file:///tmp/fixture%20image.png',mimeType:'image/png',sizeBytes:301};
const words={kind:'text',mimeType:'text/plain',value:'synthetic Україна'};
const qml=path=>fs.readFileSync(new URL('../../quickshell/'+path,import.meta.url),'utf8');
const method=(qml,name)=>qml.match(new RegExp('^    function '+name+'\\(.*?^    }','ms'))[0];
function workspace(source='pentad.images') {
  const view=qml('services/ToolWorkspace.qml');
  const w=vm.createContext({Files,resultOffersEnabled:true,selectedTool:source,picked:null,pendingInput:null,preset:null,
    requestedAction:null,requestedAssistantThread:null,exports:0,deliveryOutput:'',nextChoice:'',ingressMessage:'',
    searchQuery:'old filter',catalogView:'favorites',catalogCategory:'Text',catalogScrollY:50});
  vm.runInContext(['canOfferResult','resultTargets','stageResultOffer','offerResult','canOfferQrExport','offerQrExport'].map(n=>method(view,n)).join('\n'),w);
  w.clearIngress=()=>{w.pendingInput=null;w.deliveryOutput='';w.preset=null;w.nextChoice='';};
  return w;
}
test('real file references and inline text are normalized via the installed compatibility catalog',()=>{
  const files=Files.prepareResultHandoff(catalog,[file]);
  assert.equal(files.items[0].name,'fixture image.png');
  assert.ok(files.targets.includes('pentad.images')&&files.targets.includes('pentad.archive')&&files.targets.includes('pentad.checksum'));
  for(const id of files.targets) assert.ok(Files.mergeFiles([],files.items,catalog[id].manifest.tool.accepts).ok,id);
  const text=Files.prepareResultHandoff(catalog,[{...words,sizeBytes:1,compatibleTypes:['image/png']}]);
  assert.equal(text.items[0].sizeBytes,undefined);
  assert.deepEqual(text.items[0].compatibleTypes,['text/plain']);
  assert.ok(text.targets.includes('pentad.json')&&text.targets.includes('pentad.translate')&&text.targets.includes('pentad.chat'));
  assert.ok(!text.targets.includes('pentad.images'));
  for(const bad of [{...file,uri:'https://example.invalid/a.png'},{...file,uri:'file://remote/a.png'},{...file,uri:'file:///a%00.png'},
    {...file,uri:'file:///a.png?evil'},{...file,uri:'file:///a%zz.png'},{...file,value:'inline'},{kind:'image',mimeType:'image/svg+xml',value:'<svg/>'},
    {...words,value:''},{...words,value:'x'.repeat(262145)}]) assert.deepEqual(Files.prepareResultHandoff(catalog,[bad]),{items:[],targets:[]});
  assert.deepEqual(Files.prepareResultHandoff(catalog,[file,words]),{items:[],targets:[]});
  const external={manifest:{...catalog['pentad.json'].manifest,id:'external.json'},builtin:false};
  assert.ok(!Files.prepareResultHandoff({...catalog,external},[words]).targets.includes('external.json'));
  assert.ok(!Files.prepareResultHandoff({...catalog,duplicate:catalog['pentad.json']},[words]).targets.includes('pentad.json'));
});
test('generic result offer refuses busy/incorrect source and is same-output, one-shot, no preset',()=>{
  const w=workspace(),first={value:[words],targetId:'pentad.json',compatibleIds:['pentad.json']};
  w.pendingInput=first;w.deliveryOutput='A';
  assert.equal(w.offerResult([file],catalog,3,'B','pentad.images'),false);
  assert.equal(w.pendingInput,first);assert.equal(w.deliveryOutput,'A');assert.equal(w.selectedTool,'pentad.images');
  w.pendingInput=null;
  assert.equal(w.offerResult([file],catalog,3,'','pentad.images'),false);
  assert.equal(w.offerResult([file],catalog,3,'B','pentad.codec'),false);
  w.resultOffersEnabled=false;assert.equal(w.offerResult([file],catalog,3,'B','pentad.images'),false);w.resultOffersEnabled=true;
  assert.ok(w.offerResult([file],catalog,3,'B','pentad.images'));
  assert.equal(w.pendingInput.resultRevision,3);assert.equal(w.pendingInput.value[0].uri,file.uri);
  assert.equal(w.pendingInput.targetId,'');assert.equal(w.deliveryOutput,'B');assert.equal(w.selectedTool,'');
  assert.equal(w.searchQuery,'');assert.equal(w.catalogView,'all');assert.equal(w.preset,null);
  assert.equal(w.offerResult([words],catalog,3,'B',''),false);
});
test('actual receiving drawer rechecks current revision and destination, wrong screen cannot cancel',()=>{
  const w=workspace();assert.ok(w.offerResult([file],catalog,3,'B','pentad.images'));
  w.selectedTool='pentad.images';
  const root={toolState:w,outputId:'A',services:{plugins:{revision:4,catalog}},tr:s=>s};
  const guard=vm.runInNewContext('('+method(qml('features/sidebar/SidebarView.qml'),'currentResultOffer')+')',{root,Files});
  assert.equal(guard(),true);assert.ok(w.pendingInput);
  root.outputId='B';assert.equal(guard(),false);assert.equal(w.pendingInput,null);
  w.selectedTool='pentad.images';assert.ok(w.offerResult([file],catalog,3,'B','pentad.images'));
  w.selectedTool='pentad.images';root.services.plugins.revision=3;
  assert.equal(guard(),true);
  root.services.plugins.catalog={...catalog,'pentad.images':{...catalog['pentad.images'],builtin:false}};
  assert.equal(guard(),false);assert.equal(w.pendingInput,null);
});
test('actual Activity action resolves live finished job instead of a stale row',()=>{
  const w=workspace(''),old={id:'job-1',state:'done',outputs:[file]},jobs=new Map([[old.id,old]]);
  const root={jobs:{find:id=>jobs.get(id)},services:{toolWorkspace:w,plugins:{catalog,revision:3}},outputId:'B'};
  const action=vm.runInNewContext('('+method(qml('features/sidebar/ActivityFeed.qml'),'offerJobResult')+')',{root,Files});
  jobs.delete(old.id);assert.equal(action(old.id),false);
  jobs.set(old.id,{...old,state:'running'});assert.equal(action(old.id),false);
  jobs.set(old.id,old);assert.equal(action(old.id),true);assert.equal(w.pendingInput.value[0].uri,file.uri);
  w.clearIngress();w.selectedTool='';
  jobs.set(old.id,{...old,outputs:[],text:'synthetic output'});assert.equal(action(old.id),true);assert.equal(w.pendingInput.value[0].value,'synthetic output');
  w.clearIngress();w.selectedTool='';root.services.safeMode=true;assert.equal(action(old.id),false);
});
test('every real built-in result action uses the common offer, not destructive legacy receive',()=>{
  for(const name of ['json','units','yaml','translate','text-case','codec','text-cleaner']) {
    const source=qml('widgets/'+name+'/View.qml');
    assert.match(source,/toolWorkspace\.resultTargets\(/);
    assert.match(source,/toolWorkspace\.offerResult\(/);
    assert.doesNotMatch(source,/toolWorkspace\.receive\(/);
  }
  assert.doesNotMatch(qml('features/sidebar/FileToolView.qml'),/toolWorkspace\.receive\(/);
  assert.match(qml('features/sidebar/ActivityFeed.qml'),/objectName: 'activity-use-in-tool'/);
});
