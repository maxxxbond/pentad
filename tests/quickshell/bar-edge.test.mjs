import assert from 'node:assert/strict';
import test from 'node:test';
import * as Edge from '../../quickshell/logic/bar-edge.mjs';
import { parseDocument, defaults } from '../../quickshell/logic/config.mjs';

const screen = { width: 1920, height: 1080 };
const inside = (rect, area) => rect.x >= area.x && rect.y >= area.y
  && rect.x + rect.width <= area.x + area.width && rect.y + rect.height <= area.y + area.height;

test('an unknown edge is the top one', () => {
  assert.equal(Edge.barEdge(undefined), 'top');
  assert.equal(Edge.barEdge('middle'), 'top');
  for (const edge of Edge.edges) assert.equal(Edge.barEdge(edge), edge);
});

test('the bar takes its room from its own edge only', () => {
  assert.deepEqual(Edge.workArea('top', 40, screen), { x: 0, y: 40, width: 1920, height: 1040 });
  assert.deepEqual(Edge.workArea('bottom', 40, screen), { x: 0, y: 0, width: 1920, height: 1040 });
  assert.deepEqual(Edge.workArea('left', 44, screen), { x: 44, y: 0, width: 1876, height: 1080 });
  assert.deepEqual(Edge.workArea('right', 44, screen), { x: 0, y: 0, width: 1876, height: 1080 });
  assert.equal(Edge.thickness('left', 28), Edge.sideThickness);
  assert.equal(Edge.thickness('bottom', 28), 28);
});

test('a menu opens on the inner side of the bar, in line with what was pressed', () => {
  const card = { width: 300, height: 200 };
  assert.deepEqual(Edge.cardBeside('bottom', 40, { x: 900, y: 1046, width: 24, height: 28 }, card, screen, 8),
    { x: 762, y: 832, width: 300, height: 200 });
  assert.deepEqual(Edge.cardBeside('left', 44, { x: 10, y: 500, width: 24, height: 24 }, card, screen, 8),
    { x: 52, y: 412, width: 300, height: 200 });
  assert.deepEqual(Edge.cardBeside('right', 44, { x: 1886, y: 500, width: 24, height: 24 }, card, screen, 8),
    { x: 1568, y: 412, width: 300, height: 200 });
});

test('a menu near a corner, or larger than the screen, stays inside and off the bar', () => {
  for (const edge of Edge.edges) {
    const size = Edge.thickness(edge, 40), area = Edge.workArea(edge, size, screen);
    for (const anchor of [{ x: 0, y: 0, width: 20, height: 20 }, { x: 1900, y: 1060, width: 20, height: 20 }])
      for (const card of [{ width: 300, height: 200 }, { width: 5000, height: 5000 }])
        assert.ok(inside(Edge.cardBeside(edge, size, anchor, card, screen, 8), area), edge);
  }
});

test('the side menus keep their sides over a bottom bar and stand beside a side bar', () => {
  const card = { width: 390, height: 0 }, anchor = { x: 0, y: 0, width: 0, height: 0 };
  const at = (name, edge) => Edge.surfaceCard(name, edge, Edge.thickness(edge, 40), card, anchor, screen, 8);
  assert.deepEqual(at('left', 'bottom'), { x: 8, y: 8, width: 390, height: 1024, from: 'left' });
  assert.deepEqual(at('right', 'bottom'), { x: 1522, y: 8, width: 390, height: 1024, from: 'right' });
  assert.deepEqual(at('right', 'left'), { x: 52, y: 8, width: 390, height: 1064, from: 'left' });
  assert.deepEqual(at('left', 'right'), { x: 1478, y: 8, width: 390, height: 1064, from: 'right' });
});

test('a card slides out from behind the bar and its window never covers the bar', () => {
  for (const edge of ['bottom', 'left', 'right']) {
    const size = Edge.thickness(edge, 40), area = Edge.workArea(edge, size, screen);
    for (const name of ['left', 'right', 'activity']) {
      const card = Edge.surfaceCard(name, edge, size, { width: 390, height: 400 }, { x: 950, y: 500, width: 20, height: 20 }, screen, 8);
      const window = Edge.cardWindow(card, edge, size, screen, 32);
      assert.ok(inside(window, area) && inside(card, window), `${name} ${edge}`);
      assert.deepEqual(Edge.slideOffset(card.from, card, 8, 1), { x: 0, y: 0 });
      const hidden = Edge.slideOffset(card.from, card, 8, 0);
      const moved = { x: card.x + hidden.x, y: card.y + hidden.y, width: card.width, height: card.height };
      assert.ok(moved.x + moved.width <= window.x || moved.x >= window.x + window.width
        || moved.y + moved.height <= window.y || moved.y >= window.y + window.height, `${name} ${edge} is out of sight`);
    }
  }
});

test('beside a side bar only the newest menu stays open', () => {
  const surfaces = [{ name: 'left', output: 'A' }, { name: 'right', output: 'B' }, { name: 'right', output: 'A' }];
  assert.deepEqual(Edge.crowdedOut('left', surfaces, 'A'), ['left']);
  assert.deepEqual(Edge.crowdedOut('bottom', surfaces, 'A'), []);
  assert.deepEqual(Edge.crowdedOut('right', surfaces, 'B'), []);
});

test('a short side bar drops the tools first, then the telemetry, and never overlaps its groups', () => {
  assert.deepEqual(Edge.planColumn(1080, 8, 8, 200, 40, 200, [120, 200]).shown, [true, true]);
  assert.deepEqual(Edge.planColumn(720, 8, 8, 200, 40, 200, [120, 200]).shown, [true, false]);
  assert.deepEqual(Edge.planColumn(500, 8, 8, 200, 40, 200, [120, 200]).shown, [false, false]);
  assert.equal(Edge.planColumn(1080, 8, 8, 200, 40, 200, []).y, 520);
  // A long end pushes the middle up instead of running into it.
  const plan = Edge.planColumn(600, 8, 8, 60, 40, 400, []);
  assert.ok(plan.y + 40 + 8 <= 600 - 8 - 400);
});

test('the position is a layout setting: missing in older files, and only an edge', () => {
  const layout = JSON.parse(JSON.stringify(defaults.layout));
  assert.equal(layout.barEdge, 'top');
  delete layout.barEdge;
  assert.equal(parseDocument('layout', JSON.stringify(layout)).value.barEdge, 'top');
  assert.equal(parseDocument('layout', JSON.stringify(Object.assign({}, layout, { barEdge: 'left' }))).value.barEdge, 'left');
  assert.equal(parseDocument('layout', JSON.stringify(Object.assign({}, layout, { barEdge: 'middle' }))).ok, false);
});
