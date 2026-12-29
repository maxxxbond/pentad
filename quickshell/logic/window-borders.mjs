// The borders Hyprland draws around windows: as the user's own config sets them, or in Pentad's
// look: a hairline in the panels' outline colour around the window in use, a fainter one around the
// rest. Pentad's borders are runtime options it sets while it runs; the user's Hyprland files are never
// written. services/WindowBorders.qml applies them.
export const STYLES = Object.freeze(['own', 'pentad']);
export const DEFAULT_STYLE = 'pentad';
export const BORDER_SIZE = 1;
// How much of the outline's opacity the windows not in use keep.
export const INACTIVE_OPACITY = 0.4;

export function normalizeStyle(value) {
  return STYLES.includes(value) ? value : DEFAULT_STYLE;
}

// '#rrggbb', or Qt's '#aarrggbb', as Hyprland writes a colour, with `opacity` on top of its own; '' for
// anything else.
export function borderColor(value, opacity = 1) {
  const match = /^#([0-9a-f]{2})?([0-9a-f]{6})$/.exec(String(value || '').toLowerCase());
  if (!match) return '';
  const alpha = Math.round((match[1] ? parseInt(match[1], 16) : 255) * opacity);
  return 'rgba(' + match[2] + alpha.toString(16).padStart(2, '0') + ')';
}

// hyprctl argument lists that draw Pentad's borders, none when the colour cannot be read.
export function borderCommands(outline, usingLua) {
  const active = borderColor(outline), inactive = borderColor(outline, INACTIVE_OPACITY);
  if (!active) return [];
  if (usingLua)
    return [['hyprctl', 'eval', 'hl.config({ general = { border_size = ' + BORDER_SIZE + ', col = { active_border = "' + active
      + '", inactive_border = "' + inactive + '" } } })']];
  return [['hyprctl', 'keyword', 'general:border_size', String(BORDER_SIZE)],
    ['hyprctl', 'keyword', 'general:col.active_border', active],
    ['hyprctl', 'keyword', 'general:col.inactive_border', inactive]];
}
