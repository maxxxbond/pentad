// Camera, microphone and screen sharing in use: what the bar's privacy capsule shows and what its menu
// lists. The microphone comes from the audio service (microphone-use.mjs); the camera and the screen
// from the privacy service, which reads the PipeWire graph, the processes holding a camera device and
// Hyprland's screencast state.

const KINDS = ['camera', 'microphone', 'screen'];

function list(value) {
  return Array.isArray(value) ? value : [];
}

function apps(value) {
  return list(value)
    .filter(app => app && typeof app.key === 'string' && app.key)
    .map(app => ({ key: app.key, label: typeof app.label === 'string' && app.label ? app.label : app.key, muted: app.muted === true,
      pid: Number(app.pid) || 0 }));
}

// { camera, microphone, screen }, each { active, muted, apps }, from the two services' states.
// A state that is not ready counts as nothing in use, so a missing camera or PipeWire stays quiet.
export function privacyUsage(privacyState, audioState) {
  const privacy = privacyState && privacyState.kind === 'ready' && privacyState.value ? privacyState.value : {};
  const audio = audioState && audioState.kind === 'ready' && audioState.value ? audioState.value : {};
  const mic = audio.microphone || {};
  const camera = privacy.camera || {};
  const screen = privacy.screen || {};
  const micApps = apps(mic.apps);
  const cameraApps = apps(camera.apps);
  const screenApps = apps(screen.apps);
  return {
    camera: { active: camera.active === true || cameraApps.length > 0, muted: false, apps: cameraApps },
    microphone: { active: mic.active === true && micApps.length > 0, muted: mic.muted === true, apps: micApps },
    // Hyprland says a screencast runs even when PipeWire does not tell who reads it.
    screen: { active: screen.active === true || screenApps.length > 0, muted: false, apps: screenApps },
  };
}

// The dots in their fixed order: camera, microphone, screen.
export function privacyDots(usage) {
  const value = usage || {};
  return KINDS.filter(kind => value[kind] && value[kind].active)
    .map(kind => ({ kind, muted: kind === 'microphone' && value[kind].muted === true }));
}

function translate(text) {
  return typeof text === 'function' ? text : (source, args) => String(source).replace(/\{(\w+)\}/g, (_, key) => (args && key in args ? args[key] : ''));
}

function names(entry) {
  return entry.apps.map(app => app.label).join(', ');
}

// The tooltip: one line per thing in use, with who uses it. `hidden` lists the windows kept out of
// screen sharing ([{ address, label }], logic/app-menu.mjs); they are named while the screen is shared.
export function privacyHint(usage, text, hidden = []) {
  const t = translate(text);
  const value = usage || {};
  const lines = [];
  for (const kind of KINDS) {
    const entry = value[kind];
    if (!entry || !entry.active) continue;
    const who = names(entry);
    if (kind === 'camera') lines.push(who ? t('Camera: {apps}', { apps: who }) : t('Camera in use'));
    else if (kind === 'microphone') lines.push(entry.muted ? t('Microphone muted: {apps}', { apps: who }) : t('Microphone: {apps}', { apps: who }));
    else {
      lines.push(who ? t('Screen shared with {apps}', { apps: who }) : t('Screen is being shared'));
      const kept = list(hidden).filter(item => item && item.address);
      if (kept.length) lines.push(t('Hidden from sharing: {windows}', { windows: kept.map(item => item.label || item.address).join(', ') }));
    }
  }
  return lines.join('\n');
}

// The press menu, as rows the tray menu draws: a caption per thing in use, its apps (a press shows the
// app's window), then what can be done about it. While the screen is shared, the windows kept out of it
// (`hidden`, as for privacyHint) follow; a press shows one in the share again. Texts are English
// sources; the view translates them.
export function privacyMenu(usage, hidden = []) {
  const value = usage || {};
  const rows = [];
  for (const kind of KINDS) {
    const entry = value[kind];
    if (!entry || !entry.active) continue;
    if (rows.length) rows.push({ isSeparator: true });
    rows.push({ isSection: true, text: kind === 'camera' ? 'Camera' : kind === 'microphone' ? 'Microphone' : 'Screen sharing' });
    for (const app of entry.apps)
      rows.push({ text: app.label, translate: false, icon: kind, action: { kind: 'focus', app: app.key, pid: app.pid } });
    if (kind === 'camera' && entry.apps.length === 0) rows.push({ text: 'Unknown app', icon: kind, enabled: false });
    if (kind === 'screen' && entry.apps.length === 0) rows.push({ text: 'Unknown app', icon: kind, enabled: false });
    if (kind === 'microphone')
      rows.push(entry.muted
        ? { text: 'Unmute microphone', icon: 'mic', action: { kind: 'mute', muted: false } }
        : { text: 'Mute microphone', icon: 'mic-off', action: { kind: 'mute', muted: true } });
    if (kind === 'screen') rows.push({ text: 'Stop sharing', icon: 'stop', danger: true, action: { kind: 'stop-sharing' } });
    const kept = kind === 'screen' ? list(hidden).filter(item => item && item.address) : [];
    if (kept.length) {
      rows.push({ isSeparator: true });
      rows.push({ isSection: true, text: 'Hidden from sharing' });
      for (const item of kept)
        rows.push({ text: item.label || item.address, translate: false, icon: 'hidden',
          action: { kind: 'share-show', address: item.address } });
    }
  }
  return rows;
}

// ---- who reads a camera or the screen ----

// Processes that hold a camera device on behalf of others (PipeWire, WirePlumber) or are Pentad itself.
// What they serve shows up in the PipeWire graph instead.
const CAMERA_BROKERS = ['pipewire', 'wireplumber', 'pipewire-media-session', 'qs', 'quickshell'];

function prop(props, key) {
  const value = props ? props[key] : undefined;
  return typeof value === 'string' ? value : value === undefined || value === null ? '' : String(value);
}

// 'screen' for a screencast a desktop portal publishes, 'camera' for any other video source, '' for
// what is not a video source at all.
export function videoSourceKind(props) {
  if (prop(props, 'media.class') !== 'Video/Source') return '';
  const app = prop(props, 'application.name').toLowerCase();
  const name = prop(props, 'node.name').toLowerCase();
  if (name.startsWith('xdph') || app.includes('xdg-desktop-portal') || prop(props, 'media.role').toLowerCase() === 'screen')
    return 'screen';
  return 'camera';
}

// Lower-cased identity of a video stream's app, like microphone-use.mjs's captureAppKey.
export function videoAppKey(props) {
  const binary = prop(props, 'application.process.binary');
  if (binary) return binary.toLowerCase();
  const name = prop(props, 'application.name') || prop(props, 'node.name');
  return name.toLowerCase();
}

// Who reads each kind of video source in the PipeWire graph. `nodes` are { id, props }, `links`
// { sourceId, targetId }. A source counts as in use only while a stream reads it; `screenSources`
// lists the screencast nodes, which "Stop sharing" ends.
export function videoUsers(nodes, links) {
  const byId = new Map();
  for (const node of list(nodes)) if (node && node.id !== undefined) byId.set(String(node.id), node);
  const result = { camera: [], screen: [], screenSources: [] };
  const seen = { camera: new Set(), screen: new Set() };
  for (const link of list(links)) {
    const source = byId.get(String(link && link.sourceId));
    const target = byId.get(String(link && link.targetId));
    if (!source || !target) continue;
    const kind = videoSourceKind(source.props);
    if (!kind || prop(target.props, 'media.class') !== 'Stream/Input/Video') continue;
    if (kind === 'screen' && !result.screenSources.includes(String(source.id))) result.screenSources.push(String(source.id));
    const key = videoAppKey(target.props);
    if (!key || CAMERA_BROKERS.includes(key) || seen[kind].has(key)) continue;
    seen[kind].add(key);
    result[kind].push({ key, pid: Number(prop(target.props, 'application.process.id')) || 0 });
  }
  result.camera.sort((a, b) => (a.key < b.key ? -1 : 1));
  result.screen.sort((a, b) => (a.key < b.key ? -1 : 1));
  return result;
}

// Apps holding a camera device directly (V4L2), from the camera helper's report of
// [{ binary, name }], without the brokers. Merged with the graph's readers, each app once.
export function cameraUsers(graphUsers, holders) {
  const byKey = new Map();
  for (const user of list(graphUsers)) if (user && user.key && !byKey.has(user.key)) byKey.set(user.key, Number(user.pid) || 0);
  for (const holder of list(holders)) {
    const key = String(holder && (holder.binary || holder.name) || '').toLowerCase();
    if (key && !CAMERA_BROKERS.includes(key) && !byKey.has(key)) byKey.set(key, Number(holder.pid) || 0);
  }
  return [...byKey.keys()].sort().map(key => ({ key, pid: byKey.get(key) }));
}
