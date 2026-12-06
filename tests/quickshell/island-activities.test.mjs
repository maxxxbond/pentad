import test from 'node:test';
import assert from 'node:assert/strict';
import { QUEUE_SHOWN, compactSlot, TRANSIENT_MS, chargingEvent, deviceEvent, gamepadDevices, transientFrom, islandActivity, islandActivities, islandSlots, slotsKey, activityPresentation, toolResultEvent, opensActivity, compactValue, activityKey }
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

test('a gamepad plugged in over USB is announced; pads at start-up and Bluetooth pads are not', () => {
  assert.equal(gamepadDevices(null, []), null);
  const before = gamepadDevices([], []);
  const after = gamepadDevices(['Xbox Series X Controller'], []);
  assert.equal(deviceEvent(null, after), null);
  assert.deepEqual(deviceEvent(before, after),
    { kind: 'device', id: 'gamepad:Xbox Series X Controller:1', label: 'Xbox Series X Controller', deviceKind: 'gamepad', battery: null });
  assert.equal(deviceEvent(after, after), null);
  const bluetooth = [{ id: 'BB', label: 'Xbox Wireless Controller', connected: true }];
  assert.deepEqual(gamepadDevices(['Xbox Wireless Controller'], bluetooth), []);
  assert.equal(deviceEvent(after, gamepadDevices(['Xbox Series X Controller', 'Xbox Series X Controller'], [])).id,
    'gamepad:Xbox Series X Controller:2');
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
  assert.equal(activityPresentation({ kind: 'timer' }).icon, 'activity/timer');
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
  assert.deepEqual(activityPresentation(event), { icon: 'screenshot/error', tone: 'error', title: 'No text found', detail: 'Try a larger area', value: '', action: '' });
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

test('the timer is an activity row like the others', () => {
  const running = islandActivity({ timerVisible: true, timer: { status: 'running', remainingSeconds: 95.6 } });
  assert.deepEqual(running, { kind: 'timer', status: 'running', remainingSeconds: 95 });
  assert.equal(activityPresentation(running).title, 'Timer');
  assert.equal(activityPresentation(running).detail, '01:35');
  const paused = activityPresentation(islandActivity({ timerVisible: true, timer: { status: 'paused', remainingSeconds: 60 } }));
  assert.equal(paused.detail, '01:00 · paused');
  const finished = activityPresentation(islandActivity({ timerVisible: true, timer: { status: 'finished', remainingSeconds: 0 } }));
  assert.equal(finished.tone, 'success');
  assert.equal(finished.title, 'Finished');
  assert.equal(islandActivity({ timerVisible: true }).status, 'running');
  assert.equal(activityPresentation({ kind: 'recording', elapsedSeconds: 3 }).pulse, true);
});

test('the compact island shows one short fact, the card names the action', () => {
  const recording = activityPresentation({ kind: 'recording', elapsedSeconds: 83 });
  assert.deepEqual([recording.value, recording.action], ['01:23', 'Stop recording']);
  assert.equal(compactValue({ kind: 'charging', percent: 64 }), '64%');
  assert.equal(compactValue({ kind: 'charging', percent: null }), '');
  assert.equal(compactValue({ kind: 'game', position: 2, count: 3 }), '2/3');
  assert.equal(compactValue({ kind: 'game', position: 1, count: 1 }), '');
  assert.equal(compactValue({ kind: 'game-missed', count: 4 }), '4');
  // Progress is on the ring; the number is the queue, the job on the ring included.
  assert.equal(compactValue({ kind: 'file-jobs', count: 1, progress: 0.416 }), '1');
  assert.equal(compactValue({ kind: 'file-jobs', count: 2, progress: null }), '2');
  assert.equal(compactValue({ kind: 'file-jobs', count: 140, progress: 0.5 }), '99');
  assert.equal(compactValue({ kind: 'downloads', count: 3, progress: 0.2 }), '3');
  assert.equal(compactValue({ kind: 'timer', status: 'finished', remainingSeconds: 0 }), '');
  assert.equal(compactValue({ kind: 'screen-share' }), '');
  assert.equal(compactValue({ kind: 'device', label: 'DualSense', battery: 80 }), 'DualSense · 80%');
  assert.equal(compactValue({ kind: 'device', label: 'Xbox Controller', battery: null }), 'Xbox Controller');
  assert.equal(activityPresentation({ kind: 'device', label: 'Pad', deviceKind: 'gamepad', battery: null }).inline, true);
  assert.equal(activityPresentation({ kind: 'device', label: 'DualSense Wireless Controller', deviceKind: 'gamepad', battery: 15 }).icon, 'devices/stadia-controller');
  assert.equal(activityPresentation({ kind: 'device', label: 'Xbox Controller', deviceKind: 'gamepad', battery: null }).icon, 'devices/sports-esports');
  assert.equal(activityPresentation({ kind: 'screen-share' }).inline, undefined);
  assert.equal(activityPresentation({ kind: 'screen-share' }).action, '');
});

test('ticking numbers do not change an activity, a new one does', () => {
  assert.equal(activityKey(null), '');
  assert.equal(activityKey({ kind: 'recording', elapsedSeconds: 1 }), activityKey({ kind: 'recording', elapsedSeconds: 9 }));
  assert.equal(activityKey({ kind: 'file-jobs', count: 1, title: 'Compress', progress: 0.1 }),
    activityKey({ kind: 'file-jobs', count: 1, title: 'Compress', progress: 0.5 }));
  assert.notEqual(activityKey({ kind: 'recording', elapsedSeconds: 1 }), activityKey({ kind: 'charging', percent: 50 }));
  assert.notEqual(activityKey({ kind: 'timer', status: 'running' }), activityKey({ kind: 'timer', status: 'finished' }));
  assert.notEqual(activityKey({ kind: 'tool-result', tone: 'success', title: 'A' }), activityKey({ kind: 'tool-result', tone: 'success', title: 'B' }));
});

test('every contender is listed in the island order', () => {
  const list = islandActivities({ now: 0, recording: true, timerVisible: true, fileJobs: 1, screenShare: true });
  assert.deepEqual(list.map(item => item.kind), ['recording', 'screen-share', 'timer', 'file-jobs']);
  assert.deepEqual(islandActivities({}), []);
  assert.deepEqual(islandActivities({ jobs: { count: 1, title: 'a' }, fileJobs: 3 }).map(item => item.kind), ['file-jobs']);
});

test('music keeps the main island and the first activity becomes the bubble', () => {
  const recording = { kind: 'recording', elapsedSeconds: 3 };
  const timer = { kind: 'timer', status: 'running', remainingSeconds: 9 };
  assert.deepEqual(islandSlots([recording, timer], true), { main: null, side: recording });
  assert.deepEqual(islandSlots([recording, timer], false), { main: recording, side: timer });
  assert.deepEqual(islandSlots([timer], false), { main: timer, side: null });
  assert.deepEqual(islandSlots([], true), { main: null, side: null });
  assert.deepEqual(islandSlots(null, false), { main: null, side: null });
  const pad = { kind: 'device', label: 'DualSense Wireless Controller', battery: null, until: 5 };
  assert.deepEqual(islandSlots([pad, recording], true), { main: pad, side: recording }, 'a connected device shows inside the island, not beside it');
});

test('the slots key ignores ticking numbers', () => {
  const at = seconds => islandSlots([{ kind: 'recording', elapsedSeconds: seconds }], true);
  assert.equal(slotsKey(at(1)), slotsKey(at(2)));
  assert.notEqual(slotsKey(at(1)), slotsKey(islandSlots([{ kind: 'recording', elapsedSeconds: 1 }], false)));
  assert.equal(slotsKey(null), '#');
});

test('colours still on their way show as a busy activity after a tool and before screen sharing', () => {
  assert.deepEqual(islandActivity({ recoloring: true }), { kind: 'recolor' });
  assert.deepEqual(islandActivities({ tool: 'ocr', recoloring: true, screenShare: true }).map(item => item.kind),
    ['tool', 'recolor', 'screen-share']);
  const view = activityPresentation({ kind: 'recolor' });
  assert.equal(view.busy, true);
  assert.equal(view.title, 'Applying colors');
  assert.equal(view.value, '');
  assert.equal(islandActivity({}), null);
});

test('a queue keeps its room in the island however long it grows', () => {
  const short = activityPresentation({ kind: 'file-jobs', count: 1, title: 'Convert clip.mkv', detail: '12%', progress: 0.12 });
  const long = activityPresentation({ kind: 'file-jobs', count: 42, title: 'Convert clip.mkv', detail: '12%', progress: 0.12 });
  assert.equal(short.valueSlot, String(QUEUE_SHOWN));
  assert.equal(long.valueSlot, short.valueSlot);
  assert.equal(short.busy, true);
  assert.equal(short.progress, 0.12);
  assert.equal(compactSlot({ kind: 'downloads', count: 1 }), String(QUEUE_SHOWN));
  assert.equal(compactSlot({ kind: 'recording', elapsedSeconds: 3 }), '');
  assert.equal(activityPresentation({ kind: 'downloads', title: 'Game', count: 1, progress: 0.5, done: 1, total: 2 }).busy, true);
});
