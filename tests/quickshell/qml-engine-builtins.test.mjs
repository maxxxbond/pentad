import test from 'node:test';
import assert from 'node:assert/strict';
import { readdir, readFile } from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

// Node runs the logic tests, but the shell runs the same code in the QML engine, which stops at
// an older JavaScript: these built-ins and operators exist in Node and fail there (checked on Qt
// 6.12.1). A call to one of them throws inside Quickshell, often with nothing in the log.
const missing = [
    [/\.(?:flat|flatMap|findLast|findLastIndex|replaceAll|matchAll|trimStart|trimEnd|toSorted|toReversed|toSpliced)\(/, 'array/string method'],
    [/\.at\((?:-|\d|[a-z_])/, 'Array/String.prototype.at'],
    [/\bObject\.(?:fromEntries|hasOwn|groupBy)\(/, 'Object method'],
    [/\bPromise\.(?:allSettled|any)\(/, 'Promise method'],
    [/\bstructuredClone\(/, 'structuredClone'],
    [/(?:\?\?|\|\||&&)=/, 'logical assignment']
];
// Objects of the shell's own that happen to have a method of the same name.
const allowed = [/playbackClock\.at\(/];

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../../quickshell');

async function* shellSources(dir) {
    for (const entry of await readdir(dir, { withFileTypes: true })) {
        const full = path.join(dir, entry.name);
        if (entry.isDirectory()) { if (entry.name !== 'tests') yield* shellSources(full); }
        else if (/\.(?:mjs|js|qml)$/.test(entry.name)) yield full;
    }
}

test('shell code uses only what the QML JavaScript engine has', async () => {
    const found = [];
    for await (const file of shellSources(root)) {
        const lines = (await readFile(file, 'utf8')).split('\n');
        lines.forEach((line, index) => {
            const code = line.replace(/^\s*\/\/.*$/, '');
            if (allowed.some(pattern => pattern.test(code))) return;
            for (const [pattern, name] of missing)
                if (pattern.test(code)) found.push(`${path.relative(root, file)}:${index + 1} ${name}: ${line.trim()}`);
        });
    }
    assert.deepEqual(found, []);
});
