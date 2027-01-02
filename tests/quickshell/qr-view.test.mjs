import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import test from 'node:test';
import vm from 'node:vm';
import * as Tools from '../../quickshell/logic/tool-catalog.mjs';
import * as Files from '../../quickshell/logic/file-tools.mjs';
import * as LocalFile from '../../quickshell/logic/local-file-uri.mjs';

const qml = await readFile(new URL('../../quickshell/widgets/qr/View.qml', import.meta.url), 'utf8');
const matrix = Array.from({length: 21}, () => '0'.repeat(21));
const fixtureSvg = tag => `<svg viewBox="0 0 29 29"><g transform="translate(4,4)">${tag}</g></svg>`;
const ownerCatalog = JSON.stringify({protocol:1, qrProtocol:1, qrThemes:[
  {id:'glacier',label:'Glacier',foreground:'123A59',background:'E8F7FF',gradient:'0B4B50',eyeOuter:'0B2B4D',eyeCenter:'26538A',shape:'rounded',frame:'outline',eye:'rounded'},
  {id:'berry',label:'Berry',foreground:'4D184E',background:'FFF1FB',shape:'dots',frame:'none',eye:'ring'}
]});
const fileCatalog = Object.fromEntries(await Promise.all(['images','image-text','archive','checksum','chat','translate'].map(async name => {
  const manifest=JSON.parse(await readFile(new URL('../../quickshell/widgets/'+name+'/manifest.json',import.meta.url),'utf8'));
  return [manifest.id,{manifest,builtin:true}];
})));
const maxInput = '\u{1f642}'.repeat(1024);

// Run the actual view's JavaScript with fake processes, not the live clipboard or file dialog.
function view(ready = true) {
  const methods = qml.match(/^    function \w+\([^\n]*\) \{.*?^    \}/gms);
  const initialState = Object.fromEntries([...qml.matchAll(/^    (?:readonly )?property (?:bool|int|string) (\w+): (true|false|-?\d+|'[^']*')$/gm)]
    .map(([, key, value]) => [key, value.startsWith("'") ? value.slice(1,-1) : JSON.parse(value)]));
  const bindings = [...qml.matchAll(/^    readonly property string (svg): (.+)$/gm)];
  const starting = [...qml.matchAll(/^        onStarted: \{(.*?)^        \}/gms)].map(match => match[1]);
  const activation = qml.match(/^            onActivated: function \(id\) \{(.*?)^            \}/ms)[1];
  const events = { opens: 0, copies: [], passes: [], writes: [], signals: [], reads: [], cancels: [] };
  const worker = name => ({ running: false, stdout: { text: '' }, signal: value => events.signals.push([name, value]) });
  const clipboard = { selectAll() {}, copy() { events.copies.push(this.text); }, deselect() {} };
  const root = vm.createContext({
    ...initialState, toolsState:ready ? 'ready' : 'idle', qrThemes:Tools.qrCatalogResult(ownerCatalog), cachedMatrix:null, customForeground: Tools.qrStyles[1].foreground, customBackground: Tools.qrStyles[0].background, Tools, Files, LocalFile, clipboard, visible:true, context:{slot:'sidebar-left',outputId:'B',preview:false}, canHandoff:true, exportHandoff:null, readHandoff:null,
    source: { text: '' }, settle: { restart() {} },
    process: worker('generation'), exportProcess: worker('export'), discovery:worker('discovery'), discoveryDeadline:{restart() {},stop() {}},
    saveDialog: { open: () => events.opens++ },
    services: {
      text: text => text,
      plugins:{catalog:fileCatalog,revision:7},
      fileInput:{readUris:(uris,limit)=>{events.reads.push([uris,limit]);return 'read-'+events.reads.length;},cancel:id=>events.cancels.push(id)},
      toolWorkspace: { setDraft() {}, canOfferQrExport:()=>true, offerQrExport:(...args)=>{events.passes.push(args);return true;} }
    }
  });
  root.root = root;
  for (const [, name, expression] of bindings)
    Object.defineProperty(root, name, { get: () => vm.runInContext(expression, root, { timeout: 1000 }) });
  const run = script => vm.runInContext(script, root, { timeout: 1000 });
  run(methods.join('\n') + '\nfunction activate(id) {' + activation + '}');
  const started = (workerName, index) => {
    root.write = value => events.writes.push([workerName, value]);
    run(starting[index]);
  };
  return {
    root, events,
    edit(text) {
      root.source.text = text;
      root.sourceChanged();
    },
    start: () => started('generation', 0),
    startExport: () => started('export', 1),
    exit(svg = fixtureSvg('A'), code = 0, status = 0, frame='none', eye='square', gradient=false, gradientEnd='', eyeOuter='', eyeCenter='') {
      root.process.stdout.text = JSON.stringify({ok:true,matrix,svg,frame,eye,gradient,gradientEnd,eyeOuter,eyeCenter});
      root.process.running = false;
      root.finishGeneration(code, status);
    }
  };
}

test('a late generation only receives its captured input and cannot publish an old result', () => {
  const qr = view();
  qr.edit('A');
  qr.root.generate();
  qr.edit('B');
  qr.start();
  assert.equal(JSON.parse(qr.events.writes[0][1]).text, 'A');
  qr.root.generate();
  assert.deepEqual(qr.events.signals, [['generation', 15]]);
  qr.exit();
  assert.equal(qr.root.svg, '');
  qr.start();
  assert.equal(JSON.parse(qr.events.writes.at(-1)[1]).text, 'B');
  qr.exit(fixtureSvg('B'));
  assert.equal(qr.root.svg, fixtureSvg('B'));
});

test('copy, handoff and a pending Save dialog reject a result as soon as the source changes', () => {
  const { root, events, edit, start, exit } = view();
  edit('A');
  root.generate();
  start();
  exit();
  root.activate('copy');
  root.activate('handoff');
  root.saveOrCancel();
  edit(maxInput + 'x'); // 4097 UTF-8 bytes.
  assert.equal(root.svg, '');
  root.generate();
  assert.match(root.message, /limited to 4 KiB/);
  assert.equal(root.shownSvg, '', 'the old code is no longer available for a camera to scan');
  root.activate('copy');
  root.activate('handoff');
  root.saveOrCancel();
  root.beginExport('file:///tmp/blocked.svg');
  assert.equal(root.exporting, false);
  assert.deepEqual(events.copies, [fixtureSvg('A')]);
  assert.deepEqual(events.passes, []);
  assert.deepEqual(events.reads, []);
  assert.equal(events.opens, 1);
  edit('');
  assert.equal(root.shownSvg, '');
  assert.equal(root.svg, '');
});

test('an accepted save exports the selected result even if the source changes before startup', () => {
  const { root, events, edit, start, startExport, exit } = view();
  edit(maxInput); // Exactly 4096 UTF-8 bytes.
  root.generate();
  start();
  exit();
  root.saveFormat = 'SVG';
  root.saveOrCancel();
  root.beginExport('file:///tmp/approved.svg');
  assert.equal(root.exporting, true);
  edit('new text');
  startExport();
  assert.deepEqual(JSON.parse(events.writes.at(-1)[1]).matrix, matrix);
  assert.equal(JSON.parse(events.writes.at(-1)[1]).operation, 'save');
  assert.equal(JSON.parse(events.writes.at(-1)[1]).text, undefined);
  assert.equal(root.svg, '');
  root.saveOrCancel();
  assert.deepEqual(events.signals.at(-1), ['export', 15]);
  root.finishExport(1, 1);
  assert.equal(root.message, 'QR export cancelled.');
  assert.equal(root.exportInput, '');
});

test('clearing the input while the generator runs never restores its old output', () => {
  const { root, edit, start, exit } = view();
  edit('A');
  root.generate();
  start();
  edit('');
  exit();
  assert.equal(root.shownSvg, '');
  assert.equal(root.svg, '');
});

test('QR uses the shared text ingress check without replacing the draft on invalid input', () => {
  const { root, edit } = view();
  edit('draft');
  for (const [items, choice] of [[[], 'replace'], [[null], 'replace'], [[{ value: 'next' }], 'invalid'], [[{ value: maxInput }], 'append']]) {
    assert.equal(root.acceptInput(items, choice), false);
    assert.equal(root.source.text, 'draft');
  }
  assert.equal(root.acceptInput([{ value: maxInput }], 'replace'), true);
  assert.equal(root.source.text, maxInput);
});

test('styling invalidates old results and PNG save captures exact accepted palette and input', () => {
  const {root, events, edit, start, exit, startExport} = view();
  edit('fixture'); root.generate(); start(); exit();
  root.saveOrCancel(); root.pickStyle('ocean');
  assert.equal(root.svg, '');
  root.beginExport('file:///tmp/old.png'); assert.equal(root.exporting, false);
  root.generate(); start(); exit(fixtureSvg('ocean'));
  assert.equal(root.madeForeground, '123A59'); assert.equal(root.madeBackground, 'E8F7FF');
  root.saveOrCancel(); root.beginExport('file:///tmp/styled%20code.png');
  assert.equal(root.exporting, true); assert.equal(JSON.parse(root.exportInput).format, 'PNG');
  assert.equal(root.exportPath, '/tmp/styled code.png');
  root.pickStyle('plum'); edit('new text'); startExport();
  const accepted=JSON.parse(events.writes.at(-1)[1]);
  assert.equal(accepted.foreground,'123A59'); assert.equal(accepted.background,'E8F7FF');
  assert.deepEqual(accepted.matrix,matrix); assert.equal(accepted.text,undefined);
});

test('invalid custom colours do not show or save a stale QR code', () => {
  const {root, edit, start, exit} = view();
  edit('fixture'); root.generate(); start(); exit();
  root.pickStyle('custom'); root.setCustomColors('#EEEEEE','#FFFFFF');
  root.generate(); assert.equal(root.running, false); assert.equal(root.svg,''); assert.match(root.message,/contrast/);
  root.setCustomColors('#0F172A','#FFF8E7'); root.generate(); start(); exit();
  assert.equal(root.madeForeground,'0F172A'); root.saveOrCancel();
  root.beginExport('file:///tmp/wrong.svg'); assert.equal(root.exporting,false);
});


test('shape and palette changes reuse the owned matrix, source edits encode again', () => {
  const {root, events, edit, start, exit, startExport}=view();
  edit('fixture'); root.generate(); start(); exit();
  const first=JSON.parse(events.writes.at(-1)[1]); assert.equal(first.text,'fixture'); assert.equal(first.matrix,null);
  root.pickShape('dots'); root.generate(); start();
  const styled=JSON.parse(events.writes.at(-1)[1]); assert.deepEqual(styled.matrix,matrix); assert.equal(styled.text,undefined); assert.equal(styled.shape,'dots');
  exit(); root.saveOrCancel(); root.beginExport('file:///tmp/shape.png');
  root.pickShape('rounded'); edit('different'); startExport();
  const accepted=JSON.parse(events.writes.at(-1)[1]); assert.equal(accepted.shape,'dots'); assert.deepEqual(accepted.matrix,matrix);
  root.generate(); start(); const newInput=JSON.parse(events.writes.at(-1)[1]); assert.equal(newInput.text,'different'); assert.equal(newInput.matrix,null);
});

test('frame is part of the preview revision, export uses captured matrix/frame/size', () => {
  const {root, events, edit, start, exit, startExport}=view();
  edit('fixture'); root.generate(); start(); exit();
  root.pickFrame('outline'); assert.equal(root.svg,''); root.generate(); start();
  const pending=JSON.parse(events.writes.at(-1)[1]); assert.equal(pending.frame,'outline'); assert.deepEqual(pending.matrix,matrix);
  // Old helper responses must not be accepted as a differently framed preview.
  exit(); assert.equal(root.svg,''); root.generate(); start();
  const framed='<svg viewBox="0 0 35 35"><g transform="translate(7,7)" /></svg>';
  exit(framed,0,0,'outline'); assert.equal(root.svg,framed);
  root.pngScale=16; root.saveOrCancel(); root.pngScale=8;
  root.beginExport('file:///tmp/frame.png'); assert.equal(root.exporting,true);
  root.pickFrame('corners'); edit('different'); startExport();
  const accepted=JSON.parse(events.writes.at(-1)[1]); assert.equal(accepted.frame,'outline'); assert.equal(accepted.scale,16); assert.deepEqual(accepted.matrix,matrix);
});

test('curated theme applies together, manual keeps it editable, and save captures exact theme', () => {
  const {root, events, edit, start, exit, startExport}=view();
  edit('fixture'); root.generate(); start(); exit();
  root.pickTheme('glacier'); assert.equal(root.svg,''); root.generate(); start();
  const pending=JSON.parse(events.writes.at(-1)[1]); assert.equal(pending.frame,'outline'); assert.equal(pending.shape,'rounded'); assert.equal(pending.eye,'rounded'); assert.equal(pending.gradient,'0B4B50'); assert.equal(pending.eyeOuter,'0B2B4D'); assert.equal(pending.eyeCenter,'26538A'); assert.deepEqual(pending.matrix,matrix);
  const framed='<svg viewBox="0 0 35 35"><g transform="translate(7,7)" /></svg>';
  exit(framed,0,0,'outline','square',false); assert.equal(root.svg,''); // Reject incompatible old helper result.
  root.generate(); start(); exit(framed,0,0,'outline','rounded',true,'0B4B50','0B2B4D','26538A'); assert.equal(root.svg,framed);
  const revision=root.sourceRevision; root.pickTheme('manual'); assert.equal(root.sourceRevision,revision); assert.equal(root.svg,framed); assert.equal(root.gradientColor,'#0B4B50');
  root.pngScale=16; root.saveOrCancel(); root.beginExport('file:///tmp/glacier.png'); assert.equal(root.exporting,true);
  root.pickTheme('berry'); edit('different'); startExport();
  const accepted=JSON.parse(events.writes.at(-1)[1]); assert.equal(accepted.frame,'outline'); assert.equal(accepted.eye,'rounded'); assert.equal(accepted.gradient,'0B4B50'); assert.equal(accepted.eyeCenter,'26538A'); assert.equal(accepted.scale,16); assert.deepEqual(accepted.matrix,matrix);
});

test('invalid optional gradient and finder colors invalidate the old preview', () => {
  const {root,edit,start,exit}=view();
  edit('fixture');root.generate();start();exit();
  root.setAccentColors('#EEEEEE','',''); root.generate(); assert.equal(root.svg,''); assert.equal(root.running,false); assert.match(root.message,/contrast/);
  root.setAccentColors('','#FFFFFF','');root.generate();assert.equal(root.running,false);
  root.setAccentColors('','','');root.generate();start();exit();assert.ok(root.svg);
});

// Both clients call the versioned Tools-owned renderer; the Shell ships no copy.
test('QR preview and export invoke the installed Tools protocol with fixed argv', () => {
  const commands = [...qml.matchAll(/command: (\[[^\n]+\])/g)].map(match => vm.runInNewContext(match[1]));
  assert.equal(commands.length, 3);
  assert.deepEqual(Array.from(commands[2]), ['pentad-tools','list']);
  for (const command of commands.slice(0,2)) assert.deepEqual(Array.from(command), ['pentad-tools', 'qr', '--protocol', '1']);
  assert.doesNotMatch(qml, /pentad_qr\.py/);
});

test('lazy discovery is single-flight, does not send source text, and generates the newest revision', () => {
  const {root, events,edit,start}=view(false);
  root.generate(); assert.equal(root.discovery.running,false);
  edit('first'); root.generate(); assert.equal(root.toolsState,'checking');
  assert.equal(root.discovery.running,true); assert.equal(root.running,false);
  edit('latest'); root.generate(); assert.equal(events.writes.length,0);
  root.discoveryStarted=true; root.discovery.stdout.text=ownerCatalog; root.discovery.running=false;
  root.finishDiscovery(0,0); assert.equal(root.toolsState,'ready');
  assert.equal(root.qrThemes[1].id,'glacier'); start();
  assert.equal(JSON.parse(events.writes.at(-1)[1]).text,'latest');
});

test('missing or incompatible Tools never runs a renderer, retries only explicitly, and stale probe cannot publish', () => {
  const {root,edit,events}=view(false);
  edit('input'); root.generate(); root.discovery.running=false; root.finishDiscovery(-1,-1);
  assert.equal(root.toolsState,'unavailable'); assert.match(root.message,/Install compatible/);
  root.generate(); assert.equal(root.discovery.running,false); assert.equal(root.running,false);
  root.discoverTools(); root.discoveryStarted=true; root.discovery.stdout.text='{"protocol":1,"qrProtocol":2}';
  root.discovery.running=false; root.finishDiscovery(0,0); assert.equal(root.toolsState,'unavailable');
  root.discoverTools(); root.discoveryStarted=true; root.finishDiscovery(-1,-1);
  root.discovery.stdout.text=ownerCatalog; root.discovery.running=false; root.finishDiscovery(0,0);
  assert.equal(root.toolsState,'unavailable'); assert.equal(root.running,false); assert.equal(events.writes.length,0);
  root.discoverTools(); root.discoveryStarted=true; root.discovery.running=false;
  edit(''); root.finishDiscovery(0,0); assert.equal(root.toolsState,'ready'); assert.equal(root.running,false);
});

function fileReply(uri,format='PNG') {
  return {ok:true,items:[{kind:'file',uri,mimeType:format==='PNG'?'image/png':'image/svg+xml',sizeBytes:301,name:'code.png'}]};
}
function prepareHandoff(format='PNG') {
  const qr=view();const {root,edit,start,exit}=qr;
  edit('synthetic');root.generate();start();exit();
  root.saveFormat=format;root.activate('handoff');
  assert.equal(qr.events.opens,1);
  const uri='file:///tmp/QR%20fixture.'+format.toLowerCase();
  root.beginExport(uri);assert.equal(root.exporting,true);
  root.exportProcess.stdout.text='{"ok":true}';
  return {qr,root,uri};
}
test('saved QR handoff uses only the explicit output file, never the inline preview',()=>{
  for (const format of ['PNG','SVG']) {
    const {qr,root,uri}=prepareHandoff(format);
    assert.equal(qr.events.reads.length,0);
    root.finishExport(0,0);
    assert.equal(qr.events.reads.length,1);
    assert.equal(qr.events.reads[0][0][0],uri);
    assert.equal(qr.events.reads[0][1],262144);
    root.finishHandoffRead('unrelated',fileReply(uri,format));
    assert.equal(qr.events.passes.length,0);
    root.finishHandoffRead('read-1',fileReply(uri,format));
    assert.equal(qr.events.passes.length,1);
    const [item,targets,actualFormat,output,revision]=qr.events.passes[0];
    assert.equal(item.uri,uri);assert.equal(item.value,undefined);
    assert.ok(targets.includes('pentad.images')&&targets.includes('pentad.checksum')&&targets.includes('pentad.archive'));
    assert.equal(targets.includes('pentad.image-text'),format==='PNG');
    assert.ok(!targets.includes('pentad.translate')&&!targets.includes('pentad.chat'));
    assert.equal(actualFormat,format);assert.equal(output,'B');assert.equal(revision,7);
    root.finishHandoffRead('read-1',fileReply(uri,format));assert.equal(qr.events.passes.length,1);
  }
});
test('failed or cancelled save never reads or routes, and normal save remains unchanged',()=>{
  for(const mode of ['failure','cancel','bad-json','missing-ok','changed-source','changed-monitor','changed-format','safe-mode']) {
    const {qr,root}=prepareHandoff();
    if(mode==='failure')root.finishExport(1,1);
    else {
      if(mode==='cancel')root.saveOrCancel();
      if(mode==='bad-json')root.exportProcess.stdout.text='broken';
      if(mode==='missing-ok')root.exportProcess.stdout.text='{}';
      if(mode==='changed-source')qr.edit('changed');
      if(mode==='changed-monitor')root.context.outputId='A';
      if(mode==='changed-format')root.saveFormat='SVG';
      if(mode==='safe-mode')root.services.safeMode=true;
      root.finishExport(0,0);
    }
    assert.equal(qr.events.reads.length,0,mode);assert.equal(qr.events.passes.length,0,mode);
  }
  const qr=view();qr.edit('normal');qr.root.generate();qr.start();qr.exit();
  qr.root.saveOrCancel();qr.root.beginExport('file:///tmp/normal.png');qr.root.finishExport(0,0);
  assert.equal(qr.events.reads.length,0);assert.equal(qr.root.message,'QR image saved.');
});
test('stale or invalid file read does not open a destination, cancellation retains the saved file',()=>{
  for(const mode of ['wrong-uri','wrong-type','empty','revision','occupied','closed','cancel','changed-source']) {
    const {qr,root,uri}=prepareHandoff();root.finishExport(0,0);
    let response=fileReply(uri);
    if(mode==='wrong-uri')response=fileReply('file:///tmp/other.png');
    if(mode==='wrong-type')response=fileReply(uri,'SVG');
    if(mode==='empty')response={ok:true,items:[]};
    if(mode==='revision')root.services.plugins.revision++;
    if(mode==='occupied')root.services.toolWorkspace.canOfferQrExport=()=>false;
    if(mode==='closed')root.visible=false;
    if(mode==='cancel')root.saveOrCancel();
    if(mode==='changed-source')qr.edit('new');
    root.finishHandoffRead('read-1',response);
    assert.equal(qr.events.passes.length,0,mode);
    if (mode==='cancel'||mode==='changed-source')assert.deepEqual(qr.events.cancels,['read-1']);
  }
});

test('actual local QR file targets match FileToolView input, not a forged or inline file',()=>{
  const png='file:///tmp/fixture.png';
  const item=Files.qrExportFile(png,'PNG',fileReply(png));
  assert.ok(item);
  for(const id of Files.qrExportTargets(fileCatalog,'PNG'))
    assert.ok(Files.mergeFiles([], [item], fileCatalog[id].manifest.tool.accepts).ok,id);
  assert.equal(Files.qrExportFile(png,'PNG',{ok:true,items:[{...item,value:'inline'}]}),null);
  for(const id of ['pentad.images','pentad.image-text']) {
    const changed={...fileCatalog,[id]:{...fileCatalog[id],builtin:false}};
    assert.ok(!Files.qrExportTargets(changed,'PNG').includes(id));
    const duplicated={...fileCatalog,duplicate:fileCatalog[id]};
    assert.ok(!Files.qrExportTargets(duplicated,'PNG').includes(id));
  }
});

test('workspace offer refuses a busy ingress and the receiving drawer rechecks source output and catalog',async()=>{
  const workspaceQml=await readFile(new URL('../../quickshell/services/ToolWorkspace.qml',import.meta.url),'utf8');
  const sidebarQml=await readFile(new URL('../../quickshell/features/sidebar/SidebarView.qml',import.meta.url),'utf8');
  const source=workspaceQml.match(/^    function (?:canOfferResult|stageResultOffer|canOfferQrExport|offerQrExport)\(.*?^    }/gms).join('\n');
  const w=vm.createContext({resultOffersEnabled:true,selectedTool:'pentad.qr',picked:null,pendingInput:{old:true},preset:null,
    requestedAction:null,requestedAssistantThread:null,exports:0,deliveryOutput:'',nextChoice:'',ingressMessage:'',
    searchQuery:'old search',catalogView:'favorites',catalogCategory:'Text',catalogScrollY:50});
  vm.runInContext(source,w);
  const item=Files.qrExportFile('file:///tmp/fixture.png','PNG',fileReply('file:///tmp/fixture.png'));
  assert.equal(w.offerQrExport(item,['pentad.images'],'PNG','B',7),false);
  assert.equal(w.pendingInput.old,true);
  w.pendingInput=null;
  assert.equal(w.offerQrExport(item,['pentad.images'],'PNG','B',7),true);
  assert.equal(w.selectedTool,'');assert.equal(w.searchQuery,'');assert.equal(w.catalogView,'all');assert.equal(w.deliveryOutput,'B');
  assert.equal(w.pendingInput.qrExportRevision,7);
  w.selectedTool='pentad.images';
  w.clearIngress=()=>{w.pendingInput=null;w.deliveryOutput='';};
  const root={toolState:w,outputId:'A',services:{plugins:{catalog:fileCatalog,revision:8}},tr:s=>s};
  const active=vm.runInNewContext('('+sidebarQml.match(/^    function currentQrExport\(.*?^    }/ms)[0]+')',{root,Files});
  assert.equal(active(),true);assert.ok(w.pendingInput,'the other screen cannot cancel the offer');
  root.outputId='B';assert.equal(active(),false);assert.equal(w.pendingInput,null);
});
