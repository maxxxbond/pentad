// The size a window keeps while it is shown.
//
// A layer window that gets smaller is shown by the compositor for one frame with its old picture
// squeezed into the new size, so everything in it flattens for a frame. A window that only grows
// has no such frame: the room it once took stays (clear, and outside its input region) and the
// content moves inside it. `hold` is false while nothing of the window can be seen; then it may
// take any size, and the room kept so far is given back.

// The room a window that kept `kept` holds once it wants `wanted`: also the size to give it now.
export function keptSize(kept, wanted, hold) {
  const asked = Number.isFinite(wanted) ? Math.max(0, wanted) : 0;
  if (!hold) return asked;
  return Math.max(Number.isFinite(kept) ? kept : 0, asked);
}
