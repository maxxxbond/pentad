const states = new Map([[0, 'unknown'], [1, 'connecting'], [2, 'connected'], [3, 'disconnecting'], [4, 'disconnected']]);
const security = new Map([
  [0, 'WPA3 Enterprise'], [1, 'WPA3'], [2, 'WPA2 Enterprise'], [3, 'WPA2'],
  [4, 'WPA Enterprise'], [5, 'WPA'], [6, 'WEP'], [7, 'WEP'], [8, 'LEAP'],
  [9, 'Enhanced Open'], [10, 'Open'], [11, 'Unknown']
]);
const connectivity = new Map([[0, 'unknown'], [1, 'none'], [2, 'portal'], [3, 'limited'], [4, 'full']]);
const failures = new Map([
  [0, 'connection-failed'], [1, 'secrets-required'], [2, 'wifi-disconnected'],
  [3, 'wifi-failed'], [4, 'authentication-timeout'], [5, 'network-lost']
]);

export function connectionState(value) { return states.get(value) ?? 'unknown'; }
export function securityName(value) { return security.get(value) ?? 'Unknown'; }
export function connectivityName(value) { return connectivity.get(value) ?? 'unknown'; }
export function failureReason(value) { return failures.get(value) ?? 'connection-failed'; }
export function supportsPsk(value) { return value === 1 || value === 3 || value === 5; }

// Only the confirmed WPA2-Personal path has this rule. Other security schemes
// keep the native backend's validation, and intentional spaces are not stripped.
export function validWifiPassword(securityLabel, password) {
  if (securityLabel !== 'WPA2') return true;
  if (typeof password !== 'string' || /[^ -~]/.test(password)) return false;
  return password.length >= 8 && password.length <= 63
    || password.length === 64 && !/[^0-9A-Fa-f]/.test(password);
}

export function wifiJoinRecovery(reason) {
  switch (reason) {
    case 'secrets-required': return { kind: 'password', message: '' };
    case 'wifi-disconnected': return { kind: 'retry', message: 'Connection interrupted.' };
    case 'authentication-timeout': return { kind: 'retry', message: 'The network did not answer in time.' };
    case 'network-lost': return { kind: 'retry', message: 'The network is not in range.' };
    case 'wifi-failed': case 'connection-failed':
      return { kind: 'retry', message: 'Could not connect to this network.' };
    default: return { kind: 'other', message: '' };
  }
}

// 0 means no usable signal; 1..4 are the bars drawn in the network list.
export function signalBars(percent) {
  if (!(percent > 0)) return 0;
  if (percent >= 75) return 4;
  if (percent >= 50) return 3;
  if (percent >= 25) return 2;
  return 1;
}

// Whether a network asks for a key, which the list shows as a lock. Open, Enhanced Open (encrypted but
// keyless) and an unreadable type draw none.
export function isSecured(securityLabel) {
  return !!securityLabel && securityLabel !== 'Open' && securityLabel !== 'Enhanced Open' && securityLabel !== 'Unknown';
}

// The English status line under a network's name, or '' for a network that is merely in range.
// The security type is not a status: it is shown as the lock, so jargon like "WPA2" stays out of the row.
export function accessPointStatus(item, connecting) {
  if (!item) return '';
  if (item.connected) return 'Connected';
  if (connecting) return 'Connecting…';
  return item.known ? 'Saved' : '';
}

// Connected first, then the strongest signal; ties prefer saved networks, then name.
export function sortAccessPoints(accessPoints) {
  return accessPoints.slice().sort((a, b) =>
    (b.connected ? 1 : 0) - (a.connected ? 1 : 0)
    || b.signal - a.signal
    || (b.known ? 1 : 0) - (a.known ? 1 : 0)
    || String(a.name).localeCompare(String(b.name)));
}

// A same-name network can have a different security policy or belong to another radio.
// Never use a display label alone as the identity of a credential or a destructive action.
export const accessPointKey = item => JSON.stringify([item.device, item.name, item.security || '']);

export function findWifiNetwork(networks, name, securityLabel) {
  const matches = Array.prototype.filter.call(networks || [], network => network && network.name === name
    && (securityLabel == null || securityName(network.security) === securityLabel));
  return matches.length === 1 ? matches[0] : null;
}

// The profile set may be replaced while the user is typing. Capture UUIDs only, never secrets.
export function wifiProfileToken(profiles) {
  return JSON.stringify(Array.prototype.map.call(profiles || [], p => p && p.uuid || '').sort());
}

// Quickshell's native connectWithPsk writes its *reference* profile before activation.
// On one radio NM groups profiles by SSID even when their security differs. A changed or
// ambiguous target must not receive the password. NMSettings.read() is a non-secret map.
export function wifiProfileProblem(network, expectedToken, withPassword) {
  const profiles = network.nmSettings || [];
  if (expectedToken != null && wifiProfileToken(profiles) !== expectedToken) return 'profile-changed';
  if (profiles.length > 1) return 'ambiguous-profile';
  if (!withPassword) return '';
  if (!profiles.length) return network.known ? 'profile-changed' : '';
  const only = profiles[0];
  const info = only && only.uuid && typeof only.read === 'function' ? only.read() : null;
  const security = info && info['802-11-wireless-security'];
  const key = security && security['key-mgmt'];
  if (network.security === 1 ? key !== 'sae' : key !== 'wpa-psk') return 'profile-security-mismatch';
  return '';
}

// A network.forget() removes *all* its matching profiles. Resolve one exact profile UUID, or none.
// The profile id/name is user-editable and is not necessarily the SSID.
export function wifiProfileUuid(item, status) {
  if (!item || item.stale || !item.profiles) return '';
  const ids = Array.prototype.map.call(item.profiles, profile => profile.uuid).filter(Boolean);
  if (!ids.length) return '';
  if (item.connected && status && status.ok && status.available !== false) {
    const device = Array.prototype.find.call(status.devices || [], entry => entry.kind === 'wifi'
      && entry.id === item.device && entry.state === 'connected');
    if (device && device.uuid) return ids.includes(device.uuid) ? device.uuid : '';
  }
  return ids.length === 1 ? ids[0] : '';
}

// Scanner off: retain a display snapshot but never use a stale native handle. With an active
// scanner its live model (including an empty model, e.g. after a radio disappears) is authoritative.
export function mergeAccessPoints(previous, live, scanning) {
  const next = live.slice();
  if (!scanning) {
    const seen = new Set(live.map(accessPointKey));
    for (const item of previous) {
      if (seen.has(accessPointKey(item))) continue;
      next.push(Object.assign({}, item, { connected: false, stale: true, network: null }));
    }
  }
  return sortAccessPoints(next);
}

// Wi-Fi controls describe the radio and reported adapter, not system-wide connectivity.
// This semantic projection is shared by switches and quick tiles; their shapes stay independent.
export function radioControlState(actual, available, pending = false, previous = null) {
  if (!available) return { state: 'unavailable', active: false, available: false, pending: false };
  if (pending) return { state: 'pending', active: previous === true, available: false, pending: true };
  if (typeof actual !== 'boolean') return { state: 'unavailable', active: false, available: false, pending: false };
  return { state: actual ? 'on' : 'off', active: actual, available: true, pending: false };
}

export function wifiControlState(snapshot, operation = null) {
  const value = snapshot && snapshot.kind === 'ready' ? snapshot.value : null;
  const reported = value && Array.isArray(value.devices);
  const present = !!reported && value.devices.some(device => device.type === 'wifi');
  const pending = operation && operation.kind === 'wifi';
  const hardware = present && value.wifiHardwareEnabled === true;
  const state = radioControlState(value?.wifiEnabled, hardware, !!pending, operation?.previousWifiEnabled);
  const reason = !value ? 'service-unavailable' : !reported ? 'state-unknown' : !present ? 'no-adapter'
    : value.wifiHardwareEnabled === false ? 'hardware-blocked'
    : !hardware ? 'state-unknown' : state.state === 'unavailable' ? 'state-unknown' : '';
  // Only live connected AP names from reported Wi-Fi devices. Do not copy a primary Ethernet label.
  const connected = state.state === 'on' && Array.isArray(value?.accessPoints)
    ? value.accessPoints.find(point => point.connected === true && !point.stale) : null;
  const wifiOnly = state.state === 'on' && !!value.connected && value.primary === 'wifi'
    && !value.devices.some(device => device.type !== 'wifi' && device.connected === true);
  // NM Connectivity is global; label it in the Wi-Fi-only view only with an unambiguous Wi-Fi connection.
  const connectivityCaption = wifiOnly && value.connectivity === 'portal' ? 'Sign in to the network'
    : wifiOnly && value.connectivity === 'limited' ? 'Connected · limited internet' : '';
  return Object.assign({}, state, { reason, present, connectedName: connected?.name || '', connectivityCaption });
}

// Bar indicator. `reason` is 'unavailable', 'disconnected', 'no-internet', 'portal' or 'online';
// only a known bad state is a problem, so a missing network service stays neutral.
export function networkIndicator(state) {
  if (!state || state.kind !== 'ready') return { icon: 'material/wifi-off-symbolic.svg', problem: false, reason: 'unavailable' };
  const value = state.value;
  const devices = value.devices || [];
  if (!value.connected) {
    const wiredOnly = devices.length > 0 && devices.every((device) => device.type === 'wired');
    return { icon: wiredOnly ? 'material/status/lan-symbolic.svg' : 'material/wifi-off-symbolic.svg',
      problem: true, reason: 'disconnected' };
  }
  const reason = value.connectivity === 'portal' ? 'portal'
    : value.connectivity === 'none' || value.connectivity === 'limited' ? 'no-internet'
      : value.connectivity === 'full' ? 'online' : 'unknown';
  const problem = reason === 'portal' || reason === 'no-internet';
  if (value.primary === 'wired') return { icon: 'material/status/lan-symbolic.svg', problem, reason };
  if (value.primary !== 'wifi') return { icon: 'material/network/public-symbolic.svg', problem, reason };
  return { icon: problem ? 'material/status/signal-wifi-bad-symbolic.svg' : 'material/wifi-symbolic.svg', problem, reason };
}

export function requestIsCurrent(operation, requestId, targetPresent = true) {
  return !!operation && operation.requestId === requestId && targetPresent;
}

// Delay before the next read-only NetworkManager owner probe. The native backend has no signal for the
// daemon leaving or rejoining the bus, so ownership is polled: quickly while a request waits on it, slowly
// while it is known present, and with backoff from the quick rate while it is missing or unreadable.
export function ownerProbeInterval({ busy, present, misses, fastMs, idleMs }) {
  const fast = Math.max(100, Number(fastMs) || 0);
  const idle = Math.max(fast, Number(idleMs) || 0);
  if (busy) return fast;
  if (present) return idle;
  const steps = Math.max(0, Math.min(16, Math.floor(Number(misses) || 0)));
  return Math.min(idle, fast * 2 ** steps);
}

// Delay before the next WirelessEnabled readback, or 0 for none. The native property signals daemon-side
// changes, but its setter is optimistic, so a write is confirmed by polling while it is pending. Outside a
// request the readback only repeats while its value is unknown or disagrees with the native one: after a
// refused write the native value can stay wrong without ever signalling again.
export function wifiReadbackInterval({ pending, confirmed, native, fallbackMs }) {
  if (pending) return 250;
  if ((confirmed === true || confirmed === false) && confirmed === native) return 0;
  return Math.max(100, Number(fallbackMs) || 0);
}
