import test from "node:test";
import assert from "node:assert/strict";
import { actionLayout, naturalWidth, segmentContentWidth, segmentOffset, navigationTabAction } from "../../quickshell/logic/action-layout.mjs";
import { expressive, sampleCurve } from "../../quickshell/logic/motion.mjs";

test("the icon, progress and label centre as one group even with fractional advances", () => {
  assert.equal(naturalWidth(41.25, 20, 4), 66);
  assert.equal(naturalWidth(0, 20, 4), 20);
  assert.equal(naturalWidth(41.25, 0, 4), 42);
  for (const scale of [1, 1.25, 1.5, 2]) {
    const width = 283 / scale;
    const face = actionLayout(width, 41.25, 20, 4, false, false);
    assert.ok(Math.abs(face.labelX - face.slotX - 24) < 1e-8);
    assert.ok(Math.abs(face.slotX + face.labelX + face.labelWidth - width) < 1e-8);
  }
});

test("elision preserves the slot, mirrors the group and centres lone glyphs", () => {
  for (const width of [0, 12, 20, 23, 24, 25, 60, 200.5, 501]) {
    for (const text of [0, 12.7, 345]) {
      const ltr = actionLayout(width, text, 20, 4, false, false);
      const rtl = actionLayout(width, text, 20, 4, true, false);
      assert.equal(ltr.slotX + rtl.slotX + 20, width);
      assert.equal(ltr.labelWidth, rtl.labelWidth);
      assert.equal(ltr.labelX + rtl.labelX + ltr.labelWidth, width);
      if (ltr.labelWidth > 0) {
        assert.ok(ltr.labelX >= ltr.slotX + 24 && ltr.labelX + ltr.labelWidth <= width);
        assert.ok(rtl.labelX >= 0 && rtl.labelX + rtl.labelWidth <= rtl.slotX - 4);
      } else {
        assert.equal(ltr.slotX + 10, width / 2);
      }
    }
  }
  assert.equal(actionLayout(100, 34, 0, 4, false, false).labelX, 33);
});

test("hold hints and long translations keep the same leading column", () => {
  for (const textWidth of [32, 90, 321]) {
    const ltr = actionLayout(184, textWidth, 20, 12, false, true);
    const rtl = actionLayout(184, textWidth, 20, 12, true, true);
    assert.equal(ltr.slotX, 0);
    assert.equal(ltr.labelX, 32);
    assert.equal(rtl.slotX, 164);
    assert.equal(rtl.labelX + rtl.labelWidth, 152);
  }
});

test("tabs measure only visible ink, including an optional mark and icon", () => {
  const width = option => segmentContentWidth(option, 51.2, 20, 8, 4, 4);
  assert.equal(width({}), 52);
  assert.equal(width({ marked: true }), 60);
  assert.equal(width({ marked: true, icon: "edit" }), 88);
  assert.equal(width({ marked: true, icon: "edit", iconOnly: true }), 20);
});

test("a fast marker stays inside a resizing capsule in both directions", () => {
  assert.equal(segmentOffset(-1, 0, 0, true), 0);
  assert.equal(segmentOffset(1, 3, 80, false), 80);
  assert.equal(segmentOffset(0, 3, 80, true), 160);
  for (let frame = 0; frame <= 100; ++frame) {
    const t = sampleCurve(expressive.fastSpatial.curve, frame / 100);
    const width = (248 + frame * 1.25) / 4;
    for (const pos of [3 * t, 3 * (1 - t)]) {
      const x = segmentOffset(pos, 4, width, false);
      const mirrored = segmentOffset(pos, 4, width, true);
      assert.ok(x >= 0 && mirrored >= 0 && x <= 3 * width && mirrored <= 3 * width);
      assert.ok(Math.abs(x + mirrored - 3 * width) < 1e-8);
    }
  }
});


test("navigation tabs preserve automatic and explicit activation without changing radio choices", () => {
  assert.deepEqual(navigationTabAction("next", 0, 3, false), { index: 1, activate: true });
  assert.deepEqual(navigationTabAction("next", 0, 3, true), { index: 1, activate: false });
  assert.deepEqual(navigationTabAction("commit", 1, 3, true), { index: 1, activate: true });
  assert.equal(navigationTabAction("commit", 1, 3, false), null);
  for (const manual of [true, false]) {
    assert.deepEqual(navigationTabAction("next", -1, 3, manual), { index: 0, activate: !manual });
    assert.deepEqual(navigationTabAction("previous", 0, 3, manual), { index: 0, activate: !manual });
    assert.deepEqual(navigationTabAction("next", 2, 3, manual), { index: 2, activate: !manual });
    assert.deepEqual(navigationTabAction("first", 2, 3, manual), { index: 0, activate: !manual });
    assert.deepEqual(navigationTabAction("last", 0, 3, manual), { index: 2, activate: !manual });
    assert.deepEqual(navigationTabAction("next", 0, 0, manual), { index: -1, activate: false });
    assert.equal(navigationTabAction("unhandled", 0, 3, manual), null);
  }
});
