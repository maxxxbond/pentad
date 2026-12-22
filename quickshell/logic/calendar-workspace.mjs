import { dayKey, parseDayKey, eventsForDay } from './organizer.mjs';

export const plusDays = (date, distance) => new Date(date.getFullYear(), date.getMonth(), date.getDate() + distance);
export function plusMonths(date, distance) {
  const end = new Date(date.getFullYear(), date.getMonth() + distance + 1, 0);
  return new Date(end.getFullYear(), end.getMonth(), Math.min(date.getDate(), end.getDate()));
}
export function weekDates(date, first = 1) {
  const start = plusDays(date, -((date.getDay() - first + 7) % 7));
  return Array.from({ length: 7 }, (_, index) => plusDays(start, index));
}
export function identity(event) {
  return event ? JSON.stringify([event.sourceId || '', event.localUid || event.uid || event.id || '',
    event.start, event.end, event.title]) : '';
}
export function dateOf(event, end = false) {
  if (!event) return null;
  const raw = end ? event.end : event.start;
  const date = event.allDay ? parseDayKey(raw) : new Date(raw);
  return date && Number.isFinite(date.getTime()) ? date : null;
}
export function filtered(events, hidden, text) {
  const query = String(text || '').trim().toLocaleLowerCase();
  return (events || []).filter(e => e && !hidden.includes(e.sourceId) && (!query
    || [e.title, e.note, e.location, e.description].some(s => typeof s === 'string' && s.toLocaleLowerCase().includes(query))));
}
export function sources(calendars, events, localLabel) {
  const list = [{ id: 'pentad-local', label: localLabel, color: '' }];
  for (const row of [...(calendars || []), ...(events || []).map(e => ({ id: e.sourceId, color: e.color }))]) {
    if (row && typeof row.id === 'string' && row.id && !list.some(s => s.id === row.id))
      list.push({ id: row.id, label: row.label || row.id, color: row.color || '' });
  }
  return list;
}
// Group an occurrence just once, including events that started before the first visible day.
export function agendaGroups(events, dates) {
  if (!dates.length) return [];
  const first = dayKey(dates[0]), last = dayKey(dates[dates.length - 1]);
  const buckets = new Map();
  for (const event of events) {
    const start = dateOf(event), end = dateOf(event, true);
    if (!start || !end || end <= start || end <= dates[0] || start >= plusDays(dates[dates.length - 1], 1)) continue;
    const key = dayKey(start) < first ? first : dayKey(start);
    if (key > last) continue;
    if (!buckets.has(key)) buckets.set(key, []);
    buckets.get(key).push(event);
  }
  return dates.map(date => ({ date, rows: (buckets.get(dayKey(date)) || []).sort((a, b) =>
    Number(b.allDay) - Number(a.allDay) || dateOf(a) - dateOf(b) || a.title.localeCompare(b.title)) })).filter(g => g.rows.length);
}
// Compute overlapping lanes in civil-clock space (not elapsed hours across a DST boundary).
// A very short meeting has a minimum hit area; include that area in collision detection.
export function positioned(events, day, minimumMinutes = 30, selected = null) {
  const from = plusDays(day, 0), to = plusDays(day, 1);
  const minutes = d => d.getHours() * 60 + d.getMinutes() + d.getSeconds() / 60;
  const spans = eventsForDay(events, day).filter(e => !e.allDay).map(event => {
    const start = dateOf(event), end = dateOf(event, true);
    const startMinute = Math.min(1440 - minimumMinutes, start <= from ? 0 : minutes(start));
    const endMinute = Math.min(1440, Math.max(startMinute + minimumMinutes, end >= to ? 1440 : minutes(end)));
    return { event, startMinute, endMinute, column: 0, columns: 1 };
  }).sort((a, b) => a.startMinute - b.startMinute || b.endMinute - a.endMinute);
  let group = [], ends = [], groupEnd = 0;
  function flush() {
    // When two events overlap, keep the selected one legible; the neighbour is still
    // clickable/focusable and can be inspected to swap the emphasis.
    const focused = ends.length === 2 && selected ? group.find(box => identity(box.event) === identity(selected)) : null;
    for (const box of group) {
      box.columns = ends.length;
      const first = focused ? (focused.column === 0 ? 0.72 : 0.28) : 0;
      box.fraction = focused ? (box.column === 0 ? first : 1 - first) : 1 / ends.length;
      box.offset = focused ? (box.column === 0 ? 0 : first) : box.column / ends.length;
    }
    group = []; ends = [];
  }
  for (const span of spans) {
    if (span.startMinute >= groupEnd) { flush(); groupEnd = 0; }
    let lane = ends.findIndex(end => end <= span.startMinute);
    if (lane < 0) lane = ends.length;
    ends[lane] = span.endMinute;
    span.column = lane;
    groupEnd = Math.max(groupEnd, span.endMinute);
    group.push(span);
  }
  flush();
  return spans;
}
const pad = n => String(n).padStart(2, '0');
export const clockText = date => pad(date.getHours()) + ':' + pad(date.getMinutes());
export function localTimestamp(key, time) {
  const day = parseDayKey(key);
  if (!day || !/^(?:[01]\d|2[0-3]):[0-5]\d$/.test(time)) return null;
  const [hours, minutes] = time.split(':').map(Number);
  const date = new Date(day.getFullYear(), day.getMonth(), day.getDate(), hours, minutes);
  return dayKey(date) === key && date.getHours() === hours && date.getMinutes() === minutes ? date : null;
}
// Display the final occupied date inclusively; the persisted all-day interval is exclusive.
// Keep timed instants on an unchanged field: an ambiguous 02:30 can refer to either side of DST.
export function draftFrom(day, record) {
  const start = dateOf(record) || day, end = dateOf(record, true) || day, allDay = !!(record && record.allDay);
  return { uid: record && record.uid || '', title: record && record.title || '', allDay,
    startDay: dayKey(start), endDay: dayKey(allDay ? plusDays(end, -1) : end),
    startTime: record && !allDay ? clockText(start) : '09:00', endTime: record && !allDay ? clockText(end) : '10:00',
    originalStart: record && !allDay ? record.start : '', originalEnd: record && !allDay ? record.end : '',
    repeat: record && record.repeat || 'none', reminderMinutes: record && record.reminderMinutes != null ? record.reminderMinutes : null,
    note: record && record.note || '' };
}
function asDate(key, time, original) {
  const prior = new Date(original);
  if (Number.isFinite(prior.getTime()) && dayKey(prior) === key && clockText(prior) === time) return prior;
  return localTimestamp(key, time);
}
export function inputFrom(draft) {
  const title = String(draft.title || '').trim(), allDay = !!draft.allDay;
  if (!title) return { error: 'title' };
  const start = allDay ? parseDayKey(draft.startDay) : asDate(draft.startDay, draft.startTime, draft.originalStart);
  let end = allDay ? parseDayKey(draft.endDay) : asDate(draft.endDay, draft.endTime, draft.originalEnd);
  if (!start || !end) return { error: 'date' };
  if (allDay) end = plusDays(end, 1);
  if (end <= start) return { error: 'order' };
  const value = { title, allDay, start: allDay ? dayKey(start) : start.toISOString(),
    end: allDay ? dayKey(end) : end.toISOString(), note: String(draft.note || '').trim(),
    repeat: draft.repeat || 'none', reminderMinutes: draft.reminderMinutes == null ? null : draft.reminderMinutes };
  if (draft.uid) value.uid = draft.uid;
  return { value };
}
