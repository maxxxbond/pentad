// Jelly surfaces: a surface attached to the bar or a screen edge deforms with its own speed and
// wobbles back when it lands, as if it were soft. One number drives it, `deform`: an underdamped
// spring whose target follows the surface's speed. While the surface moves fast it is stretched
// along its travel (deform > 0) and slightly thinner across it; when it stops the spring swings
// past rest (deform < 0), so it squashes for a moment and settles. The concave shoulders that join
// the surface to the bar follow the same number: they spread while the surface is pulled out, like
// the neck of a drop, and tighten a little on the squash.
//
// The deformation never moves the edge the surface is flush with (the bar seam, a screen edge), and
// it grows only into the transparent shadow room around the free edges, so no gap opens.

// [stiffness, damping] for unit mass: a damping ratio of about 0.2, so a landing shows one clear
// squash and a fainter swing back, settling in under a second. Stiffer or more damped springs track
// the smoothly decelerating spatial curve too closely and never squash at all.
export const jellySpring = Object.freeze([450, 9]);

export const jellyLimits = Object.freeze({
    gain: 0.0065,      // deform per unit of progress per second
    max: 0.06,         // the largest stretch, as a fraction of the surface's length
    across: 0.6,       // how much thinner (or wider) it gets across, per unit of stretch along
    shoulder: 20,      // px the shoulders spread at the largest stretch
    tighten: 0.3,      // the squash tightens the shoulders by at most this share of `shoulder`
    smoothing: 0.03,   // s, time constant of the speed estimate
});

const finite = value => Number.isFinite(Number(value)) ? Number(value) : 0;
const clamp = (value, low, high) => Math.min(high, Math.max(low, value));

// Exponentially smoothed speed from the last progress step, so one uneven frame does not jolt.
export function smoothSpeed(previous, from, to, dt, smoothing = jellyLimits.smoothing) {
    const frame = finite(dt);
    if (!(frame > 0)) return finite(previous);
    const sample = (finite(to) - finite(from)) / frame;
    const k = smoothing > 0 ? 1 - Math.exp(-frame / smoothing) : 1;
    return finite(previous) + (sample - finite(previous)) * k;
}

// The spring's target for a speed: a stretch, whichever way the surface travels.
export function deformTarget(speed, limits = jellyLimits) {
    return clamp(Math.abs(finite(speed)) * limits.gain, 0, limits.max);
}

// Extra shoulder size in px for a deform: spreads with the stretch, tightens on the squash, never
// more than `room` px (the free space beside the shoulder).
export function shoulderSpread(deform, room = Infinity, limits = jellyLimits) {
    const share = clamp(finite(deform) / limits.max, -limits.tighten, 1);
    const free = Number(room) > 0 ? Number(room) : 0;
    return Math.min(free, share * limits.shoulder);
}

// Scale factors for a deform on a surface `length` px long along its travel and `width` px across.
// The along stretch never reaches past `alongRoom` px and the across widening past `acrossRoom` px
// on each side; pass acrossRoom 0 for a surface that is flush across too (a full-height side panel)
// and it keeps its size across. Returns {along, across}.
export function jellyScale(deform, length, width, alongRoom, acrossRoom, limits = jellyLimits) {
    const d = clamp(finite(deform), -limits.max, limits.max);
    const l = Math.max(1, finite(length));
    const w = Math.max(1, finite(width));
    const along = 1 + Math.min(d, Math.max(0, finite(alongRoom)) / l);
    if (!(Number(acrossRoom) > 0)) return { along, across: 1 };
    const across = Math.min(1 - limits.across * (along - 1), 1 + 2 * Number(acrossRoom) / w);
    return { along, across };
}
