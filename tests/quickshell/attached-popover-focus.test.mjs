import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';

const source = readFileSync(new URL('../../quickshell/components/AttachedPopover.qml', import.meta.url), 'utf8');
const methods = [...source.matchAll(/^    function \w+\([^\n]*\) \{.*?^    \}/gms)].map(match => match[0]).join('\n');
function fixture(grabFocus) {
  const calls = [], deferred = [];
  const previous = { Window: { window: {} }, forceActiveFocus() { calls.push('restore'); } };
  const p = vm.createContext({
    grabFocus, focusBeforeOpen: null, focusWindowBeforeOpen: null, focusRequestedForOpen: false, wasOpened: false, focusGeneration: 0,
    closeReason: '', pointerIntent: { trace() {} },
    anchorItem: { Window: { window: { activeFocusItem: previous } } },
    contentHost: { forceActiveFocus() { calls.push('content'); } },
    manager: { childSurface: null, registerChild() { calls.push('register'); }, unregisterChild() { calls.push('unregister'); } },
    Qt: { PopupFocusReason: 4, callLater(callback) { deferred.push(callback); } },
    closed() { calls.push('closed'); },
  });
  let visible = false;
  p.popup = {};
  Object.defineProperty(p.popup, 'visible', { get() { return visible; }, set(value) { visible = value; if (!value) p.finishClose(); } });
  Object.defineProperty(p, 'opened', { get() { return visible; } });
  p.root = p;
  vm.runInContext(methods, p, { timeout: 1000 });
  return { p, calls, flush() { while (deferred.length) deferred.shift()(); } };
}

test('passive hover popup neither takes focus nor restores focus to the bar', () => {
  const { p, calls, flush } = fixture(false);
  for (let i = 0; i < 3; i++) { p.open(); flush(); p.close(); flush(); }
  assert.equal(calls.includes('content'), false);
  assert.equal(calls.includes('restore'), false);
  assert.equal(calls.filter(call => call === 'register').length, 3);
  assert.equal(calls.filter(call => call === 'closed').length, 3);
});

test('interactive menus retain keyboard focus and return it once on close', () => {
  const { p, calls, flush } = fixture(true);
  p.open(); flush(); p.close(); flush(); p.close(); flush();
  assert.equal(calls.filter(call => call === 'content').length, 1);
  assert.equal(calls.filter(call => call === 'restore').length, 1);
});

test('closing before the open callback prevents a hidden popup taking focus', () => {
  const { p, calls, flush } = fixture(true);
  p.open(); p.close(); flush();
  assert.equal(calls.includes('content'), false);
});

test('rapid reopen cancels the previous close focus restoration', () => {
  const { p, calls, flush } = fixture(true);
  p.open(); flush(); p.close(); p.open(); flush();
  assert.equal(calls.filter(call => call === 'content').length, 2);
  assert.equal(calls.includes('restore'), false);
});

test('a delayed close never focuses a former control that was hidden, disabled or moved to another window', () => {
  for (const change of [item => { item.visible = false; }, item => { item.enabled = false; },
    item => { item.Window.window = {}; }, item => { item.Window.window = null; }]) {
    const { p, calls, flush } = fixture(true);
    const target = p.anchorItem.Window.window.activeFocusItem;
    target.Window.window = p.anchorItem.Window.window;
    p.open(); flush(); p.close();
    change(target); flush();
    assert.equal(calls.includes('restore'), false);
  }
});

test('moving the previous control to a different window while a menu is open prevents focus return', () => {
  const { p, calls, flush } = fixture(true);
  const target = p.anchorItem.Window.window.activeFocusItem;
  target.Window.window = p.anchorItem.Window.window;
  p.open(); flush();
  target.Window.window = {};
  p.close(); flush();
  assert.equal(calls.includes('restore'), false);

  // The next opening must have its own owner, not a stale window from the previous opening.
  target.Window.window = p.anchorItem.Window.window;
  p.open(); flush(); p.close(); flush();
  assert.equal(calls.filter(call => call === 'restore').length, 1);
});

test('switching directly to the player does not return focus to the previous bar control', () => {
  const { p, calls, flush } = fixture(true);
  p.open(); flush(); p.close('bar-handoff'); flush();
  assert.equal(calls.filter(call => call === 'closed').length, 1);
  assert.equal(calls.includes('restore'), false);
  p.open(); flush(); p.close('escape'); flush();
  assert.equal(calls.filter(call => call === 'restore').length, 1);
});
