// Picture in picture: small live copies of windows on top of the desktop. A picture belongs to one
// window (its compositor address), sits on one output in logical pixels and keeps the window's
// proportions. Pure: services/PictureInPicture.qml keeps the list, features/pip/PipView.qml draws one.
export const MAX_PIPS = 4;
export const MIN_WIDTH = 160;
// The room kept to the output's edges and between pictures, and how near an edge a picture is
// pulled to it when it is let go.
export const MARGIN = 16;
export const SNAP = 28;
// A picture opens this wide, and grows to at most this part of its output.
const START_SHARE = 0.22;
const MAX_SHARE = 0.6;

const addressPattern = /^0x[0-9a-f]{1,16}$/;
const finite = value => typeof value === 'number' && Number.isFinite(value);
const listOf = value => Array.isArray(value) ? value : [];
const clamp = (value, low, high) => Math.min(Math.max(low, high), Math.max(low, value));

// Hyprland's IPC writes addresses with 0x, its objects without.
export function pipAddress(value) {
  const text = String(value === undefined || value === null ? '' : value).trim().toLowerCase();
  const full = text.startsWith('0x') ? text : '0x' + text;
  return addressPattern.test(full) ? full : '';
}

// Width over height; a window with no known size counts as 16:9, a very long one is held in bounds.
export function pipRatio(width, height) {
  return width > 0 && height > 0 ? clamp(width / height, 0.4, 4) : 16 / 9;
}

// `area`: the free part of the output, { x, y, width, height } without the bar.
function sizeFor(width, ratio, area) {
  const most = Math.min(area.width * MAX_SHARE, area.height * MAX_SHARE * ratio);
  const fitted = clamp(width, Math.min(MIN_WIDTH, most), most);
  return { width: Math.round(fitted), height: Math.round(fitted / ratio) };
}

// Whole inside the area, and flush with its margin when it is let go near an edge.
export function settle(pip, area) {
  if (!area || !(area.width > 0) || !(area.height > 0)) return pip;
  const along = (value, size, start, room) => {
    const low = start + MARGIN;
    const high = start + room - MARGIN - size;
    if (high <= low) return Math.round(start + (room - size) / 2);
    if (value < low + SNAP) return low;
    if (value > high - SNAP) return Math.round(high);
    return Math.round(value);
  };
  return Object.assign({}, pip, { x: along(pip.x, pip.width, area.x, area.width), y: along(pip.y, pip.height, area.y, area.height) });
}

// The first free place, from the bottom right corner up, then a column further left.
function freePlace(size, taken, area) {
  const hits = (x, y) => taken.some(item => x < item.x + item.width + MARGIN && item.x < x + size.width + MARGIN
    && y < item.y + item.height + MARGIN && item.y < y + size.height + MARGIN);
  const right = area.x + area.width - MARGIN - size.width;
  const bottom = area.y + area.height - MARGIN - size.height;
  for (let x = right; x >= area.x + MARGIN; x -= size.width + MARGIN) {
    for (let y = bottom; y >= area.y + MARGIN; y -= MARGIN) if (!hits(x, y)) return { x, y };
  }
  return { x: right, y: bottom };
}

export function findPip(pips, address) {
  const target = pipAddress(address);
  return target ? listOf(pips).find(item => item.address === target) || null : null;
}

// `window`: { address, output, width, height }. One picture per window; past MAX_PIPS the oldest
// goes. The same list comes back when nothing can be added.
export function openPip(pips, window, area) {
  const list = listOf(pips);
  const address = pipAddress(window && window.address);
  if (!address || !window.output || !area || !(area.width > 0) || !(area.height > 0) || findPip(list, address)) return list;
  const ratio = pipRatio(window.width, window.height);
  const kept = list.slice(-(MAX_PIPS - 1));
  // A tall window starts narrower, so that its picture covers about as much as a wide one.
  const size = sizeFor(area.width * START_SHARE * Math.min(1, Math.sqrt(ratio / (16 / 9))), ratio, area);
  const place = freePlace(size, kept.filter(item => item.output === window.output), area);
  return kept.concat([Object.assign({ address, output: String(window.output), ratio }, size,
    { x: Math.round(place.x), y: Math.round(place.y) })]);
}

export function closePip(pips, address) {
  const list = listOf(pips);
  const target = pipAddress(address);
  const next = list.filter(item => item.address !== target);
  return next.length === list.length ? list : next;
}

function change(pips, address, edit) {
  const list = listOf(pips);
  const found = findPip(list, address);
  if (!found) return list;
  const next = edit(found);
  if (Object.keys(next).every(key => next[key] === found[key])) return list;
  return list.map(item => item === found ? next : item);
}

export function movePip(pips, address, x, y, area) {
  if (!finite(x) || !finite(y)) return listOf(pips);
  return change(pips, address, item => settle(Object.assign({}, item, { x, y }), area));
}

// To a new width, keeping the point (ax, ay) of the picture, from 0 to 1 on each axis, where it is.
export function resizePip(pips, address, width, ax, ay, area) {
  if (!finite(width) || !area || !(area.width > 0) || !(area.height > 0)) return listOf(pips);
  const px = finite(ax) ? clamp(ax, 0, 1) : 0.5;
  const py = finite(ay) ? clamp(ay, 0, 1) : 0.5;
  return change(pips, address, item => {
    const size = sizeFor(width, item.ratio, area);
    return settle(Object.assign({}, item, size, { x: item.x + (item.width - size.width) * px,
      y: item.y + (item.height - size.height) * py }), area);
  });
}

// The window changed its shape: the picture takes the new proportions and keeps about its size.
export function reshapePip(pips, address, width, height, area) {
  if (!(width > 0) || !(height > 0) || !area) return listOf(pips);
  const ratio = pipRatio(width, height);
  return change(pips, address, item => {
    if (Math.abs(item.ratio - ratio) < 0.01) return item;
    const size = sizeFor(Math.sqrt(item.width * item.height * ratio), ratio, area);
    // The edges nearest to the output's own stay where they are.
    const right = item.x + item.width / 2 > area.x + area.width / 2;
    const low = item.y + item.height / 2 > area.y + area.height / 2;
    return settle(Object.assign({}, item, { ratio }, size, { x: right ? item.x + item.width - size.width : item.x,
      y: low ? item.y + item.height - size.height : item.y }), area);
  });
}

// Pictures of windows that closed go. `areas`: { <output>: area }; a picture whose output is gone
// moves to the first one there is.
export function reconcilePips(pips, addresses, areas) {
  const list = listOf(pips);
  const open = listOf(addresses).map(pipAddress);
  const names = Object.keys(areas || {});
  let changed = false;
  const next = [];
  for (const item of list) {
    if (open.indexOf(item.address) < 0) { changed = true; continue; }
    if (names.length && names.indexOf(item.output) < 0) {
      changed = true;
      const area = areas[names[0]];
      next.push(settle(Object.assign({}, item, { output: names[0] }, sizeFor(item.width, item.ratio, area)), area));
      continue;
    }
    next.push(item);
  }
  return changed ? next : list;
}

// Hyprland stops drawing a window on a hidden workspace, and its picture with it; this keeps the
// window drawing while it has a picture (`on`) and hands the choice back to the user's own rules
// after. Returns [lua, legacy], or null for a bad address.
export function keepDrawing(address, on) {
  const target = pipAddress(address);
  if (!target) return null;
  const value = on ? '1' : 'unset';
  return ['hl.dsp.window.set_prop({ prop = "render_unfocused", value = "' + value + '", window = "address:' + target + '" })',
    'setprop address:' + target + ' render_unfocused ' + value];
}
