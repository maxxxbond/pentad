import test from 'node:test';
import assert from 'node:assert/strict';
import * as Modes from '../../quickshell/logic/modes.mjs';
import { wallpaperDefaults } from '../../quickshell/logic/wallpaper.mjs';
import { parseDocument, defaults } from '../../quickshell/logic/config.mjs';
import { applyPreset } from '../../quickshell/logic/layout-presets.mjs';
import { shellCommands, searchCommands } from '../../quickshell/logic/spotlight-sources.mjs';
import { actionForTile } from '../../quickshell/logic/quick-settings.mjs';

const clone = value => JSON.parse(JSON.stringify(value));
const desktop = () => ({ wallpaper: Object.assign({}, wallpaperDefaults, { path: '/pictures/original.png',
  outputs: { 'screen-1': '/pictures/other.png' }, rotate: '1h' }),
layout: [{ instanceId: 'original', moduleId: 'pentad.clock' }], dnd: { saved: true, policy: 'leave' } });
const mode = options => Modes.parseMode(Object.assign({ id: 'one', name: 'One' }, options));
const resources = () => ({ wallpaper: Object.assign({}, wallpaperDefaults, { path: '/pictures/work.png' }),
  layout: [{ instanceId: 'quiet', moduleId: 'pentad.activity' }], apps: [], windows: [] });
function run(state, current, through = Infinity) {
  const now = clone(current);
  for (const step of state.pending.steps.slice(0, through)) {
    if (Modes.stepStatus(step, now[step.part]) === 'apply') now[step.part] = clone(step.after);
  }
  return { current: now, state: through < state.pending.steps.length ? state : Modes.finish(state, now) };
}

test('default modes need no paths or apps; documents validate without dropping bad user data', () => {
  assert.equal(Modes.parseModes(Modes.defaults).items.length, 3);
  for (const item of Modes.defaults.items) {
    assert.deepEqual(item.apps, []);
    assert.equal(item.wallpaper, '');
  }
  assert.equal(parseDocument('modes', JSON.stringify(Modes.defaults)).ok, true);
  assert.equal(parseDocument('mode-state', JSON.stringify(Modes.idleState())).ok, true);
  assert.deepEqual(Modes.parseModes({ schemaVersion: 1, items: [] }).items, []);
  const invalid = [null, [], {}, { schemaVersion: 2, items: [] }, { schemaVersion: 1, items: [mode(), mode()] },
    { schemaVersion: 1, items: Array.from({ length: 13 }, (_, i) => mode({ id: 'm' + i, name: 'M' + i })) }];
  for (const value of invalid) assert.equal(parseDocument('modes', JSON.stringify(value)).ok, false);
  for (const options of [{ apps: ['../evil.desktop'] }, { apps: ['--evil.desktop'] }, { dnd: 'yes' },
    { wallpaper: 'relative.png' }, { wallpaper: '/pictures/file.mp4' }, { icon: '../evil.svg' },
    { name: '\n' }, { apps: Array(13).fill('example.desktop') }]) assert.throws(() => mode(options));
  assert.equal(parseDocument('modes', '{bad').ok, false);
});

test('turning off restores the exact original documents and switch', () => {
  const original = desktop(), desired = resources();
  const plan = Modes.planOn(Modes.idleState(), mode({ wallpaper: '/pictures/work.png', layout: 'quiet', dnd: 'off' }), original, desired);
  assert.deepEqual(original, desktop());
  assert.deepEqual(plan.state.snapshot, original);
  const active = run(plan.state, original);
  assert.equal(active.current.dnd.policy, 'off');
  assert.equal(active.current.dnd.saved, true, 'saved switch remains unchanged');
  assert.deepEqual(run(Modes.planOff(active.state, active.current), active.current), { current: original, state: Modes.idleState() });
});

test('each hand-edited part is preserved independently on off', () => {
  for (const part of ['wallpaper', 'layout', 'dnd']) {
    const original = desktop();
    const active = run(Modes.planOn(Modes.idleState(), mode({ wallpaper: '/pictures/work.png', layout: 'quiet', dnd: 'on' }), original, resources()).state, original);
    if (part === 'wallpaper') active.current.wallpaper.fill = 'fit';
    if (part === 'layout') active.current.layout.push({ instanceId: 'hand', moduleId: 'example.widget' });
    if (part === 'dnd') active.current.dnd = { saved: false, policy: 'leave' };
    const result = run(Modes.planOff(active.state, active.current), active.current);
    assert.deepEqual(result.current[part], active.current[part]);
    for (const other of ['wallpaper', 'layout', 'dnd'].filter(key => key !== part)) assert.deepEqual(result.current[other], original[other]);
  }
});

test('mode-to-mode keeps the original snapshot, releases omitted parts and respects hand edits', () => {
  const original = desktop();
  const first = run(Modes.planOn(Modes.idleState(), mode({ wallpaper: '/pictures/work.png', layout: 'quiet', dnd: 'on' }), original, resources()).state, original);
  first.current.layout = [{ instanceId: 'hand', moduleId: 'pentad.clock' }];
  const second = run(Modes.planOn(first.state, mode({ id: 'two', name: 'Two', dnd: 'off' }), first.current).state, first.current);
  assert.deepEqual(second.state.snapshot, original);
  assert.deepEqual(second.current.wallpaper, original.wallpaper);
  assert.deepEqual(second.current.layout, first.current.layout);
  assert.equal(second.current.dnd.policy, 'off');
  assert.deepEqual(run(Modes.planOff(second.state, second.current), second.current).current,
    Object.assign({}, original, { layout: first.current.layout }));
});

test('snapshot before any effect; restart at every activation and off write boundary is idempotent', () => {
  const original = desktop();
  const pending = Modes.planOn(Modes.idleState(), mode({ wallpaper: '/pictures/work.png', layout: 'quiet', dnd: 'off' }), original, resources()).state;
  for (let count = 0; count <= pending.pending.steps.length; count++) {
    const halfway = run(pending, original, count);
    const recovered = run(Modes.parseState(clone(pending)), halfway.current);
    assert.equal(recovered.state.activeId, 'one');
    assert.deepEqual(recovered.state.snapshot, original);
    assert.equal(Modes.planOn(recovered.state, mode(), recovered.current).state, recovered.state, 'same mode never launches twice');
    const off = Modes.planOff(recovered.state, recovered.current);
    for (let edge = 0; edge <= off.pending.steps.length; edge++) {
      const partialOff = run(off, recovered.current, edge);
      assert.deepEqual(run(Modes.parseState(clone(off)), partialOff.current), { current: original, state: Modes.idleState() });
    }
  }
  assert.throws(() => Modes.planOn(pending, mode(), original));
  assert.throws(() => Modes.planOff(pending, original));
});

test('restart during a mode-to-mode switch keeps the initial snapshot', () => {
  const original = desktop();
  const first = run(Modes.planOn(Modes.idleState(), mode({ layout: 'quiet', dnd: 'on' }), original, resources()).state, original);
  const pending = Modes.planOn(first.state, mode({ id: 'two', name: 'Two', wallpaper: '/pictures/work.png', dnd: 'off' }), first.current, resources()).state;
  for (let edge = 0; edge <= pending.pending.steps.length; edge++) {
    const halfway = run(pending, first.current, edge);
    const recovered = run(Modes.parseState(pending), halfway.current);
    assert.deepEqual(run(Modes.planOff(recovered.state, recovered.current), recovered.current).current, original);
  }
});

test('conflicts leave a resumable journal, never overwrite competing changes, and relinquish ownership', () => {
  const original = desktop();
  const journal = Modes.planOn(Modes.idleState(), mode({ wallpaper: '/pictures/work.png', layout: 'quiet' }), original, resources()).state;
  const halfway = run(journal, original, 1);
  halfway.current.layout = [{ instanceId: 'external', moduleId: 'example.widget' }];
  const recovered = run(Modes.parseState(journal), halfway.current);
  assert.equal(recovered.state.set.layout, undefined);
  assert.deepEqual(run(Modes.planOff(recovered.state, recovered.current), recovered.current).current.layout, halfway.current.layout);
  const changedOrder = Object.fromEntries(Object.entries(journal.snapshot.wallpaper).reverse());
  assert.equal(Modes.equal(changedOrder, original.wallpaper), true);
});

test('unknown parts skip independently, installed apps launch only when absent', () => {
  const original = desktop();
  const apps = [{ id: 'org.example.Editor.desktop', exec: 'example-editor', startupClass: 'editor' },
    { id: 'org.example.Notes.desktop', exec: 'example-notes' }];
  const plan = Modes.planOn(Modes.idleState(), mode({ wallpaper: '/missing.png', layout: 'gone', dnd: 'on',
    apps: apps.map(app => app.id).concat(['gone.desktop']) }), original,
  { apps, windows: [{ address: '0x123', class: 'editor' }] });
  assert.deepEqual(plan.apps, ['org.example.Notes.desktop']);
  assert.deepEqual(plan.skipped.map(item => item.part), ['wallpaper', 'layout', 'apps']);
  assert.deepEqual(run(plan.state, original).current.layout, original.layout);
  assert.equal(run(plan.state, original).current.dnd.policy, 'on');
  assert.deepEqual(Modes.planOn(Modes.idleState(), mode({ apps: [apps[0].id] }), original, { apps }).apps, []);
});

test('manual notification switch edits release the overlay durably and survive off', () => {
  const original = desktop();
  const active = run(Modes.planOn(Modes.idleState(), mode({ dnd: 'on' }), original).state, original);
  const edited = run(Modes.planDndEdit(active.state, active.current, false), active.current);
  assert.deepEqual(edited.current.dnd, { saved: false, policy: 'leave' });
  assert.equal(edited.state.policy, 'leave');
  assert.equal(edited.state.set.dnd, undefined);
  assert.deepEqual(run(Modes.planOff(edited.state, edited.current), edited.current).current.dnd, edited.current.dnd);
});

test('switching to another mode and turning it off preserves a manual DND edit', () => {
  const original = desktop();
  const first = run(Modes.planOn(Modes.idleState(), mode({ dnd: 'on' }), original).state, original);
  const edited = run(Modes.planDndEdit(first.state, first.current, false), first.current);
  const second = run(Modes.planOn(edited.state, mode({ id: 'two', name: 'Two', dnd: 'off' }), edited.current).state, edited.current);
  assert.deepEqual(run(Modes.planOff(second.state, second.current), second.current).current.dnd,
    { saved: false, policy: 'leave' });
});

test('broken state never falls back to destructive restoration', () => {
  for (const state of [null, {}, Object.assign(Modes.idleState(), { activeId: 'one' }),
    Object.assign(Modes.idleState(), { set: { unknown: true } }),
    Object.assign(Modes.idleState(), { pending: {} })]) assert.throws(() => Modes.parseState(state));
});

test('editable defaults, add, duplicate and bounds are validated together', () => {
  let document = Modes.withMode(clone(Modes.defaults), mode({ id: 'work', name: 'My desk' }));
  assert.equal(document.items[0].name, 'My desk');
  document = Modes.withMode(document, mode({ name: 'One copy' }), true);
  assert.equal(document.items[3].id, 'mode-1');
  assert.throws(() => Modes.withMode(document, mode({ id: 'other', name: 'My desk' })));
});

test('built-in presets resolve without app dependencies and use the existing layout model', () => {
  for (const mode of Modes.defaults.items) assert.ok(Array.isArray(applyPreset(defaults.layout.widgets, {}, mode.layout, [])));
});

test('Spotlight mode commands carry ids and the tile opens the registered choice', () => {
  const commands = shellCommands({ modes: Modes.defaults.items });
  assert.deepEqual(commands.find(item => item.title === 'Work mode').run, { kind: 'mode', id: 'work' });
  assert.equal(searchCommands('> Turn off mode', commands)[0].run.id, '');
  assert.deepEqual(actionForTile('modes', { available: true }), { kind: 'details', section: 'modes' });
});
