import test from 'node:test';
import assert from 'node:assert/strict';
import {
  openCase, addAttempt, setVerdict, closeCase, similarCases, openCaseOf, parseCases, casesDefaults, MAX_CASES,
} from '../../quickshell/logic/assistant-cases.mjs';
import { parseDocument } from '../../quickshell/logic/config.mjs';

test('a case collects attempts; a failed attempt is rolled back and a helpful one solves the case', () => {
  const opened = openCase(casesDefaults, 'The desktop lags when I drag windows', 1000);
  assert.equal(opened.ok, true);
  let store = opened.store;
  const first = addAttempt(store, opened.case.id, { label: 'Turned off jelly motion', entries: ['c1-0'] }, 2000);
  store = first.store;
  const judged = setVerdict(store, opened.case.id, first.attempt.id, 'no-change', 3000);
  assert.deepEqual(judged.revert, ['c1-0']);
  assert.equal(judged.case.status, 'open');
  assert.equal(judged.case.attempts[0].reverted, true);
  store = judged.store;
  const second = addAttempt(store, opened.case.id, { label: 'Stopped chrome', entries: [], stopped: { name: 'chrome' } }, 4000);
  store = second.store;
  const solved = setVerdict(store, opened.case.id, second.attempt.id, 'helped', 5000);
  assert.deepEqual(solved.revert, []);
  assert.equal(solved.case.status, 'solved');
  assert.equal(solved.case.solvedBy, second.attempt.id);
  assert.equal(openCaseOf(solved.store), null);
  assert.equal(addAttempt(solved.store, opened.case.id, { label: 'More', entries: ['x'] }, 6000).reason, 'closed');
});

test('a verdict is given once, and bad input is refused', () => {
  const opened = openCase(casesDefaults, 'sound is gone', 1);
  const added = addAttempt(opened.store, opened.case.id, { label: 'Output to speakers', entries: ['c-1'] }, 2);
  const once = setVerdict(added.store, opened.case.id, added.attempt.id, 'worse', 3);
  assert.deepEqual(once.revert, ['c-1']);
  assert.deepEqual(setVerdict(once.store, opened.case.id, added.attempt.id, 'helped', 4).revert, []);
  assert.equal(setVerdict(once.store, opened.case.id, added.attempt.id, 'pending', 4).ok, false);
  assert.equal(openCase(casesDefaults, '   ', 1).ok, false);
  assert.equal(addAttempt(opened.store, opened.case.id, { label: 'Nothing changed' }, 2).ok, false);
  assert.equal(closeCase(opened.store, opened.case.id, 9).case.status, 'unsolved');
});

test('similar earlier cases say what helped and what did not', () => {
  let opened = openCase(casesDefaults, 'Desktop lags after a few hours', 1);
  let store = opened.store;
  const a = addAttempt(store, opened.case.id, { label: 'Turned off blur', entries: ['a'] }, 2);
  store = setVerdict(a.store, opened.case.id, a.attempt.id, 'no-change', 3).store;
  const b = addAttempt(store, opened.case.id, { label: 'Compressed memory on', entries: ['b'] }, 4);
  store = setVerdict(b.store, opened.case.id, b.attempt.id, 'helped', 5).store;
  store = openCase(store, 'Bluetooth headphones do not connect', 6).store;
  const found = similarCases(store, 'the desktop lags again');
  assert.equal(found.length, 1);
  assert.deepEqual(found[0].helped, ['Compressed memory on']);
  assert.deepEqual(found[0].didNotHelp, ['Turned off blur']);
  assert.deepEqual(similarCases(store, 'printer'), []);
});

test('the store is bounded, strips control characters and survives broken files', () => {
  let store = casesDefaults;
  for (let index = 0; index < MAX_CASES + 5; index++) store = openCase(store, `problem ${index}`, index).store;
  assert.equal(store.cases.length, MAX_CASES);
  assert.equal(openCase(casesDefaults, 'a\u0000b\nc', 1).case.symptom, 'a b c');
  assert.deepEqual(parseCases({ schemaVersion: 2 }), { schemaVersion: 1, cases: [] });
  assert.equal(parseCases({ schemaVersion: 1, cases: [{ id: 'k1', opened: 1, symptom: 'x', status: 'open', attempts: [{ id: 'bad' }] }] }).cases[0].attempts.length, 0);
  assert.equal(parseDocument('cases', JSON.stringify(store)).ok, true);
});
