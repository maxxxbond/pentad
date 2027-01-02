import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
import * as Layout from '../../quickshell/logic/spotlight-layout.mjs';
import * as Search from '../../quickshell/logic/spotlight-providers.mjs';
import * as Dispatch from '../../quickshell/logic/spotlight-dispatch.mjs';
import { resolveTheme, contrastRatio, composite } from '../../quickshell/logic/theme.mjs';
import { parseDocument, defaults } from '../../quickshell/logic/config.mjs';
import { readValue, commitCheck } from '../../quickshell/logic/settings-bindings.mjs';
import { pages } from '../../quickshell/logic/settings-catalog.mjs';

test('old config resolves original desktop geometry; profile and overrides are bounded and independent',()=>{
 const original=Layout.resolvePresentation();
 assert.deepEqual(original,{maxWidth:800,homeTiles:6,preview:true,sheetHeight:384,rowHeight:44,tileHeight:92,tileIcon:44});
 const min=Layout.resolvePresentation({profile:'minimal'});
 assert.deepEqual(min,{maxWidth:560,homeTiles:0,preview:false,sheetHeight:384,rowHeight:40,tileHeight:84,tileIcon:40});
 const gaming=Layout.resolvePresentation({profile:'gaming'});
 assert.deepEqual(gaming,{maxWidth:960,homeTiles:8,preview:true,sheetHeight:384,rowHeight:52,tileHeight:100,tileIcon:48});
 assert.deepEqual(Layout.resolvePresentation({profile:'gaming',width:'compact',homeTiles:'4',density:'standard',preview:'hidden'}),
 {...original,maxWidth:560,homeTiles:4,preview:false});
 for(const value of [null,[],{profile:'arbitrary'},{width:'10000'},{density:'tiny'},{homeTiles:99},{homeTiles:'9'},{preview:true},{qml:'code'},JSON.parse('{"__proto__":{}}')]){
   assert.equal(parseDocument('spotlight',JSON.stringify({presentation:value})).ok,false);
   assert.deepEqual(Layout.resolvePresentation(value),original);
 }
 assert.equal(parseDocument('spotlight','{}').ok,true);
});
test('existing Settings bindings write only selected appearance field and preserve other options',()=>{
 const items=pages.find(page=>page.id==='spotlight').sections.find(section=>section.id==='presentation').items;
 const docs={spotlight:{...defaults.spotlight,appAliases:[{alias:'cal',id:'app-calendar.desktop'}],savedActions:[],webSearch:false}};
 const profile=items.find(i=>i.key==='spotlightProfile'),tiles=items.find(i=>i.key==='spotlightHomeTiles');
 assert.equal(readValue(docs,profile),'default');assert.equal(readValue(docs,tiles),'preset');
 const a=commitCheck(docs,profile,'gaming');assert.ok(a.ok);
 const b=commitCheck({spotlight:a.document},tiles,'3');assert.ok(b.ok);
 const c=commitCheck({spotlight:b.document},profile,'minimal');
 assert.deepEqual(c.document.appAliases,docs.spotlight.appAliases);assert.equal(c.document.webSearch,false);
 assert.deepEqual(Layout.resolvePresentation(c.document.presentation),{...Layout.resolvePresentation({profile:'minimal'}),homeTiles:3});
 const d=commitCheck({spotlight:c.document},tiles,'preset');assert.equal(Layout.resolvePresentation(d.document.presentation).homeTiles,0);
 assert.equal(commitCheck(docs,tiles,'200').ok,false);
});
test('style fields are independently bounded, migrate old documents, and keep geometry keys stable',()=>{
 const old={profile:'gaming',width:'wide',density:'compact',homeTiles:'4',preview:'hidden'};
 const base=Layout.presentationKeys(old);
 const geometry=Layout.resolvePresentation(old);
 assert.deepEqual(Layout.resolveStyle(),{opaqueSurface:false,markedSelection:false,compactCorners:false});
 for (const surface of ['theme','solid']) for (const selection of ['theme','marked']) for (const corners of ['theme','compact']) {
  const input={...old,surface,selection,corners};
  const keys=Layout.presentationKeys(input);
  assert.equal(keys.layout,base.layout);
  assert.deepEqual(Layout.resolvePresentation(input),geometry);
  assert.deepEqual(Layout.resolveStyle(JSON.parse(keys.style)),{opaqueSurface:surface==='solid',markedSelection:selection==='marked',compactCorners:corners==='compact'});
  assert.equal(Layout.presentationKeys({...input,profile:'minimal'}).style,keys.style);
  assert.equal(parseDocument('spotlight',JSON.stringify({presentation:input})).ok,true);
 }
 assert.deepEqual(Layout.presentationKeys({preview:'hidden',homeTiles:'4',density:'compact',width:'wide',profile:'gaming'}),base);
 for (const invalid of [{surface:'#ff0011'},{selection:'css'},{corners:14},{corners:'square'},{surface:true},{selection:['marked']},{surface:'solid',code:'exec'}]) {
  assert.equal(parseDocument('spotlight',JSON.stringify({presentation:invalid})).ok,false);
  assert.deepEqual(Layout.presentationKeys(invalid),Layout.presentationKeys({}));
 }
 const parsed=parseDocument('spotlight',JSON.stringify({presentation:old}));assert.ok(parsed.ok);
 assert.equal(parsed.value.presentation.surface,'theme');assert.equal(parsed.value.presentation.selection,'theme');assert.equal(parsed.value.presentation.corners,'theme');
});
test('Settings style edits preserve profile, aliases, saved actions and other configuration',()=>{
 const items=pages.find(page=>page.id==='spotlight').sections.find(section=>section.id==='presentation').items;
 const surface=items.find(i=>i.key==='spotlightSurface'),selection=items.find(i=>i.key==='spotlightSelection'),corners=items.find(i=>i.key==='spotlightCorners');
 const docs={spotlight:{...defaults.spotlight,presentation:{profile:'gaming',width:'wide'},appAliases:[{alias:'cal',id:'app-calendar.desktop'}],savedActions:[],webSearch:false}};
 for(const field of [surface,selection,corners])assert.equal(readValue(docs,field),'theme');
 const a=commitCheck(docs,surface,'solid');assert.ok(a.ok);
 const b=commitCheck({spotlight:a.document},selection,'marked');assert.ok(b.ok);
 const c=commitCheck({spotlight:b.document},corners,'compact');assert.ok(c.ok);
 const d=commitCheck({spotlight:c.document},surface,'theme');assert.ok(d.ok);
 assert.deepEqual(Layout.resolveStyle(d.document.presentation),{opaqueSurface:false,markedSelection:true,compactCorners:true});
 assert.equal(d.document.presentation.profile,'gaming');assert.equal(d.document.presentation.width,'wide');
 assert.deepEqual(d.document.appAliases,docs.spotlight.appAliases);assert.deepEqual(d.document.savedActions,[]);assert.equal(d.document.webSearch,false);
 assert.equal(commitCheck({spotlight:d.document},corners,'0').ok,false);
});
test('opaque palette surfaces and marked selection keep strong measured token contrast',()=>{
 const accents=['#869677','#FFFFFF','#000000','#FF0000','#00FF00','#0000FF','#FF00FF','#00FFFF','#FFA500','#123456','#DDCCAA'];
 for(let i=0;i<200;i++)accents.push('#'+((i*2654435761)>>>8 & 0xFFFFFF).toString(16).padStart(6,'0'));
 for(const accent of accents)for(const appearance of ['light','dark'])for(const palette of ['own','wallpaper']){
  const t=resolveTheme({appearance,accent,fontFamily:'Geist',reducedMotion:false,palette});
  for(const fill of [t.surfaceRaised,t.surfaceOverlay]){
   assert.ok(contrastRatio(t.text,fill)>=4.5,`${appearance} ${accent}`);
   assert.ok(contrastRatio(t.textMuted,fill)>=4.5,`${appearance} ${accent} muted`);
   assert.ok(contrastRatio(composite(t.text,.8,fill),fill)>=4.5,`${appearance} ${accent} strong`);
  }
  assert.ok(contrastRatio(t.text,t.surfaceOverlay)>=3,`${appearance} ${accent} marker`);
 }
});
test('responsive tile and preview geometry at multiple scales and tiny outputs never drops a ranked result',()=>{
 for(const profile of ['default','minimal','gaming']) for(const requested of ['preset','0','3','4','6','8']){
  const p=Layout.resolvePresentation({profile,homeTiles:requested});
  for(const scale of [1,1.25,1.5,2,2.5,3]){
   for(const physical of [320,480,640,1024,1366,1920,3840]){
    const logical=physical/scale,dock=Layout.dockWidth(p,logical),body=Math.max(0,dock-12),slots=Layout.tileSlots(p,body);
    assert.ok(dock>=1 && dock<=p.maxWidth && dock<=logical);assert.ok(slots>=0&&slots<=p.homeTiles);
    if(slots) assert.ok(body/slots>=80);
    for(const n of [0,1,2,6,8,12,60]){
      const tiles=Math.min(slots,n);
      const ids=Array.from({length:n},(_,i)=>'id-'+i);
      assert.deepEqual(ids.slice(0,tiles).concat(ids.slice(tiles)),ids);
      assert.equal(tiles+(n-tiles),n);
    }
    assert.equal(Layout.hasSidePreview(p,body),p.preview&&body>=600);
   }
  }
 }
 assert.equal(Layout.tileSlots(Layout.resolvePresentation(),NaN),0);
 assert.equal(Layout.tileSlots(Layout.resolvePresentation(),788),6);
});
const source=readFileSync(new URL('../../quickshell/shell/SpotlightHost.qml',import.meta.url),'utf8');
const handler=source.match(/    function handleKey\(event\) \{(.*?)\n    \}/s)[1];
const Qt={NoModifier:0,ControlModifier:1,ShiftModifier:2,AltModifier:4,TabFocusReason:1};
for(const [,key] of handler.matchAll(/Qt\.(Key_\w+)/g)) if(!(key in Qt))Qt[key]=100+Object.keys(Qt).length;
const rows=Array.from({length:12},(_,i)=>({id:'app-'+i,category:'app',title:'App '+i,actions:[]}));
function harness(tileCount){
 const hits=[];const spotlight={pending:false,page:'results',results:rows,selectedIndex:0,
 get selectedResult(){return this.results[this.selectedIndex]},move(delta){this.selectedIndex+=delta},showDetails(){hits.push('details')},activate(){hits.push('activate')}};
 const context=vm.createContext({Qt,emojiMode:false,home:true,homeTileCount:tileCount,browseAll:false,guideOpen:false,guideTokens:[],
 Dispatch,homeTileBookmark:{id:'',index:0},activeContent:{resultList:{positionViewAtBeginning(){hits.push('top')},revealSelection(){hits.push('row')}}},
 openMenu(){hits.push('menu')},Search,previewFile:null,clipboardAction:'',resultKeys:{activeFocus:false,forceActiveFocus(){}},
 search:{cursorPosition:0,length:0,selectedText:'',forceActiveFocus(){},inputMethodComposing:false},spotlight});
 function key(name,mods=0,repeat=false){context.event={key:Qt[name],modifiers:mods,accepted:false,isAutoRepeat:repeat};vm.runInContext('(function(event){'+handler+'})(event)',context,{timeout:1000});return context.event.accepted}
 return {spotlight,key,context,hits};
}
test('real keyboard handler with list-only, narrow and eight-tile layouts, reflow and explicit details',()=>{
 for(const tileCount of [0,1,3,4,6,8]){
  const h=harness(tileCount);const {spotlight,key}=h;
  if(tileCount){
   for(let i=1;i<tileCount;i++){key('Key_Right');assert.equal(spotlight.selectedIndex,i)}
   key('Key_Right');assert.equal(spotlight.selectedIndex,tileCount-1);
   key('Key_Down');assert.equal(spotlight.selectedIndex,tileCount);
   key('Key_Up');assert.equal(spotlight.selectedIndex,tileCount-1);
   // Monitor/profile change moves a tile into the list without changing selected ID.
   const id=spotlight.selectedResult.id;h.context.homeTileCount=0;assert.equal(spotlight.selectedResult.id,id);
   // Recover list traversal from the same absolute selection.
   key('Key_Down');assert.equal(spotlight.selectedIndex,tileCount);
  } else {key('Key_Down');assert.equal(spotlight.selectedIndex,1);key('Key_Up');assert.equal(spotlight.selectedIndex,0)}
  spotlight.selectedIndex=11;key('Key_Down');assert.equal(spotlight.selectedIndex,11);
  key('Key_Space',Qt.ControlModifier);assert.equal(h.hits.at(-1),'details');
  key('Key_Return',0,true);assert.equal(h.hits.at(-1),'details','held Enter never launches');
  key('Key_Return');assert.equal(h.hits.at(-1),'activate');
 }
});
test('visual changes during composition do not move selection or activate a result',()=>{
 const h=harness(6);h.spotlight.selectedIndex=3;const selected=h.spotlight.selectedResult.id;
 h.context.search.inputMethodComposing=true;
 for(const style of [{surface:'solid'},{selection:'marked'},{corners:'compact'}]){
  h.context.visualStyle=Layout.resolveStyle(style);h.key('Key_Return');
  assert.equal(h.spotlight.selectedResult.id,selected);
 }
 assert.deepEqual(h.hits,[]);
 h.context.search.inputMethodComposing=false;
 h.key('Key_Return',0,true);assert.deepEqual(h.hits,[]);
 h.key('Key_Return');assert.deepEqual(h.hits,['activate']);assert.equal(h.spotlight.selectedResult.id,selected);
});
test('host keeps one result ID space and gates hidden preview content without disabling details',()=>{
 assert.match(source,/homeTileCount: Math.min\(homeTileSlots, spotlight.results.length\)/);
 assert.match(source,/tileOffset: window.home \? window.homeTileCount : 0/);
 assert.match(source,/results.length - tileOffset/);
 assert.match(source,/header: window.home && window.homeTileCount > 0 \? tileHeader : null/);
 assert.match(source,/result: body.previewing \? window.spotlight.selectedResult : null/);
 assert.match(source,/imageSource: fileImage \? Search.fileUrl\(preview.path\)/);
 assert.match(source,/model: body.previewing \? window.spotlight.hints \|\| \[\] : \[\]/);
 assert.match(source,/width: window.launcherWidth/);
 assert.match(source,/Accessible\.selected: entry\.selected/);
 assert.match(source,/Accessible\.selected: tile\.selected/);
 assert.equal((source.match(/Accessible\.selectable: true/g)||[]).length,2);
 assert.match(source,/component SelectionMark: Rectangle/);
 assert.match(source,/markerEnabled: window\.visualStyle\.markedSelection/);
 assert.match(source,/Accessible\.ignored: true/);
 assert.match(source,/readonly property string presentationKey: appearanceKeys\.layout/);
 assert.match(source,/readonly property string styleKey: appearanceKeys\.style/);
});
