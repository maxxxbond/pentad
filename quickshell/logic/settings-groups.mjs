// Rows of one kind drawn as one control. A start time whose `bandTo` names the next row's key
// joins it as one band over the day (SettingsDayBand.qml). Neighbouring switches that share a `chipGroup` label
// become a single row of chips (SettingsToggleChips.qml): each chip still edits its own setting,
// so search, reset and the config stay per setting. Everything else passes through unchanged.
export function groupedItems(items) {
  const out = [];
  for (const item of Array.isArray(items) ? items : []) {
    const last = out[out.length - 1];
    if (item && item.control === 'toggle' && typeof item.chipGroup === 'string' && item.chipGroup !== '') {
      if (last && last.control === 'toggleChips' && last.label === item.chipGroup) {
        last.items.push(item);
        continue;
      }
      out.push({ key: 'chips-' + item.key, kind: 'group', control: 'toggleChips', label: item.chipGroup,
        help: item.chipGroupHelp, items: [item] });
      continue;
    }
    if (item && typeof item.bandTo === 'string' && typeof item.bandLabel === 'string') {
      out.push({ key: 'band-' + item.key, kind: 'group', control: 'dayBand', label: item.bandLabel,
        help: item.bandHelp, visibleWhen: item.visibleWhen, items: [item], pendingTo: item.bandTo });
      continue;
    }
    if (item && last && last.control === 'dayBand' && last.pendingTo === item.key) {
      last.items.push(item);
      delete last.pendingTo;
      continue;
    }
    out.push(item);
  }
  // A start without its end stays an ordinary row.
  for (let i = 0; i < out.length; i++)
    if (out[i].control === 'dayBand' && out[i].pendingTo !== undefined) out[i] = out[i].items[0];
  return out;
}

// Keep keyboard order identical to reading order. Editors with their own grids span the row.
export function sectionRows(sections, columns) {
  const rows = [];
  let row = [];
  for (const section of sections) {
    const wide = section.items.some(item => ['wallpapers', 'catalog', 'modelsHero', 'modelProviders',
      'installedModels', 'modelRoles'].includes(item.control) || (item.control === 'panel'
        && ['network-overview', 'layout-studio', 'catalog', 'displays', 'studio-cards', 'widget-sources', 'setup-check'].includes(item.panel)));
    if (wide || row.length >= columns) {
      if (row.length) rows.push(row);
      row = [];
    }
    if (wide) rows.push([section]);
    else row.push(section);
  }
  if (row.length) rows.push(row);
  return rows;
}

// Keep one delegate per section when the compositor resizes a newly mapped window.
// A row of two and a row of three, for example, use three and two tracks per card.
export function sectionGrid(sections, columns) {
  const rows = sectionRows(sections, columns);
  let tracks = 1;
  for (const row of rows) {
    if (tracks % row.length !== 0) tracks *= row.length;
  }
  const spans = [];
  for (const row of rows)
    for (let i = 0; i < row.length; i++) spans.push(tracks / row.length);
  return { tracks, spans };
}

// The viewport excludes the sidebar. A standard page is one regular or wide card,
// two regular cards, a wide and a regular card, or three regular cards.
// A remainder belongs to the margins, never to individual fields or grid tracks.
export function settingsFrame(viewport, metrics) {
  const available = Math.max(0, viewport);
  const inset = metrics.space5;
  const room = Math.max(0, Math.floor(available - 2 * inset));
  const card = metrics.settingsColumnMin;
  const wide = metrics.settingsPageMinWithNavigation - 2 * inset;
  const step = card + metrics.settingsCardGap;
  const sizes = [card, wide, card + step, wide + step, card + 2 * step];
  let width = Math.min(room, card);
  for (const size of sizes) {
    if (size <= room) width = size;
  }
  return { width, x: Math.floor((available - width) / 2) };
}
