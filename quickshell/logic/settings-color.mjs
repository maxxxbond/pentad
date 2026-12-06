import { isHexColor } from './theme.mjs';

// Same #RRGGBB rule as resolveTheme. Returns the upper-cased color or '' when invalid.
export function normalizeColor(text) {
  const value = typeof text === 'string' ? text.trim() : '';
  return isHexColor(value) ? value.toUpperCase() : '';
}

export function sameColor(a, b) {
  return typeof a === 'string' && typeof b === 'string' && a.toLowerCase() === b.toLowerCase();
}

export const defaultSwatches = Object.freeze(['#869677', '#7C9AB5', '#B58C6A', '#A57FB0', '#C27C7C', '#6FA8A0', '#C2B26A']);

// Bright colors for lights rather than for text: a gamepad's light bar, a keyboard's glow.
export const vividSwatches = Object.freeze(['#FF3B30', '#FF9500', '#FFD60A', '#34C759', '#00C7BE', '#0A84FF', '#5E5CE6', '#BF5AF2', '#FF2D92', '#FFFFFF']);

// A #RRGGBB color as hue, saturation and value, each 0..1; null when the text is not a color.
export function hexToHsv(hex) {
  const value = normalizeColor(hex);
  if (!value) return null;
  const r = parseInt(value.slice(1, 3), 16) / 255;
  const g = parseInt(value.slice(3, 5), 16) / 255;
  const b = parseInt(value.slice(5, 7), 16) / 255;
  const max = Math.max(r, g, b);
  const delta = max - Math.min(r, g, b);
  let h = 0;
  if (delta > 0) {
    if (max === r) h = ((g - b) / delta + 6) % 6;
    else if (max === g) h = (b - r) / delta + 2;
    else h = (r - g) / delta + 4;
  }
  return { h: h / 6, s: max > 0 ? delta / max : 0, v: max };
}

function clamp01(value) {
  const number = Number(value);
  return Number.isFinite(number) ? Math.min(1, Math.max(0, number)) : 0;
}

function hexByte(value) {
  const text = Math.round(clamp01(value) * 255).toString(16).toUpperCase();
  return text.length < 2 ? '0' + text : text;
}

// Hue, saturation and value (0..1; a hue of 1 is red again) as #RRGGBB.
export function hsvToHex(h, s, v) {
  const hue = (clamp01(h) % 1) * 6;
  const sat = clamp01(s);
  const val = clamp01(v);
  const sector = Math.floor(hue);
  const f = hue - sector;
  const p = val * (1 - sat);
  const q = val * (1 - sat * f);
  const t = val * (1 - sat * (1 - f));
  const rgb = [[val, t, p], [q, val, p], [p, val, t], [p, q, val], [t, p, val], [val, p, q]][sector % 6];
  return '#' + hexByte(rgb[0]) + hexByte(rgb[1]) + hexByte(rgb[2]);
}

// The same hue at full strength, for a light: an LED shows a soft theme color as a dull glow. A grey
// gives white. '' when the text is not a color.
export function vividColor(hex) {
  const hsv = hexToHsv(hex);
  if (!hsv) return '';
  if (hsv.s < 0.08) return '#FFFFFF';
  return hsvToHex(hsv.h, Math.max(hsv.s, 0.85), 1);
}
