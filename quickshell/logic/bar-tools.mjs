import { parseRecordingSettings, recordingDefaults } from './capture.mjs';

const isObject = value => value !== null && typeof value === 'object' && !Array.isArray(value);
const clone = value => JSON.parse(JSON.stringify(value));
const flagMap = (items, pick) => { const result = {}; for (const item of items) result[item.id] = pick(item); return Object.freeze(result); };

// Bar tools live in two pills: toggles on the left, one-shot actions on the right.
// `icon` is relative to assets/icons/material/. `visible` is the default for a fresh config.
export const barTools = Object.freeze([
  { id: 'dnd', kind: 'toggle', icon: 'notifications-off-symbolic.svg', label: 'Do not disturb', visible: true },
  { id: 'inhibit', kind: 'toggle', icon: 'coffee-symbolic.svg', label: 'Prevent sleep', visible: true },
  { id: 'night', kind: 'toggle', icon: 'controls/dark-mode-symbolic.svg', label: 'Night light', visible: false },
  { id: 'bluetooth', kind: 'toggle', icon: 'bluetooth-symbolic.svg', label: 'Bluetooth', visible: false },
  { id: 'airplane', kind: 'toggle', icon: 'controls/flight-symbolic.svg', label: 'Airplane mode', visible: false },
  { id: 'saver', kind: 'toggle', icon: 'eco-symbolic.svg', label: 'Power saver', visible: false },
  { id: 'overnight', kind: 'toggle', icon: 'moon-symbolic.svg', label: 'Overnight mode', visible: false },
  { id: 'focus', kind: 'toggle', icon: 'focus-symbolic.svg', label: 'Focus mode', visible: false },
  { id: 'privacy', kind: 'toggle', icon: 'visibility-off-symbolic.svg', label: 'Hide notification text', visible: false },
  // One button for everything on screen: it opens the capture overlay, whose modes and actions reach
  // the tools below. They can still get buttons of their own, but a fresh config shows only this one.
  { id: 'screenshot', kind: 'action', icon: 'screenshot-region-symbolic.svg', label: 'Capture', visible: true },
  { id: 'record', kind: 'action', icon: 'videocam-symbolic.svg', label: 'Record area', visible: false },
  { id: 'ocr', kind: 'action', icon: 'ocr-symbolic.svg', label: 'Recognize text', visible: false },
  { id: 'picker', kind: 'action', icon: 'colorize-symbolic.svg', label: 'Color picker', visible: false },
  { id: 'translate', kind: 'action', icon: 'translate-symbolic.svg', label: 'Translate text', visible: false },
  { id: 'imageSearch', kind: 'action', icon: 'image-search-symbolic.svg', label: 'Search by image', visible: false },
  { id: 'qrScan', kind: 'action', icon: 'tools/qr-code-2-symbolic.svg', label: 'Scan QR code', visible: false },
  { id: 'audioOutput', kind: 'action', icon: 'volume-up-symbolic.svg', label: 'Next audio output', visible: false },
  { id: 'ruler', kind: 'action', icon: 'tools/straighten-symbolic.svg', label: 'Pixel ruler', visible: false },
  { id: 'magnifier', kind: 'action', icon: 'zoom-in-symbolic.svg', label: 'Magnifier', visible: false },
]);

// Actions that run a shell script and block the others until it ends.
export const scriptActions = Object.freeze(['ocr', 'translate', 'image-search', 'qr-scan', 'audio-output', 'ruler', 'magnifier']);
export const magnifierZooms = Object.freeze([2, 3, 4, 6, 8]);

// Engines that accept a pasted clipboard image on their landing page. `upload` marks the ones that also take
// the image as a plain multipart form post, so the picked area is searched without a manual paste.
export const searchEngines = Object.freeze([
  { id: 'google', name: 'Google Lens', url: 'https://lens.google.com/', upload: { url: 'https://lens.google.com/v3/upload?hl=en', field: 'encoded_image' } },
  { id: 'yandex', name: 'Yandex', url: 'https://yandex.com/images/' },
  { id: 'bing', name: 'Bing', url: 'https://www.bing.com/visualsearch' },
  { id: 'tineye', name: 'TinEye', url: 'https://tineye.com/', upload: { url: 'https://tineye.com/search', field: 'image' } },
  { id: 'baidu', name: 'Baidu', url: 'https://graph.baidu.com/pcpage/index?tpl_from=pc' },
  { id: 'sogou', name: 'Sogou', url: 'https://pic.sogou.com/' },
  { id: 'saucenao', name: 'SauceNAO', url: 'https://saucenao.com/', upload: { url: 'https://saucenao.com/search.php', field: 'file' } },
  { id: 'iqdb', name: 'IQDB', url: 'https://iqdb.org/', upload: { url: 'https://iqdb.org/', field: 'file' } },
  { id: 'ascii2d', name: 'ascii2d', url: 'https://ascii2d.net/', upload: { url: 'https://ascii2d.net/search/file', field: 'file' } },
]);

export const colorFormats = Object.freeze(['hex', 'rgb', 'hsl', 'hsv', 'cmyk']);
export const focusFile = '.cache/pentad-focus';
export const inhibitDurations = Object.freeze([0, 900, 1800, 3600, 7200]);

export const overnightEnds = Object.freeze(['07:00', '08:00', '09:00', 'none']);

const targetLanguages = Object.freeze(['EN-US', 'EN-GB', 'CS', 'DE', 'ES', 'FR', 'IT', 'JA', 'PL', 'PT-PT', 'UK', 'ZH']);
export const deeplTargets = targetLanguages;

// The area tools that the Capture button stands for: its overlay modes and menu reach every one of them.
export const captureFolded = Object.freeze(['record', 'ocr', 'picker', 'translate', 'imageSearch', 'qrScan']);

// Version 2 folded the area tools into Capture. Configs saved before it carry every button that used to be
// a default, so reading one turns those off once; whatever is chosen after that is kept.
export const barToolsVersion = 2;

export const barToolsDefaults = Object.freeze({
  version: barToolsVersion,
  show: flagMap(barTools, tool => tool.visible),
  search: Object.freeze({
    mode: 'ask',
    engine: 'google',
    engines: flagMap(searchEngines, () => true),
  }),
  ocr: Object.freeze({ languages: 'eng' }),
  picker: Object.freeze({ format: 'hex' }),
  magnifier: Object.freeze({ zoom: 3 }),
  recording: recordingDefaults,
  translate: Object.freeze({ target: 'EN-US', provider: 'deepl', keyFile: '' }),
  overnight: Object.freeze({ end: '08:00', lighting: Object.freeze({ provider: "auto" }), openrgb: Object.freeze({ start: 'Night', end: 'Day' }), commands: Object.freeze({ start: '', end: '' }) }),
});

const toolIds = new Set(barTools.map(tool => tool.id));
const engineIds = new Set(searchEngines.map(engine => engine.id));

export function parseBarTools(input) {
  if (input === undefined || input === null) return clone(barToolsDefaults);
  if (!isObject(input)) throw new Error('Invalid bar tools');
  const value = clone(barToolsDefaults);
  value.recording = parseRecordingSettings(input.recording);
  if (input.version !== undefined && (!Number.isInteger(input.version) || input.version < 1 || input.version > barToolsVersion))
    throw new Error('Invalid bar tools version');
  if (input.show !== undefined) {
    if (!isObject(input.show)) throw new Error('Invalid bar tool visibility');
    for (const [key, shown] of Object.entries(input.show)) {
      if (!toolIds.has(key)) throw new Error('Unknown bar tool: ' + key);
      if (typeof shown !== 'boolean') throw new Error('Invalid bar tool visibility');
      value.show[key] = shown;
    }
    if ((input.version || 1) < 2) for (const key of captureFolded) value.show[key] = false;
  }
  if (input.search !== undefined) {
    const search = input.search;
    if (!isObject(search)) throw new Error('Invalid image search settings');
    if (search.mode !== undefined) {
      if (!['ask', 'direct'].includes(search.mode)) throw new Error('Invalid image search mode');
      value.search.mode = search.mode;
    }
    if (search.engines !== undefined) {
      if (!isObject(search.engines)) throw new Error('Invalid image search engines');
      for (const [key, enabled] of Object.entries(search.engines)) {
        if (!engineIds.has(key)) throw new Error('Unknown image search engine: ' + key);
        if (typeof enabled !== 'boolean') throw new Error('Invalid image search engines');
        value.search.engines[key] = enabled;
      }
    }
    if (search.engine !== undefined) {
      if (!engineIds.has(search.engine)) throw new Error('Unknown image search engine: ' + search.engine);
      value.search.engine = search.engine;
    }
  }
  if (input.ocr !== undefined) {
    if (!isObject(input.ocr)) throw new Error('Invalid OCR settings');
    if (input.ocr.languages !== undefined) {
      if (typeof input.ocr.languages !== 'string' || !/^[a-z_]{3,12}(\+[a-z_]{3,12}){0,5}$/i.test(input.ocr.languages))
        throw new Error('Invalid OCR languages');
      value.ocr.languages = input.ocr.languages;
    }
  }
  if (input.magnifier !== undefined) {
    if (!isObject(input.magnifier)) throw new Error('Invalid magnifier settings');
    if (input.magnifier.zoom !== undefined) {
      if (!magnifierZooms.includes(input.magnifier.zoom)) throw new Error('Invalid magnifier zoom');
      value.magnifier.zoom = input.magnifier.zoom;
    }
  }
  if (input.picker !== undefined) {
    if (!isObject(input.picker)) throw new Error('Invalid picker settings');
    if (input.picker.format !== undefined) {
      if (!colorFormats.includes(input.picker.format)) throw new Error('Invalid color format');
      value.picker.format = input.picker.format;
    }
  }
  if (input.translate !== undefined) {
    const translate = input.translate;
    if (!isObject(translate)) throw new Error('Invalid translate settings');
    if (translate.target !== undefined) {
      if (!targetLanguages.includes(translate.target)) throw new Error('Invalid translation language');
      value.translate.target = translate.target;
    }
    if (translate.provider !== undefined) {
      if (!['deepl', 'google'].includes(translate.provider)) throw new Error('Invalid translation provider');
      value.translate.provider = translate.provider;
    }
    if (translate.keyFile !== undefined) {
      if (typeof translate.keyFile !== 'string' || translate.keyFile.length > 4096 || /[\x00-\x1f]/.test(translate.keyFile)
        || translate.keyFile !== '' && !translate.keyFile.startsWith('/') && !translate.keyFile.startsWith('~/'))
        throw new Error('Invalid API key file');
      value.translate.keyFile = translate.keyFile;
    }
  }
  if (input.overnight !== undefined) {
    const overnight = input.overnight;
    if (!isObject(overnight)) throw new Error('Invalid overnight settings');
    if (overnight.end !== undefined) {
      if (!overnightEnds.includes(overnight.end)) throw new Error('Invalid overnight end');
      value.overnight.end = overnight.end;
    }
    if (overnight.lighting !== undefined) {
      if (!isObject(overnight.lighting)) throw new Error('Invalid overnight lighting');
      if (overnight.lighting.provider !== undefined) {
        if (!['auto', 'openrgb', 'razer', 'none'].includes(overnight.lighting.provider)) throw new Error('Invalid overnight lighting adapter');
        value.overnight.lighting.provider = overnight.lighting.provider;
      }
    }
    if (overnight.openrgb !== undefined) {
      if (!isObject(overnight.openrgb)) throw new Error('Invalid overnight OpenRGB profiles');
      for (const key of ['start', 'end']) {
        if (overnight.openrgb[key] === undefined) continue;
        if (typeof overnight.openrgb[key] !== 'string' || !/^[\w .-]{1,64}$/.test(overnight.openrgb[key])) throw new Error('Invalid OpenRGB profile');
        value.overnight.openrgb[key] = overnight.openrgb[key];
      }
    }
    if (overnight.commands !== undefined) {
      if (!isObject(overnight.commands)) throw new Error('Invalid overnight commands');
      for (const key of ['start', 'end']) {
        if (overnight.commands[key] === undefined) continue;
        if (typeof overnight.commands[key] !== 'string' || overnight.commands[key].length > 1000) throw new Error('Invalid overnight command');
        value.overnight.commands[key] = overnight.commands[key];
      }
    }
  }
  return value;
}

// The tools to draw, in catalog order: [toggles, actions]. A missing config shows the defaults.
export function visibleTools(config) {
  const show = Object.assign({}, barToolsDefaults.show, isObject(config) && isObject(config.show) ? config.show : {});
  const shown = barTools.filter(tool => show[tool.id] === true);
  return { toggles: shown.filter(tool => tool.kind === 'toggle'), actions: shown.filter(tool => tool.kind === 'action') };
}

export function enabledEngines(config) {
  const flags = Object.assign({}, barToolsDefaults.search.engines,
    isObject(config) && isObject(config.search) && isObject(config.search.engines) ? config.search.engines : {});
  return searchEngines.filter(engine => flags[engine.id] === true);
}

// Direct mode preselects the enabled default; every crop still has a per-use review before transfer.
export function searchPlan(config) {
  const search = isObject(config) && isObject(config.search) ? config.search : {};
  const engines = enabledEngines(config);
  const preferred = engines.find(engine => engine.id === (search.engine || barToolsDefaults.search.engine));
  if (!engines.length) return { kind: 'none', engines };
  if (search.mode === 'direct' && preferred) return { kind: 'direct', engine: preferred, engines };
  return { kind: 'ask', engines };
}

export function searchEngine(id) {
  return searchEngines.find(engine => engine.id === id) || null;
}

// These rows are display data, not caller-supplied URLs. The service builds dispatch arguments from
// its own registry after a reviewed selection returns; config/default changes can never add a target.
export function imageSearchOffers(config, forcedId) {
  const plan = searchPlan(config);
  const preferred = forcedId ? plan.engines.find(engine => engine.id === forcedId)
    : plan.kind === 'direct' ? plan.engine : null;
  if (forcedId && !preferred) return [];
  return (preferred ? [preferred] : plan.engines).map(engine => {
    const target = engine.upload ? engine.upload.url : engine.url;
    return { id: engine.id, name: engine.name, host: target.split('/')[2], sendsImage: !!engine.upload, preferred: !!preferred };
  });
}

// Reject the entire choice if a target is missing, duplicated, stale, disabled or not offered.
// Never downgrade a requested upload to another service or infer consent from a default/empty list.
export function reviewedImageEngines(offers, ids, config) {
  if (!Array.isArray(offers) || !Array.isArray(ids) || !ids.length) return [];
  const enabled = enabledEngines(config);
  const result = [];
  for (const id of ids) {
    const engine = enabled.find(item => item.id === id);
    if (!engine || !offers.some(offer => offer.id === id) || result.includes(engine)) return [];
    result.push(engine);
  }
  return result;
}

export function expandHome(path, home) {
  return path.startsWith('~/') ? String(home || '').replace(/\/$/, '') + path.slice(1) : path;
}

export function focusPath(home) {
  return String(home || '').replace(/\/$/, '') + '/' + focusFile;
}

export function inhibitCommand(seconds) {
  const length = Number.isInteger(seconds) && seconds > 0 && seconds <= 86400 ? String(seconds) : 'infinity';
  return ['systemd-inhibit', '--what=idle:sleep', '--mode=block', '--who=Pentad', '--why=Pentad desktop action', 'sleep', length];
}

export function pickerCommand(format) {
  return ['hyprpicker', '-a', '-f', colorFormats.includes(format) ? format : 'hex'];
}

const languagePattern = /^[a-z_]{3,12}(\+[a-z_]{3,12}){0,5}$/i;
const safeLanguages = languages => languagePattern.test(languages) ? languages : barToolsDefaults.ocr.languages;

// The area is chosen in Pentad's own selection overlay (Screenshot service, `pick`), which hands each
// tool a cropped PNG. The scripts below receive that file as $1 and never select anything themselves.
// A missing program is reported by name instead of failing silently (exit 7).
const need = tools => `for t in ${tools.join(' ')}; do command -v "$t" >/dev/null || { notify-send -a Pentad -- 'Missing tool' "$t"; exit 7; }; done; `;
// Keep only the OCR languages that are installed, so a missing pack degrades to English.
const installedLanguages = languages => `want='${safeLanguages(languages)}'; langs=''; `
  + 'for l in $(printf %s "$want" | tr + \' \'); do tesseract --list-langs 2>/dev/null | grep -qx "$l" && langs="$langs+$l"; done; '
  + 'langs=${langs#+}; [ -n "$langs" ] || langs=eng; ';
const recognize = languages => `${need(['tesseract', 'wl-copy'])}${installedLanguages(languages)}text=$(tesseract "$1" stdout -l "$langs" --psm 6 2>/dev/null | sed '/^[[:space:]]*$/d') || exit 7; `
  + "[ -n \"$text\" ] || { notify-send -a Pentad 'Pentad' 'No text found'; exit 4; }; ";

// $1: the picked PNG.
export function ocrScript(languages) {
  return `${recognize(languages)}printf %s "$text" | wl-copy; notify-send -a Pentad -- 'Text copied' "$text"`;
}

// The OCR tool when the resident worker recognised the text: copy it and tell the user.
// $1: the recognised text, already clipped with clipUtf8 to ocrTextBytes.
export const ocrCopyScript = need(['wl-copy']) + 'printf %s "$1" | wl-copy; notify-send -a Pentad -- \'Text copied\' "$1"';
// One argv entry must stay under the kernel's 128 KiB limit (MAX_ARG_STRLEN).
export const ocrTextBytes = 100000;

// The longest prefix of text that fits in maxBytes of UTF-8, never splitting a character.
export function clipUtf8(text, maxBytes) {
  const value = String(text);
  let bytes = 0;
  for (let index = 0; index < value.length; index++) {
    const code = value.charCodeAt(index);
    const pair = code >= 0xd800 && code <= 0xdbff && index + 1 < value.length;
    const size = code < 0x80 ? 1 : code < 0x800 ? 2 : pair ? 4 : 3;
    if (bytes + size > maxBytes) return value.slice(0, index);
    bytes += size;
    if (pair) index++;
  }
  return value;
}

export { fileUri } from './local-file-uri.mjs';

// The bar consumes the same structured result as the worker/sidebar client.
// Never turn binary into text, trim decoded whitespace or silently join codes.
export function qrScanRecords(value, oneShot = false) {
  if (!isObject(value) || !Array.isArray(value.codes)) return null;
  if (oneShot && (value.ok !== true || value.truncated !== false
      || !Array.isArray(value.outputs) || value.outputs.length !== 0 || value.binaryCodes !== undefined)) return null;
  const binary = oneShot ? [] : value.binaryCodes === undefined ? [] : value.binaryCodes;
  if (!Array.isArray(binary) || value.codes.length + binary.length > 64) return null;
  const records = [];
  let bytes = 0;
  for (const [items, binaryOnly] of [[value.codes, false], [binary, true]]) {
    for (const code of items) {
      if (!isObject(code) || typeof code.type !== 'string' || !/^[A-Za-z0-9/ +.-]{1,64}$/.test(code.type)
          || (oneShot && code.inputIndex !== 0)) return null;
      if (!binaryOnly && typeof code.text === 'string' && code.encoding === undefined && code.dataBase64 === undefined) {
        const text = code.text;
        // Reject unpaired UTF-16 surrogates instead of copying a replacement character.
        if (/[\uD800-\uDBFF](?![\uDC00-\uDFFF])|(?:^|[^\uD800-\uDBFF])[\uDC00-\uDFFF]/.test(text)
            || clipUtf8(text, 8192) !== text) return null;
        for (const ch of text) {
          const n = ch.codePointAt(0);
          bytes += n < 128 ? 1 : n < 2048 ? 2 : n < 65536 ? 3 : 4;
        }
        records.push({ type: code.type, text, binary: false });
      } else if ((binaryOnly && code.text === undefined || oneShot && code.text === null)
          && code.encoding === 'base64' && typeof code.dataBase64 === 'string') {
        const encoded = code.dataBase64;
        if (!encoded || encoded.length > 10924 || !/^(?:[A-Za-z0-9+/]{4})*(?:[A-Za-z0-9+/]{2}==|[A-Za-z0-9+/]{3}=)?$/.test(encoded)) return null;
        const length = encoded.length / 4 * 3 - (encoded.endsWith('==') ? 2 : encoded.endsWith('=') ? 1 : 0);
        if (length > 8192) return null;
        bytes += length;
        records.push({ type: code.type, text: encoded, binary: true });
      } else return null;
      if (bytes > 128 * 1024) return null;
    }
  }
  return records;
}

export function qrScanChoice(records) {
  if (!Array.isArray(records)) return 'invalid';
  if (!records.length) return 'empty';
  if (records.length === 1 && !records[0].binary && records[0].text !== '') return 'copy';
  return 'choose';
}

// Copy the size of the picked area. $1: "WxH".
export const rulerScript = need(['wl-copy']) + 'printf %s "$1" | wl-copy; notify-send -a Pentad -- \'Size copied\' "$1 px"';

// What each area-picking tool asks the overlay to say, and how it enlarges the crop.
export const regionActions = Object.freeze(['ocr', 'translate', 'image-search', 'qr-scan', 'ruler', 'magnifier', 'record']);
export function pickLabel(kind, text) {
  const labels = {
    ocr: text('Recognize text'),
    translate: text('Translate text'),
    'image-search': text('Search by image'),
    'qr-scan': text('Scan QR code'),
    ruler: text('Pixel ruler'),
    magnifier: text('Magnifier'),
    record: text('Record area'),
  };
  return labels[kind] || '';
}

// Switch the default sink to the next one and move running streams along with it.
export const audioOutputScript = need(['pactl']) + "cur=$(pactl get-default-sink); "
  + "next=$(pactl list short sinks | cut -f2 | awk -v cur=\"$cur\" '{a[NR]=$0; if ($0==cur) i=NR} END {print a[i%NR+1]}'); "
  + '[ -n "$next" ] && [ "$next" != "$cur" ] || { notify-send -a Pentad \'Audio\' \'No other output\'; exit 4; }; '
  + 'pactl set-default-sink "$next" || exit 5; '
  + 'for id in $(pactl list short sink-inputs | cut -f1); do pactl move-sink-input "$id" "$next"; done; '
  + "name=$(pactl list sinks | awk -v n=\"$next\" '$1==\"Name:\" {m=($2==n)} m && /Description:/ {sub(/^[ \\t]*Description: /, \"\"); print; exit}'); "
  + 'notify-send -a Pentad -- \'Audio output\' "${name:-$next}"';

// The image goes to the clipboard (Ctrl+V works on any search page) and each engine is turned into a page to open.
// $1: the picked PNG; every further argument is "landing url|upload url|upload field". Engines with an upload form
// get a local page that posts the image to them by itself; the others get their landing page. One URL per line.
export const imageCaptureScript = `${need(['wl-copy', 'base64'])}wl-copy --type image/png < "$1"; `
  + 'dir="${XDG_RUNTIME_DIR:-/tmp}/pentad-image-search"; mkdir -p "$dir" && chmod 700 "$dir"; '
  + 'find "$dir" -type f -mmin +10 -delete 2>/dev/null; b64=$(base64 -w0 "$1"); shift; n=0; '
  + 'for spec; do landing=${spec%%|*}; rest=${spec#*|}; up=${rest%%|*}; field=${rest#*|}; '
  + '[ -n "$up" ] && [ -n "$field" ] || { printf \'%s\\n\' "$landing"; continue; }; '
  + 'n=$((n+1)); f="$dir/search-$$-$n.html"; '
  + '{ printf \'<!doctype html><meta charset=utf-8><title>Searching…</title><form id=f method=post enctype=multipart/form-data action="%s"><input type=file id=i name="%s"></form><script>\' "$up" "$field"; '
  + 'printf \'const b=atob("%s"),a=new Uint8Array(b.length);for(let k=0;k<b.length;k++)a[k]=b.charCodeAt(k);\' "$b64"; '
  + 'printf \'const d=new DataTransfer();d.items.add(new File([a],"image.png",{type:"image/png"}));i.files=d.files;f.submit();</script>\'; } > "$f"; '
  + 'printf \'file://%s\\n\' "$f"; done';

// OCR, then DeepL through curl. The API key is read from a file and handed to curl on stdin,
// so it never appears in a process listing. Free keys end in ":fx" and use the free endpoint.
export function translateScript(options) {
  const target = targetLanguages.includes(options.target) ? options.target : barToolsDefaults.translate.target;
  const ocr = recognize(options.languages);
  if (options.provider === 'google')
    return `${ocr}out=$(printf %s "$text" | trans -b :${target.slice(0, 2).toLowerCase()}) || exit 5; `
      + 'printf %s "$out" | wl-copy; printf %s "$out"';
  // $1: the picked PNG, $2: the file holding the DeepL key. The translation goes to the clipboard and
  // to stdout, which the shell draws over the picked area (shell/TranslationWindow.qml).
  return 'key=$(tr -d \'[:space:]\' < "$2" 2>/dev/null); [ -n "$key" ] || { notify-send -a Pentad \'DeepL\' \'Set an API key file in settings\'; exit 3; }; '
    + need(['curl', 'jq']) + ocr
    + 'case "$key" in *:fx) url=https://api-free.deepl.com/v2/translate;; *) url=https://api.deepl.com/v2/translate;; esac; '
    + 'out=$(printf \'header = "Authorization: DeepL-Auth-Key %s"\\n\' "$key" | '
    + `curl -sS --fail-with-body --max-time 20 -K - "$url" --data-urlencode "text=$text" -d target_lang=${target} | `
    + "jq -er '.translations[0].text') || { notify-send -a Pentad 'DeepL' 'Translation failed'; exit 5; }; "
    + 'printf %s "$out" | wl-copy; printf %s "$out"';
}

export function durationLabel(seconds, text) {
  if (!seconds) return text('Until turned off', { context: 'duration' });
  if (seconds < 3600) return text('{minutes} min', { minutes: seconds / 60 });
  return text('{hours} h', { hours: seconds / 3600 });
}
