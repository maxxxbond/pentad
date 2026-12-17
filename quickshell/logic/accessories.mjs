// Shared by Quick Settings, accessory batteries and connected-device announcements.
import { familyIcon, familyOfName } from './gamepad.mjs';

// Quickshell exposes both BlueZ and UPower charge as a fraction. Never turn an absent or
// out-of-range value into a plausible reading that might trigger or reset a warning.
export function chargePercent(fraction) {
  return Number.isFinite(fraction) && fraction >= 0 && fraction <= 1 ? Math.round(fraction * 100) : null;
}

const kindIcons = Object.freeze({
  earbuds: 'earbuds', headphones: 'headphones', headset: 'headset-mic', speaker: 'speaker', phone: 'smartphone',
  tablet: 'tablet', laptop: 'computer', computer: 'computer', desktop: 'desktop-windows', keyboard: 'keyboard',
  mouse: 'mouse', watch: 'watch', tv: 'tv', printer: 'print', camera: 'photo-camera',
});

// Relative to assets/icons/material/, without the filename suffix.
export function deviceIcon(kind, name = '') {
  if (kind === 'gamepad') return familyIcon(familyOfName(name));
  return 'devices/' + (Object.prototype.hasOwnProperty.call(kindIcons, kind) ? kindIcons[kind] : 'bluetooth');
}

export function deviceIconFile(kind, name) {
  return deviceIcon(kind, name).slice('devices/'.length) + '-symbolic.svg';
}
