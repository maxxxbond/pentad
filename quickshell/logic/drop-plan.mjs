import { compatibleTools } from './tool-catalog.mjs';
import { findAction, quickActions, validate, formatBytes } from './file-tools.mjs';

// What the Tools panel offers while something is dragged over it, and what a release on each
// target would produce. Labels are { source, args } pairs: English source text for
// services.text, with file names passed as arguments so they are never translated.

const label = (source, args = {}) => ({ source, args });

// Tools that suit dragged text best, in the order they are offered as one-step targets.
const TEXT_FIRST = ['pentad.translate', 'pentad.text-cleaner', 'pentad.text-case', 'pentad.json',
  'pentad.color', 'pentad.qr', 'pentad.codec', 'pentad.chat'];

function splitName(name) {
  const value = String(name || '');
  const match = /^(.+?)((?:\.tar)?\.[A-Za-z0-9]{1,8})$/.exec(value);
  return match ? [match[1], match[2]] : [value, ''];
}

// The name a quick action gives its first result, mirroring tools/pentad_tool_*.py. A result
// never replaces a file, so on disk a number may follow the stem. '' when the result is text.
export function resultName(actionId, options, item) {
  const [stem, ext] = splitName(item && item.name);
  if (!stem) return '';
  const opts = options || {};
  switch (actionId) {
  case 'image.convert': return `${stem}.${opts.format || 'jpg'}`;
  case 'image.resize': return `${stem}-${opts.size === '50%' ? 'half' : opts.size || '1920'}${ext}`;
  case 'image.compress': return `${stem}-compressed${ext}`;
  case 'image.strip': return `${stem}-clean${ext}`;
  case 'image.rotate': return `${stem}-rotated${ext}`;
  case 'image.pdf': return `${stem}.pdf`;
  case 'pdf.compress': return `${stem}-compressed.pdf`;
  case 'pdf.extract': return `${stem}-pages.pdf`;
  case 'pdf.delete': return `${stem}-edited.pdf`;
  case 'pdf.merge': return `${stem}-merged.pdf`;
  case 'pdf.rotate': return `${stem}-rotated.pdf`;
  case 'pdf.split': return `${stem}-split`;
  case 'pdf.images': return `${stem}-images`;
  case 'pdf.unlock': return `${stem}-unlocked.pdf`;
  case 'pdf.lock': return `${stem}-protected.pdf`;
  case 'media.video': return `${stem}${ext.toLowerCase() === '.mp4' ? '-compressed' : ''}.mp4`;
  case 'media.gif': return `${stem}.gif`;
  case 'media.audio': return `${stem}.${opts.format || 'mp3'}`;
  case 'media.trim': return `${stem}-trimmed${ext}`;
  case 'media.vertical': return `${stem}-vertical.mp4`;
  case 'media.fit': return `${stem}-${opts.size || '10'}mb.mp4`;
  case 'archive.extract': return stem;
  case 'archive.create': return `${stem}.${opts.format || 'zip'}`;
  default: return '';
  }
}

// Whether a quick action can start the moment it is dropped: every option it needs has a value,
// and every choice it offers is already made by the target itself ("To WebP", "Resize to 1920").
// A target that leaves a choice open ("Compress": how much?) opens its tool set up, so the person
// picks it before anything runs. A choice filled from the system (the OCR language) does not
// count: it already defaults to what is installed. Trim has optional fields that are the whole point of the action,
// so it always waits for them.
const WAITS_FOR_INPUT = ['media.trim'];
export function runsOnDrop(tile, items) {
  if (!tile || !tile.actionId || WAITS_FOR_INPUT.includes(tile.actionId)) return false;
  const action = findAction(tile.toolId, tile.actionId);
  if (!action) return false;
  const chosen = tile.options || {};
  if ((action.options || []).some(option => option.type === 'choice' && !option.source
    && !Object.prototype.hasOwnProperty.call(chosen, option.id))) return false;
  const options = {};
  for (const option of action.options || []) options[option.id] = option.default ?? '';
  Object.assign(options, tile.options || {});
  return validate(action, items, options).ok;
}

// The short line under a one-step target: what comes out.
function tileHint(tile, items) {
  if (!tile.actionId) return label('Opens with it');
  const action = findAction(tile.toolId, tile.actionId);
  if (action && action.textResult) return label('Text');
  if (!runsOnDrop(tile, items)) return label('Choose next');
  if (items.length > 1 && tile.actionId !== 'pdf.merge' && tile.actionId !== 'image.pdf' && tile.actionId !== 'archive.create')
    return label('{count} files', { count: items.length });
  return label('{name}', { name: resultName(tile.actionId, tile.options, items[0]) });
}

function unknownOffer(items) { return !(items || []).length; }

// The drag plan: up to `limit` one-step targets, the tools that take the input in catalog order,
// and how many tools were left out. An offer that is not readable yet rules nothing out.
export function dropPlan(items, entries, { symbols = {}, names = {}, limit = 4 } = {}) {
  const list = items || [];
  const all = (entries || []).map(entry => entry.manifest.id);
  if (unknownOffer(list)) return { best: [], tools: all, hidden: 0, unknown: true };
  const tools = compatibleTools(entries, list).map(entry => entry.manifest.id);
  // One target per action first, so four slots do not go to two formats of the same conversion.
  const quick = quickActions(list, all, 12);
  const seen = new Set();
  const distinct = quick.filter(tile => !seen.has(tile.actionId) && seen.add(tile.actionId));
  let best = distinct.concat(quick.filter(tile => !distinct.includes(tile))).slice(0, limit);
  if (!best.length) {
    const ranked = TEXT_FIRST.filter(id => tools.includes(id)).concat(tools.filter(id => !TEXT_FIRST.includes(id)));
    best = list.every(item => item.kind !== 'file')
      ? ranked.slice(0, limit).map(id => ({ id, toolId: id, label: names[id] || id, symbol: symbols[id] || 'tools/extension' }))
      : [];
  }
  return {
    best: best.map(tile => Object.assign({}, tile, { hint: tileHint(tile, list), runs: runsOnDrop(tile, list) })),
    tools, hidden: all.length - tools.length, unknown: false,
  };
}

// The held item as the header names it: a title and a detail line.
export function heldSummary(items) {
  const list = items || [];
  if (!list.length) return { title: label('Dragged content'), detail: label('Release to choose a tool') };
  const first = list[0];
  if (list.length > 1) {
    const bytes = list.every(item => item.sizeBytes >= 0) ? list.reduce((sum, item) => sum + item.sizeBytes, 0) : -1;
    return { title: label('{count} items', { count: list.length }),
      detail: bytes >= 0 ? label('{size} in all', { size: formatBytes(bytes) }) : label('{name} and more', { name: first.name || '' }) };
  }
  if (first.kind === 'url') return { title: label('{name}', { name: first.value || '' }), detail: label('Link') };
  if (first.kind !== 'file') {
    const count = String(first.value || '').length;
    return { title: label('Text'), detail: label(count === 1 ? '{count} character' : '{count} characters', { count }) };
  }
  const ext = splitName(first.name)[1].replace(/^\./, '').toUpperCase();
  const size = formatBytes(first.sizeBytes);
  return { title: label('{name}', { name: first.name || '' }),
    detail: size ? label('{type} · {size}', { type: ext || 'File', size }) : label('{type} file', { type: ext || 'File' }) };
}

// What a release on `target` would do, for the header while the target is under the pointer.
// target: { kind: 'action', tile } | { kind: 'tool', toolId } | { kind: 'stash' } | { kind: 'send', target, name }.
export function dropPreview(items, target, names = {}) {
  const list = items || [];
  if (!target || !list.length) return null;
  const held = heldSummary(list);
  const from = { title: held.title, detail: held.detail };
  if (target.kind === 'stash')
    return { from, to: { title: label('Stash'), detail: label('Kept for later') }, note: label('Nothing is copied'), release: label('Release to keep') };
  if (target.kind === 'send') {
    // The phone gets a copy over KDE Connect; LocalSend opens with the files and asks for the device.
    if (target.target === 'localsend')
      return { from, to: { title: label('LocalSend'), detail: label('You pick the device there') }, note: label('Nothing is moved'), release: label('Release to open') };
    return { from, to: { title: label('{name}', { name: target.name || '' }), detail: label('A copy goes to the phone') }, note: label('Nothing is moved'), release: label('Release to send') };
  }
  if (target.kind === 'tool') {
    const name = names[target.toolId] || target.toolId;
    return { from, to: { title: label('{name}', { name }), detail: label('Opens with it loaded') }, note: label('You pick the action there'), release: label('Release to open') };
  }
  const tile = target.tile || {};
  const action = findAction(tile.toolId, tile.actionId);
  if (!tile.actionId) {
    const name = names[tile.toolId] || tile.label || tile.toolId;
    return { from, to: { title: label('{name}', { name }), detail: label('Opens with it loaded') }, note: label('You pick the action there'), release: label('Release to open') };
  }
  const runs = runsOnDrop(tile, list);
  const toolName = names[tile.toolId] || tile.toolId;
  let to;
  if (action && action.textResult) to = { title: label('Text'), detail: label('Shown in {tool} to copy', { tool: toolName }) };
  else if (!runs) to = { title: label('{name}', { name: tile.label }), detail: label('Set it up in {tool}', { tool: toolName }) };
  else if (list.length > 1 && !['pdf.merge', 'image.pdf', 'archive.create'].includes(tile.actionId))
    to = { title: label('{count} files', { count: list.length }), detail: label('Next to the originals') };
  else to = { title: label('{name}', { name: resultName(tile.actionId, tile.options, list[0]) }), detail: label('Next to the original') };
  return { from, to, note: runs ? label('Starts in {tool}', { tool: toolName }) : label('Opens {tool}', { tool: toolName }),
    release: runs ? label('Release to start') : label('Release to set up') };
}
