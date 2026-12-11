import test from 'node:test';
import assert from 'node:assert/strict';
import { CHANGE_COOLDOWN_MS, CHANGE_POP_MS, MAX_HIDDEN, parseTrayHidden, popOnChange, toggleTrayHidden, trayAvailability,
  trayIconMode, trayPartition, trayTooltip } from '../../quickshell/logic/tray.mjs';
import { defaults, parseDocument } from '../../quickshell/logic/config.mjs';

test('tray availability exposes native items in the shared value shape', () => {
  const items = [{ id: 'app/status' }];
  assert.deepEqual(trayAvailability(items), { kind: 'ready', value: { items } });
  assert.deepEqual(trayAvailability(null), { kind: 'unavailable', reason: 'binding-missing' });
});

test('tray icon modes retain the three supported choices', () => {
  for (const mode of ['soft', 'color', 'monochrome']) assert.equal(trayIconMode(mode), mode);
  assert.equal(trayIconMode('unknown'), 'soft');
});

test('tray tooltip joins only nonempty native title and description', () => {
  assert.equal(trayTooltip({ tooltipTitle: 'Network', tooltipDescription: 'Connected' }), 'Network\nConnected');
  assert.equal(trayTooltip({ tooltipTitle: '', tooltipDescription: '' }), '');
});

test('the drawer list keeps ids once, in order, up to the limit', () => {
  assert.deepEqual(parseTrayHidden(['discord', 'discord', '', 4, 'nextcloud']), ['discord', 'nextcloud']);
  assert.deepEqual(parseTrayHidden('discord'), []);
  assert.equal(parseTrayHidden(Array.from({ length: 80 }, (_, i) => 'app' + i)).length, MAX_HIDDEN);
});

test('toggling moves an icon into the drawer and back', () => {
  assert.deepEqual(toggleTrayHidden([], 'discord'), ['discord']);
  assert.deepEqual(toggleTrayHidden(['discord', 'steam'], 'discord'), ['steam']);
  assert.deepEqual(toggleTrayHidden(['steam'], ''), ['steam']);
});

test('the bar shows what is not hidden; attention and fresh changes stand outside the drawer', () => {
  const items = [{ id: 'telegram' }, { id: 'discord' }, { id: 'nextcloud', attention: true }, { id: 'obs' }, { id: 'steam' }];
  assert.deepEqual(trayPartition(items, ['discord', 'nextcloud', 'obs'], ['obs']),
    { drawer: ['discord'], out: ['nextcloud', 'obs'], shown: ['telegram', 'steam'] });
  assert.deepEqual(trayPartition(items, [], []), { drawer: [], out: [], shown: ['telegram', 'discord', 'nextcloud', 'obs', 'steam'] });
  // A hidden id whose app is not running leaves no trace.
  assert.deepEqual(trayPartition([{ id: 'a' }], ['gone'], null), { drawer: [], out: [], shown: ['a'] });
});

test('a changed picture pops the icon out briefly, at most once per cooldown', () => {
  const first = popOnChange(null, 1000);
  assert.deepEqual(first, { until: 1000 + CHANGE_POP_MS, last: 1000 });
  assert.equal(popOnChange(first, 1000 + CHANGE_COOLDOWN_MS - 1), first);
  assert.deepEqual(popOnChange(first, 1000 + CHANGE_COOLDOWN_MS), { until: 1000 + CHANGE_COOLDOWN_MS + CHANGE_POP_MS, last: 1000 + CHANGE_COOLDOWN_MS });
});

test('the layout file keeps and cleans the drawer list; old files hide nothing', () => {
  assert.deepEqual(defaults.layout.trayHidden, []);
  const parsed = parseDocument('layout', JSON.stringify(Object.assign({}, defaults.layout, { trayHidden: ['discord', 7, 'discord'] })));
  assert.equal(parsed.ok, true);
  assert.deepEqual(parsed.value.trayHidden, ['discord']);
  const old = Object.assign({}, defaults.layout);
  delete old.trayHidden;
  assert.deepEqual(parseDocument('layout', JSON.stringify(old)).value.trayHidden, []);
});
