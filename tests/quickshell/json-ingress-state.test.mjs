import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
import * as Tools from '../../quickshell/logic/tool-catalog.mjs';

const widget = readFileSync(new URL('../../quickshell/widgets/json/View.qml', import.meta.url), 'utf8');
const sidebar = readFileSync(new URL('../../quickshell/features/sidebar/SidebarView.qml', import.meta.url), 'utf8');
function block(src, start) {
  assert.notEqual(start, -1);
  const open = src.indexOf('{', start);
  let depth = 0;
  for (let i = open; i < src.length; i++) {
    if (src[i] === '{') depth++;
    if (src[i] === '}' && --depth === 0) return src.slice(open, i + 1);
  }
  assert.fail('unterminated QML handler');
}
const method = (src, name) => {
  const start = src.indexOf('function ' + name + '(');
  return src.slice(start, src.indexOf('{', start)) + block(src, start);
};
function setup() {
  const side = { ingressError: '', activeInstanceId: 'sidebar-tool-pentad.json', outputId: 'output-a', toolState: {
    selectedTool: 'pentad.json', nextChoice: '', clearIngress() { this.pendingInput = null; }
  }, toolEntries: [{ manifest: { id: 'pentad.json', tool: { maxBytes: 262144 } } }] };
  const draft = new Map();
  const root = { instanceId: side.activeInstanceId, services: { text: s => s, toolWorkspace: { setDraft: (k, v) => draft.set(k, v) } } };
  const source = {};
  const ctx = vm.createContext({ Tools, root, source });
  for (const name of ['t','format','acceptInput']) root[name] = vm.runInContext('(' + method(widget, name) + ')', ctx);
  ctx.t = root.t;
  const changed = vm.runInContext('(function(text)' + block(widget, widget.indexOf('onTextChanged:')) + ')', ctx);
  let text = '';
  Object.defineProperty(source, 'text', { get: () => text, set(v) { if (v !== text) { text = v; changed(v); } } });
  const environment = vm.createContext({ root: side, activeTool: { view: root }, ToolLogic: Tools });
  Object.defineProperty(environment, 'ingressError', { get() { return side.ingressError; },
    set(v) { side.ingressError = v; } });
  environment.receivingView = vm.runInContext('(' + method(sidebar, 'receivingView') + ')', environment);
  const apply = vm.runInContext('(' + method(sidebar, 'applyIncoming') + ')', environment);
  function deliver(value, choice = 'replace') {
    side.toolState.pendingInput = { compatibleIds: ['pentad.json'], value: [{ kind:'text', mimeType:'text/plain', value }] };
    apply(choice);
  }
  return { root, source, side, draft, deliver };
}

test('sidebar drop and typing show the same JSON parse error; a valid replacement recovers', () => {
  const f = setup();
  f.source.text = '{broken';
  const diagnostic = f.root.message;
  assert.ok(diagnostic);
  f.source.text = '';
  f.deliver('{broken');
  assert.equal(f.root.message, diagnostic);
  assert.equal(f.root.result, '');
  assert.equal(f.draft.get('pentad.json'), '{broken');
  assert.equal(f.side.ingressError, '');
  f.deliver('{"ok":true}');
  assert.equal(f.root.message, '');
  assert.equal(JSON.parse(f.root.result).ok, true);
});

test('redelivering the same text after a rejected oversize append restores its validation', () => {
  const f = setup();
  f.source.text = '[';
  const diagnostic = f.root.message;
  assert.ok(diagnostic);
  f.deliver('a'.repeat(262144), 'append');
  assert.match(f.root.message, /limit/i);
  assert.equal(f.source.text, '[');
  f.deliver('[');
  assert.equal(f.root.message, diagnostic);
  f.deliver(']', 'append');
  assert.ok(Array.isArray(JSON.parse(f.root.result)));
  f.deliver('  ');
  assert.equal(f.root.message, '');
  assert.equal(f.root.result, '');
});
