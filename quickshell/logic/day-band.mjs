// Time-of-day ranges drawn as a band over the 24 hours (SettingsDayBand.qml). Times are the
// config's "HH:MM" strings; the band works in minutes after midnight.
export const DAY = 24 * 60;
export const STEP = 15;

export function parseTime(text, fallback = 0) {
  const match = /^(\d{1,2}):(\d{2})$/.exec(String(text ?? '').trim());
  if (!match) return fallback;
  const hours = Number(match[1]);
  const minutes = Number(match[2]);
  if (hours > 23 || minutes > 59) return fallback;
  return hours * 60 + minutes;
}

export function formatTime(minutes) {
  const value = ((Math.round(minutes) % DAY) + DAY) % DAY;
  const hours = Math.floor(value / 60);
  const rest = value % 60;
  return String(hours).padStart(2, '0') + ':' + String(rest).padStart(2, '0');
}

// Moves a time by `delta` minutes, wrapping round midnight, and lands on the step grid.
export function stepTime(minutes, delta, step = STEP) {
  const moved = Math.round((minutes + delta) / step) * step;
  return ((moved % DAY) + DAY) % DAY;
}

// The time under a point `fraction` (0..1) along the band, on the step grid.
export function timeAt(fraction, step = STEP) {
  const clamped = Math.min(1, Math.max(0, Number(fraction) || 0));
  return stepTime(clamped * DAY, 0, step);
}

// The filled parts of the band as [start, end] fractions. A range that crosses midnight
// (22:00 to 07:00) fills both ends; equal times fill nothing.
export function bandSegments(from, to) {
  if (from === to) return [];
  if (from < to) return [[from / DAY, to / DAY]];
  return [[0, to / DAY], [from / DAY, 1]].filter(([a, b]) => b > a);
}

// Length of the range in minutes, for the spoken description.
export function rangeLength(from, to) {
  return ((to - from) % DAY + DAY) % DAY;
}
