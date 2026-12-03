import test from 'node:test';
import assert from 'node:assert/strict';
import { TRANSIENT_MS, chargingEvent, deviceEvent, transientFrom, islandActivity, activityPresentation, toolResultEvent, opensActivity }
  from '../../quickshell/logic/island-activities.mjs';

test('plugging in a charger is an event, the start-up reading is not', () => {
  assert.equal(chargingEvent(null, { state: 'charging', percent: 40 }), null);
  assert.deepEqual(chargingEvent({ state: 'discharging', percent: 40 }, { state: 'charging', percent: 40.6 }),
    { kind: 'charging', percent: 41 });
  assert.equal(chargingEvent({ state: 'charging', percent: 40 }, { state: 'charging', percent: 41 }), null);
  assert.equal(chargingEvent({ state: 'unknown', percent: 40 }, { state: 'charging', percent: 41 }), null);
  assert.equal(chargingEvent({ state: 'discharging', percent: 40 }, null), null);
});

test('a newly connected Bluetooth device is an event; devices already up at start-up are not', () => {
  const buds = { id: 'AA', label: 'Buds', kind: 'headphones', connected: true, battery: 80 };
  assert.equal(deviceEvent(null, [buds]), null);
  assert.deepEqual(deviceEvent([{ ...buds, connected: false }], [buds]),
    { kind: 'device', id: 'AA', label: 'Buds', deviceKind: 'headphones', battery: 80 });
});

test('an unchanged connection and a disconnect are not events', () => {
  const buds = { id: 'AA', label: 'Buds', kind: 'headphones', connected: true, battery: null };
  assert.equal(deviceEvent([buds], [buds]), null);
  assert.equal(deviceEvent([buds], [{ ...buds, connected: false }]), null);
  assert.deepEqual(deviceEvent([], [buds]).battery, null);
});

test('a passing event holds the island for a moment, then the steady activity returns', () => {
  const transient = transientFrom({ kind: 'charging', percent: 50 }, 1000);
  assert.equal(transient.until, 1000 + TRANSIENT_MS);
  assert.equal(islandActivity({ now: 1000, transient, recording: true }).kind, 'charging');
  assert.equal(islandActivity({ now: 1000 + TRANSIENT_MS, transient, recording: true }).kind, 'recording');
  assert.equal(transientFrom(null, 0), null);
});

test('steady activities follow a fixed priority and fall back to the player', () => {
  assert.equal(islandActivity({}), null);
  assert.equal(islandActivity({ fileJobs: 2 }).count, 2);
  assert.equal(islandActivity({ fileJobs: 2, timerVisible: true }).kind, 'timer');
  assert.equal(islandActivity({ timerVisible: true, screenShare: true }).kind, 'screen-share');
  assert.equal(islandActivity({ screenShare: true, recording: true }).kind, 'recording');
  assert.deepEqual(islandActivity({ timerVisible: true, focus: { phase: 'focus', remainingSeconds: 90.6 } }),
    { kind: 'focus', remainingSeconds: 90 });
  assert.equal(islandActivity({ focus: { phase: 'break', remainingSeconds: 5 } }).kind, 'focus-break');
  assert.equal(islandActivity({ focus: { phase: 'idle' }, fileJobs: 1 }).kind, 'file-jobs');
  assert.equal(islandActivity({ focus: { phase: 'focus' }, screenShare: true }).kind, 'screen-share');
});

test('recording time counts from the recording start', () => {
  assert.equal(islandActivity({ now: 66_500, recording: true, recordingSince: 1_000 }).elapsedSeconds, 65);
  assert.equal(islandActivity({ now: 500, recording: true, recordingSince: 1_000 }).elapsedSeconds, 0);
  assert.equal(islandActivity({ now: 5_000, recording: true }).elapsedSeconds, 0);
});

test('presentation goes through the text functions and names an icon from the bundled packs', () => {
  const text = (source, args) => `[${source}]`.replace(/\{(\w+)\}/g, (_, key) => String(args[key]));
  const plural = (count, one, other, args) => text(count === 1 ? one : other, { count, ...args });
  const recording = activityPresentation({ kind: 'recording', elapsedSeconds: 65 }, text, plural);
  assert.deepEqual([recording.title, recording.detail, recording.tone], ['[Recording]', '01:05', 'error']);
  assert.equal(recording.hoverTitle, '[Stop recording]');
  assert.equal(activityPresentation({ kind: 'file-jobs', count: 1 }, text, plural).title, '[Processing 1 file task]');
  assert.equal(activityPresentation({ kind: 'file-jobs', count: 3 }, text, plural).title, '[Processing 3 file tasks]');
  const device = activityPresentation({ kind: 'device', label: '', deviceKind: 'mouse', battery: null }, text, plural);
  assert.deepEqual([device.title, device.detail, device.icon], ['[Bluetooth device]', '[Connected]', 'devices/mouse']);
  assert.equal(activityPresentation({ kind: 'charging', percent: null }).detail, '');
  assert.equal(activityPresentation({ kind: 'charging', percent: 7 }).detail, '7%');
  assert.equal(activityPresentation({ kind: 'timer' }), null);
  assert.equal(activityPresentation(null), null);
});

test('every icon the island can name is bundled', async () => {
  const { access } = await import('node:fs/promises');
  const kinds = [{ kind: 'recording', elapsedSeconds: 0 }, { kind: 'screen-share' }, { kind: 'charging', percent: 1 },
    { kind: 'file-jobs', count: 1 }, { kind: 'focus', remainingSeconds: 1 }, { kind: 'focus-break', remainingSeconds: 1 },
    ...['headphones', 'headset', 'speaker', 'keyboard', 'mouse', 'phone', 'other']
      .map(deviceKind => ({ kind: 'device', label: 'x', deviceKind, battery: null }))];
  for (const activity of kinds) {
    const view = activityPresentation(activity);
    for (const icon of [view.icon, view.hoverIcon].filter(Boolean))
      await access(new URL(`../../quickshell/assets/icons/material/${icon}-symbolic.svg`, import.meta.url));
  }
});

test('a tool at work shows a ring after a recording, and its result passes like any event', () => {
  assert.deepEqual(islandActivity({ tool: 'ocr' }), { kind: 'tool', tool: 'ocr' });
  assert.equal(islandActivity({ tool: 'ocr', recording: true }).kind, 'recording');
  const working = activityPresentation({ kind: 'tool', tool: 'ocr' });
  assert.equal(working.busy, true);
  assert.equal(working.title, 'Reading text…');
  const event = toolResultEvent({ tone: 'error', title: 'No text found', detail: 'Try a larger area' });
  assert.deepEqual(event, { kind: 'tool-result', tone: 'error', title: 'No text found', detail: 'Try a larger area' });
  assert.equal(islandActivity({ now: 10, transient: transientFrom(event, 0), tool: 'ocr' }).kind, 'tool-result');
  assert.deepEqual(activityPresentation(event), { icon: 'screenshot/error', tone: 'error', title: 'No text found', detail: 'Try a larger area' });
  assert.equal(activityPresentation(toolResultEvent({ tone: 'success', title: 'Text copied' })).icon, 'screenshot/check');
  assert.equal(toolResultEvent(null), null);
});

test('sidebar tool jobs name the job and how far it is, and open the Activity list', () => {
  const jobs = { count: 3, title: 'Compress clip.mp4', detail: '42% · +2 more', progress: 0.42 };
  const activity = islandActivity({ jobs, fileJobs: 3 });
  assert.deepEqual(activity, { kind: 'file-jobs', count: 3, title: 'Compress clip.mp4', detail: '42% · +2 more', progress: 0.42 });
  const view = activityPresentation(activity);
  assert.deepEqual([view.title, view.detail, view.busy, view.progress], ['Compress clip.mp4', '42% · +2 more', true, 0.42]);
  assert.equal(activityPresentation(islandActivity({ jobs: { ...jobs, progress: null } })).progress, null);
  assert.equal(islandActivity({ jobs: { count: 0 } }), null);
  assert.equal(opensActivity(activity), true);
  assert.equal(opensActivity(toolResultEvent({ tone: 'success', title: 'Ready' }, 'jobs')), true);
  assert.equal(opensActivity(toolResultEvent({ tone: 'success', title: 'Text copied' })), false);
  assert.equal(opensActivity({ kind: 'recording' }), false);
});
