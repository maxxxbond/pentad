import test from 'node:test';
import assert from 'node:assert/strict';
import { readdirSync, readFileSync, statSync } from 'node:fs';
import { join, relative } from 'node:path';

// A folder with a qmldir only offers the types it lists: a new QML file left out of it loads in a
// render harness or a logic test but stops the real shell with "X is not a type". A file left out on
// purpose is loaded by its address (Qt.resolvedUrl) or only by the test fixtures.
const root = new URL('../../quickshell/', import.meta.url).pathname;
const byAddressOnly = new Set(['services/Activities.qml']);

function folders(dir) {
  const out = [dir];
  for (const name of readdirSync(dir)) {
    const path = join(dir, name);
    if (statSync(path).isDirectory()) out.push(...folders(path));
  }
  return out;
}

test('every QML file in a folder with a qmldir is listed there or loaded by its address', () => {
  const sources = [];
  for (const dir of folders(root))
    for (const name of readdirSync(dir)) if (name.endsWith('.qml')) sources.push(readFileSync(join(dir, name), 'utf8'));
  const missing = [];
  for (const dir of folders(root)) {
    let listing;
    try { listing = readFileSync(join(dir, 'qmldir'), 'utf8'); } catch { continue; }
    const listed = new Set(listing.split('\n').map(line => line.trim().split(/\s+/).pop()));
    for (const name of readdirSync(dir)) {
      if (!name.endsWith('.qml') || listed.has(name)) continue;
      const file = relative(root, join(dir, name));
      if (byAddressOnly.has(file) || sources.some(text => text.includes(`Qt.resolvedUrl("${name}")`) || text.includes(`Qt.resolvedUrl('${name}')`))) continue;
      missing.push(file);
    }
  }
  assert.deepEqual(missing, []);
});
