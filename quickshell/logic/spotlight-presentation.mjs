// Display text only. Keys, selection and icon resolution belong to the Spotlight host.
// The translator is the host's { text, plural? }; keep its methods bound to their owner.
export function kind(tr, result) {
  switch (result?.category) {
    case 'app': return tr.text('App') || '';
    case 'calc': return tr.text('Calculation') || '';
    case 'clipboard': return tr.text('Clipboard') || '';
    case 'web': return tr.text('Web search') || '';
    case 'window': return tr.text('Window') || '';
    case 'command': return tr.text('Command') || '';
    case 'file': return (result.preview?.kind === 'folder' ? tr.text('Folder') : tr.text('File')) || '';
    case 'emoji': return 'Emoji';
    case 'source': return result.group || '';
    default: return '';
  }
}

export function clipKind(tr, result) {
  let label;
  switch (result?.preview?.kind) {
    case 'image': label = tr.text('Image'); break;
    case 'link': label = tr.text('Link'); break;
    case 'color': label = tr.text('Color'); break;
    case 'path': label = tr.text('Path'); break;
  }
  return label || tr.text('Text');
}

// Fact rows under a clipboard preview: kind, then size, site or text length.
export function clipFacts(tr, result, text) {
  const preview = result?.preview || {};
  const rows = [[tr.text('Kind'), clipKind(tr, result)]];
  if (preview.kind === 'image') {
    const parts = String(preview.content || '').match(/^(\w+) image \((\d+)x(\d+)(?:, (.+))?\)$/);
    if (parts) rows.push([tr.text('Size'), parts[2] + ' × ' + parts[3]],
      [tr.text('Format'), parts[1] + (parts[4] ? ' · ' + parts[4] : '')]);
  } else if (preview.kind === 'link' && preview.host) rows.push([tr.text('Site'), preview.host]);
  if (text && preview.kind !== 'image') {
    rows.push([tr.text('Characters'), String(text.length)]);
    if (text.lines > 1) rows.push([tr.text('Lines'), String(text.lines)]);
  }
  return rows;
}

// Count all windows, but show at most three distinct workspace names in their original order.
export function windowsFact(tr, windows) {
  const spaces = [];
  for (const item of windows) {
    if (item.workspace !== '' && item.workspace !== undefined && !spaces.includes(String(item.workspace)))
      spaces.push(String(item.workspace));
  }
  const count = typeof tr.plural === 'function' ? tr.plural(windows.length, '{count} window', '{count} windows', { count: windows.length })
    : windows.length + ' windows';
  if (!spaces.length) return count;
  return count + ' · ' + tr.text('workspace {list}', { list: spaces.slice(0, 3).join(', ') });
}


// Order the exact snapshot for the approved pane; keep the merged action filter's Unicode
// normalization and visible-only catalog field policy in spotlight-contributions.mjs.
export function actionGroup(row, category) {
  if (category === 'file') return ['primary', 'details'].includes(row?.id) ? 0 : 1;
  return row?.id === 'primary' ? 0 : 1;
}
export function orderActions(rows, category) {
  if (!Array.isArray(rows)) return [];
  const valid = rows.filter(row => row && typeof row.id === 'string');
  if (category !== 'file') return valid;
  return valid.filter(row => actionGroup(row, category) === 0).concat(valid.filter(row => actionGroup(row, category) === 1));
}


// The usual 288dp side pane is replaced in-place. With no room for two columns,
// keep the selected result area above a scrollable actions list, if height allows.
export function actionsLayout(width, height) {
  const w = Math.max(0, width || 0), h = Math.max(0, height || 0);
  if (w >= 600) return { x: w - 288, y: 0, width: 288, height: h, resultsWidth: w - 301, resultsHeight: h, split: true };
  const top = h >= 280 ? Math.min(132, Math.floor(h * 0.32)) : 0;
  const gap = top ? 8 : 0;
  return { x: 0, y: top + gap, width: w, height: Math.max(0, h - top - gap),
    resultsWidth: w, resultsHeight: top, split: false };
}
