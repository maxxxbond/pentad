import test from 'node:test';
import assert from 'node:assert/strict';
import { barNeck, plateAttachment, fitBarNeck } from '../../quickshell/logic/bar-attachment.mjs';
import { attachedPopoverGeometry, popoverPlacement } from '../../quickshell/logic/attached-popover.mjs';

test('a centered trigger joins the painted plate one logical pixel before its edge', () => {
  assert.deepEqual(plateAttachment({ x: 265, y: 2, width: 150, height: 36 },
    { x: 288, width: 24 }, 18), { centerX: 300, seamY: 37, neckWidth: 18, neckHeight: 2 });
  assert.equal(plateAttachment({ x: 265, y: 2, width: 150, height: 24 }, { x: 288, width: 24 }, 18).seamY, 25);
  assert.equal(barNeck.inset, barNeck.height + barNeck.shoulder);
});

test('both sides of a join overlap a narrow, rounded capsule', () => {
  const plate = { x: -1248, y: 3.5, width: 28, height: 28 };
  for (const x of [-1248, -1238, -1226]) {
    const join = plateAttachment(plate, { x, width: 14 }, 1000);
    const center = plate.x + plate.width / 2;
    for (const edge of [-1, 1]) {
      const dx = join.centerX + edge * join.neckWidth / 2 - center;
      const bottom = plate.y + 14 + Math.sqrt(196 - dx * dx);
      assert.ok(join.seamY <= bottom - 1, 'contact on both halves of the neck');
      assert.ok(join.seamY >= plate.y + 14, 'seam on the lower half of the plate');
    }
    assert.equal(join.seamY + join.neckHeight + barNeck.shoulder,
      Math.floor(plate.y + plate.height) - 1 + barNeck.inset);
    assert.ok(join.centerX - join.neckWidth / 2 >= x);
    assert.ok(join.centerX + join.neckWidth / 2 <= x + 14);
  }
});

test('no attachment is invented in an empty gutter or for missing/non-finite geometry', () => {
  const plate = { x: 100, y: 2, width: 64, height: 36 };
  for (const item of [{ x: 0, width: 24 }, { x: 164, width: 14 }, { x: 114, width: 0 }, null, { x: NaN, width: 24 }])
    assert.equal(plateAttachment(plate, item, 18), null);
  assert.equal(plateAttachment({ ...plate, y: Infinity }, { x: 110, width: 16 }, 18), null);
});

test('a clamped body stays in the output and its join stays under its own trigger', () => {
  for (const outputX of [-1440, 0, 2560]) {
    const screen = { x: outputX, y: -300, width: 960, height: 640 };
    const barY = screen.y;
    for (const plateX of [screen.x + 8, screen.x + screen.width - 178]) {
      const plate = { x: plateX, y: barY + 2, width: 170, height: 36 };
      for (const x of [plate.x + 3, plate.x + 145]) {
        const join = plateAttachment(plate, { x, width: 22 }, 18);
        for (const placement of ['below','below-start']) {
          const anchor = { x: placement === 'below' ? join.centerX : x, y: barY,
            width: placement === 'below' ? 0 : 22, height: 40 };
          const body = popoverPlacement(anchor, screen, 240, 100, placement, join.seamY);
          const neck = fitBarNeck(join, body.x, body.width);
          assert.equal(body.y, join.seamY);
          assert.ok(body.x >= screen.x && body.x + body.width <= screen.x + screen.width);
          assert.ok(neck.width >= 2 && neck.width <= join.neckWidth);
          assert.equal(body.x + neck.center, join.centerX);
          const shape = attachedPopoverGeometry(body.width, body.height, neck.center, neck.width,
            join.neckHeight, 32, barNeck.shoulder);
          assert.equal(shape.neckWidth, neck.width);
          assert.ok(shape.bodyTop <= join.neckHeight + barNeck.shoulder);
        }
      }
    }
  }
});

test('the moving tooltip can only join if its visible drawing reaches the current owner', () => {
  const join = { centerX: 225, seamY: 37, neckWidth: 18 };
  assert.equal(fitBarNeck(join, 0, 160), null);
  assert.equal(fitBarNeck(join, 225, 160), null);
  assert.deepEqual(fitBarNeck(join, 217, 160), { center: 8, width: 16, height: 2 });
  assert.deepEqual(fitBarNeck(join, 145, 160), { center: 80, width: 18, height: 2 });
});
