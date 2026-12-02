// Jelly surfaces: a surface attached to the bar or a screen edge is thrown out by a spring, deforms
// with its own speed and wobbles back when it lands, as if it were soft.
//
// Two springs drive it, both stepped by their exact solution (stepSpringExact), so the motion is the
// same at 60 Hz, at 144 Hz and across an uneven frame:
// - travel: the surface's progress from 0 (inside the bar) to 1 (open). It keeps its velocity when
//   it is turned around half way, so reopening a closing surface never jolts.
// - deform: an underdamped spring whose target follows the free edge's speed in px per second.
//   While the surface moves fast it is stretched along its travel (deform > 0) and slightly thinner
//   across it; when it stops the spring swings past rest (deform < 0), so it squashes once and
//   settles. A long surface moves more px per second than a short one and deforms more, as a larger
//   soft body would.
// The concave shoulders that join the surface to the bar follow the same number: they spread while
// the surface is pulled out, like the neck of a drop, and tighten a little on the squash.
//
// The deformation never moves the edge the surface is flush with (the bar seam, a screen edge), and
// it grows only into the transparent shadow room around the free edges, so no gap opens.
import { stepSpringExact } from "./spring.mjs";

// [stiffness, damping] for unit mass.
// Opening: a damping ratio of 0.8. Nine tenths of the way in about 120 ms, then under 2% past the end
// and back, landed within 0.35 s. Closing: a ratio of 0.9 and stiffer, so the free edge reaches the
// bar in about 0.16 s and arrives moving instead of creeping in.
export const travelSprings = Object.freeze({
    open: Object.freeze([640, 40]),
    close: Object.freeze([1500, 70]),
});

// The travel counts as landed this close to its end, in progress and in progress per second: under
// a pixel on a surface 600 px long, about a third of a second after it was summoned.
export const travelRest = Object.freeze({ distance: 0.0015, speed: 0.03 });

// A damping ratio of about 0.3: a landing shows one clear squash and one faint swing back, and the
// surface is still about two thirds of a second after it was summoned. Softer damping keeps
// wobbling under the pointer.
export const jellySpring = Object.freeze([440, 12]);

export const jellyLimits = Object.freeze({
    speed: 3000,       // px per second at which the stretch reaches three quarters of `max`
    max: 0.06,         // the largest stretch, as a fraction of the surface's length
    across: 0.5,       // how much thinner (or wider) it gets across, per unit of stretch along
    shoulder: 20,      // px the shoulders spread at the largest stretch
    tighten: 0.3,      // the squash tightens the shoulders by at most this share of `shoulder`
});

const finite = value => Number.isFinite(Number(value)) ? Number(value) : 0;
const clamp = (value, low, high) => Math.min(high, Math.max(low, value));

// One frame of travel towards `to` (1 opens, 0 closes), from `progress` moving at `velocity`
// (progress per second). Returns {progress, velocity, done}. An opening is done when it has settled
// on 1 after its overshoot; a closing is done as soon as the free edge reaches the bar.
export function stepTravel(progress, velocity, to, dt, springs = travelSprings) {
    const end = finite(to) > 0 ? 1 : 0;
    const spring = end ? springs.open : springs.close;
    const next = stepSpringExact(finite(progress), finite(velocity), end, spring[0], spring[1], dt);
    const landed = Math.abs(next.value - end) < travelRest.distance && Math.abs(next.velocity) < travelRest.speed;
    if (landed || (!end && next.value <= 0)) return { progress: end, velocity: 0, done: true };
    return { progress: next.value, velocity: next.velocity, done: false };
}

// The deform spring's target for a free edge moving at `speed` px per second: a stretch, whichever
// way the surface travels. It rises with the speed and levels off smoothly towards `max`.
export function deformTarget(speed, limits = jellyLimits) {
    return limits.max * Math.tanh(Math.abs(finite(speed)) / limits.speed);
}

// One frame of the deform spring: {value, velocity} towards the target for `speed`.
export function stepDeform(value, velocity, speed, dt, limits = jellyLimits) {
    return stepSpringExact(finite(value), finite(velocity), deformTarget(speed, limits), jellySpring[0], jellySpring[1], dt);
}

// Extra shoulder size in px for a deform: spreads with the stretch, tightens on the squash, never
// more than `room` px (the free space beside the shoulder).
export function shoulderSpread(deform, room = Infinity, limits = jellyLimits) {
    const share = clamp(finite(deform) / limits.max, -limits.tighten, 1);
    const free = Number(room) > 0 ? Number(room) : 0;
    return Math.min(free, share * limits.shoulder);
}

// Scale factors for a deform on a surface `length` px long along its travel and `width` px across.
// The along stretch never reaches past `alongRoom` px and the across change past `acrossRoom` px
// on each side; pass acrossRoom 0 for a surface that is flush across too (a full-height side panel)
// and it keeps its size across. Returns {along, across}.
export function jellyScale(deform, length, width, alongRoom, acrossRoom, limits = jellyLimits) {
    const d = clamp(finite(deform), -limits.max, limits.max);
    const l = Math.max(1, finite(length));
    const w = Math.max(1, finite(width));
    const along = 1 + Math.min(d, Math.max(0, finite(alongRoom)) / l);
    if (!(Number(acrossRoom) > 0)) return { along, across: 1 };
    const most = 2 * Number(acrossRoom) / w;
    const across = 1 + clamp(-limits.across * (along - 1), -most, most);
    return { along, across };
}
