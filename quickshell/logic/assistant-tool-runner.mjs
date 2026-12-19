import { actionsFor, defaultOptions, fileToolIds, findAction, mergeFiles, requestFor, validate } from './file-tools.mjs';
import { compatibleTools, parseUriList, searchTools, toolEntries } from './tool-catalog.mjs';

const own = (obj, key) => Object.prototype.hasOwnProperty.call(obj, key);
const safeLabel = value => String(value || '').replace(/[\x00-\x1f\x7f]/g, ' ').slice(0, 100);
const supported = action => !!action && !(action.options || []).some(option =>
  option.type === 'password' || (option.type === 'choice' && option.source));

export function findTool(catalog, id) {
  return typeof id === 'string' ? toolEntries(catalog).find(entry => entry.manifest.id === id) || null : null;
}

function localAction(entry, id) {
  if (!entry || entry.manifest.tool.execution !== 'local' || !fileToolIds.includes(entry.manifest.id)) return null;
  const action = findAction(entry.manifest.id, id);
  return supported(action) ? action : null;
}

export function searchAvailableTools(catalog, query, id) {
  const match = id ? findTool(catalog, id) : null;
  const entries = id ? (match ? [match] : []) : searchTools(toolEntries(catalog), query).slice(0, 64);
  return entries.map(entry => {
    const m = entry.manifest;
    return { id: m.id, label: safeLabel(m.name), execution: m.tool.execution,
      actions: id && m.tool.execution === 'local' ? actionsFor(m.id).filter(supported).map(action => ({
        id: action.id, label: action.label, minFiles: action.min || 1, maxFiles: Math.min(action.max || 100, m.tool.maxItems),
        options: (action.options || []).map(o => ({ id: o.id, required: !!o.required,
          allowed: o.type === 'choice' ? o.choices.map(v => v.id) : undefined, default: o.default }))
      })) : [] };
  });
}

// Options come only from the static file-tool schema. No paths, passwords or arbitrary keys.
export function planLocalAction(catalog, toolId, actionId, requested) {
  const entry = findTool(catalog, toolId);
  const action = localAction(entry, actionId);
  if (!action || (requested !== undefined && (!requested || typeof requested !== 'object' || Array.isArray(requested)))) return null;
  const input = requested || {};
  const options = defaultOptions(action);
  const declared = action.options || [];
  if (Object.keys(input).some(key => !declared.some(o => o.id === key))) return null;
  for (const o of declared) {
    if (own(input, o.id)) {
      if (typeof input[o.id] !== 'string' && typeof input[o.id] !== 'number') return null;
      let value = String(input[o.id]).trim();
      if (action.id === 'image.convert' && o.id === 'format') {
        value = value.toLowerCase();
        if (value === 'jpeg') value = 'jpg';
      }
      if (value.length > 200 || /[\x00-\x1f\x7f]/.test(value)
          || (o.type === 'choice' && !o.choices.some(item => item.id === value))
          || (o.pattern && !o.pattern.test(value))) return null;
      options[o.id] = value;
    }
    if (o.required && !options[o.id]) return null;
  }
  return { entry, action, options };
}

// The native drop or picker admits local file references. Never accept them from a model action.
export function selectedToolUris(uris) {
  if (!Array.isArray(uris) || !uris.length || uris.length > 100
      || uris.some(uri => typeof uri !== 'string' || uri.length > 4096 || !uri.startsWith('file:///') || /[\r\n\0]/.test(uri))) return [];
  const parsed = parseUriList(uris.join('\n'));
  if (!parsed.ok || parsed.items.length !== uris.length || parsed.items.some(item => item.kind !== 'file')) return [];
  return Array.from(new Set(parsed.items.map(item => item.uri)));
}

export function localToolJob(plan, items, selected) {
  if (!plan || !Array.isArray(selected) || !selected.length || !Array.isArray(items) || items.length !== selected.length
      || items.some(item => !item || !selected.includes(item.uri)) || new Set(items.map(item => item.uri)).size !== selected.length || !compatibleTools([plan.entry], items).length) return null;
  const merged = mergeFiles([], items, plan.entry.manifest.tool.accepts);
  if (!merged.ok || !validate(plan.action, merged.files, plan.options).ok) return null;
  const request = requestFor(plan.action, merged.files, plan.options);
  return { toolId: plan.entry.manifest.id, actionId: request.operation, label: plan.action.label,
    options: request.options, inputs: merged.files, timeoutMs: request.timeoutMs, source: 'assistant' };
}
