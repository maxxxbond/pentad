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
