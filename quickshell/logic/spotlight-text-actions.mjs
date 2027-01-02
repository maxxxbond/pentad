// A selected clipboard row offers only reviewed, local built-in text tools.
// The folded preview is not input: the host reads the full entry on activation.
import { toolEntries, toolSymbol, classifyText, compatibleTools, utf8Length } from './tool-catalog.mjs';

export const prefix = 'pentad.tools/clipboard.';
const ids = ['pentad.qr', 'pentad.codec', 'pentad.text-cleaner', 'pentad.text-case', 'pentad.json', 'pentad.yaml'];
const maxBytes = 262144;

export function clipboardTextId(result) {
  const id = result?.preview?.metadata?.ID;
  const first = result?.actions?.[0];
  return result?.category === 'clipboard' && result.preview?.type === 'text'
    && typeof id === 'string' && /^\d{1,20}$/.test(id) && result.id === 'clip-' + id
    && first?.id === 'copy-to-clipboard' && first.data?.clipboardId === id ? id : '';
}

export function localTextTool(catalog, id) {
  if (!ids.includes(id)) return null;
  const entries = toolEntries(catalog).filter(entry => entry.manifest.id === id);
  const entry = entries.length === 1 ? entries[0] : null;
  const tool = entry?.manifest?.tool;
  return entry?.builtin === true && tool.execution === 'local' && Number.isSafeInteger(tool.maxBytes)
    && tool.maxBytes > 0 && tool.maxBytes <= maxBytes && compatibleTools([entry], {kind:'text',mimeType:'text/plain',value:''}).length
    ? entry : null;
}

export function textToolRows(result, {catalog, revision, token, text}) {
  if (!clipboardTextId(result) || !Number.isInteger(token?.session) || !Number.isInteger(token?.revision)) return [];
  const stamp = JSON.stringify([token.session, token.revision, result.id]);
  return ids.map(id => localTextTool(catalog, id)).filter(Boolean).map(entry => ({
    id: prefix + entry.manifest.id, label: text('Open in {tool}', {tool:text(entry.manifest.name)}),
    shortcut:'', glyph:toolSymbol(entry.manifest.id) + '-symbolic.svg', stamp, revision, fields:[]
  }));
}

export function textToolRequest(result, id, catalog) {
  const clip = clipboardTextId(result);
  if (!clip || typeof id !== 'string' || !id.startsWith(prefix)) return null;
  const entry = localTextTool(catalog, id.slice(prefix.length));
  return entry ? {operation:'tool-clip', id:clip, maxBytes:entry.manifest.tool.maxBytes} : null;
}

export function textToolInput(result, id, catalog, outputId, revision, reply) {
  const request = textToolRequest(result, id, catalog);
  const value = reply?.text;
  if (!request || !outputId || !Number.isInteger(revision) || reply?.ok !== true
      || typeof value !== 'string' || !value.length || value.length > request.maxBytes
      || value.includes('\0') || utf8Length(value) > request.maxBytes) return null;
  const targetId = id.slice(prefix.length);
  if (!compatibleTools([localTextTool(catalog, targetId)], classifyText(value)).length) return null;
  return {outputId, targetId, text:value, localTextRevision:revision};
}
