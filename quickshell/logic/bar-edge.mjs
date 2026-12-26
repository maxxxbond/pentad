// The bar's place on the screen (Settings → Bar → Position): any of the four edges. All rectangles
// here are in the screen's own coordinates, so 0, 0 is its top left corner.
//
// The top bar draws its menus as part of itself (shell/BarWindow.qml). On the other edges a menu is a
// free card one gap away from the bar (shell/EdgeBarWindow.qml), and this file says where it stands.

export const edges = Object.freeze(['top', 'bottom', 'left', 'right']);
// A side bar is as wide as its widest built-in part (the workspace capsule, 36) with 4 px on each side.
export const sideThickness = 44;

export function barEdge(value) {
  return edges.includes(value) ? value : 'top';
}
export function isVertical(edge) {
  return edge === 'left' || edge === 'right';
}
export function thickness(edge, barHeight) {
  return isVertical(edge) ? sideThickness : barHeight;
}
// What `size` px of bar take from each side of the screen.
export function insets(edge, size) {
  const result = { top: 0, bottom: 0, left: 0, right: 0 };
  result[barEdge(edge)] = Math.max(0, Number(size) || 0);
  return result;
}
// Where the bar's window starts on its screen.
export function barOrigin(edge, size, screen) {
  return { x: edge === 'right' ? screen.width - size : 0, y: edge === 'bottom' ? screen.height - size : 0 };
}
// The screen without the bar.
export function workArea(edge, size, screen) {
  const cut = insets(edge, size);
  return { x: cut.left, y: cut.top,
    width: Math.max(0, screen.width - cut.left - cut.right),
    height: Math.max(0, screen.height - cut.top - cut.bottom) };
}

function clamp(value, min, max) {
  return Math.max(min, Math.min(Math.max(min, max), value));
}

// A menu that opens from a part of the bar: on the inner side of the bar, `gap` px away, centred on
// that part and kept `gap` px inside the screen.
export function cardBeside(edge, size, anchor, card, screen, gap) {
  const area = workArea(edge, size, screen);
  const width = Math.min(card.width, Math.max(1, area.width - 2 * gap));
  const height = Math.min(card.height, Math.max(1, area.height - 2 * gap));
  const right = area.x + area.width - gap - width, bottom = area.y + area.height - gap - height;
  const x = edge === 'left' ? area.x + gap : edge === 'right' ? right : anchor.x + anchor.width / 2 - width / 2;
  const y = edge === 'top' ? area.y + gap : edge === 'bottom' ? bottom : anchor.y + anchor.height / 2 - height / 2;
  return { x: Math.round(clamp(x, area.x + gap, right)), y: Math.round(clamp(y, area.y + gap, bottom)), width, height };
}

// The two side menus and the centre card, and the side they come from. Over a bottom bar the menus
// keep their own sides of the screen; beside a side bar all three stand next to the bar.
export function surfaceCard(name, edge, size, card, anchor, screen, gap) {
  if (name === 'activity') return Object.assign(cardBeside(edge, size, anchor, card, screen, gap), { from: edge });
  const from = isVertical(edge) ? edge : name === 'right' ? 'right' : 'left';
  const area = workArea(edge, size, screen);
  const width = Math.min(card.width, Math.max(1, area.width - 2 * gap));
  return { x: from === 'left' ? area.x + gap : area.x + area.width - gap - width, y: area.y + gap,
    width, height: Math.max(1, area.height - 2 * gap), from };
}

// The window that holds a card: the card with `room` px for its shadow, cut at the bar and at the
// screen's edges, so nothing is drawn over the bar while the card slides out from behind it.
export function cardWindow(card, edge, size, screen, room) {
  const area = workArea(edge, size, screen);
  const x = Math.max(area.x, card.x - room), y = Math.max(area.y, card.y - room);
  return { x, y, width: Math.min(area.x + area.width, card.x + card.width + room) - x,
    height: Math.min(area.y + area.height, card.y + card.height + room) - y };
}

// How far a card is from its place at `progress` (0 hidden, 1 open), along the side it comes from.
export function slideOffset(from, card, gap, progress) {
  const left = 1 - progress;
  const wide = (card.width + gap) * left, tall = (card.height + gap) * left;
  return { x: from === 'left' ? 0 - wide : from === 'right' ? wide : 0,
    y: from === 'top' ? 0 - tall : from === 'bottom' ? tall : 0 };
}

// Beside a side bar the two side menus take the same place, so opening one closes the other: the
// names of the menus on `output` that have to go, oldest first.
export function crowdedOut(edge, surfaces, output) {
  if (!isVertical(edge)) return [];
  const open = (surfaces || []).filter(item => item.output === output).map(item => item.name);
  return open.slice(0, -1);
}

// How much of each group of a side bar shows. The groups stand at the top, the middle and the bottom;
// the middle is centred on the screen while it fits there. `optional` groups (the telemetry and the
// tools) are left out, last first, when the bar is too short for everything.
export function planColumn(length, inset, gap, start, middle, end, optional) {
  const shown = (optional || []).map(size => size > 0);
  const extra = () => (optional || []).reduce((sum, size, index) => sum + (shown[index] ? size + gap : 0), 0);
  const fits = () => 2 * inset + start + end + middle + extra() + 2 * gap <= length;
  for (let index = shown.length - 1; index >= 0 && !fits(); index--) shown[index] = false;
  const size = middle + extra();
  const y = clamp((length - size) / 2, inset + start + gap, length - inset - end - gap - size);
  return { shown, y: Math.round(y) };
}
