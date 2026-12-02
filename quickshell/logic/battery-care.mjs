// Battery care: low-battery warnings, a shorter screen-off delay on battery, and the charge limit that
// UPower offers (tools/pentad_battery.py). Qt-free.

// Each warning fires once per discharge, at the first reading at or below its charge.
export const LEVELS = Object.freeze([
  Object.freeze({ id: 'low', percent: 20, urgency: 'normal' }),
  Object.freeze({ id: 'critical', percent: 10, urgency: 'critical' }),
  Object.freeze({ id: 'empty', percent: 5, urgency: 'critical' }),
]);
export const SCREEN_OFF_CHOICES = Object.freeze(['same', '1', '2', '5', '10']);

function discharging(battery) {
  return !!battery && battery.state === 'discharging' && Number.isFinite(battery.percent);
}

// The deepest level the charge has reached, or '' above every level.
export function levelFor(percent) {
  let found = '';
  for (const level of LEVELS) if (Number.isFinite(percent) && percent <= level.percent) found = level.id;
  return found;
}

// What to do with a new reading, given the deepest level already warned about in this discharge.
// Plugging in (or any state but discharging) resets the warnings, so the next discharge warns again.
// Starting below a level warns once, at the deepest one, rather than three times in a row.
export function step(battery, warned) {
  if (!discharging(battery)) return { warned: '', warn: null };
  const level = levelFor(battery.percent);
  if (!level) return { warned: '', warn: null };
  const order = LEVELS.map(item => item.id);
  if (warned && order.indexOf(level) <= order.indexOf(warned)) return { warned, warn: null };
  return { warned: level, warn: LEVELS.find(item => item.id === level) };
}

// The notification for a warning; text() translates.
export function warningMessage(level, percent, text) {
  const t = typeof text === 'function' ? text : (source, args) => String(source).replace(/\{(\w+)\}/g, (m, k) => args && k in args ? args[k] : m);
  const charge = `${Math.round(percent)}%`;
  if (level === 'empty') {
    return { title: t('Battery almost empty'), body: t('{percent} left. Plug in now or save your work.', { percent: charge }), urgency: 'critical' };
  }
  if (level === 'critical') {
    return { title: t('Battery critically low'), body: t('{percent} left. Plug in soon.', { percent: charge }), urgency: 'critical' };
  }
  return { title: t('Battery low'), body: t('{percent} left.', { percent: charge }), urgency: 'normal' };
}

// interface.batteryScreenOff as seconds; 0 means the same delay as on AC (Pentad adds nothing).
export function screenOffSeconds(choice) {
  if (SCREEN_OFF_CHOICES.indexOf(choice) <= 0) return 0;
  return Number(choice) * 60;
}

// The helper's charge-limit reading. Without UPower 1.90 or a battery that supports thresholds the
// state is unsupported and the setting stays hidden.
export function parseLimit(reply) {
  if (!reply || reply.ok !== true || reply.supported !== true) {
    return { supported: false, enabled: false, start: 0, end: 0, reason: reply && typeof reply.reason === 'string' ? reply.reason : 'unsupported' };
  }
  const clamp = value => Number.isInteger(value) && value >= 0 && value <= 100 ? value : 0;
  return { supported: true, enabled: reply.enabled === true, start: clamp(reply.start), end: clamp(reply.end), reason: '' };
}

// The settings label for the limit: the end threshold UPower uses when one is known.
export function limitLabel(limit, text) {
  const t = typeof text === 'function' ? text : (source, args) => String(source).replace(/\{(\w+)\}/g, (m, k) => args && k in args ? args[k] : m);
  return limit && limit.end > 0 && limit.end < 100
    ? t('Stop charging at {percent}', { percent: `${limit.end}%` }) : t('Limit charging');
}

// Hyprland's display power dispatch, as logic/overnight.mjs uses it.
export const dpmsCommand = on => ['hyprctl', 'dispatch', `hl.dsp.dpms({ action = "${on ? 'enable' : 'disable'}" })`];
