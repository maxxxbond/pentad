import test from 'node:test';
import assert from 'node:assert/strict';
import { centered, corner, move, dimensions, outputSize, geometryProblem, optionsForRect } from '../../quickshell/logic/image-geometry.mjs';
import { findAction, validate, requestFor, availableActions, shownOptions, defaultOptions } from '../../quickshell/logic/file-tools.mjs';
import { runsOnDrop } from '../../quickshell/logic/drop-plan.mjs';

test('presets AND arbitrary whole pixels, never unintended enlargement', () => {
  for (const [options, expected] of [[{size:'73'},[73,49]],[{size:'50%'},[60,40]],[{size:'32768'},[120,80]],
    [{mode:'fill',width:'64',height:'63'},[64,63]],[{mode:'fill',width:320,height:320},[80,80]],
    [{mode:'fit',width:'60',height:'25'},[38,25]],[{mode:'fill',width:1,height:800},[1,80]]])
    assert.deepEqual(outputSize('image.resize',options,120,80),expected);
  for (const size of ['',-1,'2x3','0',32769,1.3,true]) assert.ok(geometryProblem('image.resize',{size}), String(size));
});
test('all four crop handles keep opposite corner pinned, ratios and bounds hold even at an edge', () => {
  const box={x:100,y:100,w:300,h:200}, iw=900,ih=600;
  for (const kind of ['nw','ne','sw','se']) for (const ratio of [0,1,16/9,9/16,5/4]) {
    const r=corner(box,kind,kind.includes('w') ? -1000:2000,kind.includes('n') ? -200:3000,iw,ih,ratio);
    assert.ok(r.x>=0 && r.y>=0 && r.w>0 && r.h>0 && r.x+r.w<=iw && r.y+r.h<=ih,JSON.stringify(r));
    assert.equal(kind.includes('e') ? r.x:r.x+r.w,kind.includes('e') ? box.x:box.x+box.w);
    assert.equal(kind.includes('s') ? r.y:r.y+r.h,kind.includes('s') ? box.y:box.y+box.h);
    if (ratio) assert.ok(Math.abs(r.w-r.h*ratio)<=1);
  }
  assert.deepEqual(move(box,2000,-500,iw,ih),{x:600,y:0,w:300,h:200});
  assert.deepEqual(dimensions(box,'w',120,iw,ih,1.5),{x:100,y:100,w:120,h:80});
});
test('crop is draft-only and single-source; coordinates plus optional cap travel through real request shape', () => {
  const crop=findAction('pentad.images','image.crop'), items=[{uri:'file:///tmp/p.png',mimeType:'image/png'}];
  const options=Object.assign(optionsForRect(centered(960,640,9/16),'1:2:3:4:5'),{outputSize:'231'});
  assert.equal(validate(crop,items,{}).ok,false);
  assert.equal(validate(crop,items,options).ok,true); assert.deepEqual(outputSize(crop.id,options,960,640),[130,231]);
  assert.deepEqual(requestFor(crop,items,options).options,options); assert.equal(shownOptions(crop,[]).length,0);
  assert.equal(availableActions('pentad.images',items.concat(items)).some(a=>a.id===crop.id),false);
  assert.equal(runsOnDrop({toolId:'pentad.images',actionId:'image.crop',options},items),false);
  const resize=findAction('pentad.images','image.resize');
  assert.equal(defaultOptions(resize).size,'1920'); assert.equal(runsOnDrop({toolId:'pentad.images',actionId:resize.id,options:{size:'1920'}},items),true);
});
