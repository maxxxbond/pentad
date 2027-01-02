import test from 'node:test';
import assert from 'node:assert/strict';
import { createNotificationController, parseNotificationArchive, groupNotifications, routeNotifications,
  notificationButtons, hasDefaultAction, formatNotificationTime, popupPolicy,
  notificationPopupFrame, notificationText, isNotice, offersOpen, heldSummary, passesDnd } from '../../quickshell/logic/notifications.mjs';

function harness({ captureCancelled = false, failFirstSchedule = false } = {}) {
  let wall = 1000, mono = 0, next = 1;
  const timers = new Map(), closed = [], actions = [], changes = [], summaries = [], cancelled = [];
  const scheduler = {
    wallNow: () => wall,
    monotonicNow: () => mono,
    schedule(delay, callback) {
      if (failFirstSchedule) { failFirstSchedule = false; throw new Error('fixture scheduler failure'); }
      const id = next++; timers.set(id, { at: mono + delay, callback });
      return () => {
        if (captureCancelled && timers.has(id)) cancelled.push(timers.get(id).callback);
        timers.delete(id);
      };
    },
  };
  const effects = { closed: (id, reason) => closed.push([id, reason]), action: (id, key) => actions.push([id, key]),
    reply: (id, text) => actions.push([id, 'reply', text]), changed: state => changes.push(state),
    summary: held => summaries.push(held) };
  const controller = createNotificationController('test-session', scheduler, effects);
  controller.setStatus('available');
  function advance(ms) {
    mono += ms; wall += ms;
    const due = Array.from(timers.entries()).filter(([, timer]) => timer.at <= mono);
    for (const [id, timer] of due) { timers.delete(id); timer.callback(); }
  }
  function notify(extra = {}) {
    return controller.notify(Object.assign({ app: 'Example', replacesId: 0, icon: '', title: 'Title', body: 'Body',
      actions: [], hints: {}, expireTimeout: -1, sender: ':1.42' }, extra));
  }
  function fireCancelled() {
    const callbacks = cancelled.splice(0);
    callbacks.forEach(callback => callback());
  }
  return { controller, advance, notify, closed, actions, changes, summaries, fireCancelled, pending: () => timers.size };
}

test('expanded notification stacks stay within the work area yet keep shadow room at desktop sizes', () => {
  const crowded = notificationPopupFrame(640, 360, 40, 3 * 140 + 2 * 8, 32);
  assert.equal(crowded.body, 296);
  assert.equal(crowded.y + crowded.top, 52);
  assert.equal(crowded.y + crowded.height, 360);
  assert.deepEqual(notificationPopupFrame(1280, 800, 40, 208, 32),
    { x: 856, y: 20, width: 424, height: 272, side: 32, top: 32, bottom: 32, body: 208,
      privacy: { x: 856, y: 0, width: 424, height: 292 } });
});

test('toast and outward-rounded privacy mask fit the same output, including fractional and 2x scaling', () => {
  for (const w of [0, 12, 144, 319.5, 320, 390, 424, 640, 1280]) {
    for (const h of [0, 32, 96, 360, 800]) for (const scale of [1, 1.25, 2]) {
      const f = notificationPopupFrame(w, h, 40, 436, 32, scale), p = f.privacy;
      assert.ok(f.width >= 0 && f.x >= 0 && f.x + f.width <= w);
      assert.ok(f.height >= 0 && f.y >= 0 && f.y + f.height <= h);
      assert.ok(p.x <= f.x * scale && p.x >= 0);
      assert.equal(p.x + p.width, Math.ceil(w * scale));
      assert.ok(p.height >= (f.y + f.height) * scale && p.height <= Math.ceil(h * scale));
    }
  }
  assert.equal(notificationPopupFrame(320, 360, 40, 112, 32, 2).width, 320);
});

test('replacement preserves archive key and swaps live actions without a duplicate record', () => {
  const { controller, notify } = harness();
  const id = notify({ title: 'First', actions: ['open', 'Open'] });
  const key = controller.read().history[0].key;
  assert.equal(notify({ replacesId: id, title: 'Updated', actions: ['new', 'New'] }), id);
  assert.equal(controller.read().history.length, 1);
  assert.equal(controller.read().history[0].key, key);
  assert.equal(controller.read().history[0].title, 'Updated');
  assert.equal(controller.invoke(key, 'open'), false);
  assert.equal(controller.invoke(key, 'new'), true);
});

test('an identical repeat replaces the earlier card and counts itself', () => {
  const { controller, notify, advance, closed } = harness();
  const first = notify({ title: 'Long build', body: 'Needs your input' });
  advance(30 * 1000);
  const second = notify({ title: 'Long build', body: 'Needs your input' });
  const history = controller.read().history;
  assert.equal(history.length, 1);
  assert.equal(history[0].wireId, second);
  assert.equal(history[0].repeat, 2);
  assert.equal(history[0].receivedAt, 31000);
  assert.deepEqual(controller.read().popups.map(record => record.wireId), [second]);
  assert.deepEqual(closed, [[first, 4]], 'the earlier copy closes natively');
  notify({ title: 'Long build', body: 'Needs your input' });
  assert.equal(controller.read().history[0].repeat, 3);
  assert.equal('repeat' in controller.archive().records[0], false, 'the count is not persisted');
});

test('different content, other actions or an old copy never merge', () => {
  const { controller, notify, advance } = harness();
  notify({ body: 'One' });
  notify({ body: 'Two' });
  notify({ body: 'Two', actions: ['open', 'Open'] });
  notify({ body: 'Two', app: 'Other' });
  assert.equal(controller.read().history.length, 4);
  advance(6 * 60 * 1000);
  notify({ body: 'One' });
  assert.equal(controller.read().history.length, 5);
  assert.ok(controller.read().history.every(record => record.repeat === 1));
});

test('popup policy follows the interface document and bounds its values', () => {
  assert.deepEqual(popupPolicy(undefined), { timeout: 7000, limit: 3, style: 'toast', stack: 'deck' });
  assert.deepEqual(popupPolicy({ notificationTimeout: 12, notificationPopups: 1, notificationStyle: 'line', notificationStack: 'list' }),
    { timeout: 12000, limit: 1, style: 'line', stack: 'list' });
  assert.deepEqual(popupPolicy({ notificationTimeout: 99, notificationPopups: 0 }), { timeout: 30000, limit: 1, style: 'toast', stack: 'deck' });
  assert.deepEqual(popupPolicy({ notificationTimeout: '5', notificationPopups: 2.5, notificationStyle: 'glass', notificationStack: 'pile' }),
    { timeout: 7000, limit: 3, style: 'toast', stack: 'deck' });
});

test('the popup policy sets the default duration and how many popups stay on screen', () => {
  const { controller, notify, advance } = harness();
  controller.setPopupPolicy({ timeout: 2000, limit: 1 });
  notify({ title: 'First' });
  notify({ title: 'Second' });
  assert.deepEqual(controller.read().popups.map(record => record.title), ['Second']);
  controller.setPresented(controller.read().popups[0].key, true);
  advance(1999);
  assert.equal(controller.read().popups.length, 1);
  advance(1);
  assert.equal(controller.read().popups.length, 0);
  notify({ title: 'Own timeout', expireTimeout: 500 });
  controller.setPresented(controller.read().popups[0].key, true);
  advance(500);
  assert.equal(controller.read().popups.length, 0);
});

test('mapped popup timeout pauses on hover and resumes with remaining time', () => {
  const { controller, notify, advance } = harness();
  notify({ expireTimeout: 1000 });
  const key = controller.read().history[0].key;
  controller.setPresented(key, true);
  advance(400);
  controller.setHovered(key, true);
  advance(5000);
  assert.equal(controller.read().history[0].wireId !== null, true);
  controller.setHovered(key, false);
  advance(599);
  assert.equal(controller.read().history[0].wireId !== null, true);
  advance(1);
  assert.equal(controller.read().history[0].wireId, null);
});

test('DND stores no popup backlog, marks clear groups, and maps center-visible records read', () => {
  const { controller, notify } = harness();
  notify();
  controller.setDnd(true);
  notify({ title: 'Suppressed' });
  assert.equal(controller.read().popups.length, 0);
  assert.equal(controller.read().history[0].wireId, null);
  controller.setCenterOpen('out-1', true);
  controller.setCenterPresented('out-1', true);
  assert.equal(controller.read().unread, 0);
  controller.clearGroup('example');
  assert.equal(controller.read().history.length, 0);
});

test('transient notifications are excluded and stale actions cannot invoke', () => {
  const { controller, notify, actions } = harness();
  notify({ hints: { transient: true }, title: 'Transient' });
  assert.equal(controller.read().history.length, 0);
  assert.equal(controller.read().popups.length, 1);
  const id = notify({ actions: ['go', 'Go'] });
  const key = controller.read().history[0].key;
  assert.equal(controller.invoke(key, 'go'), true);
  assert.deepEqual(actions, [[id, 'go']]);
  assert.equal(controller.invoke(key, 'go'), false);
});

test('dismissing a live center card removes its archive snapshot in one action', () => {
  const { controller, notify } = harness();
  notify();
  const key = controller.read().history[0].key;
  controller.dismiss(key);
  assert.equal(controller.read().history.length, 0);
});

test('archive validation rejects duplicate/oversized identity and drops live-only fields', () => {
  const { controller, notify } = harness();
  notify({ actions: ['a', 'A'] });
  const archive = controller.archive();
  assert.equal(archive.records[0].wireId, null);
  assert.equal(archive.records[0].sender, null);
  assert.deepEqual(archive.records[0].actions, []);
  assert.equal(parseNotificationArchive(archive).records.length, 1);
  assert.equal(parseNotificationArchive({ ...archive, records: [archive.records[0], archive.records[0]] }), null);
});

test('groups notifications and preserves valid popup output across focus changes', () => {
  const { controller, notify } = harness();
  notify({ hints: { 'desktop-entry': 'app.desktop' } });
  const record = controller.read().history[0];
  assert.equal(groupNotifications([record])[0].key, 'app.desktop');
  const previous = routeNotifications([record], [{ id: 'a', name: 'A' }, { id: 'b', name: 'B' }], 'b', new Map());
  assert.equal(previous.get(record.key), 'b');
  const retained = routeNotifications([record], [{ id: 'a', name: 'A' }, { id: 'b', name: 'B' }], 'a', previous);
  assert.equal(retained.get(record.key), 'b');
});

test('empty and already-read center openings do not republish or replace the history model', () => {
  const { controller, notify, changes } = harness();
  const initial = controller.read();
  const initialChanges = changes.length;
  controller.setCenterOpen('out-1', false);
  controller.setCenterPresented('out-1', false);
  controller.setCenterOpen('out-1', true);
  controller.setCenterPresented('out-1', true);
  assert.equal(controller.read(), initial, 'empty opening should not rebuild the notification model');
  assert.equal(changes.length, initialChanges);

  notify();
  const readState = controller.read();
  const count = changes.length;
  assert.equal(readState.history[0].read, true);
  controller.setCenterPresented('out-1', true);
  controller.setCenterOpen('out-1', false);
  controller.setCenterPresented('out-1', false);
  controller.setCenterOpen('out-1', true);
  controller.setCenterPresented('out-1', true);
  assert.equal(controller.read(), readState, 'warm reopening should reuse the complete read model');
  assert.equal(changes.length, count);
});

test('marking the center presented changes only unread records and publishes once', () => {
  const { controller, notify, changes } = harness();
  controller.setDnd(true);
  controller.setCenterOpen('out-1', true);
  controller.setCenterPresented('out-1', true);
  notify({ title: 'Already read' });
  const readRecord = controller.read().history[0];
  controller.setCenterOpen('out-1', false);
  notify({ title: 'Unread' });
  const count = changes.length;
  controller.setCenterOpen('out-1', true);
  controller.setCenterPresented('out-1', true);
  assert.equal(changes.length, count + 1);
  assert.equal(controller.read().unread, 0);
  assert.equal(controller.read().history.find(record => record.key === readRecord.key), readRecord);
});

test('center opening still dismisses live popups and retains suppression until the final output closes', () => {
  const { controller, notify, closed } = harness();
  const critical = notify({ hints: { urgency: 2 } });
  const transient = notify({ hints: { transient: true } });
  controller.setCenterOpen('out-1', true);
  assert.equal(controller.read().popups.length, 0);
  assert.deepEqual(closed, [[critical, 4], [transient, 4]]);
  controller.setCenterPresented('out-1', true);
  controller.setCenterOpen('out-2', true);
  controller.setCenterPresented('out-2', true);
  controller.setCenterOpen('out-1', false);
  notify({ title: 'Second output still open' });
  assert.equal(controller.read().popups.length, 0);
  assert.equal(controller.read().history[0].read, true);
  controller.setCenterOpen('out-2', false);
  notify({ title: 'After closing' });
  assert.equal(controller.read().popups.length, 1);
  assert.equal(controller.read().unread, 1);
});

test('popup-only updates preserve the archived history identity', () => {
  const { controller, notify } = harness();
  controller.setDnd(true);
  notify();
  controller.setDnd(false);
  const history = controller.read().history;
  assert.equal(history.length, 1);
  notify({ hints: { transient: true } });
  assert.equal(controller.read().history, history);
});

test('interactive popups leave the stack on timeout but stay live for the center', () => {
  const { controller, notify, advance, closed } = harness();
  const id = notify({ expireTimeout: 1000, actions: ['open', 'Open'] });
  const plain = notify({ expireTimeout: 1000 });
  controller.read().history.forEach(record => controller.setPresented(record.key, true));
  advance(1000);
  assert.equal(controller.read().popups.length, 0);
  assert.deepEqual(closed, [[plain, 1]], 'only the plain popup expires natively');
  const record = controller.read().history.find(item => item.wireId === id);
  assert.ok(record, 'the interactive record keeps its wire id');
  assert.equal(controller.invoke(record.key, 'open'), true);
});

test('center and DND suppression keep interactive notifications actionable without a popup', () => {
  const { controller, notify, closed } = harness();
  controller.setCenterOpen('out-1', true);
  const id = notify({ actions: ['default', 'Open'] });
  assert.equal(controller.read().popups.length, 0);
  assert.equal(controller.read().history[0].wireId, id);
  assert.equal(hasDefaultAction(controller.read().history[0]), true);
  assert.deepEqual(notificationButtons(controller.read().history[0]), []);
  controller.setCenterOpen('out-1', false);
  controller.setDnd(true);
  const plain = notify({ title: 'Plain' });
  assert.deepEqual(closed, [[plain, 4]]);
  controller.dismiss(controller.read().history.find(item => item.wireId === id).key);
  assert.deepEqual(closed, [[plain, 4], [id, 2]]);
});

test('inline replies send trimmed text once and drop non-resident notifications', () => {
  const { controller, notify, actions } = harness();
  const id = notify({ reply: { placeholder: 'Message' } });
  const key = controller.read().history[0].key;
  assert.deepEqual(controller.read().history[0].reply, { placeholder: 'Message' });
  assert.equal(controller.reply(key, '   '), false);
  assert.equal(controller.reply(key, '  hello '), true);
  assert.deepEqual(actions, [[id, 'reply', 'hello']]);
  assert.equal(controller.read().history[0].reply, null);
  assert.equal(controller.reply(key, 'again'), false);
});

test('archives keep file images only and accept older archives without images', () => {
  const { controller, notify } = harness();
  notify({ image: 'file:///home/user/avatar.png' });
  notify({ image: 'image://qsimage/42' });
  const archive = controller.archive();
  assert.deepEqual(archive.records.map(record => record.image).sort(), ['', 'file:///home/user/avatar.png']);
  const legacy = archive.records.map(record => { const copy = { ...record }; delete copy.image; return copy; });
  assert.equal(parseNotificationArchive({ ...archive, records: legacy }).records[0].image, '');
  assert.equal(parseNotificationArchive({ ...archive, records: [{ ...archive.records[0], image: 7 }] }), null);
});

test('a title that only repeats the app name gives the lead to the body', () => {
  const text = (record) => notificationText(Object.assign({ app: 'Example', desktopEntry: '', title: '', body: '' }, record));
  assert.deepEqual(text({ title: 'Mom', body: 'Dinner at 7' }), { headline: 'Mom', detail: 'Dinner at 7' });
  assert.deepEqual(text({ title: 'example', body: 'Update ready' }), { headline: 'Update ready', detail: '' });
  assert.deepEqual(text({ app: 'Telegram Desktop', desktopEntry: 'org.telegram.desktop', title: 'Telegram', body: 'Anna\nSee you' }),
    { headline: 'Anna', detail: 'See you' });
  assert.deepEqual(text({ body: '  Worker is healthy  ' }), { headline: 'Worker is healthy', detail: '' });
  assert.deepEqual(text({ title: 'Example' }), { headline: 'Example', detail: '' });
  assert.deepEqual(text({}), { headline: 'Example', detail: '' });
});

test('relative times stay short and fall back to clock and dates', () => {
  const now = new Date(2026, 9, 19, 18, 0).getTime();
  const minute = 60 * 1000;
  assert.equal(formatNotificationTime(now - 20 * 1000, now), 'now');
  assert.equal(formatNotificationTime(now - 5 * minute, now), '5 min');
  assert.equal(formatNotificationTime(now - 130 * minute, now), '2 h');
  assert.equal(formatNotificationTime(new Date(2026, 9, 19, 9, 5).getTime(), now), '09:05');
  assert.equal(formatNotificationTime(new Date(2026, 9, 18, 9, 5).getTime(), now), 'Yesterday');
  assert.equal(formatNotificationTime(new Date(2026, 9, 1, 9, 5).getTime(), now, { date: () => '1 Oct' }), '1 Oct');
});

test('an app turned off never reaches the screen or the center', () => {
  const { controller, notify, closed } = harness();
  const id = notify({ app: 'Chatty', rule: 'off' });
  assert.equal(controller.read().history.length, 0);
  assert.equal(controller.read().popups.length, 0);
  assert.deepEqual(closed, [[id, 4]]);
});

test('a quiet app goes to the center without a popup, and the flag is not archived', () => {
  const { controller, notify } = harness();
  notify({ app: 'Mail', rule: 'quiet' });
  assert.equal(controller.read().history.length, 1);
  assert.equal(controller.read().popups.length, 0);
  assert.equal(controller.read().history[0].read, false, 'it still counts as unread');
  assert.equal('quiet' in controller.archive().records[0], false);
  notify({ app: 'Other', title: 'Shown' });
  assert.equal(controller.read().popups.length, 1);
});

test('automatic Do not disturb holds popups back but lets critical ones through', () => {
  const { controller, notify } = harness();
  const shown = notify({ title: 'Before' });
  controller.setPresented(controller.read().history[0].key, true);
  controller.setFocus(true, 'fullscreen');
  assert.equal(controller.read().focus, true);
  assert.equal(controller.read().focusReason, 'fullscreen');
  assert.equal(controller.read().dnd, false, 'the switch the user flips stays as it was');
  assert.equal(controller.read().popups.some(record => record.wireId === shown), false, 'a shown popup steps aside');
  notify({ title: 'During' });
  assert.equal(controller.read().popups.length, 0);
  notify({ title: 'Battery', hints: { urgency: 2 } });
  assert.deepEqual(controller.read().popups.map(record => record.title), ['Battery']);
  assert.equal(controller.archive().dnd, false, 'automatic mode is never saved');
  controller.setFocus(false);
  notify({ title: 'After' });
  assert.ok(controller.read().popups.some(record => record.title === 'After'));
});

test('a title-only notice becomes a capsule and a card without buttons offers Open', () => {
  const record = (extra) => Object.assign({ app: 'Example', desktopEntry: '', title: '', body: '', image: '', reply: null,
    urgency: 'normal', wireId: 7, actions: [] }, extra);
  assert.equal(isNotice(record({ title: 'Overnight mode on until 08:00' })), true);
  assert.equal(isNotice(record({ body: 'Update ready' })), true);
  assert.equal(isNotice(record({ title: 'Claude Code', body: 'Needs your input' })), false);
  assert.equal(isNotice(record({ title: 'Disk full', urgency: 'critical' })), false);
  assert.equal(isNotice(record({ title: 'Photo', image: '/tmp/a.png' })), false);
  assert.equal(isNotice(record({ title: 'Chat', reply: { placeholder: '' } })), false);
  assert.equal(isNotice(record({ title: 'Call', actions: [{ key: 'answer', label: 'Answer' }] })), false);
  // A default action alone is the card click, so it never turns a notice into a card.
  assert.equal(isNotice(record({ title: 'Saved', actions: [{ key: 'default', label: '' }] })), true);

  const asks = { title: 'Claude Code', body: 'Needs your input' };
  assert.equal(offersOpen(record({ ...asks, actions: [{ key: 'default', label: '' }] })), true);
  assert.equal(offersOpen(record({ ...asks, desktopEntry: 'kitty' })), true);
  assert.equal(offersOpen(record(asks)), false);
  assert.equal(offersOpen(record({ ...asks, desktopEntry: 'kitty', actions: [{ key: 'open', label: 'Show' }] })), false);
  assert.equal(offersOpen(record({ title: 'Overnight mode on', desktopEntry: 'pentad' })), false);
  // An archived record has lost its live actions, but its desktop entry can still be opened.
  assert.equal(offersOpen(record({ ...asks, wireId: null, actions: [{ key: 'default', label: '' }] })), false);
  assert.equal(offersOpen(record({ ...asks, wireId: null, desktopEntry: 'kitty' })), true);
});

test('markRead marks only the given records and leaves the rest unread', () => {
  const { controller, notify } = harness();
  notify({ title: 'Mom' });
  notify({ title: 'Oleh', body: 'Other' });
  const [first, second] = controller.read().history;
  controller.markRead([first.key, 'missing']);
  const state = controller.read();
  assert.equal(state.history.find(record => record.key === first.key).read, true);
  assert.equal(state.history.find(record => record.key === second.key).read, false);
  assert.equal(state.unread, 1);
  controller.markRead([first.key]);
  assert.equal(controller.read().unread, 1);
});

test('automatic Do not disturb reports what it held once it ends, and only that', () => {
  const { controller, notify, summaries } = harness();
  notify({ app: 'Before', title: 'Shown' });
  controller.setFocus(true, 'game');
  notify({ app: 'Telegram', title: 'One' });
  notify({ app: 'Telegram', title: 'Two' });
  notify({ app: 'Discord', title: 'Three' });
  notify({ app: 'Alarm', title: 'Urgent', hints: { urgency: 2 } });
  notify({ app: 'Muted', title: 'Quiet', rule: 'quiet' });
  notify({ app: 'Calls', title: 'Ring', rule: 'through' });
  assert.deepEqual(controller.read().history.filter(record => record.held).map(record => record.title).sort(), ['One', 'Three', 'Two']);
  assert.equal(summaries.length, 0);
  controller.setFocus(true, 'fullscreen');
  assert.equal(summaries.length, 0, 'a change of reason is not an end');
  controller.setFocus(false);
  assert.deepEqual(summaries, [{ reason: 'fullscreen', count: 3, apps: ['Telegram', 'Discord'], more: 0 }]);
  assert.equal(controller.read().history.some(record => record.held), false);
  controller.setFocus(true, 'game');
  controller.setFocus(false);
  assert.equal(summaries.length, 1, 'nothing held means no summary');
});

test('the held summary skips read records, the user switch and a turned-off setting', () => {
  const { controller, notify, summaries } = harness();
  controller.setFocus(true, 'game');
  notify({ app: 'Telegram', title: 'One' });
  controller.setCenterPresented('out', true);
  controller.setCenterPresented('out', false);
  controller.setFocus(false);
  assert.equal(summaries.length, 0, 'everything was read in the center');
  controller.setFocus(true, 'game');
  notify({ app: 'Telegram', title: 'Two' });
  controller.setDnd(true);
  controller.setFocus(false);
  assert.equal(summaries.length, 0, 'the user switch stays quiet');
  controller.setDnd(false);
  controller.setSummary(false);
  controller.setFocus(true, 'game');
  notify({ app: 'Telegram', title: 'Three' });
  controller.setFocus(false);
  assert.equal(summaries.length, 0);
});

test('heldSummary names three apps at most, busiest first, and counts the rest', () => {
  const records = ['A', 'B', 'B', 'C', 'D', 'E', 'C', 'B'].map((app, index) => ({ app, held: true, read: false, key: String(index) }));
  records.push({ app: 'Read', held: true, read: true }, { app: 'Shown', read: false });
  assert.deepEqual(heldSummary(records), { count: 8, apps: ['B', 'C', 'A'], more: 2 });
  assert.deepEqual(heldSummary(null), { count: 0, apps: [], more: 0 });
});

test('the summary card is one ephemeral popup that never enters the center', () => {
  const { controller, notify, advance, closed } = harness();
  controller.setFocus(true, 'game');
  assert.equal(controller.showSummary({ title: 'While you played', body: '2 notifications' }), '', 'no card while it holds');
  controller.setFocus(false);
  const key = controller.showSummary({ title: 'While you played', body: '2 notifications from Telegram' });
  assert.ok(key);
  const second = controller.showSummary({ title: 'While you played', body: '3 notifications from Telegram' });
  const popups = controller.read().popups.filter(record => record.summary);
  assert.equal(popups.length, 1, 'a new summary replaces the old one');
  assert.equal(popups[0].key, second);
  assert.equal(popups[0].body, '3 notifications from Telegram');
  assert.equal(controller.read().history.some(record => record.summary), false);
  controller.setPresented(second, true);
  advance(7000);
  assert.equal(controller.read().popups.some(record => record.summary), false, 'it times out like any popup');
  assert.ok(closed.length >= 2);
  controller.setDnd(true);
  assert.equal(controller.showSummary({ title: 'x', body: 'y' }), '');
  controller.setDnd(false);
  const third = controller.showSummary({ title: 'x', body: 'y' });
  controller.dismiss(third);
  assert.equal(controller.read().popups.length, 0);
  assert.equal(notify({ title: 'after' }) > 0, true);
});

test('only the ephemeral summary carries the bounded unread count for its inbox action', () => {
  const { controller, notify } = harness();
  notify({ title: 'Regular popup', summaryCount: 99 });
  const regular = controller.read().popups.find(record => !record.summary);
  assert.equal(regular.summaryCount, undefined);
  const key = controller.showSummary({ title: 'While you played', summaryCount: 5 });
  assert.equal(controller.read().popups.find(record => record.key === key).summaryCount, 5);
  assert.equal(controller.archive().records.some(record => record.key === key), false);
  const excessive = controller.showSummary({ title: 'While you played', summaryCount: 110 });
  assert.equal(controller.read().popups.find(record => record.key === excessive).summaryCount, 100);
  const missing = controller.showSummary({ title: 'While you played', summaryCount: '7' });
  assert.equal(controller.read().popups.find(record => record.key === missing).summaryCount, 0);
});

test('held marks never reach the saved archive', () => {
  const { controller, notify } = harness();
  controller.setFocus(true, 'game');
  notify({ app: 'Telegram', title: 'One' });
  assert.equal(controller.archive().records[0].held, undefined);
});

test('Do not disturb lets important and critical popups through, or nothing in its "all" mode', () => {
  const { controller, notify } = harness();
  controller.setDnd(true);
  notify({ title: 'Normal' });
  notify({ title: 'Important', rule: 'through' });
  notify({ title: 'Critical', hints: { urgency: 2 } });
  assert.deepEqual(controller.read().popups.map(record => record.title).sort(), ['Critical', 'Important']);
  controller.setDndMode('all');
  assert.equal(controller.read().popups.length, 0, 'turning to all clears what was shown');
  notify({ title: 'Later important', rule: 'through' });
  assert.equal(controller.read().popups.length, 0);
  assert.ok(controller.read().history.some(record => record.title === 'Later important'), 'it still reaches the center');
});

test('important and critical popups pass Do not disturb', () => {
  assert.equal(passesDnd({ through: true }), true);
  assert.equal(passesDnd({ urgency: 'low' }), false);
});

test('an important popup shown during Do not disturb still times out', () => {
  const { controller, notify, advance } = harness();
  controller.setDnd(true);
  notify({ title: 'Important', rule: 'through' });
  const key = controller.read().popups[0].key;
  controller.setPresented(key, true);
  advance(60000);
  assert.equal(controller.read().popups.length, 0, 'its timer ran');
});


test('a mode pauses the saved DND switch without persisting its overlay', () => {
  const { controller, notify } = harness();
  controller.setDnd(true);
  controller.setSavedDndPaused(true);
  assert.equal(controller.read().dnd, false);
  assert.equal(controller.archive().dnd, true);
  notify({ title: 'During an off mode' });
  assert.equal(controller.read().popups.length, 1);
  controller.setSavedDndPaused(false);
  assert.equal(controller.read().dnd, true);
  assert.equal(controller.read().popups.length, 0);
  controller.setSavedDndPaused(true);
  controller.restore({ schemaVersion: 1, dnd: true, records: [] });
  assert.equal(controller.read().dnd, false);
  controller.setDnd(false);
  controller.setSavedDndPaused(false);
  assert.equal(controller.archive().dnd, false);
});

 test('local action cards stay live without a native sender and never become stale archive buttons', () => {
  const {controller,notify,advance,actions}=harness();
  const local=notify({app:'Pentad',localKey:'selfcheck:key:screenshot-edit',actions:['fix','Choose shortcut'],expireTimeout:50});
  const key=controller.read().history.find(record=>record.wireId===local).key;
  const external=notify({app:'Pentad',actions:['fix','Choose shortcut'],hints:{localKey:'selfcheck:key:screenshot-edit'}});
  assert.notEqual(external,local);assert.equal(controller.read().history.length,2);
  controller.read().history.forEach(record=>controller.setPresented(record.key,true));
  advance(50);
  assert.equal(controller.read().history.find(record=>record.key===key).wireId,local);
  assert.deepEqual(controller.archive().records.map(record=>record.wireId),[null]);
  controller.setStatus('another-server');
  assert.equal(controller.read().history.find(record=>record.key===key).wireId,local);
  assert.equal(controller.invoke(key,'unregistered'),false);
  assert.equal(controller.invoke(key,'fix'),true);assert.deepEqual(actions,[[local,'fix']]);
  assert.ok(!controller.read().history.some(record=>record.key===key));
  assert.equal(controller.invoke(key,'fix'),false);
  const refreshed=notify({app:'Pentad',localKey:'selfcheck:key:screenshot-edit',actions:['fix','Choose shortcut'],rule:'quiet'});
  const newKey=controller.read().history.find(record=>record.wireId===refreshed).key;
  assert.equal(controller.read().popups.length,0);controller.dismiss(newKey);
  assert.equal(controller.invoke(newKey,'fix'),false);
});

test('a replaced persistent popup cannot inherit or be closed by the previous timeout', () => {
  const { controller, notify, advance, closed, fireCancelled, pending } = harness({ captureCancelled: true });
  const id = notify({ expireTimeout: 1000 });
  const key = controller.read().history[0].key;
  controller.setPresented(key, true);
  assert.equal(pending(), 1);
  notify({ replacesId: id, title: 'Persistent replacement', expireTimeout: 0 });
  fireCancelled();
  assert.equal(controller.read().popups[0].title, 'Persistent replacement');
  assert.equal(closed.length, 0);
  controller.setPresented(key, true);
  controller.setHovered(key, true);
  controller.setHovered(key, false);
  assert.equal(pending(), 0, 'no stale remaining duration');
  advance(5000);
  assert.equal(controller.read().popups[0].title, 'Persistent replacement');
  assert.equal(closed.length, 0);
});

test('hovered and replaced timers cannot retire a newly scheduled popup', () => {
  const { controller, notify, advance, closed, fireCancelled, pending } = harness({ captureCancelled: true });
  const id = notify({ expireTimeout: 1000 });
  const key = controller.read().history[0].key;
  controller.setPresented(key, true);
  advance(300);
  controller.setHovered(key, true);
  fireCancelled();
  assert.equal(controller.read().popups.length, 1);
  controller.setHovered(key, false);
  notify({ replacesId: id, title: 'New timeout', expireTimeout: 2000 });
  controller.setPresented(key, true);
  fireCancelled();
  assert.equal(pending(), 1);
  advance(1999);
  assert.equal(controller.read().popups.length, 1);
  advance(1);
  assert.equal(controller.read().popups.length, 0);
  assert.deepEqual(closed, [[id, 1]]);
});

test('retired or disconnected notifications and disposed controllers reject late callbacks', () => {
  const { controller, notify, closed, fireCancelled, pending } = harness({ captureCancelled: true });
  const a = notify({ title: 'Interactive', actions: ['open', 'Open'], expireTimeout: 1000 });
  const aKey = controller.read().history[0].key;
  controller.setPresented(aKey, true);
  controller.setDnd(true);
  assert.equal(controller.read().popups.length, 0);
  fireCancelled();
  assert.equal(controller.read().history.find(record => record.key === aKey).wireId, a, 'still live in center');
  controller.setDnd(false);
  const b = notify({ title: 'Sender lost', expireTimeout: 1000, sender: ':1.77' });
  const bKey = controller.read().history.find(record => record.wireId === b).key;
  controller.setPresented(bKey, true);
  controller.senderLost(':1.77');
  fireCancelled();
  assert.equal(controller.read().history.find(record => record.key === bKey).wireId, null);
  const c = notify({ title: 'Dispose', expireTimeout: 1000 });
  controller.setPresented(controller.read().history.find(record => record.wireId === c).key, true);
  controller.dispose();
  fireCancelled();
  assert.equal(pending(), 0);
  assert.ok(!closed.some(([id]) => id === a || id === b || id === c));
});

test('replacement timeout zero cancels the previous remaining duration without waiting for a late callback', () => {
  const { controller, notify, advance, pending } = harness();
  const id = notify({ expireTimeout: 1000 });
  const key = controller.read().history.find(record => record.wireId === id).key;
  controller.setPresented(key, true);
  advance(300);
  notify({ replacesId: id, title: 'Never expire', expireTimeout: 0 });
  controller.setPresented(key, true);
  assert.equal(pending(), 0);
  advance(5000);
  assert.equal(controller.read().popups[0].title, 'Never expire');
});

test('a failed schedule leaves no phantom timer and the popup can retry', () => {
  const { controller, notify, advance, closed, pending } = harness({ failFirstSchedule: true });
  const id = notify({ expireTimeout: 1000 });
  const key = controller.read().history.find(record => record.wireId === id).key;
  assert.throws(() => controller.setPresented(key, true), /fixture scheduler failure/);
  assert.equal(pending(), 0);
  controller.setPresented(key, true);
  assert.equal(pending(), 1);
  advance(1000);
  assert.deepEqual(closed, [[id, 1]]);
});
