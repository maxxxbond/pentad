import { chargePercent } from './accessories.mjs';

function splitEscaped(line) {
  const fields = [];
  let value = '', escaped = false;
  for (const char of String(line)) {
    if (escaped) { value += char; escaped = false; }
    else if (char === '\\') escaped = true;
    else if (char === ':') { fields.push(value); value = ''; }
    else value += char;
  }
  if (escaped) value += '\\';
  fields.push(value);
  return fields;
}

export function parseVpnProfiles(profilesText, activeText) {
  const active = new Set(String(activeText || '').split(/\r?\n/).filter(Boolean));
  const byUuid = new Map();
  for (const line of String(profilesText || '').split(/\r?\n/)) {
    if (!line) continue;
    const fields = splitEscaped(line);
    const uuid = fields[0], type = fields[1], name = fields[2];
    if (!uuid || !['vpn', 'wireguard'].includes(type)) continue;
    byUuid.set(uuid, { uuid: uuid, name: name || 'VPN', active: active.has(uuid) });
  }
  return Array.from(byUuid.values());
}

export const tailscaleUuid = 'tailscale';
export const tailscaleStatusCommand = Object.freeze(['tailscale', 'status', '--json', '--peers=false']);

export function parseTailscaleStatus(text) {
  let value;
  try { value = JSON.parse(String(text || '')); } catch (error) { return null; }
  if (!value || typeof value !== 'object' || typeof value.BackendState !== 'string') return null;
  const states = { Running: 'running', Stopped: 'stopped', Starting: 'starting',
    NeedsLogin: 'needs-login', NeedsMachineAuth: 'needs-login' };
  const state = states[value.BackendState] || 'unknown';
  const tailnet = value.CurrentTailnet && typeof value.CurrentTailnet.Name === 'string'
    ? value.CurrentTailnet.Name : '';
  return { state, active: state === 'running', tailnet };
}

export function tailscaleProfile(status) {
  if (!status || status.state === 'unknown') return null;
  return { uuid: tailscaleUuid, kind: 'tailscale', name: 'Tailscale', detail: status.tailnet,
    active: status.active, needsLogin: status.state === 'needs-login' };
}

export function mergeVpnProfiles(profiles, tailscale) {
  const list = Array.isArray(profiles) ? profiles : [];
  return tailscale ? list.concat([tailscale]) : list;
}

export function tailscaleCommand(profile) {
  if (!profile || profile.kind !== 'tailscale') return null;
  if (profile.needsLogin) return { kind: 'login' };
  return { kind: 'run', argv: ['tailscale', profile.active ? 'down' : 'up'] };
}

export function parseRadioState(text) {
  const fields = splitEscaped(String(text || '').trim());
  if (fields.length < 2 || !['enabled', 'disabled'].includes(fields[0])
      || !['enabled', 'disabled'].includes(fields[1])) return null;
  return { wifi: fields[0] === 'enabled', wwan: fields[1] === 'enabled' };
}

export function airplaneSnapshot(radio, bluetoothEnabled) {
  if (!radio || typeof radio.wifi !== 'boolean' || typeof radio.wwan !== 'boolean') return null;
  return { wifi: radio.wifi, wwan: radio.wwan,
    bluetooth: typeof bluetoothEnabled === 'boolean' ? bluetoothEnabled : null };
}

export function restoreAirplaneRadios(snapshot) {
  if (!snapshot || typeof snapshot.wifi !== 'boolean' || typeof snapshot.wwan !== 'boolean') return null;
  const commands = [
    ['nmcli', 'radio', 'wifi', snapshot.wifi ? 'on' : 'off'],
    ['nmcli', 'radio', 'wwan', snapshot.wwan ? 'on' : 'off'],
  ];
  if (snapshot.bluetooth === true) commands.push(['bluetoothctl', 'power', 'on']);
  else if (snapshot.bluetooth === false) commands.push(['bluetoothctl', 'power', 'off']);
  return commands;
}

export function requestIsCurrent(operation, requestId, generation, currentGeneration) {
  return !!operation && operation.id === requestId && generation === currentGeneration;
}

export function readbackResult(kind, expected, actual) {
  if (kind === 'vpn') {
    const ok = typeof actual === 'boolean' && actual === expected;
    return { ok, reason: ok ? 'ok' : 'readback-mismatch' };
  }
  if (kind === 'airplane' && expected && actual) {
    const radioMatch = typeof expected.wifi === 'boolean' && expected.wifi === actual.wifi
      && typeof expected.wwan === 'boolean' && expected.wwan === actual.wwan;
    const bluetoothMatch = expected.bluetooth === null || expected.bluetooth === undefined
      || expected.bluetooth === actual.bluetooth;
    const ok = radioMatch && bluetoothMatch;
    return { ok, reason: ok ? 'ok' : 'readback-mismatch' };
  }
  return { ok: false, reason: 'readback-unavailable' };
}

export function setting(available, active, pending, subtitle, error) {
  return { available: available === true, active: available === true && active === true,
    pending: pending === true, subtitle: String(subtitle || ''), error: String(error || '') };
}

export function actionForTile(key, snapshot) {
  const state = snapshot || {};
  if (state.available !== true || state.pending === true) return null;
  if (key === 'tailscale') return { kind: 'desktop', command: 'tailscale' };
  if (key === 'network') return { kind: 'wifi', enabled: state.active !== true };
  if (key === 'bluetooth' || key === 'airplane' || key === 'night')
    return { kind: 'toggle', setting: key };
  if (key === 'vpn') {
    const profiles = Array.isArray(state.vpns) ? state.vpns : [];
    const profile = profiles.find((item) => item.active) || profiles[0];
    return profile ? { kind: 'vpn', uuid: profile.uuid } : null;
  }
  if (key === 'inhibit') return { kind: 'inhibit' };
  if (key === 'lighting') return state.canMaster === true ? { kind: 'lighting-power' } : { kind: 'details', section: 'lighting' };
  if (key === 'overnight') return { kind: 'overnight' };
  if (key === 'dnd') return { kind: 'dnd', enabled: state.active !== true };
  if (key === 'modes') return { kind: 'details', section: 'modes' };
  if (key === 'energy') return { kind: 'details', section: 'energy' };
  if (key === 'appearance') return { kind: 'appearance', appearance: state.active === true ? 'light' : 'dark' };
  if (key === 'screenshot') return { kind: 'screenshot' };
  return null;
}

export function wifiTileState(networkState, text) {
  if (!networkState || networkState.kind !== 'ready')
    return { available: false, active: false, subtitle: text('Unavailable') };
  const value = networkState.value || {};
  if (!(value.devices || []).some((device) => device.type === 'wifi'))
    return { available: false, active: false, subtitle: text('No adapter') };
  if (value.wifiHardwareEnabled !== true)
    return { available: false, active: false, subtitle: text('Hardware blocked') };
  const active = value.wifiEnabled === true;
  const connected = (value.accessPoints || []).find((point) => point.connected);
  return {
    available: value.wifiHardwareEnabled === true && typeof value.wifiEnabled === 'boolean',
    active,
    subtitle: value.wifiEnabled === false ? '' : connected ? connected.name : value.wifiEnabled === null
      ? text('State unknown') : text('Not connected')
  };
}

// BlueZ aliases a device that has no name to its own address ("3E-72-BA-90-95-9C"), so a name
// that is only the address is not a name.
const hexOnly = (value) => String(value).replace(/[^0-9a-f]/gi, '').toLowerCase();
function realName(device) {
  const address = device.address ? hexOnly(device.address) : '';
  const isName = (value) => !!value && (!address || hexOnly(value) !== address);
  if (isName(device.name)) return device.name;
  if (isName(device.deviceName)) return device.deviceName;
  return '';
}

// The kind of a Bluetooth device, for its icon. BlueZ derives `icon` from the device class
// ("audio-headset", "input-mouse", "computer"…); it cannot tell earbuds from a headset or a
// laptop from a desktop and has no watch, and an unclassified device has no icon at all, so a
// few unmistakable name patterns refine or replace it.
const kindByName = [
  ['earbuds', /\bbuds\b|airpods|earbuds|freebuds|\btws\b/i],
  ['watch', /watch|\bband\b/i],
  ['laptop', /laptop|notebook|macbook|thinkpad/i],
  ['gamepad', /controller|gamepad|dualsense|dualshock|joy-?con/i],
  ['keyboard', /keyboard/i],
  ['mouse', /mouse|trackpad/i],
  ['speaker', /speaker|soundbar/i],
  ['headphones', /headphones/i],
];
const kindByIcon = Object.freeze({
  'audio-headset': 'headset', 'audio-headphones': 'headphones', 'audio-card': 'speaker',
  'multimedia-player': 'speaker', phone: 'phone', modem: 'phone', computer: 'computer',
  'input-keyboard': 'keyboard', 'input-mouse': 'mouse', 'input-gaming': 'gamepad', 'input-tablet': 'tablet',
  'video-display': 'tv', 'camera-photo': 'camera', 'camera-video': 'camera', printer: 'printer', scanner: 'printer',
});
export function bluetoothKind(icon, name) {
  const byName = kindByName.find(([, pattern]) => pattern.test(name || ''));
  return byName ? byName[0] : kindByIcon[icon] || 'other';
}

// Battery is 0..1 in Quickshell.Bluetooth; it is reported as a whole percent, or null when unknown.
function bluetoothDevice(device) {
  const label = realName(device) || device.name || device.deviceName || 'Bluetooth device';
  return {
    id: device.address || device.dbusPath, label, kind: bluetoothKind(device.icon, label),
    connected: device.connected === true, paired: device.paired === true, pairing: device.pairing === true,
    battery: device.batteryAvailable === true ? chargePercent(device.battery) : null,
  };
}
const adapterDevices = (adapter) => adapter && adapter.devices && adapter.devices.values ? adapter.devices.values : [];

export function bluetoothState(adapter) {
  if (!adapter) return { available: false, enabled: null, devices: [] };
  return { available: true, enabled: adapter.enabled === true,
    devices: adapterDevices(adapter).filter((device) => device.paired || device.connected).map(bluetoothDevice)
      .sort((a, b) => Number(b.connected) - Number(a.connected) || a.label.localeCompare(b.label)) };
}

// Unpaired devices found by a scan; nameless ones are skipped because only an address is not a choice.
export function bluetoothNearby(adapter) {
  return adapterDevices(adapter).filter((device) => !device.paired && !device.connected && !!realName(device))
    .map(bluetoothDevice).sort((a, b) => a.label.localeCompare(b.label));
}

// A probe whose program is not installed (it failed to start) rests for a while: the refresh runs every
// five seconds while the control centre is open, and each failed start is a wasted spawn and a warning
// in the log. After the rest it is tried again, so a program installed meanwhile is picked up.
export const MISSING_TOOL_REST_MS = 5 * 60 * 1000;
export function toolRests(missing, tool, now) {
  const since = missing && Object.prototype.hasOwnProperty.call(missing, tool) ? missing[tool] : null;
  return typeof since === 'number' && now >= since && now - since < MISSING_TOOL_REST_MS;
}
