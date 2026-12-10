// Whether the screen or a window is really being shared, from Hyprland's screencast events.
//
// Hyprland posts "screencast>>1,TYPE" and "screencastv2>>1,TYPE,NAME" whenever a capture session
// copies a frame after being idle, and the same with 0 half a second after its last frame. A single
// still is a session too: the shell's own window previews (Spotlight, Alt+Tab, the overview) start
// and stop one each, which lit "Sharing screen" for a moment every time Spotlight opened. A share
// keeps copying frames, so a session counts only once it has run without a break for SETTLE_MS.
// Sessions are kept apart by TYPE and NAME, so a preview that ends does not end a real share.

export const SETTLE_MS = 1500;

function emptyState() {
  return { v2: false, sessions: {} };
}

function parse(name, data) {
  const text = String(data || '');
  const comma = text.indexOf(',');
  if (comma < 0) return null;
  const on = text.slice(0, comma);
  if (on !== '0' && on !== '1') return null;
  // v2 names may hold commas (window titles), so the key is everything after the state.
  const key = (name === 'screencastv2' ? 'v2:' : 'v1:') + text.slice(comma + 1);
  return { on: on === '1', key };
}

// The next state after a Hyprland event; other events give the same state back.
// Hyprland that posts v2 posts v1 beside it; once v2 is seen, v1 is ignored so nothing counts twice.
export function screencastEvent(state, name, data, now) {
  const current = state && state.sessions ? state : emptyState();
  if (name !== 'screencast' && name !== 'screencastv2') return current;
  if (name === 'screencast' && current.v2) return current;
  const event = parse(name, data);
  if (!event) return current;
  const sessions = {};
  for (const key of Object.keys(current.sessions)) {
    // The first v2 event drops what v1 counted.
    if (name === 'screencastv2' && !current.v2 && key.startsWith('v1:')) continue;
    sessions[key] = current.sessions[key];
  }
  const entry = sessions[event.key];
  if (event.on) {
    sessions[event.key] = entry ? { count: entry.count + 1, since: entry.since } : { count: 1, since: Number(now) || 0 };
  } else if (entry) {
    if (entry.count > 1) sessions[event.key] = { count: entry.count - 1, since: entry.since };
    else delete sessions[event.key];
  }
  return { v2: current.v2 || name === 'screencastv2', sessions };
}

// True while some session has run for SETTLE_MS or longer.
export function screencastSharing(state, now) {
  const sessions = state && state.sessions ? state.sessions : {};
  return Object.keys(sessions).some(key => (Number(now) || 0) - sessions[key].since >= SETTLE_MS);
}

// Milliseconds until the youngest unsettled session settles, or -1 when none waits.
export function screencastSettleIn(state, now) {
  const sessions = state && state.sessions ? state.sessions : {};
  let next = -1;
  for (const key of Object.keys(sessions)) {
    const left = SETTLE_MS - ((Number(now) || 0) - sessions[key].since);
    if (left > 0 && (next < 0 || left < next)) next = left;
  }
  return next;
}
