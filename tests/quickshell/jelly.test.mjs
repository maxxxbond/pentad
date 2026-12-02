import test from "node:test";
import assert from "node:assert/strict";
import { jellySpring, jellyLimits, smoothSpeed, deformTarget, shoulderSpread, jellyScale } from "../../quickshell/logic/jelly.mjs";
import { expressive, sampleCurve } from "../../quickshell/logic/motion.mjs";
import { stepSpring } from "../../quickshell/logic/spring.mjs";

// Runs the jelly the way the surface host does: progress on a curve, sampled at 60 Hz.
function simulate(curve, duration, from = 0, to = 1, tail = 1) {
    const dt = 1 / 60;
    let speed = 0, value = 0, velocity = 0, last = from;
    const out = [];
    for (let t = dt; t <= duration / 1000 + tail; t += dt) {
        const x = Math.min(1, t / (duration / 1000));
        const progress = from + (to - from) * sampleCurve(curve, x);
        speed = smoothSpeed(speed, last, progress, dt);
        last = progress;
        ({ value, velocity } = stepSpring(value, velocity, deformTarget(speed), ...jellySpring, dt));
        out.push(value);
    }
    return out;
}

test("the speed estimate follows steps and ignores empty frames", () => {
    let speed = 0;
    for (let i = 0; i < 30; i++) speed = smoothSpeed(speed, 0, 0.1, 1 / 60);
    assert.ok(Math.abs(speed - 6) < 0.01);
    assert.equal(smoothSpeed(2, 0, 1, 0), 2);
    assert.equal(smoothSpeed(2, 0, 1, NaN), 2);
});

test("the target is a bounded stretch whichever way the surface moves", () => {
    assert.equal(deformTarget(0), 0);
    assert.equal(deformTarget(3), deformTarget(-3));
    assert.equal(deformTarget(1e6), jellyLimits.max);
    assert.equal(deformTarget(NaN), 0);
});

test("an opening stretches, then squashes once on landing and settles", () => {
    const d = simulate(expressive.defaultSpatial.curve, expressive.defaultSpatial.duration);
    const peak = Math.max(...d);
    const trough = Math.min(...d);
    assert.ok(peak > 0.02 && peak <= jellyLimits.max, `peak ${peak}`);
    assert.ok(trough < -0.005, `trough ${trough}`);
    assert.ok(trough > -peak, "the squash is smaller than the stretch");
    assert.ok(d.indexOf(peak) < d.indexOf(trough));
    assert.ok(Math.abs(d[d.length - 1]) < 1e-3, "settled within a second after the motion");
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
    for (const deform of [jellyLimits.max, -jellyLimits.max]) {
        const flush = jellyScale(deform, 400, 900, 32, 0);
        assert.equal(flush.across, 1, "a surface flush across keeps its size across");
    }
});
