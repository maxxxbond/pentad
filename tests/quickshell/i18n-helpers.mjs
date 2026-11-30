// Translators for tests. `marked` wraps every string it translates in brackets, so a test sees
// which text went through the translation function; `catalogTranslator` uses a small inline
// catalog for plural rules, word order and the decimal mark.
import { english, format, translator } from '../../quickshell/logic/i18n.mjs';

export const marked = Object.freeze({
  text: (source, args) => '[' + format(source, args) + ']',
  plural: (count, one, other, args) => '[' + format(count === 1 ? one : other, Object.assign({ count }, args || {})) + ']',
  keywords: () => [],
});
export const markedText = marked.text;
// The text function of the English source: placeholders filled, nothing translated.
export const englishText = english.text;

export function catalogTranslator(messages, options = {}) {
  return translator({ code: 'xx', name: 'Test', locale: 'xx_XX', plural: options.plural || 'one-other', messages, keywords: options.keywords || {} });
}
