import { classifyText, parseUriList } from './tool-catalog.mjs';
import { guessItems } from './file-tools.mjs';
import { readOffer } from './drag-drop.mjs';

// The held item: what a drag chip shows while something is carried across the shell, and how it
// moves after the pointer. Qt-free, so the views stay thin and the numbers are testable.

// Where the chip sits from the pointer: below and to the right of it, so the pointer stays on the
// thumbnail's corner and the name reads clear of it.
export const CHIP_OFFSET = Object.freeze({ x: 14, y: 10 });
// How the chip trails the pointer: a quick spring that still lags a beat, so the carry shows.
export const FOLLOW_SPRING = Object.freeze([320, 26]);
// A held card leans a little at rest and swings with the pointer's sideways speed.
export const REST_TILT = -4;
export const MAX_TILT = 10;
const TILT_PER_SPEED = 0.012;

// Items for a list of dragged URIs (a drag that leaves the shell): local files get a type guessed
// from their names, web addresses stay links. An unparseable list gives no items.
export function chipItems(uris) {
    const parsed = parseUriList((uris || []).join('\n'));
    return parsed.ok ? guessItems(parsed.items) : [];
}

// Items for a drag offer hovering a shell surface, read the way the drop will read it. Sources
// that hand their data over only on release give no items yet, and then no chip is shown.
export function offerItems(event) {
    const offer = readOffer(event);
    if (!offer.ok) return [];
    if (offer.mime !== 'text/uri-list') return [classifyText(offer.value)];
    return chipItems(offer.value.split(/\r?\n/));
}

// What the chip shows: the first item's preview and name, and how many items it carries. A link
// shows its host, a text its first line.
export function chipSubject(items) {
    const list = Array.isArray(items) ? items.filter(Boolean) : [];
    const first = list[0];
    if (!first) return { count: 0, name: '', uri: '', mimeType: '', kind: 'file' };
    let name = first.name || '';
    if (!name && first.kind === 'url') name = hostOf(first.value || first.uri || '');
    if (!name && first.kind !== 'file') name = firstLine(first.value);
    return { count: list.length, name, uri: first.kind === 'file' ? first.uri || '' : '',
        mimeType: first.mimeType || '', kind: first.kind || 'file' };
}

// The chip's lean in degrees for the pointer's sideways speed in px/s: positive swings clockwise,
// the way a card held at its top swings when the hand moves right.
export function chipTilt(speedX, reduced = false) {
    if (reduced || !Number.isFinite(speedX)) return REST_TILT;
    return Math.max(-MAX_TILT, Math.min(MAX_TILT, REST_TILT + speedX * TILT_PER_SPEED));
}

function hostOf(value) {
    const match = /^[a-z][a-z0-9+.-]*:\/\/([^/?#]+)/i.exec(String(value).trim());
    return match ? match[1].replace(/^www\./i, '') : String(value).trim();
}

function firstLine(value) {
    const line = String(value ?? '').trim().split(/\r?\n/)[0] || '';
    return line.length > 48 ? line.slice(0, 47) + '…' : line;
}
