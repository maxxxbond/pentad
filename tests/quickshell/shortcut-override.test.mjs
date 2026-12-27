import test from 'node:test';
import assert from 'node:assert/strict';
import * as Override from '../../quickshell/logic/shortcut-override.mjs';
import {ACTIONS, withRecovery, parseHotkeys, defaults, effectiveKeys, plan, withSafeKey} from '../../quickshell/logic/hotkeys.mjs';
const id='screenshot-edit', combo='Super+Shift+S';
const legacy={modmask:65,key:'S',dispatcher:'exec',arg:'flameshot gui',description:'Flameshot',keycode:0,submap:'',release:false};
const lua={modmask:65,key:'S',dispatcher:'HL.Dispatcher(exec_cmd)',arg:'12',description:'',keycode:0,submap:'',release:false};
const own={modmask:65,key:'S',dispatcher:'global',arg:'pentad:screenshot-edit'};
test('only a single exact ordinary registration is eligible and owner is factual',()=>{
  const a=Override.candidate(id,combo,ACTIONS,[legacy],false);
  assert.equal(a.ok,true);assert.equal(a.recoverable,true);
  assert.deepEqual(a.details,[{owner:'Flameshot',dispatcher:'exec',argument:'flameshot gui',reference:'',opaque:false}]);
  assert.deepEqual(Override.unbindCommand(combo,legacy,false),['hyprctl','keyword','unbind','SUPER SHIFT,S']);
  assert.deepEqual(Override.restoreCommand(a),['hyprctl','keyword','bindd','SUPER SHIFT,S,Flameshot,exec,flameshot gui']);
  for(const other of [own,{...legacy,submap:'resize'},{...legacy,key:'s'}, {...legacy,ignore_mods:true,modmask:0}]){
    assert.equal(Override.candidate(id,combo,ACTIONS,[legacy,other],false).ok,false);
  }
  assert.equal(Override.candidate(id,combo,ACTIONS,[{...legacy,release:true}],false).ok,false);
  assert.equal(Override.candidate(id,combo,ACTIONS,[own],false).ok,false);
});
test('opaque Lua reference is never presented as a command or reconstructed',()=>{
  const a=Override.candidate(id,combo,ACTIONS,[lua],true);
  assert.equal(a.ok,true);assert.equal(a.recoverable,false);
  assert.deepEqual(a.details,[{owner:'',dispatcher:'exec_cmd',argument:'',reference:'12',opaque:true}]);
  assert.deepEqual(Override.unbindCommand(combo,lua,true),['hyprctl','eval','hl.unbind("SUPER + SHIFT + S")']);
  assert.deepEqual(Override.restoreCommand(a),[]);
  assert.equal(Override.exactPrevious(a,[{...lua,arg:'13'}]),false);
  assert.deepEqual(Override.bindCommand(id,combo,ACTIONS,true),['hyprctl','eval','hl.bind("SUPER + SHIFT + S", hl.dsp.global("pentad:screenshot-edit"), { description = "Pentad: Region and editor" })']);
});
test('receipt preserves previous exact registration, is scoped to the compositor instance and does not inject commands',()=>{
  const a=Override.candidate(id,combo,ACTIONS,[legacy],false), prior={explicit:false,value:'',protected:false};
  const saved=Override.receipt(a,own,prior,'instance-1');
  const doc=withRecovery(defaults,id,saved), parsed=parseHotkeys(doc);
  const restored=Override.readReceipt(parsed.takeoverRecovery[id],id,ACTIONS,'instance-1');
  assert.ok(restored);assert.equal(restored.ownedStamp,Override.fingerprint(own));
  assert.equal(Override.readReceipt(parsed.takeoverRecovery[id],id,ACTIONS,'instance-2'),null);
  assert.equal(Override.owned(id,combo,ACTIONS,[own,legacy]),null);
  assert.equal(Override.exactPrevious(restored,[legacy]),true);
  assert.equal(Override.exactPrevious(restored,[{...legacy,arg:'other'}]),false);
  const dangerous=Override.candidate(id,combo,ACTIONS,[{...legacy,arg:'flameshot gui;exec other'}],false);
  assert.equal(dangerous.ok,true);assert.equal(dangerous.recoverable,false);assert.deepEqual(Override.restoreCommand(dangerous),[]);
});

 test('uncertain recovery reserves the target against automatic planner writes',()=>{
  const effective=effectiveKeys(ACTIONS,withSafeKey(defaults,id,combo),{});
  for(const binds of [[],[own],[legacy],[own,legacy]]) {
    const result=plan(ACTIONS,effective,binds,true,[id]);
    assert.equal(result.status[id].state,'pending');
    assert.ok(!result.lines.some(line=>line.includes('SUPER + SHIFT + S') || line.includes('SUPER+SHIFT+S') || line.includes('pentad:screenshot-edit')));
  }
});
