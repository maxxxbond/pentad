import assert from 'node:assert/strict';
import test from 'node:test';
import { isSentinel, selectedChoices, toggleChoice } from '../../quickshell/logic/settings-chips.mjs';
import { parseDocument } from '../../quickshell/logic/config.mjs';
import { pages } from '../../quickshell/logic/settings-catalog.mjs';

test('the sentinel, non-lists and empty lists all count as "auto"', () => {
  assert.equal(isSentinel('auto'), true);
  assert.equal(isSentinel(undefined), true);
  assert.equal(isSentinel([]), true);
  assert.equal(isSentinel(['de']), false);
  assert.deepEqual(selectedChoices('auto'), []);
  assert.deepEqual(selectedChoices(['de', 3, 'fr']), ['de', 'fr']);
});

test('toggling adds in click order, removes, and falls back to the sentinel', () => {
  assert.deepEqual(toggleChoice('auto', 'de'), ['de']);
  assert.deepEqual(toggleChoice(['de'], 'fr'), ['de', 'fr']);
  assert.deepEqual(toggleChoice(['de', 'fr'], 'de'), ['fr']);
  assert.equal(toggleChoice(['fr'], 'fr'), 'auto');
  assert.equal(toggleChoice(['fr'], 'fr', 'none'), 'none');
});

test('every emoji language chip produces a value the spotlight document accepts', () => {
  const item = pages.find(page => page.id === 'spotlight').sections.flatMap(section => section.items)
    .find(entry => entry.key === 'emojiLanguages');
  assert.equal(item.control, 'chips');
  assert.ok(item.choices.length >= 20);
  for (const choice of item.choices) {
    const value = toggleChoice('auto', choice.value);
    const parsed = parseDocument('spotlight', JSON.stringify({ emoji: { languages: value } }));
    assert.equal(parsed.ok, true, `${choice.value}: ${parsed.message}`);
    assert.deepEqual(parsed.value.emoji.languages, value);
    assert.ok(typeof choice.label === 'string' && choice.label.trim(), choice.value);
  }
});
