import test from 'node:test';
import assert from 'node:assert/strict';
import {
  cleanText, countdown, dialogView, identityLabel, lockoutMinutes, placeholder, selectedIndex, shouldRun, stateText, maxMessageLength,
} from '../../quickshell/logic/polkit-agent.mjs';

const flow = (overrides = {}) => Object.assign({
  message: 'Authentication is required to set the system timezone.',
  iconName: 'preferences-system-time',
  actionId: 'org.freedesktop.timedate1.set-timezone',
  identities: [{ id: 1000, string: 'user', displayName: 'Some User', isGroup: false }],
  selectedIdentity: { id: 1000, isGroup: false },
  isResponseRequired: true,
  inputPrompt: 'Password: ',
  responseVisible: false,
  supplementaryMessage: '',
  supplementaryIsError: false,
  isCompleted: false,
  failed: false,
}, overrides);

test('the agent runs unless turned off, and never in a preview', () => {
  assert.equal(shouldRun(), true);
  assert.equal(shouldRun({ enabled: true }), true);
  assert.equal(shouldRun({ enabled: false }), false);
  assert.equal(shouldRun({ enabled: true, preview: true }), false);
});

test('text from polkit and PAM is plain, bounded and free of control characters', () => {
  assert.equal(cleanText('  Mount \u001b[31mdisk\u0007 '), 'Mount [31mdisk');
  assert.equal(cleanText(null), '');
  const long = cleanText('x'.repeat(maxMessageLength + 50));
  assert.equal(long.length, maxMessageLength);
  assert.ok(long.endsWith('…'));
});

test('a PAM prompt becomes a placeholder without its colon', () => {
  assert.equal(placeholder('Password: '), 'Password');
  assert.equal(placeholder('Verification code:'), 'Verification code');
  assert.equal(placeholder(''), 'Password');
});

test('accounts are labelled by name, with the full name when it differs', () => {
  assert.deepEqual(identityLabel({ id: 0, string: 'root', displayName: 'root', isGroup: false }), { kind: 'user', name: 'root' });
  assert.deepEqual(identityLabel({ id: 1000, string: 'user', displayName: 'Some User' }),
    { kind: 'user-full', name: 'user', display: 'Some User' });
  assert.deepEqual(identityLabel({ id: 998, string: 'wheel', isGroup: true }), { kind: 'group', name: 'wheel' });
  assert.deepEqual(identityLabel({ id: 1001, string: '' }), { kind: 'user', name: '1001' });
});

test('the selected account is found by id and kind, the first one by default', () => {
  const list = [{ id: 0, isGroup: false }, { id: 1000, isGroup: false }, { id: 1000, isGroup: true }];
  assert.equal(selectedIndex(list, { id: 1000, isGroup: true }), 2);
  assert.equal(selectedIndex(list, { id: 1000, isGroup: false }), 1);
  assert.equal(selectedIndex(list, null), 0);
});

test('a fresh request asks for the password and can be submitted', () => {
  const view = dialogView(flow());
  assert.equal(view.active, true);
  assert.equal(view.message, 'Authentication is required to set the system timezone.');
  assert.equal(view.placeholder, 'Password');
  assert.equal(view.visibleAnswer, false);
  assert.equal(view.chooseIdentity, false);
  assert.equal(view.canSubmit, true);
  assert.equal(view.busy, false);
  assert.equal(view.notice, '');
});

test('after a submit the dialog waits until PAM answers', () => {
  const waiting = dialogView(flow({ isResponseRequired: false }), true);
  assert.equal(waiting.busy, true);
  assert.equal(waiting.canSubmit, false);
  // PAM asks again (a second factor or a new attempt): the field is open once more.
  const asked = dialogView(flow({ isResponseRequired: true }), true);
  assert.equal(asked.busy, false);
  assert.equal(asked.canSubmit, true);
});

test('a failed attempt says so, and PAM text wins when there is some (a lockout gets its own notice)', () => {
  const failed = dialogView(flow({ failed: true }));
  assert.equal(failed.notice, 'wrong-password');
  assert.equal(failed.noticeIsError, true);
  const locked = dialogView(flow({ failed: true, supplementaryMessage: 'The account is locked due to 3 failed logins.', supplementaryIsError: true }));
  assert.equal(locked.notice, 'locked');
  assert.equal(locked.noticeIsError, true);
  const info = dialogView(flow({ supplementaryMessage: 'Place your finger on the reader', supplementaryIsError: false }));
  assert.equal(info.noticeIsError, false);
});

test('a visible question and several accounts are shown as such', () => {
  const view = dialogView(flow({
    responseVisible: true, inputPrompt: 'One-time code:',
    identities: [{ id: 0, string: 'root' }, { id: 1000, string: 'user', displayName: 'Some User' }],
    selectedIdentity: { id: 1000, isGroup: false },
  }));
  assert.equal(view.visibleAnswer, true);
  assert.equal(view.placeholder, 'One-time code');
  assert.equal(view.chooseIdentity, true);
  assert.equal(view.selectedIndex, 1);
  assert.equal(view.identities.length, 2);
});

test('an empty message gets a neutral explanation, and a finished flow closes the dialog', () => {
  assert.match(dialogView(flow({ message: '' })).message, /administrator rights/);
  assert.equal(dialogView(flow({ isCompleted: true })).active, false);
  assert.deepEqual(dialogView(null), { active: false });
});

test('the state file names the process only while the agent is registered', () => {
  assert.equal(stateText(true, 4242), 'registered 4242\n');
  assert.equal(stateText(false, 4242), '');
  assert.equal(stateText(true, 0), '');
  assert.equal(stateText(true, undefined), '');
});

test('a faillock lockout is read from PAM and stops the answer', () => {
  assert.equal(lockoutMinutes('(10 minutes left to unlock)'), 10);
  assert.equal(lockoutMinutes('(1 minute left to unlock)'), 1);
  assert.equal(lockoutMinutes('The account is locked due to 3 failed logins.'), 0);
  assert.equal(lockoutMinutes('Password: '), null);
  const view = dialogView(flow({ supplementaryMessage: '(9 minutes left to unlock)', supplementaryIsError: false }));
  assert.equal(view.notice, 'locked');
  assert.equal(view.lockMinutes, 9);
  assert.equal(dialogView(flow()).lockMinutes, null);
  assert.equal(countdown(581), '9:41');
  assert.equal(countdown(-3), '0:00');
});
