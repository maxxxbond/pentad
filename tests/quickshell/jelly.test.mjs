import test from "node:test";
import assert from "node:assert/strict";
import { contentReveal, deformTarget, glideLead, stepGlide, jellyLimits, jellyScale, jellySpring, motionStyle, motionStyles, shoulderSpread, stepDeform, stepTravel, travelSprings } from "../../quickshell/logic/jelly.mjs";
import { motionStyles as styleNames } from "../../quickshell/logic/theme.mjs";

// Runs a surface `length` px long the way the surface host does, at `hz` frames per second:
// `events` is a list of [seconds, to]. Returns one {t, progress, velocity, deform} per frame.
function simulate(events, { hz = 60, length = 400, seconds = 1.5, style = motionStyles.jelly } = {}) {
    const dt = 1 / hz;
    const queue = events.slice();
    let to = 0, moving = false, progress = 0, velocity = 0, deform = 0, rate = 0;
    const out = [];
    for (let frame = 0; frame < Math.round(seconds * hz); frame++) {
        while (queue.length && queue[0][0] <= frame * dt + 1e-9) { to = queue.shift()[1]; moving = true; }
        if (moving) {
            const next = stepTravel(progress, velocity, to, dt, style);
            ({ progress, velocity } = next);
            moving = !next.done;
        }
        ({ value: deform, velocity: rate } = stepDeform(deform, rate, velocity * length, dt, style));
        out.push({ t: (frame + 1) * dt, progress, velocity, deform, moving });
    }
    return out;
}
const at = (run, seconds) => run.reduce((best, frame) => Math.abs(frame.t - seconds) < Math.abs(best.t - seconds) ? frame : best);

test("an opening is thrown out fast, passes its place a little and lands exactly on it", () => {
    const run = simulate([[0, 1]]);
    assert.ok(at(run, 0.15).progress > 0.85, "most of the way within 150 ms");
    const peak = Math.max(...run.map(frame => frame.progress));
    assert.ok(peak > 1.005 && peak < 1.03, `overshoot ${peak}`);
    const landed = run.find(frame => !frame.moving);
    assert.ok(landed.t < 0.36, `landed at ${landed.t}`);
    assert.equal(landed.progress, 1);
    assert.equal(landed.velocity, 0);
    // It starts from rest and gathers speed, instead of jumping to its top speed in the first frame.
    const fine = simulate([[0, 1]], { hz: 240 });
    const top = Math.max(...fine.map(frame => frame.velocity));
    assert.ok(fine[0].velocity < top / 3, `first frame ${fine[0].velocity}, top ${top}`);
});

test("a closing reaches the bar quickly, never passes it and ends there", () => {
    const run = simulate([[0, 1], [0.6, 0]]);
    const closed = run.find(frame => frame.t > 0.6 && !frame.moving);
    assert.ok(closed.t - 0.6 < 0.2, `closed after ${closed.t - 0.6}`);
    assert.equal(closed.progress, 0);
    assert.ok(run.every(frame => frame.progress >= 0));
    assert.ok(travelSprings.close[0] > travelSprings.open[0], "leaving is brisker than arriving");
});

test("turning around half way keeps the speed, so the surface never jolts", () => {
    const hz = 144;
    const run = simulate([[0, 1], [0.06, 0], [0.1, 1]], { hz });
    for (const moment of [0.06, 0.1]) {
        const i = run.findIndex(frame => frame.t > moment + 1e-9);
        const jump = Math.abs(run[i].velocity - run[i - 1].velocity);
        assert.ok(jump < 2, `speed changed by ${jump} per second in one frame at ${moment}s`);
    }
    assert.equal(run[run.length - 1].progress, 1);
});

test("the motion is the same at 60 Hz, at 144 Hz and across uneven frames", () => {
    const slow = simulate([[0, 1]], { hz: 60 });
    const fast = simulate([[0, 1]], { hz: 144 });
    for (const moment of [0.05, 0.1, 0.2, 0.3, 0.45]) {
        const a = at(slow, moment), b = at(fast, moment + (a.t - moment));
        // The frames nearest a moment are up to 3.5 ms apart; compare the fast run at the slow frame's time.
        const nearest = fast.reduce((best, frame) => Math.abs(frame.t - a.t) < Math.abs(best.t - a.t) ? frame : best);
        assert.ok(Math.abs(a.progress - nearest.progress) < 0.03, `progress at ${moment}s: ${a.progress} vs ${nearest.progress}`);
        assert.ok(Math.abs(a.deform - nearest.deform) < 0.006, `deform at ${moment}s: ${a.deform} vs ${nearest.deform}`);
        assert.ok(b);
    }
    // The travel alone is exact: one long frame lands where two short ones do.
    const once = stepTravel(0.2, 3, 1, 1 / 60);
    const half = stepTravel(0.2, 3, 1, 1 / 120);
    const twice = stepTravel(half.progress, half.velocity, 1, 1 / 120);
    assert.ok(Math.abs(once.progress - twice.progress) < 1e-12);
    assert.ok(Math.abs(once.velocity - twice.velocity) < 1e-9);
});

test("the target is a bounded stretch whichever way the surface moves", () => {
    assert.equal(deformTarget(0), 0);
    assert.equal(deformTarget(3000), deformTarget(-3000));
    assert.ok(deformTarget(1500) > 0 && deformTarget(1500) < deformTarget(3000));
    assert.ok(deformTarget(1e7) <= jellyLimits.max && deformTarget(1e7) > 0.99 * jellyLimits.max);
    assert.equal(deformTarget(NaN), 0);
});

test("an opening stretches, then squashes once on landing and settles", () => {
    const d = simulate([[0, 1]]).map(frame => frame.deform);
    const peak = Math.max(...d);
    const trough = Math.min(...d);
    assert.ok(peak > 0.03, `peak ${peak}`);
    assert.ok(trough < -0.01, `trough ${trough}`);
    assert.ok(trough > -peak / 2, "the squash is much smaller than the stretch");
    assert.ok(d.indexOf(peak) < d.indexOf(trough));
    const rebound = Math.max(...d.slice(d.indexOf(trough)));
    assert.ok(rebound < -trough / 2, "each swing is less than half the one before");
    assert.ok(Math.abs(d[Math.round(0.9 * 60)]) < 2e-3, "still within 0.9 s");
    assert.ok(jellySpring[1] / (2 * Math.sqrt(jellySpring[0])) < 0.5, "underdamped");
});

test("a longer surface moves faster in px and deforms more", () => {
    const peak = length => Math.max(...simulate([[0, 1]], { length }).map(frame => frame.deform));
    assert.ok(peak(150) < peak(400) && peak(400) < peak(900));
    assert.ok(peak(150) > 0.01);
});

test("shoulders spread with the stretch, tighten a little on the squash, and stay in their room", () => {
    assert.equal(shoulderSpread(0), 0);
    assert.equal(shoulderSpread(jellyLimits.max), jellyLimits.shoulder);
    assert.equal(shoulderSpread(1), jellyLimits.shoulder);
    assert.equal(shoulderSpread(-1), -jellyLimits.tighten * jellyLimits.shoulder);
    assert.equal(shoulderSpread(jellyLimits.max, 5), 5);
    assert.equal(shoulderSpread(jellyLimits.max, -3), 0);
});

test("the scale keeps the deformation inside the shadow room", () => {
    const rest = jellyScale(0, 400, 440, 32, 32);
    assert.deepEqual(rest, { along: 1, across: 1 });
    const stretched = jellyScale(jellyLimits.max, 400, 440, 32, 32);
    assert.ok(stretched.along > 1 && stretched.across < 1);
    assert.ok((stretched.along - 1) * 400 <= 32 + 1e-9);
    const tight = jellyScale(jellyLimits.max, 400, 440, 4, 32);
    assert.ok(Math.abs((tight.along - 1) * 400 - 4) < 1e-9);
    const squashed = jellyScale(-jellyLimits.max, 400, 440, 32, 32);
    assert.ok(squashed.along < 1 && squashed.across > 1);
    assert.ok((squashed.across - 1) * 440 / 2 <= 32 + 1e-9);
    const narrow = jellyScale(jellyLimits.max, 400, 440, 32, 2);
    assert.ok(Math.abs((1 - narrow.across) * 440 / 2 - 2) < 1e-9, "the thinning is bounded by the room too");
    for (const deform of [jellyLimits.max, -jellyLimits.max]) {
        const flush = jellyScale(deform, 400, 900, 32, 0);
        assert.equal(flush.across, 1, "a surface flush across keeps its size across");
    }
});

test("every style the theme accepts has its motion, and an unknown name moves like jelly", () => {
    assert.deepEqual(Object.keys(motionStyles).sort(), [...styleNames].sort());
    assert.equal(motionStyle("smooth"), motionStyles.smooth);
    assert.equal(motionStyle("nothing"), motionStyles.jelly);
    assert.equal(motionStyle(undefined), motionStyles.jelly);
    assert.equal(motionStyle("toString"), motionStyles.jelly);
});

test("the smooth style glides in without passing its place, squashing or swinging", () => {
    const style = motionStyles.smooth;
    const run = simulate([[0, 1], [0.8, 0]], { style, hz: 144 });
    const opening = run.filter(frame => frame.t <= 0.8);
    assert.ok(opening.every(frame => frame.progress <= 1), "never past its place");
    assert.ok(opening.every((frame, i) => i === 0 || frame.progress >= opening[i - 1].progress), "never back");
    assert.ok(at(run, 0.2).progress > 0.9, "still prompt");
    const landed = opening.find(frame => !frame.moving);
    assert.ok(landed && landed.t < 0.45 && landed.progress === 1, `landed at ${landed && landed.t}`);
    assert.ok(run.every(frame => frame.deform > -1e-6), "nothing squashes");
    const peak = Math.max(...run.map(frame => frame.deform));
    assert.ok(peak > 0.003 && peak <= style.limits.max, `a small lead, ${peak}`);
    const closed = run.find(frame => frame.t > 0.8 && frame.progress === 0);
    assert.ok(closed && closed.t - 0.8 < 0.25 && !closed.moving, `closed after ${closed && closed.t - 0.8}`);
    assert.ok(run.every(frame => frame.progress >= 0));
    const scale = jellyScale(style.limits.max, 400, 440, 32, 32, style.limits);
    assert.equal(scale.across, 1, "it keeps its width");
    assert.equal(shoulderSpread(-1, 32, style.limits), 0, "the shoulders never tighten");
    assert.equal(shoulderSpread(1, 32, style.limits), style.limits.shoulder);
});

test("content fades in with the smooth style and is always whole with jelly", () => {
    for (const travel of [0, 0.2, 0.6, 1]) assert.equal(contentReveal(travel), 1);
    const style = motionStyles.smooth;
    assert.equal(contentReveal(0, style), 0);
    assert.equal(contentReveal(style.reveal[0], style), 0);
    assert.equal(contentReveal(style.reveal[1], style), 1);
    assert.equal(contentReveal(1, style), 1);
    const middle = contentReveal((style.reveal[0] + style.reveal[1]) / 2, style);
    assert.ok(Math.abs(middle - 0.5) < 1e-9);
    assert.equal(contentReveal(NaN, style), 0);
});

// A bar tooltip 96 px wide gliding from one icon to the next one 40 px to the right.
function glide(style, { hz = 60, seconds = 1.2, from = { left: 0, right: 96, height: 28 }, to = { left: 40, right: 136, height: 28 } } = {}) {
    let state = { ...from, leftVelocity: 0, rightVelocity: 0, heightVelocity: 0, lead: glideLead(from, to) };
    const frames = [];
    for (let t = 0; t < seconds; t += 1 / hz) {
        state = stepGlide(state, to, 1 / hz, style);
        frames.push(state);
        if (state.done) break;
    }
    return frames;
}

test("a glide leads with the edge on the side it travels to", () => {
    assert.equal(glideLead({ left: 0, right: 96 }, { left: 40, right: 136 }), 1);
    assert.equal(glideLead({ left: 40, right: 136 }, { left: 0, right: 96 }), -1);
    assert.equal(glideLead({ left: 0, right: 96 }, { left: -32, right: 128 }), 0);
    for (const name of Object.keys(motionStyles)) {
        const frames = glide(motionStyles[name]);
        const early = frames[3];
        assert.ok(early.right - 136 > early.left - 40, name + ": the right edge is ahead early on");
        assert.ok(early.right - early.left > 96, name + ": the tooltip stretches on the way");
    }
});

test("every style lands the glide exactly on the target within half a second", () => {
    for (const name of Object.keys(motionStyles)) {
        for (const hz of [60, 144]) {
            const frames = glide(motionStyles[name], { hz });
            const last = frames.at(-1);
            assert.ok(last.done, name + " at " + hz + " Hz lands");
            assert.ok(frames.length / hz < 0.5, name + " at " + hz + " Hz lands in " + frames.length / hz + " s");
            assert.deepEqual([last.left, last.right, last.height], [40, 136, 28]);
        }
    }
});

test("jelly swings past the target and smooth never does", () => {
    const most = frames => Math.max(...frames.map(f => f.right));
    assert.ok(most(glide(motionStyles.jelly)) > 137, "jelly's leading edge swings past");
    assert.ok(most(glide(motionStyles.smooth)) <= 136.01, "smooth stops on the target");
    assert.ok(Math.min(...glide(motionStyles.smooth).map(f => f.left)) >= -0.01, "smooth's trailing edge never pulls back");
});

test("a glide never turns inside out and keeps a usable height", () => {
    for (const name of Object.keys(motionStyles)) {
        const frames = glide(motionStyles[name], { from: { left: 0, right: 240, height: 48 }, to: { left: 200, right: 296, height: 28 } });
        assert.ok(frames.every(f => f.right >= f.left && f.height > 0), name);
    }
});
