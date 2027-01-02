import { composite, contrastRatio, isHexColor } from './theme.mjs';

// A count is a count, not a second selection indicator. Negative/noninteger hides it.
export function filterCount(count, showZero = true) {
  const known = typeof count === 'number' && Number.isSafeInteger(count) && count >= 0;
  return { known, visible: known && (count > 0 || showZero === true),
    label: known ? (count > 999 ? '999+' : String(count)) : '', exact: known ? String(count) : '' };
}

// Intrinsic width independent of selected, hover, focus and press. Width allocation is in logical dp.
export function filterChipWidth(normal, medium, countWidth, hasCount, padding, gap) {
  return 2 * padding + Math.ceil(Math.max(0, normal, medium)) + (hasCount ? gap + Math.ceil(countWidth) : 0);
}
export function filterChipLayout(available, labelWidth, countWidth, hasCount, gap, minimumLabel) {
  const inner = Math.max(0, available);
  const showCount = hasCount && inner >= countWidth + gap + minimumLabel;
  const label = Math.max(0, Math.min(labelWidth, inner - (showCount ? countWidth + gap : 0)));
  return { labelWidth: label, countVisible: showCount, width: label + (showCount ? countWidth + gap : 0) };
}

// Reuse existing v1 semantic palette; optional v2 roles are recognized without depending on v2.
// A selected filter must be identifiable by a tonal fill change, not by a reserved glyph or an outline.
function color(value, fallback) { return isHexColor(value) && value.length === 7 ? value : fallback; }
function ink(fill, preferred, normal, threshold) {
  if (contrastRatio(preferred, fill) >= threshold) return preferred;
  if (contrastRatio(normal, fill) >= threshold) return normal;
  return contrastRatio('#000000', fill) >= contrastRatio('#FFFFFF', fill) ? '#000000' : '#FFFFFF';
}
function quietInk(fill, preferred, normal, threshold) {
  const base=ink(fill,preferred,normal,threshold);
  let result=base;
  for(let step=99;step>=0;step--){
    const softer=composite(base,step/100,fill);
    if(contrastRatio(softer,fill)<threshold) break;
    result=softer;
  }
  return result;
}
function separated(candidate, rest, target, accent, text) {
  if (contrastRatio(candidate, rest) >= target) return candidate;
  // Raise the tonal difference only as much as necessary. Theme colors first; neutral fallback last.
  for (const toward of [accent, text, contrastRatio('#000000', rest) > contrastRatio('#FFFFFF', rest) ? '#000000' : '#FFFFFF']) {
    for (let step = 0; step <= 100; step += 2) {
      const fill = composite(toward, step / 100, candidate);
      if (contrastRatio(fill, rest) >= target) return fill;
    }
  }
  return candidate;
}
export function filterChipPalette(tokens) {
  const t = tokens || {};
  const rest = color(t.surfaceRaised, '#20282B');
  const surfaceOverlay = color(t.surfaceOverlay, rest);
  const normal = color(t.text, '#FFFFFF');
  const muted = color(t.textMuted, normal);
  const accent = color(t.accent, normal);
  const high = t.highContrast === true;
  const textContrast = high ? 7 : 4.5;
  // Stronger state contrast for high-contrast mode, normal mode preserves subdued B-like tonal styling.
  const stateContrast = high ? 3 : 1.5;
  const baseSelected = separated(color(t.selected, composite(accent, .24, surfaceOverlay)), rest, stateContrast, accent, normal);
  const hover = color(t.hover, composite(normal, .06, rest));
  const pressed = color(t.pressed, composite(normal, .12, rest));
  function readableFill(fill) {
    if (!high || Math.max(contrastRatio('#000000',fill),contrastRatio('#FFFFFF',fill)) >= textContrast) return fill;
    const toward = contrastRatio('#000000',fill) > contrastRatio('#FFFFFF',fill) ? '#FFFFFF' : '#000000';
    for (let step=2; step<=100; step+=2) {
      const candidate = composite(toward,step/100,fill);
      if (Math.max(contrastRatio('#000000',candidate),contrastRatio('#FFFFFF',candidate)) >= textContrast) return candidate;
    }
    return toward;
  }
  const state = (base, active, disabled = false) => {
    const idle = readableFill(base);
    let selected = readableFill(separated(active, idle, stateContrast, accent, normal));
    if (contrastRatio(selected,idle)<stateContrast) selected = contrastRatio('#000000',idle)>contrastRatio('#FFFFFF',idle) ? '#000000' : '#FFFFFF';
    const badge = readableFill(composite(normal, disabled ? .04 : .08, idle));
    const selectedBadge = readableFill(composite(ink(selected, color(t.onSelected, normal), normal, textContrast), disabled ? .04 : .08, selected));
    return {
      idle: {fill:idle, ink:disabled ? quietInk(idle, muted, normal, textContrast) : ink(idle, muted, normal, textContrast), badge, badgeInk:disabled ? quietInk(badge,muted,normal,textContrast) : ink(badge,normal,normal,textContrast)},
      selected: {fill:selected, ink:disabled ? quietInk(selected,muted,normal,textContrast) : ink(selected,color(t.onSelected,normal),normal,textContrast), badge:selectedBadge, badgeInk:disabled ? quietInk(selectedBadge,muted,normal,textContrast) : ink(selectedBadge,color(t.onSelected,normal),normal,textContrast)}
    };
  };
  return {
    rest:state(rest,baseSelected),
    hover:state(hover,composite(normal,.04,baseSelected)),
    pressed:state(pressed,composite(normal,.08,baseSelected)),
    // Disabled controls retain semantic selection but no interaction feedback.
    disabled:state(rest,baseSelected,true),
    stateContrast,textContrast
  };
}
