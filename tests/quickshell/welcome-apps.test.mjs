import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { categories, confirmation, outcome, plan, recommendedChoice, recommendedPicks, rowOptions, survey } from '../../quickshell/logic/welcome-apps.mjs';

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
  assert.deepEqual(rowOptions(state.rows[0], true).map(option => option.label), ['Keep as it is', '{name}, recommended, installs', '{name} (now)']);
  assert.equal(rowOptions(state.rows[1], true)[1].label, '{name}, recommended');
  assert.deepEqual(rowOptions(web, false).map(option => option.value), ['', 'firefox']);
});

test('every row recommends one app the helper knows, listed first, and says why', () => {
  const helper = readFileSync(new URL('../../tools/pentad_apps.py', import.meta.url), 'utf8');
  for (const category of categories) {
    assert.match(helper, new RegExp(`'${category.id}': \\(\\n\\s+\\{'id': '${category.recommended}'`), category.id);
    assert.match(category.why, /\.$/);
  }
});

test('the recommended picks leave out what is the default already or cannot be had', () => {
  const state = survey(reply);
  assert.deepEqual(recommendedPicks(state), { shell: 'fish', terminal: 'kitty' });
  assert.equal(plan(state, recommendedPicks(state)).password, true);
  const fixed = survey(Object.assign({}, reply, { canInstall: false }));
  assert.deepEqual(recommendedPicks(fixed), { terminal: 'kitty' });
  assert.equal(recommendedChoice(fixed.rows[0], false), null);
  assert.deepEqual(recommendedPicks(survey(null)), {});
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
