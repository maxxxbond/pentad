import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, readdirSync, statSync } from 'node:fs';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = fileURLToPath(new URL('../../quickshell/', import.meta.url));

function qmlFiles(dir) {
  return readdirSync(dir).flatMap(name => {
    const path = join(dir, name);
    if (statSync(path).isDirectory()) return name === 'tests' ? [] : qmlFiles(path);
    return name.endsWith('.qml') ? [path] : [];
  });
}

// Quickshell's exclusiveZone setter also switches exclusionMode to Normal. With both written on one
// window, QML's assignment order decides the mode: Settings came out Normal, so its scrim and card
// stopped below the bar and a transparent bar stayed undimmed above a hard seam. A window that
// names its exclusion mode leaves the zone at its default.
test('a layer window that sets exclusionMode does not also set exclusiveZone', () => {
  const offenders = [];
  for (const path of qmlFiles(root)) {
    const lines = readFileSync(path, 'utf8').split('\n');
    const zones = lines.flatMap((line, index) => /^\s*exclusiveZone:/.test(line) ? [index] : []);
    const modes = lines.flatMap((line, index) => /^\s*exclusionMode:/.test(line) ? [index] : []);
    for (const zone of zones) {
      const indent = lines[zone].match(/^\s*/)[0];
      if (modes.some(mode => lines[mode].match(/^\s*/)[0] === indent && Math.abs(mode - zone) < 80))
        offenders.push(`${path.slice(root.length)}:${zone + 1}`);
    }
  }
  assert.deepEqual(offenders, []);
});
