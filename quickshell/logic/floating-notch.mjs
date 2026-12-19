// The two fills of the centre card share one coordinate space, from the top of its source
// capsule to the free edge. A short frame clips the bottom, never the seam between bar and card.
import { notchGeometry } from './continuous-corners.mjs';

export function floatingNotchFrame({ width, shown, rise, wipe = -1, pad, capsule, gap, radius,
    sourceX, sourceWidth, rowX, rowWidth, tabX, tabWidth }) {
    const n = [width, shown, rise, wipe, pad, capsule, gap, radius, sourceX, sourceWidth, rowX, rowWidth, tabX, tabWidth];
    if (!n.every(Number.isFinite) || width <= 0 || capsule <= 2 * pad || sourceWidth <= 0
            || [shown, rise, pad, gap, radius, rowWidth, tabWidth].some(v => v < 0))
        return { width: 0, height: 0, outer: '', inner: '', outerHeight: 0, innerHeight: 0, innerTop: 0 };

    // Coordinates of the visible row and tab in the *inner* card. While the island widens,
    // a source cannot borrow room from the neighbouring capsule. At rest the tab stays
    // under the chosen row item, including one flush with either end.
    function span(start, size, left, right) {
        const x = Math.max(left, Math.min(right, start));
        return [x, Math.max(0, Math.min(right, start + size) - x)];
    }
    const w = width + 2 * pad;
    const sourceLeft = Math.max(-pad, Math.min(width + pad, sourceX));
    const sourceRight = Math.max(sourceLeft, Math.min(width + pad, sourceX + sourceWidth));
    const [capX, capWidth] = span(rowX - pad, rowWidth + 2 * pad, sourceLeft, sourceRight);
    const innerLeft = Math.min(width, Math.max(0, capX + pad));
    const innerRight = Math.max(innerLeft, Math.min(width, capX + capWidth - pad));
    const [headX, headWidth] = span(tabX, tabWidth, innerLeft, innerRight);
    const outerTop = rise + pad;
    const unrollingHead = wipe >= 0 && wipe < rise;
    const h = unrollingHead ? Math.max(0, wipe + pad)
        : outerTop + shown + Math.min(pad, shown);
    const tabHeight = capsule - 2 * pad;
    const innerGap = gap + 2 * pad;
    // notchGeometry needs a card below the join. Keep its continuous curve while the very
    // first lines of the card unroll, drawing only the measured height of the current frame.
    const outerHeight = Math.max(h, capsule + gap + 1);
    const innerHeight = Math.max(h - 2 * pad, tabHeight + innerGap + 1);
    return {
        width: w, height: h, outerHeight, innerHeight, innerTop: tabHeight + innerGap,
        outer: capWidth > 0 ? notchGeometry(w, outerHeight, radius + pad, capX + pad, capWidth, capsule, gap).path : '',
        inner: headWidth > 0 ? notchGeometry(width, innerHeight, radius, headX, headWidth, tabHeight, innerGap).path : '',
    };
}
