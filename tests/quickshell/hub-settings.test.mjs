import { test } from 'node:test';
import assert from 'node:assert/strict';
import { pages } from '../../quickshell/logic/settings-catalog.mjs';
import { HUB_SHEETS, sheetTab, sheetPage } from '../../quickshell/logic/hub-settings.mjs';
import { HUB_TABS } from '../../quickshell/logic/game-library.mjs';
import { search } from '../../quickshell/logic/settings-search.mjs';

const games = pages.find(page => page.id === 'games');

test('every section of the Games page sits on exactly one hub tab', () => {
  for (const section of games.sections) {
    const tabs = Object.keys(HUB_SHEETS).filter(tab => HUB_SHEETS[tab].includes(section.id));
    assert.equal(tabs.length, 1, `${section.id} is on ${tabs.length} tabs`);
  }
});

test('every sheet section exists, and every hub tab has a sheet', () => {
  const ids = games.sections.map(section => section.id);
  for (const tab of HUB_TABS) {
    assert.ok(HUB_SHEETS[tab] && HUB_SHEETS[tab].length > 0, tab);
    for (const id of HUB_SHEETS[tab]) assert.ok(ids.includes(id), id);
  }
});

test('sheetTab finds the tab of a section', () => {
  assert.equal(sheetTab('replay'), 'replays');
  assert.equal(sheetTab('mode'), 'now');
  assert.equal(sheetTab('nope'), '');
});

test('sheetPage keeps only that tab\'s sections in sheet order', () => {
  const page = sheetPage(games, 'replays', 'Replays');
  assert.equal(page.label, 'Replays');
  assert.deepEqual(page.sections.map(section => section.id), ['replay', 'highlights']);
  assert.equal(sheetPage(games, 'nope'), null);
  assert.equal(sheetPage(null, 'now'), null);
});

test('the Games page is a signpost to the hub and the gamepad rows live on Input', () => {
  assert.equal(games.opens, 'game-hub');
  const input = pages.find(page => page.id === 'input');
  assert.ok(input.sections.some(section => section.id === 'gamepad'));
  assert.ok(!games.sections.some(section => section.id === 'gamepad'));
});

test('search hits lead to the hub sheet, a tool panel or the page', async () => {
  const { hitTarget } = await import('../../quickshell/logic/hub-settings.mjs');
  const { pages } = await import('../../quickshell/logic/settings-catalog.mjs');
  assert.deepEqual(hitTarget(pages, { pageId: 'games', sectionId: 'replay', key: 'replayLength' }), { kind: 'hub', tab: 'replays' });
  assert.deepEqual(hitTarget(pages, { pageId: 'bar', sectionId: 'ocr', key: 'x' }), { kind: 'tool', tool: 'ocr' });
  assert.deepEqual(hitTarget(pages, { pageId: 'notifications', sectionId: 'general', key: 'dnd' }), { kind: 'page' });
  assert.deepEqual(hitTarget(pages, { pageId: 'nope' }), { kind: 'page' });
  assert.deepEqual(hitTarget(null, null), { kind: 'page' });
});

test('the actual replay query routes every hit to the Replays sheet only', async () => {
  const { hitTarget } = await import('../../quickshell/logic/hub-settings.mjs');
  const replayHits = search(pages, 'replay');
  assert.ok(replayHits.some(hit => hit.key === 'replayLength'));
  assert.ok(replayHits.every(hit => hitTarget(pages, hit).kind === 'hub' && hitTarget(pages, hit).tab === 'replays'));
  assert.equal(hitTarget(pages, search(pages, 'warm screen')[0]).tab, 'now');
  assert.equal(hitTarget(pages, search(pages, 'gamepad rumble')[0]).kind, 'page');
});
