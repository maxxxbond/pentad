// The shelf at the pointer (services/PointerShelf.qml, shell/ShelfWindow.qml): a small card that
// collects what is dropped on it and hands all of it on in one drag. Qt-free.
//
// It opens on a key. The shell cannot see a drag that began in another app until the drag is over
// one of its own surfaces, so the card opens under the pointer and waits a moment ('probe'): a
// drag that enters makes it the drop target, otherwise it is the list of the Stash and clipboard.
// Something dropped turns it into the stack of what this shelf collected.

export const MODES = Object.freeze(['probe', 'target', 'stack', 'list']);
export const TABS = Object.freeze(['stash', 'clipboard']);
// How long the card waits for a drag before it becomes the list.
export const PROBE_MS = 140;
// A drop target the drag left closes by itself: nothing tells the shell that the drag ended elsewhere.
export const TARGET_IDLE_MS = 6000;
export const CARD_WIDTH = 344;
// The pointer rests this far inside the card's nearest corner.
export const GRIP = Object.freeze({ x: 28, y: 22 });
export const CLIPBOARD_ROWS = 6;

// Where the card goes for a pointer at (x, y) on a screen of `width` x `height`: it opens away
// from the nearest edges, so it always fits, with its corner under the pointer. `room` is the
// free rim the window keeps around the card for its shadow.
export function place(x, y, width, height, room) {
  const rim = Number.isFinite(room) && room > 0 ? room : 0;
  const w = Number.isFinite(width) && width > 0 ? width : 0, h = Number.isFinite(height) && height > 0 ? height : 0;
  const known = Number.isFinite(x) && Number.isFinite(y) && w > 0 && h > 0;
  const px = known ? Math.max(0, Math.min(w, x)) : w / 2, py = known ? Math.max(0, Math.min(h, y)) : h / 3;
  const right = px > w / 2, bottom = py > h / 2;
  const offset = (at, grip) => Math.max(0, Math.round(at - grip - rim));
  return {
    right, bottom,
    marginX: offset(right ? w - px : px, GRIP.x),
    marginY: offset(bottom ? h - py : py, GRIP.y),
  };
}

// The entries this shelf collected: those the Stash did not hold when the shelf opened, newest first.
export function collected(entries, baseline) {
  const before = new Set(Array.isArray(baseline) ? baseline : []);
  return (Array.isArray(entries) ? entries : []).filter(entry => entry && typeof entry.id === 'string' && !before.has(entry.id)).reverse();
}

// What dragging the stack out carries: each collected entry's file or address (`uriOf`), once each.
export function dragUris(entries, uriOf) {
  const uris = [];
  for (const entry of Array.isArray(entries) ? entries : []) {
    const uri = uriOf(entry);
    if (typeof uri === 'string' && uri !== '' && uris.indexOf(uri) < 0) uris.push(uri);
  }
  return uris;
}

// The mode after `event`: 'drag' (a drag entered), 'wait' (the probe ran out), 'kept' (something
// landed in the Stash), 'list' (the stack was clicked).
export function next(mode, event) {
  if (event === 'kept') return 'stack';
  if (event === 'drag') return mode === 'probe' ? 'target' : mode;
  if (event === 'wait') return mode === 'probe' ? 'list' : mode;
  if (event === 'list') return 'list';
  return MODES.includes(mode) ? mode : 'probe';
}
