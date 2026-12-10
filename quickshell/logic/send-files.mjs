// Sending files off the computer: to the paired phone through KDE Connect, or into the LocalSend app.
// Qt-free. The phone is a device, so it lives in the right panel; sending to it is a destination, so the
// left drawer offers it while something is dragged (2026-12-10).

// How dropped files leave the computer (interface.sendFiles in Settings → Network → Sending files).
export const SEND_METHODS = Object.freeze(['auto', 'kdeconnect', 'localsend', 'ask']);
export const SEND_DEFAULT = 'auto';

// Where a drop goes: 'phone' (KDE Connect to the paired phone), 'localsend' (the LocalSend app opens with
// the files, the user picks the device there), 'ask' (both are offered) or '' (nothing can send). A choice
// that cannot work right now falls back to the one that can, so a drop never lands nowhere.
export function sendTarget(method, phoneCanShare, localSendInstalled) {
  const phone = !!phoneCanShare;
  const local = !!localSendInstalled;
  const chosen = SEND_METHODS.indexOf(method) >= 0 ? method : SEND_DEFAULT;
  if (chosen === 'ask' && phone && local) return 'ask';
  if (chosen === 'localsend' && local) return 'localsend';
  if (chosen === 'kdeconnect' && phone) return 'phone';
  if (phone) return 'phone';
  return local ? 'localsend' : '';
}

// The drop targets the drawer shows for a method: one for a single way, both for "Ask each time",
// none when nothing can send. The choice is made by where the files are released.
export function sendTargets(method, phoneCanShare, localSendInstalled) {
  const target = sendTarget(method, phoneCanShare, localSendInstalled);
  if (target === 'ask') return ['phone', 'localsend'];
  return target ? [target] : [];
}

// Whether a held item can go to a target while it is still being dragged: the phone takes local files
// and web links, LocalSend only local files. Items whose kind is not known yet are not ruled out.
export function targetTakes(target, items) {
  const list = Array.isArray(items) ? items : [];
  if (!list.length) return target === 'phone' || target === 'localsend';
  if (target === 'phone') return list.every(item => item && (item.kind === 'file' || item.kind === 'url'));
  if (target === 'localsend') return list.every(item => item && item.kind === 'file');
  return false;
}
