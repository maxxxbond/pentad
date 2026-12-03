import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, readdirSync } from 'node:fs';

// Labels show window titles, track names, device names, file names and notification text. Qt's
// default text format (AutoText) reads "<img src=…>" in such a string as markup and loads the
// address, so every label is plain text: PentadText by default, a bare Text explicitly.
const root = new URL('../../quickshell/', import.meta.url);

function qmlFiles(directory = root) {
  const files = [];
  for (const entry of readdirSync(directory, { withFileTypes: true })) {
    if (entry.isDirectory()) {
      if (directory.href === root.href && ['tests', 'assets'].includes(entry.name)) continue;
      files.push(...qmlFiles(new URL(entry.name + '/', directory)));
    } else if (entry.name.endsWith('.qml')) files.push(new URL(entry.name, directory));
  }
  return files;
}

// Every `Text { … }` object of a file as { line, body }.
function textObjects(source) {
  const lines = source.split('\n');
  const found = [];
  lines.forEach((line, index) => {
    if (!/^\s*(?:[\w.]+:\s*)?(?<![\w.])Text\s*\{/.test(line)) return;
    let depth = 0, end = index;
    for (; end < lines.length; end++) {
      depth += (lines[end].match(/\{/g) || []).length - (lines[end].match(/\}/g) || []).length;
      if (depth <= 0) break;
    }
    found.push({ line: index + 1, body: lines.slice(index, end + 1).join('\n') });
  });
  return found;
}

test('PentadText is plain text unless a caller says otherwise', () => {
  assert.match(readFileSync(new URL('components/PentadText.qml', root), 'utf8'), /^\s*textFormat: Text\.PlainText$/m);
});

test('no label interprets its text as markup', () => {
  const offenders = [];
  for (const file of qmlFiles()) {
    const source = readFileSync(file, 'utf8');
    const name = file.href.slice(root.href.length);
    if (/Text\.(?:AutoText|StyledText|RichText|MarkdownText)\b/.test(source)) offenders.push(`${name}: a markup text format`);
    if (name === 'components/PentadText.qml') continue;
    for (const object of textObjects(source))
      if (!/textFormat:\s*Text\.PlainText/.test(object.body)) offenders.push(`${name}:${object.line}: Text without textFormat: Text.PlainText`);
  }
  assert.deepEqual(offenders, []);
});
