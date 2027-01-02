import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
import * as LocalFile from '../../quickshell/logic/local-file-uri.mjs';
import * as Tools from '../../quickshell/logic/bar-tools.mjs';

const qml = readFileSync(new URL('../../quickshell/services/Desktop.qml', import.meta.url), 'utf8');
const method = name => {
  const match=qml.match(new RegExp('^    function '+name+'\\([^]*?\\n    }','m'));
  assert.ok(match,name);
  return match[0];
};
const normalize=x=>JSON.parse(JSON.stringify(x));
function fixture({ready=true,helper=true}={}) {
  const writes=[], commands=[], events=[], notices=[], requests=[], files=[], copies=[];
  const child={ startedOnce:true,running:false,completed:{connect(fn){child.done=fn;}}, destroy() {} };
  const ctx={
    Tools, LocalFile, preview:false,safeMode:false,toolArea:{x:1,y:2,width:3,height:4},scriptRequest:'scan-1',pickFiles:{},
    qrResults:null,qrSelectionSerial:0,qrWorkerId:0,qrDecodeProcess:null,qrPendingCopy:null,qrCopySerial:0,
    qrResultsDeadline:{restart(){},stop(){}},qrCopyDeadline:{restart(){},stop(){}},
    worker:{accepts:()=>ready,request(op,payload,options){requests.push({op,payload,callback:options.onResult});return 10;}},
    barcodeHelperPath:helper?'/fake/helper.py':'',
    qrRequestFactory:{createObject(_,props){files.push(normalize(props));return child;}},
    writeQrText(text,done){writes.push(text);copies.push(done);return true;},
    discardPick(id){if(ctx.pickFiles[id]){delete ctx.pickFiles[id];commands.push(['discard',id]);}},
    commandFinished(id,result){events.push({id,...normalize(result)});},
    toolFinished(kind,result){events.push({kind,...normalize(result)});},
    run(argv,purpose){notices.push(normalize(argv));assert.equal(purpose,'notice');},
  };
  ctx.root=ctx;
  vm.createContext(ctx);
  vm.runInContext(['closeQrResults','finishQrScan','scanQrInOwner','qrScanned','copyQrResult','startQrCopy','finishQrCopy']
    .map(method).join('\n'),ctx,{timeout:1000});
  return {ctx,writes,commands,events,notices,requests,files,copies,child,
    scan(){ctx.scanQrInOwner('scan-1','/tmp/pentad-pick-00000000000000000000000000000001.png');},
    worker(value){requests.at(-1).callback({ok:true,value});},
  };
}
const text={type:'QR-Code',text:'  - Київ 💙\r\nline\n '};
const binary={type:'QR-Code',encoding:'base64',dataBase64:'AP+A'};
test('single text code copies exact content only after owner result; notices never expose payload',()=>{
  const h=fixture();h.scan();
  assert.equal(h.requests[0].op,'image.barcode');assert.equal(h.files.length,0);
  assert.equal(h.writes.length,0);h.worker({codes:[text]});
  assert.deepEqual(h.writes,[text.text]);assert.equal(h.events.length,0);
  assert.deepEqual(h.commands,[['discard','scan-1']]);
  h.copies[0]({ok:true});h.copies[0]({ok:true});
  assert.deepEqual(h.events,[{id:'scan-1',ok:true,reason:'ok',message:text.text}]);
  assert.equal(h.ctx.scriptRequest,'');assert.equal(h.ctx.qrPendingCopy,null);
  assert.deepEqual(h.notices,[['notify-send','-a','Pentad','--','Code copied']]);
});
test('multiple and binary scans require selection, stale index/token cannot copy; binary copy is explicitly labelled',()=>{
  const h=fixture();h.scan();h.worker({codes:[text],binaryCodes:[binary]});
  assert.equal(h.writes.length,0);assert.equal(h.events[0].reason,'choose');
  const token=h.ctx.qrResults.token;
  assert.equal(h.ctx.copyQrResult(token+1,0),false);
  assert.equal(h.ctx.copyQrResult(token,99),false);
  assert.equal(h.ctx.copyQrResult(token,1),true);
  assert.deepEqual(h.writes,['AP+A']);assert.equal(h.ctx.copyQrResult(token,0),false);
  h.copies[0]({ok:false});assert.equal(h.ctx.qrResults.error,true);
  assert.equal(h.ctx.copyQrResult(token,1),true);h.copies[1]({ok:true});
  assert.equal(h.ctx.qrResults,null);assert.equal(h.events.at(-1).reason,'binary-copied');
  assert.equal(h.events.at(-1).message,'');assert.equal(h.notices.at(-1).at(-1),'Base64 copied');
  assert.ok(!JSON.stringify(h.notices).includes('AP+A'));
});
test('worker failure is terminal: no alternate decoder or automatic fallback, and no clipboard on empty or denied',()=>{
  for(const [answer,reason] of [[{ok:false,reason:'unavailable'},'missing-tool'],[{ok:true,value:{codes:[]}},'no-text'],
      [{ok:true,value:{codes:[{type:'QR-Code',text:4}]}},'invalid-response']]){
    const h=fixture();h.scan();h.requests[0].callback(answer);
    assert.equal(h.files.length,0);assert.equal(h.writes.length,0);assert.equal(h.events[0].reason,reason);
    assert.equal(h.ctx.scriptRequest,'');
  }
  const denied=fixture();denied.scan();denied.ctx.safeMode=true;denied.worker({codes:[text]});
  assert.equal(denied.events[0].reason,'denied');assert.equal(denied.writes.length,0);
});
test('only pre-dispatch worker absence uses the shared one-shot helper',()=>{
  const h=fixture({ready:false});h.scan();
  assert.equal(h.requests.length,0);assert.equal(h.files.length,1);
  assert.equal(h.files[0].payload.operation,'image.barcode');assert.equal(h.child.running,true);
  h.child.done({ok:true,outputs:[],truncated:false,codes:[{...text,inputIndex:0}]});
  h.copies[0]({ok:true});
  assert.equal(h.events[0].message,text.text);assert.equal(h.ctx.qrDecodeProcess,null);
});
test('closing chooser releases records; late copy cannot reopen or emit misleading feedback',()=>{
  const h=fixture();h.scan();h.worker({codes:[text,text]});
  const token=h.ctx.qrResults.token;
  h.ctx.copyQrResult(token,0);h.ctx.closeQrResults();h.copies[0]({ok:true});
  assert.equal(h.ctx.qrResults,null);assert.equal(h.ctx.qrPendingCopy,null);
  assert.equal(h.events.length,1);assert.equal(h.events[0].reason,'choose');
  assert.equal(h.ctx.copyQrResult(token,0),false);
});
test('copy callback deadline may settle once and drops late replies',()=>{
  const h=fixture();h.scan();h.worker({codes:[text]});
  const token=h.ctx.qrPendingCopy.token;
  h.ctx.finishQrCopy(token,{ok:false});h.copies[0]({ok:true});
  assert.equal(h.events.length,1);assert.equal(h.events[0].ok,false);
  assert.equal(h.ctx.scriptRequest,'');
});

test('Wi-Fi copy keeps credentials out of process arguments and selected binary feedback',()=>{
  const h=fixture();h.scan();
  const code='WIFI:T:WPA;S:Cafe;P:synthetic-secret;;';
  h.worker({codes:[{type:'QR-Code',text:code}]});
  h.copies[0]({ok:true});
  assert.equal(h.events[0].message,code);
  assert.deepEqual(h.writes,[code]);
  assert.ok(!JSON.stringify(h.notices).includes('synthetic-secret'));
});
