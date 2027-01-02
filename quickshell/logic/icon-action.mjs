// The appearance of an icon-only action is independent of its command semantics.
// Unknown author input falls back to the ordinary circular affordance.
export function presentation(value) {
  return value === "quiet" || value === "grouped" ? value : "circle";
}

// An SVG's optical adjustment is a small, bounded translation inside its own slot.
// Never let external author input move the artwork outside the hit target.
export function offset(x, y, width, height, glyph, limit) {
  const size = Number.isFinite(glyph) ? Math.max(0, glyph) : 0;
  const max = Number.isFinite(limit) ? Math.max(0, limit) : 0;
  const bound = (axis) => Number.isFinite(axis) ? Math.min(max, Math.max(0, (axis - size) / 2)) : 0;
  const clamp = (value, axis) => Number.isFinite(value) ? Math.max(-bound(axis), Math.min(bound(axis), value)) : 0;
  return { x: clamp(x, width), y: clamp(y, height) };
}
