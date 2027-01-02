// B1.1 bounded horizontal regulator geometry. Pure logical dp, one lane for visual and input.
// Legacy scrubbers opt in explicitly; vertical sliders and labelled application mixers are separate.
const finite = n => typeof n === 'number' && Number.isFinite(n);
const clamp = (n, low, high) => Math.max(low, Math.min(high, finite(n) ? n : low));
const nonnegative = n => finite(n) ? Math.max(0, n) : 0;
export const regulatorMetrics = Object.freeze({
  height: 48, action: 48, railInset: 7, markerInset: 3, minRail: 80,
  valueMin: 48, valueLeadingPadding: 4, valueTrailingPadding: 10, valueSize: 13, valueWeight: 450,
  markerWidth: 2.5, markerHeight: 16, focusWidth: 4, focusHeight: 18,
  tickWidth: 1, tickHeight: 6, tickOpacity: 0.6, focusCueWidth: 14, focusCueHeight: 3, focusCueBottom: 2,
});
export function regulatorLayout({width, height=48, leading=48, trailing=48, valueInkWidth=0, rtl=false}) {
  const w=nonnegative(width),h=nonnegative(height);
  const a=nonnegative(leading),z=nonnegative(trailing);
  const valueWidth=Math.max(regulatorMetrics.valueMin,Math.ceil(nonnegative(valueInkWidth))+regulatorMetrics.valueLeadingPadding+regulatorMetrics.valueTrailingPadding);
  const railWidth=Math.max(0,w-a-z-valueWidth);
  const usable=w>=a+z+valueWidth+regulatorMetrics.minRail && h>=32;
  // Do not collapse action hit areas or overlap numeric glyphs on narrow hosts.
  // Caller keeps the legacy control until a narrower layout has been approved.
  const rect=(x,width)=>({x:rtl?w-x-width:x,width});
  const rail=rect(a,railWidth),value=rect(a+railWidth,valueWidth);
  const inset=Math.min(regulatorMetrics.markerInset,railWidth/2);
  return {width:w,height:h,rtl:rtl===true,usable,minWidth:a+z+valueWidth+regulatorMetrics.minRail,
    leading:rect(0,a),rail,value,trailing:rect(w-z,z),
    railY:regulatorMetrics.railInset,railHeight:Math.max(0,h-2*regulatorMetrics.railInset),
    markerInset:inset,travel:Math.max(0,railWidth-2*inset)};
}
export function markerAt(g,position) {
  const p=clamp(position,0,1),offset=g.markerInset+g.travel*p;
  return g.rail.x+(g.rtl?g.rail.width-offset:offset);
}
export function positionAt(g,x) {
  if(g.travel<=0)return 0;
  const offset=g.rtl?g.rail.x+g.rail.width-x:x-g.rail.x;
  return clamp((offset-g.markerInset)/g.travel,0,1);
}
export function dragPosition(g,originPosition,delta) {
  if(g.travel<=0)return clamp(originPosition,0,1);
  return clamp(originPosition+(g.rtl?-delta:delta)/g.travel,0,1);
}
export function fillAt(g,position) {
  const p=clamp(position,0,1);
  if(p===0)return 0;
  if(p===1)return g.rail.width;
  return g.markerInset+g.travel*p;
}
export function fillGeometry(g,requested,confirmed,showsReal,known=true) {
  const wish=known?fillAt(g,requested):0;
  const real=known&&showsReal?fillAt(g,confirmed):wish;
  const solid=Math.min(wish,real),band=Math.max(wish,real)-solid;
  const anchor=g.rtl?g.rail.width-solid:0;
  const bandX=g.rtl?g.rail.width-solid-band:solid;
  return {solid,band,solidX:anchor,bandX,requested:wish,confirmed:real};
}
export function markerIntersectsLabel(g,position,labelX,labelWidth,markerWidth=regulatorMetrics.focusWidth) {
  if(!finite(labelX)||!finite(labelWidth)||labelWidth<=0)return false;
  const x=markerAt(g,position),pad=markerWidth/2+2;
  return x+pad>labelX&&x-pad<labelX+labelWidth;
}

// A keyboard-only secondary cue is independent of the marker's ink/label intersection.
// This short bar occupies the lower gutter, outside the label, fill and action hit targets.
export function regulatorFocusCue(g, {keyboardFocus=false, enabled=true, markerVisible=true}={}) {
  const m=regulatorMetrics;
  return {visible:g.usable && keyboardFocus && enabled && !markerVisible,
    x:g.rail.x+(g.rail.width-m.focusCueWidth)/2, y:g.height-m.focusCueBottom-m.focusCueHeight,
    width:m.focusCueWidth,height:m.focusCueHeight};
}
