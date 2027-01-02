import { english } from './i18n.mjs';
import { geometryProblem, outputSize } from './image-geometry.mjs';
import { mimeMatches, toolEntries, compatibleTools, parseUriList } from './tool-catalog.mjs';
import { utf8Length } from './worker-protocol.mjs';
import { TOOL_TEXT_LIMIT, completeArchivedText, wellFormedText } from './result-text.mjs';

// Declarative actions for the sidebar file tools. Each action names an operation of
// tools/pentad_file_tool.py, which validates everything again before running a CLI.
export const LOCAL_FILE = 'application/x-pentad-local-file';
const MINUTE = 60000;
const ARCHIVES = ['application/zip', 'application/x-7z-compressed', 'application/vnd.rar', 'application/x-rar-compressed',
  'application/x-tar', 'application/gzip', 'application/x-gzip', 'application/x-xz', 'application/zstd', 'application/x-bzip2',
  'application/x-compressed-tar', 'application/x-zstd-compressed-tar', 'application/x-xz-compressed-tar', 'application/java-archive'];

const choice = (id, label, choices, value) => ({ id, label, type: 'choice', default: value, choices: choices.map(([key, text]) => ({ id: key, text })) });
const text = (id, label, placeholder, required = true, pattern = null) => ({ id, label, type: 'text', placeholder, required, pattern });
const password = (id = 'password', label = 'Password', required = true) => ({ id, label, type: 'password', placeholder: label, required });
// A password most files do not have: the field appears only after the helper says this one needs it.
const askedPassword = () => ({ id: 'password', label: 'Password', type: 'password', placeholder: 'Password', required: false, onRequest: true });
// Object spread is unavailable in Qt's JavaScript engine, so patterns travel as parameters.
const pages = (required = true) => text('pages', 'Pages', required ? '1-3, 5, 8-' : 'All pages', required, /^(?:[\d\s,-]|z|end|last)*$/i);

// Spoken languages for the speech actions; Detect lets the model decide.
const LANG = [['auto', 'Detect'], ['en', 'English'], ['uk', 'Ukrainian'], ['de', 'German'], ['fr', 'French'], ['es', 'Spanish'], ['it', 'Italian'], ['pl', 'Polish'], ['pt', 'Portuguese']];

// Drawn together by ImageGeometryEditor. Flat keys travel through existing jobs/retry/drafts.
const geometry = (id, value = '') => ({id, default: value, type: 'geometry'});

const toolActions = {
  'pentad.pdf': [
    { id: 'pdf.compress', label: 'Compress', verb: 'Compress', options: [choice('level', 'Quality', [['screen', 'Small'], ['ebook', 'Balanced'], ['printer', 'High']], 'ebook')], timeoutMs: 15 * MINUTE },
    { id: 'pdf.extract', label: 'Extract pages', verb: 'Extract', max: 1, options: [pages()] },
    { id: 'pdf.delete', label: 'Delete pages', verb: 'Delete pages', max: 1, options: [pages()] },
    { id: 'pdf.merge', label: 'Merge', verb: 'Merge', min: 2, timeoutMs: 10 * MINUTE },
    { id: 'pdf.split', label: 'Split', verb: 'Split', max: 1, options: [choice('every', 'Every', [['1', 'Page'], ['2', '2 pages'], ['5', '5 pages'], ['10', '10 pages']], '1')] },
    { id: 'pdf.rotate', label: 'Rotate', verb: 'Rotate', options: [choice('angle', 'Turn', [['90', 'Right'], ['180', 'Upside down'], ['270', 'Left']], '90'), pages(false)] },
    { id: 'pdf.images', label: 'To images', verb: 'Render', max: 1, options: [choice('format', 'Format', [['png', 'PNG'], ['jpeg', 'JPEG']], 'png'), choice('dpi', 'Resolution', [['72', '72 dpi'], ['150', '150 dpi'], ['300', '300 dpi']], '150')], timeoutMs: 15 * MINUTE },
    { id: 'pdf.text', label: 'To text', verb: 'Extract text', max: 1, textResult: true },
    { id: 'pdf.unlock', label: 'Unlock', verb: 'Unlock', max: 1, options: [password()] },
    { id: 'pdf.lock', label: 'Protect', verb: 'Protect', max: 1, options: [password('password', 'New password')] },
  ],
  'pentad.images': [
    { id: 'image.convert', label: 'Convert', verb: 'Convert', options: [choice('format', 'Format', [['jpg', 'JPG'], ['png', 'PNG'], ['webp', 'WebP'], ['avif', 'AVIF'], ['heic', 'HEIC']], 'jpg')] },
    { id: 'image.resize', label: 'Resize', verb: 'Resize', options: [
      geometry('mode', 'side'), geometry('size', '1920'), geometry('width'), geometry('height')] },
    { id: 'image.crop', label: 'Crop', verb: 'Crop', max: 1, options: [
      geometry('x'), geometry('y'), geometry('cropWidth'), geometry('cropHeight'), geometry('sourceStamp'), geometry('outputSize')] },
    { id: 'image.compress', label: 'Compress', verb: 'Compress', options: [choice('quality', 'Quality', [['60', 'Small'], ['75', 'Balanced'], ['85', 'High']], '75')] },
    { id: 'image.strip', label: 'Remove metadata', verb: 'Remove metadata' },
    { id: 'image.rotate', label: 'Rotate', verb: 'Rotate', options: [choice('transform', 'Turn', [['90', 'Right'], ['270', 'Left'], ['180', '180°'], ['flip-h', 'Mirror'], ['flip-v', 'Flip']], '90')] },
    { id: 'image.pdf', label: 'To PDF', verb: 'Make PDF', timeoutMs: 10 * MINUTE },
  ],
  'pentad.image-text': [
    { id: 'image.ocr', label: 'Recognize text', verb: 'Recognize', max: 20, textResult: true, options: [{ id: 'language', label: 'Language', type: 'choice', source: 'ocr-languages', default: 'eng', choices: [] }], timeoutMs: 10 * MINUTE },
    { id: 'image.barcode', label: 'Read QR code', verb: 'Read', max: 20, textResult: true },
  ],
  'pentad.media': [
    { id: 'media.video', label: 'Compress video', verb: 'Compress', accepts: ['video/*'], max: 20, options: [choice('quality', 'Quality', [['small', 'Small'], ['balanced', 'Balanced'], ['high', 'High']], 'balanced'), choice('height', 'Size', [['keep', 'Original'], ['1080', '1080p'], ['720', '720p'], ['480', '480p']], 'keep')], timeoutMs: 120 * MINUTE },
    { id: 'media.gif', label: 'To GIF', verb: 'Make GIF', accepts: ['video/*'], max: 10, options: [choice('width', 'Width', [['320', '320'], ['480', '480'], ['640', '640'], ['800', '800']], '480'), choice('fps', 'Frame rate', [['10', '10 fps'], ['15', '15 fps'], ['24', '24 fps']], '15')], timeoutMs: 30 * MINUTE },
    { id: 'media.audio', label: 'Audio', verb: 'Convert', options: [choice('format', 'Format', [['mp3', 'MP3'], ['m4a', 'M4A'], ['opus', 'Opus'], ['flac', 'FLAC'], ['wav', 'WAV']], 'mp3')], timeoutMs: 60 * MINUTE },
    { id: 'media.trim', label: 'Trim', verb: 'Trim', max: 1, options: [text('start', 'From', '0:00', false, /^[\d:.\s]*$/), text('end', 'To', 'End', false, /^[\d:.\s]*$/)], timeoutMs: 30 * MINUTE },
    { id: 'media.vertical', label: 'Vertical video', verb: 'Make vertical', accepts: ['video/*'], max: 10, options: [choice('fit', 'Fit', [['crop', 'Crop the middle'], ['blur', 'Whole, blurred behind']], 'crop'), choice('marks', 'Marks', [['on', 'On'], ['off', 'Off']], 'on'), Object.assign(text('title', 'Caption', 'Words under the picture', false), { when: { id: 'marks', equals: 'on' } }), text('start', 'From', '0:00', false, /^[\d:.\s]*$/), text('end', 'To', 'End', false, /^[\d:.\s]*$/)], timeoutMs: 60 * MINUTE },
    { id: 'media.subtitles', label: 'Subtitles', verb: 'Write subtitles', accepts: ['video/*', 'audio/*'], max: 5, options: [choice('language', 'Language', LANG, 'auto'), choice('format', 'Format', [['srt', 'SRT'], ['vtt', 'WebVTT']], 'srt'), choice('words', 'Words per line', [['5', '5'], ['7', '7'], ['12', '12']], '7'), choice('burn', 'Into the picture', [['no', 'No, a file'], ['yes', 'Yes']], 'no')], timeoutMs: 180 * MINUTE },
    { id: 'media.silence', label: 'Trim silence', verb: 'Trim silence', accepts: ['video/*', 'audio/*'], max: 1, options: [choice('language', 'Language', LANG, 'auto'), choice('padding', 'Around words', [['small', 'Tight'], ['normal', 'Normal'], ['loose', 'Loose']], 'normal'), choice('subtitles', 'Subtitles too', [['no', 'No'], ['yes', 'Yes']], 'no')], timeoutMs: 180 * MINUTE },
    { id: 'media.fit', label: 'Fit for chat', verb: 'Fit', accepts: ['video/*'], max: 10, options: [choice('size', 'Size', [['8', '8 MB'], ['10', '10 MB'], ['25', '25 MB'], ['50', '50 MB']], '10'), text('start', 'From', '0:00', false, /^[\d:.\s]*$/), text('end', 'To', 'End', false, /^[\d:.\s]*$/)], timeoutMs: 60 * MINUTE },
  ],
  'pentad.archive': [
    { id: 'archive.extract', label: 'Extract', verb: 'Extract', accepts: ARCHIVES, max: 20, options: [askedPassword()], timeoutMs: 20 * MINUTE },
    { id: 'archive.create', label: 'Compress', verb: 'Pack', options: [choice('format', 'Format', [['zip', 'ZIP'], ['7z', '7z'], ['tar.zst', 'tar.zst']], 'zip')], timeoutMs: 30 * MINUTE },
  ],
  'pentad.checksum': [
    { id: 'checksum', label: 'Checksum', verb: 'Calculate', textResult: true, options: [choice('algorithm', 'Algorithm', [['sha256', 'SHA-256'], ['sha512', 'SHA-512'], ['sha1', 'SHA-1'], ['md5', 'MD5'], ['blake2b', 'BLAKE2b']], 'sha256'), text('expected', 'Compare with', 'Expected hash (optional)', false)], timeoutMs: 20 * MINUTE },
  ],
};

export const dialogFilters = {
  'pentad.pdf': ['PDF documents (*.pdf *.PDF)'],
  'pentad.images': ['Images (*.png *.jpg *.jpeg *.webp *.avif *.heic *.heif *.gif *.bmp *.tif *.tiff *.svg *.jxl)'],
  'pentad.image-text': ['Images (*.png *.jpg *.jpeg *.webp *.avif *.heic *.gif *.bmp *.tif *.tiff)'],
  'pentad.media': ['Video and audio (*.mp4 *.mkv *.webm *.mov *.avi *.m4v *.mp3 *.m4a *.opus *.ogg *.flac *.wav *.aac)'],
  'pentad.archive': ['All files (*)'],
  'pentad.checksum': ['All files (*)'],
};

const OCR_NAMES = { eng: 'English', ukr: 'Ukrainian', rus: 'Russian', deu: 'German', fra: 'French', spa: 'Spanish',
  ita: 'Italian', pol: 'Polish', por: 'Portuguese', ces: 'Czech', nld: 'Dutch', tur: 'Turkish', jpn: 'Japanese',
  chi_sim: 'Chinese', kor: 'Korean', ara: 'Arabic', afr: 'Afrikaans', bel: 'Belarusian', heb: 'Hebrew' };

export const fileToolIds = Object.freeze(Object.keys(toolActions));
export function actionsFor(toolId) { return fileToolIds.includes(toolId) ? toolActions[toolId] : []; }

function itemTypes(item) { return item.compatibleTypes || [item.mimeType]; }

export function actionAccepts(action, items) {
  const count = (items || []).length;
  if (count < (action.min || 1) || count > (action.max || 100)) return false;
  return !action.accepts || items.every(item => itemTypes(item).some(type => mimeMatches(action.accepts, type)));
}

export function availableActions(toolId, items) {
  return actionsFor(toolId).filter(action => !(items || []).length || actionAccepts(action, items));
}

// Keeps the chosen action while it still fits; otherwise picks the first that does.
export function pickAction(toolId, items, current) {
  const available = availableActions(toolId, items);
  return (available.find(action => action.id === current) || available[0] || null)?.id || '';
}

export function findAction(toolId, id) { return actionsFor(toolId).find(action => action.id === id) || null; }

export function defaultOptions(action) {
  const options = {};
  for (const option of action?.options || []) options[option.id] = option.default ?? '';
  return options;
}

export function languageChoices(codes) {
  return (codes || []).map(code => ({ id: code, text: OCR_NAMES[code] || code }))
    .sort((a, b) => (a.id === 'eng' ? -1 : b.id === 'eng' ? 1 : a.text.localeCompare(b.text)));
}

// The options a tool view shows: every option except one that waits to be asked for (onRequest),
// until `asked` names it or it already has a value.
export function shownOptions(action, asked, options) {
  return (action?.options || []).filter(option => option.type !== 'geometry' && (!option.onRequest || (asked || []).includes(option.id)
    || String(options?.[option.id] ?? '') !== ''));
}

// Whether an option is shown with the current values: one with `when` { id, equals } only while that
// other option has that value (the caption only while marks are drawn).
export function optionShown(option, options) {
  return !option?.when || String(options?.[option.when.id] ?? '') === option.when.equals;
}

// The option a failed run asks for, or '': a helper that needs a password says so in its reason
// ("… is encrypted; enter its password", "Wrong password").
export function requestedOption(action, reason) {
  if (!/password/i.test(String(reason || ''))) return '';
  const option = (action?.options || []).find(item => item.type === 'password');
  return option ? option.id : '';
}

export function validate(action, items, options) {
  if (!action) return { ok: false, reason: 'Choose an action' };
  const count = (items || []).length;
  if (!count) return { ok: false, reason: 'Add files first' };
  if (count < (action.min || 1)) return { ok: false, reason: `${action.label} needs at least ${action.min} files` };
  if (count > (action.max || 100)) return { ok: false, reason: action.max === 1 ? `${action.label} works on one file at a time` : `${action.label} takes up to ${action.max} files` };
  if (!actionAccepts(action, items)) return { ok: false, reason: `${action.label} does not support some of these files` };
  const problem = geometryProblem(action.id, options || {});
  if (problem) return { ok: false, reason: problem };
  for (const option of action.options || []) {
    const value = String(options?.[option.id] ?? '');
    if (option.required && !(option.type === 'password' ? value.length : value.trim())) return { ok: false, reason: `Enter ${option.label.toLowerCase()}` };
    if (option.pattern && !option.pattern.test(value)) return { ok: false, reason: `Check ${option.label.toLowerCase()}` };
    if (option.type === 'password') {
      if (/[\r\n\0]/.test(value)) return { ok: false, reason: 'The password cannot contain line breaks or NUL' };
      const characters = Array.from(value);
      if (characters.length > 512 || characters.some(ch => ch.length === 1 && ch.charCodeAt(0) >= 0xd800 && ch.charCodeAt(0) <= 0xdfff))
        return { ok: false, reason: 'The password must contain valid Unicode and at most 512 characters' };
      if (action.id === 'pdf.lock' && utf8Length(value) > 127)
        return { ok: false, reason: 'A new PDF password is limited to 127 UTF-8 bytes' };
    }
    if (action.id === 'checksum' && option.id === 'expected' && value.trim()) {
      const digest = value.replace(/\s+/g, '');
      const lengths = { sha256: 64, sha1: 40, md5: 32, sha512: 128, blake2b: 128 };
      const length = lengths[String(options?.algorithm || 'sha256')];
      if (!/^[0-9a-f]+$/i.test(digest) || digest.length !== length)
        return { ok: false, reason: 'Enter the complete expected checksum for the selected algorithm' };
    }
  }
  return { ok: true };
}

export function requestFor(action, items, options) {
  const values = {};
  for (const option of action.options || []) {
    const value = options?.[option.id];
    if (value === undefined || value === null || (option.type === 'password' ? String(value) === '' : String(value).trim() === '') || !optionShown(option, options)) continue;
    values[option.id] = option.type === 'password' ? String(value) : String(value).trim();
  }
  return { operation: action.id, inputs: items.map(item => item.uri), options: values, timeoutMs: action.timeoutMs || 5 * MINUTE };
}

// Accepts only local file references the tool understands; merges with the current list on append.
export function mergeFiles(current, incoming, accepts, choice = '') {
  const files = (incoming || []).filter(item => typeof item?.uri === 'string' && item.uri.startsWith('file://'));
  if (!files.length || files.length !== (incoming || []).length) return { ok: false, reason: 'Only local files can be used here' };
  if (files.some(item => !itemTypes(item).some(type => mimeMatches(accepts, type)))) return { ok: false, reason: 'This tool does not support some of these files' };
  if ((current || []).length && !choice) return { ok: false, reason: 'choose-replace-or-append' };
  const base = choice === 'append' ? current || [] : [];
  const seen = new Set(base.map(item => item.uri));
  const merged = base.concat(files.filter(item => !seen.has(item.uri) && seen.add(item.uri)));
  if (merged.length > 100) return { ok: false, reason: 'Up to 100 files at a time' };
  return { ok: true, files: merged.map(item => ({ kind: 'file', uri: item.uri, name: item.name || fileName(item.uri),
    mimeType: item.mimeType || 'application/octet-stream', sizeBytes: Number.isFinite(item.sizeBytes) ? item.sizeBytes : -1,
    compatibleTypes: itemTypes(item).includes(LOCAL_FILE) ? itemTypes(item) : itemTypes(item).concat([LOCAL_FILE]) })) };
}

export function fileName(uri) {
  const last = String(uri || '').replace(/\/+$/, '').split('/').pop() || '';
  try { return decodeURIComponent(last); } catch (error) { return last; }
}

export function parentUri(uri) { return String(uri || '').replace(/\/[^/]*\/?$/, '') || 'file:///'; }

// What a finished job did to the size, in one line: "2.9 MB → 99 KB · 97% smaller".
export function sizeChange(inputBytes, outputBytes) {
  if (!(inputBytes > 0) || !(outputBytes > 0)) return '';
  const saved = Math.round((1 - outputBytes / inputBytes) * 100);
  const sizes = formatBytes(inputBytes) + ' → ' + formatBytes(outputBytes);
  return saved > 0 ? sizes + ' · ' + saved + '% smaller' : sizes;
}

// The numbers a finished job's card shows: how many files came out, their size, the size before
// and how much smaller they are (0 when not smaller, or unknown).
export function resultFacts(result) {
  const outputs = result && Array.isArray(result.outputs) ? result.outputs : [];
  const outputBytes = result && result.outputBytes > 0 ? result.outputBytes
    : outputs.reduce((sum, item) => sum + (item && item.sizeBytes > 0 ? item.sizeBytes : 0), 0);
  const inputBytes = result && result.inputBytes > 0 ? result.inputBytes : 0;
  const saved = inputBytes > 0 && outputBytes > 0 && outputBytes < inputBytes ? Math.round((1 - outputBytes / inputBytes) * 100) : 0;
  return { count: outputs.length, outputBytes, inputBytes, saved,
    size: outputBytes > 0 ? formatBytes(outputBytes) : '', before: inputBytes > 0 ? formatBytes(inputBytes) : '' };
}

export function formatBytes(bytes) {
  if (!Number.isFinite(bytes) || bytes < 0) return '';
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  let value = bytes, unit = 0;
  while (value >= 1024 && unit < units.length - 1) { value /= 1024; unit++; }
  return unit ? `${value < 10 ? value.toFixed(1) : Math.round(value)} ${units[unit]}` : `${bytes} B`;
}

// The icon of each action on the action dial, relative to assets/icons/material/.
const ACTION_SYMBOLS = {
  'pdf.compress': 'tools/compress', 'pdf.extract': 'tools/content-cut', 'pdf.delete': 'tools/delete', 'pdf.merge': 'tools/call-merge',
  'pdf.split': 'tools/call-split', 'pdf.rotate': 'tools/rotate-right', 'pdf.images': 'tools/image', 'pdf.text': 'tools/text-snippet',
  'pdf.unlock': 'tools/lock-open', 'pdf.lock': 'tools/lock',
  'image.crop': 'screenshot/crop', 'image.convert': 'tools/swap-horiz', 'image.resize': 'tools/aspect-ratio', 'image.compress': 'tools/compress',
  'image.strip': 'tools/location-off', 'image.rotate': 'tools/rotate-right', 'image.pdf': 'tools/picture-as-pdf',
  'image.ocr': 'ocr', 'image.barcode': 'tools/qr-code-2',
  'media.video': 'tools/movie', 'media.gif': 'tools/gif-box', 'media.audio': 'tools/audio-file', 'media.trim': 'tools/content-cut', 'media.vertical': 'tools/aspect-ratio', 'media.fit': 'tools/compress',
  'media.subtitles': 'tools/short-text', 'media.silence': 'tools/space-bar',
  'archive.extract': 'tools/unarchive', 'archive.create': 'tools/folder-zip', checksum: 'tools/fingerprint',
};
export function actionSymbol(action) { return action && ACTION_SYMBOLS[action.id] || 'tools/pages'; }

function choiceText(action, options) {
  return (action.options || []).filter(option => option.type === 'choice' && !option.source).map(option => {
    const value = options && options[option.id] !== undefined ? options[option.id] : option.default;
    const found = option.choices.find(item => item.id === value);
    return found ? found.text : '';
  }).filter(Boolean).join(' · ');
}

// What the chosen action will make of the files, for the preview above the action dial: a short
// before and after line, and how a picture's frame changes (scale, quarter turns, mirror).
// `pixels` is [width, height] of the first file when known. Only facts, never a guessed size.
export function outcome(action, options, items, pixels) {
  const result = { before: '', after: '', scale: 1, turn: 0, mirror: '' };
  const list = items || [];
  if (!action || !list.length) return result;
  const first = list[0];
  const chosen = options || {};
  const size = Array.isArray(pixels) && pixels[0] > 0 && pixels[1] > 0 && list.length === 1 ? pixels : null;
  const extension = /\.([a-z0-9]{1,5})$/i.exec(first.name || '');
  result.before = list.length > 1
    ? list.length + ' files · ' + formatBytes(list.reduce((sum, item) => sum + Math.max(0, item.sizeBytes || 0), 0))
    : size ? size[0] + ' × ' + size[1] : formatBytes(first.sizeBytes);
  result.after = choiceText(action, chosen) || action.label;
  if (action.id === 'image.resize' || action.id === 'image.crop') {
    const value = String(chosen.size ?? '1920'), mode = chosen.mode || 'side';
    const out = size ? outputSize(action.id, chosen, size[0], size[1]) : null;
    if (out) {
      result.scale = Math.min(1, out[0] / size[0], out[1] / size[1]);
      result.after = out[0] + ' × ' + out[1];
    } else if (action.id === 'image.resize' && !geometryProblem(action.id, chosen)) {
      result.scale = value === '50%' ? .5 : .6;
      result.after = mode !== 'side' ? chosen.width + ' × ' + chosen.height : value === '50%' ? 'Half size' : 'Longest side ' + value;
    }
  } else if (action.id === 'image.convert' && extension && list.length === 1) {
    result.before = extension[1].toUpperCase().replace('JPEG', 'JPG');
  } else if (action.id === 'image.rotate' || action.id === 'pdf.rotate') {
    const value = String(chosen.transform || chosen.angle || '90');
    if (value === 'flip-h' || value === 'flip-v') result.mirror = value === 'flip-h' ? 'h' : 'v';
    else result.turn = Number(value) || 0;
  }
  return result;
}

export function runLabel(action, count, text = english.text) {
  if (!action) return text('Run');
  const context = action.id === 'archive.extract' ? 'archive action' : action.id === 'pdf.extract' ? 'pdf action' : '';
  const verb = text(action.verb, context ? { context } : undefined);
  return count > 1 && (action.max || 100) > 1 && action.id !== 'pdf.merge' && action.id !== 'image.pdf'
    && action.id !== 'archive.create' ? text('{action} {count} files', { action: verb, count }) : verb;
}

// Published outputs become hand-off items for other tools; folders stay openable only.
export function outputItems(result) {
  return ((result && result.outputs) || []).filter(item => item.kind === 'file')
    .map(item => ({ kind: 'file', uri: item.uri, name: item.name, mimeType: item.mimeType, sizeBytes: item.sizeBytes,
      compatibleTypes: [item.mimeType, LOCAL_FILE] }));
}

// Named result handoffs contain either actual local file references or inline
// text. Rebuild only the narrow input fields and derive compatible destinations
// from the current catalog (not the displayed row or a caller's target list).
export function prepareResultHandoff(catalog, input) {
  const empty = {items:[], targets:[]};
  if (!Array.isArray(input) || !input.length || input.length > 100) return empty;
  const files = input.every(item => item?.kind === 'file' && item.value === undefined);
  const items = [];
  for (const item of input) {
    if (files) {
      if (typeof item.uri !== 'string' || item.uri.length > 4096 || /[\r\n\0]/.test(item.uri)
          || /[?#]/.test(item.uri) || typeof item.mimeType !== 'string'
          || !/^[a-z0-9.+-]+\/[a-z0-9.+-]+$/i.test(item.mimeType)) return empty;
      try { if (decodeURIComponent(item.uri).includes('\0')) return empty; } catch (error) { return empty; }
      const parsed = parseUriList(item.uri);
      if (!parsed.ok || parsed.items.length !== 1 || parsed.items[0].kind !== 'file' || parsed.items[0].uri !== item.uri) return empty;
      items.push({kind:'file',uri:item.uri,name:fileName(item.uri),mimeType:item.mimeType,
        sizeBytes:Number.isFinite(item.sizeBytes) ? item.sizeBytes : -1,
        compatibleTypes:[item.mimeType,LOCAL_FILE]});
    } else {
      if (!item || !['text','json','url','color'].includes(item.kind) || item.uri !== undefined
          || typeof item.value !== 'string' || !item.value.length || item.value.length > TOOL_TEXT_LIMIT || !wellFormedText(item.value)
          || typeof item.mimeType !== 'string' || !/^(?:text\/[a-z0-9.+-]+|application\/(?:json|yaml))$/i.test(item.mimeType)) return empty;
      items.push({kind:item.kind,mimeType:item.mimeType,value:item.value,
        compatibleTypes:item.mimeType === 'text/plain' ? ['text/plain'] : [item.mimeType,'text/plain']});
    }
  }
  const entries = toolEntries(catalog);
  const unique = entries.filter(entry => entry.builtin === true && entries.filter(other => other.manifest.id === entry.manifest.id).length === 1
    && (entry.manifest.tool.execution === 'local'
      // The existing built-in Chat and Translate acceptInput methods only stage
      // text; sending or translating requires another explicit user action.
      || (!files && (entry.manifest.id === 'pentad.chat' && entry.manifest.tool.execution === 'ai'
        || entry.manifest.id === 'pentad.translate' && entry.manifest.tool.execution === 'network'))));
  const targets = compatibleTools(unique, items).filter(entry => files
    ? fileToolIds.includes(entry.manifest.id) && mergeFiles([],items,entry.manifest.tool.accepts).ok
        && !(entry.manifest.id === 'pentad.image-text' && items.some(item => item.mimeType === 'image/svg+xml'))
    : !fileToolIds.includes(entry.manifest.id)).map(entry => entry.manifest.id);
  return targets.length ? {items,targets} : empty;
}

// Finished Activity results already represent published outputs. No extra
// file copy or hidden export; the selected operation validates its inputs.
export function jobHandoffItems(job) {
  if (job?.state !== 'done') return [];
  const files = outputItems(job);
  if (files.length) return files;
  return completeArchivedText(job) && job.text.length
    ? [{kind:'text',mimeType:'text/plain',value:job.text,compatibleTypes:['text/plain']}] : [];
}

// A QR preview is inline SVG, not a local file. Only a successful explicit
// export can become a file handoff. Keep the destinations local and built-in.
export function qrExportTargets(catalog, format) {
  const mimeType = format === 'PNG' ? 'image/png' : format === 'SVG' ? 'image/svg+xml' : '';
  if (!mimeType) return [];
  const entries = toolEntries(catalog);
  const local = entries.filter(entry => entry.builtin === true && entry.manifest.tool.execution === 'local'
    && fileToolIds.includes(entry.manifest.id) && entries.filter(other => other.manifest.id === entry.manifest.id).length === 1
    // OCR/QR scanning's file chooser does not accept SVG. PNG does.
    && !(format === 'SVG' && entry.manifest.id === 'pentad.image-text'));
  return compatibleTools(local, [{kind:'file', mimeType, compatibleTypes:[mimeType, LOCAL_FILE]}])
    .map(entry => entry.manifest.id);
}

export function qrExportFile(uri, format, reply) {
  const mimeType = format === 'PNG' ? 'image/png' : format === 'SVG' ? 'image/svg+xml' : '';
  const item = reply?.items?.[0];
  if (!mimeType || typeof uri !== 'string' || !uri.startsWith('file:///') || reply?.ok !== true
      || reply.items?.length !== 1 || item?.kind !== 'file' || item.uri !== uri
      || item.mimeType !== mimeType || !Number.isSafeInteger(item.sizeBytes) || item.sizeBytes <= 0
      || item.value !== undefined) return null;
  return {kind:'file',uri,mimeType,name:item.name || fileName(uri),sizeBytes:item.sizeBytes,
    compatibleTypes:[mimeType,LOCAL_FILE]};
}

// --- Drop-time quick actions -------------------------------------------------
// While a file drag hovers the sidebar the files are not read yet, so their type is
// guessed from the name; the reader confirms it after release.
const EXTENSION_TYPES = {
  pdf: 'application/pdf', png: 'image/png', jpg: 'image/jpeg', jpeg: 'image/jpeg', jpe: 'image/jpeg', webp: 'image/webp',
  avif: 'image/avif', heic: 'image/heic', heif: 'image/heif', gif: 'image/gif', bmp: 'image/bmp', tif: 'image/tiff',
  tiff: 'image/tiff', svg: 'image/svg+xml', jxl: 'image/jxl',
  mp4: 'video/mp4', m4v: 'video/mp4', mkv: 'video/x-matroska', webm: 'video/webm', mov: 'video/quicktime', avi: 'video/x-msvideo',
  mp3: 'audio/mpeg', m4a: 'audio/mp4', aac: 'audio/aac', opus: 'audio/ogg', ogg: 'audio/ogg', flac: 'audio/flac', wav: 'audio/x-wav',
  zip: 'application/zip', '7z': 'application/x-7z-compressed', rar: 'application/vnd.rar', tar: 'application/x-tar',
  tgz: 'application/x-compressed-tar', gz: 'application/gzip', xz: 'application/x-xz', zst: 'application/zstd', bz2: 'application/x-bzip2',
  txt: 'text/plain', md: 'text/markdown', json: 'application/json', yaml: 'text/yaml', yml: 'text/yaml', csv: 'text/csv',
};

export function guessMime(name) {
  const match = /\.([a-z0-9]+)$/i.exec(String(name || ''));
  return match && EXTENSION_TYPES[match[1].toLowerCase()] || 'application/octet-stream';
}

// Turns a parsed uri-list into typed file items without touching the disk.
export function guessItems(items) {
  return (items || []).map(item => {
    if (item.kind !== 'file') return item;
    const name = fileName(item.uri);
    const mimeType = guessMime(name);
    return { kind: 'file', uri: item.uri, name, mimeType, sizeBytes: -1, compatibleTypes: [mimeType, LOCAL_FILE], guessed: true };
  });
}

const TOOL_ACCEPTS = {
  'pentad.pdf': ['application/pdf'], 'pentad.images': ['image/*'], 'pentad.image-text': ['image/*'],
  'pentad.media': ['video/*', 'audio/*'], 'pentad.archive': [LOCAL_FILE], 'pentad.checksum': [LOCAL_FILE],
};

// Curated one-step destinations, in the order they are offered. Options preset the action.
const QUICK = [
  { tool: 'pentad.pdf', action: 'pdf.merge', label: 'Merge PDFs', symbol: 'tools/picture-as-pdf' },
  { tool: 'pentad.pdf', action: 'pdf.compress', label: 'Compress PDF', symbol: 'tools/picture-as-pdf' },
  { tool: 'pentad.pdf', action: 'pdf.extract', label: 'Pick pages', symbol: 'tools/picture-as-pdf' },
  { tool: 'pentad.pdf', action: 'pdf.images', label: 'PDF to images', symbol: 'tools/image' },
  { tool: 'pentad.pdf', action: 'pdf.text', label: 'PDF to text', symbol: 'media/format-align-left' },
  { tool: 'pentad.pdf', action: 'pdf.lock', label: 'Protect PDF', symbol: 'lock' },
  { tool: 'pentad.images', action: 'image.convert', options: { format: 'jpg' }, label: 'To JPG', symbol: 'tools/image' },
  { tool: 'pentad.images', action: 'image.convert', options: { format: 'webp' }, label: 'To WebP', symbol: 'tools/image' },
  { tool: 'pentad.images', action: 'image.resize', options: { size: '1920' }, label: 'Resize to 1920', symbol: 'tools/image' },
  { tool: 'pentad.images', action: 'image.compress', label: 'Compress', symbol: 'tools/image' },
  { tool: 'pentad.image-text', action: 'image.ocr', label: 'Copy text', symbol: 'ocr' },
  { tool: 'pentad.images', action: 'image.strip', label: 'Remove metadata', symbol: 'visibility-off' },
  { tool: 'pentad.images', action: 'image.pdf', label: 'Images to PDF', symbol: 'tools/picture-as-pdf' },
  { tool: 'pentad.image-text', action: 'image.barcode', label: 'Read QR code', symbol: 'tools/qr-code-2' },
  { tool: 'pentad.media', action: 'media.video', label: 'Compress video', symbol: 'tools/movie' },
  { tool: 'pentad.media', action: 'media.gif', label: 'Make GIF', symbol: 'tools/movie' },
  { tool: 'pentad.media', action: 'media.vertical', options: { fit: 'blur' }, label: 'Vertical, whole picture', symbol: 'tools/aspect-ratio' },
  { tool: 'pentad.media', action: 'media.audio', options: { format: 'mp3' }, label: 'To MP3', symbol: 'volume-up' },
  { tool: 'pentad.media', action: 'media.trim', label: 'Trim', symbol: 'tools/movie' },
  { tool: 'pentad.media', action: 'media.subtitles', label: 'Subtitles', symbol: 'tools/short-text' },
  { tool: 'pentad.archive', action: 'archive.extract', label: 'Extract here', symbol: 'tools/folder-zip' },
  { tool: 'pentad.archive', action: 'archive.create', options: { format: 'zip' }, label: 'Zip', symbol: 'tools/folder-zip' },
  { tool: 'pentad.checksum', action: 'checksum', label: 'Checksum', symbol: 'tools/fingerprint' },
];

// Stable preset identity for other surfaces; the presentation label and translated
// text never identify an action. Presets in QUICK contain only trusted literals.
function quickId(entry) {
  return entry.action + Object.keys(entry.options || {}).sort().map(key => '.' + key + '.v-' + entry.options[key]).join('');
}

function quickTile(entry) {
  return { id: entry.tool + ':' + entry.action + ':' + JSON.stringify(entry.options || {}), toolId: entry.tool,
    actionId: entry.action, options: entry.options || {}, label: entry.label, symbol: entry.symbol, portableId: quickId(entry) };
}

// Static, ordered presentation descriptors; transport discovery does not copy
// the curated preset catalog or make these options executable on its own.
export function quickActionTiles(availableToolIds) {
  const installed = new Set(availableToolIds || []);
  return QUICK.filter(entry => installed.has(entry.tool)).map(quickTile);
}

// Portable Core actions/v1 discovery metadata for SETUP (not execution). The
// sidebar remains the owner of all options, input validation and job submission.
export function quickActionManifest(availableToolIds) {
  const installed = new Set(availableToolIds || []);
  return { protocol: 1, actions: QUICK.filter(entry => installed.has(entry.tool)).map(entry => {
    const action = findAction(entry.tool, entry.action);
    const types = action.accepts || TOOL_ACCEPTS[entry.tool];
    return { id: quickId(entry), label: entry.label, surfaces: ['context', 'spotlight'],
      input: { kinds: ['file'], mimeTypes: types.filter(type => type !== LOCAL_FILE),
        minimum: action.min || 1, maximum: action.max || 100 },
      effects: ['launch'] };
  }) };
}

export function quickActions(items, availableToolIds, limit = 6) {
  const files = (items || []).filter(item => item.kind === 'file');
  if (!files.length || files.length !== items.length) return [];
  const installed = new Set(availableToolIds || []);
  const tiles = [];
  for (const entry of QUICK) {
    if (!installed.has(entry.tool)) continue;
    const action = findAction(entry.tool, entry.action);
    const accepts = TOOL_ACCEPTS[entry.tool];
    if (!action || !actionAccepts(action, files) || !files.every(item => itemTypes(item).some(type => mimeMatches(accepts, type)))) continue;
    tiles.push(quickTile(entry));
    if (tiles.length >= limit) break;
  }
  return tiles;
}

// Material symbol path (under assets/icons/material) for a file kind, used until a thumbnail loads.
export function symbolForMime(mimeType, kind = 'file') {
  const type = String(mimeType || '');
  if (kind === 'folder' || type === 'inode/directory') return 'tools/folder-open';
  if (kind === 'url' || type === 'text/uri-list') return 'tools/input';
  if (type === 'application/pdf') return 'tools/picture-as-pdf';
  if (type.startsWith('image/')) return 'tools/image';
  if (type.startsWith('video/')) return 'tools/movie';
  if (type.startsWith('audio/')) return 'volume-up';
  if (ARCHIVES.includes(type)) return 'tools/folder-zip';
  if (type.startsWith('text/') || type === 'application/json') return 'media/format-align-left';
  return 'media/description';
}

// A one-word kind for a dragged set, shown under its name.
export function kindLabel(items) {
  const list = items || [];
  if (!list.length) return '';
  if (list.every(item => item.kind === 'url')) return list.length > 1 ? 'Links' : 'Link';
  if (list.every(item => item.kind !== 'file')) return 'Text';
  const types = list.map(item => String(item.mimeType || ''));
  const plural = list.length > 1;
  if (types.every(type => type === 'application/pdf')) return plural ? 'PDF documents' : 'PDF document';
  if (types.every(type => type.startsWith('image/'))) return plural ? 'Images' : 'Image';
  if (types.every(type => type.startsWith('video/'))) return plural ? 'Videos' : 'Video';
  if (types.every(type => type.startsWith('audio/'))) return 'Audio';
  if (types.every(type => ARCHIVES.includes(type))) return plural ? 'Archives' : 'Archive';
  if (types.every(type => type.startsWith('text/') || type === 'application/json')) return plural ? 'Text files' : 'Text file';
  return plural ? 'Files' : 'File';
}

// One short line naming what is being dragged: "report.pdf", "3 images", "2 files".
export function dragSummary(items) {
  const list = items || [];
  if (!list.length) return '';
  if (list.length === 1) return list[0].name || (list[0].kind === 'url' ? 'Link' : 'Text');
  const kinds = new Set(list.map(item => String(item.mimeType || '').split('/')[0]));
  const noun = list.every(item => item.mimeType === 'application/pdf') ? 'PDFs'
    : kinds.size === 1 && kinds.has('image') ? 'images' : kinds.size === 1 && kinds.has('video') ? 'videos'
      : kinds.size === 1 && kinds.has('audio') ? 'audio files' : 'files';
  return `${list.length} ${noun}`;
}
