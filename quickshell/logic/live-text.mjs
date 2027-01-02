// Text recognised on a capture that can be selected like text in a document. Words come from
// the worker's `image.ocr` with `words` (boxes in the pixels of the area that was read) and are
// kept in reading order; `line` groups the words of one line. Positions here are in the frozen
// frame's pixels, the same space as the editor's crop and annotations.
export const MAX_WORDS = 5000;

const isObject = value => value !== null && typeof value === 'object' && !Array.isArray(value);
const finite = value => typeof value === 'number' && Number.isFinite(value);

// Prefer keeping the crop unobscured. On short outputs, keep the card inside the view and away
// from the draggable action bar when possible, even when the crop touches an output edge.
export function statusCardPosition(view, area, card, avoid, inset) {
  if (!area) return { x: 0, y: 0 };
  const maxX = Math.max(inset, view.width - card.width - inset);
  const maxY = Math.max(inset, view.height - card.height - inset);
  const clamp = (value, max) => Math.max(inset, Math.min(max, value));
  const x = clamp(area.x + (area.width - card.width) / 2, maxX);
  const below = area.y + area.height + inset;
  const above = area.y - card.height - inset;
  const inside = clamp(area.y + inset, maxY);
  const afterBar = avoid ? avoid.y + avoid.height + inset : below;
  const beforeBar = avoid ? avoid.y - card.height - inset : above;
  const outside = [below, Math.max(below, afterBar), above, Math.min(above, beforeBar)]
    .filter(y => y >= inset && y <= maxY);
  if (!avoid) return { x, y: outside[0] ?? inside };
  const fallbacks = [inside, clamp(afterBar, maxY), clamp(beforeBar, maxY)];
  function overlap(px, py) {
    return Math.max(0, Math.min(px + card.width, avoid.x + avoid.width) - Math.max(px, avoid.x))
      * Math.max(0, Math.min(py + card.height, avoid.y + avoid.height) - Math.max(py, avoid.y));
  }
  // Only try shifting left/right after the crop-aligned position. If the entire viewport is
  // crowded, keep the least overlap rather than pushing the Retry button beyond its bounds.
  let best = { x, y: outside[0] ?? inside };
  let score = overlap(best.x, best.y);
  for (const positions of [outside, fallbacks]) {
    for (const px of [x, inset, maxX]) for (const py of positions) {
      const covering = overlap(px, py);
      if (covering === 0) return { x: px, y: py };
      if (covering < score) { best = { x: px, y: py }; score = covering; }
    }
  }
  return best;
}

// The worker's words moved into the frame: `area` is where the read crop sits ({x, y}), `scale`
// how much the crop was enlarged before reading. Each word gets `index` and `row` (its line's
// number); unusable entries are dropped.
export function placeWords(words, area, scale) {
  const list = Array.isArray(words) ? words : [];
  const factor = finite(scale) && scale > 0 ? scale : 1;
  const ox = isObject(area) && finite(area.x) ? area.x : 0;
  const oy = isObject(area) && finite(area.y) ? area.y : 0;
  const placed = [];
  let row = -1;
  let line = null;
  for (const word of list) {
    if (placed.length >= MAX_WORDS) break;
    if (!isObject(word) || typeof word.text !== 'string' || !word.text.trim()
        || !finite(word.x) || !finite(word.y) || !(word.width > 0) || !(word.height > 0)) continue;
    const key = String(word.line);
    if (key !== line) {
      row += 1;
      line = key;
    }
    placed.push({ index: placed.length, row, text: word.text.trim(),
      x: ox + word.x / factor, y: oy + word.y / factor, width: word.width / factor, height: word.height / factor });
  }
  return placed;
}

function union(boxes) {
  let x = Infinity, y = Infinity, right = -Infinity, bottom = -Infinity;
  for (const box of boxes) {
    x = Math.min(x, box.x);
    y = Math.min(y, box.y);
    right = Math.max(right, box.x + box.width);
    bottom = Math.max(bottom, box.y + box.height);
  }
  return { x, y, width: right - x, height: bottom - y };
}

function rows(words) {
  const grouped = [];
  for (const word of words) {
    if (!grouped.length || grouped[grouped.length - 1][0].row !== word.row) grouped.push([]);
    grouped[grouped.length - 1].push(word);
  }
  return grouped;
}

// The per-snapshot line geometry also indexes word hit testing. Keep only offsets and
// bounds, not a second copy of recognised text. Contiguous groups preserve reading order.
export function indexLines(words) {
  const list = Array.isArray(words) ? words : [];
  const lines = [];
  let start = 0;
  for (const line of rows(list)) {
    const end = start + line.length;
    lines.push({ box: Object.assign(union(line), { row: line[0].row }), start, end });
    start = end;
  }
  return lines;
}

// One box per line around its words.
export function lineBoxes(words, lines = indexLines(words)) {
  return lines.map(line => line.box);
}

// The word a point falls on, or the nearest one: on the line the point is level with (else the
// nearest line), the word under it or the nearest along the line. -1 when there are no words.
export function wordAt(words, point, lines = null) {
  const list = Array.isArray(words) ? words : [];
  if (!list.length || !isObject(point) || !finite(point.x) || !finite(point.y)) return -1;
  let best = null;
  let bestDistance = Infinity;
  for (const line of lines || indexLines(list)) {
    const box = line.box;
    const distance = point.y < box.y ? box.y - point.y : point.y > box.y + box.height ? point.y - box.y - box.height : 0;
    if (distance < bestDistance) {
      best = line;
      bestDistance = distance;
    }
  }
  let chosen = list[best.start];
  let chosenDistance = Infinity;
  for (let i = best.start; i < best.end; i++) {
    const word = list[i];
    const distance = point.x < word.x ? word.x - point.x : point.x > word.x + word.width ? point.x - word.x - word.width : 0;
    if (distance < chosenDistance) {
      chosen = word;
      chosenDistance = distance;
    }
  }
  return chosen.index;
}

// The words from one point to another in reading order, whichever way the drag went.
export function selectRange(words, from, to, lines = indexLines(words)) {
  const a = wordAt(words, from, lines);
  const b = wordAt(words, to, lines);
  if (a < 0 || b < 0) return null;
  return { start: Math.min(a, b), end: Math.max(a, b) };
}

// A pointer can move without changing the selected word endpoints.
export function sameRange(a, b) {
  return (!a && !b) || (!!a && !!b && a.start === b.start && a.end === b.end);
}

export function allRange(words) {
  return Array.isArray(words) && words.length ? { start: 0, end: words.length - 1 } : null;
}

function selected(words, range) {
  const list = Array.isArray(words) ? words : [];
  if (!isObject(range) || !Number.isInteger(range.start) || !Number.isInteger(range.end)) return [];
  return list.slice(Math.max(0, range.start), Math.max(0, range.end + 1));
}

// The selected words as text: spaces within a line, a line break between lines.
export function selectionText(words, range) {
  return rows(selected(words, range)).map(line => line.map(word => word.text).join(' ')).join('\n');
}

// One box per selected line, for drawing the selection. Whole selected lines
// already have exact geometry in the snapshot index; only partial lines need
// their individual word boxes unioned.
export function selectionBoxes(words, range, lines = null) {
  if (!lines) return rows(selected(words, range)).map(line => union(line));
  const list = Array.isArray(words) ? words : [];
  if (!isObject(range) || !Number.isInteger(range.start) || !Number.isInteger(range.end)) return [];
  const start = Math.max(0, range.start), end = Math.min(list.length, Math.max(0, range.end + 1));
  if (end <= start) return [];
  const boxes = [];
  for (const line of lines) {
    if (line.end <= start) continue;
    if (line.start >= end) break;
    if (start <= line.start && end >= line.end) {
      const box = line.box;
      boxes.push({ x: box.x, y: box.y, width: box.width, height: box.height });
    } else {
      boxes.push(union(list.slice(Math.max(start, line.start), Math.min(end, line.end))));
    }
  }
  return boxes;
}

// Boxes to cover the selected words with redactions, `pad` pixels larger on every side and kept
// inside `bounds` ({x, y, width, height}) when given.
export function redactionBoxes(words, range, pad, bounds) {
  const grow = finite(pad) && pad > 0 ? pad : 0;
  return selectionBoxes(words, range).map(box => {
    let x = box.x - grow;
    let y = box.y - grow;
    let right = box.x + box.width + grow;
    let bottom = box.y + box.height + grow;
    if (isObject(bounds) && finite(bounds.x) && finite(bounds.y) && bounds.width > 0 && bounds.height > 0) {
      x = Math.max(bounds.x, x);
      y = Math.max(bounds.y, y);
      right = Math.min(bounds.x + bounds.width, right);
      bottom = Math.min(bounds.y + bounds.height, bottom);
    }
    return { x: Math.round(x), y: Math.round(y), width: Math.round(right - x), height: Math.round(bottom - y) };
  }).filter(box => box.width > 0 && box.height > 0);
}
