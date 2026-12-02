import assert from "node:assert/strict";
import test from "node:test";
import { composite, contrastProblems, contrastRatio, inkOn, layers, palettes, resolveTheme, withAlpha } from "../../quickshell/logic/theme.mjs";

const base = { appearance: "dark", accent: "#869677", fontFamily: "Geist", reducedMotion: false };

test("maps saved classic accents while preserving custom accents", () => {
  for (const accent of ["#CBE32B", "#C5C7C2", "#4EEBA2", "#c5c7c2"]) {
    assert.equal(resolveTheme({ ...base, accent }).accent, "#869677");
    assert.equal(resolveTheme({ ...base, appearance: "light", accent }).accent, "#3E4A37");
  }
  assert.equal(resolveTheme({ ...base, accent: "#123456" }).accent, "#123456");
});

test("resolves semantic colors and reduced motion for both appearances", () => {
  const dark = resolveTheme(base);
  const light = resolveTheme({ ...base, appearance: "light", reducedMotion: true });
  assert.deepEqual([dark.surface, dark.text, dark.success], ["#111311", "#F2F4F1", "#5BD99F"]);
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
    assert.equal(lightAccent.onAccent, appearance === "dark" ? lightAccent.surface : lightAccent.text);
  }
  assert.equal(resolveTheme({ ...base, appearance: "light" }).onAccent, "#161A15");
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
    // Readable on the highest tonal level, where a translucent ink is weakest.
    const strength = parseInt(tokens.textFaint.slice(1, 3), 16) / 255;
    assert.ok(contrastRatio(composite(tokens.text, strength, tokens.surfaceOverlay), tokens.surfaceOverlay) >= 3, appearance);
  }
  const strengths = Object.values(layers);
  assert.deepEqual(strengths, strengths.slice().sort((a, b) => a - b));
});

test("the faint ink is stronger on the light palette, where the same strength reads weaker", () => {
  const strength = appearance => parseInt(resolveTheme({ ...base, appearance }).textFaint.slice(1, 3), 16);
  assert.ok(strength("light") > strength("dark"));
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
});
