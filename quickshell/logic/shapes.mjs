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
