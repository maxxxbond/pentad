import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {regulatorLayout,regulatorMetrics,positionAt,markerAt,fillAt,fillGeometry,dragPosition,markerIntersectsLabel,regulatorFocusCue} from '../../quickshell/logic/regulator-geometry.mjs';

const near=(a,b)=>assert.ok(Math.abs(a-b)<1e-8, a+' != '+b);
const standard=(rtl=false,opts={})=>regulatorLayout({width:368,height:48,leading:48,trailing:48,valueInkWidth:34,rtl,...opts});
test('B1.1 exact 368x48 logical geometry reserves independent 48dp hit and value targets',()=>{
    const g=standard();assert.equal(g.usable,true);
    assert.deepEqual(g.leading,{x:0,width:48});assert.deepEqual(g.rail,{x:48,width:224});
    assert.deepEqual(g.value,{x:272,width:48});assert.deepEqual(g.trailing,{x:320,width:48});
    assert.equal(g.railY,7);assert.equal(g.railHeight,34);assert.equal(g.travel,218);
    assert.equal(markerAt(g,0),51);assert.equal(markerAt(g,1),269);
});
test('brightness is genuine level geometry without independent trailing chooser, no fictitious extra button',()=>{
    const g=standard(false,{trailing:0});assert.equal(g.rail.width,272);assert.equal(g.trailing.width,0);
    assert.equal(g.value.x,320);assert.equal(markerAt(g,1),317);
});
test('all endpoints and round-trip positions use same math at 100 and 125 percent physical scales',()=>{
    for(const scale of [1,1.25])for(const rtl of [false,true])for(const width of [224,300,368,420]){
        const g=standard(rtl,{width});assert.equal(g.usable,true);
        for(let i=0;i<=100;i++){const p=i/100,x=markerAt(g,p);near(positionAt(g,x*scale/scale),p);}
        near(positionAt(g,rtl?g.width+30:-30),0);near(positionAt(g,rtl?-30:g.width+30),1);
    }
});
test('RTL mirrors region bounds and marker mathematically, number slot is independent',()=>{
    const a=standard(),b=standard(true);
    for(const key of ['leading','rail','value','trailing']){assert.equal(a[key].width,b[key].width);near(a[key].x+b[key].x+a[key].width,368);}
    for(const p of [0,.01,.61,.99,1])near(markerAt(a,p)+markerAt(b,p),368);
});
test('relative drag keeps origin, signed movement mirrors, clamps; no initial jump',()=>{
    for(const rtl of [false,true]){const g=standard(rtl),start=.61;
      near(dragPosition(g,start,0),start);
      near(dragPosition(g,start,(rtl?-1:1)*g.travel*.12),.73);
      near(dragPosition(g,start,(rtl?1:-1)*g.travel*5),0);
      near(dragPosition(g,start,(rtl?-1:1)*g.travel*5),1);}
});
test('0% no fill, 100% whole inner rail, 1/61/99 marker stays within independent rail',()=>{
    const g=standard();assert.equal(fillAt(g,0),0);assert.equal(fillAt(g,1),224);
    for(const p of [.01,.61,.99])near(g.rail.x+fillAt(g,p),markerAt(g,p));
    for(const p of [0,.01,.61,.99,1]){const x=markerAt(g,p);
      assert.ok(x-regulatorMetrics.focusWidth/2>=g.rail.x&&x+regulatorMetrics.focusWidth/2<=g.rail.x+g.rail.width);}
});
test('pending asked/confirmed band works in both directions and in RTL, unknown state shows no invented level',()=>{
    for(const rtl of [false,true])for(const [asked,real] of [[.7,.4],[.4,.7],[.61,.61]]){
        const g=standard(rtl),f=fillGeometry(g,asked,real,true);
        near(f.solid,Math.min(fillAt(g,asked),fillAt(g,real)));
        near(f.solid+f.band,Math.max(fillAt(g,asked),fillAt(g,real)));
        assert.ok(f.solidX>=0&&f.bandX>=0&&f.solidX+f.solid<=g.rail.width&&f.bandX+f.band<=g.rail.width);
    }
    const g=standard();assert.equal(fillGeometry(g,.8,.2,false).band,0);
    const unknown=fillGeometry(g,.8,.2,true,false);assert.equal(unknown.solid,0);assert.equal(unknown.band,0);
});
test('stable percentage slot reserves measured 100% width, longer locale text expands rather than overlaps',()=>{
    const a=standard(false,{valueInkWidth:27}),b=standard(false,{valueInkWidth:28});
    assert.equal(a.value.width,b.value.width);
    const long=standard(false,{valueInkWidth:74});assert.equal(long.value.width,88);
    assert.equal(long.rail.x+long.rail.width,long.value.x);assert.equal(long.value.x+long.value.width,long.trailing.x);
});
test('narrow host falls back instead of compressing action targets, unapproved compact layout not asserted',()=>{
    const g=standard(false,{width:223});assert.equal(g.usable,false);assert.equal(g.minWidth,224);
    assert.equal(g.leading.width,48);assert.equal(g.trailing.width,48);
    const tooSmall=standard(false,{width:80});assert.equal(tooSmall.usable,false);assert.equal(tooSmall.travel,0);
    assert.equal(dragPosition(tooSmall,.4,100),.4);
});
test('status labels never overlap visible marker; full status remains accessible',()=>{
    const g=standard();assert.equal(markerIntersectsLabel(g,.2,56,100),true);
    assert.equal(markerIntersectsLabel(g,1,56,100),false);
    assert.equal(markerIntersectsLabel(g,.2,56,0),false);
});
test('keyboard focus persists when muted/error/brightness labels obscure marker; no cue on mouse, disabled or ordinary marker',()=>{
    for (const rtl of [false,true]) for (const trailing of [0,48]) {
        const g=standard(rtl,{trailing});
        const markerVisible=!markerIntersectsLabel(g,.5,g.rail.x+8,g.rail.width-16);
        assert.equal(markerVisible,false);
        const cue=regulatorFocusCue(g,{keyboardFocus:true,markerVisible});
        assert.equal(cue.visible,true);
        assert.equal(cue.width,14);assert.equal(cue.height,3);
        assert.ok(cue.x>=g.rail.x&&cue.x+cue.width<=g.rail.x+g.rail.width);
        assert.ok(cue.y>=g.railY+g.railHeight&&cue.y+cue.height<g.height);
        assert.equal(regulatorFocusCue(g,{keyboardFocus:true,markerVisible:true}).visible,false);
        assert.equal(regulatorFocusCue(g,{keyboardFocus:false,markerVisible:false}).visible,false);
        assert.equal(regulatorFocusCue(g,{keyboardFocus:true,enabled:false,markerVisible:false}).visible,false);
    }
});
test('actual opt-in wiring preserves real device actions, state ownership and legacy defaults',()=>{
    const read=n=>readFileSync(new URL('../../quickshell/'+n,import.meta.url),'utf8');
    const s=read('components/PentadScrubber.qml'),a=read('features/system/AudioLevelSlider.qml'),b=read('features/system/BrightnessControls.qml');
    assert.match(s,/property bool boundedRegulator: false/);
    assert.match(s,/keyboardFocus: root\.visualFocus, enabled: root\.enabled, markerVisible: valueMarker\.visible/);
    assert.match(s,/Regulator\.positionAt\(regulatorLayout, x\)/);
    assert.match(s,/Regulator\.dragPosition\(originLayout, originPosition, delta\)/);
    assert.match(s,/if \(root\.regulatorActive\) root\.forceActiveFocus/);
    assert.match(s,/root\.regulatorActive && root\.mirrored/);
    assert.match(a,/boundedRegulator: row\.owner\.boundedRegulatorPreview/);
    assert.match(a,/onPressed: row\.owner\.requestMute\(row\.kind\)/);
    assert.match(a,/onPressed: row\.owner\.detailsRequested\("audio-" \+ row\.kind\)/);
    assert.match(a,/wheelStepSize: 0\.02/);
    assert.match(a,/confirmedValue: row\.device \? row\.device\.volume : NaN/);
    assert.match(read('features/system/AudioControls.qml'),/property bool boundedRegulatorPreview: false/);
    assert.match(b,/property bool boundedRegulatorPreview: false/);
    assert.match(b,/boundedRegulator: root\.boundedRegulatorPreview/);
    assert.match(b,/from: 0\.01/);assert.match(b,/wheelStepSize: 0\.05/);
    assert.match(b,/onMoved: function\(next\) \{ root\.requestBrightness\(next\) \}/);
});

// Tokenizing the approved quarter-mark ink preserves the exact reviewed ratio.
test('regulator tick uses a named semantic metric with unchanged opacity',()=>{
    const source=readFileSync(new URL('../../quickshell/components/PentadScrubber.qml',import.meta.url),'utf8');
    assert.equal(regulatorMetrics.tickOpacity,0.6);
    assert.match(source,/Qt\.alpha\(Theme\.tokens\.textMuted, face\.m\.tickOpacity\)/);
});
