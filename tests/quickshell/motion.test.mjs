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
