import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import test from 'node:test';
import vm from 'node:vm';
import * as Tools from '../../quickshell/logic/tool-catalog.mjs';

const qml = await readFile(new URL('../../quickshell/widgets/qr/View.qml', import.meta.url), 'utf8');
const maxInput = '\u{1f642}'.repeat(1024);

// Run the actual view's JavaScript with fake processes, not the live clipboard or file dialog.
function view() {
  const methods = qml.match(/^    function \w+\([^\n]*\) \{.*?^    \}/gms);
  const initialState = Object.fromEntries([...qml.matchAll(/^    (?:readonly )?property (?:bool|int|string) (\w+): (true|false|-?\d+|'')$/gm)]
    .map(([, key, value]) => [key, value === "''" ? '' : JSON.parse(value)]));
  const bindings = [...qml.matchAll(/^    readonly property string (svg): (.+)$/gm)];
  const starting = [...qml.matchAll(/^        onStarted: \{(.*?)^        \}/gms)].map(match => match[1]);
  const activation = qml.match(/^            onActivated: function \(id\) \{(.*?)^            \}/ms)[1];
  const events = { opens: 0, copies: [], passes: [], writes: [], signals: [] };
  const worker = name => ({ running: false, stdout: { text: '' }, signal: value => events.signals.push([name, value]) });
  const clipboard = { selectAll() {}, copy() { events.copies.push(this.text); }, deselect() {} };
  const root = vm.createContext({
    ...initialState, Tools, clipboard, resultTargets: ['test'],
    source: { text: '' }, settle: { restart() {} },
    process: worker('generation'), exportProcess: worker('export'),
    saveDialog: { open: () => events.opens++ },
    services: {
      text: text => text,
      toolWorkspace: { setDraft() {}, receive: items => events.passes.push(items[0].value) }
    }
  });
  root.root = root;
  for (const [, name, expression] of bindings)
    Object.defineProperty(root, name, { get: () => vm.runInContext(expression, root, { timeout: 1000 }) });
  Object.defineProperty(root, 'resultItem', { get: () => ({ value: root.svg }) });
  const run = script => vm.runInContext(script, root, { timeout: 1000 });
  run(methods.join('\n') + '\nfunction activate(id) {' + activation + '}');
  const started = (workerName, index) => {
    root.write = value => events.writes.push([workerName, value]);
    run(starting[index]);
  };
  return {
    root, events,
    edit(text) {
      root.source.text = text;
      root.sourceChanged();
    },
    start: () => started('generation', 0),
    startExport: () => started('export', 1),
    exit(svg = '<svg>A</svg>', code = 0, status = 0) {
      root.process.stdout.text = svg;
      root.process.running = false;
      root.finishGeneration(code, status);
    }
  };
}

test('a late generation only receives its captured input and cannot publish an old result', () => {
  const qr = view();
  qr.edit('A');
  qr.root.generate();
  qr.edit('B');
  qr.start();
  assert.deepEqual(qr.events.writes, [['generation', 'A']]);
  qr.root.generate();
  assert.deepEqual(qr.events.signals, [['generation', 15]]);
  qr.exit();
  assert.equal(qr.root.svg, '');
  qr.start();
  assert.deepEqual(qr.events.writes.at(-1), ['generation', 'B']);
  qr.exit('<svg>B</svg>');
  assert.equal(qr.root.svg, '<svg>B</svg>');
});

test('copy, handoff and a pending Save dialog reject a result as soon as the source changes', () => {
  const { root, events, edit, start, exit } = view();
  edit('A');
  root.generate();
  start();
  exit();
  root.activate('copy');
  root.activate('handoff');
  root.saveOrCancel();
  edit(maxInput + 'x'); // 4097 UTF-8 bytes.
  assert.equal(root.svg, '');
  root.generate();
  assert.match(root.message, /limited to 4 KiB/);
  assert.equal(root.shownSvg, '', 'the old code is no longer available for a camera to scan');
  root.activate('copy');
  root.activate('handoff');
  root.saveOrCancel();
  root.beginExport('file:///tmp/blocked.svg');
  assert.equal(root.exporting, false);
  assert.deepEqual(events.copies, ['<svg>A</svg>']);
  assert.deepEqual(events.passes, ['<svg>A</svg>']);
  assert.equal(events.opens, 1);
  edit('');
  assert.equal(root.shownSvg, '');
  assert.equal(root.svg, '');
});

test('an accepted save exports the selected result even if the source changes before startup', () => {
  const { root, events, edit, start, startExport, exit } = view();
  edit(maxInput); // Exactly 4096 UTF-8 bytes.
  root.generate();
  start();
  exit();
  root.saveOrCancel();
  root.beginExport('file:///tmp/approved.svg');
  assert.equal(root.exporting, true);
  edit('new text');
  startExport();
  assert.deepEqual(events.writes.at(-1), ['export', maxInput]);
  assert.equal(root.svg, '');
  root.saveOrCancel();
  assert.deepEqual(events.signals.at(-1), ['export', 15]);
  root.finishExport(1, 1);
  assert.equal(root.message, 'QR export cancelled.');
  assert.equal(root.exportInput, '');
});

test('clearing the input while the generator runs never restores its old output', () => {
  const { root, edit, start, exit } = view();
  edit('A');
  root.generate();
  start();
  edit('');
  exit();
  assert.equal(root.shownSvg, '');
  assert.equal(root.svg, '');
});

test('QR uses the shared text ingress check without replacing the draft on invalid input', () => {
  const { root, edit } = view();
  edit('draft');
  for (const [items, choice] of [[[], 'replace'], [[null], 'replace'], [[{ value: 'next' }], 'invalid'], [[{ value: maxInput }], 'append']]) {
    assert.equal(root.acceptInput(items, choice), false);
    assert.equal(root.source.text, 'draft');
  }
  assert.equal(root.acceptInput([{ value: maxInput }], 'replace'), true);
  assert.equal(root.source.text, maxInput);
});
