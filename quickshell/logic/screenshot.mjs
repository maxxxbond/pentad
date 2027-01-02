const TYPES = new Set(['brush', 'line', 'arrow', 'rectangle', 'ellipse', 'text', 'highlight', 'redact', 'step', 'blur', 'spotlight']);
export const MAX_STEP_NUMBER = 999;
const MAX_DIMENSION = 16_384;
const MAX_PIXELS = 64 * 1024 * 1024;
const MAX_POINTS = 10_000;
const MAX_TOTAL_POINTS = 100_000;
const MAX_ANNOTATIONS = 1_000;
const MAX_TEXT_LENGTH = 4_096;
const MAX_HISTORY = 100;
export const MAX_NAME_LENGTH = 64;
// A line or an arrow passes through its start, these bend points and its end.
export const MAX_BEND_POINTS = 16;
export const lineCaps = Object.freeze(['none', 'arrow', 'dot', 'bar']);
export const lineDashes = Object.freeze(['solid', 'dashed']);
const isPath = (type) => type === 'line' || type === 'arrow';

const finite = (value, name) => {
  if (!Number.isFinite(value)) throw new TypeError(`${name} must be finite`);
  return value;
};

function dimensions(width, height) {
  finite(width, 'width'); finite(height, 'height');
  if (!Number.isInteger(width) || !Number.isInteger(height) || width <= 0 || height <= 0 || width > MAX_DIMENSION || height > MAX_DIMENSION || width * height > MAX_PIXELS)
    throw new RangeError('image dimensions are outside supported limits');
}

const clonePoint = (point) => ({ x: point.x, y: point.y });
const cloneAnnotation = (annotation) => Object.assign({}, annotation, { points: annotation.points.map(clonePoint) });
// What the exporter needs to draw: no layer names or editor-only state.
const exportAnnotation = (annotation) => {
  const value = cloneAnnotation(annotation);
  delete value.name; delete value.hidden; delete value.locked;
  return value;
};
const snapshot = (doc) => ({ crop: Object.assign({}, doc.crop), annotations: doc.annotations.slice() });
const restore = (doc, state, history, future) => ({
  width: doc.width, height: doc.height, crop: Object.assign({}, state.crop),
  annotations: state.annotations.slice(), history, future,
});

function bounded(value, max) { return Math.max(0, Math.min(max, value)); }

function normalizeRect(rect, width, height, allowEmpty = false) {
  if (!rect || typeof rect !== 'object') throw new TypeError('rectangle must be an object');
  let x = finite(rect.x, 'x'), y = finite(rect.y, 'y');
  let right = x + finite(rect.width, 'width'), bottom = y + finite(rect.height, 'height');
  if (!Number.isFinite(right) || !Number.isFinite(bottom)) throw new RangeError('rectangle is outside supported limits');
  if (right < x) [x, right] = [right, x];
  if (bottom < y) [y, bottom] = [bottom, y];
  x = bounded(x, width); right = bounded(right, width);
  y = bounded(y, height); bottom = bounded(bottom, height);
  const result = { x, y, width: right - x, height: bottom - y };
  if (!allowEmpty && (result.width <= 0 || result.height <= 0)) throw new RangeError('rectangle must intersect the image with positive area');
  return result;
}

function normalizeAnnotation(input, width, height) {
  if (!input || typeof input !== 'object') throw new TypeError('annotation must be an object');
  if (typeof input.id !== 'string' || !input.id) throw new TypeError('annotation id must be a non-empty string');
  if (!TYPES.has(input.type)) throw new RangeError('unsupported annotation type');
  let rect;
  if (input.type === 'line' || input.type === 'arrow') {
    const x = finite(input.x, 'x'), y = finite(input.y, 'y');
    const endX = x + finite(input.width, 'width'), endY = y + finite(input.height, 'height');
    if (!Number.isFinite(endX) || !Number.isFinite(endY)) throw new RangeError('annotation endpoint is outside supported limits');
    const startX = bounded(x, width), startY = bounded(y, height);
    rect = { x: startX, y: startY, width: bounded(endX, width) - startX, height: bounded(endY, height) - startY };
  } else {
    rect = normalizeRect(input, width, height, true);
  }
  // Arrays that went through a QML `var` property come back as array-likes, not real Arrays.
  const raw = input.points ?? [];
  const points = Array.isArray(raw) ? raw : raw && Number.isInteger(raw.length) && typeof raw !== 'string' ? Array.from(raw) : null;
  if (!points || points.length > (isPath(input.type) ? MAX_BEND_POINTS : MAX_POINTS)) throw new RangeError('annotation points exceed supported limits');
  const normalizedPoints = points.map((point) => ({
    x: bounded(finite(point?.x, 'point.x'), width),
    y: bounded(finite(point?.y, 'point.y'), height),
  }));
  const strokeWidth = input.strokeWidth ?? 2;
  const fontSize = input.fontSize ?? 16;
  if (!Number.isFinite(strokeWidth) || strokeWidth <= 0 || strokeWidth > 1000) throw new RangeError('strokeWidth is outside supported limits');
  if (!Number.isFinite(fontSize) || fontSize <= 0 || fontSize > 1000) throw new RangeError('fontSize is outside supported limits');
  const text = input.text ?? '';
  const color = input.color ?? '#ff0000';
  if (typeof text !== 'string') throw new TypeError('annotation text must be a string');
  if (text.length > MAX_TEXT_LENGTH) throw new RangeError('annotation text exceeds supported limits');
  if (typeof color !== 'string' || !/^#[0-9a-fA-F]{6}$/.test(color)) throw new TypeError('annotation color must be #RRGGBB');
  const value = Object.assign({}, rect, {
    id: input.id, type: input.type, points: normalizedPoints,
    text, color, strokeWidth, fontSize,
  });
  if (input.type === 'step') {
    const number = input.number ?? 1;
    if (!Number.isInteger(number) || number < 1 || number > MAX_STEP_NUMBER) throw new RangeError('step number is outside supported limits');
    value.number = number;
  }
  // Layer state. Stored only when set, so annotations without it stay as they were.
  const name = input.name ?? '';
  if (typeof name !== 'string') throw new TypeError('annotation name must be a string');
  if (name.length > MAX_NAME_LENGTH) throw new RangeError('annotation name exceeds supported limits');
  if (name) value.name = name;
  if (input.hidden === true) value.hidden = true;
  if (input.locked === true) value.locked = true;
  if (isPath(input.type)) {
    // Annotations made before bends existed carry no caps: an arrow points at its end, a line has none.
    value.startCap = input.startCap ?? 'none';
    value.endCap = input.endCap ?? (input.type === 'arrow' ? 'arrow' : 'none');
    value.dash = input.dash ?? 'solid';
    if (!lineCaps.includes(value.startCap) || !lineCaps.includes(value.endCap)) throw new RangeError('unsupported line cap');
    if (!lineDashes.includes(value.dash)) throw new RangeError('unsupported line dash');
  }
  return value;
}

// The points a line or an arrow passes through, start first.
export function pathAnchors(annotation) {
  const points = annotation.points || [];
  const anchors = [{ x: annotation.x, y: annotation.y }];
  for (let i = 0; i < points.length; i++) anchors.push({ x: points[i].x, y: points[i].y });
  anchors.push({ x: annotation.x + annotation.width, y: annotation.y + annotation.height });
  return anchors;
}

// The same path as cubic Bézier pieces (a Catmull-Rom spline through the anchors), one per pair of
// neighbouring anchors. Without bend points it is a single straight piece. tools/pentad_screenshot.py
// repeats this arithmetic for the exported picture.
export function pathSegments(annotation) {
  const anchors = pathAnchors(annotation);
  const last = anchors.length - 1;
  const segments = [];
  for (let i = 0; i < last; i++) {
    const before = anchors[Math.max(0, i - 1)], a = anchors[i], b = anchors[i + 1], after = anchors[Math.min(last, i + 2)];
    segments.push({
      a, b,
      c1: { x: a.x + (b.x - before.x) / 6, y: a.y + (b.y - before.y) / 6 },
      c2: { x: b.x - (after.x - a.x) / 6, y: b.y - (after.y - a.y) / 6 },
    });
  }
  return segments;
}

export function segmentPoint(segment, t) {
  const u = 1 - t, a = u * u * u, b = 3 * u * u * t, c = 3 * u * t * t, d = t * t * t;
  return {
    x: a * segment.a.x + b * segment.c1.x + c * segment.c2.x + d * segment.b.x,
    y: a * segment.a.y + b * segment.c1.y + c * segment.c2.y + d * segment.b.y,
  };
}

// Direction in which the path arrives at its end (or leaves its start, reversed), as an angle.
// A cap is drawn along it. Falls back to the chord when a control point sits on the end.
export function pathEndAngle(annotation, atStart = false, segments = pathSegments(annotation)) {
  const s = atStart ? segments[0] : segments[segments.length - 1];
  const tip = atStart ? s.a : s.b;
  for (const from of atStart ? [s.c1, s.c2, s.b] : [s.c2, s.c1, s.a]) {
    if (Math.hypot(tip.x - from.x, tip.y - from.y) > 1e-6) return Math.atan2(tip.y - from.y, tip.x - from.x);
  }
  return 0;
}

const FLATTEN_STEPS = 16;
// Nearest place on the path to a point: its distance, the piece it lies on and where along that piece.
export function nearestOnPath(annotation, point) {
  return scanPath(annotation, point);
}

// For a yes/no hit we need only one sample chord within the radius, and can
// discard a cubic whose control hull is outside the expanded pointer bounds.
// Nearest-point editing still scans every chord and retains its tie ordering.
function scanPath(annotation, point, hitRadius) {
  const segments = pathSegments(annotation);
  const isHitTest = Number.isFinite(hitRadius) && hitRadius >= 0;
  let best = { distance: Infinity, segment: 0, t: 0 };
  for (let index = 0; index < segments.length; index++) {
    const segment = segments[index];
    if (isHitTest && !mayHitSegment(segment, point, hitRadius)) continue;
    let from = segment.a;
    for (let step = 1; step <= FLATTEN_STEPS; step++) {
      const to = segmentPoint(segment, step / FLATTEN_STEPS);
      const dx = to.x - from.x, dy = to.y - from.y, length = dx * dx + dy * dy;
      const along = length ? Math.max(0, Math.min(1, ((point.x - from.x) * dx + (point.y - from.y) * dy) / length)) : 0;
      const distance = Math.hypot(point.x - (from.x + along * dx), point.y - (from.y + along * dy));
      if (isHitTest && distance <= hitRadius) return { distance, segment: index, t: (step - 1 + along) / FLATTEN_STEPS };
      if (distance < best.distance) best = { distance, segment: index, t: (step - 1 + along) / FLATTEN_STEPS };
      from = to;
    }
  }
  return best;
}

// What a pointer grabs on a selected line or arrow, nearest first within `tolerance`:
// an end ('start', 'end'), a bend point ('point', with its index in `points`), or the middle of a
// piece ('middle', with the index a new bend point would take). Null when nothing is close.
export function pathHandleAt(annotation, point, tolerance) {
  const anchors = pathAnchors(annotation), last = anchors.length - 1;
  let best = null;
  const offer = (kind, index, at) => {
    const distance = Math.hypot(point.x - at.x, point.y - at.y);
    if (distance <= tolerance && (!best || distance < best.distance)) best = { kind, index, distance, x: at.x, y: at.y };
  };
  // Real points win over the suggestions between them when both are in reach.
  anchors.forEach((at, index) => offer(index === 0 ? 'start' : index === last ? 'end' : 'point', index - 1, at));
  if (!best && last - 1 < MAX_BEND_POINTS) pathSegments(annotation).forEach((segment, index) => offer('middle', index, segmentPoint(segment, 0.5)));
  return best ? { kind: best.kind, index: best.index, x: best.x, y: best.y } : null;
}

// Handles to draw for a selected line or arrow, in the same order pathHandleAt weighs them.
export function pathHandles(annotation) {
  const anchors = pathAnchors(annotation), last = anchors.length - 1;
  const handles = anchors.map((at, index) => ({ kind: index === 0 ? 'start' : index === last ? 'end' : 'point', index: index - 1, x: at.x, y: at.y }));
  if (last - 1 < MAX_BEND_POINTS) pathSegments(annotation).forEach((segment, index) => {
    const at = segmentPoint(segment, 0.5);
    handles.push({ kind: 'middle', index, x: at.x, y: at.y });
  });
  return handles;
}

// Patch that moves one handle of a line or an arrow to `point`. Dragging a 'middle' adds a bend point there.
export function movePathHandle(annotation, handle, point) {
  const points = (annotation.points || []).map(clonePoint);
  const endX = annotation.x + annotation.width, endY = annotation.y + annotation.height;
  if (handle.kind === 'start') return { x: point.x, y: point.y, width: endX - point.x, height: endY - point.y };
  if (handle.kind === 'end') return { width: point.x - annotation.x, height: point.y - annotation.y };
  if (handle.kind === 'middle') {
    if (points.length >= MAX_BEND_POINTS) throw new RangeError('annotation points exceed supported limits');
    points.splice(handle.index, 0, { x: point.x, y: point.y });
  } else if (handle.kind === 'point' && handle.index >= 0 && handle.index < points.length) points[handle.index] = { x: point.x, y: point.y };
  else throw new RangeError('unknown path handle');
  return { points };
}

// Patch that adds a bend point where the path passes closest to `point`.
export function insertPathPoint(annotation, point) {
  const nearest = nearestOnPath(annotation, point);
  const at = segmentPoint(pathSegments(annotation)[nearest.segment], nearest.t);
  return movePathHandle(annotation, { kind: 'middle', index: nearest.segment }, at);
}

export function removePathPoint(annotation, index) {
  const points = (annotation.points || []).map(clonePoint);
  if (!Number.isInteger(index) || index < 0 || index >= points.length) throw new RangeError('unknown path handle');
  points.splice(index, 1);
  return { points };
}

// `point` moved onto the nearest ray from `origin` at a multiple of `stepDegrees`, keeping its distance.
export function snapAngle(origin, point, stepDegrees = 15) {
  const dx = point.x - origin.x, dy = point.y - origin.y, length = Math.hypot(dx, dy);
  if (!length) return { x: point.x, y: point.y };
  const step = stepDegrees * Math.PI / 180, angle = Math.round(Math.atan2(dy, dx) / step) * step;
  return { x: origin.x + length * Math.cos(angle), y: origin.y + length * Math.sin(angle) };
}

// Box around everything a line or an arrow passes through, for the selection outline and for moving it.
export function pathBounds(annotation) {
  let left = Infinity, top = Infinity, right = -Infinity, bottom = -Infinity;
  for (const segment of pathSegments(annotation)) {
    for (let step = 0; step <= FLATTEN_STEPS; step++) {
      const at = segmentPoint(segment, step / FLATTEN_STEPS);
      left = Math.min(left, at.x); right = Math.max(right, at.x); top = Math.min(top, at.y); bottom = Math.max(bottom, at.y);
    }
  }
  return { x: left, y: top, width: right - left, height: bottom - top };
}

function edited(doc, crop, annotations) {
  const history = doc.history.concat([snapshot(doc)]).slice(-MAX_HISTORY);
  return Object.assign({}, doc, { crop: Object.assign({}, crop), annotations: annotations.slice(), history, future: [] });
}

export function createDocument(width, height) {
  dimensions(width, height);
  return { width, height, crop: { x: 0, y: 0, width, height }, annotations: [], history: [], future: [] };
}

export function setCrop(doc, rect) {
  const crop = normalizeRect(rect, doc.width, doc.height);
  return edited(doc, crop, doc.annotations);
}

export function addAnnotation(doc, annotation) {
  if (doc.annotations.length >= MAX_ANNOTATIONS) throw new RangeError('annotation count exceeds supported limits');
  const value = normalizeAnnotation(annotation, doc.width, doc.height);
  if (doc.annotations.some((item) => item.id === value.id)) throw new RangeError(`annotation id already exists: ${value.id}`);
  if (doc.annotations.reduce((total, item) => total + item.points.length, value.points.length) > MAX_TOTAL_POINTS)
    throw new RangeError('annotation points exceed supported limits');
  return edited(doc, doc.crop, doc.annotations.concat([value]));
}

export function updateAnnotation(doc, id, patch) {
  const index = doc.annotations.findIndex((item) => item.id === id);
  if (index < 0) return doc;
  if (!patch || typeof patch !== 'object') throw new TypeError('patch must be an object');
  const value = normalizeAnnotation(Object.assign({}, doc.annotations[index], patch, { id }), doc.width, doc.height);
  if (doc.annotations.reduce((total, item, itemIndex) => total + (itemIndex === index ? value.points.length : item.points.length), 0) > MAX_TOTAL_POINTS)
    throw new RangeError('annotation points exceed supported limits');
  const annotations = doc.annotations.slice(); annotations[index] = value;
  return edited(doc, doc.crop, annotations);
}

export function deleteAnnotation(doc, id) {
  const annotations = doc.annotations.filter((item) => item.id !== id);
  return annotations.length === doc.annotations.length ? doc : edited(doc, doc.crop, annotations);
}

// The number a new step gets: one more than the highest so far, so deleting a step leaves no duplicate.
export function nextStepNumber(doc) {
  const highest = doc.annotations.reduce((most, item) => item.type === 'step' ? Math.max(most, item.number) : most, 0);
  return Math.min(MAX_STEP_NUMBER, highest + 1);
}

// Side of the squares a blur is made of, in image pixels, from the annotation's stroke width.
// tools/pentad_screenshot.py uses the same rule.
export function blurBlock(annotation) {
  return Math.max(6, Math.min(64, Math.round((annotation.strokeWidth || 4) * 3)));
}

// Black or white, whichever reads on `color` (#RRGGBB); used for the number inside a step.
// The colours offered for annotations, first is the default.
export const inkColors = Object.freeze(['#ff5252', '#ffb74d', '#fff176', '#81c784', '#64b5f6', '#7986cb', '#ba68c8', '#ffffff', '#9e9e9e', '#111111']);

export function inkOn(color) {
  const hex = String(color).replace('#', '');
  if (hex.length !== 6) return '#ffffff';
  const r = parseInt(hex.slice(0, 2), 16), g = parseInt(hex.slice(2, 4), 16), b = parseInt(hex.slice(4, 6), 16);
  return 0.299 * r + 0.587 * g + 0.114 * b > 150 ? '#111111' : '#ffffff';
}

// Moves an annotation to `index` in the stacking order; the last one is drawn on top.
export function moveAnnotation(doc, id, index) {
  const from = doc.annotations.findIndex((item) => item.id === id);
  if (from < 0) return doc;
  if (!Number.isInteger(index)) throw new TypeError('index must be an integer');
  const to = Math.max(0, Math.min(doc.annotations.length - 1, index));
  if (to === from) return doc;
  const annotations = doc.annotations.slice();
  annotations.splice(to, 0, annotations.splice(from, 1)[0]);
  return edited(doc, doc.crop, annotations);
}

// The annotations as a layer list shows them: topmost first, each with its place in the stacking order.
export function layerList(doc) {
  return doc.annotations.map((annotation, index) => ({ annotation, index })).reverse();
}

// Presentation only: a repeated ordinary mark gets a small handle in the drawer. Remember
// handles by ID for this editor session so moving, deleting, renaming or undoing an annotation
// cannot renumber another. Text, numbered steps and privacy tools keep their existing labels.
const badgeKinds = new Set(['brush', 'highlight', 'line', 'arrow', 'rectangle', 'ellipse']);
export function layerBadgeState(doc, previous) {
  const base = previous || { ids: new Map(), next: new Map(), shown: new Set() };
  let { ids, next, shown } = base;
  const unnamed = new Map();
  for (const layer of doc.annotations) {
    if (layer.name || !badgeKinds.has(layer.type)) continue;
    if (!ids.has(layer.id)) {
      if (ids === base.ids) {
        ids = new Map(ids);
        next = new Map(next);
      }
      const number = (next.get(layer.type) || 0) + 1;
      next.set(layer.type, number);
      ids.set(layer.id, number);
    }
    const count = (unnamed.get(layer.type) || 0) + 1;
    unnamed.set(layer.type, count);
    if (count > 1 && !shown.has(layer.type)) {
      if (shown === base.shown) shown = new Set(shown);
      shown.add(layer.type);
    }
  }
  return ids === base.ids && shown === base.shown ? base : { ids, next, shown };
}

export function layerBadgeNumber(annotation, state) {
  return annotation.name || !state || !state.shown.has(annotation.type) ? 0 : (state.ids.get(annotation.id) || 0);
}

export function undo(doc) {
  if (!doc.history.length) return doc;
  return restore(doc, doc.history[doc.history.length - 1], doc.history.slice(0, -1), [snapshot(doc)].concat(doc.future).slice(0, MAX_HISTORY));
}

export function redo(doc) {
  if (!doc.future.length) return doc;
  return restore(doc, doc.future[0], doc.history.concat([snapshot(doc)]).slice(-MAX_HISTORY), doc.future.slice(1));
}

function distanceToSegment(point, a, b) {
  const dx = b.x - a.x, dy = b.y - a.y;
  const length = dx * dx + dy * dy;
  const t = length ? Math.max(0, Math.min(1, ((point.x - a.x) * dx + (point.y - a.y) * dy) / length)) : 0;
  return Math.hypot(point.x - (a.x + t * dx), point.y - (a.y + t * dy));
}

// A Catmull-Rom cubic's controls stay within one sixth of the anchor range
// past its bounds. The cubic and its flattened chords stay in that hull.
// A generous numerical margin keeps the existing exact hit check authoritative
// at the boundary, including curves that overshoot their bend points.
function mayHitPath(annotation, point, radius) {
  const endX = annotation.x + annotation.width, endY = annotation.y + annotation.height;
  let left = Math.min(annotation.x, endX), right = Math.max(annotation.x, endX);
  let top = Math.min(annotation.y, endY), bottom = Math.max(annotation.y, endY);
  const points = annotation.points || [];
  for (let i = 0; i < points.length; i++) {
    left = Math.min(left, points[i].x); right = Math.max(right, points[i].x);
    top = Math.min(top, points[i].y); bottom = Math.max(bottom, points[i].y);
  }
  return mayHitBounds(left, right, top, bottom, point, radius, (right - left) / 6, (bottom - top) / 6);
}

function mayHitSegment(segment, point, radius) {
  const { a, b, c1, c2 } = segment;
  return mayHitBounds(Math.min(a.x, b.x, c1.x, c2.x), Math.max(a.x, b.x, c1.x, c2.x),
    Math.min(a.y, b.y, c1.y, c2.y), Math.max(a.y, b.y, c1.y, c2.y), point, radius, 0, 0);
}

function mayHitBounds(left, right, top, bottom, point, radius, extraX, extraY) {
  const magnitude = Math.max(Math.abs(left), Math.abs(right), Math.abs(top), Math.abs(bottom),
    Math.abs(point.x), Math.abs(point.y), Math.abs(radius));
  const margin = 1e-6 + magnitude * Number.EPSILON * 16;
  const padX = radius + extraX + margin;
  const padY = radius + extraY + margin;
  return !(point.x < left - padX || point.x > right + padX
    || point.y < top - padY || point.y > bottom + padY);
}

function contains(annotation, point, tolerance) {
  const { x, y, width, height, type, points, strokeWidth } = annotation;
  const radius = tolerance + strokeWidth / 2;
  if (type === 'brush' && points.length) {
    if (points.length === 1) return Math.hypot(point.x - points[0].x, point.y - points[0].y) <= radius;
    // The points, not the annotation's rectangle, define the stroke extent.
    // Cull long strokes in chunks, including the preceding point at every seam.
    const chunk = 64;
    for (let start = 1; start < points.length; start += chunk) {
      const end = Math.min(points.length, start + chunk);
      if (points.length > chunk) {
        let left = points[start - 1].x, right = left, top = points[start - 1].y, bottom = top;
        for (let i = start; i < end; i++) {
          const p = points[i];
          left = Math.min(left, p.x); right = Math.max(right, p.x);
          top = Math.min(top, p.y); bottom = Math.max(bottom, p.y);
        }
        if (!mayHitBounds(left, right, top, bottom, point, radius, 0, 0)) continue;
      }
      for (let i = start; i < end; i++) {
        const a = points[i - 1], b = points[i];
        if (distanceToSegment(point, a, b) <= radius) return true;
      }
    }
    return false;
  }
  if (isPath(type)) return mayHitPath(annotation, point, radius) && scanPath(annotation, point, radius).distance <= radius;
  if (type === 'brush') return false;
  if (type === 'ellipse') {
    if (!width || !height) return Math.hypot(point.x - x, point.y - y) <= radius;
    const nx = (point.x - (x + width / 2)) / (width / 2), ny = (point.y - (y + height / 2)) / (height / 2);
    return Math.abs(Math.hypot(nx, ny) - 1) * Math.min(width, height) / 2 <= radius;
  }
  if (type === 'rectangle') return point.x >= x - radius && point.x <= x + width + radius && point.y >= y - radius && point.y <= y + height + radius;
  return point.x >= x - tolerance && point.x <= x + width + tolerance && point.y >= y - tolerance && point.y <= y + height + tolerance;
}

export function hitTest(doc, point, tolerance = 0) {
  finite(point?.x, 'point.x'); finite(point?.y, 'point.y'); finite(tolerance, 'tolerance');
  if (tolerance < 0) throw new RangeError('tolerance must be non-negative');
  // Hidden and locked layers let the pointer through to what lies under them.
  for (let i = doc.annotations.length - 1; i >= 0; i--) {
    const item = doc.annotations[i];
    if (!item.hidden && !item.locked && contains(item, point, tolerance)) return item.id;
  }
  return null;
}

function transformPoint(point, transform, inverse) {
  const x = finite(point?.x, 'point.x'), y = finite(point?.y, 'point.y');
  const scale = finite(transform?.scale, 'scale'), offsetX = finite(transform?.offsetX, 'offsetX'), offsetY = finite(transform?.offsetY, 'offsetY');
  if (scale <= 0) throw new RangeError('scale must be positive');
  return inverse ? { x: (x - offsetX) / scale, y: (y - offsetY) / scale } : { x: x * scale + offsetX, y: y * scale + offsetY };
}

export function viewToImage(point, transform) { return transformPoint(point, transform, true); }
export function imageToView(point, transform) { return transformPoint(point, transform, false); }

export function exportDocument(doc) {
  const x = Math.floor(doc.crop.x), y = Math.floor(doc.crop.y);
  const right = Math.min(doc.width, Math.ceil(doc.crop.x + doc.crop.width));
  const bottom = Math.min(doc.height, Math.ceil(doc.crop.y + doc.crop.height));
  return { width: doc.width, height: doc.height, crop: { x, y, width: right - x, height: bottom - y }, annotations: doc.annotations.filter((item) => !item.hidden).map(exportAnnotation) };
}
