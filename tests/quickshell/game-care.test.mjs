import test from 'node:test';
import assert from 'node:assert/strict';
import {
  AWAY_VOLUME, BREAK_RESETS_MS, addStretch, advanceClock, backgroundGames, careSettings, familyOf, gameStreams,
  idleClock, missedSummary, nightOf, parseDownloads, playReminder, quietPlan, restoreCommands, signalCommand,
  stayOnReason, validCareChoices, waitsForRound, heldReminder, ROUNDS_KNOWN_MS, ROUND_WAIT_MS,
} from '../../quickshell/logic/game-care.mjs';
import { parseDocument } from '../../quickshell/logic/config.mjs';
import {
  activityPresentation, gamePlayedEvent, gameWeekEvent, SUMMARY_MS, gameReminderEvent, islandActivity, opensNotifications, transientMs, REMINDER_MS,
} from '../../quickshell/logic/island-activities.mjs';

const minute = 60 * 1000;

test('play time reminders default to two hours, late hour off, and reject other values', () => {
  assert.deepEqual(careSettings({}), { breakAfter: 120, lateAt: 'off' });
  assert.deepEqual(careSettings({ gameBreakAfter: 0, gameLateAt: '23:00' }), { breakAfter: 0, lateAt: '23:00' });
  assert.deepEqual(careSettings({ gameBreakAfter: 7, gameLateAt: '3am' }), { breakAfter: 120, lateAt: 'off' });
  assert.equal(validCareChoices({ gameBreakAfter: 90, gameLateAt: '00:00' }), true);
  assert.equal(validCareChoices({ gameBreakAfter: 45, gameLateAt: 'off' }), false);
  const parsed = parseDocument('interface', '{}');
  assert.equal(parsed.ok, true);
  assert.equal(parsed.value.gameBreakAfter, 120);
  assert.equal(parsed.value.gameLateAt, 'off');
  assert.equal(parsed.value.gameAwayQuiet, true);
  assert.equal(parsed.value.gameAwayPause, false, 'freezing a game is a choice, not a default');
  assert.equal(parseDocument('interface', '{"gameLateAt":"02:00"}').ok, false);
  assert.equal(parseDocument('interface', '{"gameStayOn":"yes"}').ok, false);
});

test('every open game but the focused window waits in the background', () => {
  const games = [{ address: '0xa' }, { address: '0xb' }, null, { title: 'no address' }];
  assert.deepEqual(backgroundGames(games, '0xa'), ['0xb']);
  assert.deepEqual(backgroundGames(games, '0xc'), ['0xa', '0xb']);
  assert.deepEqual(backgroundGames(null, '0xa'), []);
});

const ps = ['  100     1', '  200   100', '  300   200', '  400     1', ' 500 300'].join('\n');
const pactl = JSON.stringify([
  { index: 41, properties: { 'application.process.id': '300' }, volume: { 'front-left': { value: 65536 }, 'front-right': { value: 32768 } } },
  { index: 42, properties: { 'application.process.id': '400' }, volume: { mono: { value: 65536 } } },
  { index: 43, properties: { 'application.process.id': '200' }, volume: {} },
  { index: -1, properties: { 'application.process.id': '200' }, volume: { mono: { value: 1 } } },
]);

test('the game\'s sound streams are those of its process and every process it started', () => {
  assert.deepEqual(familyOf(200, ps), ['200', '300', '500']);
  assert.deepEqual(familyOf(1, ps), [], 'never the whole system');
  assert.deepEqual(familyOf('x', ps), []);
  assert.deepEqual(gameStreams(pactl + '\n--\n' + ps, 200), [{ id: 41, volumes: [65536, 32768] }]);
  assert.deepEqual(gameStreams(pactl + '\n--\n' + ps, 400), [{ id: 42, volumes: [65536] }]);
  assert.deepEqual(gameStreams('not json\n--\n' + ps, 200), [], 'an old pactl without JSON changes nothing');
  assert.deepEqual(gameStreams(pactl + '\n--\n' + ps, 0), []);
});

test('a game in the background drops to a fifth and comes back as it was, unless the person changed it', () => {
  const plan = quietPlan([{ id: 41, volumes: [65536, 32768] }]);
  assert.equal(AWAY_VOLUME, 0.2);
  assert.deepEqual(plan.commands, [['pactl', 'set-sink-input-volume', '41', '13107', '6554']]);
  assert.deepEqual(plan.saved, [{ id: 41, volumes: [65536, 32768], set: [13107, 6554] }]);
  assert.deepEqual(restoreCommands(plan.saved, [{ id: 41, volumes: [13107, 6554] }]),
    [['pactl', 'set-sink-input-volume', '41', '65536', '32768']]);
  assert.deepEqual(restoreCommands(plan.saved, [{ id: 41, volumes: [40000, 40000] }]), [], 'the person set it meanwhile');
  assert.deepEqual(restoreCommands(plan.saved, []), [], 'the stream is gone');
  assert.deepEqual(restoreCommands(plan.saved, null), [['pactl', 'set-sink-input-volume', '41', '65536', '32768']],
    'without a fresh reading (the shell quits) everything goes back');
  assert.deepEqual(quietPlan(null), { commands: [], saved: [] });
});

test('freezing signals only a real process', () => {
  assert.deepEqual(signalCommand(4242, true), ['kill', '-STOP', '4242']);
  assert.deepEqual(signalCommand('4242', false), ['kill', '-CONT', '4242']);
  assert.deepEqual(signalCommand(1, true), []);
  assert.deepEqual(signalCommand(-5, true), []);
  assert.deepEqual(signalCommand('x', false), []);
});

test('only notifications that came while the game had the screen count as missed', () => {
  let stretches = addStretch([], true, 100);
  assert.deepEqual(stretches, [[100, 0]]);
  assert.equal(addStretch(stretches, true, 150), stretches, 'nothing changed, same list');
  stretches = addStretch(stretches, false, 200);
  stretches = addStretch(stretches, true, 300);
  stretches = addStretch(stretches, false, 400);
  assert.deepEqual(stretches, [[100, 200], [300, 400]]);
  const history = [
    { app: 'Discord', receivedAt: 120 }, { app: 'Steam', receivedAt: 250 }, { app: 'Mail', receivedAt: 310 },
    { app: 'Discord', receivedAt: 390 }, { app: 'Chat', receivedAt: 395 }, { app: 'Late', receivedAt: 400 }, { app: 'Odd' },
  ];
  assert.deepEqual(missedSummary(history, stretches), { count: 4, apps: ['Chat', 'Discord', 'Mail'] });
  assert.equal(missedSummary(history, []), null);
  assert.equal(missedSummary([], stretches), null);
  assert.deepEqual(missedSummary(history, [[300, 0]]), { count: 4, apps: ['Late', 'Chat', 'Discord'] }, 'an open stretch runs on');
});

test('the play clock counts a stretch of play and a ten-minute pause starts a new one', () => {
  let clock = advanceClock(idleClock(), true, 1000);
  assert.equal(clock.since, 1000);
  clock = advanceClock(clock, false, 5 * minute);
  assert.equal(clock.since, 1000, 'a short look elsewhere keeps the stretch');
  clock = advanceClock(clock, true, 6 * minute);
  assert.equal(clock.since, 1000);
  const paused = advanceClock(clock, false, 6 * minute + BREAK_RESETS_MS);
  assert.equal(paused.since, 0, 'a real break');
  assert.equal(advanceClock(clock, true, 6 * minute + BREAK_RESETS_MS + 1).since, 6 * minute + BREAK_RESETS_MS + 1);
});

test('the break reminder comes after the chosen time and after each further stretch, once each', () => {
  const settings = { breakAfter: 60, lateAt: 'off' };
  const local = { minutes: 600, night: 'd' };
  const T = 1000;
  // Plays minute by minute, as the service ticks, and collects the reminders.
  const play = (clock, from, to) => {
    const seen = [];
    for (let at = from; at <= to; at += minute) {
      const due = playReminder(advanceClock(clock, true, T + at), settings, T + at, local);
      clock = due.clock;
      if (due.reminder) seen.push([at / minute, due.reminder]);
    }
    return { clock, seen };
  };
  let run = play(idleClock(), 0, 59 * minute);
  assert.deepEqual(run.seen, []);
  run = play(run.clock, 60 * minute, 119 * minute);
  assert.deepEqual(run.seen, [[60, { kind: 'break', played: 3600 }]], 'once');
  run = play(run.clock, 120 * minute, 125 * minute);
  assert.deepEqual(run.seen.map(([at, reminder]) => [at, reminder.kind]), [[120, 'break']], 'again after the next hour');
  assert.equal(playReminder(run.clock, { breakAfter: 0, lateAt: 'off' }, T + 125 * minute, local).reminder, null);
  const away = advanceClock(run.clock, false, T + 126 * minute);
  assert.equal(playReminder(away, settings, T + 180 * minute, local).reminder, null, 'never while not playing');
});

test('the late reminder comes once a night, from the chosen hour until five in the morning', () => {
  const settings = { breakAfter: 0, lateAt: '23:00' };
  const clock = advanceClock(idleClock(), true, 1000);
  assert.equal(playReminder(clock, settings, 1000, { minutes: 22 * 60 + 59, night: 'a' }).reminder, null);
  const due = playReminder(clock, settings, 1000, { minutes: 23 * 60 + 5, night: 'a' });
  assert.equal(due.reminder.kind, 'late');
  assert.equal(playReminder(due.clock, settings, 1000, { minutes: 60, night: 'a' }).reminder, null, 'once a night');
  assert.equal(playReminder(due.clock, settings, 1000, { minutes: 23 * 60 + 5, night: 'b' }).reminder.kind, 'late', 'the next night again');
  assert.equal(playReminder(clock, settings, 1000, { minutes: 6 * 60, night: 'a' }).reminder, null, 'morning is not late');
  assert.equal(playReminder(clock, { breakAfter: 0, lateAt: '00:00' }, 1000, { minutes: 30, night: 'a' }).reminder.kind, 'late');
  assert.equal(playReminder(clock, { breakAfter: 0, lateAt: '00:00' }, 1000, { minutes: 23 * 60, night: 'a' }).reminder, null);
  assert.equal(nightOf(new Date(2026, 11, 4, 2, 0)), '2026-12-03', 'two in the morning belongs to the evening before');
  assert.equal(nightOf(new Date(2026, 11, 4, 22, 0)), '2026-12-04');
});

test('Steam downloads keep the computer on; an open game comes first', () => {
  assert.deepEqual(parseDownloads('{"steam":true,"downloading":[{"appid":"620","title":"Portal 2"},{"appid":"x"}]}'),
    { steam: true, downloading: [{ appid: '620', title: 'Portal 2' }] });
  assert.deepEqual(parseDownloads('oops'), { steam: false, downloading: [] });
  assert.deepEqual(parseDownloads('[]'), { steam: false, downloading: [] });
  assert.equal(stayOnReason({ games: 1, downloading: 2 }), 'game');
  assert.equal(stayOnReason({ games: 0, downloading: 1 }), 'download');
  assert.equal(stayOnReason({}), '');
});

test('the island lists what waited during the game, reminds about play time and names the time played', () => {
  const missed = islandActivity({ missed: { count: 5, apps: ['Discord', 'Steam', 'Mail', 'Extra'], played: 4800 } });
  assert.deepEqual(missed, { kind: 'game-missed', count: 5, apps: ['Discord', 'Steam', 'Mail'], played: 4800 });
  assert.equal(opensNotifications(missed), true);
  let view = activityPresentation(missed);
  assert.equal(view.title, 'While you played');
  assert.equal(view.detail, '1 h 20 min · 5 notifications · Discord, Steam');
  assert.equal(activityPresentation(islandActivity({ missed: { count: 1, apps: [], played: 0 } })).detail, '1 notification');
  assert.equal(islandActivity({ missed: { count: 0, apps: [] } }), null);
  assert.equal(islandActivity({ game: { title: 'Ember Run' }, missed: { count: 2 } }).kind, 'game', 'a game still waiting comes first');
  assert.equal(islandActivity({ missed: { count: 2 }, timerVisible: true }).kind, 'game-missed');

  const waiting = activityPresentation(islandActivity({ game: { title: 'Ember Run', elapsedSeconds: 61, waiting: 3 } }));
  assert.equal(waiting.detail, '01:01 · 3 waiting');

  const reminder = gameReminderEvent('break', 7200);
  assert.equal(transientMs(reminder), REMINDER_MS);
  view = activityPresentation(islandActivity({ transient: Object.assign({ until: 10 }, reminder), now: 0 }));
  assert.equal(view.title, 'Time for a break?');
  assert.equal(view.detail, 'Playing for 2 h 00 min');
  assert.equal(activityPresentation(gameReminderEvent('late', 600)).title, 'It is getting late');
  assert.equal(gameReminderEvent('nap', 1), null);

  const played = gamePlayedEvent('Ember Run', 1500);
  assert.equal(activityPresentation(played).detail, 'Played 25 min');
  assert.equal(gamePlayedEvent('', 1), null);
});

test('a break reminder waits for the end of the round when the game reports rounds', () => {
  const now = 10_000_000;
  const breakDue = { kind: 'break', played: 7200 };
  assert.equal(waitsForRound(breakDue, 0, now), false);
  assert.equal(waitsForRound(breakDue, now - ROUNDS_KNOWN_MS - 1, now), false);
  assert.equal(waitsForRound(breakDue, now - 60_000, now), true);
  assert.equal(waitsForRound({ kind: 'late', played: 10 }, now - 60_000, now), false);
  const held = { reminder: breakDue, at: now };
  assert.equal(heldReminder(held, now - 60_000, now + 30_000), null);
  assert.deepEqual(heldReminder(held, now + 40_000, now + 40_000), { kind: 'break', played: 7240 });
  assert.deepEqual(heldReminder(held, now - 60_000, now + ROUND_WAIT_MS), { kind: 'break', played: 7200 + ROUND_WAIT_MS / 1000 });
  assert.equal(heldReminder(null, now, now), null);
});

test('the island offers last week and names friends who start a game', () => {
  const week = gameWeekEvent({ week: '2026-12-07', total: 14400, top: { title: 'Counter-Strike 2' }, captures: 3 });
  assert.equal(transientMs(week), SUMMARY_MS);
  let view = activityPresentation(week);
  assert.equal(view.title, 'Your week in games');
  assert.equal(view.detail, '4 h 00 min · Mostly Counter-Strike 2 · 3 captures');
  assert.equal(gameWeekEvent(null), null);
  view = activityPresentation({ kind: 'game-friends', names: ['Zed'], count: 1, game: 'Counter-Strike 2', id: '76561198000000003' });
  assert.equal(view.title, 'Zed is playing');
  assert.equal(view.detail, 'Counter-Strike 2');
  assert.equal(view.hoverTitle, 'Message');
  view = activityPresentation({ kind: 'game-friends', names: ['Zed', 'Ann', 'Bo'], count: 4, game: '', id: '' });
  assert.equal(view.title, 'Zed, Ann +2 are playing');
  assert.equal(view.detail, 'Different games');
});
