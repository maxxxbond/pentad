// The Board following a three-finger swipe (Settings → Input → Touchpad → Swipe up for the Board).
//
// On a Lua Hyprland configuration the gesture is registered with start, update and finish callbacks
// (logic/input-settings.mjs), and each one sends a `custom` event on Hyprland's event socket:
//   pentad-gesture,board,start
//   pentad-gesture,board,update,<dy>,<time ms>
//   pentad-gesture,board,finish,<cancelled>
// dy is the touchpad's raw vertical travel since the last update, down positive. The shell turns the
// travel into how far the Board is open (0 closed, 1 open) and, when the fingers lift, decides whether
// it opens or closes. Nothing here knows Qt.

export const EVENT_PREFIX = 'pentad-gesture,';
// Touchpad travel that takes the Board from closed to open: Hyprland's own workspace swipe distance.
export const SWIPE_DISTANCE = 300;
// A flick faster than this (touchpad units per millisecond) decides by its direction alone.
export const FLICK_SPEED = 0.8;

// { gesture, phase, dy, time, cancelled } from a `custom` event's data, or null when it is not ours.
export function parseEvent(data) {
  const text = String(data || '');
  if (!text.startsWith(EVENT_PREFIX)) return null;
  const parts = text.slice(EVENT_PREFIX.length).split(',');
  const gesture = parts[0];
  const phase = parts[1];
  if (!gesture || !['start', 'update', 'finish'].includes(phase)) return null;
  if (phase === 'update') {
    const dy = Number(parts[2]);
    const time = Number(parts[3]);
    if (!Number.isFinite(dy)) return null;
    return { gesture, phase, dy, time: Number.isFinite(time) ? time : 0 };
  }
  if (phase === 'finish') return { gesture, phase, cancelled: parts[2] === 'true' };
  return { gesture, phase };
}

// A new swipe: `open` says whether the Board was open when the fingers landed.
export function begin(open) {
  return { from: open ? 1 : 0, travel: 0, speed: 0, lastTime: 0 };
}

// The swipe after one update: travel adds up, speed is smoothed so one noisy frame does not flip a flick.
export function update(state, dy, time) {
  const elapsed = state.lastTime > 0 && time > state.lastTime ? time - state.lastTime : 0;
  const instant = elapsed > 0 ? dy / elapsed : state.speed;
  return { from: state.from, travel: state.travel + dy, speed: state.speed * 0.6 + instant * 0.4, lastTime: time || state.lastTime };
}

// How far the Board is open, 0..1: up opens, down closes.
export function progress(state) {
  return Math.max(0, Math.min(1, state.from - state.travel / SWIPE_DISTANCE));
}

// Whether the Board stays open when the fingers lift. A cancelled swipe goes back to where it began;
// a flick goes its own way (up opens, down closes); otherwise past the middle opens.
export function settlesOpen(state, cancelled) {
  if (cancelled) return state.from === 1;
  if (state.speed <= -FLICK_SPEED) return true;
  if (state.speed >= FLICK_SPEED) return false;
  return progress(state) >= 0.5;
}
