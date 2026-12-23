import { cardSizes, cellSlots, pentadErrors, pentadSlotErrors, isReservedKey, validatePlacementSettings, zonesForSlots } from './pentads.mjs';
import { capabilityErrors, manifestCapabilityErrors } from './capabilities.mjs';
import { requiresErrors } from './widget-requires.mjs';

const object = value => value !== null && typeof value === 'object' && !Array.isArray(value);
const semver = /^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)(?:-(?:0|[1-9]\d*|\d*[A-Za-z-][0-9A-Za-z-]*)(?:\.(?:0|[1-9]\d*|\d*[A-Za-z-][0-9A-Za-z-]*))*)?(?:\+[0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*)?$/;
const idPattern = /^[a-z][a-z0-9]*(?:[.-][a-z0-9]+)*$/;
export const widgetSlots = Object.freeze(['navigation', 'telemetry', 'center', 'island-panel', 'tools', 'system', 'sidebar-left', 'sidebar-right']);
const safePath = (value, requiredExtension = '.qml') => typeof value === 'string' && value.endsWith(requiredExtension) && !/[\\%?#\0]/.test(value) && !value.startsWith('/') && !value.split('/').some(part => !part || part === '.' || part === '..') && !/^[A-Za-z][A-Za-z0-9+.-]*:/.test(value);
const own = (value, key) => Object.prototype.hasOwnProperty.call(value, key);
const scalar = value => typeof value === 'string' || typeof value === 'boolean' || typeof value === 'number' && Number.isFinite(value);
// Keys that look like credentials hold secret references only. A key ending in "Env" names an
// environment variable instead (apiKeyEnv: "OPENAI_API_KEY"), which is not a secret value.
function plaintextSecret(key, value) {
  if (typeof value !== 'string' || value === '' || !/(?:password|secret|token|api[-_]?key)/i.test(key ?? '')) return false;
  if (/^secret:\/\/[A-Za-z0-9._/-]+$/.test(value)) return false;
  return !(/Env$/.test(key) && /^[A-Z_][A-Z0-9_]{0,127}$/.test(value));
}
const mimePattern = /^[a-z0-9][a-z0-9!#$&^_.+-]*\/(?:[a-z0-9][a-z0-9!#$&^_.+-]*|\*)$/;

function validFieldValue(field, value) {
  switch (field.kind) {
    case 'text': return typeof value === 'string';
    case 'integer': return Number.isSafeInteger(value);
    case 'number': return typeof value === 'number' && Number.isFinite(value);
    case 'boolean': return typeof value === 'boolean';
    case 'select': return scalar(value) && Array.isArray(field.options) && field.options.some(option => object(option) && option.value === value);
    case 'color': return typeof value === 'string' && /^#[\da-f]{6}(?:[\da-f]{2})?$/i.test(value);
    default: return false;
  }
}

function outsideBounds(field, value) {
  return typeof value === 'number' && (typeof field.min === 'number' && value < field.min || typeof field.max === 'number' && value > field.max);
}

// Shared by runtime settings and the generated editor. Explicit falsy defaults still win.
export function settingDefault(manifest, field) {
  return object(manifest.defaults) && own(manifest.defaults, field.key)
    ? manifest.defaults[field.key] : field.default;
}

// Spotlight result sources (see packages/widget-api/v1/README.md, "Spotlight sources"). A list
// command is an argv array: "./name" runs a program in the widget's folder, a bare name one on PATH.
const sourceIdPattern = /^[a-z0-9][a-z0-9._-]{0,63}$/;
const programPattern = /^(?:\.\/[A-Za-z0-9._+-]+(?:\/[A-Za-z0-9._+-]+)*|[A-Za-z0-9._+-]+)$/;
function spotlightErrors(spotlight) {
  if (!object(spotlight)) return ['manifest.spotlight must be an object'];
  const errors = [];
  for (const key of Object.keys(spotlight)) if (!['protocolVersion', 'sources'].includes(key)) errors.push(`manifest.spotlight.${key} is not supported`);
  if (spotlight.protocolVersion !== 1) errors.push('manifest.spotlight.protocolVersion must be 1');
  if (!Array.isArray(spotlight.sources) || !spotlight.sources.length || spotlight.sources.length > 8) return errors.concat(['manifest.spotlight.sources must hold 1 to 8 sources']);
  const ids = new Set();
  spotlight.sources.forEach((source, index) => {
    const at = `manifest.spotlight.sources[${index}]`;
    if (!object(source)) { errors.push(`${at} must be an object`); return; }
    for (const key of Object.keys(source)) if (!['id', 'title', 'list', 'keyword', 'cacheSeconds', 'commands', 'global', 'query', 'icon'].includes(key)) errors.push(`${at}.${key} is not supported`);
    if (typeof source.id !== 'string' || !sourceIdPattern.test(source.id) || ids.has(source.id)) errors.push(`${at}.id must be a unique lower-case id`);
    ids.add(source.id);
    if (typeof source.title !== 'string' || !source.title.trim() || source.title.length > 64) errors.push(`${at}.title must be a short non-empty string`);
    if (!Array.isArray(source.list) || !source.list.length || source.list.length > 64
        || source.list.some(part => typeof part !== 'string' || part.length > 4096 || part.includes('\0'))
        || !programPattern.test(source.list[0]) || source.list[0].split('/').includes('..')) errors.push(`${at}.list must be an argv array starting with ./program or a program name`);
    if (source.keyword !== undefined && (typeof source.keyword !== 'string' || !/^[a-z0-9]{1,16}$/.test(source.keyword))) errors.push(`${at}.keyword must be 1 to 16 lower-case letters or digits`);
    if (source.cacheSeconds !== undefined && (!Number.isInteger(source.cacheSeconds) || source.cacheSeconds < 0 || source.cacheSeconds > 86400)) errors.push(`${at}.cacheSeconds must be between 0 and 86400`);
    for (const key of ['commands', 'global', 'query']) if (source[key] !== undefined && typeof source[key] !== 'boolean') errors.push(`${at}.${key} must be boolean`);
    if (source.query === true && (typeof source.keyword !== 'string' || source.commands === true)) errors.push(`${at}.query needs a keyword and cannot be combined with commands`);
    if (source.icon !== undefined && (typeof source.icon !== 'string' || source.icon.length > 256
        || !(/^[A-Za-z0-9._-]+$/.test(source.icon) || (source.icon.startsWith('./') && safePath(source.icon.slice(2), '.svg')))))
      errors.push(`${at}.icon must be an icon name or ./file.svg`);
  });
  return errors;
}

function toolErrors(tool) {
  const errors = [];
  if (!object(tool)) return ['manifest.tool must be an object'];
  for (const key of Object.keys(tool)) if (!['protocolVersion', 'category', 'keywords', 'accepts', 'produces', 'execution', 'multiple', 'maxItems', 'maxBytes'].includes(key)) errors.push(`manifest.tool.${key} is not supported`);
  if (tool.protocolVersion !== 1) errors.push('manifest.tool.protocolVersion must be 1');
  if (typeof tool.category !== 'string' || !tool.category.trim() || tool.category.length > 48) errors.push('manifest.tool.category must be a short non-empty string');
  if (!Array.isArray(tool.keywords) || tool.keywords.length > 24 || tool.keywords.some(value => typeof value !== 'string' || !value.trim() || value.length > 48)) errors.push('manifest.tool.keywords must contain short non-empty strings');
  for (const key of ['accepts', 'produces']) if (!Array.isArray(tool[key]) || tool[key].length > 16 || new Set(tool[key]).size !== tool[key].length || tool[key].some(value => typeof value !== 'string' || !mimePattern.test(value))) errors.push(`manifest.tool.${key} must contain unique MIME types`);
  if (!['local', 'network', 'ai'].includes(tool.execution)) errors.push('manifest.tool.execution is invalid');
  if (typeof tool.multiple !== 'boolean') errors.push('manifest.tool.multiple must be boolean');
  if (!Number.isInteger(tool.maxItems) || tool.maxItems < 1 || tool.maxItems > 100) errors.push('manifest.tool.maxItems must be between 1 and 100');
  if (!Number.isInteger(tool.maxBytes) || tool.maxBytes < 1 || tool.maxBytes > 10485760) errors.push('manifest.tool.maxBytes must be between 1 and 10485760');
  return errors;
}

function fieldErrors(field, path, errors) {
  if (!object(field)) { errors.push(`${path} must be an object`); return; }
  if (typeof field.key !== 'string' || !/^[A-Za-z][A-Za-z0-9_]*$/.test(field.key)) errors.push(`${path}.key is invalid`);
  if (!['text', 'integer', 'number', 'boolean', 'select', 'color'].includes(field.kind)) errors.push(`${path}.kind is invalid`);
  if (!(typeof field.label === 'string' || typeof field.labelKey === 'string')) errors.push(`${path} requires label or labelKey`);
  for (const key of ['label', 'labelKey', 'help', 'group'])
    if (own(field, key) && typeof field[key] !== 'string') errors.push(`${path}.${key} must be a string`);
  if (own(field, 'step') && (typeof field.step !== 'number' || !Number.isFinite(field.step) || field.step <= 0)) errors.push(`${path}.step must be positive and finite`);
  if (own(field, 'showWhen') && (!object(field.showWhen) || typeof field.showWhen.key !== 'string'
      || !/^[A-Za-z][A-Za-z0-9_]*$/.test(field.showWhen.key) || !own(field.showWhen, 'equals') || !scalar(field.showWhen.equals)))
    errors.push(`${path}.showWhen must contain a setting key and scalar equals value`);
  if (own(field, 'default')) {
    if (!validFieldValue(field, field.default)) errors.push(`${path}.default has the wrong type or value`);
    if (outsideBounds(field, field.default)) errors.push(`${path}.default is outside its bounds`);
    if (plaintextSecret(field.key, field.default)) errors.push(`${path}.default must be a secret reference`);
  }
  if (field.kind === 'select' && (!Array.isArray(field.options) || !field.options.length || field.options.some(option => !object(option) || !own(option, 'value') || !scalar(option.value) || typeof option.label !== 'string'))) errors.push(`${path}.options must contain scalar {value,label} options`);
  if (['integer', 'number'].includes(field.kind)) {
    if (own(field, 'min') && (typeof field.min !== 'number' || !Number.isFinite(field.min))) errors.push(`${path}.min must be finite`);
    if (own(field, 'max') && (typeof field.max !== 'number' || !Number.isFinite(field.max))) errors.push(`${path}.max must be finite`);
    if (typeof field.min === 'number' && typeof field.max === 'number' && field.min > field.max) errors.push(`${path}.min must not exceed max`);
  }
}

// requirePentads: set for new or updated widgets; legacy manifests without pentads stay valid otherwise.
export function validateManifest(manifest, { slot, requirePentads = false } = {}) {
  const errors = [];
  if (!object(manifest)) return { ok: false, errors: ['manifest must be an object'] };
  for (const key of ['id', 'name', 'version', 'apiVersion', 'entry']) if (!own(manifest, key)) errors.push(`manifest.${key} is required`);
  if (typeof manifest.id !== 'string' || !idPattern.test(manifest.id) || manifest.id.includes('..')) errors.push('manifest.id is invalid');
  if (typeof manifest.name !== 'string' || !manifest.name.trim()) errors.push('manifest.name must be a non-empty string');
  if (typeof manifest.version !== 'string' || !semver.test(manifest.version)) errors.push('manifest.version must be semantic versioning');
  if (manifest.apiVersion !== 1) errors.push('manifest.apiVersion must be 1');
  if (own(manifest, 'tool')) errors.push(...toolErrors(manifest.tool));
  if (own(manifest, 'spotlight')) errors.push(...spotlightErrors(manifest.spotlight));
  if (own(manifest, 'requires')) errors.push(...requiresErrors(manifest.requires));
  if (own(manifest, 'capabilities')) {
    for (const error of capabilityErrors(manifest.capabilities)) errors.push(error);
    for (const error of manifestCapabilityErrors(manifest)) errors.push(error);
  }
  for (const key of ['entry', 'controller']) if (own(manifest, key) && !safePath(manifest[key])) errors.push(`manifest.${key} must be a safe relative path`);
  if (!Array.isArray(manifest.allowedSlots) || !manifest.allowedSlots.length || manifest.allowedSlots.some(value => !widgetSlots.includes(value)) || new Set(manifest.allowedSlots).size !== manifest.allowedSlots.length) errors.push('manifest.allowedSlots must be a unique non-empty array of supported slots');
  if (requirePentads || own(manifest, 'pentads')) {
    const bad = pentadErrors(manifest.pentads);
    errors.push(...bad);
    if (!bad.length) errors.push(...pentadSlotErrors(manifest.pentads, manifest.allowedSlots));
  }
  if (slot !== undefined && Array.isArray(manifest.allowedSlots) && !manifest.allowedSlots.includes(slot)) errors.push(`slot ${slot} is not allowed`);
  if (own(manifest, 'cardSizes')) {
    const sizes = manifest.cardSizes;
    if (!Array.isArray(sizes) || !sizes.length || new Set(sizes).size !== sizes.length || sizes.some(size => !cardSizes.includes(size)))
      errors.push(`manifest.cardSizes must be a unique non-empty array of: ${cardSizes.join(', ')}`);
    else if (!Array.isArray(manifest.allowedSlots) || !manifest.allowedSlots.some(value => cellSlots.includes(value)))
      errors.push('manifest.cardSizes needs the island-panel slot in allowedSlots');
  }
  if (manifest.defaults !== undefined && !object(manifest.defaults)) errors.push('manifest.defaults must be an object');
  if (manifest.settingsFields !== undefined && !Array.isArray(manifest.settingsFields)) errors.push('manifest.settingsFields must be an array');
  const fields = Array.isArray(manifest.settingsFields) ? manifest.settingsFields : [];
  const keys = new Set();
  for (const [index, field] of fields.entries()) {
    fieldErrors(field, `settingsFields[${index}]`, errors);
    if (object(field) && isReservedKey(field.key)) errors.push(`settingsFields[${index}].key ${field.key} is reserved (keys starting with _ belong to Placement and Frame)`);
    if (object(field) && typeof field.key === 'string') {
      if (keys.has(field.key)) errors.push(`duplicate settingsFields key: ${field.key}`);
      keys.add(field.key);
      if (object(manifest.defaults) && own(manifest.defaults, field.key)) {
        const explicit = Object.assign({}, field, { default: manifest.defaults[field.key] });
        fieldErrors(explicit, `defaults.${field.key}`, errors);
      }
    }
  }
  if (object(manifest.defaults)) for (const key of Object.keys(manifest.defaults)) if (!keys.has(key)) errors.push(`defaults.${key} has no settings field`);
  if (manifest.credentials !== undefined && !object(manifest.credentials)) errors.push('manifest.credentials must be an object');
  for (const [key, value] of Object.entries(object(manifest.credentials) ? manifest.credentials : {})) {
    if (typeof value !== 'string' || !/^secret:\/\/[A-Za-z0-9._/-]+$/.test(value)) errors.push(`credentials.${key} must be a secret reference`);
  }
  return errors.length ? { ok: false, errors } : { ok: true, manifest };
}

export function validateSettings(manifest, settings) {
  const errors = [];
  if (!object(manifest) || (manifest.settingsFields !== undefined && !Array.isArray(manifest.settingsFields))) return { ok: false, errors: ['manifest.settingsFields must be an array'] };
  if (!object(settings)) return { ok: false, errors: ['settings must be an object'] };
  const fields = new Map((manifest.settingsFields ?? []).filter(object).map(field => [field.key, field]));
  const merged = Object.assign({}, object(manifest.defaults) ? manifest.defaults : {});
  for (const field of fields.values()) if (!own(merged, field.key) && own(field, 'default')) merged[field.key] = settingDefault(manifest, field);
  Object.assign(merged, settings);
  const placement = validatePlacementSettings(merged, { allowed: Array.isArray(manifest.pentads) ? manifest.pentads : undefined });
  if (!placement.ok) errors.push(...placement.errors);
  for (const [key, value] of Object.entries(merged)) {
    if (isReservedKey(key)) continue;
    const field = fields.get(key);
    if (!field) { errors.push(`settings.${key} has no declared field`); continue; }
    if (!validFieldValue(field, value)) errors.push(`settings.${key} has the wrong type or value`);
    if (outsideBounds(field, value)) errors.push(`settings.${key} is outside its bounds`);
    if (field.kind === 'text' && plaintextSecret(key, value)) errors.push(`settings.${key} must be a secret reference`);
  }
  return errors.length ? { ok: false, errors } : { ok: true, settings: merged };
}
