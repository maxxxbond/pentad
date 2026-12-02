// The shapes Pentad morphs between, as glyphs for shape-morph.mjs: lists of outlines in a unit
// box (0..1 on both axes, y down). They are constants on purpose: a morph is matched once per
// pair of glyphs and found again by identity.
import { circle, roundedPolygon, roundedRect } from "./shape-morph.mjs";

function scaled(points, grid) {
    return points.map(function (p) { return [p[0] / grid, p[1] / grid]; });
}

// Play and pause on the 960 grid of the media icons they stand in for, so they sit where the
// other transport icons sit. The triangle is cut down the middle (the halves overlap by a hair
// so no seam shows) and each half becomes one bar; its tip is two corners, so the right bar's
// two outer corners both grow out of it.
const grid = 960;
const tip = 40 / grid;
const bar = 72 / grid;

export const play = Object.freeze([
    roundedPolygon(scaled([[336, 213], [484, 309.1], [484, 650.9], [336, 747]], grid), [tip, 0, 0, tip]),
    roundedPolygon(scaled([[480, 306.5], [713.6, 458.3], [713.6, 501.7], [480, 653.5]], grid), [0, tip, tip, 0]),
]);

export const pause = Object.freeze([
    roundedRect(228 / grid, 228 / grid, 168 / grid, 504 / grid, bar),
    roundedRect(564 / grid, 228 / grid, 168 / grid, 504 / grid, bar),
]);

// A dot: the shape something has before it becomes anything else.
export const dot = Object.freeze([circle(0.5, 0.5, 0.3)]);

// A regular polygon with rounded corners: `count` corners at `reach` from the centre, the first
// one `turn` degrees clockwise from straight up.
function regular(count, reach, radius, turn = 0, cy = 0.5) {
    const points = [];
    for (let k = 0; k < count; k++) {
        const angle = (turn + 360 * k / count) * Math.PI / 180;
        points.push([0.5 + reach * Math.sin(angle), cy - reach * Math.cos(angle)]);
    }
    return Object.freeze([roundedPolygon(points, radius)]);
}

// The shapes a typed character settles into: clean, symmetric and of about the same weight, so
// a row of them reads as one line. The pentagon and the triangle sit a little low, where their
// weight is, so they look centred.
export const characterShapes = Object.freeze([
    Object.freeze([circle(0.5, 0.5, 0.48)]),
    Object.freeze([roundedRect(0.06, 0.06, 0.88, 0.88, 0.26)]),
    regular(5, 0.54, 0.14, 0, 0.53),
    regular(4, 0.56, 0.14),
    regular(6, 0.52, 0.12, 30),
    regular(3, 0.66, 0.16, 0, 0.6),
]);

// The shape for the character at a position. It depends on the position only, never on what
// was typed, and repeats after the last one.
export function characterShape(index) {
    const count = characterShapes.length;
    return characterShapes[((Math.trunc(Number(index) || 0) % count) + count) % count];
}
