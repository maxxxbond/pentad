const own = (value, key) => Object.prototype.hasOwnProperty.call(value, key);
export function utf8Length(input) {
  const value = String(input);
  let bytes = 0;
  for (let index = 0; index < value.length; index++) {
    const code = value.charCodeAt(index);
    if (code < 0x80) bytes++;
    else if (code < 0x800) bytes += 2;
    else if (code >= 0xd800 && code <= 0xdbff && index + 1 < value.length
        && value.charCodeAt(index + 1) >= 0xdc00 && value.charCodeAt(index + 1) <= 0xdfff) { bytes += 4; index++; }
    else bytes += 3;
  }
  return bytes;
}

export function searchTools(entries, query, { favorites = [], recent = [], view = 'all', category = '' } = {}) {
  const needle = String(query || '').trim().toLocaleLowerCase();
  const words = needle.split(/\s+/).filter(Boolean);
  const favoriteSet = new Set(favorites);
  const recentOrder = new Map(recent.map((id, index) => [id, index]));
  const rank = entry => {
    const name = entry.manifest.name.toLocaleLowerCase();
    return !needle || name === needle ? 0 : name.startsWith(needle) ? 1 : name.includes(needle) ? 2 : 3;
  };
  return (entries || []).filter(entry => {
    const manifest = entry?.manifest;
    if (!manifest?.tool || category && manifest.tool.category !== category) return false;
    if (view === 'favorites' && !favoriteSet.has(manifest.id)) return false;
    if (view === 'recent' && !recentOrder.has(manifest.id)) return false;
    const fields = [manifest.name, manifest.tool.category, ...(manifest.tool.keywords || [])]
      .map(value => String(value).toLocaleLowerCase());
    return words.every(word => fields.some(field => field.includes(word)));
  }).sort((a, b) => {
    const relevance = rank(a) - rank(b);
    if (relevance) return relevance;
    if (view !== 'recent') {
      const favoritesFirst = Number(favoriteSet.has(b.manifest.id)) - Number(favoriteSet.has(a.manifest.id));
      if (favoritesFirst) return favoritesFirst;
    }
    const ar = recentOrder.has(a.manifest.id) ? recentOrder.get(a.manifest.id) : Infinity;
    const br = recentOrder.has(b.manifest.id) ? recentOrder.get(b.manifest.id) : Infinity;
    return ar - br || a.manifest.name.localeCompare(b.manifest.name);
  });
}

export function toolEntries(catalog) {
  return Object.values(catalog || {}).filter(entry => entry?.manifest?.tool
      && Array.isArray(entry.manifest.allowedSlots) && entry.manifest.allowedSlots.includes('sidebar-left'))
    .sort((a, b) => a.manifest.name.localeCompare(b.manifest.name));
}

// Browsing order of catalog sections; unknown third-party categories follow alphabetically.
const SECTION_ORDER = ['Documents', 'Convert', 'Files', 'Text', 'Data', 'Create', 'AI'];
const DEFAULT_PINS = ['pentad.pdf', 'pentad.images', 'pentad.media', 'pentad.translate'];

// Categories in browsing order, so filter chips read in the same order as the sections below them.
export function orderedCategories(categories) {
  const rank = category => {
    const index = SECTION_ORDER.indexOf(category);
    return index < 0 ? SECTION_ORDER.length : index;
  };
  return [...new Set(categories || [])].sort((a, b) => rank(a) - rank(b) || a.localeCompare(b));
}

// The resting catalog (no query, filter or pending input) reads as sections; any filtering stays flat.
export function catalogRows(entries, { sectioned = false } = {}) {
  const rank = category => {
    const index = SECTION_ORDER.indexOf(category);
    return index < 0 ? SECTION_ORDER.length : index;
  };
  const rows = (entries || []).map(entry => ({ entry, manifest: entry.manifest, section: sectioned ? entry.manifest.tool.category : '' }));
  if (!sectioned) return rows;
  return rows.sort((a, b) => rank(a.section) - rank(b.section) || a.section.localeCompare(b.section)
    || a.manifest.name.localeCompare(b.manifest.name));
}

// Pinned tiles: favorites first, then recent tools, then built-in suggestions, without repeats.
export function pinnedTools(entries, favorites = [], recent = [], limit = 4) {
  const byId = new Map((entries || []).map(entry => [entry.manifest.id, entry]));
  const picked = [];
  for (const id of [...favorites, ...recent, ...DEFAULT_PINS]) {
    if (byId.has(id) && !picked.includes(byId.get(id))) picked.push(byId.get(id));
    if (picked.length >= limit) break;
  }
  return picked;
}

// Bytes a tool must hold in memory. File references (a URI without inline value) are read by
// the tool from disk, so only their URI counts.
export function inputBytes(items) {
  return (items || []).reduce((sum, item) => sum + (item.kind === 'file' && item.value === undefined ? utf8Length(item.uri ?? '')
    : Number.isFinite(item.sizeBytes) ? item.sizeBytes : utf8Length(item.value ?? item.uri ?? '')), 0);
}

export function classifyText(input) {
  const value = String(input ?? '');
  const trimmed = value.trim();
  let kind = 'text';
  let mimeType = 'text/plain';
  if (trimmed) {
    try { JSON.parse(trimmed); kind = 'json'; mimeType = 'application/json'; }
    catch (error) {
      if (/^https?:\/\/(?:\[[0-9a-f:]+\]|[a-z0-9.-]+)(?::\d{1,5})?(?:[/?#][^\s]*)?$/i.test(trimmed)) { kind = 'url'; mimeType = 'text/uri-list'; }
      if (kind === 'text' && /^#(?:[\da-f]{3,4}|[\da-f]{6}|[\da-f]{8})$/i.test(trimmed)) {
        kind = 'color'; mimeType = 'text/x-color';
      }
    }
  }
  return { kind, mimeType, value, compatibleTypes: [...new Set([mimeType, 'text/plain'])] };
}

export function parseUriList(input) {
  const lines = String(input ?? '').split(/\r?\n/).map(line => line.trim()).filter(line => line && !line.startsWith('#'));
  if (!lines.length) return { ok: false, reason: 'empty', items: [] };
  const items = [];
  for (const value of lines) {
    const localFile = /^file:\/\/([^/]*)(\/[^\s]*)$/i.exec(value);
    const remoteUrl = /^(https?):\/\/(?:\[[0-9a-f:]+\]|[a-z0-9.-]+)(?::\d{1,5})?(?:[/?#][^\s]*)?$/i.test(value);
    if (localFile) {
      if (localFile[1] && localFile[1].toLowerCase() !== 'localhost') return { ok: false, reason: 'remote-file-uri', items: [] };
      items.push({ kind: 'file', mimeType: 'application/octet-stream', uri: value });
    } else if (remoteUrl) {
      items.push({ kind: 'url', mimeType: 'text/uri-list', value });
    } else return { ok: false, reason: 'unsupported-uri', items: [] };
  }
  return { ok: true, items };
}

export function mimeMatches(accepted, actual) {
  return (accepted || []).some(pattern => {
    if (pattern === actual) return true;
    if (!pattern.endsWith('/*')) return false;
    return actual.startsWith(pattern.slice(0, -1));
  });
}

export function compatibleTools(entries, input) {
  const items = Array.isArray(input) ? input : [input];
  if (!items.length) return [];
  let size;
  return (entries || []).filter(entry => {
    const tool = entry?.manifest?.tool;
    if (!tool || items.length > tool.maxItems || items.length > 1 && !tool.multiple) return false;
    // The UTF-8 size is the same for every candidate tool.
    if (size === undefined) size = inputBytes(items);
    return size <= tool.maxBytes && items.every(item =>
      (item.compatibleTypes || [item.mimeType]).some(type => mimeMatches(tool.accepts, type)));
  });
}

export function mergeDraft(current, incoming, choice = '') {
  if (!current) return { ok: true, value: incoming };
  if (choice === 'replace') return { ok: true, value: incoming };
  if (choice === 'append') return { ok: true, value: current + incoming };
  return { ok: false, reason: 'choose-replace-or-append' };
}

// Internal text-tool ingress. Validate before callers replace their persisted draft.
export function mergeTextInput(current, items, choice, maxBytes, appendSeparator = '') {
  if (typeof current !== 'string' || !Array.isArray(items) || !items.length
      || items.some(item => !item || typeof item.value !== 'string')
      || !['', 'replace', 'append'].includes(choice)
      || !Number.isSafeInteger(maxBytes) || maxBytes < 1)
    return { ok: false, reason: 'invalid-input' };
  const incoming = items.map(item => item.value).join('\n');
  const merged = mergeDraft(current, choice === 'append' && current ? appendSeparator + incoming : incoming, choice);
  if (!merged.ok) return merged;
  return utf8Length(merged.value) > maxBytes ? { ok: false, reason: 'too-large' } : merged;
}

export function cleanText(input) {
  return String(input ?? '').replace(/\r\n?/g, '\n').split('\n')
    .map(line => line.replace(/[\t ]+$/g, '')).join('\n').replace(/^\n+|\n+$/g, '');
}

// The rendered viewBox includes the quiet zone and any decorative outer margin.
function qrSvgSide(svg) {
  const box = /viewBox="0 0 (\d+) \1"/.exec(String(svg ?? ''));
  return box ? Number(box[1]) : 0;
}

export function qrModules(svg) {
  const text = String(svg ?? '');
  const box = qrSvgSide(text);
  const margin = /translate\((\d+),\1\)/.exec(text);
  const side = box - 2 * (margin ? Number(margin[1]) : 0);
  return side > 0 ? side : 0;
}

export function qrPngPixels(svg, scale) {
  const side = qrSvgSide(svg), modules = qrModules(svg);
  return (scale === 8 || scale === 16) && modules >= 21 && modules <= 177 && (modules - 21) % 4 === 0
    && (side === modules + 8 || side === modules + 14) ? side * scale : 0;
}

// Opaque, dark-on-light QR palettes keep the quiet zone and finder geometry intact.
export const qrStyles = Object.freeze([
  Object.freeze({ id: 'classic', label: 'Classic', foreground: '#000000', background: '#FFFFFF' }),
  Object.freeze({ id: 'ocean', label: 'Ocean', foreground: '#123A59', background: '#E8F7FF' }),
  Object.freeze({ id: 'plum', label: 'Plum', foreground: '#4D184E', background: '#FFF1FB' }),
  Object.freeze({ id: 'custom', label: 'Custom' }),
]);

const qrHex = value => typeof value === 'string' && /^#[0-9a-f]{6}$/i.test(value) ? value.slice(1).toUpperCase() : '';
function qrLuminance(hex) {
  const channels = [0, 2, 4].map(i => parseInt(hex.slice(i, i + 2), 16) / 255)
    .map(v => v <= 0.04045 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4);
  return channels[0] * 0.2126 + channels[1] * 0.7152 + channels[2] * 0.0722;
}

export function qrPalette(id, foreground, background) {
  const preset = qrStyles.find(style => style.id === id);
  if (!preset) return null;
  const fg = qrHex(id === 'custom' ? foreground : preset.foreground);
  const bg = qrHex(id === 'custom' ? background : preset.background);
  if (!fg || !bg) return null;
  const dark = qrLuminance(fg), light = qrLuminance(bg);
  if (light < 0.65 || (light + 0.05) / (dark + 0.05) < 7) return null;
  return { foreground: fg, background: bg };
}

export const qrShapes = Object.freeze([
  Object.freeze({ id: 'square', label: 'Square' }),
  Object.freeze({ id: 'rounded', label: 'Rounded' }),
  Object.freeze({ id: 'dots', label: 'Dots' }),
]);

export const qrFrames = Object.freeze([
  Object.freeze({ id: 'none', label: 'No frame' }),
  Object.freeze({ id: 'outline', label: 'Outline' }),
  Object.freeze({ id: 'corners', label: 'Corners' }),
]);

export const qrEyes = Object.freeze([
  Object.freeze({ id: 'square', label: 'Square' }),
  Object.freeze({ id: 'rounded', label: 'Rounded' }),
  Object.freeze({ id: 'ring', label: 'Ring' }),
  Object.freeze({ id: 'duotone', label: 'Two-tone' }),
]);

// Blank optional inks mean no gradient or a finder matching the body. The helper
// independently validates every interpolated band before drawing either format.
export function qrAppearance(style, foreground, background, gradient = '', eyeOuter = '', eyeCenter = '') {
  const base = qrPalette(style, foreground, background);
  if (!base) return null;
  const colors = [gradient, eyeOuter, eyeCenter].map(value => value === '' ? '' : qrPalette('custom', value, '#' + base.background)?.foreground ?? null);
  if (colors.includes(null)) return null;
  return { foreground: base.foreground, background: base.background, gradient: colors[0], eyeOuter: colors[1], eyeCenter: colors[2] };
}

// Renderer presets belong to Pentad Tools, not the Shell. Only supported
// protocol-1 metadata becomes editable UI state; nothing here executes a command.
export function qrCatalogResult(output) {
  if (typeof output !== 'string' || output.length > 524288) return null;
  try {
    const result = JSON.parse(output);
    if (result?.protocol !== 1 || result.qrProtocol !== 1 || !Array.isArray(result.qrThemes)
        || result.qrThemes.length < 1 || result.qrThemes.length > 16) return null;
    const themes = [{ id: 'manual', label: 'Manual' }];
    const ids = new Set(['manual']);
    for (const theme of result.qrThemes) {
      if (!theme || typeof theme.id !== 'string' || !/^[a-z][a-z0-9-]{0,31}$/.test(theme.id)
          || ids.has(theme.id) || typeof theme.label !== 'string' || !theme.label.trim()
          || theme.label.length > 40 || /[\x00-\x1f\x7f]/.test(theme.label)
          || !qrShapes.some(item => item.id === theme.shape)
          || !qrFrames.some(item => item.id === theme.frame)
          || !qrEyes.some(item => item.id === theme.eye)) return null;
      const inks = ['foreground', 'background', 'gradient', 'eyeOuter', 'eyeCenter'].map((key, index) => {
        const value = theme[key];
        if (index >= 2 && (value === undefined || value === '')) return '';
        return typeof value === 'string' && /^[a-f0-9]{6}$/i.test(value) ? '#' + value.toUpperCase() : null;
      });
      if (inks.includes(null) || !qrAppearance('custom', ...inks)) return null;
      const [foreground, background, gradient, eyeOuter, eyeCenter] = inks;
      themes.push({ id: theme.id, label: theme.label, foreground, background, gradient, eyeOuter, eyeCenter,
        shape: theme.shape, frame: theme.frame, eye: theme.eye });
      ids.add(theme.id);
    }
    return themes;
  } catch (error) { return null; }
}

// A helper result is bounded before parsing. The owned matrix has no paths or native objects.
export function qrPreviewResult(output) {
  if (typeof output !== 'string' || output.length > 1500000) return null;
  try {
    const result = JSON.parse(output);
    if (!result || typeof result !== 'object') return null;
    if (result.ok !== true) return { ok: false, reason: result.reason };
    const matrix = result.matrix, n = Array.isArray(matrix) ? matrix.length : 0;
    if (n < 21 || n > 177 || (n - 21) % 4 !== 0 || matrix.some(row => typeof row !== 'string' || row.length !== n || /[^01]/.test(row))) return null;
    if (typeof result.svg !== 'string' || !result.svg.startsWith('<svg ') || qrModules(result.svg) !== n || !qrPngPixels(result.svg, 8)) return null;
    const frame = result.frame === undefined ? 'none' : result.frame;
    if (!qrFrames.some(item => item.id === frame) || qrSvgSide(result.svg) !== n + (frame === 'none' ? 8 : 14)) return null;
    const eye = result.eye === undefined ? 'square' : result.eye;
    const gradient = result.gradient === undefined ? false : result.gradient;
    const accents = [result.gradientEnd, result.eyeOuter, result.eyeCenter].map(value => value === undefined ? '' : value);
    if (!qrEyes.some(item => item.id === eye) || typeof gradient !== 'boolean'
        || accents.some(value => typeof value !== 'string' || (value !== '' && !/^[0-9A-F]{6}$/.test(value)))
        || gradient !== !!accents[0]) return null;
    return { ok: true, matrix, svg: result.svg, frame, eye, gradient, gradientEnd: accents[0], eyeOuter: accents[1], eyeCenter: accents[2] };
  } catch (error) { return null; }
}

export function formatJson(input) {
  try { return { ok: true, value: JSON.stringify(JSON.parse(String(input)), null, 2), mimeType: 'application/json' }; }
  catch (error) { return { ok: false, reason: error.message || 'Invalid JSON' }; }
}

const unitFactors = Object.freeze({
  length: { m: 1, km: 1000, cm: 0.01, mm: 0.001, mi: 1609.344, ft: 0.3048 },
  mass: { kg: 1, g: 0.001, mg: 0.000001, lb: 0.45359237, oz: 0.028349523125 },
  time: { s: 1, min: 60, h: 3600, day: 86400 },
});
export function convertUnit(input, from, to, category = 'length') {
  if (String(input).trim() === '') return { ok: false, reason: 'Enter a finite number' };
  const number = Number(input);
  if (!Number.isFinite(number)) return { ok: false, reason: 'Enter a finite number' };
  if (category === 'temperature') {
    const valid = ['C', 'F', 'K'];
    if (!valid.includes(from) || !valid.includes(to)) return { ok: false, reason: 'Unsupported temperature unit' };
    const kelvin = from === 'C' ? number + 273.15 : from === 'F' ? (number - 32) * 5 / 9 + 273.15 : number;
    const result = to === 'C' ? kelvin - 273.15 : to === 'F' ? (kelvin - 273.15) * 9 / 5 + 32 : kelvin;
    if (!Number.isFinite(result)) return { ok: false, reason: 'Conversion is outside the supported range' };
    return { ok: true, value: Number(result.toPrecision(12)), mimeType: 'text/plain' };
  }
  const factors = unitFactors[category];
  if (!factors || !own(factors, from) || !own(factors, to)) return { ok: false, reason: 'Unsupported unit pair' };
  const result = number * factors[from] / factors[to];
  if (!Number.isFinite(result)) return { ok: false, reason: 'Conversion is outside the supported range' };
  return { ok: true, value: Number(result.toPrecision(12)), mimeType: 'text/plain' };
}

// The unit converter is a readout: one amount, shown in every unit of its kind at once.
export const unitCategories = Object.freeze([
  { id: 'length', label: 'Length', units: [
    { id: 'km', label: 'Kilometres', symbol: 'km' }, { id: 'm', label: 'Metres', symbol: 'm' },
    { id: 'cm', label: 'Centimetres', symbol: 'cm' }, { id: 'mm', label: 'Millimetres', symbol: 'mm' },
    { id: 'mi', label: 'Miles', symbol: 'mi' }, { id: 'ft', label: 'Feet', symbol: 'ft' }] },
  { id: 'mass', label: 'Mass', units: [
    { id: 'kg', label: 'Kilograms', symbol: 'kg' }, { id: 'g', label: 'Grams', symbol: 'g' },
    { id: 'mg', label: 'Milligrams', symbol: 'mg' }, { id: 'lb', label: 'Pounds', symbol: 'lb' },
    { id: 'oz', label: 'Ounces', symbol: 'oz' }] },
  { id: 'time', label: 'Time', units: [
    { id: 's', label: 'Seconds', symbol: 's' }, { id: 'min', label: 'Minutes', symbol: 'min' },
    { id: 'h', label: 'Hours', symbol: 'h' }, { id: 'day', label: 'Days', symbol: 'day' }] },
  { id: 'temperature', label: 'Temp', name: 'Temperature', units: [
    { id: 'C', label: 'Celsius', symbol: '°C' }, { id: 'F', label: 'Fahrenheit', symbol: '°F' },
    { id: 'K', label: 'Kelvin', symbol: 'K' }] },
]);
const unitAliases = Object.freeze({ '°c': 'C', 'c': 'C', '°f': 'F', 'f': 'F', 'k': 'K', 'sec': 's', 'hr': 'h', 'hrs': 'h', 'days': 'day', 'd': 'day', 'lbs': 'lb', 'feet': 'ft', 'foot': 'ft' });
export function unitCategory(id) {
  return unitCategories.find(category => category.id === id) || unitCategories[0];
}
// Finds the unit typed after the number ("42 km", "-3.5°F"): { number, unit, category } or a reason.
export function parseAmount(input) {
  const match = /^\s*([-+]?(?:\d+\.?\d*|\.\d+)(?:e[-+]?\d+)?)\s*([^\d\s][^\s]*)?\s*$/i.exec(String(input));
  if (!match) return { ok: false, reason: 'Enter a finite number' };
  const number = Number(match[1]);
  if (!Number.isFinite(number)) return { ok: false, reason: 'Enter a finite number' };
  if (!match[2]) return { ok: true, number, unit: '', category: '' };
  const typed = match[2];
  const key = own(unitAliases, typed.toLowerCase()) ? unitAliases[typed.toLowerCase()] : typed;
  for (const category of unitCategories) {
    const unit = category.units.find(item => item.id === key || item.id.toLowerCase() === key.toLowerCase() || item.symbol === typed);
    if (unit) return { ok: true, number, unit: unit.id, category: category.id };
  }
  return { ok: false, reason: 'Unknown unit: ' + typed };
}
// Every other unit of the category for the amount: { ok, value: [{ id, label, value }] }.
export function convertAll(input, from, categoryId) {
  const parsed = parseAmount(input);
  if (!parsed.ok) return parsed;
  const category = unitCategory(parsed.category || categoryId);
  const source = parsed.unit || from;
  if (!category.units.some(unit => unit.id === source)) return { ok: false, reason: 'Unsupported unit pair' };
  const rows = [];
  for (const unit of category.units) {
    if (unit.id === source) continue;
    const r = convertUnit(String(parsed.number), source, unit.id, category.id);
    if (!r.ok) return r;
    rows.push({ id: unit.id, label: unit.label, value: String(r.value) + ' ' + unit.symbol });
  }
  return { ok: true, value: rows, from: source, category: category.id };
}

// The JSON check as a readout: what the text is, then the same data formatted and minified.
function jsonShape(data) {
  if (Array.isArray(data)) return data.length === 1 ? 'array of 1 item' : 'array of ' + data.length + ' items';
  if (data === null) return 'null';
  if (typeof data === 'object') {
    const keys = Object.keys(data).length;
    return keys === 1 ? 'object with 1 key' : 'object with ' + keys + ' keys';
  }
  return typeof data;
}
export function jsonReadout(input) {
  let data;
  try { data = JSON.parse(String(input)); }
  catch (error) { return { ok: false, reason: error.message || 'Invalid JSON' }; }
  return { ok: true, value: {
    summary: 'Valid, ' + jsonShape(data),
    formatted: JSON.stringify(data, null, 2),
    minified: JSON.stringify(data),
  } };
}

export function toolSymbol(id) {
    return ({ 'pentad.json': 'tools/data-object', 'pentad.text-cleaner': 'media/format-align-left',
        'pentad.units': 'tools/straighten', 'pentad.qr': 'tools/qr-code-2', 'pentad.chat': 'tools/chat-bubble',
        'pentad.pdf': 'tools/picture-as-pdf', 'pentad.images': 'tools/image', 'pentad.image-text': 'ocr',
        'pentad.media': 'tools/movie', 'pentad.archive': 'tools/folder-zip', 'pentad.checksum': 'tools/fingerprint',
        'pentad.translate': 'translate', 'pentad.codec': 'tools/code', 'pentad.timestamp': 'tools/schedule',
        'pentad.color': 'tools/palette', 'pentad.text-case': 'tools/match-case', 'pentad.yaml': 'tools/data-array' })[id] || 'tools/extension';
}
