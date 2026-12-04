// Activities that widgets put in the Live Island through `services.island` (widget API v1).
//
// A widget hands the host a plain object; the host keeps only the fields below, cut to size, so a
// widget cannot break the island's layout or point it at files outside its own folder. The island
// shows the activity shown most recently; it ranks with a voice call, under a recording, a capture
// tool and screen sharing, and above a focus session (see logic/island-activities.mjs).

export const TONES = Object.freeze(['text', 'success', 'warning', 'error']);
export const BUTTONS = Object.freeze(['left', 'right']);
const TITLE_MAX = 64;
const DETAIL_MAX = 32;
// A bundled Material icon by its path under assets/icons/material/, without "-symbolic.svg".
const BUNDLED = /^[a-z0-9-]+(?:\/[a-z0-9-]+){0,2}$/;
// A widget's own SVG: "./name.svg" or "./folder/name.svg", the same path rules as `entry`.
const OWN = /^\.\/(?:[A-Za-z0-9_-][A-Za-z0-9._-]*\/)*[A-Za-z0-9_-][A-Za-z0-9._-]*\.svg$/;

const text = (value, max) => typeof value === 'string' ? value.replace(/\s+/g, ' ').trim().slice(0, max) : '';

// One icon field as { icon } (bundled) or { iconUrl } (inside the widget folder at `baseUrl`), or {}.
export function iconOf(value, baseUrl) {
  if (typeof value !== 'string' || value === '') return {};
  if (OWN.test(value) && !value.split('/').includes('..')) {
    return typeof baseUrl === 'string' && baseUrl !== '' ? { iconUrl: baseUrl + value.slice(2) } : {};
  }
  return BUNDLED.test(value) ? { icon: value } : {};
}

// The activity as the host keeps it, or null when it has no title.
//   { title, detail?, icon?, tone?, busy?, progress?, hoverIcon?, hoverTitle?, buttons? }
export function sanitizeActivity(input, baseUrl = '') {
  if (!input || typeof input !== 'object' || Array.isArray(input)) return null;
  const title = text(input.title, TITLE_MAX);
  if (!title) return null;
  const icon = iconOf(input.icon, baseUrl);
  const hover = iconOf(input.hoverIcon, baseUrl);
  const hoverTitle = text(input.hoverTitle, TITLE_MAX);
  const buttons = Array.isArray(input.buttons) ? BUTTONS.filter(button => input.buttons.includes(button)) : [];
  const activity = {
    title, detail: text(input.detail, DETAIL_MAX),
    tone: TONES.includes(input.tone) ? input.tone : 'text',
    icon: icon.icon || '', iconUrl: icon.iconUrl || '',
    busy: input.busy === true,
    progress: Number.isFinite(input.progress) ? Math.max(0, Math.min(1, input.progress)) : null,
    buttons,
  };
  // A hover state only says what a click does, so it needs a button to click.
  if (buttons.length > 0 && hoverTitle)
    Object.assign(activity, { hoverTitle, hoverIcon: hover.icon || '', hoverIconUrl: hover.iconUrl || '' });
  return activity;
}

// The island's pick among the widgets' activities: `entries` maps a key to { activity, order }.
export function currentActivity(entries) {
  let best = null;
  for (const key of Object.keys(entries || {})) {
    const entry = entries[key];
    if (!entry || !entry.activity) continue;
    if (!best || entry.order > best.order) best = { key, order: entry.order, activity: entry.activity };
  }
  return best ? Object.assign({ kind: 'extension', key: best.key }, best.activity) : null;
}

// Whether the island passes this mouse button to the widget.
export function accepts(activity, button) {
  return !!activity && activity.kind === 'extension' && Array.isArray(activity.buttons) && activity.buttons.includes(button);
}
