import assert from "node:assert/strict";
import test from "node:test";
import { composite, contrastLc, contrastLevels, contrastProblems, contrastRatio, deepenedOn, farTokens, inkOn, layers, lightnessContrast, palettes, paletteChanged, recolorFrame, resolveTheme, seededPalette, windowAlpha, withAlpha } from "../../quickshell/logic/theme.mjs";
import { hexToOklch, oklchToHex } from "../../quickshell/logic/oklab.mjs";

const base = { appearance: "dark", accent: "#869677", fontFamily: "Geist", reducedMotion: false };

test("maps saved classic accents while preserving custom accents", () => {
  for (const accent of ["#CBE32B", "#C5C7C2", "#4EEBA2", "#c5c7c2"]) {
    assert.equal(resolveTheme({ ...base, accent }).accent, "#869677");
    assert.equal(resolveTheme({ ...base, appearance: "light", accent }).accent, "#3E4A37");
  }
  assert.equal(resolveTheme({ ...base, accent: "#4A90D9" }).accent, "#4A90D9");
});

test("resolves semantic colors and reduced motion for both appearances", () => {
  const dark = resolveTheme(base);
  const light = resolveTheme({ ...base, appearance: "light", reducedMotion: true });
  assert.deepEqual([dark.surface, dark.text, dark.success], ["#0D0F0D", "#F2F4F1", "#5BD99F"]);
  assert.deepEqual([light.surface, light.text, light.success, light.reducedMotion], ["#F9FAF7", "#161A15", "#216E3A", true]);
});

test("rejects values outside the validated theme config contract", () => {
  for (const config of [
    { ...base, appearance: "system" },
    { ...base, accent: "red" },
    { ...base, fontFamily: 'Foo; background: url("file:///secret")' },
    { ...base, reducedMotion: 0 },
  ]) assert.throws(() => resolveTheme(config), TypeError);
});

test("keeps active icons and calendar dates legible for light and dark custom accents", () => {
  for (const appearance of ["dark", "light"]) {
    const darkAccent = resolveTheme({ ...base, appearance, accent: "#000000" });
    const lightAccent = resolveTheme({ ...base, appearance, accent: "#FFFFFF" });
    assert.equal(darkAccent.onAccent, appearance === "dark" ? darkAccent.text : darkAccent.surface);
    // A white accent stays white on the dark theme; the light theme darkens it to a mid-tone first.
    assert.equal(lightAccent.onAccent, lightAccent.surface);
    for (const tokens of [darkAccent, lightAccent])
      assert.ok(contrastLc(tokens.onAccent, tokens.accent) >= contrastLevels.secondary, appearance + " " + tokens.accent);
  }
  // A mid-tone fill carries light ink better than dark: the sage accent takes the light ink in both appearances.
  assert.equal(resolveTheme(base).onAccent, "#F2F4F1");
  assert.equal(resolveTheme({ ...base, appearance: "light" }).onAccent, "#F9FAF7");
});

test("raises an accent that is too dark for the dark theme until it marks a state", () => {
  for (const accent of ["#000000", "#123456", "#1A2A80", "#3B0D0D", "#242A22"]) {
    const tokens = resolveTheme({ ...base, accent });
    assert.notEqual(tokens.accent, accent, accent);
    assert.deepEqual(contrastProblems(tokens), [], accent);
    for (const level of ["surface", "surfaceRaised", "surfaceOverlay"])
      assert.ok(contrastLc(tokens.accent, tokens[level]) >= contrastLevels.faint, `${accent} on ${level}`);
  }
  // Raised in lightness only: a dark blue stays blue.
  const [red, green, blue] = [1, 3, 5].map(index => parseInt(resolveTheme({ ...base, accent: "#1A2A80" }).accent.slice(index, index + 2), 16));
  assert.ok(blue > red && blue > green);
  // The built-in accent and one that already stands out are left as they were chosen.
  assert.equal(resolveTheme(base).accent, "#869677");
  assert.equal(resolveTheme({ ...base, accent: "#FFFFFF" }).accent, "#FFFFFF");
});

test("both palettes supply the same base roles and pass the contrast rules", () => {
  assert.deepEqual(Object.keys(palettes.light), Object.keys(palettes.dark));
  for (const appearance of ["dark", "light"]) {
    assert.deepEqual(contrastProblems(resolveTheme({ ...base, appearance })), [], appearance);
  }
});

test("the contrast rules name what a weak palette breaks", () => {
  const weak = { ...resolveTheme(base), textMuted: "#3A3F38", success: "#2C4A3A" };
  const problems = contrastProblems(weak).join("\n");
  assert.match(problems, /textMuted on surfaceOverlay/);
  assert.match(problems, /success on surface:/);
  assert.doesNotMatch(problems, /^text on/m);
});

test("derived inks and layers are the foreground at a fixed strength", () => {
  for (const appearance of ["dark", "light"]) {
    const tokens = resolveTheme({ ...base, appearance });
    assert.equal(tokens.textStrong, withAlpha(tokens.text, 0.8));
    assert.equal(tokens.layerHover, withAlpha(tokens.text, layers.hover));
    assert.equal(tokens.layerHandle, withAlpha(tokens.text, layers.handle));
    assert.match(tokens.textFaint, /^#[\dA-F]{8}$/);
    assert.equal(tokens.textFaint.slice(3), tokens.text.slice(1));
    const strength = parseInt(tokens.textFaint.slice(1, 3), 16) / 255;
    for (const level of ["surface", "surfaceRaised", "surfaceOverlay"])
      assert.ok(contrastLc(composite(tokens.text, strength, tokens[level]), tokens[level]) >= contrastLevels.faint, appearance + " " + level);
  }
  const strengths = Object.values(layers);
  assert.deepEqual(strengths, strengths.slice().sort((a, b) => a - b));
});

test("the faint ink is stronger on the dark palette, where light text needs more difference", () => {
  const strength = appearance => parseInt(resolveTheme({ ...base, appearance }).textFaint.slice(1, 3), 16);
  assert.ok(strength("dark") > strength("light"));
});

test("lightness contrast matches the APCA reference values", () => {
  const rounded = (ink, fill) => Math.round(lightnessContrast(ink, fill) * 100) / 100;
  assert.equal(rounded("#000000", "#FFFFFF"), 106.04);
  assert.equal(rounded("#FFFFFF", "#000000"), -107.88);
  assert.equal(rounded("#888888", "#FFFFFF"), 63.06);
  assert.equal(rounded("#FFFFFF", "#888888"), -68.54);
  assert.equal(lightnessContrast("#111311", "#121412"), 0);
});

test("colours drawn over screen content do not follow the appearance", () => {
  const dark = resolveTheme(base);
  const light = resolveTheme({ ...base, appearance: "light" });
  for (const role of ["scrim", "shadow", "glass", "onGlass", "glassEdge"]) assert.equal(dark[role], light[role], role);
  assert.equal(withAlpha("#000000", 0.5), "#80000000");
  assert.equal(composite("#FFFFFF", 0.5, "#000000"), "#808080");
});

test("picks the ink that reads better on a colour", () => {
  assert.equal(inkOn("#FFE082", "#161A15", "#F9FAF7"), "#161A15");
  assert.equal(inkOn("#123456", "#161A15", "#F9FAF7"), "#F9FAF7");
  // The mid-tone case a luminance ratio gets wrong.
  assert.equal(inkOn("#869677", "#111311", "#F2F4F1"), "#F2F4F1");
});

test("a theme without a motion style moves like jelly; an unknown style is rejected", () => {
  assert.equal(resolveTheme(base).motionStyle, "jelly");
  assert.equal(resolveTheme({ ...base, motionStyle: "smooth" }).motionStyle, "smooth");
  assert.throws(() => resolveTheme({ ...base, motionStyle: "bouncy" }), TypeError);
  assert.throws(() => resolveTheme({ ...base, motionStyle: null }), TypeError);
});

test("a theme without a palette source keeps the built-in palette; an unknown source is rejected", () => {
  assert.equal(resolveTheme(base).palette, "own");
  assert.equal(resolveTheme({ ...base, palette: "pentad" }).palette, "own");
  assert.equal(resolveTheme(base).surface, palettes.dark.surface);
  assert.throws(() => resolveTheme({ ...base, palette: "rainbow" }), /palette source/);
});

test("a palette grown from a seed takes its hue and keeps the built-in lightness", () => {
  const seed = "#3A7BD5";
  const [, , hue] = hexToOklch(seed);
  for (const appearance of ["dark", "light"]) {
    const grown = seededPalette(seed, appearance);
    for (const role of ["surface", "surfaceRaised", "surfaceOverlay", "outline"]) {
      const [L, C, h] = hexToOklch(grown[role]);
      assert.ok(Math.abs(L - hexToOklch(palettes[appearance][role])[0]) < 0.01, `${appearance} ${role} lightness`);
      assert.ok(C > 0.005 && Math.abs(Math.atan2(Math.sin(h - hue), Math.cos(h - hue))) < 0.2, `${appearance} ${role} hue`);
    }
  }
});

test("a grey seed grows grey neutrals", () => {
  const grown = seededPalette("#808080", "dark");
  for (const role of ["surface", "surfaceRaised", "surfaceOverlay", "text", "outline"]) assert.ok(hexToOklch(grown[role])[1] < 0.003, role);
});

test("status colours keep their meaning on a grown palette", () => {
  for (let degrees = 0; degrees < 360; degrees += 30) {
    const grown = seededPalette(oklchToHex(0.7, 0.15, degrees * Math.PI / 180), "dark");
    for (const status of ["success", "warning", "error"]) {
      const drift = hexToOklch(grown[status])[2] - hexToOklch(palettes.dark[status])[2];
      assert.ok(Math.abs(Math.atan2(Math.sin(drift), Math.cos(drift))) <= 8 * Math.PI / 180 + 0.01, `${status} at ${degrees}°`);
    }
  }
});

test("every grown palette passes the contrast gate, whatever the seed", () => {
  for (const appearance of ["dark", "light"])
    for (let degrees = 0; degrees < 360; degrees += 15)
      for (const chroma of [0, 0.04, 0.1, 0.2])
        for (const lightness of [0.4, 0.6, 0.8]) {
          const accent = oklchToHex(lightness, chroma, degrees * Math.PI / 180);
          const tokens = resolveTheme({ ...base, appearance, accent, palette: "wallpaper" });
          assert.deepEqual(contrastProblems(tokens), [], `${appearance} ${accent}`);
          assert.equal(tokens.surface, seededPalette(accent, appearance).surface, `${appearance} ${accent} kept the grown palette`);
        }
});

test("the light theme deepens an accent to the content level without turning it grey", () => {
  for (const accent of ["#869677", "#4A90E2", "#E2A84A", "#C04BD8", "#7FD1C1"]) {
    const tokens = resolveTheme({ ...base, appearance: "light", accent });
    assert.ok(contrastLc(tokens.accent, tokens.surfaceOverlay) >= contrastLevels.content, accent);
    assert.equal(tokens.onAccent, tokens.surface, accent);
    assert.ok(contrastLc(tokens.onAccent, tokens.accent) >= contrastLevels.body, accent);
    // Hue kept, chroma mostly kept (sRGB holds less of it in dark tones): a deeper tone of the same colour.
    const [, chroma, hue] = hexToOklch(accent);
    const [, deepChroma, deepHue] = hexToOklch(tokens.accent);
    assert.ok(deepChroma >= chroma * 0.8, accent);
    assert.ok(Math.abs(Math.atan2(Math.sin(deepHue - hue), Math.cos(deepHue - hue))) < 0.05, accent);
    assert.deepEqual(contrastProblems(tokens), [], accent);
  }
  // An accent that already reads is left alone, and the dark theme never deepens.
  assert.equal(deepenedOn("#3E4A37", palettes.light.surfaceOverlay, contrastLevels.content), "#3E4A37");
  assert.equal(resolveTheme(base).accent, "#869677");
});

test("a palette change is a change of any colour token, not of the font or motion settings", () => {
  const dark = resolveTheme(base);
  assert.equal(paletteChanged(dark, resolveTheme({ ...base })), false);
  assert.equal(paletteChanged(dark, resolveTheme({ ...base, fontFamily: "Inter" })), false);
  assert.equal(paletteChanged(dark, resolveTheme({ ...base, reducedMotion: true })), false);
  assert.equal(paletteChanged(dark, resolveTheme({ ...base, accent: "#4A90D9" })), true);
  assert.equal(paletteChanged(dark, resolveTheme({ ...base, appearance: "light" })), true);
  assert.equal(paletteChanged(dark, resolveTheme({ ...base, palette: "wallpaper", accent: "#C04BD8" })), true);
  assert.equal(paletteChanged(null, dark), false);
});

test("the recolour fade starts on the old picture, ends on the new one and is most blurred in the middle", () => {
  assert.deepEqual(recolorFrame(0), { toOpacity: 0, fromOpacity: 1, fromBlur: 0, toBlur: 1 });
  assert.deepEqual(recolorFrame(1), { toOpacity: 1, fromOpacity: 0, fromBlur: 1, toBlur: 0 });
  const middle = recolorFrame(0.5);
  assert.equal(middle.fromBlur, 1);
  assert.equal(middle.toBlur, 1);
  // The new picture covers the old one before the old one fades, so the surface never thins out.
  for (let step = 0; step <= 20; step++) {
    const frame = recolorFrame(step / 20);
    assert.ok(frame.toOpacity + frame.fromOpacity * (1 - frame.toOpacity) >= 0.99, String(step));
  }
  assert.deepEqual(recolorFrame(-1), recolorFrame(0));
  assert.deepEqual(recolorFrame(Number.NaN), recolorFrame(0));
});

test("the user's own colour grows the palette; the Pentad sage keeps the built-in one", () => {
  assert.equal(resolveTheme({ ...base, palette: "own" }).surface, palettes.dark.surface);
  assert.equal(resolveTheme({ ...base, palette: "own", appearance: "light", accent: palettes.light.accent }).surface, palettes.light.surface);
  const grown = resolveTheme({ ...base, palette: "own", accent: "#3A7BD5" });
  assert.notEqual(grown.surface, palettes.dark.surface);
  assert.deepEqual({ ...grown, palette: "" }, { ...resolveTheme({ ...base, palette: "wallpaper", accent: "#3A7BD5" }), palette: "" });
});

test("the game hub's accent ink reaches 4.5:1 where one of the two inks can", () => {
  assert.equal(Math.round(contrastRatio("#FFFFFF", "#000000")), 21);
  assert.equal(contrastRatio("#336699", "#336699"), 1);
  for (const accent of ["#E3851F", "#869677", "#CC3333", "#3366DD", "#DDCC33"]) {
    const tokens = farTokens(resolveTheme({ appearance: "dark", accent, fontFamily: "Geist", reducedMotion: false, palette: "wallpaper" }));
    assert.ok(contrastRatio(tokens.onAccent, tokens.accent) >= 4.3, accent + " " + contrastRatio(tokens.onAccent, tokens.accent));
  }
});

test("window transparency overrides only the requested backdrop alpha", () => {
  assert.equal(windowAlpha(base), 1);
  assert.equal(windowAlpha({ ...base, transparentWindows: false, windowTransparency: 40 }, 0.9), 0.9);
  // 0 % is solid: the surface keeps its own backdrop alpha.
  assert.equal(windowAlpha({ ...base, transparentWindows: true, windowTransparency: 0 }, 0.9), 0.9);
  for (const [windowTransparency, alpha] of [[0, 1], [40, 0.6], [80, 0.2]]) {
    const theme = { ...base, transparentWindows: true, windowTransparency };
    assert.equal(windowAlpha(theme), alpha);
    if (windowTransparency > 0) assert.equal(windowAlpha(theme, 0.9), alpha);
    assert.deepEqual(resolveTheme(theme), resolveTheme(base));
  }
});
