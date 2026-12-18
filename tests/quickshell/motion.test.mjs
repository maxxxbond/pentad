import test from "node:test";
import assert from "node:assert/strict";
import { expressive, sampleCurve, curvePeak } from "../../quickshell/logic/motion.mjs";

test("every expressive curve starts at 0 and ends at 1", () => {
  for (const [name, token] of Object.entries(expressive)) {
    assert.equal(token.curve.length, 6, name);
    assert.deepEqual(token.curve.slice(4), [1, 1], name);
    assert.ok(Math.abs(sampleCurve(token.curve, 0)) < 1e-6, name);
    assert.ok(Math.abs(sampleCurve(token.curve, 1) - 1) < 1e-6, name);
    assert.ok(token.duration > 0, name);
  }
});

test("spatial curves overshoot a little, effects curves never do", () => {
  assert.ok(curvePeak(expressive.fastSpatial.curve) > 1.05);
  assert.ok(curvePeak(expressive.fastSpatial.curve) < 1.12);
  assert.ok(curvePeak(expressive.defaultSpatial.curve) < 1.03);
  for (const name of ["fastEffects", "defaultEffects", "slowEffects"])
    assert.equal(curvePeak(expressive[name].curve), 1, name);
});

test("effects run faster than spatial motion, and speeds are ordered", () => {
  const d = name => expressive[name].duration;
  assert.ok(d("fastSpatial") < d("defaultSpatial") && d("defaultSpatial") < d("slowSpatial"));
  assert.ok(d("fastEffects") < d("defaultEffects") && d("defaultEffects") < d("slowEffects"));
  assert.ok(d("slowEffects") < d("fastSpatial"));
});

test('an eased value starts at its start, follows the curve and lands exactly', async () => {
  const { easedValue, expressive, sampleCurve } = await import('../../quickshell/logic/motion.mjs');
  const { curve, duration } = expressive.defaultSpatial;
  assert.deepEqual(easedValue(10, 110, 0, duration, curve), { value: 10, done: false });
  const mid = easedValue(10, 110, duration / 2, duration, curve);
  assert.equal(mid.done, false);
  assert.ok(Math.abs(mid.value - (10 + 100 * sampleCurve(curve, 0.5))) < 1e-9);
  assert.deepEqual(easedValue(10, 110, duration, duration, curve), { value: 110, done: true });
  assert.deepEqual(easedValue(10, 110, duration + 40, duration, curve), { value: 110, done: true });
  assert.deepEqual(easedValue(10, 110, 5, 0, curve), { value: 110, done: true });
});

test('an eased value stepped at 300 frames a second takes the same time as at 60', async () => {
  const { easedValue, expressive } = await import('../../quickshell/logic/motion.mjs');
  const { curve, duration } = expressive.fastSpatial;
  const steps = rate => {
    let elapsed = 0;
    let count = 0;
    while (!easedValue(0, 1, elapsed, duration, curve).done) {
      elapsed += 1000 / rate;
      count += 1;
    }
    return { count, elapsed };
  };
  assert.ok(steps(300).count > 4 * steps(60).count);
  assert.ok(Math.abs(steps(300).elapsed - steps(60).elapsed) < 1000 / 60);
});
