// Geometry only: no focus, selection, hover, eligibility or activation state.
// Width is the available row (after the list's fixed scrollbar lane), in dp.
export function rowGeometry(width, tailWidth, { inset = 8, lead = 32, gap = 8, rtl = false } = {}) {
    const w = Math.max(0, width);
    const tail = Math.max(0, Math.min(tailWidth, w - 2 * inset));
    const textStart = inset + lead + gap;
    const textEnd = Math.max(textStart, w - inset - (tail ? tail + gap : 0));
    const mirror = (x, size) => rtl ? w - x - size : x;
    return {
        leadX: mirror(inset, lead), leadCenter: mirror(inset, lead) + lead / 2,
        textX: mirror(textStart, textEnd - textStart), textWidth: textEnd - textStart,
        tailX: mirror(w - inset - tail, tail), tailWidth: tail
    };
}
export function stashTail(width, compact, { full = 92, narrow = 48, threshold = 260 } = {}) {
    return compact || width < threshold ? narrow : full;
}
