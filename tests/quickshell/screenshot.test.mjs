import test from 'node:test';
import assert from 'node:assert/strict';
import {
  addAnnotation, createDocument, deleteAnnotation, exportDocument, hitTest,
  imageToView, redo, setCrop, undo, updateAnnotation, viewToImage,
  MAX_BEND_POINTS, MAX_NAME_LENGTH, MAX_STEP_NUMBER, blurBlock, inkOn, nextStepNumber, layerList, layerBadgeState, layerBadgeNumber, moveAnnotation, insertPathPoint, movePathHandle, nearestOnPath, pathAnchors, pathBounds,
  pathEndAngle, pathHandleAt, pathHandles, pathSegments, removePathPoint, segmentPoint, snapAngle,
} from '../../quickshell/logic/screenshot.mjs';

const annotation = (id, changes = {}) => ({ id, type: 'rectangle', x: 10, y: 12, width: 30, height: 20, ...changes });

test('creates bounded documents and normalizes reversed, out-of-bounds crops', () => {
  const doc = createDocument(100, 80);
  const cropped = setCrop(doc, { x: 120, y: 70, width: -60, height: -40 });
  assert.deepEqual(cropped.crop, { x: 60, y: 30, width: 40, height: 40 });
  assert.deepEqual(doc.crop, { x: 0, y: 0, width: 100, height: 80 });
  assert.throws(() => createDocument(Infinity, 10), /finite/);
  assert.throws(() => createDocument(16_385, 1), /supported limits/);
  assert.throws(() => createDocument(8_193, 8_192), /supported limits/);
  assert.throws(() => setCrop(doc, { x: 101, y: 0, width: 2, height: 2 }), /positive area/);
});

test('adds, edits and deletes annotations immutably with undo and redo', () => {
  const original = createDocument(100, 80);
  const added = addAnnotation(original, annotation('box', { x: -5, y: 5, width: 20, height: 15 }));
  assert.deepEqual(added.annotations[0], { id: 'box', type: 'rectangle', x: 0, y: 5, width: 15, height: 15, points: [], text: '', color: '#ff0000', strokeWidth: 2, fontSize: 16 });
  const changed = updateAnnotation(added, 'box', { text: 'label', color: '#00ff00' });
  const removed = deleteAnnotation(changed, 'box');
  assert.equal(removed.annotations.length, 0);
  assert.equal(undo(removed).annotations[0].text, 'label');
  assert.equal(redo(undo(removed)).annotations.length, 0);
  assert.equal(original.annotations.length, 0);
  assert.equal(deleteAnnotation(original, 'missing'), original);
});

test('new edits invalidate redo and history is bounded', () => {
  let doc = addAnnotation(createDocument(50, 50), annotation('a'));
  doc = undo(doc);
  doc = addAnnotation(doc, annotation('b'));
  assert.equal(redo(doc), doc);
  for (let i = 0; i < 120; i++) doc = setCrop(doc, { x: 0, y: 0, width: 40 + (i % 10), height: 40 });
  assert.equal(doc.history.length, 100);
});

test('rejects malformed annotation geometry and duplicates', () => {
  const doc = createDocument(100, 80);
  assert.throws(() => addAnnotation(doc, annotation('bad', { x: NaN })), /finite/);
  assert.throws(() => addAnnotation(doc, annotation('bad', { type: 'unknown' })), /unsupported/);
  assert.throws(() => addAnnotation(doc, annotation('bad', { strokeWidth: 0 })), /strokeWidth/);
  assert.throws(() => addAnnotation(doc, annotation('bad', { color: '#abcd' })), /#RRGGBB/);
  assert.throws(() => addAnnotation(doc, annotation('bad', { text: 'x'.repeat(4_097) })), /text exceeds/);
  assert.throws(() => addAnnotation(doc, annotation('bad', { points: Array(10_001).fill({ x: 1, y: 1 }) })), /points/);
  const once = addAnnotation(doc, annotation('same'));
  assert.throws(() => addAnnotation(once, annotation('same')), /already exists/);
});

test('line and arrow vectors preserve right-to-left and bottom-to-top direction', () => {
  let doc = createDocument(100, 80);
  doc = addAnnotation(doc, annotation('left', { type: 'arrow', x: 70, y: 20, width: -40, height: 0 }));
  doc = addAnnotation(doc, annotation('up', { type: 'arrow', x: 25, y: 70, width: 0, height: -50 }));
  doc = addAnnotation(doc, annotation('diag', { type: 'line', x: 80, y: 70, width: -60, height: -50 }));
  assert.deepEqual(doc.annotations.map(({ x, y, width, height }) => ({ x, y, width, height })), [
    { x: 70, y: 20, width: -40, height: 0 },
    { x: 25, y: 70, width: 0, height: -50 },
    { x: 80, y: 70, width: -60, height: -50 },
  ]);
  assert.equal(hitTest(doc, { x: 50, y: 20 }), 'left');
  assert.equal(hitTest(doc, { x: 25, y: 45 }), 'up');
  assert.equal(hitTest(doc, { x: 50, y: 45 }), 'diag');
});

test('hit testing returns the topmost matching annotation and handles strokes', () => {
  let doc = addAnnotation(createDocument(100, 80), annotation('under'));
  doc = addAnnotation(doc, annotation('stroke', { type: 'brush', x: 0, y: 0, width: 0, height: 0, points: [{ x: 50, y: 50 }, { x: 70, y: 50 }] }));
  assert.equal(hitTest(doc, { x: 60, y: 52 }, 1), 'stroke');
  assert.equal(hitTest(doc, { x: 15, y: 15 }), 'under');
  assert.equal(hitTest(doc, { x: 90, y: 70 }), null);
});

test('ellipse hit testing follows its outline rather than its empty interior', () => {
  const doc = addAnnotation(createDocument(100, 80), annotation('ellipse', { type: 'ellipse', x: 10, y: 10, width: 40, height: 20 }));
  assert.equal(hitTest(doc, { x: 30, y: 20 }), null);
  assert.equal(hitTest(doc, { x: 50, y: 20 }), 'ellipse');
});

test('view transforms round-trip fractional scale and offsets', () => {
  const point = { x: 123.75, y: 9.125 }, transform = { scale: 1.25, offsetX: -10.5, offsetY: 6.25 };
  const view = imageToView(point, transform);
  assert.deepEqual(viewToImage(view, transform), point);
  assert.throws(() => imageToView(point, { ...transform, scale: 0 }), /positive/);
});

test('export strips edit history and returns independent image-space data', () => {
  const edited = addAnnotation(setCrop(createDocument(100, 80), { x: 5, y: 6, width: 50, height: 40 }), annotation('a'));
  const exported = exportDocument(edited);
  assert.deepEqual(Object.keys(exported), ['width', 'height', 'crop', 'annotations']);
  assert.deepEqual(exported.crop, { x: 5, y: 6, width: 50, height: 40 });
  exported.annotations[0].points.push({ x: 1, y: 1 });
  assert.equal(edited.annotations[0].points.length, 0);
});

test('fractional crops export all covered pixels without rounding annotation geometry', () => {
  const doc = addAnnotation(setCrop(createDocument(100, 80), {x: 2.5, y: 1.2, width: 10.1, height: 8.5}), annotation('box', {x: 3.5}));
  const result = exportDocument(doc);
  assert.deepEqual(result.crop, {x: 2, y: 1, width: 11, height: 9});
  assert.equal(result.annotations[0].x, 3.5);
  assert.equal(doc.crop.x, 2.5);
  assert.throws(() => createDocument(10.5, 12), /supported limits/);
});

test('undo shares unchanged strokes and later edits preserve older snapshots', () => {
  const points = [{x: 10,y: 10},{x: 30,y: 30}];
  const original = addAnnotation(createDocument(100,80),annotation('stroke',{type:'brush',points}));
  points[0].x = 99;
  const cropped = setCrop(original,{x:0,y:0,width:50,height:50});
  assert.equal(cropped.history.at(-1).annotations[0].points,original.annotations[0].points);
  const moved = updateAnnotation(cropped,'stroke',{points:[{x:15,y:15},{x:35,y:35}]});
  assert.equal(original.annotations[0].points[0].x,10);
  assert.equal(undo(moved).annotations[0].points[0].x,10);
});

test('annotations edited repeatedly accept array-like points from QML var properties', () => {
  let doc = createDocument(200, 100);
  doc = addAnnotation(doc, { id: 't', type: 'text', x: 10, y: 10, width: 40, height: 20, text: 'hi' });
  for (let i = 0; i < 4; i++) {
    const a = doc.annotations[0];
    const arrayLike = { length: 0, 0: undefined };
    doc = updateAnnotation(doc, 't', { x: a.x + 5, y: a.y + 5, points: arrayLike });
  }
  assert.equal(doc.annotations[0].x, 30);
  assert.deepEqual(doc.annotations[0].points, []);
});

test('lines and arrows get caps and a dash, with defaults for annotations made before them', () => {
  let doc = createDocument(200, 100);
  doc = addAnnotation(doc, annotation('arrow', { type: 'arrow', x: 10, y: 10, width: 100, height: 0 }));
  doc = addAnnotation(doc, annotation('line', { type: 'line', x: 10, y: 30, width: 100, height: 0 }));
  doc = addAnnotation(doc, annotation('box'));
  assert.deepEqual(doc.annotations.map(({ startCap, endCap, dash }) => ({ startCap, endCap, dash })), [
    { startCap: 'none', endCap: 'arrow', dash: 'solid' },
    { startCap: 'none', endCap: 'none', dash: 'solid' },
    { startCap: undefined, endCap: undefined, dash: undefined },
  ]);
  doc = updateAnnotation(doc, 'line', { startCap: 'dot', endCap: 'bar', dash: 'dashed' });
  assert.deepEqual([doc.annotations[1].startCap, doc.annotations[1].endCap, doc.annotations[1].dash], ['dot', 'bar', 'dashed']);
  assert.throws(() => updateAnnotation(doc, 'line', { endCap: 'star' }), /line cap/);
  assert.throws(() => updateAnnotation(doc, 'line', { dash: 'dotted' }), /line dash/);
  assert.throws(() => updateAnnotation(doc, 'line', { points: Array(MAX_BEND_POINTS + 1).fill({ x: 1, y: 1 }) }), /points/);
});

test('a path without bend points is one straight piece and bends pass through their points', () => {
  const straight = { type: 'arrow', x: 10, y: 20, width: 90, height: 0, points: [] };
  const [only] = pathSegments(straight);
  assert.equal(pathSegments(straight).length, 1);
  for (const t of [0, 0.25, 0.5, 1]) {
    const at = segmentPoint(only, t);
    assert.ok(Math.abs(at.y - 20) < 1e-9 && at.x >= 10 && at.x <= 100);
  }
  assert.equal(pathEndAngle(straight), 0);
  assert.ok(Math.abs(pathEndAngle(straight, true) - Math.PI) < 1e-9);

  const bent = { type: 'arrow', x: 0, y: 0, width: 100, height: 0, points: [{ x: 50, y: 40 }] };
  const segments = pathSegments(bent);
  assert.deepEqual(pathAnchors(bent), [{ x: 0, y: 0 }, { x: 50, y: 40 }, { x: 100, y: 0 }]);
  assert.deepEqual([segments[0].b, segments[1].a], [{ x: 50, y: 40 }, { x: 50, y: 40 }]);
  // Smooth through the bend: the tangent on both sides of it has the same direction.
  const into = { x: segments[0].b.x - segments[0].c2.x, y: segments[0].b.y - segments[0].c2.y };
  const out = { x: segments[1].c1.x - segments[1].a.x, y: segments[1].c1.y - segments[1].a.y };
  assert.ok(Math.abs(into.x * out.y - into.y * out.x) < 1e-9 && into.x * out.x + into.y * out.y > 0);
  // The arrowhead follows the curve, not the straight chord.
  assert.ok(pathEndAngle(bent) < -0.3);
  const bounds = pathBounds(bent);
  assert.ok(bounds.y === 0 && bounds.height >= 40 && bounds.height < 45 && bounds.x === 0 && bounds.width === 100);
});

test('hit testing and the nearest point follow the curve', () => {
  const doc = addAnnotation(createDocument(200, 100), annotation('curve', { type: 'arrow', x: 0, y: 10, width: 100, height: 0, points: [{ x: 50, y: 60 }], strokeWidth: 2 }));
  assert.equal(hitTest(doc, { x: 50, y: 60 }, 1), 'curve');
  assert.equal(hitTest(doc, { x: 50, y: 10 }, 1), null);
  const nearest = nearestOnPath(doc.annotations[0], { x: 80, y: 40 });
  assert.equal(nearest.segment, 1);
  assert.ok(nearest.distance < 6 && nearest.t > 0 && nearest.t < 1);
});

test('handles: ends, bend points and the middle of each piece', () => {
  const path = { type: 'arrow', x: 0, y: 0, width: 100, height: 0, points: [] };
  assert.deepEqual(pathHandles(path).map(({ kind, index }) => kind + index), ['start-1', 'end0', 'middle0']);
  assert.deepEqual(pathHandleAt(path, { x: 1, y: 1 }, 5), { kind: 'start', index: -1, x: 0, y: 0 });
  assert.deepEqual(pathHandleAt(path, { x: 99, y: 0 }, 5), { kind: 'end', index: 0, x: 100, y: 0 });
  assert.deepEqual(pathHandleAt(path, { x: 51, y: 2 }, 5), { kind: 'middle', index: 0, x: 50, y: 0 });
  assert.equal(pathHandleAt(path, { x: 30, y: 30 }, 5), null);

  // Dragging the middle makes a bend point; dragging that point moves it; ends keep the other end still.
  const bent = Object.assign({}, path, movePathHandle(path, { kind: 'middle', index: 0 }, { x: 50, y: 30 }));
  assert.deepEqual(bent.points, [{ x: 50, y: 30 }]);
  assert.equal(pathHandleAt(bent, { x: 50, y: 31 }, 5).kind, 'point');
  assert.deepEqual(movePathHandle(bent, { kind: 'point', index: 0 }, { x: 40, y: 20 }), { points: [{ x: 40, y: 20 }] });
  assert.deepEqual(movePathHandle(bent, { kind: 'start', index: -1 }, { x: 10, y: 5 }), { x: 10, y: 5, width: 90, height: -5 });
  assert.deepEqual(movePathHandle(bent, { kind: 'end', index: 1 }, { x: 80, y: 8 }), { width: 80, height: 8 });
  assert.throws(() => movePathHandle(bent, { kind: 'point', index: 3 }, { x: 1, y: 1 }), /unknown path handle/);
  assert.deepEqual(path.points, []);

  // A second point lands in order along the path, and removing one straightens that bend.
  const twice = Object.assign({}, bent, insertPathPoint(bent, { x: 80, y: 18 }));
  assert.equal(twice.points.length, 2);
  assert.deepEqual(twice.points[0], { x: 50, y: 30 });
  assert.ok(twice.points[1].x > 50 && twice.points[1].x < 100);
  assert.deepEqual(removePathPoint(twice, 0).points, [twice.points[1]]);
  assert.throws(() => removePathPoint(twice, 2), /unknown path handle/);

  const full = Object.assign({}, path, { points: Array.from({ length: MAX_BEND_POINTS }, (_, i) => ({ x: 5 + i * 5, y: 3 })) });
  assert.ok(pathHandles(full).every(({ kind }) => kind !== 'middle'));
  assert.throws(() => insertPathPoint(full, { x: 50, y: 3 }), /points/);
});

test('moving a bent path through the document keeps its bend points with it', () => {
  let doc = addAnnotation(createDocument(200, 100), annotation('curve', { type: 'line', x: 10, y: 10, width: 60, height: 0, points: [{ x: 40, y: 30 }] }));
  doc = updateAnnotation(doc, 'curve', { x: 30, y: 20, points: [{ x: 60, y: 40 }] });
  assert.deepEqual(pathAnchors(doc.annotations[0]), [{ x: 30, y: 20 }, { x: 60, y: 40 }, { x: 90, y: 20 }]);
  assert.deepEqual(exportDocument(doc).annotations[0].points, [{ x: 60, y: 40 }]);
  assert.equal(undo(doc).annotations[0].points[0].y, 30);
});

test('snapAngle keeps the distance and lands on multiples of the step', () => {
  const snapped = snapAngle({ x: 10, y: 10 }, { x: 110, y: 18 });
  assert.ok(Math.abs(snapped.y - 10) < 1e-9 && Math.abs(snapped.x - (10 + Math.hypot(100, 8))) < 1e-9);
  const diagonal = snapAngle({ x: 0, y: 0 }, { x: 50, y: 46 });
  assert.ok(Math.abs(diagonal.x - diagonal.y) < 1e-9);
  assert.deepEqual(snapAngle({ x: 3, y: 4 }, { x: 3, y: 4 }), { x: 3, y: 4 });
});

test('layers: names, hidden and locked are kept only when set and validated', () => {
  let doc = addAnnotation(createDocument(100, 80), annotation('a'));
  assert.deepEqual(Object.keys(doc.annotations[0]).filter((key) => ['name', 'hidden', 'locked'].includes(key)), []);
  doc = updateAnnotation(doc, 'a', { name: 'Box', hidden: true, locked: true });
  assert.deepEqual([doc.annotations[0].name, doc.annotations[0].hidden, doc.annotations[0].locked], ['Box', true, true]);
  doc = updateAnnotation(doc, 'a', { name: '', hidden: false, locked: false });
  assert.deepEqual(Object.keys(doc.annotations[0]).filter((key) => ['name', 'hidden', 'locked'].includes(key)), []);
  assert.throws(() => updateAnnotation(doc, 'a', { name: 'x'.repeat(MAX_NAME_LENGTH + 1) }), /name exceeds/);
  assert.throws(() => updateAnnotation(doc, 'a', { name: 7 }), /name must be a string/);
});

test('layers: reordering changes what is on top and can be undone', () => {
  let doc = createDocument(100, 80);
  for (const id of ['a', 'b', 'c']) doc = addAnnotation(doc, annotation(id));
  assert.deepEqual(layerList(doc).map(({ annotation: item, index }) => item.id + index), ['c2', 'b1', 'a0']);
  assert.equal(hitTest(doc, { x: 15, y: 15 }), 'c');
  const raised = moveAnnotation(doc, 'a', 2);
  assert.deepEqual(raised.annotations.map((item) => item.id), ['b', 'c', 'a']);
  assert.equal(hitTest(raised, { x: 15, y: 15 }), 'a');
  assert.deepEqual(undo(raised).annotations.map((item) => item.id), ['a', 'b', 'c']);
  assert.deepEqual(moveAnnotation(doc, 'c', -5).annotations.map((item) => item.id), ['c', 'a', 'b']);
  assert.deepEqual(moveAnnotation(doc, 'a', 99).annotations.map((item) => item.id), ['b', 'c', 'a']);
  assert.equal(moveAnnotation(doc, 'b', 1), doc);
  assert.equal(moveAnnotation(doc, 'missing', 0), doc);
  assert.throws(() => moveAnnotation(doc, 'a', 1.5), /integer/);
});

test('layers: hidden and locked ones are not hit, and hidden ones are left out of the export', () => {
  let doc = createDocument(100, 80);
  for (const id of ['under', 'over']) doc = addAnnotation(doc, annotation(id));
  assert.equal(hitTest(updateAnnotation(doc, 'over', { locked: true }), { x: 15, y: 15 }), 'under');
  const hidden = updateAnnotation(doc, 'over', { hidden: true, name: 'Secret' });
  assert.equal(hitTest(hidden, { x: 15, y: 15 }), 'under');
  assert.deepEqual(exportDocument(hidden).annotations.map((item) => item.id), ['under']);
  const named = exportDocument(updateAnnotation(doc, 'over', { name: 'Secret', locked: true })).annotations[1];
  assert.deepEqual(['name', 'hidden', 'locked'].filter((key) => key in named), []);
  assert.equal(hidden.annotations.length, 2);
});

test('steps number themselves after the highest one and validate their number', () => {
  let doc = createDocument(200, 100);
  assert.equal(nextStepNumber(doc), 1);
  const step = (id, number) => annotation(id, { type: 'step', x: 10, y: 10, width: 24, height: 24, number });
  doc = addAnnotation(doc, step('one', nextStepNumber(doc)));
  doc = addAnnotation(doc, step('two', nextStepNumber(doc)));
  doc = addAnnotation(doc, step('three', nextStepNumber(doc)));
  assert.deepEqual(doc.annotations.map((item) => item.number), [1, 2, 3]);
  assert.equal(nextStepNumber(deleteAnnotation(doc, 'two')), 4);
  assert.equal(nextStepNumber(deleteAnnotation(doc, 'three')), 3);
  assert.equal(addAnnotation(createDocument(50, 50), annotation('s', { type: 'step' })).annotations[0].number, 1);
  assert.equal(exportDocument(doc).annotations[2].number, 3);
  assert.equal(hitTest(doc, { x: 20, y: 20 }), 'three');
  for (const number of [0, 1.5, MAX_STEP_NUMBER + 1, '2']) assert.throws(() => addAnnotation(doc, step('bad', number)), /step number/);
  assert.equal(nextStepNumber(addAnnotation(doc, step('last', MAX_STEP_NUMBER))), MAX_STEP_NUMBER);
  assert.equal('number' in addAnnotation(createDocument(50, 50), annotation('box')).annotations[0], false);
});

test('blur and spotlight are rectangles; blur squares follow the stroke width within limits', () => {
  let doc = createDocument(200, 100);
  doc = addAnnotation(doc, annotation('blur', { type: 'blur', x: 150, y: 60, width: -40, height: -20 }));
  doc = addAnnotation(doc, annotation('light', { type: 'spotlight', x: 10, y: 10, width: 400, height: 20 }));
  assert.deepEqual(doc.annotations.map(({ x, y, width, height }) => ({ x, y, width, height })), [
    { x: 110, y: 40, width: 40, height: 20 }, { x: 10, y: 10, width: 190, height: 20 },
  ]);
  assert.equal(hitTest(doc, { x: 120, y: 50 }), 'blur');
  assert.deepEqual([1, 4, 8, 100].map((strokeWidth) => blurBlock({ strokeWidth })), [6, 12, 24, 64]);
  assert.equal(blurBlock({}), 12);
});

test('inkOn picks the readable ink', () => {
  assert.deepEqual(['#ff5252', '#fff176', '#111111', '#ffffff', 'bad'].map(inkOn), ['#ffffff', '#111111', '#ffffff', '#111111', '#ffffff']);
});


test('layer badges appear only for repeated unnamed paint marks and never enter the document/export', () => {
  let doc = createDocument(200, 200);
  for (const layer of [annotation('r1'), annotation('b1', {type:'brush',points:[{x:14,y:16}]}),
    annotation('named', {name:'Outline'}), annotation('cover', {type:'redact',locked:true})])
    doc = addAnnotation(doc,layer);
  const once = layerBadgeState(doc);
  assert.deepEqual(doc.annotations.map(item => layerBadgeNumber(item,once)), [0,0,0,0]);
  doc = addAnnotation(doc,annotation('r2'));
  const exportBefore = exportDocument(doc);
  const repeated = layerBadgeState(doc,once);
  assert.deepEqual(doc.annotations.map(item => layerBadgeNumber(item,repeated)), [1,0,0,0,2]);
  assert.deepEqual(exportDocument(doc),exportBefore);
  assert.equal(once.ids.has('r2'),false);
  assert.equal(repeated.ids.has('cover'),false);
});

test('layer badges survive moves, rename, delete, undo and a later same-kind mark', () => {
  let doc = createDocument(200,200);
  for (const id of ['a','b','c']) doc=addAnnotation(doc,annotation(id));
  const badges=layerBadgeState(doc);
  const find=(inDoc,id)=>inDoc.annotations.find(item=>item.id===id);
  const moved=moveAnnotation(doc,'a',2);
  assert.equal(layerBadgeState(moved,badges),badges);
  assert.deepEqual(moved.annotations.map(item=>layerBadgeNumber(item,badges)),[2,3,1]);
  const named=updateAnnotation(moved,'b',{name:'My mark'});
  assert.equal(layerBadgeNumber(find(named,'b'),badges),0);
  assert.equal(layerBadgeNumber(find(undo(named),'b'),badges),2);
  const removed=deleteAnnotation(deleteAnnotation(moved,'b'),'c');
  assert.equal(layerBadgeNumber(find(removed,'a'),layerBadgeState(removed,badges)),1);
  const newDoc=addAnnotation(removed,annotation('d'));
  const later=layerBadgeState(newDoc,badges);
  assert.equal(layerBadgeNumber(find(newDoc,'d'),later),4);
  assert.equal(layerBadgeNumber(find(undo(removed),'c'),later),3);
  assert.equal(layerBadgeNumber(find(newDoc,'d'),layerBadgeState(newDoc)),2,'another capture has its own numbering');
});

test('path hit filter includes Catmull-Rom overshoot, reversed endpoints and stroke tolerance', () => {
  const doc = addAnnotation(createDocument(400, 400), annotation('overshoot', {
    type: 'arrow', x: 40, y: 40, width: 120, height: 0,
    points: [{ x: 80, y: 140 }, { x: 120, y: 140 }], strokeWidth: 2,
  }));
  const path = doc.annotations[0];
  const crest = segmentPoint(pathSegments(path)[1], 0.5);
  assert.ok(crest.y > 140, 'a curve can extend beyond every anchor');
  assert.equal(hitTest(doc, crest, 0), 'overshoot');
  assert.equal(hitTest(doc, { x: crest.x, y: crest.y + 0.99 }, 0), 'overshoot');
  assert.equal(hitTest(doc, { x: 380, y: 380 }, 1), null);
  const reverse = addAnnotation(doc, annotation('reverse', {
    type: 'line', x: 350, y: 350, width: -250, height: -300, points: [], strokeWidth: 4,
  }));
  assert.equal(hitTest(reverse, { x: 350, y: 350 }, 0), 'reverse');
  assert.equal(hitTest(reverse, { x: 100, y: 50 }, 0), 'reverse');
  assert.equal(hitTest(updateAnnotation(reverse, 'reverse', { hidden: true }), crest, 0), 'overshoot');
});

test('path hit filter agrees with the exact flattened test for mixed bounds, z-order and edge points', () => {
  let seed = 937;
  const rand = n => { seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0; return seed % n; };
  const doc = createDocument(16384, 4096);
  doc.annotations = Array.from({ length: 60 }, (_, i) => {
    const x = rand(doc.width), y = rand(doc.height), endX = rand(doc.width), endY = rand(doc.height);
    return { id: 'path-' + i, type: i % 2 ? 'line' : 'arrow', x, y, width: endX - x, height: endY - y,
      points: Array.from({ length: rand(MAX_BEND_POINTS + 1) }, () => ({ x: rand(doc.width), y: rand(doc.height) })),
      strokeWidth: 1 + rand(100), hidden: i % 11 === 0, locked: i % 13 === 0 };
  });
  const expected = (point, tolerance) => {
    for (let i = doc.annotations.length - 1; i >= 0; i--) {
      const row = doc.annotations[i];
      if (!row.hidden && !row.locked && nearestOnPath(row, point).distance <= tolerance + row.strokeWidth / 2) return row.id;
    }
    return null;
  };
  for (let i = 0; i < 250; i++) {
    const row = doc.annotations[rand(doc.annotations.length)], segments = pathSegments(row), seg = segments[rand(segments.length)];
    const at = segmentPoint(seg, rand(17) / 16), tolerance = rand(100) / 20;
    const point = i % 3 === 0 ? { x: rand(doc.width), y: rand(doc.height) }
      : { x: at.x + (i % 3 === 1 ? 0 : row.strokeWidth / 2 + tolerance), y: at.y };
    assert.equal(hitTest(doc,point,tolerance), expected(point,tolerance), 'query ' + i);
  }
});

test('segment culling and early hits preserve the exact nearest point used by path editing', () => {
  function flattenedNearest(row, point) {
    let best = { distance: Infinity, segment: 0, t: 0 };
    for (const [index, segment] of pathSegments(row).entries()) {
      let from = segment.a;
      for (let step = 1; step <= 16; step++) {
        const to = segmentPoint(segment, step / 16);
        const dx = to.x - from.x, dy = to.y - from.y, squared = dx * dx + dy * dy;
        const along = squared ? Math.max(0, Math.min(1, ((point.x - from.x) * dx + (point.y - from.y) * dy) / squared)) : 0;
        const distance = Math.hypot(point.x - (from.x + along * dx), point.y - (from.y + along * dy));
        if (distance < best.distance) best = { distance, segment: index, t: (step - 1 + along) / 16 };
        from = to;
      }
    }
    return best;
  }
  const doc = createDocument(2000, 2000);
  doc.annotations = [
    { id: 'zero', type: 'line', x: 100, y: 100, width: 0, height: 0, points: [{ x: 100, y: 100 }], strokeWidth: 3 },
    { id: 'overlapping', type: 'arrow', x: 0, y: 0, width: 1000, height: 1000,
      points: [{ x: 100, y: 100 }, { x: 350, y: 350 }, { x: 600, y: 600 }, { x: 800, y: 800 }], strokeWidth: 2 },
    { id: 'bent', type: 'line', x: 1400, y: 500, width: -300, height: 500,
      points: [{ x: 1600, y: 900 }, { x: 500, y: 1200 }, { x: 600, y: 1300 }], strokeWidth: 7 },
  ];
  for (const point of [{ x: 100, y: 100 }, { x: 100, y: 900 }, { x: 500, y: 500 },
    { x: 1000, y: 1000 }, { x: 550, y: 1250 }, { x: 1600, y: 890 }, { x: 1999, y: 1999 }]) {
    const tolerance = 3;
    let selected = null;
    for (const row of doc.annotations) {
      const expected = flattenedNearest(row, point);
      assert.deepEqual(nearestOnPath(row, point), expected);
      if (expected.distance <= tolerance + row.strokeWidth / 2) selected = row.id;
    }
    assert.equal(hitTest(doc, point, tolerance), selected);
  }
  assert.deepEqual(nearestOnPath(doc.annotations[0], { x: 100, y: 100 }), { distance: 0, segment: 0, t: 0 });
});

test('brush chunk hit testing includes the connecting segment and uses points rather than the annotation box', () => {
  const points = Array.from({ length: 130 }, (_, i) => ({ x: i <= 64 ? 10 : 300, y: 80 }));
  const brush = { id: 'stroke', type: 'brush', x: 0, y: 0, width: 0, height: 0, points, strokeWidth: 4 };
  const doc = { annotations: [brush] };
  assert.equal(hitTest(doc, { x: 150, y: 82 }, 0), 'stroke', 'segment crosses the chunk boundary');
  assert.equal(hitTest(doc, { x: 150, y: 82.1 }, 0), null);
  assert.equal(hitTest(doc, { x: 10, y: 80 }, 0), 'stroke');
  assert.equal(hitTest(doc, { x: 300, y: 80 }, 0), 'stroke');
  assert.equal(hitTest({ annotations: [{ ...brush, points: [{ x: 10, y: 80 }] }] }, { x: 10, y: 82 }, 0), 'stroke');
  assert.equal(hitTest({ annotations: [{ ...brush, hidden: true }] }, { x: 150, y: 80 }, 0), null);
  assert.equal(hitTest({ annotations: [{ ...brush, locked: true }] }, { x: 150, y: 80 }, 0), null);
});

test('brush chunk filtering matches a full stroke reference across short, long, zero-length and hidden strokes', () => {
  let seed = 1559;
  const rand = n => { seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0; return seed % n; };
  function distance(point, a, b) {
    const dx = b.x - a.x, dy = b.y - a.y, squared = dx * dx + dy * dy;
    const t = squared ? Math.max(0, Math.min(1, ((point.x - a.x) * dx + (point.y - a.y) * dy) / squared)) : 0;
    return Math.hypot(point.x - (a.x + t * dx), point.y - (a.y + t * dy));
  }
  const doc = { annotations: Array.from({ length: 14 }, (_, i) => {
    const size = [1, 2, 63, 64, 65, 66, 129, 130, 500, 1000, 10000, 200, 300, 127][i];
    let x = rand(1000), y = rand(1000);
    const points = Array.from({ length: size }, () => {
      x = Math.max(0, Math.min(16384, x + rand(41) - 20));
      y = Math.max(0, Math.min(16384, y + rand(41) - 20));
      return { x, y };
    });
    return { id: 'stroke-' + i, type: 'brush', x: 0, y: 0, width: 0, height: 0,
      strokeWidth: 1 + rand(20), points, locked: i % 11 === 0, hidden: i % 13 === 0 };
  }) };
  const expected = (p, tolerance) => {
    for (let i = doc.annotations.length - 1; i >= 0; i--) {
      const row = doc.annotations[i];
      if (row.hidden || row.locked) continue;
      const radius = tolerance + row.strokeWidth / 2;
      if (row.points.length === 1 && Math.hypot(p.x - row.points[0].x, p.y - row.points[0].y) <= radius) return row.id;
      if (row.points.slice(1).some((b, index) => distance(p, row.points[index], b) <= radius)) return row.id;
    }
    return null;
  };
  for (let i = 0; i < 250; i++) {
    const a = doc.annotations[rand(doc.annotations.length)], p = a.points[rand(a.points.length)], tolerance = rand(30) / 2;
    const point = i % 3 === 0 ? { x: rand(16384), y: rand(16384) }
      : { x: p.x + (i % 3 === 1 ? 0 : a.strokeWidth / 2 + tolerance), y: p.y };
    assert.equal(hitTest(doc, point, tolerance), expected(point, tolerance), 'query ' + i);
  }
});

test('prepared cubic segments preserve endpoint tangent angles for directional caps', () => {
  const cases = [
    { type: 'line', x: 10, y: 20, width: 90, height: 0, points: [] },
    { type: 'arrow', x: 100, y: 140, width: -90, height: -30, points: [{ x: 60, y: 60 }, { x: 40, y: 155 }] },
    { type: 'line', x: 10, y: 20, width: 0, height: 0, points: [{ x: 10, y: 20 }] },
    { type: 'arrow', x: 10, y: 20, width: 90, height: 0, points: [{ x: 100, y: 20 }] },
  ];
  for (const path of cases) {
    const segments = pathSegments(path);
    for (const atStart of [true, false]) assert.equal(pathEndAngle(path, atStart, segments), pathEndAngle(path, atStart));
  }
});
