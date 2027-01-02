// SPDX-License-Identifier: GPL-3.0-only
// Portable action discovery and explicit invocation. A catalog advertises
// metadata, not commands, capabilities, permissions, or a provider process.
import { utf8Length } from "../worker-protocol.mjs";
export const ACTION_API = 1;
export const MAX_ACTION_MANIFEST_BYTES = 2 * 1024 * 1024;
const PROVIDERS_MAX = 32, ACTIONS_MAX = 8192, PER_PROVIDER_MAX = 4096;
const ID = /^[a-z][a-z0-9-]*(\.[a-z][a-z0-9-]*)*$/;
const FIELD_ID = /^[A-Za-z][A-Za-z0-9_-]{0,63}$/;
const ICON = /^[a-z0-9-]+(\/[a-z0-9-]+)*$/;
const MIME = /^[a-z0-9][a-z0-9!#$&^_.+-]*\/[a-z0-9][a-z0-9!#$&^_.+-]*$/;
const MIME_PATTERN = /^[a-z0-9][a-z0-9!#$&^_.+-]*\/(?:[a-z0-9][a-z0-9!#$&^_.+-]*|\*)$/;
const SURFACES = new Set(['spotlight', 'context', 'command', 'shortcut']);
const KINDS = new Set(['file', 'text', 'url', 'app', 'event', 'clip', 'window']);
const EFFECTS = new Set(['read', 'write-copy', 'launch', 'clipboard', 'network', 'settings', 'destructive']);
const TYPES = new Set(['text', 'secret', 'boolean', 'integer', 'choice']);
const STATES = new Set(['ready', 'prompt', 'denied', 'unavailable', 'unsupported', 'unknown']);
const FAILURE = new Set(['unavailable', 'denied', 'unsupported', 'timeout', 'cancelled', 'io',
  'invalid-input', 'invalid-response', 'conflict', 'busy', 'safe-mode', 'preview', 'service-stopped']);
const own = (value, key) => Object.prototype.hasOwnProperty.call(value, key);
const fail = reason => ({ok:false,reason});
const plain = value => value !== null && typeof value === 'object' &&
  (Object.getPrototypeOf(value) === Object.prototype || Object.getPrototypeOf(value) === null);
const integer = (value, lo, hi) => Number.isInteger(value) && value >= lo && value <= hi;
const validKey = key => FIELD_ID.test(key) && key !== 'constructor' && key !== 'prototype';
const validId = value => typeof value === 'string' && value.length <= 96 && ID.test(value);
const normalized = value => value.normalize('NFKC').toLowerCase().trim().replace(/\s+/g, ' ');
const compare = (a,b) => a < b ? -1 : a > b ? 1 : 0;

function check(condition, message = 'Invalid action manifest') {
  if (!condition) throw new TypeError(message);
}
function shape(value, keys) {
  check(plain(value) && Object.keys(value).every(key => keys.includes(key)));
}
function scalarString(value, max, empty = false, multiline = false) {
  if (typeof value !== 'string' || value.length > max * 2 || (!empty && !value.trim())) return false;
  // Reject invalid UTF-16 and controls; labels and aliases are plain text.
  let count = 0;
  for (const char of value) {
    if (++count > max) return false;
    const n = char.codePointAt(0);
    if ((n < 32 && !(multiline && (n === 9 || n === 10))) || n === 127 ||
        (n >= 0xd800 && n <= 0xdfff)) return false;
  }
  return true;
}
function displayString(value,max,empty=false) {
  return scalarString(value,max,empty) && !/[\u202a-\u202e\u2066-\u2069]/.test(value);
}
function uniqueList(values, max, predicate, min = 0) {
  check(Array.isArray(values) && values.length >= min && values.length <= max && values.every(predicate)
    && new Set(values).size === values.length);
  return Object.freeze(values.slice());
}
function aliases(values = []) {
  const list = uniqueList(values, 16, value => displayString(value, 80));
  const terms = list.map(normalized);
  check(terms.every(Boolean) && new Set(terms).size === terms.length, 'Duplicate action alias');
  return list;
}
function parameterValue(field, value) {
  switch (field.type) {
  case 'boolean': return typeof value === 'boolean';
  case 'integer': return integer(value, field.min ?? -1000000, field.max ?? 1000000);
  case 'choice': return typeof value === 'string' && field.choices.includes(value);
  case 'secret': return scalarString(value, field.maxLength ?? 512, true, false) && (!field.required || value.length > 0) && (!own(field,'maxBytes') || utf8Length(value) <= field.maxBytes);
  case 'text': return scalarString(value, field.maxLength ?? 4096, !field.required, true) && (!own(field,'maxBytes') || utf8Length(value) <= field.maxBytes);
  default: return false;
  }
}
function parameter(raw) {
  shape(raw, ['id','label','type','required','choices','default','min','max','maxLength','maxBytes']);
  check(typeof raw.id === 'string' && validKey(raw.id) && displayString(raw.label, 100) &&
    TYPES.has(raw.type) && typeof raw.required === 'boolean', 'Invalid action parameter');
  const field = {id:raw.id,label:raw.label,type:raw.type,required:raw.required};
  if (raw.type === 'choice') field.choices = uniqueList(raw.choices, 32, value => scalarString(value, 200), 1);
  else check(!own(raw,'choices'));
  if (raw.type === 'integer') {
    if (own(raw,'min')) { check(integer(raw.min, -1000000, 1000000)); field.min = raw.min; }
    if (own(raw,'max')) { check(integer(raw.max, -1000000, 1000000)); field.max = raw.max; }
    check((field.min ?? -1000000) <= (field.max ?? 1000000));
  } else check(!own(raw,'min') && !own(raw,'max'));
  if (own(raw,'maxLength')) {
    check((raw.type === 'text' || raw.type === 'secret') && integer(raw.maxLength, 1, raw.type === 'secret' ? 4096 : 16384));
    field.maxLength = raw.maxLength;
  }
  if (own(raw,'maxBytes')) {
    check((raw.type === 'text' || raw.type === 'secret') && integer(raw.maxBytes,1,65536));
    field.maxBytes=raw.maxBytes;
  }
  if (own(raw,'default')) {
    check(raw.type !== 'secret' && parameterValue(field, raw.default), 'Invalid action default');
    field.default = raw.default;
  }
  return Object.freeze(field);
}
function acceptedInput(raw) {
  shape(raw, ['kinds','mimeTypes','minimum','maximum']);
  const kinds = uniqueList(raw.kinds, KINDS.size, kind => KINDS.has(kind));
  check(integer(raw.minimum, 0, 100) && integer(raw.maximum, raw.minimum, 100)
    && (raw.maximum === 0 ? kinds.length === 0 : kinds.length > 0));
  const mimeTypes = uniqueList(own(raw,'mimeTypes') ? raw.mimeTypes : [], 32, s => typeof s === 'string' && s.length <= 100 && MIME_PATTERN.test(s));
  check(!mimeTypes.length || kinds.length > 0);
  return Object.freeze({kinds,mimeTypes,minimum:raw.minimum,maximum:raw.maximum});
}
function action(raw) {
  shape(raw, ['id','label','description','aliases','icon','surfaces','input','parameters','effects']);
  check(validId(raw.id) && displayString(raw.label,100), 'Invalid action id or label');
  if (own(raw,'description')) check(displayString(raw.description,300,true));
  if (own(raw,'icon')) check(typeof raw.icon === 'string' && raw.icon.length <= 64 && ICON.test(raw.icon));
  const surfaces = uniqueList(raw.surfaces, SURFACES.size, s => SURFACES.has(s), 1);
  const effects = uniqueList(raw.effects, EFFECTS.size, s => EFFECTS.has(s), 1);
  const fields = own(raw,'parameters') ? raw.parameters : [];
  check(Array.isArray(fields) && fields.length <= 12);
  const parameters = fields.map(parameter);
  check(new Set(parameters.map(p => p.id)).size === parameters.length, 'Duplicate action parameter');
  return Object.freeze({id:raw.id,label:raw.label,description:raw.description ?? '',aliases:aliases(raw.aliases),
    icon:raw.icon ?? '',surfaces,input:acceptedInput(raw.input),parameters:Object.freeze(parameters),effects});
}

function selection(value, includeRef) {
  check(Array.isArray(value) && value.length <= 100, 'Invalid action selection');
  return value.map(item => {
    check(plain(item) && KINDS.has(item.kind), 'Invalid action selection');
    const mimeType = item.mimeType ?? '';
    check(mimeType === '' || (typeof mimeType === 'string' && mimeType.length <= 100 && MIME.test(mimeType)));
    if (!includeRef) return {kind:item.kind,mimeType}; // never retain refs, paths, or text in the index
    check(scalarString(item.ref, 4096), 'Invalid action reference');
    return Object.freeze({kind:item.kind,mimeType,ref:item.ref});
  });
}
function compatible(input, items) {
  if (items.length < input.minimum || items.length > input.maximum) return false;
  return items.every(item => input.kinds.includes(item.kind) && (!input.mimeTypes.length ||
    input.mimeTypes.some(pattern => pattern.endsWith('/*') ? item.mimeType.startsWith(pattern.slice(0,-1)) : item.mimeType === pattern)));
}
function parametersFor(action, values) {
  check(plain(values));
  const fields = new Map(action.parameters.map(field => [field.id,field]));
  check(Object.keys(values).every(key => fields.has(key)));
  const out = Object.create(null);
  for (const field of action.parameters) {
    const present = own(values,field.id) || own(field,'default');
    if (!present) { check(!field.required); continue; }
    const value = own(values,field.id) ? values[field.id] : field.default;
    check(parameterValue(field,value));
    out[field.id] = value;
  }
  return Object.freeze(out);
}
function match(entry, query, userAliases) {
  if (!query) return 0;
  if (userAliases.includes(query)) return 4;
  if (entry.terms.includes(query)) return 3;
  if (entry.terms.some(term => term.startsWith(query)) || userAliases.some(term => term.startsWith(query))) return 2;
  if (entry.terms.some(term => term.includes(query)) || userAliases.some(term => term.includes(query))) return 1;
  return -1;
}
function preferenceMap(preferences) {
  check(Array.isArray(preferences) && preferences.length <= ACTIONS_MAX);
  const out = new Map();
  for (const pref of preferences) {
    shape(pref, ['id','aliases','pinOrder','affinity']);
    check(typeof pref.id === 'string' && pref.id.length <= 193 && !out.has(pref.id));
    const pinOrder = pref.pinOrder ?? null, affinity = pref.affinity ?? 0;
    check(pinOrder === null || integer(pinOrder,0,9999));
    check(typeof affinity === 'number' && Number.isFinite(affinity) && affinity >= 0 && affinity <= 1000);
    out.set(pref.id,{aliases:aliases(pref.aliases).map(normalized),pinOrder,affinity});
  }
  return out;
}
const defaultPref = Object.freeze({aliases:Object.freeze([]),pinOrder:null,affinity:0});
function statusRank(status) {
  return status === 'ready' || status === 'prompt' || status === 'unknown' ? 2 : status === 'needs-input' ? 1 : 0;
}

/** Host-supplied authorization is mandatory for execution, not discovery.
 * Provider identities and adapters come from a trusted host, not manifests. */
export function createActionRegistry({authorize} = {}) {
  const providers = new Map(), entries = new Map();
  let revision = 0;
  function replaceProvider(providerId, manifest, adapter) {
    check(validId(providerId) && providerId.includes('.'), 'Invalid provider identity');
    shape(manifest,['protocol','actions']);
    check(manifest.protocol === ACTION_API && Array.isArray(manifest.actions) && manifest.actions.length <= PER_PROVIDER_MAX);
    check(utf8Length(JSON.stringify(manifest)) <= MAX_ACTION_MANIFEST_BYTES,'Action manifest exceeds limit');
    check(adapter && typeof adapter.probe === 'function' && typeof adapter.invoke === 'function', 'Invalid action adapter');
    const items = manifest.actions.map(action);
    check(new Set(items.map(item => item.id)).size === items.length, 'Duplicate action id');
    const old = providers.get(providerId);
    check((old || providers.size < PROVIDERS_MAX) && entries.size - (old?.length ?? 0) + items.length <= ACTIONS_MAX, 'Action registry is full');
    check(revision < Number.MAX_SAFE_INTEGER);
    const next = ++revision;
    const port = Object.freeze({probe:adapter.probe.bind(adapter),invoke:adapter.invoke.bind(adapter)});
    const records = items.map(item => Object.freeze({
      id:providerId+'/'+item.id, providerId, revision:next, action:item,
      terms:Object.freeze([normalized(item.label)].concat(item.aliases.map(normalized))),
      adapter:port
    }));
    // Validate the entire replacement before mutating either index.
    if (old) for (const record of old) entries.delete(record.id);
    for (const record of records) entries.set(record.id,record);
    providers.set(providerId,records);
    return next;
  }
  function removeProvider(providerId) {
    const old = providers.get(providerId);
    if (!old) return false;
    for (const record of old) entries.delete(record.id);
    providers.delete(providerId);
    return true;
  }
  function query({text='',surface='spotlight',selection:items=[],preferences=[],availability={},limit=50} = {}) {
    check(scalarString(text,256,true) && SURFACES.has(surface) && integer(limit,1,100) && plain(availability), 'Invalid action query');
    const needle = normalized(text), selected = selection(items,false), prefs = preferenceMap(preferences);
    const results = [];
    for (const entry of entries.values()) {
      if (!entry.action.surfaces.includes(surface)) continue;
      const pref = prefs.get(entry.id) || defaultPref;
      const tier = match(entry,needle,pref.aliases);
      if (tier < 0) continue;
      const fits = compatible(entry.action.input,selected);
      // Context menus only show compatible actions. Search can discover an
      // action requiring input, but should not flood the empty home list.
      if (!fits && (surface === 'context' || selected.length > 0 || (!needle && pref.pinOrder === null))) continue;
      const snapshot = own(availability,entry.id) ? availability[entry.id] : 'unknown';
      const status = !fits ? 'needs-input' : STATES.has(snapshot) ? snapshot : 'unknown';
      results.push({entry,pref,tier,status});
    }
    results.sort((a,b) => b.tier-a.tier || statusRank(b.status)-statusRank(a.status)
      || (a.pref.pinOrder ?? 10000)-(b.pref.pinOrder ?? 10000) || b.pref.affinity-a.pref.affinity || compare(a.entry.id,b.entry.id));
    return results.slice(0,limit).map(({entry,tier,status}) => Object.freeze({
      id:entry.id,providerId:entry.providerId,revision:entry.revision,action:entry.action,matchTier:tier,status
    }));
  }
  // Promise chains instead of async function syntax keep this module usable
  // by Qt's QV4 engine as well as Node.
  function invoke(request, {signal} = {}) {
    const rejected = reason => Promise.resolve(fail(reason));
    let entry, input, values;
    try {
      shape(request,['id','revision','selection','parameters']);
      check(typeof request.id === 'string' && request.id.length <= 193 && integer(request.revision,1,Number.MAX_SAFE_INTEGER));
      entry = entries.get(request.id);
      if (!entry || entry.revision !== request.revision) return rejected('conflict');
      input = Object.freeze(selection(request.selection ?? [],true));
      check(compatible(entry.action.input,input));
      values = parametersFor(entry.action,request.parameters ?? {});
    } catch (error) { return rejected('invalid-input'); }
    if (signal?.aborted) return rejected('cancelled');
    if (typeof authorize !== 'function') return rejected('denied');
    const publicValues = Object.create(null), secretFields = [];
    for (const field of entry.action.parameters) if (own(values,field.id)) {
      if (field.type === 'secret') secretFields.push(field.id);
      else publicValues[field.id] = values[field.id];
    }
    const context = Object.freeze({id:entry.id,providerId:entry.providerId,actionId:entry.action.id,
      effects:entry.action.effects,selection:input,parameters:Object.freeze(publicValues),secretFields:Object.freeze(secretFields)});
    // A manifest, alias, preference, or cached readiness never confers a grant.
    // The policy sees secret presence but not secret content.
    let allowed;
    try { allowed = authorize(context,{signal}); }
    catch (error) { return rejected(signal?.aborted ? 'cancelled' : 'denied'); }
    return Promise.resolve(allowed).then(granted => {
      if (signal?.aborted) return fail('cancelled');
      if (granted !== true) return fail('denied');
      if (entries.get(entry.id) !== entry) return fail('conflict');
      let probe;
      try { probe = entry.adapter.probe(entry.action.id,{signal}); }
      catch (error) { return fail(signal?.aborted ? 'cancelled' : 'unavailable'); }
      return Promise.resolve(probe).then(probed => {
        if (signal?.aborted) return fail('cancelled');
        if (entries.get(entry.id) !== entry) return fail('conflict');
        const state = probed?.state;
        if (state !== 'ready' && state !== 'prompt')
          return fail(state === 'denied' || state === 'unsupported' ? state : 'unavailable');
        let result;
        try { result = entry.adapter.invoke(entry.action.id,input,values,{signal}); }
        catch (error) { return fail('io'); }
        return Promise.resolve(result).then(value => {
          // Never replay a possibly started action even if its provider vanished.
          if (!plain(value) || (value.ok !== true && value.ok !== false)) return fail('invalid-response');
          if (value.ok === false) return FAILURE.has(value.reason) ? fail(value.reason) : fail('invalid-response');
          if (!own(value,'value') || !plain(value.value)) return fail('invalid-response');
          return {ok:true,value:value.value};
        }, () => fail('io'));
      }, () => fail(signal?.aborted ? 'cancelled' : 'unavailable'));
    }, () => fail(signal?.aborted ? 'cancelled' : 'denied'));
  }

  return Object.freeze({version:ACTION_API,replaceProvider,removeProvider,query,invoke});
}
