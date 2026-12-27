// The self-check: what Pentad can do, and what of it does not work on this computer yet. Qt-free;
// services/SelfCheck.qml gathers the facts (Hotkeys' plan, tools/pentad_selfcheck.py) and sends the
// notification, and features/settings/SettingsSetupCheck.qml shows the list in Settings and the tour.
//
// Written for the QML JavaScript engine too: no object spread, no flat/flatMap, no `??`.
import { occupancy, bindCombo, ownerOf } from './hotkeys.mjs';
import { layoutsFrom, parseOption } from './input-settings.mjs';

// The features worth knowing, in the order the list shows them.
//   actions   hotkey ids (logic/hotkeys.mjs); the first one's key is shown beside the feature
//   features  rows of `pentad doctor` (FEATURES in tools/pentad_doctor.py), by label
//   folders   the places it saves to (FOLDERS in tools/pentad_selfcheck.py)
//   service   its programs need a system service set up too, so the list names them without Install
//   notify    the parts a person misses at once: an action id or a feature label. Only these are
//             worth a notification; everything else waits in the list.
export const CAPABILITIES = Object.freeze([
  { id: 'search', icon: 'material/radio-button-checked-symbolic.svg', label: 'Spotlight',
    purpose: 'Find apps, files, emoji and answers.',
    actions: ['search', 'emoji'], features: ['Opening apps and links'], notify: ['Opening apps and links'] },
  { id: 'windows', icon: 'fluent/fluent-desktop-symbolic.svg', label: 'Windows and workspaces',
    purpose: 'See every workspace and move windows between them.',
    actions: ['overview'], features: [], notify: ['overview'], switcher: 'window-next' },
  { id: 'screenshots', icon: 'material/screenshot-region-symbolic.svg', label: 'Screenshots',
    purpose: 'Capture a region, a window or a display, then mark it up.',
    actions: ['screenshot-monitor', 'screenshot-edit', 'screenshot-copy', 'screenshot-window'],
    features: ['Screenshots'], folders: ['screenshots'], notify: ['screenshot-monitor', 'screenshot-edit', 'Screenshots'] },
  { id: 'clipboard', icon: 'material/tools/text-snippet-symbolic.svg', label: 'Clipboard history',
    purpose: 'Paste anything you copied earlier.',
    actions: ['clipboard'], features: ['Clipboard history'], notify: ['clipboard', 'Clipboard history'] },
  { id: 'sound', icon: 'tabler/volume-symbolic.svg', label: 'Sound',
    purpose: 'Volume for each app and a switch between outputs.',
    actions: [], features: ['Volume', 'Switching audio output'], notify: ['Volume'] },
  { id: 'recording', icon: 'material/videocam-symbolic.svg', label: 'Screen recording',
    purpose: 'Record an area or the whole display.',
    actions: ['capture-record'], features: ['Screen recording'], folders: ['recordings'], notify: [] },
  { id: 'screen-text', icon: 'material/ocr-symbolic.svg', label: 'Text on the screen',
    purpose: 'Copy or translate any text you can see.',
    actions: ['capture-text', 'text-translate'], features: ['Text recognition', 'Translation'], notify: [] },
  { id: 'file-tools', icon: 'material/tools/folder-open-symbolic.svg', label: 'File tools',
    purpose: 'Convert, compress and join PDFs, pictures, audio and video.',
    actions: ['tools'], features: ['PDF tools', 'Image tools and wallpaper colors', 'Audio and video tools', 'Archives'], notify: [] },
  { id: 'stash', icon: 'material/stash/push-pin-symbolic.svg', label: 'Stash',
    purpose: 'Keep files, links and notes at hand while you work.',
    actions: ['stash', 'shelf'], features: ['Stash clipboard'], notify: [] },
  { id: 'connections', icon: 'material/wifi-symbolic.svg', label: 'Network and Bluetooth',
    purpose: 'Networks, VPN and devices in the control center.',
    actions: ['control-center'], features: ['Network and VPN', 'Bluetooth'], service: true, notify: [] },
  { id: 'game-clips', icon: 'material/activity/sports-esports-symbolic.svg', label: 'Game clips',
    purpose: 'Save the last minutes of a game after they happened.',
    actions: ['capture-replay', 'game-overlay'], features: ['Instant replay'], folders: ['clips'], notify: [] },
  { id: 'phone', icon: 'material/phone/phonelink-ring-symbolic.svg', label: 'Phone',
    purpose: 'Send files to your phone and see its battery.',
    actions: [], features: ['Phone link'], notify: [] },
].map(function(item) { return Object.freeze(item); }));

const FOLDER_REASONS = ['file', 'readonly'];
export const LAYOUT_KEYS = Object.freeze(['kb_layout', 'kb_variant', 'kb_options']);
export const MAX_SEEN = 100;
export const MAX_PACKAGES = 16;

const isObject = value => value !== null && typeof value === 'object' && !Array.isArray(value);
const list = value => (Array.isArray(value) ? value : []);

export function doctorFeatures() {
  const out = [];
  for (const item of CAPABILITIES) for (const name of item.features) if (out.indexOf(name) < 0) out.push(name);
  return out;
}

// ---- the helper's reply ----

// { missing: { label: [{ name, packages }] }, canInstall, keyboard, folders: { name: { reason, path } },
// deadShell: { name, path } | null }, or null when it did not answer.
// A feature the reply does not name counts as working, so a failed look-up raises no false alarm.
export function parseReply(reply) {
  if (!isObject(reply) || reply.ok !== true || !isObject(reply.missing)) return null;
  const missing = {};
  for (const label of Object.keys(reply.missing)) {
    missing[label] = list(reply.missing[label]).filter(function(need) { return isObject(need) && typeof need.name === 'string'; })
      .map(function(need) { return { name: need.name, packages: list(need.packages).filter(function(name) { return typeof name === 'string'; }) }; });
  }
  const keyboard = {};
  if (isObject(reply.keyboard)) {
    for (const key of LAYOUT_KEYS) {
      const value = parseOption(key, reply.keyboard[key]);
      if (typeof value === 'string') keyboard[key] = value;
    }
  }
  const folders = {};
  if (isObject(reply.folders)) {
    for (const name of Object.keys(reply.folders)) {
      const problem = reply.folders[name];
      if (isObject(problem) && FOLDER_REASONS.indexOf(problem.reason) >= 0 && typeof problem.path === 'string')
        folders[name] = { reason: problem.reason, path: problem.path };
    }
  }
  const shell = reply.deadShell;
  const deadShell = isObject(shell) && typeof shell.name === 'string' && shell.name && typeof shell.path === 'string'
    ? { name: shell.name, path: shell.path } : null;
  return { missing: missing, canInstall: reply.canInstall === true, keyboard: keyboard, folders: folders, deadShell: deadShell };
}

// ---- the keyboard layout ----

function layoutText(layout, variant) {
  return layoutsFrom(layout, variant).map(function(item) { return item.variant ? item.code + ' (' + item.variant + ')' : item.code; }).join(', ');
}
function optionText(value) {
  return String(value || '').split(',').map(function(item) { return item.trim(); }).filter(Boolean).join(', ');
}

// The difference between the layout Settings saved (input.json) and the one Hyprland uses, or null.
// Only what the person set in Pentad is compared; the rest belongs to their Hyprland config.
export function layoutDifference(overrides, live) {
  if (!isObject(overrides) || !isObject(live)) return null;
  const saved = {}, now = {};
  for (const key of LAYOUT_KEYS) {
    if (typeof live[key] !== 'string') return null;
    now[key] = live[key];
    saved[key] = typeof overrides[key] === 'string' ? overrides[key] : live[key];
  }
  const savedLayout = layoutText(saved.kb_layout, saved.kb_variant), liveLayout = layoutText(now.kb_layout, now.kb_variant);
  if (savedLayout !== liveLayout) return { saved: savedLayout, live: liveLayout, values: now };
  const savedOptions = optionText(saved.kb_options), liveOptions = optionText(now.kb_options);
  if (savedOptions !== liveOptions) return { saved: savedOptions, live: liveOptions, values: now };
  return null;
}

// ---- the issues ----

// Hyprland's Lua config reports a bind without a description as a bare dispatcher name, which tells
// a person nothing.
function bindName(label) {
  const text = String(label || '').trim();
  return /^[a-z_.]*$/i.test(text) ? '' : text;
}

// A real one-word description ("Flameshot") is still useful; a bare Lua
// dispatcher with an opaque function reference is not an app identity.
export function holderFor(combo, label, binds, actions) {
  const owner = list(binds).find(bind => bindCombo(bind) === combo && !ownerOf(bind, list(actions)));
  const description = owner && typeof owner.description === 'string' ? owner.description.trim().slice(0, 80) : '';
  return description || bindName(label);
}

// `facts`: { status, binds, actions, keysError (Hotkeys.qml; status null when Pentad does not manage
// the keys here), reply (parseReply), overrides, replayOn (instant replay is on) }.
// Each issue: { id, capability, kind: key | programs | folder | switcher | layout | keys | shell, notify, ... }.
export function findIssues(facts) {
  const issues = [];
  const reply = facts.reply || null;
  const status = isObject(facts.status) ? facts.status : null;
  for (const item of CAPABILITIES) {
    const needs = [];
    let urgent = false;
    for (const label of item.features) {
      const missing = reply ? list(reply.missing[label]) : [];
      if (!missing.length) continue;
      if (item.notify.indexOf(label) >= 0) urgent = true;
      for (const need of missing) if (!needs.some(function(other) { return other.name === need.name; })) needs.push(need);
    }
    if (needs.length) {
      const packages = [];
      for (const need of needs) for (const name of need.packages) if (packages.indexOf(name) < 0) packages.push(name);
      issues.push({ id: 'programs:' + item.id, capability: item.id, kind: 'programs', notify: urgent,
        programs: needs.map(function(need) { return need.name; }), packages: reply.canInstall && !item.service ? packages : [] });
    }
    for (const name of list(item.folders)) {
      const problem = reply ? reply.folders[name] : null;
      if (!problem) continue;
      issues.push({ id: 'folder:' + name, capability: item.id, kind: 'folder',
        notify: name !== 'clips' || facts.replayOn === true,
        reason: problem.reason, path: problem.path });
    }
    if (!status) continue;
    for (const id of item.actions) {
      const entry = status[id];
      if (!entry || entry.state !== 'taken') continue;
      issues.push({ id: 'key:' + id, capability: item.id, kind: 'key', notify: item.notify.indexOf(id) >= 0,
        action: id, combo: entry.combo, holder: holderFor(entry.combo, entry.label, facts.binds, facts.actions) });
    }
    if (item.switcher && list(facts.binds).length) {
      const used = occupancy(facts.binds, list(facts.actions));
      const bound = Object.keys(used).some(function(combo) { return used[combo].some(function(bind) { return bind.owner === item.switcher; }); });
      if (!bound) issues.push({ id: 'switcher', capability: item.id, kind: 'switcher', notify: false });
    }
  }
  if (status && facts.keysError) issues.push({ id: 'keys', capability: '', kind: 'keys', notify: false });
  // Volume, media and brightness keys often go through the shell a distribution ships.
  if (reply && reply.deadShell) issues.push({ id: 'shell', capability: '', kind: 'shell', notify: true, name: reply.deadShell.name, path: reply.deadShell.path });
  const difference = reply ? layoutDifference(facts.overrides, reply.keyboard) : null;
  if (difference) issues.push({ id: 'layout', capability: '', kind: 'layout', notify: true, saved: difference.saved, live: difference.live, values: difference.values });
  return issues;
}

// The list's rows: every feature with its key and the first thing that stands in its way.
export function rows(issues, status) {
  return CAPABILITIES.map(function(item) {
    const entry = isObject(status) && item.actions.length ? status[item.actions[0]] : null;
    return { id: item.id, icon: item.icon, label: item.label, purpose: item.purpose,
      combo: entry && entry.state === 'bound' ? entry.combo : '',
      issue: list(issues).find(function(issue) { return issue.capability === item.id; }) || null };
  });
}
export function generalIssues(issues) {
  return list(issues).filter(function(issue) { return issue.capability === ''; });
}

// Every package the list offers, for one install with one password. The installer
// (tools/pentad_widgets.py) takes 16 at a time; the rest stay in the list for the next press.
export function allPackages(issues) {
  const out = [];
  for (const issue of list(issues)) for (const name of list(issue.packages)) if (out.indexOf(name) < 0) out.push(name);
  return out.slice(0, MAX_PACKAGES);
}

// ---- words ----

const labelOf = id => (CAPABILITIES.find(function(item) { return item.id === id; }) || { label: 'Pentad' }).label;

export function title(issue, t) {
  if (issue.kind === 'key') return issue.capability === 'screenshots' ? t('Screenshot shortcut in use')
    : t('{feature} shortcut in use', { feature: t(labelOf(issue.capability)) });
  if (issue.kind === 'programs') return t('{feature}: not ready yet', { feature: t(labelOf(issue.capability)) });
  if (issue.kind === 'folder') return t('{feature}: nowhere to save', { feature: t(labelOf(issue.capability)) });
  if (issue.kind === 'layout') return t('The keyboard layout is not the one in Settings');
  if (issue.kind === 'keys') return t('Pentad could not set its shortcuts');
  if (issue.kind === 'shell') return t('Some keys still call {shell}', { shell: issue.name });
  return t('Alt+Tab does not reach Pentad');
}

export function detail(issue, t) {
  if (issue.kind === 'key') return issue.holder ? t('{key} is taken by “{shortcut}”.', { key: issue.combo, shortcut: issue.holder })
    : t('{key} is taken by another shortcut.', { key: issue.combo });
  if (issue.kind === 'programs') return t('Needs {programs}.', { programs: issue.programs.join(', ') });
  if (issue.kind === 'folder') return issue.reason === 'file'
    ? t('{path} is a file, not a folder.', { path: issue.path })
    : t('Pentad cannot write to {path}.', { path: issue.path });
  if (issue.kind === 'layout') return issue.live && issue.saved
    ? t('The keyboard uses {live}, Settings has {saved}.', { live: issue.live, saved: issue.saved })
    : t('Something outside Pentad changed it.');
  if (issue.kind === 'keys') return t('Hyprland did not take them.');
  if (issue.kind === 'shell') return t('{shell} is not running, so its shortcuts in {path} do nothing.', { shell: issue.name, path: issue.path });
  return t('Run “pentad setup” in a terminal to see the line to add.');
}

// The buttons, the main one first: [{ id, label }].
export function fixes(issue, t) {
  if (issue.kind === 'key') return [{ id: 'fix', label: t('Resolve shortcut') }];
  if (issue.kind === 'programs') return issue.packages.length ? [{ id: 'fix', label: t('Install') }] : [];
  if (issue.kind === 'folder' || issue.kind === 'shell') return [{ id: 'fix', label: t('Check again') }];
  if (issue.kind === 'layout') return [{ id: 'fix', label: t('Use the one in Settings') }, { id: 'keep', label: t('Keep the current one') }];
  if (issue.kind === 'keys') return [{ id: 'fix', label: t('Try again') }];
  return [];
}

// The confirmation after a fix that was pressed in the notification.
export function done(issue, t) {
  if (issue.kind === 'key') return t('Shortcut settings');
  if (issue.kind === 'programs') return t('{feature}: ready', { feature: t(labelOf(issue.capability)) });
  if (issue.kind === 'folder') return t('{feature}: ready', { feature: t(labelOf(issue.capability)) });
  if (issue.kind === 'shell') return t('No shortcut calls {shell} any more', { shell: issue.name });
  return t('Keyboard layout saved');
}

// ---- the notification ----

// What to say now. `seen` are the ids the person was already told about; an issue is told once, and
// again only if it went away and came back. Returns { notify: [issue], seen: [id] }.
export function decide(issues, seen) {
  const known = list(seen);
  const urgent = list(issues).filter(function(issue) { return issue.notify; });
  return { notify: urgent.filter(function(issue) { return known.indexOf(issue.id) < 0; }),
    seen: urgent.map(function(issue) { return issue.id; }).slice(0, MAX_SEEN) };
}

export function sameSeen(a, b) {
  return list(a).slice().sort().join('\n') === list(b).slice().sort().join('\n');
}

// The interface document's `setupSeen`.
export function validSeen(value) {
  return Array.isArray(value) && value.length <= MAX_SEEN
    && value.every(function(id) { return typeof id === 'string' && /^[a-z][a-z0-9:.-]{0,79}$/.test(id); });
}

// { title, body, actions: [{ id, label }] } for one notice about everything new. Two features that
// save to the same broken place read as one line.
export function notice(issues, t) {
  const show = { id: 'show', label: t('Show') };
  if (issues.length === 1) {
    const buttons = fixes(issues[0], t);
    return { title: title(issues[0], t), body: detail(issues[0], t), actions: issues[0].kind === 'layout' || issues[0].kind === 'key' ? buttons : buttons.concat([show]) };
  }
  return { title: t('Some of Pentad is not set up yet'),
    body: issues.map(function(issue) { return detail(issue, t); }).filter(function(line, index, all) { return all.indexOf(line) === index; }).join('\n'), actions: [show] };
}
