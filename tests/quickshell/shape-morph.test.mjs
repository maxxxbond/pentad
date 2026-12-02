import test from "node:test";
import assert from "node:assert/strict";
import { circle, glyphPath, morph, outlineMass, morphPath, morphSprings, roundedPolygon, roundedRect, flowStretch } from "../../quickshell/logic/shape-morph.mjs";
import { characterArea, characterShape, characterShapes, characterTilt, characterTiltRange, dot, pause, play } from "../../quickshell/logic/shapes.mjs";

// The outlines of a path as lists of cubics [x0, y0, x1, y1, x2, y2, x3, y3].
function outlines(path) {
    return path.split("Z").filter(Boolean).map(function (part) {
        const [start, ...curves] = part.slice(1).split("C").map(function (piece) { return piece.split(" ").map(Number); });
        let from = start;
        return curves.map(function (curve) {
            const cubic = [...from, ...curve];
            from = curve.slice(4);
            return cubic;
        });
    });
}

function sample(cubics, steps = 16) {
    const points = [];
    for (const c of cubics) {
        for (let i = 0; i < steps; i++) {
            const t = i / steps;
            const m = 1 - t;
            points.push([m * m * m * c[0] + 3 * m * m * t * c[2] + 3 * m * t * t * c[4] + t * t * t * c[6],
                m * m * m * c[1] + 3 * m * m * t * c[3] + 3 * m * t * t * c[5] + t * t * t * c[7]]);
        }
    }
    return points;
}

function area(points) {
    let sum = 0;
    for (let i = 0; i < points.length; i++) {
        const p = points[i];
        const q = points[(i + 1) % points.length];
        sum += p[0] * q[1] - q[0] * p[1];
    }
    return Math.abs(sum) / 2;
}

function closed(cubics, slack = 0.011) {
    return cubics.every(function (cubic, index) {
        const next = cubics[(index + 1) % cubics.length];
        return Math.abs(cubic[6] - next[0]) <= slack && Math.abs(cubic[7] - next[1]) <= slack;
    });
}

test("a square rounded all the way is a circle", function () {
    const points = sample(circle(50, 50, 40).cubics);
    for (const p of points) assert.ok(Math.abs(Math.hypot(p[0] - 50, p[1] - 50) - 40) < 0.02, String(p));
    assert.equal(circle(50, 50, 40).features.length, 4);
});

test("a radius too large for its edges shrinks to a capsule that stays in the box", function () {
    const capsule = roundedRect(0, 0, 200, 100, 500);
    for (const p of sample(capsule.cubics)) {
        assert.ok(p[0] >= -1e-9 && p[0] <= 200 + 1e-9 && p[1] >= -1e-9 && p[1] <= 100 + 1e-9, String(p));
    }
    const expected = 100 * 100 + Math.PI * 50 * 50;
    assert.ok(Math.abs(area(sample(capsule.cubics)) - expected) / expected < 0.002);
});

test("a sharp corner still has a curve of its own, and a polygon needs three distinct corners", function () {
    const triangle = roundedPolygon([[0, 0], [100, 0], [0, 100]], 0);
    assert.equal(triangle.features.length, 3);
    assert.ok(Math.abs(area(sample(triangle.cubics)) - 5000) < 5);
    assert.throws(function () { roundedPolygon([[0, 0], [1, 1]]); }, TypeError);
    assert.throws(function () { roundedPolygon([[0, 0], [0, 0], [1, 1]]); }, TypeError);
});

test("a morph starts as the first glyph and ends as the second", function () {
    const from = [roundedRect(10, 10, 80, 80, 8)];
    const to = [circle(50, 50, 30)];
    const pair = morph(from, to);
    const start = outlines(morphPath(pair, 0, 1));
    const end = outlines(morphPath(pair, 1, 1));
    assert.equal(start.length, 1);
    assert.equal(start[0].length, end[0].length);
    assert.ok(Math.abs(area(sample(start[0])) - area(sample(from[0].cubics))) < 2);
    assert.ok(Math.abs(area(sample(end[0])) - Math.PI * 900) < 3);
    for (const p of sample(end[0])) assert.ok(Math.abs(Math.hypot(p[0] - 50, p[1] - 50) - 30) < 0.05, String(p));
});

test("every frame of a morph is one closed outline, also past the ends", function () {
    const pair = morph(dot, characterShape(2));
    for (const mix of [-0.1, 0, 0.25, 0.5, 0.75, 1, 1.1]) {
        const [outline] = outlines(morphPath(pair, mix, 100));
        assert.ok(closed(outline), "open at " + mix);
        assert.ok(outline.flat().every(Number.isFinite));
    }
});

test("corners travel to corners: a square grows into a larger square through squares", function () {
    const small = [roundedRect(40, 40, 20, 20, 2)];
    const large = [roundedRect(10, 10, 80, 80, 8)];
    const [middle] = outlines(morphPath(morph(small, large), 0.5, 1));
    const points = sample(middle);
    // Halfway the outline is the square in between: 50 wide with corners of radius 5.
    const expected = 50 * 50 - (4 - Math.PI) * 25;
    assert.ok(Math.abs(area(points) - expected) / expected < 0.01, String(area(points)));
    for (const p of points) assert.ok(p[0] > 24.9 && p[0] < 75.1 && p[1] > 24.9 && p[1] < 75.1, String(p));
});

test("a turned copy morphs by the short way round, without folding over itself", function () {
    const a = [roundedPolygon([[50, 5], [95, 50], [50, 95], [5, 50]], 4)];
    const b = [roundedPolygon([[62, 7], [93, 62], [38, 93], [7, 38]], 4)];
    const [middle] = outlines(morphPath(morph(a, b), 0.5, 1));
    // A fold would lose area; a short turn keeps almost all of it.
    assert.ok(area(sample(middle)) > 0.9 * area(sample(a[0].cubics)));
});

test("a match is computed once per pair of glyphs", function () {
    assert.equal(morph(play, pause), morph(play, pause));
    assert.notEqual(morph(play, pause), morph(pause, play));
});

test("glyphs with a different number of outlines do not morph", function () {
    assert.throws(function () { morph(play, dot); }, TypeError);
    assert.throws(function () { morph([], []); }, TypeError);
});

test("play and pause morph half by half and stay mirrored top to bottom", function () {
    assert.equal(play.length, 2);
    assert.equal(pause.length, 2);
    const pair = morph(play, pause);
    for (const mix of [0, 0.3, 0.6, 1]) {
        const parts = outlines(morphPath(pair, mix, 960));
        assert.equal(parts.length, 2);
        for (const part of parts) {
            assert.ok(closed(part));
            const points = sample(part);
            const top = Math.min(...points.map(function (p) { return p[1]; }));
            const bottom = Math.max(...points.map(function (p) { return p[1]; }));
            assert.ok(Math.abs((top + bottom) / 2 - 480) < 1, "not centred at " + mix + ": " + top + " " + bottom);
        }
    }
    // At rest the glyphs are the icons they replace: the triangle spans 336..714, the bars 228..732.
    const xs = outlines(glyphPath(play, 960)).flatMap(function (part) { return sample(part).map(function (p) { return p[0]; }); });
    assert.ok(Math.abs(Math.min(...xs) - 336) < 1 && Math.abs(Math.max(...xs) - 714) < 3, Math.min(...xs) + " " + Math.max(...xs));
    const bars = outlines(glyphPath(pause, 960)).flatMap(function (part) { return sample(part); });
    assert.ok(Math.abs(Math.min(...bars.map(function (p) { return p[1]; })) - 228) < 0.5);
    assert.ok(Math.abs(Math.max(...bars.map(function (p) { return p[0]; })) - 732) < 0.5);
});

test("the character shapes are balanced by area and centred on it, not on their frame", function () {
    assert.equal(characterShapes.length, 6);
    for (const glyph of characterShapes) {
        assert.equal(glyph.length, 1);
        const mass = outlineMass(glyph[0]);
        assert.ok(Math.abs(mass.area - characterArea) / characterArea < 0.01, String(mass.area));
        assert.ok(Math.abs(mass.x - 0.5) < 0.005 && Math.abs(mass.y - 0.5) < 0.005, mass.x + " " + mass.y);
        for (const p of sample(glyph[0].cubics)) assert.ok(p[0] >= 0 && p[0] <= 1 && p[1] >= 0 && p[1] <= 1, String(p));
    }
    assert.equal(new Set(characterShapes.map(function (glyph) { return glyphPath(glyph, 100); })).size, 6);
    // Equal weight means unequal frames: the triangle stands taller than the circle is wide.
    const height = function (glyph) {
        const ys = sample(glyph[0].cubics).map(function (p) { return p[1]; });
        return Math.max(...ys) - Math.min(...ys);
    };
    assert.ok(height(characterShapes[5]) > height(characterShapes[0]));
    assert.ok(height(characterShapes[1]) < height(characterShapes[0]));
});

test("every character shape grows out of the dot as one closed outline", function () {
    for (const glyph of characterShapes) {
        const [outline] = outlines(morphPath(morph(dot, glyph), 0.5, 100));
        assert.ok(closed(outline));
        assert.ok(area(sample(outline)) > 0);
    }
});

test("the shape depends on the position only and repeats after the last", function () {
    assert.equal(characterShape(0), characterShapes[0]);
    assert.equal(characterShape(7), characterShapes[1]);
    assert.equal(characterShape(-1), characterShapes[5]);
    assert.equal(characterShape("x"), characterShapes[0]);
});

test("the springs follow Material's expressive spatial tokens and the leading edge is the quicker one", function () {
    assert.deepEqual([...morphSprings.shape], [800, 34]);
    assert.deepEqual([...morphSprings.calm], [380, 31]);
    assert.ok(morphSprings.lead[0] > morphSprings.trail[0]);
    // Neither edge of a flowing marker may ring: both are close to critically damped.
    for (const [stiffness, damping] of [morphSprings.lead, morphSprings.trail]) {
        const ratio = damping / (2 * Math.sqrt(stiffness));
        assert.ok(ratio >= 0.8 && ratio <= 1, String(ratio));
    }
});

test("a marker's stretch is how much longer than itself it has become", function () {
    assert.equal(flowStretch(10, 38, 28), 0);
    assert.equal(flowStretch(10, 66, 28), 1);
    assert.equal(flowStretch(0, 10, 0), 0);
});

test("a shape's lean looks random, stays in range and changes with the seed", function () {
    const leans = Array.from({ length: 200 }, function (_, index) { return characterTilt(index, 7); });
    for (const lean of leans) assert.ok(Math.abs(lean) <= characterTiltRange, String(lean));
    assert.equal(characterTilt(3, 7), characterTilt(3, 7));
    assert.ok(new Set(leans.map(function (lean) { return Math.round(lean); })).size > 30);
    // Both directions and both halves of the range are used, and neighbours do not lean alike.
    assert.ok(leans.some(function (lean) { return lean > characterTiltRange / 2; }));
    assert.ok(leans.some(function (lean) { return lean < -characterTiltRange / 2; }));
    const mean = leans.reduce(function (sum, lean) { return sum + lean; }, 0) / leans.length;
    assert.ok(Math.abs(mean) < 5, String(mean));
    const other = Array.from({ length: 200 }, function (_, index) { return characterTilt(index, 8); });
    assert.ok(leans.filter(function (lean, index) { return Math.abs(lean - other[index]) > 1; }).length > 150);
});
