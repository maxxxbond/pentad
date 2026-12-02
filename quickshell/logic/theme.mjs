const legacyAccents = new Set(["#CBE32B", "#C5C7C2", "#4EEBA2"]);
const colorPattern = /^#[\da-f]{6}$/i;

export function isHexColor(value) {
  return typeof value === "string" && colorPattern.test(value);
}
const forbiddenFontCharacters = /[\x00-\x1f\x7f;{}<>"'\\():]/;

function luminance(hex) {
  const channels = [1, 3, 5].map(index => {
    const value = parseInt(hex.slice(index, index + 2), 16) / 255;
    return value <= 0.04045 ? value / 12.92 : ((value + 0.055) / 1.055) ** 2.4;
  });
  return channels[0] * 0.2126 + channels[1] * 0.7152 + channels[2] * 0.0722;
}

function contrast(first, second) {
  return (Math.max(first, second) + 0.05) / (Math.min(first, second) + 0.05);
}

const minimumAccentContrast = 3;

// `hex` scaled toward black in small steps until it has `ratio` contrast with `against`.
export function readableOn(hex, against, ratio) {
  const target = luminance(against);
  const channels = [1, 3, 5].map(index => parseInt(hex.slice(index, index + 2), 16));
  let color = hex.toUpperCase();
  for (let step = 0; step <= 20 && contrast(luminance(color), target) < ratio; step++) {
    const factor = 1 - step * 0.04;
    color = "#" + channels.map(value => Math.round(value * factor).toString(16).padStart(2, "0")).join("").toUpperCase();
  }
  return color;
}

// The base roles: everything a palette has to supply. Every other colour in the shell is derived
// from these in derivedRoles(), so a palette taken from somewhere else (a wallpaper, a preset) only
// replaces this table and has to pass contrastProblems().
// The light palette carries the same sage tint as the dark one, so the two read as one family.
export const palettes = {
  dark: {
    surface: "#111311",
    surfaceRaised: "#191D18",
    surfaceOverlay: "#242A22",
    text: "#F2F4F1",
    textMuted: "#8E9689",
    outline: "#2E352B",
    // Hints and explanations: one step up on the dark theme, leaning on its shadow.
    bubble: "#242A22",
    onBubble: "#F2F4F1",
    accent: "#869677",
    success: "#5BD99F",
    warning: "#F6B865",
    error: "#FF786B",
  },
  light: {
    surface: "#F9FAF7",
    surfaceRaised: "#EEF0EA",
    surfaceOverlay: "#E2E6DD",
    text: "#161A15",
    textMuted: "#555E51",
    outline: "#C3C9BD",
    // Hints and explanations: dark ink on the light theme.
    bubble: "#1C211B",
    onBubble: "#F2F4F1",
    accent: "#3E4A37",
    success: "#216E3A",
    warning: "#855500",
    error: "#A5231B",
  },
};

// Foreground layers: the share of `text` laid over whatever is behind, so one value reads on every
// tonal level and in both appearances. These seven are the only strengths a fill may use.
export const layers = {
  wash: 0.03, // a resting fill that is barely there: a quiet chip, a placeholder key
  hover: 0.06,
  well: 0.08, // a resting fill that holds something: an icon disc, an empty cover, a hairline
  selected: 0.1,
  pressed: 0.12,
  track: 0.16, // the empty part of a switch, a slider, a step indicator
  handle: 0.24, // a scrollbar handle, a tick, a dashed drop outline
};

const strongInk = 0.8;
const faintInkContrast = 3;

function channels(hex) {
  return [1, 3, 5].map(index => parseInt(hex.slice(index, index + 2), 16));
}

// `hex` at `alpha`, as the #AARRGGBB string QML reads as a colour.
export function withAlpha(hex, alpha) {
  const byte = Math.round(Math.min(1, Math.max(0, alpha)) * 255).toString(16).padStart(2, "0");
  return ("#" + byte + hex.slice(1)).toUpperCase();
}

// What `hex` at `alpha` looks like over the opaque `under`.
export function composite(hex, alpha, under) {
  const below = channels(under);
  return "#" + channels(hex).map((value, index) => Math.round(value * alpha + below[index] * (1 - alpha))
    .toString(16).padStart(2, "0")).join("").toUpperCase();
}

export function contrastRatio(first, second) {
  return contrast(luminance(first), luminance(second));
}

// Of two inks, the one that reads better on `fill`.
export function inkOn(fill, first, second) {
  return contrastRatio(fill, first) >= contrastRatio(fill, second) ? first : second;
}

// The roles computed from the base ones. Inks and layers are `text` at a strength; the faint ink is
// the weakest strength that still has 3:1 on the highest tonal level, so it differs per palette.
export function derivedRoles(base) {
  let faint = 0.35;
  while (faint < 1 && contrastRatio(composite(base.text, faint, base.surfaceOverlay), base.surfaceOverlay) < faintInkContrast)
    faint = Math.round((faint + 0.05) * 100) / 100;
  const roles = {
    // Icons and the labels of things that are pressed: 80 % of the foreground.
    textStrong: withAlpha(base.text, strongInk),
    // The quietest ink that is still readable: disabled labels, inactive lines, placeholders.
    textFaint: withAlpha(base.text, faint),
    // The dim behind a modal window, and the colours of what is drawn over arbitrary screen content
    // (the screenshot tools, the magnifier): these do not follow the appearance.
    scrim: withAlpha("#000000", 0.5),
    shadow: "#000000",
    glass: withAlpha("#121417", 0.78),
    onGlass: "#FFFFFF",
    glassEdge: withAlpha("#000000", 0.45),
  };
  for (const name of Object.keys(layers))
    roles["layer" + name[0].toUpperCase() + name.slice(1)] = withAlpha(base.text, layers[name]);
  return roles;
}

// The contrast rules a palette has to keep, checked on all three tonal levels. Returns the rules
// that fail as text; an empty list means the palette is usable. The built-in palettes are tested
// against it, and a generated palette must be too before it is applied.
export function contrastProblems(tokens) {
  const problems = [];
  const need = (name, ink, fill, ratio) => {
    const got = contrastRatio(ink, fill);
    if (got < ratio) problems.push(`${name}: ${got.toFixed(2)} < ${ratio}`);
  };
  for (const level of ["surface", "surfaceRaised", "surfaceOverlay"]) {
    const fill = tokens[level];
    need(`text on ${level}`, tokens.text, fill, 7);
    need(`textStrong on ${level}`, composite(tokens.text, strongInk, fill), fill, 4.5);
    need(`textMuted on ${level}`, tokens.textMuted, fill, 4.5);
    need(`textFaint on ${level}`, composite(tokens.text, parseInt(tokens.textFaint.slice(1, 3), 16) / 255, fill), fill, faintInkContrast);
    for (const status of ["success", "warning", "error"]) need(`${status} on ${level}`, tokens[status], fill, 4.5);
    need(`accent on ${level}`, tokens.accent, fill, 3);
  }
  // The better of the two inks: a mid-tone accent cannot reach 4.5 with either.
  need("onAccent on accent", tokens.onAccent, tokens.accent, 4);
  need("onBubble on bubble", tokens.onBubble, tokens.bubble, 7);
  return problems;
}

export function resolveTheme(config) {
  if (!config || typeof config !== "object" || Array.isArray(config)) {
    throw new TypeError("Theme config must be an object");
  }
  const { appearance, accent, fontFamily, reducedMotion } = config;
  if (appearance !== "dark" && appearance !== "light") {
    throw new TypeError("Invalid theme appearance");
  }
  if (typeof accent !== "string" || !colorPattern.test(accent)) {
    throw new TypeError("Invalid theme accent");
  }
  if (typeof fontFamily !== "string" || !fontFamily.trim() || fontFamily.length > 80
      || forbiddenFontCharacters.test(fontFamily)) {
    throw new TypeError("Invalid theme font family");
  }
  if (typeof reducedMotion !== "boolean") {
    throw new TypeError("Invalid reducedMotion setting");
  }

  const base = palettes[appearance];
  const tokens = Object.assign({}, base, {
    accent: legacyAccents.has(accent.toUpperCase()) ? base.accent : accent,
    fontFamily,
    reducedMotion,
  });
  // An accent picked on the dark theme is often too pale for the light one: darken it, keeping its
  // hue, until it stands out from the light surfaces.
  if (appearance === "light") tokens.accent = readableOn(tokens.accent, tokens.surfaceOverlay, minimumAccentContrast);
  tokens.onAccent = inkOn(tokens.accent, tokens.text, tokens.surface);
  return Object.assign(tokens, derivedRoles(tokens));
}
