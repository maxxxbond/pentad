// The lock screen's PAM conversation and power actions, kept free of Qt so the rules are tested.
// The password itself never enters this module: the view keeps it and asks what to do with it.

// PamResult.Success in Quickshell. Any other value, known or not, keeps the session locked.
export const pamSuccess = 0;
export const maxInputLength = 512;
export const exitCodes = Object.freeze({ unlocked: 0, notAcquired: 1, lost: 3, noPam: 4 });

export function initialAuth() {
  return {
    phase: 'idle',      // idle | starting | verifying | prompt | unlocked
    attempts: 0,        // failed or aborted attempts; the view clears and shakes on change
    notice: '',         // a code from noticeText(), or 'pam' for the PAM text in pamNotice
    pamNotice: '',
    prompt: '',         // a follow-up question from PAM, shown verbatim as plain text
    promptVisible: false,
    secretUsed: false,
    pamError: false,
  };
}

const next = (state, changes) => Object.assign({}, state, changes);

function failed(state, notice, pamNotice = '', pamError = false) {
  return next(state, {
    phase: 'idle', attempts: state.attempts + 1, notice, pamNotice,
    prompt: '', promptVisible: false, secretUsed: false, pamError,
  });
}

// The user pressed Enter. 'start' begins a conversation with the typed password held by the view;
// 'respond' answers the PAM question on screen with the typed text.
export function submit(state, hasText) {
  if (!hasText) return { state, action: 'none' };
  if (state.phase === 'idle')
    return { state: next(state, { phase: 'starting', notice: '', pamNotice: '', secretUsed: false, pamError: false }), action: 'start' };
  if (state.phase === 'prompt')
    return { state: next(state, { phase: 'verifying', prompt: '', promptVisible: false }), action: 'respond' };
  return { state, action: 'none' };
}

// PAM sent a message. Only the first hidden prompt of a conversation gets the typed password;
// anything else (a visible prompt, a second secret such as a one-time code or a new password)
// is handed to the user, so the password never answers a question it was not typed for.
export function message(state, { text, isError, responseRequired, responseVisible }) {
  const shown = cleanPamText(text);
  if (state.phase === 'unlocked' || state.phase === 'idle') return { state, action: 'none' };
  if (!responseRequired) {
    if (shown === '') return { state, action: 'none' };
    return { state: next(state, { notice: 'pam', pamNotice: shown, pamError: isError === true }), action: 'none' };
  }
  if (state.phase === 'starting' && !state.secretUsed && !responseVisible)
    return { state: next(state, { phase: 'verifying', secretUsed: true }), action: 'respond-secret' };
  return {
    state: next(state, { phase: 'prompt', prompt: shown, promptVisible: responseVisible === true }),
    action: 'ask',
  };
}

// The conversation ended. Only an exact success unlocks.
export function completed(state, result) {
  if (state.phase === 'unlocked' || state.phase === 'idle') return state;
  if (result === pamSuccess) return next(initialAuth(), { phase: 'unlocked', attempts: state.attempts });
  // An error message from PAM (a locked account, an expired password) explains more than ours.
  if (state.notice === 'pam' && state.pamError) return failed(state, 'pam', state.pamNotice, true);
  return failed(state, result === 2 ? 'unavailable' : result === 3 ? 'tooMany' : 'wrong');
}

// PamContext.start() refused, for example because the PAM service file is missing.
export function startFailed(state) {
  return state.phase === 'starting' ? failed(state, 'unavailable') : state;
}

// Escape on a PAM question the user cannot answer: the conversation is aborted, the field returns.
export function cancelled(state) {
  return state.phase === 'prompt' ? failed(state, '') : state;
}

export function timedOut(state) {
  return state.phase === 'unlocked' || state.phase === 'idle' ? state : failed(state, 'timeout');
}

export function busy(state) {
  return state.phase === 'starting' || state.phase === 'verifying' || state.phase === 'unlocked';
}

export function noticeText(code) {
  switch (code) {
  case 'wrong': return 'Wrong password';
  case 'unavailable': return 'Could not check the password.';
  case 'tooMany': return 'Too many attempts';
  case 'timeout': return 'The check did not answer.';
  default: return '';
  }
}

// PAM text is shown as plain text in one line; control characters and runaway length are dropped.
export function cleanPamText(value) {
  return String(value || '').replace(/[\u0000-\u001f\u007f]+/g, ' ').trim().slice(0, 200);
}

// Power actions offered while locked. Only an unconditional "yes" from logind shows a button, and
// the call never asks polkit interactively: its dialog would open under the lock, out of reach.
export const powerActions = Object.freeze(['suspend', 'reboot', 'poweroff']);
const loginManager = ['busctl', '--system', '--timeout=8', '--allow-interactive-authorization=no',
  'call', 'org.freedesktop.login1', '/org/freedesktop/login1', 'org.freedesktop.login1.Manager'];
const methods = Object.freeze({ suspend: 'Suspend', reboot: 'Reboot', poweroff: 'PowerOff' });

export function powerCapabilityCommand(action) {
  return powerActions.includes(action) ? loginManager.concat(['Can' + methods[action]]) : null;
}

export function powerCommand(action) {
  return powerActions.includes(action) ? loginManager.concat([methods[action], 'b', 'false']) : null;
}

export function powerAllowed(output) {
  return /^s "yes"$/.test(String(output || '').trim());
}


// pam_faillock. The lock reads the same records and settings the module does, so it can say how
// many tries are left and keep the field closed while logins are banned: during a ban PAM still
// asks for the password and then rejects even the right one, which reads as a wrong password.
export const faillockDefaults = Object.freeze({ deny: 3, failInterval: 900, unlockTime: 600 });
// The PAM files the lock's "login" service reads, where pam_faillock options may also be given.
export const faillockPamFiles = Object.freeze(['/etc/pam.d/login', '/etc/pam.d/system-local-login',
  '/etc/pam.d/system-login', '/etc/pam.d/system-auth']);
export const faillockConfigFile = '/etc/security/faillock.conf';

export function faillockCommand(user) {
  return typeof user === 'string' && /^[A-Za-z0-9._-]+$/.test(user) ? ['faillock', '--user', user] : null;
}

function faillockNumber(key, value) {
  const text = String(value).trim();
  if (key === 'unlockTime' && text === 'never') return 0;
  if (!/^\d+$/.test(text)) return null;
  return Number(text);
}

const faillockKeys = Object.freeze({ deny: 'deny', fail_interval: 'failInterval', unlock_time: 'unlockTime' });

// Settings as pam_faillock reads them: faillock.conf first, then arguments on the module's lines.
// `active` is false when no PAM file of the lock's service uses the module at all.
export function faillockOptions(configText, pamTexts) {
  const options = Object.assign({ active: false }, faillockDefaults);
  for (const raw of String(configText || '').split('\n')) {
    const line = raw.replace(/#.*$/, '').trim();
    const match = /^([a-z_]+)\s*=\s*(\S+)$/.exec(line);
    if (!match || !faillockKeys[match[1]]) continue;
    const value = faillockNumber(faillockKeys[match[1]], match[2]);
    if (value !== null) options[faillockKeys[match[1]]] = value;
  }
  for (const text of pamTexts || []) {
    for (const raw of String(text || '').split('\n')) {
      const line = raw.replace(/#.*$/, '').trim();
      const words = line.split(/\s+/);
      const at = words.findIndex(word => /(^|\/)pam_faillock\.so$/.test(word));
      if (at < 0 || !/^-?auth$/.test(words[0])) continue;
      options.active = true;
      for (const word of words.slice(at + 1)) {
        const match = /^([a-z_]+)=(\S+)$/.exec(word);
        if (!match || !faillockKeys[match[1]]) continue;
        const value = faillockNumber(faillockKeys[match[1]], match[2]);
        if (value !== null) options[faillockKeys[match[1]]] = value;
      }
    }
  }
  return options;
}

// `faillock --user NAME` prints one line per failure, in local time: "2026-12-12 21:20:03 TTY :0 V".
// Only valid records count, as in the module. Returns their times in seconds.
export function faillockRecords(output) {
  const times = [];
  for (const line of String(output || '').split('\n')) {
    const match = /^(\d{4})-(\d{2})-(\d{2}) (\d{2}):(\d{2}):(\d{2})\s.*\s(V|I)\s*$/.exec(line.trim() + ' ');
    if (!match || match[7] !== 'V') continue;
    const time = new Date(Number(match[1]), Number(match[2]) - 1, Number(match[3]),
      Number(match[4]), Number(match[5]), Number(match[6])).getTime() / 1000;
    if (Number.isFinite(time)) times.push(time);
  }
  return times;
}

// The ban as pam_faillock decides it (check_tally): failures within fail_interval of the latest
// one, against deny. `until` is when logins open again in seconds, 0 for a ban only an
// administrator lifts. `left` is how many wrong passwords may still be typed before a ban.
export function faillockState(times, options, now) {
  const free = { locked: false, until: 0, left: -1 };
  if (!options || !options.active || !(options.deny > 0)) return free;
  const latest = times.length > 0 ? Math.max.apply(null, times) : 0;
  const failures = times.filter(time => latest - time < options.failInterval).length;
  if (failures >= options.deny && (options.unlockTime === 0 || now <= latest + options.unlockTime))
    return { locked: true, until: options.unlockTime === 0 ? 0 : latest + options.unlockTime, left: 0 };
  const recent = times.filter(time => now - time < options.failInterval).length;
  return { locked: false, until: 0, left: Math.max(0, options.deny - recent) };
}

// "7:42" for the countdown under the field; hours only for very long bans.
export function countdownText(seconds) {
  const total = Math.max(0, Math.ceil(seconds));
  const hours = Math.floor(total / 3600);
  const minutes = Math.floor(total % 3600 / 60);
  const two = value => (value < 10 ? '0' : '') + value;
  return hours > 0 ? hours + ':' + two(minutes) + ':' + two(total % 60) : minutes + ':' + two(total % 60);
}

// The keyboard layout the lock names. Hyprland keeps a layout per keyboard device, and one
// physical keyboard is often several devices: a layout toggle (Caps Lock with grp:caps_toggle,
// say) switches only the device it was pressed on. The label follows the keyboard named by the
// latest activelayout event, else the main one, and `inStep` is false while the keyboards that
// share its layout list disagree, so the lock can move them all to the label's layout.
export function keyboardLayout(devicesJson, preferredName) {
  let keyboards;
  try {
    keyboards = JSON.parse(devicesJson).keyboards;
  } catch (error) {
    return null;
  }
  if (!Array.isArray(keyboards) || keyboards.length === 0) return null;
  const keyboard = keyboards.find(item => preferredName && item.name === preferredName)
    || keyboards.find(item => item.main) || keyboards[0];
  const names = String(keyboard.layout || '').split(',');
  const index = Number(keyboard.active_layout_index) || 0;
  const code = names[index] || '';
  const inStep = keyboards.every(item => String(item.layout || '') !== String(keyboard.layout || '')
    || (Number(item.active_layout_index) || 0) === index);
  return {
    name: String(keyboard.name || ''),
    index,
    label: code !== '' ? code.toUpperCase() : String(keyboard.active_keymap || ''),
    inStep: names.length < 2 || inStep,
  };
}

// The keyboard an `activelayout>>KEYBOARD,LAYOUT` event names. The layout's own name may hold a
// comma ("English (US, intl.)"), the keyboard's never does.
export function layoutEventKeyboard(data) {
  const text = String(data || '');
  const comma = text.indexOf(',');
  return comma > 0 ? text.slice(0, comma) : '';
}

export function syncLayoutCommand(index) {
  return Number.isInteger(index) && index >= 0 ? ['hyprctl', 'switchxkblayout', 'all', String(index)] : null;
}
