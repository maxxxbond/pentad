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

// One outer facet of the Pentad stone (the top one of the logo's five, on a pentagon of
// circumradius 1 centred on 0,0), with its corner radii. The logo's facets are this piece
// turned in steps of 72°.
const facet = Object.freeze({
    points: Object.freeze([[-0.4439, -0.6775], [0, -1], [0.4439, -0.6775], [-0.372, -0.2513]]),
    radii: Object.freeze([0.07, 0.22, 0.07, 0.07]),
});

function facetGlyph(step) {
    const count = facet.points.length;
    let cx = 0;
    let cy = 0;
    for (const p of facet.points) {
        cx += p[0] / count;
        cy += p[1] / count;
    }
    let reach = 0;
    for (const p of facet.points) reach = Math.max(reach, Math.hypot(p[0] - cx, p[1] - cy));
    // The facet's own centre goes to the middle of the box and its farthest corner to the edge.
    const scale = 0.5 / reach;
    const angle = step * 72 * Math.PI / 180;
    const cos = Math.cos(angle);
    const sin = Math.sin(angle);
    const points = facet.points.map(function (p) {
        const x = (p[0] - cx) * scale;
        const y = (p[1] - cy) * scale;
        return [0.5 + x * cos - y * sin, 0.5 + x * sin + y * cos];
    });
    return Object.freeze([roundedPolygon(points, facet.radii.map(function (r) { return r * scale; }))]);
}

// The five facets in the order they go round the stone, each centred in its own box: five of
// them in a row are the five pieces of the logo.
export const gemFacets = Object.freeze([0, 1, 2, 3, 4].map(facetGlyph));

export function gemFacet(index) {
    const count = gemFacets.length;
    return gemFacets[((Math.trunc(Number(index) || 0) % count) + count) % count];
}
