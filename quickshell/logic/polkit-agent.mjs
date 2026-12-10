// Rules for Pentad's polkit authentication agent (shell/PolkitAgentHost.qml). Polkit asks the agent
// of the session to confirm administrator actions (a time zone change, a mount, a system service);
// the agent shows the request and runs the PAM conversation. These helpers turn a snapshot of the
// Quickshell AuthFlow into what the dialog shows, so the view holds no decisions of its own.

// Polkit messages come from the action's policy file and PAM text from its modules: both are plain
// text of reasonable size. Longer text is cut, never laid out as markup.
export const maxMessageLength = 400;
export const maxInputLength = 512;
// The runtime file that tells `pentad doctor` the agent of this session is Pentad.
export const stateFileName = 'pentad-polkit.state';

const plain = value => typeof value === 'string' ? value : '';

export function cleanText(value, limit = maxMessageLength) {
  // Control characters (a stray escape sequence from a module) never reach the screen.
  const text = plain(value).replace(/[\u0000-\u0008\u000b-\u001f\u007f]/g, '').trim();
  return text.length > limit ? `${text.slice(0, limit - 1).replace(/\s+$/, '')}…` : text;
}

// The agent runs unless the user turned it off; a preview never registers with the system.
export function shouldRun({ enabled = true, preview = false } = {}) {
  return enabled !== false && !preview;
}

// PAM prompts read "Password: "; the field shows them as a placeholder, without the colon.
export function placeholder(prompt) {
  const text = cleanText(prompt, 80).replace(/[:：]\s*$/, '').trim();
  return text === '' ? 'Password' : text;
}

// One line per identity in the account chooser. `kind` lets the view translate the wording.
export function identityLabel(identity) {
  if (!identity) return { kind: 'unknown', name: '' };
  // Quickshell names the account property `string`; `name` is accepted for plain test data.
  const name = cleanText(identity.string ?? identity.name, 64) || String(identity.id ?? '');
  const display = cleanText(identity.displayName, 64);
  if (identity.isGroup) return { kind: 'group', name };
  if (display !== '' && display !== name) return { kind: 'user-full', name, display };
  return { kind: 'user', name };
}

function sameIdentity(a, b) {
  return !!a && !!b && a.id === b.id && !!a.isGroup === !!b.isGroup;
}

export function selectedIndex(identities, selected) {
  return Math.max(0, identities.findIndex(identity => sameIdentity(identity, selected)));
}

// pam_faillock's notice after too many wrong passwords: "(9 minutes left to unlock)" gives the
// minutes; "The account is locked due to 3 failed logins." gives 0 (locked, time unknown). null when
// the text is no lockout. While locked, PAM still asks but refuses even the right password.
export function lockoutMinutes(text) {
  const value = String(text || '');
  const minutes = /(\d+)\s*minutes?\s+left\s+to\s+unlock/i.exec(value);
  if (minutes) return Math.max(1, Number(minutes[1]));
  return /account (?:is )?locked/i.test(value) ? 0 : null;
}

// "9:41" for the seconds left of a lockout.
export function countdown(seconds) {
  const left = Math.max(0, Math.ceil(Number(seconds) || 0));
  return `${Math.floor(left / 60)}:${String(left % 60).padStart(2, '0')}`;
}

// The dialog's state. `flow` is a plain snapshot of AuthFlow; `submitted` is true from the moment
// the user sent an answer until PAM asks again or the request ends.
export function dialogView(flow, submitted = false) {
  if (!flow) return { active: false };
  const identities = Array.isArray(flow.identities) ? flow.identities : [];
  const supplementary = cleanText(flow.supplementaryMessage);
  const busy = !!submitted && !flow.isResponseRequired && !flow.isCompleted;
  let notice = '';
  let noticeIsError = false;
  if (supplementary !== '') {
    notice = supplementary;
    noticeIsError = !!flow.supplementaryIsError;
  } else if (flow.failed) {
    notice = 'wrong-password';
    noticeIsError = true;
  }
  const lockMinutes = lockoutMinutes(supplementary);
  if (lockMinutes !== null) {
    notice = 'locked';
    noticeIsError = true;
  }
  return {
    active: !flow.isCompleted,
    message: cleanText(flow.message) || 'An app wants to make a change that needs administrator rights.',
    iconName: cleanText(flow.iconName, 128),
    actionId: cleanText(flow.actionId, 200),
    identities: identities.map(identityLabel),
    selectedIndex: selectedIndex(identities, flow.selectedIdentity),
    chooseIdentity: identities.length > 1,
    answerRequired: !!flow.isResponseRequired,
    visibleAnswer: !!flow.responseVisible,
    placeholder: placeholder(flow.inputPrompt),
    notice,
    noticeIsError,
    lockMinutes,
    busy,
    canSubmit: !!flow.isResponseRequired && !busy,
  };
}

// What the state file holds: the process that owns the registered agent, or nothing.
export function stateText(registered, pid) {
  return registered && Number.isInteger(pid) && pid > 0 ? `registered ${pid}\n` : '';
}
