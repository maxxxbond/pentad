import test from 'node:test';
import assert from 'node:assert/strict';
import {
  meetingService, meetingLink, nextMeeting, nextCheck, meetingWhen, meetingSpan, meetingMenu, meetingKey,
} from '../../quickshell/logic/meetings.mjs';

const at = (h, m) => new Date(2026, 11, 10, h, m).getTime();
const iso = (h, m) => new Date(2026, 11, 10, h, m).toISOString();
const event = (title, h, m, minutes = 30, extra = {}) =>
  ({ uid: title, title, start: iso(h, m), end: iso(h, m + minutes), allDay: false, ...extra });

test('meetingService knows the common meeting links and refuses home pages and other schemes', () => {
  assert.deepEqual(meetingService('https://meet.google.com/abc-defg-hij'), { url: 'https://meet.google.com/abc-defg-hij', service: 'Meet' });
  assert.equal(meetingService('https://us02web.zoom.us/j/123456789?pwd=x').service, 'Zoom');
  assert.equal(meetingService('https://teams.microsoft.com/l/meetup-join/19%3ameeting').service, 'Teams');
  assert.equal(meetingService('https://meet.jit.si/MyRoom').service, 'Jitsi');
  assert.equal(meetingService('https://jitsi.example.org/room').service, 'Jitsi');
  assert.equal(meetingService('https://whereby.com/team').service, 'Whereby');
  assert.equal(meetingService('https://acme.webex.com/meet/pat').service, 'Webex');
  assert.equal(meetingService('https://meet.google.com/abc-defg-hij.').url, 'https://meet.google.com/abc-defg-hij');
  assert.equal(meetingService('https://zoom.us/'), null);
  assert.equal(meetingService('https://teams.microsoft.com/'), null);
  assert.equal(meetingService('http://meet.google.com/abc-defg-hij'), null);
  assert.equal(meetingService('javascript:alert(1)'), null);
  assert.equal(meetingService('https://meet.google.com.evil.example/abc-defg-hij'), null);
  assert.equal(meetingService(42), null);
});

test('meetingLink reads the event links first, then the location and description', () => {
  assert.equal(meetingLink({ links: ['https://example.com/doc', 'https://meet.google.com/abc-defg-hij'] }).service, 'Meet');
  assert.equal(meetingLink({ location: 'Room 2, https://zoom.us/j/1' }).service, 'Zoom');
  assert.equal(meetingLink({ description: 'Join: <https://meet.jit.si/Daily>\nAgenda' }).url, 'https://meet.jit.si/Daily');
  assert.equal(meetingLink({ location: 'Room 2' }), null);
  assert.equal(meetingLink(null), null);
});

test('nextMeeting shows an event on the chip from fifteen to two minutes before it starts', () => {
  const events = [event('Standup', 10, 0)];
  assert.equal(nextMeeting(events, at(9, 44)), null);
  const soon = nextMeeting(events, at(9, 52));
  assert.equal(soon.phase, 'soon');
  assert.equal(soon.minutes, 8);
  assert.equal(soon.title, 'Standup');
  assert.equal(nextMeeting(events, at(9, 58) - 1).phase, 'soon');
});

test('two minutes before the start the meeting moves up to the island', () => {
  const events = [event('Standup', 10, 0)];
  const due = nextMeeting(events, at(9, 58));
  assert.equal(due.phase, 'live');
  assert.equal(due.minutes, 2);
  assert.equal(nextMeeting(events, at(9, 59) + 30000).minutes, 1);
  assert.equal(nextMeeting(events, at(10, 0)).minutes, 0);
});

test('after the start the meeting is live for ten minutes, or until it ends', () => {
  const events = [event('Standup', 10, 0, 30), event('Sync', 11, 0, 5)];
  assert.equal(nextMeeting(events, at(10, 0)).phase, 'live');
  assert.equal(nextMeeting(events, at(10, 9)).phase, 'live');
  assert.equal(nextMeeting(events, at(10, 10)), null);
  assert.equal(nextMeeting(events, at(11, 4)).title, 'Sync');
  assert.equal(nextMeeting(events, at(11, 5)), null);
});

test('all-day, broken and dismissed events never show; the earliest wins, then one with a link', () => {
  const allDay = { uid: 'h', title: 'Holiday', start: '2026-12-10', end: '2026-12-11', allDay: true };
  assert.equal(nextMeeting([allDay, { title: 'Broken', start: 'x', end: 'y', allDay: false }], at(9, 55)), null);
  const plain = event('Plain', 10, 0);
  const call = event('Call', 10, 0, 30, { location: 'https://meet.google.com/abc-defg-hij' });
  const later = event('Later', 10, 5);
  assert.equal(nextMeeting([later, plain, call], at(9, 55)).title, 'Call');
  assert.equal(nextMeeting([later, plain], at(9, 55)).title, 'Plain');
  assert.equal(nextMeeting([later, plain], at(9, 55), [meetingKey(plain)]).title, 'Later');
  assert.equal(nextMeeting([], at(9, 55)), null);
  assert.equal(nextMeeting(null, at(9, 55)), null);
});

test('nextCheck wakes at the next minute or when an event changes phase', () => {
  assert.equal(nextCheck([], at(9, 0) + 15000), 45000);
  assert.equal(nextCheck([event('A', 9, 15)], at(9, 0) - 10000), 10000);
  assert.equal(nextCheck([event('A', 9, 15)], at(9, 12) + 50000), 10000);
  assert.ok(nextCheck([event('A', 9, 15)], at(9, 0) - 500) >= 1000);
});

test('texts: the chip time, the caption span and the menu rows', () => {
  const soon = nextMeeting([event('Standup', 10, 0, 30, { location: 'Room 2 https://zoom.us/j/9' })], at(9, 52));
  assert.equal(meetingWhen(soon), '8 min');
  assert.equal(meetingWhen({ phase: 'live', minutes: 0 }), 'Now');
  assert.equal(meetingWhen({ phase: 'live', minutes: 2 }), '2 min');
  assert.equal(meetingWhen(null), '');
  assert.equal(meetingSpan(soon), '10:00 – 10:30');
  assert.equal(meetingSpan(soon, true), '10:00 AM – 10:30 AM');
  const rows = meetingMenu(soon);
  assert.deepEqual(rows.map(row => row.text), ['10:00 – 10:30', 'Join on {service}', 'Room 2', 'Open calendar', 'Hide until the next meeting']);
  assert.deepEqual(rows[1].args, { service: 'Zoom' });
  const offline = meetingMenu(nextMeeting([event('Lunch', 10, 0)], at(9, 52)));
  assert.deepEqual(offline.map(row => row.text), ['10:00 – 10:30', 'Open calendar', 'Hide until the next meeting']);
  assert.deepEqual(meetingMenu(null), []);
});
