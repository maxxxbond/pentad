import test from "node:test";
import assert from "node:assert/strict";
import {resolveTheme} from "../../quickshell/logic/theme.mjs";
import {snapshotPalette,publishPlan,rollbackPlan} from "../../quickshell/logic/greeter-appearance.mjs";
const theme=(appearance,accent="#869677")=>resolveTheme({appearance,accent,fontFamily:"Geist",reducedMotion:false});
function luminance(s){
    return [1,3,5].map(i=>parseInt(s.slice(i,i+2),16)/255)
        .map(v=>v<=.04045?v/12.92:((v+.055)/1.055)**2.4).reduce((n,v,i)=>n+v*[.2126,.7152,.0722][i],0);
}
function ratio(a,b){const x=luminance(a),y=luminance(b);return (Math.max(x,y)+.05)/(Math.min(x,y)+.05);}
test("snapshot keeps active surface, card and accent and meets helper readability policy",()=>{
    for(const mode of ["light","dark"])for(const accent of ["#869677","#ff0080","#ffffff","#111111","#225599","#ea9011"]){
        const original=theme(mode,accent),p=snapshotPalette(original);
        assert.ok(p);
        assert.equal(p.surface,original.surface);assert.equal(p.card,original.surfaceRaised);assert.equal(p.accent,original.accent);
        for(const [a,b] of [["ink","surface"],["ink","card"],["muted","card"],["accentInk","accent"],["error","card"]])
            assert.ok(ratio(p[a],p[b])>=4.5,[mode,accent,a,b].join(" "));
    }
});
test("reject malformed palette or path; freeze exact executable and attested input",()=>{
    assert.equal(snapshotPalette({}),null);
    const t=theme("dark");
    assert.equal(publishPlan(t,"relative","crop","24h"),null);
    assert.equal(publishPlan(t,"/tmp/image\n.png","crop","24h"),null);
    assert.equal(publishPlan(t,"/tmp/image.png","bad","24h"),null);
    const plan=publishPlan(t,"/tmp/a ; $(echo x).png","crop","12h");
    assert.equal(plan.argv[0],"/usr/bin/pentad-greeter-sync");
    assert.deepEqual(plan.argv.slice(-5),["--wallpaper","/tmp/a ; $(echo x).png","--fill","crop","--no-clock-24h"]);
    assert.ok(Object.isFrozen(plan.argv));
    assert.deepEqual(rollbackPlan().argv,["/usr/bin/pentad-greeter-sync","rollback","--yes"]);
});
