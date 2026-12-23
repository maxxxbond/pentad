// What the Stash's item menu can do with the selected entries beyond opening and copying them:
// the route verbs ("Send to"). Qt-free; the view turns these entries into PentadMenu rows.
//
// The way out follows the send card (logic/center-panel.mjs sendTarget), so the Stash and the card always
// agree: Settings → Network → Sending files picks the phone, LocalSend or both, and a choice that cannot
// work right now falls back to the one that can.

import { sendTarget } from './center-panel.mjs';
import { can, shareableUris } from './phone.mjs';
import { orEnglish } from './i18n.mjs';
import { shelfDragUri } from './shelf.mjs';

// The address each entry goes out as: the local file while it exists, otherwise its web address.
// Notes have neither and are left out. `infoFor(entry)` gives the file's metadata, as in the view.
export function sendableUris(entries, infoFor) {
  const list = Array.isArray(entries) ? entries : [];
  const info = typeof infoFor === 'function' ? infoFor : () => null;
  const uris = [];
  for (const entry of list) {
    if (!entry || typeof entry !== 'object') continue;
    const uri = shelfDragUri(entry, info(entry));
    if (uri && /^(file|https?):\/\//i.test(uri) && uris.indexOf(uri) < 0) uris.push(uri);
  }
  return uris;
}

export function localUris(uris) {
  return (Array.isArray(uris) ? uris : []).filter(uri => /^file:\/\//i.test(uri));
}

// The "Send to" rows for a selection.
//   uris               sendableUris() of the selection
//   count              how many entries are selected (notes included)
//   phone              services.phone.primary, or null
//   phoneAvailable     KDE Connect answered (services.phone.state.kind === 'ready')
//   method             interface.sendFiles
//   localSendInstalled the LocalSend program is on PATH
// Each row is { text, action: 'send-phone' | 'send-localsend', enabled, description }. No row at all
// when nothing on this computer can send, so the menu stays as it was without KDE Connect or LocalSend.
export function routeActions(options, tr) {
  const t = orEnglish(tr);
  const value = options && typeof options === 'object' ? options : {};
  const uris = Array.isArray(value.uris) ? value.uris : [];
  const count = Math.max(Number(value.count) || 0, uris.length);
  const phone = value.phone || null;
  const phoneCanShare = can(phone, 'share');
  const target = sendTarget(value.method, phoneCanShare, value.localSendInstalled === true, false);
  const skipped = count - uris.length;
  const nothing = t.text(count > 1 ? 'Notes cannot be sent. Copy them instead.' : 'A note cannot be sent. Copy it instead.');
  const someSkipped = skipped > 0 ? t.plural(skipped, '{count} note stays here.', '{count} notes stay here.') : '';

  const rows = [];
  const phoneRow = () => {
    const tooMany = !shareableUris(uris).ok && uris.length > 0;
    rows.push({
      text: t.text('Send to {name}', { name: phone.name }),
      action: 'send-phone',
      enabled: uris.length > 0 && !tooMany,
      description: uris.length === 0 ? nothing : tooMany ? t.text('Send at most 64 items at once.') : someSkipped,
    });
  };
  const localRow = () => {
    const files = localUris(uris);
    const links = uris.length - files.length;
    rows.push({
      text: t.text('Send with LocalSend'),
      action: 'send-localsend',
      enabled: files.length > 0,
      description: files.length === 0
        ? (uris.length === 0 ? nothing : t.text('LocalSend takes files only.'))
        : links > 0 ? t.plural(links, '{count} link stays here.', '{count} links stay here.') : someSkipped,
    });
  };

  if (target === 'phone') phoneRow();
  else if (target === 'localsend') localRow();
  else if (target === 'ask') { phoneRow(); localRow(); }
  else if (value.phoneAvailable === true) {
    // KDE Connect runs but no paired phone is in reach: say so instead of hiding the way out.
    rows.push({ text: t.text('Send to phone'), action: 'send-phone', enabled: false, description: t.text('No phone connected') });
  }
  return rows;
}
