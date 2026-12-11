// The next meeting from the user's calendars: which event the bar's chip shows, when, and how to join it.
// Pure rules; services/Calendars.qml supplies the events and the bar asks these functions every minute.

export const LEAD_MINUTES = 15;   // the chip appears this long before the start
export const ESCALATE_MINUTES = 2; // this long before the start the meeting moves from the chip to the island
export const LIVE_MINUTES = 10;   // after the start the meeting sits on the island this long, or until it ends

// Known meeting services by host, in the order they are tried. The path test keeps a plain link to a
// service's home page (zoom.us, teams.microsoft.com) from passing for a meeting.
const SERVICES = [
  { name: 'Meet', host: /^meet\.google\.com$/, path: /^\/[a-z]{3,}-[a-z]{3,}-[a-z]{3,}|^\/lookup\// },
  { name: 'Zoom', host: /(^|\.)zoom\.(us|com)$|(^|\.)zoomgov\.com$/, path: /^\/(j|my|w|s)\// },
  { name: 'Teams', host: /^teams\.(microsoft|live)\.com$/, path: /^\/(l\/meetup-join|meet)\// },
  { name: 'Jitsi', host: /^meet\.jit\.si$|(^|\.)jitsi\./, path: /^\/[^/?#]+/ },
  { name: 'Whereby', host: /(^|\.)whereby\.com$/, path: /^\/[^/?#]+/ },
  { name: 'Webex', host: /(^|\.)webex\.com$/, path: /^\/(meet|join|[^/]+\/j\.php)/ },
];

const URL_PATTERN = /https:\/\/[^\s<>"'()\]\[]+/gi;

function eventTime(value, allDay) {
  if (allDay) return NaN;
  const time = new Date(value).getTime();
  return Number.isFinite(time) ? time : NaN;
}

// The meeting link of one URL: { url, service } or null. Only https, so a calendar cannot hand the
// browser another scheme.
export function meetingService(url) {
  const text = typeof url === 'string' ? url.trim().replace(/[.,;:!?]+$/, '') : '';
  const match = /^https:\/\/([^/?#:]+)(:\d+)?([^\s]*)$/i.exec(text);
  if (!match) return null;
  const host = match[1].toLowerCase();
  const path = match[3] || '/';
  for (const service of SERVICES)
    if (service.host.test(host) && service.path.test(path)) return { url: text, service: service.name };
  return null;
}

// The first meeting link of an event: its own links (the calendar's URL and conference fields, read by
// the calendar helper), then any link written in the location or the description.
export function meetingLink(event) {
  if (!event || typeof event !== 'object') return null;
  const candidates = [];
  for (const link of Array.isArray(event.links) ? event.links : []) if (typeof link === 'string') candidates.push(link);
  for (const field of ['location', 'description'])
    if (typeof event[field] === 'string') candidates.push(...(event[field].match(URL_PATTERN) || []));
  for (const candidate of candidates) {
    const found = meetingService(candidate);
    if (found) return found;
  }
  return null;
}

// The meeting to show at `now` (ms): { phase: 'soon' | 'live', event, start, end, minutes, link } or
// null. 'soon' is the chip's time, from LEAD_MINUTES to ESCALATE_MINUTES before the start; 'live' is the
// island's, from ESCALATE_MINUTES before the start to LIVE_MINUTES after it, while the event lasts: the
// meeting moves up once it is about to need the user. `minutes` = whole minutes left before the start
// (at least 1), 0 once it has started. All-day events never count. Of
// several, the one starting first wins; at the same start one with a meeting link, then the title.
// `dismissed` holds keys (meetingKey) the user put away.
export function nextMeeting(events, now, dismissed) {
  const away = dismissed instanceof Set ? dismissed : new Set(Array.isArray(dismissed) ? dismissed : []);
  let best = null;
  for (const event of Array.isArray(events) ? events : []) {
    if (!event || event.allDay === true || typeof event.title !== 'string') continue;
    const start = eventTime(event.start, false);
    const end = eventTime(event.end, false);
    if (!Number.isFinite(start) || !Number.isFinite(end) || end <= start) continue;
    let phase = '';
    if (start - now > ESCALATE_MINUTES * 60000 && start - now <= LEAD_MINUTES * 60000) phase = 'soon';
    else if (start - now <= ESCALATE_MINUTES * 60000 && now < end && now - start < LIVE_MINUTES * 60000) phase = 'live';
    if (!phase) continue;
    const key = meetingKey(event);
    if (away.has(key)) continue;
    const link = meetingLink(event);
    const candidate = { phase, key, event, title: event.title.trim() || 'Untitled event', start, end, link,
      minutes: now < start ? Math.max(1, Math.ceil((start - now) / 60000)) : 0 };
    if (!best || start < best.start || (start === best.start && (!!link > !!best.link
      || (!!link === !!best.link && candidate.title < best.title)))) best = candidate;
  }
  return best;
}

export function meetingKey(event) {
  return (event && (event.uid || event.title) || '') + '@' + (event && event.start || '');
}

// When the chip has to look again: the next whole minute, or sooner when an event enters or leaves a
// phase. Returns milliseconds from `now`, at least one second.
export function nextCheck(events, now) {
  let next = 60000 - (now % 60000);
  for (const event of Array.isArray(events) ? events : []) {
    if (!event || event.allDay === true) continue;
    const start = eventTime(event.start, false);
    const end = eventTime(event.end, false);
    for (const moment of [start - LEAD_MINUTES * 60000, start - ESCALATE_MINUTES * 60000, start, start + LIVE_MINUTES * 60000, end])
      if (Number.isFinite(moment) && moment > now) next = Math.min(next, moment - now);
  }
  return Math.max(1000, next);
}

function translate(text) {
  return typeof text === 'function' ? text : (source, args) => String(source).replace(/\{(\w+)\}/g, (_, key) => (args && key in args ? args[key] : ''));
}

// The time left: "8 min" before the start, "Now" after it.
export function meetingWhen(meeting, text) {
  const t = translate(text);
  if (!meeting) return '';
  return meeting.minutes > 0 ? t('{count} min', { count: meeting.minutes }) : t('Now');
}

function clock(ms, hour12) {
  const date = new Date(ms);
  const minutes = String(date.getMinutes()).padStart(2, '0');
  if (!hour12) return String(date.getHours()).padStart(2, '0') + ':' + minutes;
  const hours = date.getHours() % 12 || 12;
  return hours + ':' + minutes + (date.getHours() < 12 ? ' AM' : ' PM');
}

// "10:00 – 10:30" for the chip's menu caption.
export function meetingSpan(meeting, hour12) {
  return meeting ? clock(meeting.start, hour12 === true) + ' – ' + clock(meeting.end, hour12 === true) : '';
}

// The chip's menu: a caption with the time, Join when there is a link, Open calendar, Hide.
export function meetingMenu(meeting, hour12) {
  if (!meeting) return [];
  const rows = [{ isSection: true, text: meetingSpan(meeting, hour12), translate: false }];
  if (meeting.link) rows.push({ text: 'Join on {service}', args: { service: meeting.link.service }, icon: 'join', action: { kind: 'join' } });
  // The place without its links: the link is what Join opens.
  const place = meeting.event && typeof meeting.event.location === 'string'
    ? meeting.event.location.replace(URL_PATTERN, '').replace(/[\s,;·-]+$/, '').replace(/^[\s,;·-]+/, '').trim() : '';
  if (place) rows.push({ text: place, translate: false, icon: 'place', enabled: false });
  rows.push({ text: 'Open calendar', icon: 'calendar', action: { kind: 'calendar' } });
  rows.push({ text: 'Hide until the next meeting', icon: 'hide', action: { kind: 'dismiss' } });
  return rows;
}
