// A file tool may publish complete text, or a bounded preview plus a file.
// Its history budget is smaller still. Never confuse either preview for a
// complete downstream input, or cut a UTF-16 surrogate pair when archiving.
export const JOB_TEXT_LIMIT = 20000;
export const TOOL_TEXT_LIMIT = 256 * 1024;

const high = code => code >= 0xd800 && code <= 0xdbff;
const low = code => code >= 0xdc00 && code <= 0xdfff;

export function wellFormedText(value) {
  if (typeof value !== 'string') return false;
  // Ordinary ASCII/BMP text has no surrogate units; avoid a JS loop.
  if (!/[\uD800-\uDFFF]/.test(value)) return true;
  for (let at = 0; at < value.length; at++) {
    const code = value.charCodeAt(at);
    if (high(code)) {
      if (!low(value.charCodeAt(++at))) return false;
    } else if (low(code)) return false;
  }
  return true;
}

export function unicodePreview(value, limit = JOB_TEXT_LIMIT) {
  if (typeof value !== 'string') return '';
  let preview = value.slice(0, limit);
  if (preview.length < value.length && high(preview.charCodeAt(preview.length - 1))
      && low(value.charCodeAt(preview.length))) preview = preview.slice(0, -1);
  if (wellFormedText(preview)) return preview;
  // A malformed legacy row must not export a lone surrogate even as a preview.
  let safe = '';
  for (let at = 0; at < preview.length; at++) {
    const code = preview.charCodeAt(at);
    if (high(code) && low(preview.charCodeAt(at + 1))) safe += preview[at] + preview[++at];
    else safe += high(code) || low(code) ? '\ufffd' : preview[at];
  }
  return safe;
}

function declaredComplete(record, limit) {
  const value = record?.text;
  if (typeof value !== 'string' || record.textComplete === false || record.truncated === true
      || record.textTruncated === true || /\(preview truncated\)\s*$/i.test(String(record.summary || ''))) return false;
  // Old producers stopped at the cap without a flag: equality is ambiguous.
  // An explicit known-complete result may occupy the entire budget.
  return record.textComplete === true ? value.length <= limit : value.length < limit;
}

export function completeResultText(result) { return declaredComplete(result, TOOL_TEXT_LIMIT) && wellFormedText(result.text); }
export function completeArchivedText(job) { return declaredComplete(job, JOB_TEXT_LIMIT) && wellFormedText(job.text); }

export function archiveText(result, fromHistory = false) {
  const value = typeof result?.text === 'string' ? result.text : '';
  const text = unicodePreview(value);
  return {text, textComplete:text === value && value.length <= JOB_TEXT_LIMIT
    && declaredComplete(result, fromHistory ? JOB_TEXT_LIMIT : TOOL_TEXT_LIMIT)};
}
