import test from 'node:test';
import assert from 'node:assert/strict';
import { busy, cancelled, cleanPamText, completed, countdownText, faillockCommand, faillockOptions,
  faillockRecords, faillockState, initialAuth, keyboardLayout, layoutEventKeyboard, message, noticeText,
  powerAllowed, powerCapabilityCommand, powerCommand, startFailed, submit, syncLayoutCommand,
  timedOut } from '../../quickshell/logic/lock-screen.mjs';

const secretPrompt = { text: 'Password: ', isError: false, responseRequired: true, responseVisible: false };

function started() {
  return submit(initialAuth(), true).state;
}

test('an empty submit or a submit while checking does nothing', () => {
  assert.equal(submit(initialAuth(), false).action, 'none');
  const state = started();
  assert.equal(state.phase, 'starting');
  assert.equal(busy(state), true);
  assert.equal(submit(state, true).action, 'none');
});

test('only the first hidden prompt is answered with the typed password', () => {
  const first = message(started(), secretPrompt);
  assert.equal(first.action, 'respond-secret');
  assert.equal(first.state.phase, 'verifying');
  const second = message(first.state, Object.assign({}, secretPrompt, { text: 'Verification code: ' }));
  assert.equal(second.action, 'ask');
  assert.equal(second.state.phase, 'prompt');
  assert.equal(second.state.prompt, 'Verification code:');
  assert.equal(busy(second.state), false);
  const answered = submit(second.state, true);
  assert.equal(answered.action, 'respond');
  assert.equal(answered.state.phase, 'verifying');
  const back = cancelled(second.state);
  assert.equal(back.phase, 'idle');
  assert.equal(back.prompt, '');
  assert.equal(cancelled(first.state), first.state);
});

test('a visible first prompt is never answered with the password', () => {
  const result = message(started(), { text: 'login:', isError: false, responseRequired: true, responseVisible: true });
  assert.equal(result.action, 'ask');
  assert.equal(result.state.promptVisible, true);
});

test('only an exact success unlocks; anything else counts as a failed attempt', () => {
  const verifying = message(started(), secretPrompt).state;
  assert.equal(completed(verifying, 0).phase, 'unlocked');
  for (const [result, notice] of [[1, 'wrong'], [2, 'unavailable'], [3, 'tooMany'], [7, 'wrong'], [undefined, 'wrong']]) {
    const after = completed(verifying, result);
    assert.equal(after.phase, 'idle', `result ${result}`);
    assert.equal(after.notice, notice);
    assert.equal(after.attempts, 1);
  }
});

test('an error message from PAM replaces the generic notice', () => {
  let state = message(started(), secretPrompt).state;
  state = message(state, { text: 'The account is locked due to 3 failed logins.\n(9 minutes left to unlock)',
    isError: true, responseRequired: false, responseVisible: false }).state;
  const after = completed(state, 1);
  assert.equal(after.notice, 'pam');
  assert.equal(after.pamNotice, 'The account is locked due to 3 failed logins. (9 minutes left to unlock)');
  assert.equal(after.pamError, true);
  const info = message(message(started(), secretPrompt).state,
    { text: 'Place your finger', isError: false, responseRequired: false, responseVisible: false }).state;
  assert.equal(completed(info, 1).notice, 'wrong');
});

test('late events after the outcome change nothing', () => {
  const unlocked = completed(message(started(), secretPrompt).state, 0);
  assert.equal(completed(unlocked, 1), unlocked);
  assert.equal(timedOut(unlocked), unlocked);
  assert.equal(message(unlocked, secretPrompt).action, 'none');
  const idle = initialAuth();
  assert.equal(completed(idle, 0), idle);
  assert.equal(message(idle, secretPrompt).action, 'none');
});

test('a refused start and a stalled check release the field with their own notice', () => {
  assert.equal(startFailed(started()).notice, 'unavailable');
  assert.equal(startFailed(initialAuth()).attempts, 0);
  const stalled = timedOut(message(started(), secretPrompt).state);
  assert.equal(stalled.phase, 'idle');
  assert.equal(stalled.notice, 'timeout');
});

test('every notice has English text for the catalog lookup', () => {
  const texts = ['wrong', 'unavailable', 'tooMany', 'timeout'].map(noticeText);
  for (const text of texts) assert.ok(typeof text === 'string' && text.length > 0);
  assert.equal(new Set(texts).size, texts.length);
  assert.equal(noticeText('other'), '');
});

test('PAM text is one plain line of bounded length', () => {
  assert.equal(cleanPamText('a\u0000b\r\n\tc\u007f'), 'a b c');
  assert.equal(cleanPamText(null), '');
  assert.equal(cleanPamText('x'.repeat(500)).length, 200);
});

test('power actions never ask polkit and need an unconditional yes', () => {
  assert.deepEqual(powerCommand('reboot').slice(-3), ['Reboot', 'b', 'false']);
  assert.ok(powerCommand('suspend').includes('--allow-interactive-authorization=no'));
  assert.equal(powerCapabilityCommand('poweroff').at(-1), 'CanPowerOff');
  assert.equal(powerCommand('logout'), null);
  assert.equal(powerCapabilityCommand('hibernate'), null);
  assert.equal(powerAllowed('s "yes"\n'), true);
  assert.equal(powerAllowed('s "challenge"'), false);
  assert.equal(powerAllowed(''), false);
});

const archSystemAuth = `#%PAM-1.0
auth       required                    pam_faillock.so      preauth
-auth      [success=2 default=ignore]  pam_systemd_home.so
auth       [success=1 default=bad]     pam_unix.so          try_first_pass nullok
auth       [default=die]               pam_faillock.so      authfail
auth       optional                    pam_permit.so
auth       required                    pam_faillock.so      authsucc
`;

function local(text) {
  const [date, time] = text.split(' ');
  const [y, m, d] = date.split('-').map(Number);
  const [h, mi, s] = time.split(':').map(Number);
  return new Date(y, m - 1, d, h, mi, s).getTime() / 1000;
}

test('faillock options follow the module defaults, faillock.conf and module arguments', () => {
  const plain = faillockOptions('# deny = 3\n', [archSystemAuth]);
  assert.deepEqual(plain, { active: true, deny: 3, failInterval: 900, unlockTime: 600 });
  const conf = faillockOptions('deny = 5\nunlock_time = never\nfail_interval=60 # short\n', [archSystemAuth]);
  assert.deepEqual(conf, { active: true, deny: 5, failInterval: 60, unlockTime: 0 });
  const args = faillockOptions('deny = 5', ['auth required pam_faillock.so preauth deny=4 unlock_time=120']);
  assert.equal(args.deny, 4);
  assert.equal(args.unlockTime, 120);
  assert.equal(faillockOptions('', ['auth required pam_unix.so', '# auth required pam_faillock.so preauth']).active, false);
});

test('faillock records keep only valid failures, in local time', () => {
  const output = `max:
When                Type  Source                                           Valid
2026-12-12 21:20:53 TTY   /dev/tty1                                            V
2026-12-12 21:21:01 RHOST 10.0.0.2                                             I
2026-12-12 21:21:23 SVC   login                                                V
`;
  assert.deepEqual(faillockRecords(output), [local('2026-12-12 21:20:53'), local('2026-12-12 21:21:23')]);
  assert.deepEqual(faillockRecords(''), []);
});

test('a ban follows pam_faillock: deny failures within the interval, until unlock_time passes', () => {
  const options = { active: true, deny: 3, failInterval: 900, unlockTime: 600 };
  const times = [1000, 1008, 1030];
  const banned = faillockState(times, options, 1100);
  assert.deepEqual(banned, { locked: true, until: 1630, left: 0 });
  assert.equal(faillockState(times, options, 1631).locked, false);
  assert.deepEqual(faillockState([1000, 1008], options, 1100), { locked: false, until: 0, left: 1 });
  assert.equal(faillockState([1000], options, 1000 + 901).left, 3);
  assert.deepEqual(faillockState(times, Object.assign({}, options, { unlockTime: 0 }), 99999), { locked: true, until: 0, left: 0 });
  assert.equal(faillockState(times, Object.assign({}, options, { active: false }), 1100).locked, false);
  assert.equal(faillockState(times, Object.assign({}, options, { deny: 0 }), 1100).locked, false);
});

test('the faillock command takes only a plain user name', () => {
  assert.deepEqual(faillockCommand('max'), ['faillock', '--user', 'max']);
  assert.equal(faillockCommand('../root'), null);
  assert.equal(faillockCommand('a b'), null);
  assert.equal(faillockCommand(''), null);
});

test('the countdown reads minutes and seconds', () => {
  assert.equal(countdownText(462), '7:42');
  assert.equal(countdownText(5.2), '0:06');
  assert.equal(countdownText(-3), '0:00');
  assert.equal(countdownText(3725), '1:02:05');
});

test('the layout label follows the keyboard being typed on and notices keyboards out of step', () => {
  const devices = JSON.stringify({ keyboards: [
    { name: 'razer-1', layout: 'de,ua', active_layout_index: 0, active_keymap: 'German (US)', main: true },
    { name: 'razer-2', layout: 'de,ua', active_layout_index: 1, active_keymap: 'Ukrainian', main: false },
    { name: 'power-button', layout: 'us', active_layout_index: 0, active_keymap: 'English (US)', main: false },
  ] });
  assert.deepEqual(keyboardLayout(devices, ''), { name: 'razer-1', index: 0, label: 'DE', inStep: false });
  assert.deepEqual(keyboardLayout(devices, 'razer-2'), { name: 'razer-2', index: 1, label: 'UA', inStep: false });
  assert.equal(keyboardLayout(devices, 'gone').name, 'razer-1');
  const together = JSON.stringify({ keyboards: [
    { name: 'a', layout: 'de,ua', active_layout_index: 1, main: true },
    { name: 'b', layout: 'de,ua', active_layout_index: 1 },
  ] });
  assert.equal(keyboardLayout(together, '').inStep, true);
  assert.equal(keyboardLayout('{"keyboards":[{"name":"x","layout":"","active_keymap":"Custom"}]}', '').label, 'Custom');
  assert.equal(keyboardLayout('nope', ''), null);
  assert.equal(keyboardLayout('{"keyboards":[]}', ''), null);
});

test('layout events name their keyboard; the sync moves every keyboard', () => {
  assert.equal(layoutEventKeyboard('razer-1,English (US, intl., with dead keys)'), 'razer-1');
  assert.equal(layoutEventKeyboard(''), '');
  assert.deepEqual(syncLayoutCommand(1), ['hyprctl', 'switchxkblayout', 'all', '1']);
  assert.equal(syncLayoutCommand(-1), null);
});
