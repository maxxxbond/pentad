// The phone link: paired KDE Connect devices as tools/pentad_phone.py reports them. Qt-free.

export const REFRESH_MS = 10000;
const actions = Object.freeze(['ring', 'clipboard', 'share']);

function device(item) {
  if (!item || typeof item !== 'object' || typeof item.id !== 'string' || item.id === '') return null;
  const battery = item.battery && Number.isFinite(item.battery.percent)
    ? { percent: Math.round(Math.max(0, Math.min(100, item.battery.percent))), charging: item.battery.charging === true }
    : null;
  return {
    id: item.id,
    name: typeof item.name === 'string' && item.name ? item.name : item.id,
    type: typeof item.type === 'string' && item.type ? item.type : 'phone',
    reachable: item.reachable === true,
    battery,
    actions: Array.isArray(item.actions) ? actions.filter(action => item.actions.indexOf(action) >= 0) : [],
  };
}

// The helper's reply as a service state: ready with the paired devices, or unavailable with a reason
// ('unavailable' when KDE Connect is not running or not installed).
export function parseList(reply) {
  if (!reply || reply.ok !== true) {
    return { kind: 'unavailable', reason: reply && typeof reply.reason === 'string' ? reply.reason : 'io', devices: [] };
  }
  const devices = (Array.isArray(reply.devices) ? reply.devices : []).map(device).filter(Boolean);
  return { kind: 'ready', reason: '', devices };
}

// The device the activity menu talks to: the first reachable one. Paired devices out of reach do not
// take the tab, because nothing can be sent to them.
export function primaryDevice(state) {
  const devices = state && state.kind === 'ready' ? state.devices : [];
  return devices.find(item => item.reachable) || null;
}

export function can(deviceValue, action) {
  return !!deviceValue && deviceValue.reachable && deviceValue.actions.indexOf(action) >= 0;
}

// What the device line shows after the name; the view adds a charging icon.
export function batteryLabel(deviceValue) {
  if (!deviceValue || !deviceValue.battery) return '';
  return `${deviceValue.battery.percent}%`;
}

// Dropped URIs KDE Connect can send: local files and web links, at most 64. Anything else makes the
// whole drop fail rather than send part of it.
export function shareableUris(uris) {
  const list = Array.isArray(uris) ? uris.map(item => String(item).trim()).filter(Boolean) : [];
  if (list.length === 0 || list.length > 64) return { ok: false, uris: [] };
  const ok = list.every(item => /^(file|https?):\/\//i.test(item) && item.length <= 4096 && !/[\n\0]/.test(item));
  return ok ? { ok: true, uris: list } : { ok: false, uris: [] };
}

// A sample for preview mode and fixtures.
export function sampleState() {
  return parseList({ ok: true, devices: [{ id: 'sample_phone', name: 'Pixel 9', type: 'phone', reachable: true,
    battery: { percent: 76, charging: false }, actions: ['ring', 'clipboard', 'share'] }] });
}
