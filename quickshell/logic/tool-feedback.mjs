// What the shell says while a desktop tool works and after it ends. The bar button that started it
// and the island read the same answers, so a tool never ends in silence: the button flashes the
// tone, the island shows the title and detail. Pure functions, English source text through `text`.

// How long a finished tool keeps its success or failure mark on the bar button.
export const FLASH_MS = 1500;

// Tools the Capture button stands for: while one of them works, Capture shows it.
export const captureKinds = Object.freeze(['record', 'ocr', 'translate', 'image-search', 'qr-scan', 'screenshot']);

const english = (source, args) => String(source).replace(/\{(\w+)\}/g, (match, key) =>
  args && Object.prototype.hasOwnProperty.call(args, key) ? String(args[key]) : match);
const englishPlural = (count, one, other, args) => english(count === 1 ? one : other, Object.assign({ count }, args));

// The island's line while a tool runs after the area was chosen.
export function workingTitle(kind, text = english) {
  switch (kind) {
    case 'ocr': return text('Reading text…');
    case 'translate': return text('Translating…');
    case 'image-search': return text('Preparing the search…');
    case 'qr-scan': return text('Reading the code…');
    case 'ruler': return text('Measuring…');
    case 'record': return text('Starting the recording…');
    default: return text('Working…');
  }
}

export function wordCount(value) {
  return String(value || '').split(/\s+/).filter(Boolean).length;
}

const basename = path => String(path || '').split('/').pop();

// A tool's result ({ ok, reason, message, path?, words? }) as { tone, title, detail }, or null when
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
      case 'qr-scan': return { tone: 'success', title: text('Code copied'), detail: '' };
      case 'image-search': return { tone: 'success', title: text('Opened in the browser'), detail: '' };
      case 'ruler': return { tone: 'success', title: text('Size copied'), detail: '' };
      case 'record':
        return result.message === 'Recording stopped'
          ? { tone: 'success', title: text('Recording saved'), detail: basename(result.path) } : null;
      default: return null;
    }
  }
  switch (result.reason) {
    case 'cancelled': case 'denied': return null;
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
