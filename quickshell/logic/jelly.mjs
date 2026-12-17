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
//
// That is the "jelly" style. `motionStyles` holds a second one, "smooth", for people who want the
// shell to feel composed rather than playful: the same machinery with no bounce anywhere. Every
// function here takes a style and falls back to jelly.
import { stepSpringExact } from "./spring.mjs";

// [stiffness, damping] for unit mass.
// Opening: a damping ratio of 0.84. Nine tenths of the way in about 90 ms, within half a percent of
// its place by 0.13 s, under 1% past the end and back (3 px on a 400 px card), landed within 0.26 s:
// a softer spring spends twice as long drifting its last few px into place. Closing: a ratio of 0.9 and stiffer, so the free edge reaches the
// bar in about 0.16 s and arrives moving instead of creeping in.
export const travelSprings = Object.freeze({
    open: Object.freeze([1296, 60]),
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

// Smooth: both travel springs are critically damped, so the surface glides to its place and stops
// without passing it. It is a little slower than jelly (nine tenths of the way in about 180 ms,
// landed in 0.4 s), which reads as weight. The deform spring is critically damped too and its
// limits are small: the shoulders open a little while the surface is pulled out and the free edge
// leads by a few px, then both ease back. Nothing swings below rest, so nothing squashes. The
// content fades in as the surface arrives (`reveal`), instead of riding in at full strength.
const smoothStyle = Object.freeze({
    travel: Object.freeze({ open: Object.freeze([484, 44]), close: Object.freeze([1600, 80]) }),
    spring: Object.freeze([900, 60]),
    limits: Object.freeze({ speed: 3000, max: 0.012, across: 0, shoulder: 8, tighten: 0 }),
    // The content is clear below the first number of travel and whole from the second on.
    reveal: Object.freeze([0.35, 0.9]),
    glide: Object.freeze({ lead: Object.freeze([560, 48]), trail: Object.freeze([420, 42]) }),
});

// Glide: a surface that hangs from the bar and follows the pointer from one place to the next (the
// bar's tooltip moving between icons). Its two side edges have springs of their own: the edge on the
// side it travels to leads, the other trails, so the surface stretches a little on the way and
// gathers up when it lands. Jelly's lead swings a few px past the target and back and its trail
// catches up late, so it pours across like a drop; smooth's edges are critically damped and almost
// equal, so it glides over and stops.
export const jellyGlide = Object.freeze({ lead: Object.freeze([640, 32]), trail: Object.freeze([340, 26]) });

export const motionStyles = Object.freeze({
    jelly: Object.freeze({ travel: travelSprings, spring: jellySpring, limits: jellyLimits, reveal: null, glide: jellyGlide }),
    smooth: smoothStyle,
});

// The style for a name; an unknown name moves like jelly.
export function motionStyle(name) {
    return Object.prototype.hasOwnProperty.call(motionStyles, name) ? motionStyles[name] : motionStyles.jelly;
}

const finite = value => Number.isFinite(Number(value)) ? Number(value) : 0;
const clamp = (value, low, high) => Math.min(high, Math.max(low, value));

// One frame of travel towards `to` (1 opens, 0 closes), from `progress` moving at `velocity`
// (progress per second). Returns {progress, velocity, done}. An opening is done when it has settled
// on 1 after any overshoot; a closing is done as soon as the free edge reaches the bar.
export function stepTravel(progress, velocity, to, dt, style = motionStyles.jelly) {
    const end = finite(to) > 0 ? 1 : 0;
    const spring = end ? style.travel.open : style.travel.close;
    const next = stepSpringExact(finite(progress), finite(velocity), end, spring[0], spring[1], dt);
    const near = Math.abs(next.value - end) < travelRest.distance;
    if ((end && near && Math.abs(next.velocity) < travelRest.speed) || (!end && (near || next.value <= 0)))
        return { progress: end, velocity: 0, done: true };
    return { progress: next.value, velocity: next.velocity, done: false };
}

// The deform spring's target for a free edge moving at `speed` px per second: a stretch, whichever
// way the surface travels. It rises with the speed and levels off smoothly towards `max`.
export function deformTarget(speed, limits = jellyLimits) {
    return limits.max * Math.tanh(Math.abs(finite(speed)) / limits.speed);
}

// One frame of the deform spring: {value, velocity} towards the target for `speed`.
export function stepDeform(value, velocity, speed, dt, style = motionStyles.jelly) {
    return stepSpringExact(finite(value), finite(velocity), deformTarget(speed, style.limits), style.spring[0], style.spring[1], dt);
}

// How visible the content is at a travel of 0..1: always whole for a style without `reveal`,
// otherwise an eased fade between its two marks.
export function contentReveal(travel, style = motionStyles.jelly) {
    if (!style.reveal) return 1;
    const x = clamp((finite(travel) - style.reveal[0]) / (style.reveal[1] - style.reveal[0]), 0, 1);
    return x * x * (3 - 2 * x);
}

// Extra shoulder size in px for a deform: spreads with the stretch, tightens on the squash, never
// more than `room` px (the free space beside the shoulder).
export function shoulderSpread(deform, room = Infinity, limits = jellyLimits) {
    const share = clamp(finite(deform) / limits.max, -limits.tighten, 1);
    const free = Number(room) > 0 ? Number(room) : 0;
    return Math.min(free, share * limits.shoulder) + 0;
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

// The glide counts as landed within a tenth of a px and a px per second on every edge.
export const glideRest = Object.freeze({ distance: 0.1, speed: 1 });

// One frame of a glide. `state` is {left, right, height} and their velocities {leftVelocity,
// rightVelocity, heightVelocity} in px and px per second, plus `lead`: 1 while the surface travels
// right, -1 while it travels left, 0 when it only changes size. `target` is {left, right, height}.
// The leading edge and the height use the lead spring, the trailing edge the trail spring. Returns
// the next state with `done` once every edge has landed, which puts them exactly on the target.
export function stepGlide(state, target, dt, style = motionStyles.jelly) {
    const glide = style.glide || jellyGlide;
    const lead = Math.sign(finite(state.lead));
    const leftSpring = lead > 0 ? glide.trail : glide.lead;
    const rightSpring = lead < 0 ? glide.trail : glide.lead;
    const l = stepSpringExact(finite(state.left), finite(state.leftVelocity), finite(target.left), leftSpring[0], leftSpring[1], dt);
    const r = stepSpringExact(finite(state.right), finite(state.rightVelocity), finite(target.right), rightSpring[0], rightSpring[1], dt);
    const h = stepSpringExact(finite(state.height), finite(state.heightVelocity), finite(target.height), glide.lead[0], glide.lead[1], dt);
    const landed = [[l, target.left], [r, target.right], [h, target.height]].every(([edge, end]) =>
        Math.abs(edge.value - finite(end)) < glideRest.distance && Math.abs(edge.velocity) < glideRest.speed);
    if (landed) return { left: finite(target.left), right: finite(target.right), height: finite(target.height),
        leftVelocity: 0, rightVelocity: 0, heightVelocity: 0, lead: 0, done: true };
    return { left: l.value, right: Math.max(r.value, l.value), height: Math.max(0, h.value),
        leftVelocity: l.velocity, rightVelocity: r.velocity, heightVelocity: h.velocity, lead, done: false };
}

// Which edge leads a glide from the current target to the next: towards the side the centre moves to,
// none when the centre stays (only the size changes).
export function glideLead(from, to) {
    const delta = (finite(to.left) + finite(to.right)) / 2 - (finite(from.left) + finite(from.right)) / 2;
    return Math.abs(delta) < 0.5 ? 0 : Math.sign(delta);
}
