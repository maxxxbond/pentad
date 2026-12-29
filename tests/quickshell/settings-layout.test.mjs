import test from 'node:test';
import assert from 'node:assert/strict';
import { CARD_GAP, CARD_WIDTH, FRAMES, PAGE_MARGIN, WINDOW_SIZES, cardWidth, pageFrame, windowSize }
  from '../../quickshell/logic/settings-layout.mjs';

const NAV = 240;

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

test('every standard window gives the page exactly one breakpoint with the navigation open', () => {
  const columns = WINDOW_SIZES.map(size => pageFrame(size.width - NAV).columns);
  assert.deepEqual(columns, [1, 2, 3]);
  for (const size of WINDOW_SIZES) {
    const frame = pageFrame(size.width - NAV);
    assert.ok(frame.margin >= PAGE_MARGIN, size.id);
    assert.ok(size.width - NAV >= 640, size.id + ' keeps the navigation open');
  }
});

test('the page snaps to a breakpoint and puts the rest into equal margins', () => {
  assert.deepEqual(FRAMES.map(frame => frame.width), [1352, 896, 640]);
  // Between breakpoints the cards keep their width; only the margins grow.
  for (const width of [944, 1000, 1200, 1399]) {
    const frame = pageFrame(width);
    assert.equal(frame.columns, 2);
    assert.equal(frame.width, 896);
    assert.equal(frame.margin, Math.floor((width - 896) / 2));
  }
  assert.deepEqual(pageFrame(1400), { columns: 3, width: 1352, margin: 24 });
  assert.deepEqual(pageFrame(2064), { columns: 3, width: 1352, margin: 356 });
  assert.deepEqual(pageFrame(720), { columns: 1, width: 640, margin: 40 });
  // Narrower than the one-column breakpoint: the column takes what is left.
  assert.deepEqual(pageFrame(500), { columns: 1, width: 452, margin: 24 });
  assert.deepEqual(pageFrame(20), { columns: 1, width: 0, margin: 10 });
  assert.deepEqual(pageFrame(undefined), { columns: 1, width: 0, margin: 0 });
});

test('a page of fewer cards takes a narrower frame in the middle', () => {
  assert.deepEqual(pageFrame(1400, 1), { columns: 1, width: 640, margin: 380 });
  assert.deepEqual(pageFrame(1400, 2), { columns: 2, width: 896, margin: 252 });
  assert.deepEqual(pageFrame(1400, 7), pageFrame(1400));
  assert.deepEqual(pageFrame(1400, Infinity), pageFrame(1400));
  assert.deepEqual(pageFrame(500, 1), pageFrame(500));
});

test('a card spans whole columns of one width', () => {
  const three = pageFrame(1400);
  assert.equal(cardWidth(three, 1), CARD_WIDTH);
  assert.equal(cardWidth(three, 2), 2 * CARD_WIDTH + CARD_GAP);
  assert.equal(cardWidth(three, 3), three.width);
  assert.equal(cardWidth(three, 9), three.width);
  assert.equal(cardWidth(pageFrame(720), 2), 640);
  assert.equal(cardWidth(null, 1), 0);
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

test('cards between wide editors share the columns, each to the shortest one', async () => {
  const { masonry } = await import('../../quickshell/logic/settings-layout.mjs');
  const card = (id, rows) => ({ id, items: Array.from({ length: rows }, () => ({ control: 'toggle' })) });
  const wide = section => section.id === 'gallery';
  const [a, b, c, d] = [card('a', 10), card('b', 2), card('c', 2), card('d', 2)];
  const gallery = { id: 'gallery', items: [] };
  const blocks = masonry([a, b, c, gallery, d], 2, wide);
  assert.equal(blocks.length, 3);
  assert.deepEqual(blocks[0].columns.map(column => column.map(section => section.id)), [['a'], ['b', 'c']]);
  assert.deepEqual(blocks[1], { wide: true, sections: [gallery] });
  assert.deepEqual(blocks[2].columns.map(column => column.map(section => section.id)), [['d'], []]);
  // One column keeps the page's order.
  assert.deepEqual(masonry([a, b, c], 1, wide)[0].columns, [[a, b, c]]);
  assert.deepEqual(masonry([], 3, wide), []);
  // Sections wrapped as the page wraps them ({ source, items }).
  const wrapped = [a, b].map(section => ({ id: section.id, source: section, items: section.items }));
  assert.deepEqual(masonry(wrapped, 2, wide)[0].columns.map(column => column.map(section => section.id)), [['a'], ['b']]);
});
