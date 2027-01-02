import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import { capsuleGeometry, continuousCorner, attachedCapPath, attachedShoulderPath, attachedSurfaceGeometry, evenDashPeriod, surfaceGeometry, surfaceLength, notchGeometry, notchRowInset } from "../../quickshell/logic/continuous-corners.mjs";

test("matches the shipped two-segment SVG contour", () => {
  const svg = readFileSync(new URL("../../quickshell/assets/shapes/continuous-corner-symbolic.svg", import.meta.url), "utf8");
  const segments = svg.match(/L 18 0 C ([^C]+) C ([^L]+)/).slice(1).map((segment) => segment.trim().split(/\s+/).map(Number));
  const actual = [];
  continuousCorner({ curveTo: (...points) => actual.push(points) }, [18, 0], 14, [1, 0], [0, 1]);
  assert.equal(actual.length, 2);
  actual.forEach((segment, index) => segment.forEach((value, coordinate) => assert.ok(Math.abs(value - segments[index][coordinate]) < 1e-8)));
});

test("preserves C2 continuity for mirrored attached shoulders", () => {
  const segments = [];
  const radius = attachedSurfaceGeometry.shoulder;
  continuousCorner({ curveTo: (...points) => segments.push(points) }, [radius, 0], radius, [-1, 0], [0, 1]);
  const [first, second] = segments;
  for (const axis of [0, 1]) {
    assert.ok(Math.abs((first[4 + axis] - first[2 + axis]) - (second[axis] - first[4 + axis])) < 1e-8);
    assert.ok(Math.abs((first[4 + axis] - 2 * first[2 + axis] + first[axis]) - (second[2 + axis] - 2 * second[axis] + first[4 + axis])) < 1e-8);
  }
  assert.deepEqual(second.slice(-2), [0, radius]);
});

test("attached cap and shoulders keep the established six-coordinate cubic paths", () => {
  const cap = attachedCapPath(100, 25);
  assert.equal(cap, "M 0 0 L 100 0 C 100 3 100 14.000000000000002 94.5 19.5 C 89 25 78 25 75 25 L 25 25 C 22 25 10.999999999999998 25 5.5 19.5 C 0 14 0 3 0 0 Z");
  assert.equal(attachedShoulderPath(25, true), "M 26 0 L 0 0 C 3 0 14.000000000000002 0 19.5 5.5 C 25 11 25 22 25 25 L 26 25 Z");
  assert.equal(attachedShoulderPath(25, false), "M -1 0 L 25 0 C 22 0 10.999999999999998 0 5.5 5.5 C 0 11 0 22 0 25 L -1 25 Z");
});

test("attached path segments keep the one-pixel seam at zero and fractional dimensions", () => {
  for (const [width, height] of [[0, 0], [1, 1], [12.5, 23.75], [360, 88], [1280, 720]]) {
    const { bodyWidth, radius, shoulder } = surfaceGeometry(width, height, 32, 32);
    const cap = attachedCapPath(bodyWidth, radius);
    const left = attachedShoulderPath(shoulder, true);
    const right = attachedShoulderPath(shoulder, false);
    assert.ok(cap.startsWith(`M 0 0 L ${bodyWidth} 0 C `));
    assert.ok(left.startsWith(`M ${shoulder + 1} 0 L 0 0 C `));
    assert.ok(left.endsWith(` L ${shoulder + 1} ${shoulder} Z`));
    assert.ok(right.startsWith(`M -1 0 L ${shoulder} 0 C `));
    assert.ok(right.endsWith(` L -1 ${shoulder} Z`));
    for (const [path, count] of [[cap, 4], [left, 2], [right, 2]]) {
      const curves = [...path.matchAll(/C ([^CLZ]+)/g)];
      assert.equal(curves.length, count);
      assert.ok(curves.every((curve) => {
        const points = curve[1].trim().split(/\s+/).map(Number);
        return points.length === 6 && points.every(Number.isFinite);
      }));
    }
  }
});

test("rejects invalid corner geometry", () => {
  assert.throws(() => continuousCorner({}, [0, 0], 1, [1, 0], [0, 1]), TypeError);
  assert.throws(() => continuousCorner({ curveTo() {} }, [0, NaN], 1, [1, 0], [0, 1]), TypeError);
  assert.throws(() => continuousCorner({ curveTo() {} }, [0, 0], -1, [1, 0], [0, 1]), TypeError);
});

test("bar attachment fits shoulders and bottom corners below the bar", () => {
  const g = surfaceGeometry(360, 88, 32, 32, 40);
  assert.equal(g.join, 40);
  assert.equal(g.radius, 24);
  assert.equal(g.shoulder, 24);
  assert.equal(g.bodyWidth, 312);
  assert.ok(g.path.includes("L 360 40 C"));
});

test("attached contours never cross themselves at narrow or short sizes", () => {
  for (const width of [8, 24, 64, 360, 508]) {
    for (const height of [8, 24, 40, 88, 400]) {
      for (const join of [0, 20, 40, 120]) {
        const g = surfaceGeometry(width, height, 32, 32, join);
        assert.ok(g.bodyWidth >= 2 * g.radius - 1e-8);
        assert.ok(g.join + g.shoulder + g.radius <= height + 1e-8);
        assert.ok(Math.abs(g.radius - g.shoulder) < 1e-8);
        const values = g.path.match(/-?\d+(?:\.\d+)?(?:e[+-]?\d+)?/gi).map(Number);
        values.forEach((value, i) => assert.ok(value >= -1e-8 && value <= (i % 2 === 0 ? width : height) + 1e-8));
      }
    }
  }
});

test("empty and square surfaces retain valid geometry", () => {
  assert.equal(surfaceGeometry(0, 80, 32, 32).path, "");
  assert.equal(surfaceGeometry(80, 0, 32, 32).path, "");
  assert.equal(surfaceGeometry(80, 40, 0).radius, 0);
  assert.ok(surfaceGeometry(80, 40, 0).path.endsWith(" Z"));
  assert.throws(() => surfaceGeometry(80, NaN, 32, 32), TypeError);
});

test("measures the contour a dashed rim follows", () => {
  assert.equal(surfaceLength(100, 60, 0), 320);
  const rounded = surfaceLength(100, 60, 10);
  // A continuous corner runs a little longer than a circular quarter arc of the same radius.
  assert.ok(rounded > 320 - 80 + 4 * Math.PI * 10 / 2);
  assert.ok(rounded < 320);
  assert.equal(surfaceLength(40, 20, 30), surfaceLength(40, 20, 10));
  assert.equal(surfaceLength(0, 20, 4), 0);
});

test("stretches the dash period so whole dashes close the rim", () => {
  assert.equal(evenDashPeriod(100, 14), 100 / 7);
  assert.equal(evenDashPeriod(10, 14), 10);
  assert.equal(evenDashPeriod(0, 14), 14);
  assert.equal(evenDashPeriod(100, 0), 0);
});

test("draws a true capsule with semicircular ends for pill-shaped rims", () => {
  const pill = capsuleGeometry(100, 20);
  assert.equal(pill.path, "M 10 0 L 90 0 A 10 10 0 0 1 90 20 L 10 20 A 10 10 0 0 1 10 0 Z");
  assert.ok(Math.abs(pill.length - (160 + 2 * Math.PI * 10)) < 1e-9);
  const tall = capsuleGeometry(20, 60);
  assert.ok(Math.abs(tall.length - (80 + 2 * Math.PI * 10)) < 1e-9);
  assert.deepEqual(capsuleGeometry(0, 10), { path: "", length: 0 });
});

test("notch: the tab's joins share the centre of the neighbouring item's corner", () => {
  // A 32 px item, 8 px from its neighbours and 8 px above the card: joins of 16 + 8.
  const g = notchGeometry(520, 300, 20, 200, 120, 32, 8);
  assert.equal(g.cardTop, 40);
  assert.equal(g.joinLeft, 24);
  assert.equal(g.joinRight, 24);
  assert.match(g.path, /^M 200 16 C /);
  assert.match(g.path, / L 320 16 C /);
  assert.match(g.path, / L 176 40 C /);
  assert.doesNotMatch(g.path, /NaN/);
});

test("notch: a tab near a side shrinks its join, then the card's top corner; flush runs straight", () => {
  const near = notchGeometry(520, 300, 20, 30, 120, 32, 8);
  assert.equal(near.joinLeft, 24);
  assert.match(near.path, / L 0 46 C /);
  const flush = notchGeometry(520, 300, 20, 0, 120, 32, 8);
  assert.equal(flush.joinLeft, 0);
  assert.match(flush.path, / L 0 40 L 0 40 L 0 16 Z$/);
  assert.equal(notchRowInset(20, 32, 8), 44);
  assert.equal(notchGeometry(520, 30, 20, 0, 100, 32, 8).path, "");
  assert.throws(() => notchGeometry(520, 300, 20, 0, -1, 32, 8), TypeError);
});
