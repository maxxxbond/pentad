// Intrinsic sizing must not read the width that the host derives from it.
export function naturalWidth(textWidth, slot, gap) {
  return Math.ceil(Math.max(0, textWidth)) + slot + (slot > 0 && textWidth > 0 ? gap : 0);
}

// Lay out one line of ink inside the control's padded content box. A menu keeps a
// common leading column. Elsewhere the slot and the elided label move as one.
export function actionLayout(available, textWidth, slot, gap, mirrored, startAligned) {
  const width = Math.max(0, available);
  const natural = Math.ceil(Math.max(0, textWidth));
  const spacing = slot > 0 && natural > 0 ? gap : 0;
  const labelWidth = Math.min(natural, Math.max(0, width - slot - spacing));
  const used = slot + (labelWidth > 0 ? spacing : 0) + labelWidth;
  // A tiny icon button can borrow from both padding edges equally.
  const start = startAligned && used <= width ? 0 : (width - used) / 2;
  const labelStart = start + used - labelWidth;
  return {
    slotX: mirrored ? width - start - slot : start,
    labelX: mirrored ? width - labelStart - labelWidth : labelStart,
    labelWidth,
  };
}

// Both a dragged tab and an animated choice can overshoot. Keep the marker
// between the two end caps even when the track resizes during travel.
export function segmentOffset(position, count, segmentWidth, mirrored) {
  const last = Math.max(0, count - 1);
  const bounded = Math.min(last, Math.max(0, position));
  return (mirrored ? last - bounded : bounded) * segmentWidth;
}

export function segmentContentWidth(option, textWidth, iconSize, iconGap, markSize, markGap) {
  const hasIcon = option.icon !== undefined && String(option.icon) !== "";
  if (hasIcon && option.iconOnly === true) return iconSize;
  const mark = option.marked === true ? markSize + (textWidth > 0 ? markGap : 0) : 0;
  return naturalWidth(textWidth + mark, hasIcon ? iconSize : 0, iconGap);
}

// Navigation tabs share geometry, but some destinations are cheap to activate on
// focus (Settings) and some preserve an explicit Enter/Space commit (Organizer).
// Return the focused index separately from activation so a controlled host can
// reject a route without optimistically changing the selected pill.
export function navigationTabAction(action, current, count, manual) {
  if (!["next", "previous", "first", "last", "commit"].includes(action) || (action === "commit" && !manual)) return null;
  if (count < 1) return { index: -1, activate: false };
  const index = Math.max(-1, Math.min(count - 1, current));
  const target = action === "next" ? index + 1 : action === "previous" ? index - 1
    : action === "first" ? 0 : action === "last" ? count - 1 : index;
  return { index: Math.max(0, Math.min(count - 1, target)), activate: !manual || action === "commit" };
}
