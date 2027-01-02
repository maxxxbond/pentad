// Pentad Ring owns this Qt-free interaction module. GPL-3.0-only.
// Version 1: geometry, selection and keyboard traversal. Hosts supply readiness
// for their own action types and compositor capabilities; no execution occurs here.

// Eight compass places, clockwise from the top. A place keeps its direction when its neighbours
// are empty, so the hand can learn where an action lives.
export const SLOTS = 8;
// A group opens as a second ring outside its piece; five pieces fit beside it without crowding.
export const MAX_GROUP = 5;
// Radii in pixels at scale 1. `dead` is the calm middle where nothing is chosen.
export const GEOMETRY = Object.freeze({
  inner: 40, outer: 112, subInner: 120, subOuter: 176, gap: 4, round: 5, dead: 28,
  iconRadius: 76, subIconRadius: 148, labelGap: 18, lift: 4,
  subStep: 25 * Math.PI / 180,
});

// Keyboard traversal follows runnable pieces, without moving the user's fixed
// compass slots. Groups with no available children are not keyboard destinations.
function keyboardReady(item, ready) {
  return !!item && (item.kind === 'group'
    ? item.items.some(child => ready(child))
    : ready(item));
}

function keyboardIndex(items, current, by, ready) {
  const count = items.length;
  if (!count) return -1;
  const direction = by < 0 ? -1 : 1;
  const start = current >= 0 && current < count ? current : (direction > 0 ? -1 : 0);
  for (let offset = 1; offset <= count; offset++) {
    const index = (start + direction * offset + count) % count;
    if (keyboardReady(items[index], ready)) return index;
  }
  return -1;
}

export function keyboardStep(choice, slots, by, ready) {
  const group = slots[choice.group];
  if (choice.sub >= 0 && group && group.kind === 'group') {
    const sub = keyboardIndex(group.items, choice.sub, by, ready);
    if (sub >= 0) return { slot: choice.group, sub, group: choice.group };
  }
  const slot = keyboardIndex(slots, choice.slot, by, ready);
  return slot < 0 ? { slot: -1, sub: -1, group: -1 }
    : { slot, sub: -1, group: slots[slot].kind === 'group' ? slot : -1 };
}

export function keyboardEnterGroup(choice, slots, ready) {
  const group = slots[choice.group];
  if (choice.sub >= 0 || !group || group.kind !== 'group') return choice;
  const sub = keyboardIndex(group.items, -1, 1, ready);
  return sub < 0 ? choice : { slot: choice.group, sub, group: choice.group };
}

export function keyboardBack(choice, slots) {
  const group = slots[choice.group];
  if (choice.sub < 0) return choice;
  return group && group.kind === 'group'
    ? { slot: choice.group, sub: -1, group: choice.group }
    : { slot: -1, sub: -1, group: -1 };
}

// ---- geometry ----

export function slotAngle(index) {
  return -Math.PI / 2 + index * 2 * Math.PI / SLOTS;
}

// The direction of piece `index` of a group of `count` at place `slot`: fanned around the group's own.
export function subAngle(slot, index, count) {
  return slotAngle(slot) + (index - (count - 1) / 2) * GEOMETRY.subStep;
}

function point(radius, angle) {
  return (radius * Math.cos(angle)).toFixed(2) + ' ' + (radius * Math.sin(angle)).toFixed(2);
}

// The outline of a ring piece between two directions and two radii, as an SVG path around (0, 0).
// Neighbours keep a straight gap of `gap` pixels between them. The outline is drawn `round` pixels
// inside the piece; a round-joined stroke of twice that width gives the piece its rounded corners.
export function piecePath(from, to, inner, outer, gap, round) {
  const half = gap / 2 + round;
  const ri = inner + round;
  const ro = outer - round;
  const di = Math.asin(Math.min(1, half / ri));
  const d = Math.asin(Math.min(1, half / ro));
  return 'M ' + point(ri, from + di) + ' L ' + point(ro, from + d)
    + ' A ' + ro + ' ' + ro + ' 0 0 1 ' + point(ro, to - d)
    + ' L ' + point(ri, to - di) + ' A ' + ri + ' ' + ri + ' 0 0 0 ' + point(ri, from + di) + ' Z';
}

export function slotPath(index) {
  const half = Math.PI / SLOTS;
  const angle = slotAngle(index);
  return piecePath(angle - half, angle + half, GEOMETRY.inner, GEOMETRY.outer, GEOMETRY.gap, GEOMETRY.round);
}

export function subPath(slot, index, count) {
  const angle = subAngle(slot, index, count);
  const half = GEOMETRY.subStep / 2;
  return piecePath(angle - half, angle + half, GEOMETRY.subInner, GEOMETRY.subOuter, GEOMETRY.gap, GEOMETRY.round);
}

// The lit rim of the chosen piece: an arc just inside its outer edge.
export function rimPath(angle, halfSpan, radius) {
  const from = angle - halfSpan;
  const to = angle + halfSpan;
  return 'M ' + point(radius, from) + ' A ' + radius + ' ' + radius + ' 0 0 1 ' + point(radius, to);
}

function angleBetween(a, b) {
  let diff = (a - b) % (2 * Math.PI);
  if (diff > Math.PI) diff -= 2 * Math.PI;
  if (diff < -Math.PI) diff += 2 * Math.PI;
  return diff;
}

// The piece of a group under direction `angle`, or -1 outside its fan.
function subAt(angle, slot, count) {
  if (count <= 0) return -1;
  const offset = angleBetween(angle, slotAngle(slot)) / GEOMETRY.subStep + (count - 1) / 2;
  const index = Math.round(offset);
  // Half a piece of forgiveness past either end of the fan.
  if (offset < -1 || offset > count) return -1;
  return Math.max(0, Math.min(count - 1, index));
}

function slotForAngle(angle) {
  const step = 2 * Math.PI / SLOTS;
  return ((Math.round((angle + Math.PI / 2) / step) % SLOTS) + SLOTS) % SLOTS;
}

// A place direction, filled or not, for an editor that uses the same geometry.
export function placeAt(dx, dy) {
  if (Math.sqrt(dx * dx + dy * dy) < GEOMETRY.dead) return -1;
  return slotForAngle(Math.atan2(dy, dx));
}

// What the pointer at (dx, dy) from the centre chooses: { slot, sub, group }.
//   slot   the place pointed at, or -1 in the calm middle and over an empty place
//   group  the place whose group is open (its second ring shows), or -1
//   sub    the piece of that group pointed at, or -1
// Only the direction picks a place; the distance matters twice: the middle chooses nothing, and
// past the first ring an open group keeps the pointer, so its fan can be wider than its own place.
// `openGroup` is the group that was open before this move.
export function pick(dx, dy, slots, openGroup) {
  const none = { slot: -1, sub: -1, group: -1 };
  const distance = Math.sqrt(dx * dx + dy * dy);
  if (distance < GEOMETRY.dead) return none;
  const angle = Math.atan2(dy, dx);
  const outside = distance >= GEOMETRY.subInner - GEOMETRY.gap;
  if (outside && openGroup >= 0 && slots[openGroup] && slots[openGroup].kind === 'group')
    return { slot: openGroup, sub: subAt(angle, openGroup, slots[openGroup].items.length), group: openGroup };
  const slot = slotForAngle(angle);
  const item = slots[slot];
  if (!item) return none;
  if (item.kind !== 'group') return { slot: slot, sub: -1, group: -1 };
  return { slot: slot, sub: outside ? subAt(angle, slot, item.items.length) : -1, group: slot };
}

// The piece a choice runs, or null: a group itself runs nothing.
export function chosen(choice, slots) {
  if (!choice || choice.slot < 0) return null;
  const item = slots[choice.slot];
  if (!item) return null;
  if (item.kind !== 'group') return item;
  return choice.sub >= 0 && choice.sub < item.items.length ? item.items[choice.sub] : null;
}

// Reduce the visual geometry only on constrained logical outputs. Leave the
// normal 1:1 menu and its muscle-memory directions unchanged.
export function geometryScaleFor(width, height) {
  if (!Number.isFinite(width) || !Number.isFinite(height) || width <= 0 || height <= 0) return 1;
  const diameter = 2 * GEOMETRY.subOuter;
  return Math.min(1, Math.max(1, width - 16) / diameter, Math.max(1, height - 16) / diameter);
}

// Where the ring's centre goes so the whole ring, with an open group, stays on a screen of
// `width` x `height`: the pointer's place, pulled in from the edges.
export function centreFor(x, y, width, height, scale = 1) {
  const margin = GEOMETRY.subOuter * scale + 8;
  const fit = function(value, size) {
    return size < margin * 2 ? size / 2 : Math.max(margin, Math.min(size - margin, value));
  };
  return { x: Math.round(fit(x, width)), y: Math.round(fit(y, height)) };
}

// Where the name of the chosen piece sits: beside it, away from the centre.
// `side` is 'left' | 'right' | 'above' | 'below' of the anchor point.
export function labelPlace(angle, outerRadius) {
  const radius = outerRadius + GEOMETRY.labelGap;
  const cos = Math.cos(angle);
  const sin = Math.sin(angle);
  const side = cos > 0.35 ? 'right' : cos < -0.35 ? 'left' : sin < 0 ? 'above' : 'below';
  return { x: radius * cos, y: radius * sin, side: side };
}



// Fit a one-line label to an actual viewport in the view's coordinates.
// Keep its original anchor when it fits; near an edge, prefer the closest
// visible placement outside the ring. On a constrained viewport the least
// obstructing placement wins. Neither host needs a separate layout algorithm.
export function labelLayout(centre, place, outerRadius, desiredWidth, desiredHeight, viewport) {
  const pad = 4;
  const maxWidth = 360;
  if (![viewport.x, viewport.y, viewport.width, viewport.height, desiredWidth, desiredHeight].every(Number.isFinite))
    return { x: 0, y: 0, width: 0, height: 0 };
  const minX = Math.ceil(viewport.x + pad), minY = Math.ceil(viewport.y + pad);
  const endX = Math.floor(viewport.x + viewport.width - pad), endY = Math.floor(viewport.y + viewport.height - pad);
  const width = Math.max(0, Math.min(Math.ceil(desiredWidth), maxWidth, endX - minX));
  const height = Math.max(0, Math.min(Math.ceil(desiredHeight), endY - minY));
  if (!width || !height) return { x: 0, y: 0, width: 0, height: 0 };

  const maxX = endX - width, maxY = endY - height;
  const clamp = (x, y) => ({
    x: Math.max(minX, Math.min(maxX, Math.round(x))),
    y: Math.max(minY, Math.min(maxY, Math.round(y)))
  });
  const cx = centre.x, cy = centre.y;
  const preferred = {
    x: Math.round(cx + place.x - (place.side === 'left' ? width : place.side === 'right' ? 0 : width / 2)),
    y: Math.round(cy + place.y - (place.side === 'above' ? height : place.side === 'below' ? 0 : height / 2))
  };
  const first = clamp(preferred.x, preferred.y);
  if (first.x === preferred.x && first.y === preferred.y)
    return { x: first.x, y: first.y, width, height };

  const distanceFromRing = pos => {
    const dx = Math.max(pos.x - cx, 0, cx - (pos.x + width));
    const dy = Math.max(pos.y - cy, 0, cy - (pos.y + height));
    return dx * dx + dy * dy;
  };
  const radius = outerRadius + GEOMETRY.labelGap;
  const safe = (outerRadius + pad) * (outerRadius + pad);
  const candidates = [
    first,
    clamp(cx + radius, cy + place.y - height / 2),
    clamp(cx - radius - width, cy + place.y - height / 2),
    clamp(cx + place.x - width / 2, cy - radius - height),
    clamp(cx + place.x - width / 2, cy + radius)
  ];
  let best = first, bestDistance = distanceFromRing(first), bestMove = Infinity;
  for (const candidate of candidates) {
    const distance = distanceFromRing(candidate);
    const dx = candidate.x - preferred.x, dy = candidate.y - preferred.y;
    const move = dx * dx + dy * dy;
    const clear = distance >= safe, bestClear = bestDistance >= safe;
    if ((clear && !bestClear) || (clear === bestClear && (clear ? move < bestMove : (distance > bestDistance || (distance === bestDistance && move < bestMove))))) {
      best = candidate;
      bestDistance = distance;
      bestMove = move;
    }
  }
  return { x: best.x, y: best.y, width, height };
}
