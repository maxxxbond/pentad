import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {filterCount,filterChipWidth,filterChipLayout,filterChipPalette} from '../../quickshell/logic/filter-chip.mjs';
import {resolveTheme,contrastRatio} from '../../quickshell/logic/theme.mjs';
const read=path=>readFileSync(new URL('../../'+path,import.meta.url),'utf8');
test('optional count distinguishes absent from zero and keeps full accessible text',()=>{
 assert.deepEqual(filterCount(-1),{known:false,visible:false,label:'',exact:''});
 assert.deepEqual(filterCount(0,false),{known:true,visible:false,label:'0',exact:'0'});
 assert.equal(filterCount(0,true).visible,true);assert.equal(filterCount(15432).label,'999+');assert.equal(filterCount(15432).exact,'15432');
 for (const x of [NaN,Infinity,'4',null,2.4,-5]) assert.equal(filterCount(x).known,false);
});
test('content geometry is stable in either selection, and narrow width elides first',()=>{
 assert.equal(filterChipWidth(29.3,31.7,18,true,9,4),72);
 assert.equal(filterChipWidth(31.7,29.3,18,true,9,4),72);
 assert.deepEqual(filterChipLayout(52,45,18,true,4,24),{labelWidth:30,countVisible:true,width:52});
 assert.deepEqual(filterChipLayout(35,45,18,true,4,24),{labelWidth:35,countVisible:false,width:35});
 assert.deepEqual(filterChipLayout(0,45,18,true,4,24),{labelWidth:0,countVisible:false,width:0});
 assert.equal(filterChipLayout(52,45,18,false,4,24).countVisible,false);
});
test('state and label contrast pass across shipped dark/light and custom accents',()=>{
 for(const appearance of ['dark','light'])for(const accent of ['#869677','#C5C7C2','#2B4A88','#F0AB32','#FD007A','#A9E1E0','#000000','#FFFFFF']) {
  const palette=filterChipPalette(resolveTheme({appearance,accent,fontFamily:'Geist',reducedMotion:false}));
  for(const name of ['rest','hover','pressed','disabled']){
   const state=palette[name];assert.ok(contrastRatio(state.idle.fill,state.selected.fill)>=palette.stateContrast,`${appearance}/${accent}/${name} state`);
   for(const role of ['idle','selected']){const c=state[role];assert.ok(contrastRatio(c.ink,c.fill)>=palette.textContrast,`${appearance}/${accent}/${name}/${role} ink`);assert.ok(contrastRatio(c.badgeInk,c.badge)>=palette.textContrast,`${appearance}/${accent}/${name}/${role} badge`);}
  }
 }
});
test('optional v2 selected roles and high contrast remain coherent',()=>{
 const colors={surfaceRaised:'#20282B',surfaceOverlay:'#293237',text:'#F3F6F5',textMuted:'#C0CAC8',accent:'#86D5BC',selected:'#384D47',onSelected:'#FFFFFF',hover:'#35413F',pressed:'#41524D'};
 const palette=filterChipPalette(colors);assert.equal(palette.rest.selected.fill,colors.selected);
 for(const c of [colors,{surfaceRaised:'#898989',surfaceOverlay:'#898989',text:'#AAAAAA',textMuted:'#999999',accent:'#808080',selected:'#909090'}]){
  const hc=filterChipPalette({...c,highContrast:true});for(const name of ['rest','hover','pressed','disabled']){const s=hc[name];assert.ok(contrastRatio(s.idle.fill,s.selected.fill)>=3);for(const q of Object.values(s)){assert.ok(contrastRatio(q.ink,q.fill)>=7);assert.ok(contrastRatio(q.badgeInk,q.badge)>=7);}}
 }
});
test('shared component has no checkmark, always host-owned selection, no focus outline, explicit accessibility and RTL',()=>{
 const qml=read('quickshell/components/PentadFilterChip.qml');
 assert.doesNotMatch(qml,/check-symbolic|PentadIcon|markSpace|HubFocusRing/); assert.match(qml,/border\.width: 0/);assert.match(qml,/font\.underline: root.focusShown/);
 assert.match(qml,/checkable: false/);assert.match(qml,/Accessible\.checked: selected/);assert.match(qml,/Accessible\.RadioButton : Accessible\.CheckBox/);assert.match(qml,/Accessible\.onPressAction: root.requestActivation/);
 assert.match(qml,/layoutDirection: root\.mirrored \? Qt\.RightToLeft : Qt\.LeftToRight/);assert.match(qml,/!Theme\.tokens\.reducedMotion/);
 assert.match(read('quickshell/components/qmldir'),/PentadFilterChip 1\.0 PentadFilterChip\.qml/);
});
test('actual Stash and Game Hub use one component, preserve owner handlers and distinct zero policy',()=>{
 const stash=read('quickshell/features/shelf/StashView.qml');const hub=read('quickshell/features/gamecapture/GameHubReplays.qml');
 assert.match(stash,/delegate: PentadFilterChip/);assert.match(stash,/showZeroCount: false/);assert.match(stash,/selected: root\.stash\.filter === modelData\.id/);assert.match(stash,/onActivated: root\.stash\.filter = modelData\.id/);
 assert.equal((hub.match(/PentadFilterChip\s*\{/g)||[]).length,3);assert.match(hub,/selectionMode: "singleOptional"/);assert.match(hub,/externalFocus: root\.focusedItem === tagChip/);assert.match(hub,/onActivated: root\.tag = root\.shownTag === tagChip\.modelData\.tag \? '' : tagChip\.modelData\.tag/);assert.match(hub,/rows: editingPath.*\[chipItems\]/);
 assert.match(read('quickshell/features/gamecapture/HubTab.qml'),/item\.clicked\(\)/);
 assert.match(read('quickshell/components/PentadChip.qml'),/check-symbolic/); // v1 compatibility unchanged
});
