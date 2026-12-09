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
