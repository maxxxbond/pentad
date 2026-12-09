// Rows of one kind drawn as one control. Neighbouring switches that share a `chipGroup` label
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
    out.push(item);
  }
  return out;
}
