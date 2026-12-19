import { parseUriList } from './tool-catalog.mjs';
import { MAX_TEXT } from './assistant-conversation.mjs';

export const MAX_DRAFT_LINKS = 4;
const MAX_LINK_LENGTH = 2048;

// Validate references without contacting their hosts. A hostname can still resolve anywhere;
// these are message text, never an address the shell fetches. Reject explicit non-web, local
// and credential-bearing addresses instead of silently turning them into a remote file.
export function draftLink(value) {
  if (typeof value !== 'string') return '';
  const text = value.trim();
  if (!text || text.length > MAX_LINK_LENGTH || /[\s<>"\\\x00-\x1f\x7f]/.test(text)) return '';
  const parsed = parseUriList(text);
  if (!parsed.ok || parsed.items.length !== 1 || parsed.items[0].kind !== 'url') return '';
  const origin = /^https?:\/\/([a-z0-9.-]+)(?::(\d{1,5}))?(?=[/?#]|$)/i.exec(text);
  if (!origin || origin[2] && (Number(origin[2]) < 1 || Number(origin[2]) > 65535)) return '';
  const host = origin[1].toLowerCase().replace(/\.$/, '');
  const labels = host.split('.');
  if (host.length > 253 || labels.length < 2
      || labels.some(label => !/^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$/.test(label))
      || !/[a-z]/.test(labels[labels.length - 1])
      || /(?:^|\.)(?:localhost|local|localdomain|internal|onion|test|invalid)$/.test(host)) return '';
  return text;
}

export function linkHost(value) {
  return /^https?:\/\/([^/?#]+)/i.exec(value)?.[1] || value;
}

export function draftMessage(words, links) {
  const text = typeof words === 'string' ? words.trim() : '';
  const references = (Array.isArray(links) ? links : []).slice(0, MAX_DRAFT_LINKS)
    .map(draftLink).filter(Boolean);
  const message = [text, references.join('\n')].filter(Boolean).join('\n\n');
  return message.length <= MAX_TEXT ? message : null;
}
