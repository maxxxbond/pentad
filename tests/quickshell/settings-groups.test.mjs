import { test } from 'node:test';
import assert from 'node:assert/strict';
import { groupedItems, pageColumns, sectionGrid, sectionRows, wideSection } from '../../quickshell/logic/settings-groups.mjs';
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

test('every card is one column wide and only editors with their own grids span the row', () => {
  const cards = Array.from({ length: 5 }, () => ({ items: [sw('toggle')] }));
  const gallery = { items: [{ control: 'wallpapers' }] };
  assert.deepEqual(sectionGrid([], 2), { tracks: 2, spans: [] });
  assert.deepEqual(sectionGrid(cards, 3), { tracks: 3, spans: [1, 1, 1, 1, 1] });
  assert.deepEqual(sectionGrid(cards.slice(0, 2).concat([gallery], cards.slice(2)), 2), { tracks: 2, spans: [1, 1, 2, 1, 1, 1] });
  assert.deepEqual(sectionGrid(cards, 0), { tracks: 1, spans: [1, 1, 1, 1, 1] });
  for (const page of pages) {
    for (const columns of [1, 2, 3]) {
      const { tracks, spans } = sectionGrid(page.sections, columns);
      assert.equal(tracks, columns);
      assert.equal(spans.length, page.sections.length);
      assert.ok(spans.every((span, index) => span === (wideSection(page.sections[index]) ? columns : 1)));
    }
  }
});

test('a page asks for no more columns than it shows cards side by side', () => {
  const card = tab => ({ tab, items: [sw('toggle')] });
  assert.equal(pageColumns({ sections: [card()] }), 1);
  assert.equal(pageColumns({ sections: [card(), card()] }), 2);
  assert.equal(pageColumns({ sections: [card(), card(), card(), card()] }), 4);
  // Per tab, with untabbed cards on every tab.
  assert.equal(pageColumns({ tabs: [{ id: 'a' }, { id: 'b' }], sections: [card('a'), card('b'), card('b'), card()] }), 3);
  // A tool's options and a corner setting take no card; a gallery spans the row.
  assert.equal(pageColumns({ sections: [card(), { tool: 'x', items: [sw('toggle')] }, { items: [{ control: 'segmented', corner: true }] }] }), 1);
  assert.equal(pageColumns({ sections: [card(), { items: [{ control: 'wallpapers' }] }] }), Infinity);
  assert.equal(pageColumns(null), 1);
  for (const page of pages) assert.ok(pageColumns(page) >= 1, page.id);
});
