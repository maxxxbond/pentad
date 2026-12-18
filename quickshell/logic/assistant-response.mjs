// Per-thread options: only model identity and choices, never API keys or endpoints.
import { parseRole, resolveRole } from './models.mjs';

export const responseHistoryLimits = Object.freeze({ recent: 4, standard: 12, full: 24 });
export const responseHistoryModes = Object.freeze(Object.keys(responseHistoryLimits));
const routeIdentity = route => route && route.ok ? `${route.provider.id}/${route.model}` : '';

export function cleanResponse(value) {
  const input = value && typeof value === 'object' && !Array.isArray(value) ? value : {};
  const out = {};
  if (parseRole(input.model)) out.model = input.model;
  if (responseHistoryModes.includes(input.history) && input.history !== 'full') out.history = input.history;
  if (parseRole(input.thinkModel) && typeof input.think === 'boolean') {
    out.thinkModel = input.thinkModel;
    out.think = input.think;
  }
  return out;
}

// Route a thread's explicitly selected model through the configured registry. A removed provider
// fails visibly rather than sending the conversation to a different provider behind the user's back.
export function resolveResponse(models, role, value) {
  const response = cleanResponse(value);
  let route = resolveRole(models, role);
  if (role !== 'chat') return route;
  if (response.model) {
    route = resolveRole(Object.assign({}, models, { roles: Object.assign({}, models ? models.roles : null, { chat: response.model }) }), role);
    if (route.ok) route.roleOptions = {};
  }
  if (route.ok && route.provider.kind === 'ollama' && response.thinkModel === routeIdentity(route))
    route.roleOptions = Object.assign({}, route.roleOptions, { think: response.think });
  return route;
}
