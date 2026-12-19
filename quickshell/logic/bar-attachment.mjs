// The little join to an actual painted bar capsule, not to the full input/reservation strip.
// Coordinates are logical pixels in the caller's coordinate space. Keep this pure so both
// popovers and the bar's shared tooltip can use it without knowing each other's window type.
export const barNeck = Object.freeze({ width: 18, height: 2, shoulder: 4, inset: 6 });

export function plateAttachment(plate, trigger, radius, preferredWidth = barNeck.width) {
  if (!plate || !trigger ||
      ![plate.x, plate.y, plate.width, plate.height, trigger.x, trigger.width, radius, preferredWidth].every(Number.isFinite) ||
      Math.min(plate.width, plate.height, trigger.width, preferredWidth) <= 0) return null;
  const left = Math.max(plate.x, trigger.x), right = Math.min(plate.x + plate.width, trigger.x + trigger.width);
  if (right - left < 2) return null;
  const round = Math.max(0, Math.min(radius, plate.width / 2, plate.height / 2));
  // Leave the antialiased edge clear, especially when a trigger is next to a rounded end.
  // If the trigger is clipped by its owner, keep the join within the painted intersection.
  const pad = Math.min(1, (right - left - 2) / 2);
  const neckWidth = Math.min(preferredWidth, right - left - 2 * pad);
  const centerX = Math.max(left + pad + neckWidth / 2,
    Math.min(right - pad - neckWidth / 2, trigger.x + trigger.width / 2));
  const overhang = Math.max(0,
    plate.x + round - (centerX - neckWidth / 2),
    centerX + neckWidth / 2 - (plate.x + plate.width - round));
  // On a round end both edges of the join must touch painted pixels. A one-logical-pixel
  // overlap hides the shared seam even when the output scale puts it between device pixels.
  const foot = plate.y + plate.height - round + Math.sqrt(Math.max(0, round * round - overhang * overhang));
  const seamY = Math.floor(foot) - 1;
  // A neck on a rounded cap may begin higher, but the wider body stays below the plate.
  // This keeps the body away from neighbouring controls even on a narrow capsule.
  const neckHeight = barNeck.height + (Math.floor(plate.y + plate.height) - 1 - seamY);
  return { centerX, seamY, neckWidth, neckHeight };
}

export function fitBarNeck(attachment, left, width) {
  if (!attachment || ![attachment.centerX, attachment.neckWidth, left, width].every(Number.isFinite)) return null;
  const center = attachment.centerX - left;
  const fitted = Math.min(attachment.neckWidth, 2 * center, 2 * (width - center));
  // If the shared tooltip is gliding across the screen, don't pull a neck from a different
  // control. It returns as soon as the body reaches the correct anchor.
  return fitted < 2 ? null : { center, width: fitted, height: attachment.neckHeight ?? barNeck.height };
}
