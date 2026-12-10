import test from 'node:test';
import assert from 'node:assert/strict';
import { containsWord, importance, importantDefaults, importantLight, importantQueue, importantSettings,
  isImportantApp, lightAllowed, markChoices, markImportant, sheetRows, sheetRowsFor, toneHue, toneOf, unmarkImportant, validImportant, withImportantApp } from '../../quickshell/logic/important.mjs';

const record = (overrides) => Object.assign({ key: 'k1', app: 'Telegram', desktopEntry: 'org.telegram.desktop',
  category: '', title: 'Mom', body: 'Call me', urgency: 'normal', receivedAt: 1000, read: false, repeat: 1 }, overrides);

test('whole words match across scripts and ignore case', () => {
  assert.equal(containsWord('prod is returning 502', 'prod'), true);
  assert.equal(containsWord('#prod alert', 'PROD'), true);
  assert.equal(containsWord('production deploy', 'prod'), false);
  assert.equal(containsWord('Мама пише', 'мама'), true);
  assert.equal(containsWord('Мамам пише', 'мама'), false);
  assert.equal(containsWord('ship it soon', 'ship it'), true);
  assert.equal(containsWord('anything', ''), false);
});

test('settings fill defaults and reject invalid documents', () => {
  assert.deepEqual(importantSettings({}), Object.assign({}, importantDefaults, { people: [], apps: [], words: [] }));
  assert.equal(validImportant(undefined), true);
  assert.equal(validImportant({ people: [{ name: 'Mom', tone: 2 }], apps: [{ key: 'slack', words: ['prod'] }], words: ['urgent'] }), true);
  assert.equal(validImportant({ people: [{ name: '', tone: 0 }] }), false);
  assert.equal(validImportant({ people: [{ name: 'Mom', tone: 9 }] }), false);
  assert.equal(validImportant({ calls: 'yes' }), false);
  assert.equal(validImportant([]), false);
  assert.deepEqual(importantSettings({ importantNotifications: { calls: 'yes' } }).calls, true);
});

test('a listed person, a call, a critical record, an app and a word are important; the rest is not', () => {
  const settings = importantSettings({ importantNotifications: {
    people: [{ name: 'Mom', tone: 3 }], apps: [{ key: 'slack', words: ['prod'] }, { key: 'signal' }], words: ['urgent'] } });
  assert.deepEqual(importance(record({}), settings), { reason: 'person', match: 'Mom', tone: 3 });
  assert.equal(importance(record({ title: 'Momo' }), settings), null);
  assert.equal(importance(record({ title: 'Oleh', category: 'call.incoming' }), settings).reason, 'call');
  assert.equal(importance(record({ title: 'Backup', urgency: 'critical' }), settings).reason, 'critical');
  assert.equal(importance(record({ title: '#deploy', app: 'Slack', desktopEntry: 'slack', body: 'prod is down' }), settings).reason, 'word');
  assert.equal(importance(record({ title: '#random', app: 'Slack', desktopEntry: 'slack', body: 'lunch?' }), settings), null);
  assert.equal(importance(record({ title: 'Anyone', app: 'Signal', desktopEntry: 'signal' }), settings).reason, 'app');
  assert.equal(importance(record({ title: 'Oleh', body: 'urgent: look' }), settings).match, 'urgent');
  const off = importantSettings({ importantNotifications: { calls: false, critical: false } });
  assert.equal(importance(record({ title: 'Oleh', category: 'call' }), off), null);
  assert.equal(importance(record({ title: 'Backup', urgency: 'critical' }), off), null);
});

test('the queue holds unread important records, one row per sender, newest first', () => {
  const settings = importantSettings({ importantNotifications: { people: [{ name: 'Mom', tone: -1 }, { name: 'Oleh', tone: 1 }] } });
  const history = [
    record({ key: 'a', receivedAt: 1 }),
    record({ key: 'b', receivedAt: 3 }),
    record({ key: 'c', title: 'Oleh', receivedAt: 2 }),
    record({ key: 'd', title: 'Oleh', receivedAt: 4, read: true }),
    record({ key: 'e', title: 'Shop', receivedAt: 5 }),
  ];
  const queue = importantQueue(history, settings);
  assert.deepEqual(queue.map(row => [row.key, row.count]), [['b', 2], ['c', 1]]);
  assert.deepEqual(queue[0].keys, ['b', 'a']);
  assert.equal(queue[0].tone, toneOf('Mom'));
  assert.deepEqual(importantLight(queue), { visible: true, count: 2, tone: toneOf('Mom'), critical: false });
  assert.deepEqual(importantLight([]), { visible: false, count: 0, tone: -1, critical: false });
});

test('sharing the screen hides names, text and colours; the sheet stops at its row limit', () => {
  const settings = importantSettings({ importantNotifications: { people: [{ name: 'Mom', tone: 2 }] } });
  const queue = importantQueue([record({})], settings);
  const hidden = sheetRowsFor(queue, { sharing: true, settings });
  assert.equal(hidden[0].hidden, true);
  assert.equal(hidden[0].title, '');
  assert.equal(hidden[0].body, '');
  assert.equal(hidden[0].tone, -1);
  const shown = sheetRowsFor(queue, { sharing: true, settings: Object.assign({}, settings, { hideWhileSharing: false }) });
  assert.equal(shown[0].title, 'Mom');
  const many = Array.from({ length: 9 }, (_, i) => ({ key: String(i), keys: [String(i)], title: 'x' + i, tone: 0 }));
  assert.equal(sheetRowsFor(many).length, sheetRows);
});

test('the light breaks through quiet time unless switched off', () => {
  assert.equal(lightAllowed(importantDefaults, true), true);
  assert.equal(lightAllowed(Object.assign({}, importantDefaults, { breakThrough: false }), true), false);
  assert.equal(lightAllowed(Object.assign({}, importantDefaults, { breakThrough: false }), false), true);
});

test('mark and unmark important add and remove the sender or the app', () => {
  const marked = markImportant(undefined, record({}));
  assert.deepEqual(marked.people, [{ name: 'Mom', tone: -1 }]);
  assert.deepEqual(markImportant(marked, record({})).people.length, 1);
  const byApp = markImportant({}, record({ title: 'Your build of pentad finished with 3 warnings', app: 'CI', desktopEntry: 'ci' }));
  assert.deepEqual(byApp.apps, [{ key: 'ci' }]);
  assert.equal(validImportant(marked) && validImportant(byApp), true);
  const settings = importantSettings({ importantNotifications: marked });
  assert.deepEqual(unmarkImportant(marked, record({}), settings).people, []);
  const appSettings = importantSettings({ importantNotifications: byApp });
  const appRecord = record({ title: 'Build done', app: 'CI', desktopEntry: 'ci' });
  assert.deepEqual(unmarkImportant(byApp, appRecord, appSettings).apps, []);
  assert.deepEqual(markImportant({}, record({}), 'app'), { apps: [{ key: 'org.telegram.desktop' }] });
  assert.deepEqual(markImportant({}, record({ title: 'Your build of pentad finished with 3 warnings' }), 'person'), {});
  assert.deepEqual(markChoices(record({})), [{ kind: 'person', name: 'Mom' },
    { kind: 'app', key: 'org.telegram.desktop', name: 'Telegram' }]);
  assert.deepEqual(markChoices(record({ title: 'Your build of pentad finished with 3 warnings' })).map(choice => choice.kind), ['app']);
});

test('tones turn from the accent around the wheel', () => {
  assert.equal(toneHue(0.25, -1), -1);
  assert.equal(toneHue(0.25, 0), 0.25);
  assert.equal(toneHue(0.75, 4), 0.25);
  assert.equal(toneHue(-1, 2), 0.25, 'a grey accent has no hue: the wheel starts at red');
});

test('an app goes on and off the important list from its menu, keeping its words', () => {
  const on = withImportantApp({ apps: [{ key: 'slack', words: ['deploy'] }] }, 'Org.Telegram.Desktop', true);
  assert.deepEqual(on.apps, [{ key: 'slack', words: ['deploy'] }, { key: 'org.telegram.desktop' }]);
  assert.equal(validImportant(on), true);
  assert.equal(isImportantApp(importantSettings({ importantNotifications: on }), 'org.telegram.desktop'), true);
  const again = withImportantApp(on, 'slack', true);
  assert.deepEqual(again.apps.find(app => app.key === 'slack'), { key: 'slack', words: ['deploy'] });
  const off = withImportantApp(on, 'slack', false);
  assert.deepEqual(off.apps, [{ key: 'org.telegram.desktop' }]);
  assert.equal(isImportantApp(importantSettings({ importantNotifications: off }), 'slack'), false);
  assert.deepEqual(withImportantApp(undefined, '', true), {});
});
