// What the shell says while a desktop tool works and after it ends. The bar button that started it
// and the island read the same answers, so a tool never ends in silence: the button flashes the
// tone, the island shows the title and detail. Pure functions, English source text through `text`.

import { parseWifiCode, wifiCodeTitle } from './wifi-code.mjs';


// How long a finished tool keeps its success or failure mark on the bar button.
export const FLASH_MS = 1500;

// Tools the Capture button stands for: while one of them works, Capture shows it.
export const captureKinds = Object.freeze(['record', 'ocr', 'translate', 'image-search', 'qr-scan', 'screenshot']);

// Tools that read the chosen area. While one works, the area shows the scanner (features/system/ScanOverlay.qml).
export const scanKinds = Object.freeze(['ocr', 'translate', 'qr-scan', 'image-search']);
// The beam crosses the area at least once, even when the tool answers at once, and the finish
// (success or failure) stays this long before the scanner fades.
export const SCAN_MIN_MS = 700;
export const SCAN_FINISH_MS = 650;

// How long to wait before showing a result that arrived `now`, for a scan that started at `startedAt`.
export function scanFinishDelay(startedAt, now) {
  if (!Number.isFinite(startedAt) || !Number.isFinite(now)) return 0;
  return Math.max(0, Math.min(SCAN_MIN_MS, startedAt + SCAN_MIN_MS - now));
}

// The chosen area on one output: a rect in that output's own coordinates, or null when the area is
// elsewhere. `area` and `screen` are both in compositor coordinates ({ x, y, width, height }).
export function areaOnScreen(area, screen) {
  if (!area || !screen) return null;
  const values = [area.x, area.y, area.width, area.height, screen.x, screen.y, screen.width, screen.height];
  if (!values.every(Number.isFinite) || !(area.width > 0) || !(area.height > 0)) return null;
  const cx = area.x + area.width / 2, cy = area.y + area.height / 2;
  if (cx < screen.x || cy < screen.y || cx >= screen.x + screen.width || cy >= screen.y + screen.height) return null;
  return { x: area.x - screen.x, y: area.y - screen.y, width: area.width, height: area.height };
}

// The screen (an index into `screens`, each { x, y, width, height }) whose middle holds the area's
// middle, or -1.
export function screenFor(area, screens) {
  const list = Array.isArray(screens) ? screens : [];
  for (let i = 0; i < list.length; i++) if (areaOnScreen(area, list[i])) return i;
  return -1;
}

// Where the card with a translation sits on its screen: over the area it was read from, at least as
// wide as a short line and at most as wide as a comfortable one, and kept `margin` inside the screen.
// `height` is the card's own height. Returns { x, y, width } in screen coordinates, or null.
export function cardPlacement(area, screen, { height = 0, minWidth = 280, maxWidth = 560, margin = 16 } = {}) {
  const local = areaOnScreen(area, screen);
  if (!local) return null;
  const room = Math.max(0, screen.width - 2 * margin);
  const width = Math.min(room, Math.max(minWidth, Math.min(maxWidth, local.width)));
  const clamp = (value, low, high) => Math.max(low, Math.min(value, Math.max(low, high)));
  return {
    x: clamp(local.x, margin, screen.width - width - margin),
    y: clamp(local.y, margin, screen.height - Math.max(0, height) - margin),
    width,
  };
}

const english = (source, args) => String(source).replace(/\{(\w+)\}/g, (match, key) =>
  args && Object.prototype.hasOwnProperty.call(args, key) ? String(args[key]) : match);
const englishPlural = (count, one, other, args) => english(count === 1 ? one : other, Object.assign({ count }, args));

// The island's line while a tool runs after the area was chosen.
export function workingTitle(kind, text = english) {
  switch (kind) {
    case 'ocr': return text('Reading text…');
    case 'translate': case 'text-translate': return text('Translating…');
    case 'image-search': return text('Preparing the search…');
    case 'qr-scan': return text('Reading the code…');
    case 'ruler': return text('Measuring…');
    case 'record': return text('Starting the recording…');
    case 'wifi-join': return text('Connecting…');
    case 'replay': return text('Saving the clip…');
    default: return text('Working…');
  }
}

export function wordCount(value) {
  return String(value || '').split(/\s+/).filter(Boolean).length;
}

const basename = path => String(path || '').split('/').pop();

// "Last 30 s" or "Last 5 min" for a saved clip.
function lastSeconds(seconds, text) {
  return seconds >= 60 && seconds % 60 === 0 ? text('Last {count} min', { count: seconds / 60 }) : text('Last {count} s', { count: seconds });
}

// A tool's result ({ ok, reason, message, path?, words? }) as { tone, title, detail, path? }, or null when
// there is nothing to say: a cancelled selection, a recording that has only started, an engine
// list that is about to open.
export function feedbackFor(kind, result, text = english, plural = englishPlural) {
  if (!result || typeof result !== 'object') return null;
  if (result.ok) {
    if (result.reason === 'choose') return null;
    switch (kind) {
      case 'ocr': return { tone: 'success', title: text('Text copied'),
        detail: Number.isInteger(result.words) && result.words > 0 ? plural(result.words, '{count} word', '{count} words') : '' };
      case 'translate': return { tone: 'success', title: text('Translation copied'), detail: '' };
      // A Wi-Fi code also carries the network, which the island offers to join (logic/wifi-code.mjs).
      case 'qr-scan': {
        if (result.reason === 'binary-copied') return { tone: 'success', title: text('Base64 copied'), detail: '' };
        const wifi = parseWifiCode(result.message);
        return wifi ? { tone: 'success', title: wifiCodeTitle(wifi, text), detail: text('Code copied'), wifi }
          : { tone: 'success', title: text('Code copied'), detail: '' };
      }
      case 'image-search': return { tone: 'success', title: text('Opened in the browser'), detail: '' };
      case 'ruler': return { tone: 'success', title: text('Size copied'), detail: '' };
      // A text tool on the selection (logic/instant-text.mjs): its own line, and a look at the result.
      case 'instant-text': return { tone: 'success', title: text(result.title || 'Copied'),
        detail: typeof result.detail === 'string' ? result.detail : '' };
      case 'record':
        return result.message === 'Recording stopped'
          ? { tone: 'success', title: text('Recording saved'), detail: basename(result.path), path: String(result.path || '') } : null;
      // An instant replay clip (services/InstantReplay.qml): how much it holds, and the file to play.
      // `edit`: the island opens the clip editor instead of the player.
      // An automatic highlight names what it caught: the game adapter's label (logic/game-adapters.mjs).
      case 'replay': return { tone: 'success', title: result.highlight ? text('{moment} saved', { moment: highlightTitle(result.highlight) }) : text('Clip saved'),
        detail: Number.isInteger(result.seconds) && result.seconds > 0 ? lastSeconds(result.seconds, text) : '',
        path: String(result.path || ''), edit: true };
      // A recording of the whole game: only its end is news, its start shows as the island's recording.
      case 'game-record': return result.path ? { tone: 'success', title: text('Recording saved'),
        detail: basename(result.path), path: String(result.path), edit: true } : null;
      case 'game-shot': return { tone: 'success', title: text('Screenshot saved'), detail: basename(result.path),
        path: String(result.path || '') };
      // A mark on the replay timeline (logic/timeline.mjs): where to find it again.
      case 'game-mark': return { tone: 'success', title: text('Moment marked'), detail: text('On the clip\'s timeline') };
      // A voice note: its start shows as the island's recording, its end says how long it is.
      case 'game-note': return result.recording ? { tone: 'recording', title: text('Recording a voice note'), detail: text('Press again to stop') }
        : { tone: 'success', title: text('Voice note kept'), detail: Number.isFinite(result.seconds) ? text('{count} s', { count: Math.round(result.seconds) }) : '' };
      default: return null;
    }
  }
  switch (result.reason) {
    case 'cancelled': case 'denied': return null;
    // Short enough for the island's 240 px: what stops the save, and where to fix it when that fits.
    case 'replay-off': return { tone: 'error', title: text('Replay is off'), detail: text('See Settings') };
    case 'replay-waiting': return { tone: 'error', title: text('No game is open'), detail: '' };
    case 'replay-game-off': return { tone: 'error', title: text('Not recorded for this game'), detail: text('Settings → Games → Each game') };
    case 'replay-starting': return { tone: 'error', title: text('Replay is starting'), detail: '' };
    case 'replay-failed': return { tone: 'error', title: text('Replay stopped'), detail: text('See the notification') };
    case 'missing-recorder': return { tone: 'error', title: text('Needs gpu-screen-recorder'), detail: '' };
    case 'missing-grim': return { tone: 'error', title: text('Needs grim'), detail: '' };
    // A long screenshot (services/LongCapture.qml) that could not start or open in the editor.
    case 'long-area': return { tone: 'error', title: text('Area too small'), detail: text('Select a larger area') };
    case 'missing-pw-record': return { tone: 'error', title: text('Needs pw-record'), detail: text('Part of PipeWire') };
    case 'note-empty': return { tone: 'error', title: text('Nothing was heard'), detail: text('Check the microphone') };
    case 'record-failed': return { tone: 'error', title: text('Recording stopped'), detail: text('See the notification') };
    case 'no-screen': return { tone: 'error', title: text('No screen to capture'), detail: '' };
    case 'record-output-missing': return { tone: 'error', title: text('Screen unavailable'), detail: text('Choose a screen') };
    case 'record-area-moved': return { tone: 'error', title: text('Display layout changed'), detail: text('Select the area again') };
    case 'record-microphone-missing': return { tone: 'error', title: text('Microphone unavailable'), detail: text('Check Capture audio') };
    case 'record-audio-unavailable': return { tone: 'error', title: text('Audio unavailable'), detail: text('Check Capture audio') };
    case 'record-recorder-missing': return { tone: 'error', title: text('Needs wf-recorder'), detail: '' };
    case 'record-mixer-missing': return { tone: 'error', title: text('Needs FFmpeg to mix audio'), detail: text('Check Capture audio') };
    case 'instant': return { tone: 'error', title: text(result.message || 'The tool failed'), detail: '' };
    case 'no-text': return { tone: 'error', title: kind === 'qr-scan' ? text('No code found') : text('No text found'),
      detail: text('Try a larger area') };
    case 'missing-tool': return { tone: 'error', title: text('A program is missing'), detail: text('See the notification') };
    case 'missing-key': return { tone: 'error', title: text('No API key'), detail: text('Set it in settings') };
    case 'no-engines': return { tone: 'error', title: text('No search engine'), detail: text('Enable one in settings') };
    case 'timeout': return { tone: 'error', title: text('The tool took too long'), detail: '' };
    case 'busy': return { tone: 'error', title: text('Another tool is running'), detail: '' };
    default: return { tone: 'error', title: text('The tool failed'), detail: '' };
  }
}

// A finished copy or save from the capture overlay (Screenshot service `lastExport`).
export function exportFeedback(lastExport, text = english) {
  if (!lastExport || typeof lastExport !== 'object') return null;
  if (lastExport.saved && lastExport.path) return { tone: 'success', title: text('Screenshot saved'), detail: basename(lastExport.path) };
  if (lastExport.copied) return { tone: 'success', title: text('Screenshot copied'), detail: '' };
  return null;
}

function highlightTitle(label) {
  const text = String(label || '').replace(/[\u0000-\u001f\u007f]/g, '').trim().slice(0, 40);
  return text || 'Highlight';
}
