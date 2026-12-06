// Batteries of connected accessories: gamepads, headsets, mice, keyboards. Qt-free.
//
// Two sources feed the list. UPower lists every battery the kernel or BlueZ reports (wired and 2.4 GHz
// gamepads through their HID driver, Logitech receivers, Bluetooth devices). Quickshell.Bluetooth adds the
// Bluetooth devices UPower has not picked up. The same device in both is kept once, matched by its address.
import { familyIcon, familyOfName } from './gamepad.mjs';

// UPower's device types, by D-Bus number, for when Quickshell's type name is not available.
const upowerTypes = Object.freeze([
  'unknown', 'linepower', 'battery', 'ups', 'monitor', 'mouse', 'keyboard', 'pda', 'phone', 'mediaplayer',
  'tablet', 'computer', 'gaminginput', 'pen', 'touchpad', 'modem', 'network', 'headset', 'speakers',
  'headphones', 'video', 'otheraudio', 'remotecontrol', 'printer', 'scanner', 'camera', 'wearable', 'toy',
  'bluetoothgeneric',
]);
// The kinds this list uses, from UPower's type; types missing here are not accessories.
const kindByType = Object.freeze({
  gaminginput: 'gamepad', headset: 'headset', headphones: 'headphones', otheraudio: 'headphones',
  speakers: 'speaker', mouse: 'mouse', touchpad: 'mouse', keyboard: 'keyboard', pen: 'tablet', tablet: 'tablet',
  phone: 'phone', wearable: 'watch', mediaplayer: 'speaker', remotecontrol: 'other', toy: 'other',
  bluetoothgeneric: 'other', battery: 'other', unknown: 'other',
});
// Bar order: what a player looks for first.
const kindOrder = Object.freeze(['gamepad', 'headset', 'headphones', 'earbuds', 'mouse', 'keyboard']);
// The bar shows only the kinds someone glances at mid-game; the control center lists every accessory.
export const BAR_KINDS = Object.freeze(['gamepad', 'headset', 'headphones', 'earbuds']);

// Each warning fires once per discharge. Accessories report coarse steps, so the warnings reset only when
// the device charges or climbs back above RESET_ABOVE, not on every upward flicker.
export const LEVELS = Object.freeze([
  Object.freeze({ id: 'low', percent: 20, urgency: 'normal' }),
  Object.freeze({ id: 'critical', percent: 10, urgency: 'critical' }),
]);
export const RESET_ABOVE = 30;

const clampPercent = value => Math.round(Math.max(0, Math.min(100, value)));

export function typeName(type, name) {
  const normalized = typeof name === 'string' ? name.toLowerCase().replace(/[^a-z]/g, '') : '';
  if (normalized && upowerTypes.indexOf(normalized) >= 0) return normalized;
  return Number.isInteger(type) && type >= 0 && type < upowerTypes.length ? upowerTypes[type] : 'unknown';
}

// A Bluetooth address in any spelling UPower uses (dev_AA_BB_…, aa:bb:…, ps-controller-battery-aa:bb:…).
export function addressOf(text) {
  const match = /([0-9a-f]{2})[:_-]([0-9a-f]{2})[:_-]([0-9a-f]{2})[:_-]([0-9a-f]{2})[:_-]([0-9a-f]{2})[:_-]([0-9a-f]{2})/i
    .exec(String(text || ''));
  return match ? match.slice(1).join(':').toUpperCase() : '';
}

// One UPower device as a plain reading, or null when it is not an accessory with a known charge.
// `device` carries the native values: { type, typeName, model, nativePath, percentage (0..1, as Quickshell),
// state ('charging' | 'discharging' | 'full' | other), isLaptopBattery, powerSupply }.
export function fromUPower(device) {
  if (!device || device.isLaptopBattery === true || device.powerSupply === true) return null;
  const type = typeName(device.type, device.typeName);
  const kind = Object.prototype.hasOwnProperty.call(kindByType, type) ? kindByType[type] : null;
  if (!kind) return null;
  const raw = Number(device.percentage);
  if (!Number.isFinite(raw) || raw < 0) return null;
  const percent = clampPercent(raw * 100);
  const address = addressOf(device.nativePath);
  const label = String(device.model || '').trim();
  return {
    id: address || String(device.nativePath || label || type),
    address, kind, label, percent,
    charging: device.state === 'charging' || device.state === 'full',
    source: 'upower',
  };
}

// A connected Bluetooth device from QuickSettings' list ({ id, label, kind, connected, battery }).
export function fromBluetooth(device) {
  if (!device || device.connected !== true || !Number.isFinite(device.battery)) return null;
  const address = addressOf(device.id);
  return {
    id: address || String(device.id), address, kind: device.kind || 'other',
    label: String(device.label || '').trim(), percent: clampPercent(device.battery), charging: false,
    source: 'bluetooth',
  };
}

function rank(kind) {
  const index = kindOrder.indexOf(kind);
  return index < 0 ? kindOrder.length : index;
}

// The merged, ordered list. A UPower reading wins over the Bluetooth one for the same address, but takes
// the Bluetooth name and kind, which are the ones the user gave the device and recognises.
export function merge(upowerDevices, bluetoothDevices) {
  const byId = new Map();
  const bluetooth = new Map();
  for (const device of Array.isArray(bluetoothDevices) ? bluetoothDevices : []) {
    const reading = fromBluetooth(device);
    if (reading && reading.address) bluetooth.set(reading.address, reading);
    else if (reading) byId.set(reading.id, reading);
  }
  for (const device of Array.isArray(upowerDevices) ? upowerDevices : []) {
    const reading = fromUPower(device);
    if (!reading) continue;
    const twin = reading.address ? bluetooth.get(reading.address) : null;
    if (twin) {
      bluetooth.delete(reading.address);
      if (twin.label) reading.label = twin.label;
      if (reading.kind === 'other' || twin.kind === 'earbuds') reading.kind = twin.kind;
    }
    if (!byId.has(reading.id)) byId.set(reading.id, reading);
  }
  for (const reading of bluetooth.values()) byId.set(reading.id, reading);
  const list = [];
  byId.forEach(reading => list.push(reading));
  return list.sort((a, b) => rank(a.kind) - rank(b.kind) || a.label.localeCompare(b.label) || a.id.localeCompare(b.id));
}

export function isLow(reading) {
  return !!reading && !reading.charging && Number.isFinite(reading.percent) && reading.percent <= LEVELS[0].percent;
}

// What the bar shows: the glance kinds only, or nothing when the setting is off.
export function barDevices(list, enabled) {
  if (enabled === false || !Array.isArray(list)) return [];
  return list.filter(reading => BAR_KINDS.indexOf(reading.kind) >= 0);
}

export function levelFor(percent) {
  let found = '';
  for (const level of LEVELS) if (Number.isFinite(percent) && percent <= level.percent) found = level.id;
  return found;
}

// One step of the warnings for every device. `warned` maps id -> deepest level already warned about.
// Returns the new map and the warnings to send. A device that disappears keeps its entry, so pulling a
// low gamepad's cable and plugging it back in does not warn twice; charging or a reading above
// RESET_ABOVE clears it.
export function step(list, warned) {
  const next = Object.assign({}, warned && typeof warned === 'object' ? warned : {});
  const warnings = [];
  const order = LEVELS.map(level => level.id);
  for (const reading of Array.isArray(list) ? list : []) {
    if (reading.charging || reading.percent > RESET_ABOVE) { delete next[reading.id]; continue; }
    const level = levelFor(reading.percent);
    if (!level) continue;
    const before = next[reading.id] || '';
    if (before && order.indexOf(level) <= order.indexOf(before)) continue;
    next[reading.id] = level;
    warnings.push({ reading, level: LEVELS.find(item => item.id === level) });
  }
  return { warned: next, warnings };
}

const kindNames = Object.freeze({
  gamepad: 'Gamepad', headset: 'Headset', headphones: 'Headphones', earbuds: 'Earbuds', mouse: 'Mouse',
  keyboard: 'Keyboard', speaker: 'Speaker', tablet: 'Tablet', phone: 'Phone', watch: 'Watch',
});
const fallbackText = (source, args) => String(source).replace(/\{(\w+)\}/g, (m, k) => args && k in args ? args[k] : m);

// The name to show: the device's own, else its kind ("Gamepad"), else "Accessory".
export function displayName(reading, text) {
  const t = typeof text === 'function' ? text : fallbackText;
  if (reading && reading.label) return reading.label;
  const kind = reading && Object.prototype.hasOwnProperty.call(kindNames, reading.kind) ? kindNames[reading.kind] : '';
  return kind ? t(kind) : t('Accessory');
}

// The notification for a warning; text() translates.
export function warningMessage(warning, text) {
  const t = typeof text === 'function' ? text : fallbackText;
  const name = displayName(warning.reading, t);
  const charge = `${warning.reading.percent}%`;
  if (warning.level.id === 'critical') {
    return { title: t('{name} battery critically low', { name }), body: t('{percent} left. Charge it soon.', { percent: charge }),
      urgency: 'critical' };
  }
  return { title: t('{name} battery low', { name }), body: t('{percent} left.', { percent: charge }), urgency: 'normal' };
}

// Freedesktop icon names for the notification.
const notifyIcons = Object.freeze({
  gamepad: 'input-gaming', headset: 'audio-headset', headphones: 'audio-headphones', earbuds: 'audio-headphones',
  mouse: 'input-mouse', keyboard: 'input-keyboard',
});
export function notifyIcon(kind) {
  return Object.prototype.hasOwnProperty.call(notifyIcons, kind) ? notifyIcons[kind] : 'battery-caution';
}

// The icon file in assets/icons/material/devices/ for a kind.
const kindIcons = Object.freeze({
  gamepad: 'sports-esports', headset: 'headset-mic', headphones: 'headphones', earbuds: 'earbuds',
  mouse: 'mouse', keyboard: 'keyboard', speaker: 'speaker', tablet: 'tablet', phone: 'smartphone', watch: 'watch',
});
// A gamepad's icon follows its family when its name says it (logic/gamepad.mjs).
export function kindIcon(kind, name = '') {
  if (kind === 'gamepad' && name) return familyIcon(familyOfName(name)).replace(/^devices\//, '') + '-symbolic.svg';
  return (Object.prototype.hasOwnProperty.call(kindIcons, kind) ? kindIcons[kind] : 'bluetooth') + '-symbolic.svg';
}

// "DualSense · 64%" for tooltips and screen readers, with "charging" when it charges.
export function summary(reading, text) {
  const t = typeof text === 'function' ? text : fallbackText;
  const base = t('{name} {percent}', { name: displayName(reading, t), percent: `${reading.percent}%` });
  return reading.charging ? t('{summary}, charging', { summary: base }) : base;
}
