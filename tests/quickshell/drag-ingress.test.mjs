import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
import * as DropLogic from '../../quickshell/logic/drag-drop.mjs';

const qml = readFileSync(new URL('../../quickshell/shell/DragIngress.qml', import.meta.url), 'utf8');
const commands = ['sideAt', 'stopRefusing', 'deliverSidebarDrop', 'receive', 'offerSnapshot', 'enter', 'leave'].map(name =>
  qml.match(new RegExp('^    function ' + name + '\\([^)]*\\) \\{(?:[^\\n]*\\}$|[\\s\\S]*?^    \\})', 'm'))[0]).join('\n');
const changed = qml.match(/^        function onLeftContentChanged\(\) \{[\s\S]*?^        \}/m)[0];
const timer = () => ({ running: false, stop() { this.running = false; }, restart() { this.running = true; } });
function scenario(synchronous = false) {
  const sidebar = {
    dragState: '', entered: 0, drops: 0,
    enterDrag(event) { this.dragState = 'entered'; this.entered++; this.mime = event.formats[0]; },
    leaveDrag() { this.dragState = 'left'; },
    handleDrop(event) { this.drops++; this.text = event.getDataAsString(event.formats[0]); event.accept(1); },
    clearDrag() { this.dragState = 'cleared'; },
  };
  const host = { leftContent: null, prepareSide(side) {
    assert.equal(side, 'left');
    if (synchronous) { this.leftContent = sidebar; ctx.onLeftContentChanged(); }
  } };
  const ctx = { leftHost: host, sidebarWidth: 100, vertical: false, writable: true, destination: '',
    openedSurface: '', ownsSurface: false, pendingSidebarOffer: null, pendingSidebarDrop: null,
    dwell: timer(), refuseDwell: timer(), leaveGrace: timer(), DropLogic, Qt: { CopyAction: 1 },
    reveal() { this.openedSurface = 'left'; } };
  ctx.root = ctx;
  vm.createContext(ctx);
  vm.runInContext(commands + '\n' + changed, ctx);
  return { ctx, sidebar, host };
}
function offer(mime = 'text/plain', value = 'hello', x = 20) {
  return { formats: [mime], x, accepted: false, getDataAsString: () => value,
    accept(action) { assert.equal(action, 1); this.accepted = true; } };
}
test('first hover enters a synchronously constructed sidebar exactly once', () => {
  const { ctx, sidebar } = scenario(true);
  const event = offer();
  ctx.enter(event, true);
  assert.equal(event.accepted, true);
  assert.equal(sidebar.dragState, 'entered');
  assert.equal(sidebar.entered, 1);
  assert.equal(ctx.pendingSidebarOffer, null);
  ctx.enter(event);
  assert.equal(sidebar.entered, 1);
});
test('deferred construction receives a copied offer and direct drop clears hover state', () => {
  const { ctx, sidebar, host } = scenario();
  const event = offer();
  ctx.enter(event, true);
  assert.notEqual(ctx.pendingSidebarOffer, event);
  assert.equal(sidebar.entered, 0);
  host.leftContent = sidebar; ctx.onLeftContentChanged();
  assert.equal(sidebar.entered, 1);
  assert.equal(ctx.pendingSidebarOffer, null);
  const dropped = offer('text/plain', 'direct');
  ctx.receive(dropped);
  assert.equal(dropped.accepted, true);
  assert.equal(sidebar.text, 'direct');
  assert.equal(sidebar.dragState, 'cleared');
  assert.equal(ctx.destination, '');
  assert.equal(ctx.openedSurface, '');
});
test('drop before drawer construction is delivered once, without stale hover state', () => {
  const { ctx, sidebar, host } = scenario();
  ctx.enter(offer(), true);
  const dropped = offer('text/plain', 'queued');
  ctx.receive(dropped);
  assert.equal(dropped.accepted, true);
  assert.equal(sidebar.drops, 0);
  host.leftContent = sidebar; ctx.onLeftContentChanged();
  ctx.onLeftContentChanged();
  assert.equal(sidebar.drops, 1);
  assert.equal(sidebar.text, 'queued');
  assert.equal(sidebar.dragState, 'cleared');
  assert.equal(ctx.pendingSidebarDrop, null);
});
test('deferred drop cannot write after preview/safe-mode becomes active', () => {
  const { ctx, sidebar, host } = scenario();
  ctx.enter(offer(), true);
  ctx.receive(offer());
  ctx.writable = false;
  host.leftContent = sidebar; ctx.onLeftContentChanged();
  assert.equal(sidebar.drops, 0);
  assert.equal(ctx.pendingSidebarDrop, null);
});
test('bar retains dwell, refusal tooltip and real drop area without obsolete visual capsule', () => {
  assert.match(qml, /leftDwell: 150/);
  assert.match(qml, /interval: 220/);
  assert.match(qml, /objectName: 'bar-drag-refusal'/);
  assert.match(qml, /objectName: 'bar-drag-ingress'/);
  assert.doesNotMatch(qml, /bar-drag-zone|zoneLift|PentadSpring|PentadFrameClock|\bRectangle\s*\{/);
});
