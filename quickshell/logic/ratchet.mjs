// One mechanical scale for the island's Focus and Timer. Settings presets remain independent.
export const PULL = Object.freeze({ min: 5, max: 90, step: 5, slack: 6 });
export const TOOTH_COUNT = PULL.max / PULL.step;
export const CLICK_SPACING_MS = 44;
export const MAX_PENDING_CLICKS = 2;

export function dialMinutes(value) {
  return Number.isInteger(value) && value >= PULL.min && value <= PULL.max && value % PULL.step === 0;
}
// Keep the full tap tolerance on roomy dials; on narrow ones the first tooth must be
// reachable at its own position. Half a tooth is the nearest-detent boundary at rest.
export function dragSlack(travel) {
  return Number.isFinite(travel) && travel > PULL.slack
    ? Math.min(PULL.slack, travel / (2 * TOOTH_COUNT))
    : PULL.slack;
}
export function toothFor(distance, travel) {
  if (!Number.isFinite(distance) || !Number.isFinite(travel) || travel <= PULL.slack || distance <= dragSlack(travel)) return 0;
  return Math.max(1, Math.min(TOOTH_COUNT, Math.round(distance / travel * TOOTH_COUNT)));
}
export function remainingShare(remaining, total) {
  if (!Number.isFinite(remaining) || remaining < 0) return 0;
  // A long clock timer (>90 min) must begin rewinding immediately. A short one, including
  // a 30-second timer, must keep moving all the way down to zero, not stop at five minutes.
  return Math.min(1, remaining / Math.max(PULL.max * 60, Number.isFinite(total) ? total : 0));
}
export function keyboardMinutes(value, direction) {
  const base = Number.isFinite(value) ? value : 25;
  const step = direction < 0 ? Math.ceil(base / PULL.step) - 1 : Math.floor(base / PULL.step) + 1;
  return Math.max(PULL.min, Math.min(PULL.max, step * PULL.step));
}
