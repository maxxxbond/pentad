// Display-oriented source pixels, never preview/widget pixels. The worker independently
// checks the final rectangle and source stamp before publishing a new file.
export const MAX_EDGE = 32768;
export const presets = ['3840', '2560', '1920', '1280', '640', '50%'];
const clamp = (n, low, high) => Math.min(high, Math.max(low, n));
export function pixels(value, low = 1, high = MAX_EDGE) {
  return /^[0-9]{1,7}$/.test(String(value ?? '')) && Number(value) >= low && Number(value) <= high;
}
export function geometryProblem(id, o = {}) {
  if (id === 'image.resize') {
    const mode = o.mode || 'side';
    if (mode === 'side') return o.size === '50%' || pixels(o.size ?? '1920') ? '' : 'Enter a size from 1 to 32768 px';
    return ['fit', 'fill'].includes(mode) && pixels(o.width) && pixels(o.height) ? '' : 'Enter valid width and height';
  }
  if (id === 'image.crop') {
    if (!o.sourceStamp || !pixels(o.x, 0, 1000000) || !pixels(o.y, 0, 1000000)
      || !pixels(o.cropWidth, 1, 1000000) || !pixels(o.cropHeight, 1, 1000000)) return 'Choose a crop area';
    if (o.outputSize && !pixels(o.outputSize)) return 'Enter a size from 1 to 32768 px';
  }
  return '';
}
export function outputSize(id, o, iw, ih) {
  if (!iw || !ih || geometryProblem(id, o)) return null;
  let scale = 1;
  if (id === 'image.crop') {
    iw = Number(o.cropWidth); ih = Number(o.cropHeight);
    scale = o.outputSize ? Math.min(1, Number(o.outputSize) / Math.max(iw, ih)) : 1;
  } else if (o.mode === 'fill') {
    // Limit both the requested box and its crop to the pixels actually present (same as worker).
    const w = Number(o.width), h = Number(o.height);
    const cw = Math.min(iw, Math.max(1, Math.round(ih * w / h))), ch = Math.min(ih, Math.max(1, Math.round(iw * h / w)));
    scale = Math.min(1, cw / w, ch / h); iw = w; ih = h;
  } else if (o.mode === 'fit') scale = Math.min(1, Number(o.width) / iw, Number(o.height) / ih);
  else scale = o.size === '50%' ? .5 : Math.min(1, Number(o.size ?? '1920') / Math.max(iw, ih));
  return [Math.max(1, Math.round(iw * scale)), Math.max(1, Math.round(ih * scale))];
}

function inside(x, y, w, h, iw, ih) {
  w = clamp(Math.round(w), 1, iw); h = clamp(Math.round(h), 1, ih);
  return {x: clamp(Math.round(x), 0, iw - w), y: clamp(Math.round(y), 0, ih - h), w, h};
}
export function centered(iw, ih, ratio = 0, fraction = 1) {
  let w = iw * fraction, h = ih * fraction;
  if (ratio > 0) { w = Math.min(w, h * ratio); h = w / ratio; }
  return inside((iw-w)/2, (ih-h)/2, w, h, iw, ih);
}
export function move(rect, dx, dy, iw, ih) {
  return inside(rect.x + dx, rect.y + dy, rect.w, rect.h, iw, ih);
}
export function corner(rect, kind, px, py, iw, ih, ratio = 0) {
  const east = kind.includes('e'), south = kind.includes('s');
  const ax = east ? rect.x : rect.x + rect.w, ay = south ? rect.y : rect.y + rect.h;
  const maxW = east ? iw - ax : ax, maxH = south ? ih - ay : ay;
  let w = clamp(east ? px - ax : ax - px, 1, maxW), h = clamp(south ? py - ay : ay - py, 1, maxH);
  if (ratio > 0) {
    // Project the pointer onto the permitted diagonal; the opposite corner remains anchored.
    w = Math.min(maxW, maxH * ratio, Math.max(1, (w + h / ratio) / (1 + 1 / (ratio * ratio))));
    h = w / ratio;
  }
  w = Math.max(1, Math.round(w)); h = Math.max(1, Math.round(h));
  return inside(east ? ax : ax - w, south ? ay : ay - h, w, h, iw, ih);
}
export function dimensions(rect, axis, n, iw, ih, ratio = 0) {
  let w = axis === 'w' ? n : rect.w, h = axis === 'h' ? n : rect.h;
  if (ratio > 0) { w = Math.min(iw, ih * ratio, axis === 'w' ? w : h * ratio); h = w / ratio; }
  return inside(rect.x, rect.y, w, h, iw, ih);
}
export function optionsForRect(rect, stamp) {
  return {x: String(rect.x), y: String(rect.y), cropWidth: String(rect.w), cropHeight: String(rect.h), sourceStamp: stamp};
}
