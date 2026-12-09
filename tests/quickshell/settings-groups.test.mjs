import { test } from 'node:test';
import assert from 'node:assert/strict';
import { groupedItems } from '../../quickshell/logic/settings-groups.mjs';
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
