// Exercise the two entry points without a desktop, D-Bus or native command.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import vm from 'node:vm';
import * as BarEffects from '../../quickshell/services/bar-action-effects.mjs';
import * as Tools from '../../quickshell/logic/bar-tools.mjs';
import { shellCommands } from '../../quickshell/logic/spotlight-sources.mjs';

const qml = path => readFileSync(new URL('../../quickshell/' + path, import.meta.url), 'utf8');
const barSource = qml('shell/BarWindow.qml');
const spotlightSource = qml('services/Spotlight.qml');
const barRequest = barSource.match(/^        onActionRequested: (function\([^\n]*\) \{[\s\S]*?^        \})/m)[1];
const methods = source => source.match(/^    function \w+\(.*?\{(?:[^\n]*\}$|[\s\S]*?^    \}$)/gm).join('\n');
const commands = shellCommands({ tools: Tools.barTools });
const selected = action => {
  const run = commands.find(cmd => cmd.run.kind === 'bar' && cmd.run.action === action).run;
  return { category: 'command', id: 'command', actions: [{ data: run }] };
};

function surface(origin) {
  const calls = [];
  const note = (...args) => { calls.push(args); };
  const services = {
    notifications: {
      quiet: false, hidden: false,
      toggleDnd(on) { this.quiet = on; note('toggleDnd', on); },
      setDnd(on) { this.quiet = on; note('setDnd', on); },
      get privacy() { return this.hidden; },
      set privacy(on) { this.hidden = on; note('privacy', on); },
    },
    quickSettings: { toggleNight: () => note('night'), toggleBluetooth: () => note('bluetooth'),
      toggleAirplane: () => note('airplane') },
    power: { profileState: { kind: 'ready', value: { profiles: ['balanced', 'power-saver'], actual: 'balanced' } },
      setProfile: value => note('setProfile', value) },
    desktop: { state: { value: { focus: false } }, command(action) {
      note('desktop', action);
      if (action === 'focus') this.state.value.focus = !this.state.value.focus;
    } },
    overnight: { toggle: () => note('overnight'), start: end => note('overnight.start', end) },
    screenshot: { open: (mode, output) => note('screenshot', mode, output), openSettings: () => note('capture.settings') },
  };
  const ctx = vm.createContext({ services, BarEffects, outputId: 'bar-output', outputName: 'search-output', pending: false });
  ctx.window = ctx;
  const evaluate = script => vm.runInContext(script, ctx, { timeout: 1000 });
  evaluate(methods(origin === 'bar' ? barSource : spotlightSource));
  const emit = origin === 'bar' ? evaluate('(' + barRequest + ')') : action => {
    ctx.outputName = 'search-output';
    ctx.selectedResult = selected(action);
    return ctx.activate(0);
  };
  // Closing may change the output, so the dispatch must use the one saved before closing.
  ctx.remember = () => note('remember');
  ctx.close = () => { ctx.outputName = 'other-output'; note('close'); };
  return { ctx, services, emit, calls, take: () => calls.splice(0) };
}

const toggles = ['dnd', 'night', 'bluetooth', 'airplane', 'saver', 'overnight', 'focus', 'privacy'];

for (const origin of ['bar', 'spotlight']) {
  test(origin + ' performs each shared intent once, preserving order and reverse direction', () => {
    const { emit, services, take } = surface(origin);
    const check = (action, ...effects) => {
      const result = emit(action);
      assert.equal(result, origin === 'bar' ? undefined : true);
      assert.deepEqual(take(), (origin === 'bar' ? [] : [['remember'], ['close']]).concat(effects));
    };
    check('dnd', ['toggleDnd', true]);
    check('dnd', ['toggleDnd', false]);
    for (const id of ['night', 'bluetooth', 'airplane', 'overnight']) check(id, [id]);
    check('privacy', ['privacy', true]);
    check('privacy', ['privacy', false]);
    check('focus', ['desktop', 'focus'], ['setDnd', true]);
    check('focus', ['desktop', 'focus'], ['setDnd', false]);
    check('saver', ['setProfile', 'power-saver']);
    const power = services.power.profileState;
    power.value.actual = 'power-saver';
    check('saver', ['setProfile', 'balanced']);
    power.value.profiles = ['performance', 'power-saver'];
    check('saver', ['setProfile', 'performance']);
    power.kind = 'unavailable';
    check('saver');
    power.kind = 'ready';
    check('saver', ['setProfile', 'performance']);
  });
}

test('capture keeps its surface-specific mode and output; bar-only shortcuts stay local', () => {
  const bar = surface('bar'), spot = surface('spotlight');
  bar.emit('screenshot'); bar.emit('screenshot-copy'); bar.emit('screenshot-settings'); bar.emit('overnight:07:00');
  bar.emit('inhibit:900');
  assert.deepEqual(bar.calls, [['screenshot', 'capture', 'bar-output'], ['screenshot', 'copy', 'bar-output'],
    ['capture.settings'], ['overnight.start', '07:00'], ['desktop', 'inhibit:900']]);
  spot.emit('screenshot'); spot.emit('inhibit');
  assert.deepEqual(spot.calls, [['remember'], ['close'], ['screenshot', 'edit', 'search-output'],
    ['remember'], ['close'], ['desktop', 'inhibit']]);
});

test('preview, safe mode and pending block Spotlight before it closes or dispatches', () => {
  for (const gate of ['preview', 'safeMode', 'pending']) {
    const { ctx, services, emit, calls } = surface('spotlight');
    (gate === 'pending' ? ctx : services)[gate] = true;
    for (const action of [...toggles, 'screenshot', 'inhibit']) assert.equal(emit(action), false);
    assert.deepEqual(calls, []);
  }
});

test('the shared registry never interprets arbitrary commands or retries a refused toggle', () => {
  const touched = [];
  const services = { quickSettings: { toggleNight() { touched.push('night'); return false; } },
    desktop: { command: name => touched.push(name) } };
  for (const unknown of ['screenshot', 'screenshot-copy', 'overnight:07:00', 'inhibit', 'constructor',
    '__proto__', 'setDnd', 'night ', null, undefined]) assert.equal(BarEffects.dispatchSharedToggle(unknown, services), false);
  assert.deepEqual(touched, []);
  assert.equal(BarEffects.dispatchSharedToggle('night', services), true);
  assert.deepEqual(touched, ['night']);
  for (const action of toggles) assert.equal(BarEffects.dispatchSharedToggle(action, {}), true);
});

test('the bar keeps its own availability and pending keyboard gates, then recovers', () => {
  const { emit, services, calls } = surface('bar');
  const source = qml('features/bar/ToolsWidget.qml');
  const quick = services.quickSettings;
  quick.state = { kind: 'ready', value: { nightAvailable: false, busy: false } };
  const ctx = vm.createContext({ services, Tools, desktopState: { kind: 'ready', value: { focus: false } } });
  ctx.root = ctx;
  vm.runInContext(methods(source), ctx);
  ctx.activate = emit;
  const onReturn = source.match(/^\s*Keys.onReturnPressed: (.+)$/m)[1];
  const press = action => {
    const state = ctx.stateOf(action);
    ctx.control = { modelData: { action }, actionAvailable: state.available || state.pending, pending: state.pending };
    vm.runInContext(onReturn, ctx, { timeout: 1000 });
  };
  for (const flag of ['preview', 'safeMode']) {
    services[flag] = true; press('focus'); services[flag] = false;
  }
  press('night'); // unavailable
  quick.state.value.nightAvailable = true;
  quick.state.value.busy = true;
  quick.operation = { kind: 'night' };
  press('night'); // in flight, not a second invocation
  assert.deepEqual(calls, []);
  quick.state.value.busy = false; quick.operation = null;
  press('night'); press('focus');
  assert.deepEqual(calls, [['night'], ['desktop', 'focus'], ['setDnd', true]]);
});
