import test from 'node:test';
import assert from 'node:assert/strict';
import { anticheatMissing, unmetRequirementNames } from '../../quickshell/logic/game-library.mjs';

test('expanded game requirements retain long names and all distinct entries, not the summary cap', () => {
  const game = { title: 'Fortnite' };
  const long = 'Long fixture requirement '.repeat(5).trim();
  const report = { ready: false, checks: [
    { id: 'a', state: 'missing', label: long }, { id: 'kernel', state: 'missing', label: 'Kernel fixture' },
    { id: 'lockdown', state: 'missing', label: 'Grouped with kernel' }, { id: 'b', state: 'missing', label: 'Fixture B' },
    { id: 'secure-boot', state: 'missing', label: 'Fixture A' }, { id: 'c', state: 'ok', label: 'Present' },
  ] };
  assert.deepEqual(unmetRequirementNames(game, report), ['Fixture A', long, 'Kernel fixture', 'Fixture B']);
  assert.match(anticheatMissing(null, game, report), / \+1 more$/);
  assert.deepEqual(unmetRequirementNames(game, { ...report, ready: true }), []);
  assert.deepEqual(unmetRequirementNames({ title: 'Other game' }, report), []);
});
