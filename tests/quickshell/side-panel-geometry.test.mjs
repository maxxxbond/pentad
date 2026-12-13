import test from "node:test";
import assert from "node:assert/strict";
import { sidePanelGeometry } from "../../quickshell/logic/continuous-corners.mjs";

test("a side panel is square on its screen edge and round toward the middle", () => {
  const left = sidePanelGeometry(390, 1000, 32, "left");
  assert.match(left.path, /^M 0 0 L 358 0 C /);
  assert.match(left.path, / L 390 1000 L 0 1000 Z$/);
  const right = sidePanelGeometry(390, 1000, 32, "right");
  assert.match(right.path, /^M 32 0 L 390 0 L 390 1000 L 0 1000 L 0 32 C /);
  const short = sidePanelGeometry(390, 400, 32, "left", true);
  assert.equal((short.path.match(/ C /g) || []).length >= 2, true);
  assert.equal(sidePanelGeometry(0, 10, 4).path, "");
});
