import test from 'node:test';
import assert from 'node:assert/strict';
import { categories, confirmation, outcome, plan, rowOptions, survey } from '../../quickshell/logic/welcome-apps.mjs';

const reply = {
  ok: true, canInstall: true,
  categories: [
    { category: 'web', current: 'firefox', choices: [{ id: 'firefox', name: 'Firefox', installed: true }, { id: 'chromium', name: 'Chromium', installed: false }] },
    { category: 'shell', current: 'bash', choices: [{ id: 'fish', name: 'fish', installed: false }, { id: 'bash', name: 'Bash', installed: true }] },
    { category: 'terminal', current: '', choices: [{ id: 'kitty', name: 'kitty', installed: true }, null, { id: 7 }] },
    { category: 'unknown', current: '', choices: [] },
  ],
};

test('the survey keeps the five rows in their order and drops what the helper did not send', () => {
  const state = survey(reply);
  assert.equal(state.ok, true);
  assert.deepEqual(state.rows.map(row => row.category), ['shell', 'terminal', 'web']);
  assert.deepEqual(state.rows[1].choices, [{ id: 'kitty', name: 'kitty', installed: true }]);
  assert.equal(categories.length, 5);
  assert.deepEqual(survey({ ok: false }), { ok: false, canInstall: false, rows: [] });
});

test('each box starts on keep, marks the current app and hides what cannot be installed', () => {
  const state = survey(reply);
  const web = state.rows.find(row => row.category === 'web');
  assert.deepEqual(rowOptions(web, true).map(option => [option.value, option.label]),
    [['', 'Keep as it is'], ['firefox', '{name} (now)'], ['chromium', '{name}, installs']]);
  assert.deepEqual(rowOptions(web, false).map(option => option.value), ['', 'firefox']);
});

test('leaving every row on keep, or picking what is already the default, changes nothing', () => {
  const state = survey(reply);
  assert.equal(plan(state, {}).empty, true);
  assert.equal(plan(state, { web: 'firefox', shell: '' }).empty, true);
  assert.equal(confirmation(plan(state, {})), '');
});

test('an installed pick needs no password; a missing app or a new shell asks once', () => {
  const state = survey(reply);
  const quiet = plan(state, { terminal: 'kitty' });
  assert.deepEqual(quiet.picks, { terminal: 'kitty' });
  assert.equal(quiet.password, false);
  assert.equal(confirmation(quiet), 'Pentad makes kitty the default. No password is needed.');
  const full = plan(state, { web: 'chromium', shell: 'fish', terminal: 'kitty' });
  assert.deepEqual(full.picks, { web: 'chromium', shell: 'fish', terminal: 'kitty' });
  assert.deepEqual(full.install, ['fish', 'Chromium']);
  assert.equal(full.shell, 'fish');
  assert.equal(full.password, true);
  assert.equal(confirmation(full), 'Pentad installs fish and Chromium. Pentad makes kitty and Chromium the default. '
    + 'fish becomes your command shell from the next login. Your password is asked once.');
});

test('without pacman a missing app cannot be picked', () => {
  const state = survey(Object.assign({}, reply, { canInstall: false }));
  assert.equal(plan(state, { web: 'chromium' }).empty, true);
  assert.equal(plan(state, { web: 'nonsense' }).empty, true);
});

test('the outcome line names failures and missing defaults', () => {
  assert.equal(outcome({ ok: true, notFound: [] }), 'Done. Your apps are ready.');
  assert.match(outcome({ ok: true, notFound: ['files'] }), /Default apps/);
  assert.match(outcome({ ok: false, reason: 'denied' }), /password prompt/);
  assert.match(outcome({ ok: false, reason: 'whatever' }), /Nothing was changed/);
  assert.equal(outcome(null), '');
});
