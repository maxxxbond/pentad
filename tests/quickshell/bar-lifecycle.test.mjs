import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';

const source = readFileSync(new URL('../../quickshell/shell/BarWindow.qml', import.meta.url), 'utf8');
const surface = readFileSync(new URL('../../quickshell/shell/SurfaceHost.qml', import.meta.url), 'utf8');
const methods = [...source.matchAll(/^    function \w+\([^\n]*\) \{.*?^    \}/gms)].map(match => match[0]).join('\n');

function fixture() {
  const queued = [], releases = [], focus = [];
  const settings = { layoutBars: {}, registerLayoutBar(id, bar) {
    if (bar) this.layoutBars[id] = bar;
    else delete this.layoutBars[id];
  } };
  const popups = { surfaces: [], children: [], disposeOutput(output) { releases.push('menus:' + output); } };
  const w = vm.createContext({
    services: { popups, settings, brightnessFor: id => id, releaseBrightness(id) { releases.push('brightness:' + id); } },
    screen: { name: 'eDP-1' }, registeredOutput: '', gameHidden: false, keyboardActive: false, brightness: null,
    hideTimer: { stop() {} }, bar: { clearKeyboardFocus() { focus.push('clear'); }, focusKeyboard(where) { focus.push(where); } },
    Qt: { callLater(fn) { queued.push(fn); } },
  });
  w.window = w;
  const evaluate = body => vm.runInContext(body, w, { timeout: 1000 });
  const output = source.match(/readonly property string outputId: (.+)/)[1];
  Object.defineProperty(w, 'outputId', { get: () => evaluate(output) });
  evaluate(methods);
  function dispatch(name, arg) {
    const handler = [...source.matchAll(/^        function (on\w+)\(([^\n]*)\) \{(.*?)^        \}/gms)]
      .find(match => match[1] === name);
    if (handler) evaluate('(function(' + handler[2] + ') {' + handler[3] + '})')(arg);
  }
  return { w, focus, settings, popups, releases, evaluate, dispatch, flush() { while (queued.length) queued.shift()(); } };
}

test('a tray on one display does not wake every auto-hidden bar', () => {
  const { popups, evaluate } = fixture();
  const body = source.match(/readonly property bool menuOpenHere: \{(.*?)^    \}/ms)[1];
  const menu = () => evaluate('(function() {' + body + '})()');
  assert.equal(menu(), false);
  popups.children = [{ output: 'DP-2', child: {} }];
  assert.equal(menu(), false);
  popups.children.push({ output: 'eDP-1', child: {} });
  assert.equal(menu(), true);
  popups.children = [];
  popups.surfaces = [{ output: 'eDP-1' }];
  assert.equal(menu(), true);
});

test('keyboard bar gives up its grab to a child or another bar, not to passive content', () => {
  const { w, popups, dispatch, flush, focus } = fixture();
  w.enterKeyboard();
  popups.children = [{ child: { grabFocus: false } }];
  dispatch('onChildrenChanged');
  assert.equal(w.keyboardActive, true);
  popups.children.push({ child: { grabFocus: true } });
  dispatch('onChildrenChanged'); flush();
  assert.equal(w.keyboardActive, false);
  assert.deepEqual(focus, ['clear']);
  popups.children = [];
  dispatch('onBarFocusRequested', 'eDP-1');
  dispatch('onBarFocusRequested', 'DP-2'); flush();
  assert.equal(w.keyboardActive, false);
  assert.deepEqual(focus, ['clear', 'clear']);
});

test('game-hide releases the keyboard before deferred bar focus and does not reacquire on reveal', () => {
  const { w, focus, evaluate, flush } = fixture();
  const hidden = source.match(/^    onGameHiddenChanged: (.*)$/m)?.[1] || '';
  w.enterKeyboard();
  w.gameHidden = true; evaluate(hidden); flush();
  assert.equal(w.keyboardActive, false);
  w.enterKeyboard();
  w.gameHidden = false; evaluate(hidden); flush();
  assert.deepEqual(focus, ['clear']);
});

test('the global pointer origin stays finite while a right or centred host has no screen', () => {
  const expression = surface.match(/readonly property point pointerGlobalOrigin: (.*?)\n        anchors.fill/s)[1];
  const popup = { anchors: {}, margins: { right: 3, left: 4, top: 5 }, width: 400, barWindow: { exclusiveZone: 36 } };
  const point = () => vm.runInNewContext(expression, { popup, Qt: { point: (x, y) => [x, y] } }, { timeout: 1000 });
  for (const right of [true, false]) {
    popup.anchors.right = right;
    popup.screen = null;
    assert.equal(point().every(Number.isFinite), true);
    popup.screen = { x: -1024, y: 0, width: 1024 };
    assert.deepEqual(point(), [right ? -403 : -712, 41]);
  }
});

test('an output delegate releases its own name once, not the fallback screen of a disappearing window', () => {
  const { w, releases, settings, evaluate, flush } = fixture();
  const complete = source.match(/^    Component.onCompleted: (.*)$/m)[1];
  const destroy = source.match(/^    Component.onDestruction: (.*)$/m)[1];
  evaluate(complete); flush();
  w.screen = { name: 'DP-2' };
  evaluate(destroy); flush();
  assert.deepEqual(releases, ['menus:eDP-1', 'brightness:eDP-1']);
  assert.deepEqual(Object.keys(settings.layoutBars), []);
});

test('delayed destruction cannot remove the new bar sharing its output name', () => {
  const { releases, settings, evaluate, flush } = fixture();
  evaluate(source.match(/^    Component.onCompleted: (.*)$/m)[1]); flush();
  const replacement = {};
  settings.registerLayoutBar('eDP-1', replacement);
  evaluate(source.match(/^    Component.onDestruction: (.*)$/m)[1]); flush();
  assert.deepEqual(releases, []);
  assert.equal(settings.layoutBars['eDP-1'], replacement);
});
