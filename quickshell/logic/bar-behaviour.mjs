// How the bar behaves outside its content: auto-hide, and moving through it from the keyboard.
//
// Auto-hide (Settings → Bar → Hide automatically): the bar slides up out of sight and windows use
// the whole screen. It comes back while something needs it: the pointer at the top edge or on the
// bar, Super held, a menu of this screen open, a drag that reaches the edge, or keyboard focus.

// Every reason that keeps the bar on screen. `false` for any missing key.
export const reasons = Object.freeze(['pointer', 'edge', 'menu', 'superHeld', 'keyboard', 'drag']);

// The edge strip that brings a hidden bar back, in logical pixels. Two rather than one, so a
// fractional scale cannot round it away.
export const edgeStrip = 2;
// How long the bar stays after the last reason ends, so a pointer that leaves for a moment does not
// make it flicker.
export const hideDelay = 450;

// Whether the bar should be drawn. `autoHide` off: always (game mode hides it on its own).
export function shown(autoHide, state) {
  if (!autoHide) return true;
  const value = state || {};
  return reasons.some(name => value[name] === true);
}

// The space the bar reserves at the top of the screen: none while it hides itself, so windows take
// the full height and the bar slides over them.
export function reservedHeight(autoHide, barHeight, preview) {
  if (preview || autoHide) return 0;
  return barHeight;
}

// ---- keyboard ----

// Where focus goes on an arrow key, among `count` items in reading order: Left/Right step and wrap,
// Home/End jump. -1 when there is nothing to focus.
export function step(count, index, key) {
  if (!Number.isInteger(count) || count <= 0) return -1;
  const current = Number.isInteger(index) && index >= 0 && index < count ? index : -1;
  if (key === 'home') return 0;
  if (key === 'end') return count - 1;
  if (key === 'next') return current < 0 ? 0 : (current + 1) % count;
  if (key === 'previous') return current < 0 ? count - 1 : (current - 1 + count) % count;
  return current;
}

// The items of the bar in reading order: each `{ x, width }` in the bar's coordinates. Items narrower
// than a pixel or outside the bar are left out; equal x keeps the original order.
export function readingOrder(items, barWidth) {
  const list = (Array.isArray(items) ? items : [])
    .map((item, index) => ({ item, index }))
    .filter(entry => entry.item && Number.isFinite(entry.item.x) && Number.isFinite(entry.item.width)
      && entry.item.width >= 1 && entry.item.x + entry.item.width > 0
      && (!Number.isFinite(barWidth) || entry.item.x < barWidth));
  list.sort((a, b) => (a.item.x - b.item.x) || (a.index - b.index));
  return list.map(entry => entry.index);
}
