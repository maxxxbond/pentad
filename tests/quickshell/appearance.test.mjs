import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
import { appCommand, appSyncInitial, appSyncDesired, appSyncBegin, appSyncFinish, appSyncRetry, appSyncReply, appSyncMessage, effectiveAppearance, nextSwitch, resolvedAt } from '../../quickshell/logic/appearance.mjs';
import { resolveTheme } from '../../quickshell/logic/theme.mjs';

const auto = { appearance: 'auto', lightFrom: '07:00', darkFrom: '19:00', accent: '#869677', fontFamily: 'Geist', reducedMotion: false };
const at = (hours, minutes = 0) => new Date(2026, 11, 1, hours, minutes, 0, 0);

test('fixed appearances stay as they are', () => {
  assert.equal(effectiveAppearance({ appearance: 'light' }, 0), 'light');
  assert.equal(effectiveAppearance({ appearance: 'dark' }, 720), 'dark');
  assert.equal(effectiveAppearance({}, 720), 'dark', 'an unknown value falls back to dark');
});

test('automatic is light by day and dark by night, also across midnight', () => {
  assert.equal(effectiveAppearance(auto, 6 * 60 + 59), 'dark');
  assert.equal(effectiveAppearance(auto, 7 * 60), 'light');
  assert.equal(effectiveAppearance(auto, 18 * 60 + 59), 'light');
  assert.equal(effectiveAppearance(auto, 19 * 60), 'dark');
  const night = Object.assign({}, auto, { lightFrom: '20:00', darkFrom: '06:00' });
  assert.equal(effectiveAppearance(night, 23 * 60), 'light');
  assert.equal(effectiveAppearance(night, 12 * 60), 'dark');
  assert.equal(effectiveAppearance(Object.assign({}, auto, { lightFrom: 'soon' }), 6 * 60), 'dark', 'a bad time uses the default');
});

test('the resolved document always passes resolveTheme', () => {
  const morning = resolvedAt(auto, at(9));
  assert.equal(morning.appearance, 'light');
  assert.equal(resolveTheme(morning).surface, '#F9FAF7');
  assert.equal(resolvedAt(auto, at(22)).appearance, 'dark');
  assert.equal(auto.appearance, 'auto', 'the saved document is not changed');
});

test('the next switch is the nearer edge', () => {
  assert.equal(nextSwitch(auto, at(18, 30)), 30 * 60000);
  assert.equal(nextSwitch(auto, at(23)), 8 * 3600000);
  assert.equal(nextSwitch({ appearance: 'dark' }, at(12)), null);
});

test('apps are told only when the user wants it', () => {
  assert.deepEqual(appCommand(auto, 'light', '/h/pentad_appearance.py'), ['python3', '-I', '/h/pentad_appearance.py', 'light']);
  assert.equal(appCommand(Object.assign({}, auto, { appThemes: false }), 'dark', '/h/x.py'), null);
});

test('a pale accent is darkened on the light theme and kept on the dark one', () => {
  const light = resolveTheme({ appearance: 'light', accent: '#C9D6BE', fontFamily: 'Geist', reducedMotion: false });
  const dark = resolveTheme({ appearance: 'dark', accent: '#C9D6BE', fontFamily: 'Geist', reducedMotion: false });
  assert.notEqual(light.accent, '#C9D6BE');
  assert.equal(dark.accent, '#C9D6BE');
  const strong = resolveTheme({ appearance: 'light', accent: '#2F5D3A', fontFamily: 'Geist', reducedMotion: false });
  assert.equal(strong.accent, '#2F5D3A', 'an accent that already reads stays exact');
});


const succeeded = { ok: true, reason: '' };
const failed = reason => ({ ok: false, reason });

test('current epoch waits for actual completion; delayed dark cannot confirm newer light', () => {
  let s = appSyncBegin(appSyncDesired(appSyncInitial(), 'dark'));
  const old = s.active.id;
  assert.equal(s.confirmed, '');
  assert.equal(s.status, 'syncing');
  s = appSyncDesired(s, 'light');
  assert.equal(s.status, 'pending');
  assert.strictEqual(appSyncBegin(s), s, 'never run a new process while the old one is active');
  s = appSyncFinish(s, old, succeeded);
  assert.equal(s.confirmed, '');
  assert.equal(s.desired, 'light');
  s = appSyncBegin(s);
  assert.equal(s.active.appearance, 'light');
  assert.strictEqual(appSyncFinish(s, old, succeeded), s, 'duplicate/stale completion ignored');
  s = appSyncFinish(s, s.active.id, succeeded);
  assert.equal(s.confirmed, 'light');
  assert.equal(s.status, 'confirmed');
  assert.match(appSyncMessage(s), /GTK\/GNOME appearance preference verified.*Apps may keep/);
  assert.strictEqual(appSyncDesired(s, 'light'), s, 'save without appearance change sends nothing');
  assert.strictEqual(appSyncBegin(s), s);
});

test('rapid switches coalesce to last requested epoch, even if it equals original active value', () => {
  let s = appSyncBegin(appSyncDesired(appSyncInitial(), 'dark'));
  const old = s.active.id;
  for (const desired of ['light', 'dark', 'light', 'dark']) s = appSyncDesired(s, desired);
  assert.equal(s.active.id, old);
  assert.strictEqual(appSyncBegin(s), s);
  s = appSyncBegin(appSyncFinish(s, old, succeeded));
  assert.equal(s.active.appearance, 'dark');
  assert.notEqual(s.active.id, old);
  assert.equal(s.attempts, 1);
  assert.equal(appSyncFinish(s, s.active.id, succeeded).confirmed, 'dark');
});

test('disabled, not-ready, cancellation and re-enable exclude work and stale completion', () => {
  let s = appSyncInitial();
  assert.strictEqual(appSyncBegin(s), s);
  s = appSyncBegin(appSyncDesired(s, 'light'));
  const old = s.active.id;
  s = appSyncDesired(s, '');
  assert.equal(s.status, 'idle');
  assert.equal(s.confirmed, '');
  assert.strictEqual(appSyncBegin(s), s);
  s = appSyncDesired(s, 'dark');
  assert.strictEqual(appSyncBegin(s), s, 'wait for actual cancelled helper to retire');
  s = appSyncBegin(appSyncFinish(s, old, failed('cancelled')));
  assert.equal(s.active.appearance, 'dark');
  s = appSyncFinish(s, s.active.id, succeeded);
  assert.equal(s.confirmed, 'dark');
  const restarted = appSyncBegin(appSyncDesired(appSyncInitial(), 'dark'));
  assert.equal(restarted.confirmed, '', 'new shell requires fresh readback');
});

test('only bounded transient retry; retry timer and terminal failures never carry over epochs', () => {
  for (const reason of ['missing', 'no-schema', 'refused', 'refused-gtk', 'unsafe-runtime', 'cancelled', 'legacy-default']) {
    let s = appSyncBegin(appSyncDesired(appSyncInitial(), 'dark'));
    s = appSyncFinish(s, s.active.id, failed(reason));
    assert.equal(s.status, 'failed');
    assert.equal(s.confirmed, '');
    assert.notEqual(appSyncMessage(s), '');
    assert.strictEqual(appSyncRetry(s, s.epoch), s);
    assert.strictEqual(appSyncBegin(s), s);
  }
  let s = appSyncBegin(appSyncDesired(appSyncInitial(), 'dark'));
  const oldEpoch = s.epoch;
  s = appSyncFinish(s, s.active.id, failed('readback'));
  assert.equal(s.status, 'waiting');
  assert.strictEqual(appSyncBegin(s), s);
  assert.strictEqual(appSyncRetry(s, oldEpoch - 1), s);
  s = appSyncBegin(appSyncRetry(s, oldEpoch));
  assert.equal(s.attempts, 2);
  s = appSyncBegin(appSyncRetry(appSyncFinish(s, s.active.id, failed('busy')), oldEpoch));
  assert.equal(s.attempts, 3);
  s = appSyncFinish(s, s.active.id, failed('transport'));
  assert.equal(s.status, 'failed');
  assert.strictEqual(appSyncRetry(s, oldEpoch), s);
  s = appSyncBegin(appSyncDesired(s, 'light'));
  assert.equal(s.attempts, 1);
  const waiting = appSyncFinish(s, s.active.id, failed('failed'));
  const off = appSyncDesired(waiting, '');
  assert.strictEqual(appSyncRetry(off, waiting.epoch), off);
  assert.strictEqual(appSyncBegin(off), off);
});

test('helper report must verify correct requested scope/value and normal process exit', () => {
  const report = { ok: true, changed: ['color-scheme'], reason: '', appearance: 'light', scope: 'gnome-interface', verified: true };
  assert.deepEqual(appSyncReply(JSON.stringify(report), 0, 0, 'light'), succeeded);
  for (const bad of [{ verified: false }, { scope: 'all-apps' }, { appearance: 'dark' }, { changed: ['kdeglobals'] }, { reason: 'failed' }])
    assert.deepEqual(appSyncReply(JSON.stringify({ ...report, ...bad }), 0, 0, 'light'), failed('transport'));
  assert.deepEqual(appSyncReply(JSON.stringify(report), 1, 0, 'light'), failed('transport'));
  assert.deepEqual(appSyncReply(JSON.stringify(report), 0, 1, 'light'), failed('transport'));
  assert.deepEqual(appSyncReply('garbled', 0, 0, 'light'), failed('transport'));
  assert.deepEqual(appSyncReply(JSON.stringify({ ...report, ok: false, reason: 'no-schema', verified: false }), 0, 0, 'light'), failed('no-schema'));
  assert.deepEqual(appSyncReply(JSON.stringify({ ...report, ok: false, reason: 'legacy-default', verified: false }), 0, 0, 'light'), failed('legacy-default'));
  assert.deepEqual(appCommand(auto, 'dark', '/h/x.py', 1234), ['python3', '-I', '/h/x.py', 'dark', '--parent-pid', '1234']);
  assert.equal(appCommand(auto, 'dark', '/h/x.py', 0), null);
});


test('actual Shell wiring tracks the helper and only publishes truthful status data', () => {
  const read = path => readFileSync(new URL('../../' + path, import.meta.url), 'utf8');
  const app = read('quickshell/shell/AppAppearance.qml');
  assert.doesNotMatch(app, /execDetached\(command\)/);
  assert.match(app, /appSyncDesired\(syncState, ready && wanted \? appearance : ''\)/);
  assert.match(app, /!initialized \|\| !ready \|\| !wanted \|\| currentWorker/);
  assert.match(app, /appSyncReply\(stdout.text, code, status, requestedAppearance\)/);
  assert.match(app, /Number\(Quickshell.processId\)/);
  assert.match(app, /if \(!syncState.desired && currentWorker\) currentWorker.cancel\(\)/);
  const shell = read('quickshell/shell.qml');
  assert.match(shell, /appThemeStatus: appThemeSync \? \(\{ status: appThemeSync.syncStatus, message: appThemeSync.syncMessage \}\)/);
  const field = read('quickshell/features/settings/SettingsField.qml');
  assert.match(field, /appThemeReport.status === 'failed'\) return appThemeStatus/);
  assert.match(field, /showErrorOutline: !appThemeReport \|\| failed/);
  const runner = read('scripts/test-quickshell.mjs');
  assert.match(runner, /scenario === 'app-appearance'[\s\S]*fake-app-appearance.py[\s\S]*private inert fixture/);
  assert.match(read('scripts/verify-quickshell.mjs'), /'app-appearance'/);
});


test('PR startup CI gates actual app-appearance Process checks, not just registration', () => {
  const workflow = readFileSync(new URL('../../.github/workflows/ci.yml', import.meta.url), 'utf8');
  const startup = workflow.split(/^  startup:\s*$/m)[1];
  assert.ok(startup, 'the signed native startup job exists');
  const benchmark = startup.indexOf('node scripts/test-quickshell-headless.mjs --startup');
  const fixture = startup.indexOf('node scripts/test-quickshell-headless.mjs --scenario app-appearance --report "$report" || fixture_status=$?');
  assert.ok(benchmark >= 0 && fixture > benchmark, 'fixture runs after the unchanged benchmark');
  assert.match(startup, /install -d -m 700 -o nobody "\$scratch\/app-appearance"/);
  assert.match(startup, /timeout -k 5 60 runuser -u nobody -- env "PATH=\$scratch\/bin:\$PATH"/);
  assert.match(startup, /\[ "\$fixture_status" -eq 0 \]/);
  const gate = startup.match(/node -e '([\s\S]*?)' < "\$report"/);
  assert.ok(gate, 'CI validates the report through a real fail-closed Node program');
  const fixtureSource = readFileSync(new URL('../../quickshell/tests/app-appearance.qml', import.meta.url), 'utf8');
  const names = [...fixtureSource.matchAll(/root\.check\('([^']+)'/g)].map(m => m[1]).filter(name => !name.startsWith('app-sync-fixture-finished-in-budget-'));
  assert.equal(names.length, 12);
  assert.equal(new Set(names).size, 12);
  const full = names.map(name => ({ name, status: 'pass' }));
  const accepts = (checks, status = 'pass', scenario = 'app-appearance') => spawnSync(process.execPath, ['-e', gate[1]], { input: JSON.stringify({ scenario, status, checks }), encoding: 'utf8', timeout: 5000 }).status === 0;
  assert.equal(accepts(full), true);
  assert.equal(accepts([...full].reverse()), true);
  assert.equal(accepts(full.slice(0, 1)), false);
  assert.equal(accepts([...full.slice(0, -1), full[0]]), false);
  assert.equal(accepts([...full.slice(0, -1), { name: 'unknown', status: 'pass' }]), false);
  assert.equal(accepts([{ ...full[0], status: 'fail' }, ...full.slice(1)]), false);
  assert.equal(accepts(full, 'blocked'), false);
  assert.equal(accepts(full, 'skip'), false);
  assert.equal(accepts(full, 'pass', 'other'), false);
  const runner = readFileSync(new URL('../../scripts/test-quickshell.mjs', import.meta.url), 'utf8');
  assert.match(runner, /if \(scenario === 'app-appearance'\) \{/);
  assert.match(runner, /fake-app-appearance\.py/);
});
