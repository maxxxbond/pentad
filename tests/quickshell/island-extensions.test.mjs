import test from 'node:test';
import assert from 'node:assert/strict';
import { sanitizeActivity, currentActivity, accepts, iconOf } from '../../quickshell/logic/island-extensions.mjs';
import { islandActivity, activityPresentation } from '../../quickshell/logic/island-activities.mjs';

const base = 'file:///home/ada/.config/pentad/plugins/ada.call/';

test('a widget activity keeps only known fields, cut to size', () => {
  const clean = sanitizeActivity({ title: '  Squad\n call ', detail: 'x'.repeat(80), tone: 'loud', icon: 'devices/headset-mic',
    buttons: ['left', 'middle'], hoverTitle: 'Mute', hoverIcon: './icons/mute.svg', script: 'rm -rf' }, base);
  assert.equal(clean.title, 'Squad call');
  assert.equal(clean.detail.length, 32);
  assert.equal(clean.tone, 'text');
  assert.equal(clean.icon, 'devices/headset-mic');
  assert.deepEqual(clean.buttons, ['left']);
  assert.equal(clean.hoverIconUrl, base + 'icons/mute.svg');
  assert.equal(clean.script, undefined);
  assert.equal(sanitizeActivity({ detail: 'no title' }, base), null);
  assert.equal(sanitizeActivity(null, base), null);
  assert.equal(sanitizeActivity(['title'], base), null);
});

test('icons are bundled paths or SVGs inside the widget folder, nothing else', () => {
  assert.deepEqual(iconOf('media/mic-off', base), { icon: 'media/mic-off' });
  assert.deepEqual(iconOf('./call.svg', base), { iconUrl: base + 'call.svg' });
  for (const bad of ['../x.svg', './../x.svg', './a/../../x.svg', '/etc/x.svg', 'file:///x.svg', './x.png', 'Media/Mic', 'a/b/c/d'])
    assert.deepEqual(iconOf(bad, base), {}, bad);
  assert.deepEqual(iconOf('./call.svg', ''), {}, 'no folder, no own icon');
});

test('a hover state needs a button to click', () => {
  assert.equal(sanitizeActivity({ title: 'Build', hoverTitle: 'Stop' }).hoverTitle, undefined);
  assert.equal(sanitizeActivity({ title: 'Build', hoverTitle: 'Stop', buttons: ['left'] }).hoverTitle, 'Stop');
});

test('the island shows the activity shown last, and a widget updating keeps its place', () => {
  const entries = { a: { order: 1, activity: sanitizeActivity({ title: 'A' }) }, b: { order: 2, activity: sanitizeActivity({ title: 'B', buttons: ['right'] }) } };
  const current = currentActivity(entries);
  assert.deepEqual([current.kind, current.key, current.title], ['extension', 'b', 'B']);
  assert.ok(accepts(current, 'right') && !accepts(current, 'left'));
  assert.equal(currentActivity({}), null);
  assert.equal(accepts(null, 'left'), false);
});

test('widgets rank under screen sharing and above a focus session; the island draws them as given', () => {
  const extension = currentActivity({ k: { order: 1, activity: sanitizeActivity({ title: 'Squad', detail: '4', tone: 'success', icon: './a.svg',
    buttons: ['left'], hoverTitle: 'Mute', hoverIcon: 'media/mic-off' }, base) } });
  assert.equal(islandActivity({ extension, screenShare: true }).kind, 'screen-share');
  assert.equal(islandActivity({ extension, focus: { phase: 'focus', remainingSeconds: 9 } }).kind, 'extension');
  assert.equal(islandActivity({ extension, recording: true }).kind, 'recording');
  const view = activityPresentation(islandActivity({ extension }));
  assert.deepEqual([view.iconUrl, view.tone, view.title, view.detail, view.hoverTitle, view.hoverIcon],
    [base + 'a.svg', 'success', 'Squad', '4', 'Mute', 'media/mic-off']);
});
