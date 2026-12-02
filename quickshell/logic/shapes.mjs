// The shapes Pentad morphs between, as glyphs for shape-morph.mjs: lists of outlines in a unit
// box (0..1 on both axes, y down). They are constants on purpose: a morph is matched once per
// pair of glyphs and found again by identity.
import { circle, outlineMass, roundedPolygon, roundedRect } from "./shape-morph.mjs";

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

// The share of its box every character shape fills. Shapes are balanced by eye, not by their
// frame: each has this same area and its centre of area in the middle of the box, so a circle,
// a triangle and a square carry the same weight in a row, and a shape turns about its own
// middle. Equal frames would make the triangle look small and the square heavy.
export const characterArea = 0.44;

// An outline from corners and radii in any unit, sized to characterArea and centred on its area.
function balanced(points, radii) {
    const build = function (scale, dx, dy) {
        return roundedPolygon(points.map(function (p) { return [p[0] * scale + dx, p[1] * scale + dy]; }),
            radii.map(function (r) { return r * scale; }));
    };
    const scale = Math.sqrt(characterArea / outlineMass(build(1, 0, 0)).area);
    const mass = outlineMass(build(scale, 0, 0));
    return Object.freeze([build(scale, 0.5 - mass.x, 0.5 - mass.y)]);
}

// A regular polygon with `count` corners, rounded by `rounding` (the corner radius as a share of
// the distance from the centre to a corner).
function regular(count, rounding, turn = 0) {
    const points = [];
    for (let k = 0; k < count; k++) {
        const angle = (turn + 360 * k / count) * Math.PI / 180;
        points.push([Math.sin(angle), -Math.cos(angle)]);
    }
    return balanced(points, points.map(function () { return rounding; }));
}

// The shapes a typed character settles into: clean and symmetric. No two are the same figure
// turned, because each one leans by a random angle.
export const characterShapes = Object.freeze([
    Object.freeze([circle(0.5, 0.5, Math.sqrt(characterArea / Math.PI))]),
    regular(4, 0.42, 45),
    regular(5, 0.26),
    balanced([[0, 0], [1.7, 0], [1.7, 1], [0, 1]], [0.5, 0.5, 0.5, 0.5]),
    regular(6, 0.235, 30),
    regular(3, 0.235),
]);

// The shape for the character at a position. It depends on the position only, never on what
// was typed, and repeats after the last one.
export function characterShape(index) {
    const count = characterShapes.length;
    return characterShapes[((Math.trunc(Number(index) || 0) % count) + count) % count];
}

// How far a character's shape leans, in degrees either way.
export const characterTiltRange = 28;

// The lean of the shape at a position, in degrees: it looks random, differs from one `seed` to
// the next (a lock screen picks a new seed each time it appears) and, like the shape, never
// depends on what was typed.
export function characterTilt(index, seed = 0) {
    let h = (Math.trunc(Number(index) || 0) + 1) * 0x9e3779b1 ^ Math.imul(Math.trunc(Number(seed) || 0) + 1, 0x85ebca6b);
    h = Math.imul(h ^ (h >>> 16), 0x21f0aaad);
    h = Math.imul(h ^ (h >>> 15), 0x735a2d97);
    h = (h ^ (h >>> 15)) >>> 0;
    return (h / 0xffffffff * 2 - 1) * characterTiltRange;
}
