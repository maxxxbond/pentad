import assert from 'node:assert/strict';
import test from 'node:test';
import { contrastLc, contrastLevels } from '../../quickshell/logic/theme.mjs';
import { asciiLogoColours } from '../../quickshell/logic/ascii-logo.mjs';
import { fastfetchMark, fishTheme, footTheme, generatedMark, kittyTheme, terminalPalettes, terminalThemeFiles } from '../../quickshell/logic/terminal-theme.mjs';

const theme = { appearance: 'auto', accent: '#869677', fontFamily: 'Geist', reducedMotion: false };
const hex = /^#[0-9A-F]{6}$/;

test('both appearances give sixteen readable ANSI colours on the Pentad surface', () => {
  const palettes = terminalPalettes(theme);
  assert.equal(palettes.dark.background, '#0D0F0D');
  assert.equal(palettes.light.background, '#F9FAF7');
  for (const palette of Object.values(palettes)) {
    assert.equal(palette.ansi.length, 16);
    palette.ansi.forEach(color => assert.match(color, hex));
    assert.ok(contrastLc(palette.foreground, palette.background) >= contrastLevels.body);
    // red, green, yellow, blue, magenta, cyan and their bright variants are text colours
    for (const index of [1, 2, 3, 4, 5, 6, 9, 10, 11, 12, 13, 14])
      assert.ok(contrastLc(palette.ansi[index], palette.background) >= contrastLevels.secondary, `${palette.appearance} color${index}`);
    assert.ok(contrastLc(palette.accent, palette.background) >= contrastLevels.content);
  }
});

test('the accent and a wallpaper palette carry over into the terminal', () => {
  const blue = terminalPalettes(Object.assign({}, theme, { accent: '#4F7BD9' }));
  assert.equal(blue.dark.cursor, '#4F7BD9');
  const grown = terminalPalettes(Object.assign({}, theme, { accent: '#C2563A', palette: 'wallpaper' }));
  assert.notEqual(grown.dark.background, '#0D0F0D');
});

test('kitty gets three automatic theme files and fish one theme with light, dark and unknown variants, all marked', () => {
  const files = terminalThemeFiles(theme, 'dark');
  assert.deepEqual(Object.keys(files.kitty).sort(), ['dark', 'light', 'no-preference']);
  // Without a color scheme from the desktop, kitty shows the appearance Pentad has now.
  assert.equal(files.kitty['no-preference'], files.kitty.dark);
  assert.equal(terminalThemeFiles(theme, 'light').kitty['no-preference'], files.kitty.light);
  for (const text of [...Object.values(files.kitty), files.fish]) assert.ok(text.startsWith(generatedMark + '\n'));
  assert.match(files.kitty.dark, /^background #0D0F0D$/m);
  assert.match(files.kitty.dark, /^color15 #F2F4F1$/m);
  assert.match(files.fish, /^\[light\]$/m);
  assert.match(files.fish, /^\[dark\]$/m);
  // Newer fish asks for [unknown] when the terminal does not report its background.
  assert.match(files.fish, /^\[unknown\]$/m);
  const section = (text, name) => text.split(`[${name}]`)[1].split('\n\n')[0].trimEnd();
  assert.equal(section(files.fish, 'unknown'), section(files.fish, 'dark'));
  const lightFish = terminalThemeFiles(theme, 'light').fish;
  assert.equal(section(lightFish, 'unknown'), section(lightFish, 'light'));
  assert.match(files.fish, /^# preferred_background: 0d0f0d$/m);
  // Every fish variable appears once per variant.
  const dark = section(files.fish, 'dark').split('\n').filter(line => line.startsWith('fish_')).map(line => line.split(' ')[0]);
  assert.equal(new Set(dark).size, dark.length);
  assert.equal(kittyTheme(terminalPalettes(theme).dark), files.kitty.dark);
  assert.equal(fishTheme(terminalPalettes(theme), 'dark'), files.fish);
});

test('fastfetch shows the mark in text with its emerald facets and the keys in the accent', () => {
  const dark = terminalThemeFiles(theme, 'dark').fastfetch;
  assert.ok(dark.startsWith(fastfetchMark + '\n'));
  const config = JSON.parse(dark.split('\n').filter(line => !line.startsWith('//')).join('\n'));
  assert.equal(config.logo.type, 'data');
  assert.match(config.logo.source, /\$1/);
  assert.match(config.logo.source, /pentad/);
  assert.equal(Object.keys(config.logo.color).length, asciiLogoColours.length);
  assert.ok(asciiLogoColours.length <= 9);
  assert.equal(config.display.color.keys, terminalPalettes(theme).dark.accent);
  // On the light theme the lightest facet is deepened until it reads on the light surface.
  const light = JSON.parse(terminalThemeFiles(theme, 'light').fastfetch.split('\n').filter(line => !line.startsWith('//')).join('\n'));
  const last = String(asciiLogoColours.length);
  assert.ok(contrastLc(light.logo.color[last], terminalPalettes(theme).light.background) >= contrastLevels.secondary - 1);
});

test('foot gets both colour sections in the palette and starts in the appearance in effect', () => {
  const files = terminalThemeFiles(theme, 'dark');
  assert.equal(files.foot.appearance, 'dark');
  assert.ok(files.foot.theme.startsWith(generatedMark + '\n'));
  assert.match(files.foot.theme, /^initial-color-theme=dark$/m);
  assert.match(files.foot.theme, /^\[colors-dark\]$/m);
  assert.match(files.foot.theme, /^\[colors-light\]$/m);
  assert.match(files.foot.theme, /^background=0d0f0d$/m);
  // foot takes bare hex: no "#" anywhere outside comments.
  for (const line of files.foot.theme.split('\n').filter(line => !line.startsWith('#'))) assert.ok(!line.includes('#'), line);
  const dark = terminalPalettes(theme).dark;
  assert.match(files.foot.theme, new RegExp(`^regular1=${dark.ansi[1].slice(1).toLowerCase()}$`, 'm'));
  assert.match(files.foot.theme, new RegExp(`^bright7=${dark.ansi[15].slice(1).toLowerCase()}$`, 'm'));
  const light = terminalThemeFiles(theme, 'light').foot;
  assert.equal(light.appearance, 'light');
  assert.match(light.theme, /^initial-color-theme=light$/m);
  assert.equal(footTheme(terminalPalettes(theme), 'dark'), files.foot.theme);
});
