import test from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import fs from 'node:fs';
import * as Model from '../../quickshell/logic/jobs.mjs';
import * as Text from '../../quickshell/logic/result-text.mjs';
import * as Files from '../../quickshell/logic/file-tools.mjs';

const NOW=Date.UTC(2026,11,31,9);
const input={kind:'file',uri:'file:///tmp/fixture.pdf',name:'fixture.pdf',mimeType:'application/pdf',sizeBytes:200};
const file={kind:'file',uri:'file:///tmp/fixture.txt',name:'fixture.txt',mimeType:'text/plain',sizeBytes:400};
const make=()=>Model.createJob({toolId:'pentad.pdf',actionId:'pdf.text',label:'To text',inputs:[input]},'fixture',NOW);
const finish=(result)=>Model.finishJob([make()],'fixture',{ok:true,...result},NOW+1000)[0];
const reload=job=>Model.parseJobs(JSON.parse(JSON.stringify(Model.serializeJobs([job]))),NOW+2000)[0];

test('complete small and exact history-cap text round-trips exactly, including Cyrillic, CRLF and emoji',()=>{
  for(const value of [' Україна\r\nsecond 😀\r\n ', 'x'.repeat(Text.JOB_TEXT_LIMIT-2)+'😀', 'x'.repeat(Text.JOB_TEXT_LIMIT)]) {
    const job=finish({text:value});
    assert.equal(job.text,value);assert.equal(job.textComplete,true);
    const saved=reload(job);assert.equal(saved.text,value);assert.equal(saved.textComplete,true);
    assert.equal(Files.jobHandoffItems(saved)[0].value,value);
    assert.equal(Model.jobResult(saved).textComplete,true);
    assert.ok(Text.completeResultText(Model.jobResult(saved)));
  }
});
test('large or split-emoji history stores a well-formed labelled preview, never a text handoff',()=>{
  for(const value of ['x'.repeat(Text.JOB_TEXT_LIMIT+1),'x'.repeat(Text.JOB_TEXT_LIMIT-1)+'😀tail','x\ud83d broken']) {
    const job=finish({text:value});
    assert.ok(job.text.length<=Text.JOB_TEXT_LIMIT);
    assert.ok(Text.wellFormedText(job.text));assert.equal(job.textComplete,false);
    assert.deepEqual(Files.jobHandoffItems(job),[]);
    assert.equal(Model.jobPresentation(job,[],NOW+2000).state,'Saved text preview only');
    const saved=reload(job);
    assert.equal(saved.text,job.text);assert.equal(saved.textComplete,false);assert.deepEqual(Files.jobHandoffItems(saved),[]);
    assert.equal(Model.jobResult(saved).textComplete,false);assert.equal(Text.completeResultText(Model.jobResult(saved)),false);
  }
  assert.equal(finish({text:'x'.repeat(19999)+'😀tail'}).text.length,19999);
});
test('legacy exact-cap is ambiguous and a legacy lone surrogate is sanitized without becoming complete',()=>{
  function legacy(value,flag) {
    const item={...make(),state:'done',finishedAt:NOW+1000,text:value};delete item.textComplete;
    if(flag!==undefined)item.textComplete=flag;
    return Model.parseJobs({version:1,jobs:[item]},NOW+2000)[0];
  }
  assert.equal(legacy('Україна\r\n').textComplete,true);
  assert.equal(legacy('x'.repeat(20000)).textComplete,false);
  assert.equal(legacy('x'.repeat(19999)+'\ud83d').textComplete,false);
  assert.ok(Text.wellFormedText(legacy('x'.repeat(19999)+'\ud83d').text));
  assert.equal(legacy('x'.repeat(20000),true).textComplete,true);
  assert.equal(legacy('x'.repeat(20001),true).textComplete,false);
  assert.deepEqual(Files.jobHandoffItems(legacy('x'.repeat(20000))),[]);
});
test('owner cap and explicit preview flags never masquerade as full text; published file remains available',()=>{
  for(const result of [{text:'x'.repeat(Text.TOOL_TEXT_LIMIT)}, {text:'partial',truncated:true},
    {text:'partial',textTruncated:true}, {text:'partial',textComplete:false},
    {text:'partial',summary:'30000 words (preview truncated)'}, {text:'bad\udc00'}]) {
    assert.equal(Text.completeResultText(result),false);
    assert.equal(finish(result).textComplete,false);
  }
  assert.equal(Text.completeResultText({text:'x'.repeat(Text.TOOL_TEXT_LIMIT),textComplete:true}),true);
  const job=finish({text:'x'.repeat(20001),outputs:[file]});
  assert.equal(job.textComplete,false);assert.equal(Files.jobHandoffItems(job)[0].uri,file.uri);
  assert.equal(Model.jobPresentation(job,[],NOW+2000).action,'show');
  assert.equal(Files.jobHandoffItems(reload(job))[0].uri,file.uri);
  assert.deepEqual(Files.prepareResultHandoff({},[{kind:'text',mimeType:'text/plain',value:'bad\ud83d'}]),{items:[],targets:[]});
});
test('actual Jobs finish copies known complete live text only, not a cropped helper preview',()=>{
  const source=fs.readFileSync(new URL('../../quickshell/services/Jobs.qml',import.meta.url),'utf8');
  const method=source.match(/^    function finish\(.*?^    }/ms)[0];
  const runs=[];
  for(const result of [{ok:true,text:'x'.repeat(20001)}, {ok:true,text:'short preview',textComplete:false}, {ok:true,text:'x'.repeat(Text.TOOL_TEXT_LIMIT)}]){
    const copies=[],job=make(), c=vm.createContext({Model,ResultText:Text,jobs:[job],progress:{},find:()=>job,copyText:t=>copies.push(t),notify(){},pump(){},save(){},jobFinished(){}});
    vm.runInContext(method,c);c.finish(job.id,result);
    runs.push({copies,job:c.jobs[0]});
  }
  assert.equal(runs[0].copies[0].length,20001);assert.equal(runs[0].job.textComplete,false);
  assert.equal(runs[1].copies.length,0);assert.equal(runs[2].copies.length,0);
});
test('actual file view prevents text handoff and labels incomplete display, Activity keeps file-first behavior',()=>{
  const qml=fs.readFileSync(new URL('../../quickshell/features/sidebar/FileToolView.qml',import.meta.url),'utf8');
  assert.match(qml,/value: completeTextResult \? result\.text : ''/);
  assert.match(qml,/Only a text preview is available/);
  assert.match(qml,/root\.completeTextResult \? 'Copy' : 'Copy preview'/);
  const activity=fs.readFileSync(new URL('../../quickshell/features/sidebar/ActivityFeed.qml',import.meta.url),'utf8');
  assert.match(activity,/done\.completeText \? 'Ready' : 'Saved text preview only'/);
  assert.match(activity,/done\.copyTextResult \? root\.jobs\.copyText/);
});
