import test from 'node:test';
import assert from 'node:assert/strict';
import { ACTION_MS, transientMs, kindsElsewhere, widgetActivities, gameSummaryEvent, TRANSIENT_MS, chargingEvent, lowBatteryEvent, activityRim, deviceEvent, gamepadDevices, transientFrom, islandActivity, islandActivities, islandProcesses, compactIslandActivities, islandSlots, slotsKey, activityPresentation, toolResultEvent, opensActivity, compactValue, activityKey }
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
    { kind: 'focus', remainingSeconds: 90, totalSeconds: 0 });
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
    { kind: 'battery-low', percent: 9 }, { kind: 'game-missed', count: 1, apps: [], played: 0 },
    { kind: 'game-summary', title: 'x', played: 1, captures: 1 }, { kind: 'game', title: 'x', elapsedSeconds: 1, position: 1, count: 1 },
    { kind: 'timer', status: 'finished', remainingSeconds: 0 }, toolResultEvent({ tone: 'error', title: 'x' }),
    toolResultEvent({ tone: 'success', title: 'x', path: '/a.mp4', edit: true }),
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
  assert.deepEqual(activityPresentation(event), { icon: 'activity/error', tone: 'error', title: 'No text found', detail: 'Try a larger area',
    value: '', action: '', rim: null, more: 'No text found · Try a larger area', drops: true,
    card: { icon: 'activity/error', tone: 'error', title: 'No text found', meta: '', lines: ['Try a larger area'],
      primary: null, secondary: null } });
  assert.equal(activityPresentation(toolResultEvent({ tone: 'success', title: 'Text copied' })).icon, 'activity/check-circle');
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
  assert.deepEqual(running, { kind: 'timer', status: 'running', remainingSeconds: 95, totalSeconds: 0 });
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
  // Progress and the queue are on the ring; the island has no number beside it.
  assert.equal(compactValue({ kind: 'file-jobs', count: 1, progress: 0.416 }), '');
  assert.equal(compactValue({ kind: 'file-jobs', count: 2, progress: null }), '');
  assert.equal(compactValue({ kind: 'downloads', count: 3, progress: 0.2 }), '');
  assert.equal(compactValue({ kind: 'timer', status: 'finished', remainingSeconds: 0 }), '');
  assert.equal(compactValue({ kind: 'screen-share' }), '');
  assert.equal(compactValue({ kind: 'device', label: 'DualSense', battery: 80 }), 'DualSense');
  assert.equal(compactValue({ kind: 'device', label: '', battery: 80 }), '80%');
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

test('passing notices and widget placement change the compact island without editing the panel', () => {
  const notice = { kind: 'charging', until: 11 };
  const report = { kind: 'game-crash', id: 'report' };
  const hidden = kindsElsewhere([{ moduleId: 'pentad.focus' }]);
  const all = islandProcesses({ now: 10, transient: notice, reports: [report], timerVisible: true, elsewhere: hidden });
  Object.freeze(all);
  const kinds = rows => rows.map(item => item.kind);
  assert.deepEqual(kinds(all), ['game-crash', 'timer']);
  assert.deepEqual(kinds(compactIslandActivities(all, notice, 10, hidden)), ['charging', 'game-crash']);
  assert.deepEqual(kinds(compactIslandActivities(all, notice, 11, hidden)), ['game-crash']);
  assert.deepEqual(kinds(compactIslandActivities(all, notice, 10, ['charging'])), ['game-crash', 'timer']);
  const unchanged = compactIslandActivities(all, null, 11);
  assert.notStrictEqual(unchanged, all);
  unchanged.pop();
  assert.deepEqual(kinds(all), ['game-crash', 'timer']);
  assert.deepEqual(compactIslandActivities([], null), []);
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

test('a queue is drawn on the ring, one segment per job', () => {
  const view = activityPresentation({ kind: 'file-jobs', count: 3, title: 'Convert clip.mkv', detail: '12% · +2 more', progress: 0.12 });
  assert.equal(view.busy, true);
  assert.equal(view.segments, 3);
  assert.equal(view.progress, 0.12);
  assert.equal(view.value, '');
  const download = activityPresentation({ kind: 'downloads', title: 'Game', count: 2, progress: 0.5, done: 1, total: 2 });
  assert.equal(download.busy, true);
  assert.equal(download.segments, 2);
  assert.match(download.detail, /50%$/);
});

test('a discharging battery says so once on the way down past 20% and 10%', () => {
  const at = (percent, state = 'discharging') => ({ state, percent });
  assert.equal(lowBatteryEvent(null, at(15)), null);
  assert.deepEqual(lowBatteryEvent(at(21), at(20)), { kind: 'battery-low', percent: 20 });
  assert.equal(lowBatteryEvent(at(20), at(19)), null);
  assert.deepEqual(lowBatteryEvent(at(11), at(9.6)), { kind: 'battery-low', percent: 10 });
  assert.deepEqual(lowBatteryEvent(at(30), at(8)), { kind: 'battery-low', percent: 8 });
  assert.equal(lowBatteryEvent(at(21), at(20, 'charging')), null);
  assert.equal(lowBatteryEvent(at(10), at(30)), null);
  const view = activityPresentation({ kind: 'battery-low', percent: 12 });
  assert.deepEqual([view.title, view.detail, view.value, view.tone], ['Low battery', '12% left', '12%', 'error']);
  assert.deepEqual(view.rim, { kind: 'level', level: 0.12 });
});

test('the rim of the disc says how far, so the fact beside it is said once', () => {
  assert.deepEqual(activityRim({ kind: 'charging', percent: 64 }), { kind: 'level', level: 0.64 });
  assert.equal(activityRim({ kind: 'charging', percent: null }), null);
  assert.deepEqual(activityRim({ kind: 'device', battery: 82 }), { kind: 'level', level: 0.82 });
  assert.equal(activityRim({ kind: 'device', battery: null }), null);
  // A countdown empties as its time runs out; without a known length the disc is plain.
  assert.deepEqual(activityRim({ kind: 'focus', remainingSeconds: 450, totalSeconds: 1800 }), { kind: 'countdown', level: 0.25 });
  assert.equal(activityRim({ kind: 'focus', remainingSeconds: 1, totalSeconds: 0 }), null);
  assert.equal(activityRim({ kind: 'timer', status: 'finished', remainingSeconds: 0, totalSeconds: 2 }), null);
  assert.equal(activityRim({ kind: 'recording', elapsedSeconds: 1 }), null);
  assert.equal(islandActivity({ timerVisible: true, timer: { status: 'running', remainingSeconds: 30, durationSeconds: 60 } }).totalSeconds, 60);
  assert.equal(islandActivity({ focus: { phase: 'focus', remainingSeconds: 30, totalSeconds: 1500 } }).totalSeconds, 1500);
  assert.equal(activityPresentation({ kind: 'screen-share' }).value, 'Live');
});

test('the capsule under the island says only what the island does not, and its action', () => {
  const recording = activityPresentation({ kind: 'recording', elapsedSeconds: 83 });
  assert.deepEqual([recording.more, recording.action, recording.drops], ['', 'Stop recording', true]);
  const game = activityPresentation({ kind: 'game', title: 'Hades II', elapsedSeconds: 3000, position: 1, count: 2, waiting: 3 });
  assert.deepEqual([game.value, game.more, game.action], ['1/2', 'Hades II · 50:00 · 3 waiting', 'Resume']);
  const missed = activityPresentation({ kind: 'game-missed', count: 7, apps: ['Discord', 'Telegram'], played: 0 });
  assert.deepEqual([missed.value, missed.more], ['7', 'Discord, Telegram']);
  const summary = activityPresentation(gameSummaryEvent({ kind: 'game-summary', title: 'Hades II', played: 4000, captures: 2, fps: 144 }));
  assert.equal(summary.value, '144 FPS');
  assert.ok(!summary.more.includes('144'));
  const saved = activityPresentation(toolResultEvent({ tone: 'success', title: 'Recording saved', detail: 'a.mp4 · 18 MB', path: '/v/a.mp4' }));
  assert.deepEqual([saved.value, saved.more, saved.action], ['', 'Recording saved · a.mp4 · 18 MB', 'Play']);
  assert.equal(activityPresentation({ kind: 'file-jobs', count: 3, title: 'Convert', detail: '42% · +2 more', progress: 0.42 }).more, 'Convert · 42% · +2 more');
  assert.equal(activityPresentation({ kind: 'timer', status: 'paused', remainingSeconds: 1, totalSeconds: 2 }).more, 'Paused');
  // Nothing new to say or do: nothing grows.
  for (const activity of [{ kind: 'charging', percent: 64 }, { kind: 'device', label: 'Buds', deviceKind: 'headphones', battery: 80 },
    { kind: 'battery-low', percent: 12 }, { kind: 'screen-share' }])
    assert.equal(activityPresentation(activity).drops, false, activity.kind);
});

test('focus and work widgets take their activities off the island while they are placed', () => {
  const input = { recording: true, focus: { phase: 'focus', remainingSeconds: 60, totalSeconds: 120 }, timerVisible: true,
    timer: { status: 'running', remainingSeconds: 30 }, fileJobs: 2 };
  assert.deepEqual(kindsElsewhere([]), []);
  const both = kindsElsewhere([{ moduleId: 'pentad.focus', enabled: true }, { moduleId: 'pentad.work', enabled: true }, { moduleId: 'pentad.clock', enabled: true }]);
  assert.deepEqual(both, ['focus', 'focus-break', 'timer', 'downloads', 'file-jobs']);
  assert.deepEqual(kindsElsewhere([{ moduleId: 'pentad.focus', enabled: false }]), [], 'a widget switched off leaves its kinds to the island');
  assert.deepEqual(islandActivities({ ...input, elsewhere: both }).map(item => item.kind), ['recording']);
  assert.deepEqual(islandActivities(input).map(item => item.kind), ['recording', 'focus', 'timer', 'file-jobs']);
  assert.deepEqual(widgetActivities('pentad.focus', input).map(item => item.kind), ['focus', 'timer']);
  assert.deepEqual(widgetActivities('pentad.work', input).map(item => item.kind), ['file-jobs']);
  assert.deepEqual(widgetActivities('pentad.work', {}), [], 'nothing running: the widget has nothing to show');
  assert.deepEqual(widgetActivities('someone.else', input), []);
});

test('a meeting that just started sits on the island with Join when it has a link', () => {
  const live = { phase: 'live', title: 'Standup', link: { url: 'https://meet.google.com/abc-defg-hij', service: 'Meet' } };
  const list = islandActivities({ screenShare: true, meeting: live, game: { title: 'Game', elapsedSeconds: 60 } });
  assert.deepEqual(list.map(item => item.kind), ['screen-share', 'meeting', 'game']);
  const view = activityPresentation(list[1]);
  assert.equal(view.value, 'Standup');
  assert.equal(view.action, 'Join');
  assert.equal(view.more, 'On Meet');
  const plain = activityPresentation(islandActivity({ meeting: { phase: 'live', title: 'Quarterly planning with the design team' } }));
  assert.equal(plain.value, 'Quarterly planning …'.replace(' …', '…'));
  assert.equal(plain.action, '');
  assert.equal(plain.drops, false);
  assert.equal(islandActivity({ meeting: { phase: 'soon', title: 'Later' } }), null);
  const due = activityPresentation(islandActivity({ meeting: { ...live, minutes: 2 } }));
  assert.equal(due.detail, 'In 2 min');
  assert.equal(due.more, 'In 2 min · On Meet');
});

test('each place of the island has a name for screen readers', async () => {
  const { spokenName } = await import('../../quickshell/logic/island-activities.mjs');
  assert.equal(spokenName({ title: 'Recording', detail: 'Screen and sound' }, null), 'Recording, Screen and sound');
  assert.equal(spokenName({ title: 'Timer', detail: '' }, null), 'Timer');
  assert.equal(spokenName(null, { title: 'Song', artist: 'Band' }), 'Song by Band');
  assert.equal(spokenName(null, { name: 'Firefox' }), 'Firefox');
  assert.equal(spokenName(null, null), 'Activity');
  assert.equal(spokenName(null, null, source => source === 'Activity' ? 'Активність' : source), 'Активність');
});

test('the summary after a game carries what waited during it, and the card waits longer when it has buttons', () => {
  const summary = transientFrom(gameSummaryEvent({ kind: 'game-summary', title: 'CS2', played: 4800, captures: 3, fps: 144, low1: 48, temperature: 72 }), 0);
  const list = islandActivities({ now: 1, transient: summary, missed: { count: 4, apps: ['Telegram'], played: 4800 } });
  assert.deepEqual(list.map(item => item.kind), ['game-summary']);
  const card = activityPresentation(list[0]).card;
  assert.equal(card.title, 'CS2 · 1 h 20 min');
  assert.deepEqual(card.lines, ['144 FPS, 1% low 48, GPU up to 72 °C']);
  assert.deepEqual([card.secondary.label, card.primary.label], ['Notifications 4', 'Clips 3']);
  assert.equal(transientMs({ kind: 'charging', percent: 50 }), TRANSIENT_MS);
  assert.equal(transientMs({ kind: 'game-summary', title: 'CS2', played: 60, captures: 1 }), ACTION_MS);
  const game = activityPresentation({ kind: 'game', title: 'CS2', elapsedSeconds: 4324, position: 1, count: 1, waiting: 2 }).card;
  assert.deepEqual([game.title, game.meta, game.lines[0], game.secondary.label, game.primary.label],
    ['CS2', '01:12:04', '2 notifications are waiting', 'Notifications 2', 'Resume']);
});

test('a long screenshot shows on the island while it is taken, and a press finishes it', () => {
  assert.deepEqual(islandProcesses({ longCapture: null }), []);
  assert.deepEqual(islandProcesses({ longCapture: { phase: 'idle' } }), []);
  const [capturing] = islandProcesses({ longCapture: { phase: 'capturing', height: 2400.7, misses: 0 } });
  assert.deepEqual(capturing, { kind: 'long-capture', stitching: false, height: 2400, misses: 0 });
  const view = activityPresentation(capturing);
  assert.equal(view.title, 'Scroll to capture');
  assert.equal(view.detail, '2400 px');
  assert.equal(view.action, 'Finish');
  assert.equal(activityPresentation({ ...capturing, height: 0 }).detail, 'Scroll down slowly');
  assert.equal(activityPresentation({ ...capturing, misses: 2 }).detail, 'Scroll slower');
  const stitching = activityPresentation(islandProcesses({ longCapture: { phase: 'stitching', height: 2400 } })[0]);
  assert.equal(stitching.title, 'Stitching…');
  assert.equal(stitching.busy, true);
  assert.equal(stitching.action, '');
});

test('a game adapter\'s numbers show on the game card and in the summary after it', () => {
  const stats = [{ label: 'Kills', value: '23' }, { label: 'Deaths', value: '11' }, { label: 'Aces', value: '1' }, { label: 'MVP', value: '4' }];
  const [game] = islandProcesses({ game: { title: 'CS2', elapsedSeconds: 600, position: 1, count: 1, waiting: 2, stats } });
  assert.equal(game.stats.length, 3);
  const card = activityPresentation(game).card;
  assert.deepEqual(card.lines, ['Kills 23 · Deaths 11 · Aces 1', '2 notifications are waiting']);
  const summary = gameSummaryEvent({ kind: 'game-summary', title: 'CS2', played: 4800, fps: 144, low1: 48, stats: stats.slice(0, 2) });
  assert.deepEqual(summary.stats, [{ label: 'Kills', value: '23' }, { label: 'Deaths', value: '11' }]);
  const lines = activityPresentation(Object.assign({}, summary, { stutters: 3, lagCause: 'cpu', lagName: '' })).card.lines;
  assert.equal(lines.length, 3);
  assert.equal(lines[0], 'Kills 23 · Deaths 11');
  assert.equal(gameSummaryEvent({ kind: 'game-summary', title: 'CS2', played: 4800 }).stats, undefined);
});
