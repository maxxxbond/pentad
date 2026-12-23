// Allocate a center tile's header without letting its value erase its name. Short statuses keep
// their old intrinsic width; a folded card uses a second line only if both cannot fit on one.
export function headerLayout(width, leading, gap, title, value, twoLinesFit) {
    const room = Math.max(0, width - leading);
    if (!value) return { stacked: false, titleWidth: room, valueWidth: 0 };
    if (twoLinesFit && title + gap + value > room)
        return { stacked: true, titleWidth: room, valueWidth: Math.max(0, width) };
    const valueWidth = Math.min(value, Math.max(0, room - Math.min(title, room / 2) - gap));
    return { stacked: false, titleWidth: Math.max(0, room - gap - valueWidth), valueWidth };
}
