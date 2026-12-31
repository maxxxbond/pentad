import { test } from 'node:test';
import assert from 'node:assert/strict';
import { groupedItems, sectionGrid, sectionRows, settingsFrame } from '../../quickshell/logic/settings-groups.mjs';
import { pages } from '../../quickshell/logic/settings-catalog.mjs';

const sw = (key, chipGroup) => ({ key, control: 'toggle', chipGroup });

test('neighbouring switches of one chip group become one chips row', () => {
  const out = groupedItems([{ key: 'a', control: 'segmented' }, sw('b', 'G'), sw('c', 'G'), sw('d', 'H'), { key: 'e', control: 'toggle' }]);
  assert.deepEqual(out.map(item => item.key), ['a', 'chips-b', 'chips-d', 'e']);
  assert.deepEqual(out[1].items.map(item => item.key), ['b', 'c']);
  assert.equal(out[1].control, 'toggleChips');
  assert.equal(out[1].label, 'G');
});

test('items without a group pass through, and bad input gives an empty list', () => {
  const plain = [{ key: 'x', control: 'toggle' }];
  assert.deepEqual(groupedItems(plain), plain);
  assert.deepEqual(groupedItems(null), []);
});

test('the catalog groups the image search services and the interface sounds', () => {
  const groups = pages.flatMap(page => page.sections).map(section => groupedItems(section.items))
    .flat().filter(item => item.control === 'toggleChips');
  assert.ok(groups.some(group => group.items.some(item => item.key === 'engine-google')));
  assert.ok(groups.some(group => group.items.some(item => item.key === 'soundCapture')));
});

test('a start time and its end become one day band; a lone start stays a row', () => {
  const from = { key: 'f', control: 'text', bandTo: 't', bandLabel: 'Quiet', visibleWhen: { key: 'x', equals: true } };
  const out = groupedItems([from, { key: 't', control: 'text' }, { key: 'z', control: 'toggle' }]);
  assert.deepEqual(out.map(item => item.key), ['band-f', 'z']);
  assert.equal(out[0].control, 'dayBand');
  assert.deepEqual(out[0].items.map(item => item.key), ['f', 't']);
  assert.deepEqual(out[0].visibleWhen, from.visibleWhen);
  assert.equal(out[0].pendingTo, undefined);
  assert.deepEqual(groupedItems([from, { key: 'other' }]).map(item => item.key), ['f', 'other']);
});

test('the catalog bands the light hours and the quiet hours', () => {
  const bands = pages.flatMap(page => page.sections).map(section => groupedItems(section.items))
    .flat().filter(item => item.control === 'dayBand');
  assert.deepEqual(bands.map(band => band.items.map(item => item.key)), [['lightFrom', 'darkFrom'], ['focusFrom', 'focusTo']]);
});

test('settings cards use all available columns without reordering or splitting galleries', () => {
  const ordinary = Array.from({ length: 5 }, (_, id) => ({ id, items: [sw('toggle')] }));
  const gallery = { id: 'gallery', items: [{ control: 'wallpapers' }] };
  const sections = ordinary.concat([gallery, ...ordinary]);
  assert.deepEqual(sectionRows([], 2), []);
  for (const columns of [1, 2, 3, 5]) {
    const rows = sectionRows(sections, columns);
    assert.deepEqual(rows.flat(), sections);
    assert.equal(rows[0].length, columns);
    assert.deepEqual(rows.find(row => row.includes(gallery)), [gallery]);
    assert.ok(rows.every(row => row.length > 0 && row.length <= columns));
  }
  for (const page of pages) assert.deepEqual(sectionRows(page.sections, 3).flat(), page.sections);
});

test('resizing changes spans in place and keeps each row full', () => {
  const cards = Array.from({ length: 5 }, () => ({ items: [sw('toggle')] }));
  assert.deepEqual(sectionGrid([], 2), { tracks: 1, spans: [] });
  assert.deepEqual(sectionGrid(cards, 3), { tracks: 6, spans: [2, 2, 2, 3, 3] });
  for (const page of pages) {
    for (const columns of [1, 2, 3, 4, 6]) {
      const { tracks, spans } = sectionGrid(page.sections, columns);
      assert.equal(spans.length, page.sections.length);
      for (const row of sectionRows(page.sections, columns)) {
        const widths = spans.splice(0, row.length);
        assert.ok(widths.every(width => Number.isInteger(width) && width > 0));
        assert.equal(widths.reduce((sum, width) => sum + width, 0), tracks);
      }
    }
  }
});

const metrics = { space5: 24, settingsColumnMin: 400, settingsPageMinWithNavigation: 640, settingsCardGap: 16 };

test('the settings frame changes size only at a complete step, including both page insets', () => {
  const sizes = [400, 592, 816, 1008, 1232];
  for (const [i, size] of sizes.entries()) {
    const threshold = size + 48;
    assert.equal(settingsFrame(threshold - 1, metrics).width, i ? sizes[i - 1] : 399);
    assert.deepEqual(settingsFrame(threshold, metrics), { x: 24, width: size });
    assert.deepEqual(settingsFrame(threshold + 71, metrics), { x: 59, width: size });
  }
  assert.deepEqual(settingsFrame(424, metrics), { x: 24, width: 376 });
  assert.deepEqual(settingsFrame(960, metrics), { x: 72, width: 816 });
  assert.deepEqual(settingsFrame(1680, metrics), { x: 224, width: 1232 });
  assert.equal(settingsFrame(879 - 56, metrics).width, settingsFrame(880 - 240, metrics).width);
});

test('settings margins are balanced and the preview leaves another standard page width', () => {
  for (let viewport = 0; viewport <= 4096; viewport += 0.5) {
    const { x, width } = settingsFrame(viewport, metrics);
    const right = viewport - x - width;
    assert.ok(x >= 0 && width >= 0 && right >= 0 && right - x < 2);
    if (viewport >= 48) assert.ok(x >= 24 && right >= 24);
    if (width >= 400) assert.ok([400, 592, 816, 1008, 1232].includes(width));
    if (width >= 816) assert.ok([400, 592, 816].includes(width - 400 - 16));
  }
});

test('network status has its own row above each tab’s controls', () => {
  const page = pages.find(entry => entry.id === 'network');
  for (const tab of page.tabs) {
    const sections = page.sections.filter(section => !section.tab || section.tab === tab.id);
    for (const columns of [1, 2, 3]) {
      const rows = sectionRows(sections, columns);
      assert.deepEqual(rows[0].map(section => section.id), ['status']);
      assert.deepEqual(rows.flat(), sections);
    }
  }
});
