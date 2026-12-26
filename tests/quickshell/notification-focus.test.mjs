import test from 'node:test';
import assert from 'node:assert/strict';
import {
  levelOf, levelCounts, ruleOfLevel, levelOfRule,
  appKey, coversScreen, fullscreenOutputs, focusSettings, focusState, inWindow, isTime, keepSnooze, knownApps, nextScheduleChange, ruleFor,
  validRules, withRule, maxRules,
} from '../../quickshell/logic/notification-focus.mjs';

test('an app is keyed by its desktop entry, else by its name', () => {
  assert.equal(appKey({ desktopEntry: 'org.telegram.desktop', app: 'Telegram' }), 'org.telegram.desktop');
  assert.equal(appKey({ desktopEntry: 'Firefox', app: 'Firefox Web Browser' }), 'firefox');
  assert.equal(appKey({ desktopEntry: '', app: ' Thunderbird ' }), 'thunderbird');
  assert.equal(appKey(null), '');
});

test('rules hold only quiet and off, bounded in number and key length', () => {
  assert.equal(validRules({}), true);
  assert.equal(validRules({ firefox: 'quiet', discord: 'off' }), true);
  assert.equal(validRules({ firefox: 'show' }), false, 'show is the default and is not stored');
  assert.equal(validRules({ '': 'off' }), false);
  assert.equal(validRules({ ['x'.repeat(200)]: 'off' }), false);
  assert.equal(validRules([]), false);
  assert.equal(validRules(null), false);
  const many = Object.fromEntries(Array.from({ length: maxRules + 1 }, (_, i) => [`app${i}`, 'off']));
  assert.equal(validRules(many), false);
});

test('a rule applies to its app and changes without touching the others', () => {
  const rules = { discord: 'off' };
  assert.equal(ruleFor(rules, { desktopEntry: 'discord', app: 'Discord' }), 'off');
  assert.equal(ruleFor(rules, { app: 'Mail' }), 'show');
  assert.equal(ruleFor(undefined, { app: 'Mail' }), 'show');
  assert.deepEqual(withRule(rules, 'mail', 'quiet'), { discord: 'off', mail: 'quiet' });
  assert.deepEqual(withRule(rules, 'discord', 'show'), {});
  assert.deepEqual(rules, { discord: 'off' }, 'the input stays as it was');
});

test('the settings list shows seen apps and apps with a rule once each, by name', () => {
  const history = [
    { app: 'Telegram', desktopEntry: 'org.telegram.desktop', icon: 'telegram' },
    { app: 'Telegram', desktopEntry: 'org.telegram.desktop' },
    { app: 'backup', desktopEntry: '' },
  ];
  const rows = knownApps(history, { 'org.telegram.desktop': 'quiet', steam: 'off' });
  assert.deepEqual(rows.map(row => [row.name, row.rule]), [['backup', 'show'], ['steam', 'off'], ['Telegram', 'quiet']]);
});

test('focus settings default to fullscreen and screen sharing, with an evening schedule off', () => {
  assert.deepEqual(focusSettings({}), { fullscreen: true, screenShare: true, schedule: false, from: '22:00', to: '07:00', summary: true, dndMode: 'important' });
  assert.equal(focusSettings({ focusSummary: false }).summary, false);
  assert.deepEqual(focusSettings({ focusFullscreen: false, focusSchedule: true, focusFrom: '9:00', focusTo: '18:30' }),
    { fullscreen: false, screenShare: true, schedule: true, from: '22:00', to: '18:30', summary: true, dndMode: 'important' });
  assert.equal(focusSettings({ dndMode: 'all' }).dndMode, 'all');
  assert.equal(focusSettings({ dndMode: 'loud' }).dndMode, 'important');
  assert.equal(isTime('23:59'), true);
  assert.equal(isTime('24:00'), false);
  assert.equal(isTime('7:00'), false);
});

test('a schedule window runs overnight when it passes midnight', () => {
  const at = (h, m = 0) => h * 60 + m;
  assert.equal(inWindow(at(23), '22:00', '07:00'), true);
  assert.equal(inWindow(at(6, 59), '22:00', '07:00'), true);
  assert.equal(inWindow(at(7), '22:00', '07:00'), false);
  assert.equal(inWindow(at(12), '09:00', '17:00'), true);
  assert.equal(inWindow(at(17), '09:00', '17:00'), false);
  assert.equal(inWindow(at(3), '08:00', '08:00'), true, 'equal ends mean all day');
});

test('the schedule timer wakes at the next edge', () => {
  const date = new Date(2026, 0, 1, 21, 30, 15, 0);
  assert.equal(nextScheduleChange(date, '22:00', '07:00'), 30 * 60000 - 15000);
  const night = new Date(2026, 0, 1, 23, 0, 0, 0);
  assert.equal(nextScheduleChange(night, '22:00', '07:00'), 8 * 60 * 60000);
  assert.equal(nextScheduleChange(date, '08:00', '08:00'), null);
});

test('automatic Do not disturb names its reason, and a snooze lasts until that reason ends', () => {
  const settings = focusSettings({ focusSchedule: true });
  const night = 23 * 60, noon = 12 * 60;
  assert.deepEqual(focusState({ settings, minutes: noon }), { active: false, reason: '', reasons: [] });
  assert.equal(focusState({ settings, minutes: noon, fullscreen: true }).reason, 'fullscreen');
  assert.equal(focusState({ settings, minutes: noon, screenShare: true, fullscreen: true }).reason, 'screen-share');
  assert.equal(focusState({ settings, minutes: night }).reason, 'schedule');
  const snoozed = focusState({ settings, minutes: noon, fullscreen: true, snoozed: 'fullscreen' });
  assert.equal(snoozed.active, false);
  assert.equal(focusState({ settings, minutes: night, fullscreen: true, snoozed: 'fullscreen' }).reason, 'schedule');
  assert.equal(keepSnooze('fullscreen', ['fullscreen']), 'fullscreen');
  assert.equal(keepSnooze('fullscreen', []), '', 'leaving fullscreen ends the snooze');
  const off = focusSettings({ focusFullscreen: false, focusScreenShare: false });
  assert.equal(focusState({ settings: off, fullscreen: true, screenShare: true }).active, false);
});

test('a running focus session is an automatic reason that comes first and can be snoozed', () => {
  const settings = focusSettings({});
  assert.deepEqual(focusState({ settings, session: true }), { active: true, reason: 'focus-session', reasons: ['focus-session'] });
  assert.equal(focusState({ settings, session: true, fullscreen: true }).reason, 'focus-session');
  assert.equal(focusState({ settings, session: true, snoozed: 'focus-session' }).active, false);
  assert.equal(focusState({ settings }).active, false);
});

test('a maximised window is not fullscreen; only one that covers the screen is', () => {
  assert.equal(coversScreen({ fullscreen: 0 }), false);
  assert.equal(coversScreen({ fullscreen: 1 }), false);
  assert.equal(coversScreen({ fullscreen: 2 }), true);
  assert.equal(coversScreen({ fullscreen: 3 }), true);
  assert.equal(coversScreen({ fullscreen: true, fullscreenMode: 1 }), false);
  assert.equal(coversScreen({ fullscreen: true, fullscreenMode: 0 }), true);
  assert.equal(coversScreen({}), false);
  assert.equal(coversScreen(null), false);
});

test('only outputs showing a window that covers the screen count as fullscreen', () => {
  const game = {}; const desk = {}; const hidden = {};
  const monitors = [{ name: 'DP-1', workspace: game }, { name: 'HDMI-A-1', workspace: desk }, { name: 'eDP-1', workspace: null }];
  const windows = [
    { workspace: game, details: { fullscreen: 2 } },
    { workspace: desk, details: { fullscreen: 1 } },
    { workspace: hidden, details: { fullscreen: 2 } },
  ];
  assert.deepEqual(fullscreenOutputs(monitors, windows), ['DP-1']);
  assert.deepEqual(fullscreenOutputs(monitors, []), []);
  assert.deepEqual(fullscreenOutputs(null, windows), []);
  assert.deepEqual(fullscreenOutputs([{ name: 'DP-1', workspace: 3 }], [{ workspace: 3, details: { fullscreen: 3 } }]), ['DP-1']);
});

test('the four levels are the app rules, and the important list lifts a notification to Important', () => {
  const chat = { app: 'Telegram', desktopEntry: 'org.telegram.desktop', category: '' };
  assert.equal(levelOf({}, chat, true, null), 'normal');
  assert.equal(levelOf({ 'org.telegram.desktop': 'through' }, chat, true, null), 'important');
  assert.equal(levelOf({ 'org.telegram.desktop': 'quiet' }, chat, true, null), 'quiet');
  assert.equal(levelOf({ 'org.telegram.desktop': 'quiet' }, chat, true, { reason: 'person' }), 'important', 'a listed person wins over Quiet');
  assert.equal(levelOf({ 'org.telegram.desktop': 'off' }, chat, true, { reason: 'person' }), 'off', 'Off always wins');
  assert.equal(levelOf({}, Object.assign({}, chat, { category: 'call.incoming' }), true, null), 'important');
  assert.equal(levelOf({}, Object.assign({}, chat, { category: 'call.incoming' }), false, null), 'normal');
  assert.deepEqual(['important', 'normal', 'quiet', 'off'].map(ruleOfLevel), ['through', 'show', 'quiet', 'off']);
  assert.deepEqual(['through', 'show', 'quiet', 'off', 'bogus'].map(levelOfRule), ['important', 'normal', 'quiet', 'off', 'normal']);
  assert.deepEqual(levelCounts([{ rule: 'through' }, { rule: 'show' }, { rule: 'show' }, { rule: 'off' }]),
    { important: 1, normal: 2, quiet: 0, off: 1 });
});


test('a personal mode is a separate automatic reason and keeps other reasons intact', () => {
  const state = focusState({ mode: true, session: true });
  assert.equal(state.reason, 'mode');
  assert.deepEqual(state.reasons, ['mode', 'focus-session']);
  assert.equal(focusState({ mode: false, session: true }).reason, 'focus-session');
  assert.equal(focusState({ mode: true, snoozed: 'mode' }).active, false);
});
