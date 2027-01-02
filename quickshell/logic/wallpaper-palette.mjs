// Colors taken from a wallpaper: accent candidates for the theme and the luminance
// stops that recolor a wallpaper toward the theme. Works in OKLab so hue and lightness
// stay perceptual; neutral images give no candidates instead of a muddy accent.
import { isHexColor, resolveTheme } from './theme.mjs';
import { clamp, contrastRatio, fitGamut, hexToRgb, mixOklab, oklabToRgb, rgbToHex, rgbToOklab } from './oklab.mjs';

export { contrastRatio, hexToRgb, mixOklab, oklabToRgb, rgbToHex, rgbToOklab } from './oklab.mjs';

const HUE_BINS = 36;
const NEUTRAL_CHROMA = 0.035;
const MIN_CHROMATIC_SHARE = 0.03;
const MIN_CONTRAST = 3;

function hueDistance(first, second) {
  const delta = Math.abs(first - second) % (2 * Math.PI);
  return Math.min(delta, 2 * Math.PI - delta);
}

// `pixels` is RGBA bytes (Canvas ImageData or any array-like). Returns up to `count`
// accents, each already readable against the theme surface, ordered by how much of the
// image carries that hue; an empty list means the image is neutral.
export function accentCandidates(pixels, options = {}) {
  const appearance = options.appearance === 'light' ? 'light' : 'dark';
  const count = Number.isInteger(options.count) && options.count > 0 ? options.count : 5;
  const surface = resolveTheme({ appearance, accent: '#869677', fontFamily: 'Geist', reducedMotion: false }).surface;
  const bins = Array.from({ length: HUE_BINS }, () => ({ weight: 0, L: 0, a: 0, b: 0 }));
  let total = 0;
  let chromatic = 0;
  const length = pixels && pixels.length ? pixels.length - (pixels.length % 4) : 0;
  for (let index = 0; index < length; index += 4) {
    if (pixels[index + 3] < 128) continue;
    total++;
    const [L, a, b] = rgbToOklab([pixels[index], pixels[index + 1], pixels[index + 2]]);
    const C = Math.hypot(a, b);
    if (C < NEUTRAL_CHROMA || L < 0.12 || L > 0.97) continue;
    chromatic++;
    const hue = (Math.atan2(b, a) + 2 * Math.PI) % (2 * Math.PI);
    const bin = bins[Math.floor(hue / (2 * Math.PI) * HUE_BINS) % HUE_BINS];
    // Vivid pixels count more than dull ones, so a small saturated subject can still win
    // over a large washed-out area, but area keeps mattering.
    const weight = Math.min(C, 0.2);
    bin.weight += weight;
    bin.L += L * weight;
    bin.a += a * weight;
    bin.b += b * weight;
  }
  if (!total || chromatic / total < MIN_CHROMATIC_SHARE) return [];
  const smooth = bins.map((bin, index) => bins[(index + HUE_BINS - 1) % HUE_BINS].weight + 2 * bin.weight
    + bins[(index + 1) % HUE_BINS].weight);
  const allWeight = bins.reduce((sum, bin) => sum + bin.weight, 0);
  const order = smooth.map((weight, index) => ({ weight, index })).sort((x, y) => y.weight - x.weight);
  const picked = [];
  for (const peak of order) {
    // Smoothed weights span four bin weights; a hue below ~1.5 % of the color mass is noise.
    if (picked.length >= count || peak.weight < 0.06 * allWeight) break;
    const merged = [-1, 0, 1].map(offset => bins[(peak.index + offset + HUE_BINS) % HUE_BINS])
      .reduce((sum, bin) => ({ weight: sum.weight + bin.weight, L: sum.L + bin.L, a: sum.a + bin.a, b: sum.b + bin.b }),
        { weight: 0, L: 0, a: 0, b: 0 });
    if (!merged.weight) continue;
    const hue = Math.atan2(merged.b, merged.a);
    if (picked.some(entry => hueDistance(entry.hue, hue) < Math.PI * 35 / 180)) continue;
    picked.push({ hue, L: merged.L / merged.weight, C: Math.hypot(merged.a, merged.b) / merged.weight,
      share: merged.weight / allWeight });
  }
  return picked.map(entry => ({ hex: readableAccent(entry, appearance, surface), share: Math.round(entry.share * 1000) / 1000 }))
    .filter((entry, index, list) => list.findIndex(other => other.hex === entry.hex) === index);
}

// Moves a sampled color into the band where Pentad's accents live for the appearance,
// then lightens (dark) or darkens (light) it until it reads on the surface.
function readableAccent(entry, appearance, surface) {
  const dark = appearance === 'dark';
  let L = dark ? clamp(entry.L, 0.62, 0.8) : clamp(entry.L, 0.36, 0.52);
  const C = clamp(entry.C, 0.06, 0.17);
  let hex = rgbToHex(oklabToRgb(fitGamut(L, C, entry.hue)));
  for (let step = 0; step < 30 && contrastRatio(hex, surface) < MIN_CONTRAST; step++) {
    L = clamp(L + (dark ? 0.02 : -0.02), 0, 1);
    hex = rgbToHex(oklabToRgb(fitGamut(L, C, entry.hue)));
  }
  return hex;
}

// Five luminance stops (position 0..1 -> color) mapping a grayscale wallpaper onto the
// theme: shadows sink into the surface, highlights carry the accent toward the text color.
// With the default dark theme this reproduces the Moldavite map.
export function recolorStops(theme) {
  const tokens = resolveTheme(Object.assign({ appearance: 'dark', accent: '#869677', fontFamily: 'Geist', reducedMotion: false }, theme));
  if (!isHexColor(tokens.accent)) throw new TypeError('Invalid accent');
  if (theme && theme.appearance === 'light') {
    return [
      [0, mixOklab(tokens.text, tokens.accent, 0.2)],
      [0.35, tokens.accent],
      [0.65, mixOklab(tokens.accent, tokens.surface, 0.55)],
      [0.85, tokens.surfaceRaised],
      [1, tokens.surface],
    ];
  }
  return [
    [0, tokens.surface],
    [0.2, tokens.surfaceRaised],
    [0.5, mixOklab(tokens.surface, tokens.accent, 0.42)],
    [0.75, tokens.accent],
    [1, mixOklab(tokens.text, tokens.accent, 0.08)],
  ];
}

// A fixed transfer for both stills and moving frames: keep shadow detail in dark photos
// and do not pump contrast between frames, or between a thumbnail and a full screen.
export function screenStops(theme) {
  return recolorStops(theme).map(([at, hex]) => [at ** 1.5, hex]);
}

// The gap between dots follows the exact same resolved surface as the Shell.
export function dotBackground(theme) {
  return resolveTheme(Object.assign({ appearance: 'dark', accent: '#869677', fontFamily: 'Geist', reducedMotion: false }, theme)).surface;
}

export function stopsArgument(stops) {
  return stops.map(([position, hex]) => position + ':' + hex).join(',');
}
