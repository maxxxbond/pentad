import { shelfLocalUri } from './shelf.mjs';

// Final validation belongs to the helper, which opens a pinned, regular local file.
export function previewUri(file) {
  const uri = file?.uri;
  if (file?.kind === 'folder' || file?.folder || file?.available === false
      || typeof uri !== 'string' || uri.length > 8192
      || !/^file:\/\/(?:localhost)?\/[^/?#]/i.test(uri) || /[?#\u0000-\u0020\u007f]/.test(uri)) return '';
  return uri;
}

export function previewKind(reply) {
  if (!reply?.available) return '';
  if (reply.kind === 'text' && typeof reply.text === 'string') return 'text';
  if (['video', 'audio'].includes(reply.kind) && reply.playable) return reply.kind;
  if (['image', 'pdf', 'video', 'audio'].includes(reply.kind) && reply.image) return 'picture';
  return '';
}

// Preserve visual order, skip non-files and stop at either end.
export function adjacentPreview(files, id, step) {
  return adjacentPreviewAt(files, files.findIndex(file => file.id === id), step);
}

// A caller with raw results can project only the candidates visited in this direction.
// Never cache eligibility: the next key uses the current results and URI validation.
export function adjacentPreviewAt(files, index, step, project = null) {
  if (!Number.isInteger(index) || index < 0 || index >= files.length || (step !== -1 && step !== 1)) return null;
  for (let at = index + step; at >= 0 && at < files.length; at += step) {
    const file = project ? project(files[at], at) : files[at];
    if (previewUri(file)) return file;
  }
  return null;
}

export function stashPreviewFile(entry, info, grid) {
  if (!entry) return {};
  return { id: entry.id, uri: shelfLocalUri(entry), folder: info?.folder,
    available: info?.available, title: entry.label, grid };
}

export function previewFiles(items, prefix = '') {
  return items.map((item, index) => ({ id: prefix + ':' + index, uri: previewUri(item), title: item.name || '' }));
}
