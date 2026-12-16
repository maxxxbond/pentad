import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync, readdirSync } from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "../../quickshell");
function* qml(dir) {
  for (const entry of readdirSync(dir, { withFileTypes: true })) {
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) yield* qml(full);
    else if (entry.name.endsWith(".qml")) yield full;
  }
}

// Under Quickshell, Item.Window.window is a plain QQuickWindow, not the QML Window type, so a
// `property Window` that is given it throws "Cannot assign QObject* to QQuickWindowQmlImpl*".
// That broke every bar popover once (AttachedPopover.open). Hold windows in `var`.
test("no QML property is typed Window", () => {
  const found = [];
  for (const file of qml(root)) {
    const text = readFileSync(file, "utf8");
    if (/^\s*(?:readonly\s+)?property\s+Window\s+\w+/m.test(text)) found.push(path.relative(root, file));
  }
  assert.deepEqual(found, []);
});
