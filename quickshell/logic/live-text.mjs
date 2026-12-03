// Text recognised on a capture that can be selected like text in a document. Words come from
// the worker's `image.ocr` with `words` (boxes in the pixels of the area that was read) and are
// kept in reading order; `line` groups the words of one line. Positions here are in the frozen
// frame's pixels, the same space as the editor's crop and annotations.
export const MAX_WORDS = 5000;

const isObject = value => value !== null && typeof value === 'object' && !Array.isArray(value);
const finite = value => typeof value === 'number' && Number.isFinite(value);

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

// One box per line around its words.
export function lineBoxes(words) {
  return rows(Array.isArray(words) ? words : []).map(line => Object.assign(union(line), { row: line[0].row }));
}

// The word a point falls on, or the nearest one: on the line the point is level with (else the
// nearest line), the word under it or the nearest along the line. -1 when there are no words.
export function wordAt(words, point) {
  const list = Array.isArray(words) ? words : [];
  if (!list.length || !isObject(point) || !finite(point.x) || !finite(point.y)) return -1;
  const lines = rows(list);
  let best = null;
  let bestDistance = Infinity;
  for (const line of lines) {
    const box = union(line);
    const distance = point.y < box.y ? box.y - point.y : point.y > box.y + box.height ? point.y - box.y - box.height : 0;
    if (distance < bestDistance) {
      best = line;
      bestDistance = distance;
    }
  }
  let chosen = best[0];
  let chosenDistance = Infinity;
  for (const word of best) {
    const distance = point.x < word.x ? word.x - point.x : point.x > word.x + word.width ? point.x - word.x - word.width : 0;
    if (distance < chosenDistance) {
      chosen = word;
      chosenDistance = distance;
    }
  }
  return chosen.index;
}

// The words from one point to another in reading order, whichever way the drag went.
export function selectRange(words, from, to) {
  const a = wordAt(words, from);
  const b = wordAt(words, to);
  if (a < 0 || b < 0) return null;
  return { start: Math.min(a, b), end: Math.max(a, b) };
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

// One box per selected line, for drawing the selection.
export function selectionBoxes(words, range) {
  return rows(selected(words, range)).map(line => union(line));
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
