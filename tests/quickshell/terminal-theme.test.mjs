import assert from 'node:assert/strict';
import test from 'node:test';
import { contrastLc, contrastLevels } from '../../quickshell/logic/theme.mjs';
import { asciiLogoColours } from '../../quickshell/logic/ascii-logo.mjs';
import { btopTheme, cssMark, fastfetchMark, fishTheme, footTheme, generatedMark, kittyTheme, lazygitConfig, terminalPalettes, terminalThemeFiles, yaziFlavor } from '../../quickshell/logic/terminal-theme.mjs';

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

test('btop gets one theme in the appearance in effect, on the terminal background', () => {
  const palettes = terminalPalettes(theme);
  const dark = terminalThemeFiles(theme, 'dark').btop;
  assert.ok(dark.startsWith(generatedMark + '\n'));
  assert.equal(dark, btopTheme(palettes.dark));
  assert.equal(terminalThemeFiles(theme, 'light').btop, btopTheme(palettes.light));
  const entries = dark.split('\n').filter(line => line.startsWith('theme['));
  const names = entries.map(line => line.match(/^theme\[(\w+)\]="(#[0-9A-F]{6})?"$/)?.[1]);
  names.forEach((name, index) => assert.ok(name, entries[index]));
  assert.equal(new Set(names).size, names.length);
  // An empty main_bg lets btop draw on the terminal's own, translucent background.
  assert.match(dark, /^theme\[main_bg\]=""$/m);
  assert.match(dark, new RegExp(`^theme\\[hi_fg\\]="${palettes.dark.accent}"$`, 'm'));
  for (const name of ['main_fg', 'title', 'cpu_box', 'temp_start', 'cpu_end', 'download_end', 'process_start'])
    assert.ok(names.includes(name), name);
});

test('lazygit gets the appearance in effect as its theme and both variants for newer lazygit', () => {
  const palettes = terminalPalettes(theme);
  const text = terminalThemeFiles(theme, 'light').lazygit;
  assert.ok(text.startsWith(generatedMark + '\n'));
  assert.equal(text, lazygitConfig(palettes, 'light'));
  const block = name => text.split(`  ${name}:\n`)[1].split(/\n  \w/)[0].trimEnd();
  assert.equal(block('theme'), block('lightTheme'));
  assert.notEqual(block('darkTheme'), block('lightTheme'));
  assert.match(block('darkTheme'), new RegExp(`activeBorderColor: \\["${palettes.dark.accent}", "bold"\\]`));
  assert.match(block('lightTheme'), new RegExp(`selectedLineBgColor: \\["${palettes.light.selectionBackground}"\\]`));
  for (const line of text.split('\n').filter(line => line.startsWith('    ')))
    assert.match(line, /^    [a-zA-Z]+: \["#[0-9A-F]{6}"(, "bold")?\]$/);
});

test('yazi gets a dark and a light flavor that follow the accent', () => {
  const files = terminalThemeFiles(theme, 'dark');
  const palettes = terminalPalettes(theme);
  assert.equal(files.yazi.dark, yaziFlavor(palettes.dark));
  assert.equal(files.yazi.light, yaziFlavor(palettes.light));
  // Both flavors are written whatever the appearance: yazi picks one from the terminal's background.
  assert.deepEqual(terminalThemeFiles(theme, 'light').yazi, files.yazi);
  for (const text of Object.values(files.yazi)) {
    assert.ok(text.startsWith(generatedMark + '\n'));
    const sections = text.split('\n').filter(line => line.startsWith('['));
    assert.equal(new Set(sections).size, sections.length);
    for (const line of text.split('\n').filter(line => line.includes(' = {')))
      assert.match(line, /^\w+ = \{ (\w+ = ("#[0-9A-F]{6}"|true)(, )?)+ \}$/);
  }
  assert.match(files.yazi.dark, new RegExp(`^cwd = \\{ fg = "${palettes.dark.accent}" \\}$`, 'm'));
  const red = terminalThemeFiles(Object.assign({}, theme, { accent: '#C2563A', palette: 'wallpaper' }), 'dark');
  assert.notEqual(red.yazi.dark, files.yazi.dark);
  assert.notEqual(red.btop, files.btop);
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

test('Alacritty gets the appearance in effect, Ghostty and VS Code get both', () => {
  const files = terminalThemeFiles(theme, 'light');
  const { dark, light } = terminalPalettes(theme);
  assert.ok(files.alacritty.startsWith(generatedMark + '\n'));
  assert.ok(files.alacritty.includes(`background = "${light.background}"`));
  assert.equal(files.alacritty.match(/^(black|red|green|yellow|blue|magenta|cyan|white) = "#[0-9A-F]{6}"$/gm).length, 16);
  for (const [name, palette] of [['dark', dark], ['light', light]]) {
    assert.ok(files.ghostty[name].includes(`background = ${palette.background}\n`));
    assert.equal(files.ghostty[name].match(/^palette = \d+=#/gm).length, 16);
    assert.ok(files.vscode[name].startsWith(fastfetchMark + '\n'));
    const code = JSON.parse(files.vscode[name].split('\n')[1]);
    assert.equal(code.type, name);
    assert.equal(code.colors['editor.background'], palette.background);
    for (const [key, value] of Object.entries(code.colors)) assert.match(value, /^#[0-9A-Fa-f]{6}([0-9A-Fa-f]{2})?$/, key);
    for (const rule of code.tokenColors) assert.match(rule.settings.foreground, /^#[0-9A-Fa-f]{6}$/);
  }
});

test('VS Code text and tokens read on the editor', () => {
  for (const palette of Object.values(terminalPalettes(theme))) {
    const code = JSON.parse(terminalThemeFiles(theme, 'dark').vscode[palette.appearance].split('\n')[1]);
    for (const rule of code.tokenColors)
      assert.ok(Math.abs(contrastLc(rule.settings.foreground, palette.background)) >= contrastLevels.secondary - 0.5, String(rule.scope));
  }
});

test('Firefox gets both variants in one style sheet, and everything fits one argument', () => {
  const files = terminalThemeFiles(theme, 'dark');
  assert.ok(files.firefox.startsWith(cssMark + '\n'));
  assert.match(files.firefox, /prefers-color-scheme: dark/);
  assert.match(files.firefox, /prefers-color-scheme: light/);
  // The helper takes the whole set as one argument, which Linux limits to 128 KiB.
  assert.ok(JSON.stringify(files).length < 100 * 1024);
});
