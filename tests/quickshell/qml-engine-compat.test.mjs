import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import test from 'node:test';

// The QML JavaScript engine is older than Node: it has no structuredClone and cannot parse
// object spread or a catch without a binding. Node tests pass either way, so guard these modules statically.
// (Found by running the settings fixtures in the isolated headless harness.)
const files = ['settings-bindings', 'settings-state', 'settings-shortcut', 'settings-color', 'settings-schema', 'pentads', 'widget-settings', 'plugin-manifest', 'tool-catalog', 'overnight', 'models', 'capabilities', 'worker-protocol', 'chat', 'capability-port', 'widget-services', 'widget-catalog', 'models-settings', 'keyboard-map', 'keybind-hints', 'keybinds', 'widget-requires', 'language-picker'];
// These also skip ?? and ?., which the older engine some users still run cannot parse.
const strict = ['keyboard-map', 'keybind-hints', 'keybinds', 'widget-requires', 'language-picker'];

test('settings and overnight logic modules avoid constructs the QML engine lacks', async () => {
  for (const name of files) {
    const source = await readFile(new URL(`../../quickshell/logic/${name}.mjs`, import.meta.url), 'utf8');
    const code = source.split('\n').filter(line => !line.trim().startsWith('//')).join('\n');
    assert.doesNotMatch(code, /structuredClone/, `${name}: structuredClone is undefined in QML`);
    assert.doesNotMatch(code, /\{\s*\.\.\.\s*[A-Za-z_]/, `${name}: object spread does not parse in QML`);
    assert.doesNotMatch(code, /,\s*\.\.\.[A-Za-z_]+\(/, `${name}: object spread of a call does not parse in QML`);
    assert.doesNotMatch(code, /\bcatch\s*\{/, `${name}: catch without a binding does not parse in QML`);
    if (strict.includes(name)) {
      assert.doesNotMatch(code, /\?\?/, `${name}: ??`);
      assert.doesNotMatch(code, /\?\.[A-Za-z_[(]/, `${name}: ?.`);
    }
  }
});

// A Behavior is an assignment to its target property. A readonly target makes
// QQmlComponent fail to load the chip, even when the sidebar is hidden.
test('the chip foreground animation has a writable target', async () => {
  const source = await readFile(new URL('../../quickshell/components/PentadChip.qml', import.meta.url), 'utf8');
  assert.match(source, /\bBehavior\s+on\s+foreground\s*\{/);
  assert.match(source, /^\s*property\s+color\s+foreground\s*:/m);
});
