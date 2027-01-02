import test from 'node:test';
import assert from 'node:assert/strict';
import { windowSize } from '../../quickshell/logic/settings-layout.mjs';

test('Settings opens at the largest standard size that fits in 90 % of the screen', () => {
  assert.deepEqual(windowSize({ width: 2560, height: 1440 }), { id: 'large', width: 1640, height: 960 });
  assert.deepEqual(windowSize({ width: 1920, height: 1080 }), { id: 'large', width: 1640, height: 960 });
  // A 1440 × 900 laptop, a 1366 × 768 one and a 1280 × 720 output at scale 1.5 of 1920 × 1080.
  assert.deepEqual(windowSize({ width: 1440, height: 900 }), { id: 'regular', width: 1200, height: 800 });
  assert.deepEqual(windowSize({ width: 1366, height: 768 }), { id: 'compact', width: 960, height: 640 });
  assert.deepEqual(windowSize({ width: 1280, height: 720 }), { id: 'compact', width: 960, height: 640 });
  // A portrait screen is limited by its width.
  assert.equal(windowSize({ width: 1080, height: 1920 }).id, 'compact');
  // Too small for any: the compact size cut to the screen.
  assert.deepEqual(windowSize({ width: 800, height: 600 }), { id: 'compact', width: 800, height: 600 });
  assert.equal(windowSize(null), null);
  assert.equal(windowSize({ width: 0, height: 900 }), null);
});

test('a card of one list panel keeps a reserved room and scrolls past its ceiling', async () => {
  const { bodyRoom, PANEL_ROOM, ROW } = await import('../../quickshell/logic/settings-layout.mjs');
  const { pages } = await import('../../quickshell/logic/settings-catalog.mjs');
  assert.deepEqual(bodyRoom([{ control: 'panel', panel: 'wifi' }]), { min: 4 * ROW, max: 8 * ROW });
  assert.deepEqual(bodyRoom([{ control: 'panel', panel: 'about' }]), { min: 0, max: 0 });
  // Ordinary rows size to their content.
  assert.deepEqual(bodyRoom([{ control: 'toggle' }]), { min: 0, max: 0 });
  assert.deepEqual(bodyRoom(null), { min: 0, max: 0 });
  for (const [panel, [least, most]] of Object.entries(PANEL_ROOM))
    assert.ok(Number.isInteger(least) && Number.isInteger(most) && least >= 0 && most > least, panel);
  // Every panel in the table is a real panel of the catalog.
  const known = new Set(pages.flatMap(page => page.sections).flatMap(section => section.items).map(item => item.panel));
  for (const panel of Object.keys(PANEL_ROOM)) assert.ok(known.has(panel), panel);
});

test('a switch above a list counts one row in the list card\'s room', async () => {
  const { bodyRoom, ROW } = await import('../../quickshell/logic/settings-layout.mjs');
  assert.deepEqual(bodyRoom([{ control: 'toggle' }, { control: 'panel', panel: 'music-sources' }]), { min: 3 * ROW, max: 6 * ROW });
  assert.deepEqual(bodyRoom([{ control: 'panel', panel: 'wifi' }, { control: 'panel', panel: 'about' }]), { min: 0, max: 0 });
  // A sequence, as QML hands a delegate's list over.
  const sequence = { length: 1, 0: { control: 'panel', panel: 'wifi' } };
  assert.deepEqual(bodyRoom(sequence), { min: 4 * ROW, max: 8 * ROW });
});
