import test from 'node:test';
import assert from 'node:assert/strict';
import { readdirSync, readFileSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const root = fileURLToPath(new URL('../../quickshell/', import.meta.url));

function qmlFiles(dir) {
  return readdirSync(dir, { withFileTypes: true }).flatMap((entry) => {
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) return entry.name === 'tests' ? [] : qmlFiles(full);
    return entry.name.endsWith('.qml') ? [full] : [];
  });
}

function blocks(source, type) {
  const found = [];
  const start = new RegExp(`\\b${type}\\s*\\{`, 'g');
  for (let match; (match = start.exec(source));) {
    let index = match.index + match[0].length;
    for (let depth = 1; depth && index < source.length; index++) {
      if (source[index] === '{') depth++;
      else if (source[index] === '}') depth--;
    }
    found.push({ line: source.slice(0, match.index).split('\n').length, body: source.slice(match.index + match[0].length, index - 1) });
  }
  return found;
}

// PentadIcon rasterizes the SVG at pixelSize. A logo sized only through width/height is drawn from a 16 px
// bitmap scaled up, which is what blurred the mark on the welcome card.
test('every PentadLogo sets pixelSize so the mark is rasterized at the size it is drawn', () => {
  const unsized = [];
  for (const file of qmlFiles(root)) {
    for (const block of blocks(readFileSync(file, 'utf8'), 'PentadLogo'))
      if (!/^\s*pixelSize\s*:/m.test(block.body)) unsized.push(`${path.relative(root, file)}:${block.line}`);
  }
  assert.deepEqual(unsized, []);
});
