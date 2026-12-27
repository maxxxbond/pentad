// Desktop-side mapping for the separately installed Greeter. This never grants privilege:
// a fixed client must pass ordinary interactive administrator authentication itself.
const client = "/usr/bin/pentad-greeter-sync";
const hex = /^#[0-9a-f]{6}$/i;
const rgb = value => [1,3,5].map(i => parseInt(value.slice(i,i+2),16));
function luminance(value) {
    return rgb(value).map(v => v/255).map(v => v<=.04045 ? v/12.92 : ((v+.055)/1.055)**2.4)
        .reduce((n,v,i)=>n+v*[.2126,.7152,.0722][i],0);
}
function ratio(a,b) { const x=luminance(a), y=luminance(b); return (Math.max(x,y)+.05)/(Math.min(x,y)+.05); }
function readable(value, backgrounds) { return backgrounds.every(bg=>ratio(value,bg)>=4.5); }
function legible(value, backgrounds, fallback) {
    if(readable(value,backgrounds)) return value;
    const a=rgb(value),b=rgb(fallback);
    for(let n=1;n<=20;n++) {
        const c="#"+a.map((v,i)=>Math.round(v+(b[i]-v)*n/20).toString(16).padStart(2,"0")).join("");
        if(readable(c,backgrounds))return c;
    }
    return null;
}
export function snapshotPalette(tokens) {
    if(!tokens) return null;
    const required=["surface","surfaceRaised","text","textMuted","accent","onAccent","error"];
    if(!required.every(k=>typeof tokens[k]==="string"&&hex.test(tokens[k]))) return null;
    const surface=tokens.surface, card=tokens.surfaceRaised;
    const ink=legible(tokens.text,[surface,card],"#000000")||legible(tokens.text,[surface,card],"#ffffff");
    if(!ink)return null;
    const muted=legible(tokens.textMuted,[card],ink), error=legible(tokens.error,[card],ink);
    const accentInk=legible(tokens.onAccent,[tokens.accent],"#000000")||legible(tokens.onAccent,[tokens.accent],"#ffffff");
    return muted&&error&&accentInk ? {surface,card,ink,muted,accent:tokens.accent,accentInk,error} : null;
}
export function publishPlan(tokens,path,fill,timeFormat) {
    const palette=snapshotPalette(tokens);
    if(!palette || typeof path!=="string"||!path.startsWith("/")||/[\0\r\n]/.test(path)||!["crop","fit","stretch","center","tile"].includes(fill))return null;
    return Object.freeze({label:path.split("/").pop(),argv:Object.freeze([client,"publish","--yes","--palette-json",JSON.stringify(palette),"--wallpaper",path,"--fill",fill,
        timeFormat==="12h"?"--no-clock-24h":"--clock-24h"])});
}
export function rollbackPlan() {
    return Object.freeze({label:"",argv:Object.freeze([client,"rollback","--yes"])});
}
