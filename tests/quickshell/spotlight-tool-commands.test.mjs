import test from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { translator, parseCatalog } from '../../quickshell/logic/i18n.mjs';
import { readdirSync, readFileSync } from 'node:fs';
import * as ToolCommands from '../../quickshell/logic/spotlight-tool-commands.mjs';
import { toolCommands, validToolCommand, resolveToolCommand, setupDraftFits } from '../../quickshell/logic/spotlight-tool-commands.mjs';
import { toolEntries } from '../../quickshell/logic/tool-catalog.mjs';
import { actionsFor, fileToolIds } from '../../quickshell/logic/file-tools.mjs';
import * as Sources from '../../quickshell/logic/spotlight-sources.mjs';
import * as Model from '../../quickshell/logic/spotlight-personalization.mjs';
import * as Saved from '../../quickshell/logic/spotlight-saved-actions.mjs';
import { createSearchDispatcher } from '../../quickshell/logic/spotlight-dispatch.mjs';
const catalog = {};
const widgets = new URL('../../quickshell/widgets/', import.meta.url);
for (const name of readdirSync(widgets)) {
  try { const manifest=JSON.parse(readFileSync(new URL(name+'/manifest.json',widgets),'utf8'));catalog[manifest.id]={manifest,builtin:true}; } catch (_) {}
}
const commands=toolCommands(catalog);
const pdf=commands.find(c=>c.id==='cmd-tool-pentad.pdf-pdf.compress');
const qr=commands.find(c=>c.id==='cmd-tool-pentad.qr');
test('real built-in tool catalog owns every setup descriptor, no extension or arbitrary executable', () => {
  assert.equal(commands.length,toolEntries(catalog).length+fileToolIds.reduce((sum,id)=>sum+actionsFor(id).length,0));
  assert.equal(new Set(commands.map(c=>c.id)).size,commands.length);
  for (const command of commands) {
    assert.ok(validToolCommand(command));
    assert.deepEqual(resolveToolCommand(catalog,command),command.run);
    assert.deepEqual(Object.keys(command.run),['kind','toolId','actionId']);
    assert.ok(Model.safeAliasCommand(command));
  }
  assert.equal(resolveToolCommand({},pdf),null);
  const external={...catalog,'pentad.pdf':{...catalog['pentad.pdf'],builtin:false}};
  assert.ok(!toolCommands(external).some(c=>c.run.toolId==='pentad.pdf'));
  assert.equal(resolveToolCommand(external,pdf),null);
  for(const fake of [{...pdf,run:{...pdf.run,actionId:'pdf.merge'}},{...pdf,run:{...pdf.run,argv:['ignored']}},{...pdf,run:{...pdf.run,kind:'shell'}},
    {...pdf,id:'cmd-tool-pentad.other-pdf.compress'}, {...pdf,run:{...pdf.run,actionId:'missing'}}]) {
    assert.equal(resolveToolCommand(catalog,fake),null);
    assert.ok(!Model.safeAliasCommand(fake));
  }
});
test('global query uses high-confidence word starts; aliases, command mode and intents remain isolated', async () => {
  const index = Model.compileAliasIndex([],[],[{alias:'squeeze',target:{kind:'command',id:pdf.id}}]);
  const dispatcher = {query(query) { const aliases=Model.matchAliasIndex(query,index,null,commands);
    return createSearchDispatcher([Sources.createGlobalToolCommandsProvider(commands,aliases),Sources.createAliasCommandsProvider(commands,aliases),Sources.createCommandsProvider(commands)]).query(query);
  }};
  assert.equal((await dispatcher.query('squeeze'))[0].id,pdf.id);
  assert.equal((await dispatcher.query('squeeze')).filter(r=>r.id===pdf.id).length,1);
  assert.equal((await dispatcher.query('qr'))[0].id,qr.id);
  assert.equal((await dispatcher.query('json'))[0].id,'cmd-tool-pentad.json');
  assert.ok((await dispatcher.query('resize photo')).some(r=>r.id==='cmd-tool-pentad.images-image.resize'));
  assert.ok((await dispatcher.query('compress pdf')).some(r=>r.id===pdf.id));
  assert.equal((await dispatcher.query('pdf'))[0].id,'cmd-tool-pentad.pdf');
  assert.ok(!(await dispatcher.query('pdf')).some(r=>r.id===pdf.id));
  assert.ok(!(await dispatcher.query('c')).length);
  assert.ok(!(await dispatcher.query('cb qr')).length);
  assert.ok(!(await dispatcher.query('? qr')).length);
  assert.ok((await dispatcher.query('> compress pdf')).some(r=>r.id===pdf.id && r.actions[0].label==='Open'));
  const reserved = Model.matchAliasIndex('qr',Model.compileAliasIndex([],['qr'],[{alias:'qr',target:{kind:'command',id:pdf.id}}]),null,commands);
  assert.equal(reserved.size,0);
  assert.deepEqual(await Sources.createGlobalToolCommandsProvider(commands,new Map()).search('qr',{aborted:true}),[]);
});
test('tool aliases and saved home actions resolve stable identities, unavailable targets remain unavailable', () => {
  const target={kind:'command',id:pdf.id};
  assert.ok(Model.aliasEditorTargets([],[],commands).some(t=>t.id===pdf.id));
  const result=Saved.compileSavedActions([{id:'shortcut-squeeze',label:'Squeeze PDF',home:true,target}],[],[],commands);
  assert.equal(result.rows.length,1);
  assert.equal(result.rows[0].route.data.run.actionId,'pdf.compress');
  assert.equal(Saved.compileSavedActions([{id:'shortcut-squeeze',label:'Squeeze PDF',home:true,target}],[],[],[]).rows.length,0);
});
test('tool setup cannot replace an existing occupied draft or put an operation on a different screen', () => {
  assert.ok(setupDraftFits(null,'pdf.compress'));
  assert.ok(setupDraftFits({actionId:'pdf.merge',files:[]},'pdf.compress'));
  for(const payload of [{files:[{}]},{result:{ok:true}},{jobId:'job-1'}]) {
    const draft={actionId:'pdf.merge',...payload};
    assert.ok(!setupDraftFits(draft,'pdf.compress'));
    assert.ok(setupDraftFits(draft,''));
    assert.ok(setupDraftFits(draft,'pdf.merge'));
  }
  const workspace=readFileSync(new URL('../../quickshell/services/ToolWorkspace.qml',import.meta.url),'utf8');
  assert.match(workspace,/requestedAction\.outputId !== outputId/);
  assert.match(workspace,/!picked && !pendingInput && !preset && !requestedAction/);
  const host=readFileSync(new URL('../../quickshell/services/Spotlight.qml',import.meta.url),'utf8');
  assert.match(host,/return handOff\(\(\) => \{ if \(runToolSetup\(candidate, output\)\) remember\(result\); \}\);/);
});

test('localized tool labels and operation words remain discoverable', async () => {
  const uk=translator(parseCatalog('uk',readFileSync(new URL('../../quickshell/catalogs/uk.json',import.meta.url),'utf8')));
  const localized=toolCommands(catalog,uk.text);
  const target=localized.find(c=>c.id===pdf.id);
  assert.match(target.title,/Налаштувати/);
  const rows=await Sources.createGlobalToolCommandsProvider(localized,new Map()).search(uk.text('Compress')+' PDF');
  assert.ok(rows.some(row=>row.id===pdf.id));
});

test('actual Spotlight command path revalidates the catalog, busy workspace, safety and exact selection after handoff', () => {
  const host=readFileSync(new URL('../../quickshell/services/Spotlight.qml',import.meta.url),'utf8');
  const functions=['runResult','canToolSetup','runToolSetup'].map(name=>host.match(new RegExp('^    function '+name+'\\(.*?^    }','ms'))[0]).join('\n');
  const row=Sources.searchCommands('> compress pdf',commands).find(r=>r.id===pdf.id);
  const events=[];
  let queued=null, busy=false;
  const ctx=vm.createContext({ToolCommands,services:{preview:false,safeMode:false,plugins:{catalog},
    toolWorkspace:{canRequestToolSetup:(tool,action)=>!busy,requestToolSetup:(tool,action,out)=>{events.push(['setup',tool,action,out]);return true}},
    popups:{open:(surface,out)=>{events.push(['open',surface,out]);return true}}},
    visible:true,pending:false,query:'compress pdf',rankedQuery:'compress pdf',selectedResult:row,outputName:'virtual-2',error:'',
    tr:x=>x, handOff:cb=>{queued=cb;return true},remember:r=>events.push(['remember',r.id])});
  vm.runInContext(functions,ctx);
  assert.equal(ctx.runResult(row,0),true);
  ctx.services.plugins.catalog={};queued();
  assert.deepEqual(events,[]);
  ctx.services.plugins.catalog=catalog;
  assert.equal(ctx.runResult(row,0),true);
  busy=true;queued();assert.deepEqual(events,[]);
  busy=false;
  assert.equal(ctx.runResult(row,0),true);
  ctx.services.safeMode=true;queued();assert.deepEqual(events,[]);
  ctx.services.safeMode=false;
  assert.equal(ctx.runResult(row,0),true);queued();
  assert.deepEqual(events,[['open','left','virtual-2'],['setup','pentad.pdf','pdf.compress','virtual-2'],['remember',row.id]]);
  ctx.rankedQuery='old';assert.equal(ctx.runResult(row,0),false);
  ctx.rankedQuery=ctx.query;
  const forged={...row,actions:[{data:{kind:'shell',argv:['untrusted']}}]};
  assert.equal(ctx.runResult(forged,0),false);
});
