import { shelfLocalUri } from './shelf.mjs';
import { composite, contrastRatio } from './theme.mjs';
import { decimal, formatDate, orEnglish, weekdayNames } from './i18n.mjs';

// View model for the Stash window and the quick tab. Qt-free, and without Intl or
// toLocaleDateString: the QML JavaScript engine has no reliable locale support. Text is
// English and goes through `tr` (services.i18n, or English when it is missing).

// The inline Stash's accepted-drop state uses one opaque, semantic card fill. Keep the
// approved 29% accent mix only if its normal text still has WCAG AA contrast.
export function stashStripDropStyle(tokens) {
    const accentFill = composite(tokens.accent, 0.29, tokens.surfaceOverlay);
    const fill = contrastRatio(tokens.text, accentFill) >= 4.5 ? accentFill : tokens.surfaceOverlay;
    return { fill, ink: tokens.text };
}

// The current Stash tray SVG is 24×24; its 1.8-unit round stroke has x extent 2.1…21.9
// and y extent 2.7…20.9. Center its visible ink (not its nominal square) with the actual
// FontMetrics tight bounds of the title; the grip lies outside this drop area.
export function stashStripCueGeometry(width, height, iconSize, labelInkWidth, gap, mirrored = false) {
    const iconInkWidth = iconSize * 19.8 / 24;
    const labelWidth = Math.max(0, labelInkWidth);
    const groupWidth = iconInkWidth + (labelWidth > 0 ? gap + labelWidth : 0);
    const left = (width - groupWidth) / 2;
    const iconInkX = mirrored && labelWidth > 0 ? left + labelWidth + gap : left;
    const labelInkX = mirrored ? left : left + iconInkWidth + gap;
    return { groupWidth, left, centerX: width / 2, centerY: height / 2,
        iconX: iconInkX - (iconSize - iconInkWidth) / 2,
        iconY: height / 2 - iconSize * 11.8 / 24, labelInkX };
}

const IMAGE_EXTENSIONS = ['png', 'jpg', 'jpeg', 'gif', 'webp', 'avif', 'heic', 'bmp', 'svg', 'tif', 'tiff'];
const TONE_EXTENSIONS = {
    document: ['pdf', 'txt', 'md', 'rtf', 'epub', 'djvu', 'odt', 'tex'],
    office: ['doc', 'docx', 'xls', 'xlsx', 'ppt', 'pptx', 'ods', 'odp', 'csv'],
    archive: ['zip', 'rar', '7z', 'tar', 'gz', 'xz', 'bz2', 'zst', 'tgz', 'iso'],
    media: IMAGE_EXTENSIONS.concat(['mp3', 'flac', 'wav', 'ogg', 'opus', 'm4a', 'aac', 'mp4', 'mkv', 'webm', 'mov', 'avi']),
};

const SIZE_UNITS = ['B', 'KB', 'MB', 'GB', 'TB'];
const SECTION_ID = /^(\d{4})-(\d{2})-(\d{2})$/;
const MS_PER_DAY = 24 * 60 * 60 * 1000;

function pad2(value) { return (value < 10 ? '0' : '') + value; }

function infoFor(entry, metadata) {
    const key = shelfLocalUri(entry);
    return key && metadata ? metadata[key] : undefined;
}

// The file path of a file: URI, percent-decoded; '' for anything else.
function localPath(uri) {
    if (typeof uri !== 'string' || !/^file:\/\//i.test(uri)) return '';
    const raw = uri.slice(uri.indexOf('/', 'file://'.length)).split(/[?#]/, 1)[0] || '';
    try { return decodeURIComponent(raw); }
    catch (error) { return raw; }
}

function pathExtension(path) {
    const name = path.replace(/\/+$/, '');
    const base = name.slice(name.lastIndexOf('/') + 1);
    const dot = base.lastIndexOf('.');
    if (dot <= 0 || dot === base.length - 1) return '';
    const extension = base.slice(dot + 1).toLowerCase();
    return /^[a-z0-9]{1,8}$/.test(extension) ? extension : '';
}

function parentDirectory(path) {
    const trimmed = path.replace(/\/+$/, '');
    const cut = trimmed.lastIndexOf('/');
    return cut <= 0 ? '/' : trimmed.slice(0, cut);
}

function withHome(path, home) {
    const root = typeof home === 'string' ? home.replace(/\/+$/, '') : '';
    if (!root) return path;
    if (path === root) return '~';
    return path.startsWith(root + '/') ? '~' + path.slice(root.length) : path;
}

// Host and path of an http(s) URL, without scheme, query or fragment.
function urlHostPath(uri) {
    return typeof uri === 'string' ? uri.replace(/^https?:\/\//i, '').split(/[?#]/, 1)[0] : '';
}

function urlHost(uri) {
    const authority = urlHostPath(uri).split('/', 1)[0];
    return authority.slice(authority.lastIndexOf('@') + 1).replace(/:\d*$/, '').replace(/^www\./i, '');
}

export function entryType(entry, info) {
    if (entry.kind === 'image') return 'photo';
    if (entry.kind === 'link' || entry.kind === 'spotify') return 'link';
    if (entry.kind === 'text') return 'text';
    const mimeType = info && typeof info.mimeType === 'string' ? info.mimeType : '';
    if (mimeType) return mimeType.startsWith('image/') ? 'photo' : 'file';
    return IMAGE_EXTENSIONS.includes(pathExtension(localPath(shelfLocalUri(entry)))) ? 'photo' : 'file';
}

// What a row's 32 px lead draws instead of its type badge: a photo shows its thumbnail or the
// file itself; any other local file (a video, a PDF, a document) shows its thumbnail once the
// preview helper made one. Folders, notes, links and missing files keep the badge.
export function previewSource(entry, info) {
    if (!info || info.available === false || info.folder) return '';
    const thumbnail = typeof info.thumbnail === 'string' ? info.thumbnail : '';
    const type = entryType(entry, info);
    if (type === 'photo') return thumbnail || shelfLocalUri(entry);
    return type === 'file' ? thumbnail : '';
}

// The kind of preview, for the mark drawn over it: 'video' gets a play mark, 'page' (a PDF or
// a document) is aligned to its top edge, so the first lines show rather than the middle.
export function previewKind(entry, info) {
    const mimeType = info && typeof info.mimeType === 'string' ? info.mimeType : '';
    if (mimeType.startsWith('video/')) return 'video';
    if (entryType(entry, info) === 'photo') return 'photo';
    return 'page';
}

export function typeCounts(entries, metadata) {
    const counts = { all: 0, file: 0, photo: 0, link: 0, text: 0 };
    for (const entry of entries) {
        counts.all += 1;
        counts[entryType(entry, infoFor(entry, metadata))] += 1;
    }
    return counts;
}

// Do not treat the current row as the whole selection, or silently omit notes and web links.
export function copyTarget(entries, currentId) {
    if (!entries.length) return null;
    const current = entries.find(entry => entry.id === currentId) || entries[0];
    if (entries.length === 1) return { kind: 'entry', id: current.id };
    const localIds = entries.filter(entry => !!shelfLocalUri(entry)).map(entry => entry.id);
    if (localIds.length === entries.length) return { kind: 'files', ids: localIds };
    return { kind: 'mixed', id: current.id, ids: localIds };
}

export function matchesQuery(entry, info, query) {
    const needle = typeof query === 'string' ? query.trim().toLocaleLowerCase() : '';
    if (!needle) return true;
    const fields = [entry.label, entry.text, localPath(shelfLocalUri(entry))];
    if (entry.kind && entry.kind !== 'text') fields.push(urlHostPath(entry.uri));
    return fields.some(field => typeof field === 'string' && field.toLocaleLowerCase().includes(needle));
}

function dayNumber(date) { return Date.UTC(date.getFullYear(), date.getMonth(), date.getDate()) / MS_PER_DAY; }

function sectionIdFor(date, now) {
    const days = dayNumber(now) - dayNumber(date);
    if (days === 0) return 'today';
    if (days === 1) return 'yesterday';
    return date.getFullYear() + '-' + pad2(date.getMonth() + 1) + '-' + pad2(date.getDate());
}

function entryDate(entry) {
    if (!entry.addedAt) return null;
    const date = new Date(entry.addedAt);
    return isNaN(date.getTime()) ? null : date;
}

export function newestFirst(items) {
    // Entries are appended, so a later position is newer: it breaks ties and orders undated entries.
    return items.map((entry, index) => {
        const date = entryDate(entry);
        return { entry, index, time: date ? date.getTime() : -Infinity };
    }).sort((a, b) => (b.time === a.time ? b.index - a.index : b.time > a.time ? 1 : -1))
        .map(item => item.entry);
}

export function buildSections(entries, metadata, options) {
    const settings = options || {};
    const now = settings.now || new Date();
    const filter = settings.filter || 'all';
    const tr = settings.tr;
    const pinned = [];
    const days = {};
    const dayOrder = [];
    const earlier = [];
    for (const entry of entries) {
        const info = infoFor(entry, metadata);
        if (filter !== 'all' && entryType(entry, info) !== filter) continue;
        if (!matchesQuery(entry, info, settings.query)) continue;
        if (entry.pinned) { pinned.push(entry); continue; }
        const date = entryDate(entry);
        if (!date) { earlier.push(entry); continue; }
        const id = sectionIdFor(date, now);
        if (!days[id]) { days[id] = []; dayOrder.push(id); }
        days[id].push(entry);
    }
    const sections = [];
    if (pinned.length)
        sections.push({ id: 'pinned', title: dayTitle('pinned', now, tr), photos: [], rows: newestFirst(pinned) });
    // Ids are today, yesterday and zero-padded dates, so the dates sort as strings; newest first.
    const rank = id => id === 'today' ? 'z2' : id === 'yesterday' ? 'z1' : id;
    for (const id of dayOrder.sort((a, b) => (rank(a) < rank(b) ? 1 : -1))) {
        const sorted = newestFirst(days[id]);
        sections.push({
            id,
            title: dayTitle(id, now, tr),
            photos: sorted.filter(entry => entryType(entry, infoFor(entry, metadata)) === 'photo'),
            rows: sorted.filter(entry => entryType(entry, infoFor(entry, metadata)) !== 'photo'),
        });
    }
    if (earlier.length)
        sections.push({ id: 'earlier', title: dayTitle('earlier', now, tr), photos: [], rows: newestFirst(earlier) });
    return sections;
}

export function dayTitle(sectionId, now, tr) {
    const t = orEnglish(tr);
    if (sectionId === 'pinned') return t.text('Pinned');
    if (sectionId === 'today') return t.text('Today');
    if (sectionId === 'yesterday') return t.text('Yesterday');
    if (sectionId === 'earlier') return t.text('Earlier');
    const match = SECTION_ID.exec(sectionId || '');
    if (!match) return '';
    const today = now || new Date();
    const date = new Date(Number(match[1]), Number(match[2]) - 1, Number(match[3]));
    const days = dayNumber(today) - dayNumber(date);
    if (days === 0) return dayTitle('today', today, t);
    if (days === 1) return dayTitle('yesterday', today, t);
    if (days >= 2 && days <= 6) return t.text(weekdayNames[date.getDay()]);
    return formatDate(t, date, date.getFullYear() !== today.getFullYear(), false);
}

// A day section shows the clock. 'pinned' and 'recent' (the quick tab's flat list) mix days,
// so they show the clock only for today and the date otherwise.
export function rowTime(entry, sectionId, tr, now) {
    const date = entryDate(entry);
    if (!date) return '';
    const clock = pad2(date.getHours()) + ':' + pad2(date.getMinutes());
    if (sectionId !== 'pinned' && sectionId !== 'recent') return clock;
    const today = now || new Date();
    if (dayNumber(date) === dayNumber(today)) return clock;
    return formatDate(tr, date, date.getFullYear() !== today.getFullYear(), true);
}

export function formatSize(bytes, tr) {
    if (typeof bytes !== 'number' || !isFinite(bytes) || bytes < 0) return '';
    const units = SIZE_UNITS;
    let value = bytes;
    let unit = 0;
    while (unit < units.length - 1 && Math.round(value) >= 1024) { value /= 1024; unit += 1; }
    // Rounding can carry into the next unit (1023.96 KB), so settle the unit on the rounded value.
    let text;
    if (unit > 0 && value < 10) {
        text = (Math.round(value * 10) / 10).toFixed(1);
        if (Number(text) >= 10) text = '10';
    } else text = String(Math.round(value));
    return decimal(tr, text) + ' ' + orEnglish(tr).text(units[unit]);
}

function noteLines(text) {
    return typeof text === 'string' ? text.replace(/\s+$/, '').split(/\r?\n/).length : 1;
}

export function entrySubtitle(entry, info, options) {
    const settings = options || {};
    const t = orEnglish(settings.tr);
    const type = entryType(entry, info);
    if (type === 'text') {
        const lines = noteLines(entry.text);
        const note = t.text('Note');
        return lines > 1 ? note + ' · ' + t.plural(lines, '{count} line', '{count} lines') : note;
    }
    if (type === 'link') return urlHost(entry.uri);
    if (entry.kind === 'image' && !entry.localUri) return t.text('Web photo · not downloaded');
    if (info && info.available === false) return t.text('Original not found');
    const size = formatSize(info ? info.size : undefined, t);
    const segments = [];
    if (type === 'photo') {
        segments.push(t.text('Photo'));
        if (size) segments.push(size);
    } else {
        const path = localPath(shelfLocalUri(entry));
        const kind = info && info.folder ? t.text('Folder') : pathExtension(path).toUpperCase();
        if (kind) segments.push(kind);
        if (size && !(info && info.folder)) segments.push(size);
        if (path) segments.push(withHome(parentDirectory(path), settings.home));
    }
    return segments.join(' · ');
}

export function typeBadge(entry, info) {
    const type = entryType(entry, info);
    if (type === 'text') return { text: '', tone: 'note' };
    if (type === 'link') return { text: '', tone: 'link' };
    if (entry.kind === 'image') return { text: '', tone: 'media' };
    if (info && info.folder) return { text: '', tone: 'neutral' };
    const extension = pathExtension(localPath(shelfLocalUri(entry)));
    const mimeType = info && typeof info.mimeType === 'string' ? info.mimeType : '';
    let tone = 'neutral';
    for (const name of Object.keys(TONE_EXTENSIONS))
        if (TONE_EXTENSIONS[name].includes(extension)) tone = name;
    if (tone === 'neutral' && /^(?:image|audio|video)\//.test(mimeType)) tone = 'media';
    return { text: extension.slice(0, 4).toUpperCase(), tone };
}

const FAILURE_TEXT = {
    'delete-failed': 'Removed from Stash, but its saved copy could not be deleted.',
    'too-large': 'Stash is full. Remove something to add more.',
    'item-too-large': 'This is too large for Stash.',
    limit: '300 items reached. Pin what matters or remove some.',
    'pin-limit': 'You can pin up to 50 items.',
};
const CLIPBOARD_FAILURE_TEXT = {
    empty: 'The clipboard is empty.',
    'clipboard-unavailable': "Could not reach the clipboard. Install wl-clipboard.",
    'helper-failed': 'Could not finish the clipboard action.',
};
// Refusals that are not failures to show: the Stash is read-only, or the command never ran.
const SILENT_REASONS = ['', 'preview', 'read-only'];

// The message for a Stash command refused by a store or item limit; '' for any other reason.
export function stashFailureText(reason, tr) {
    const text = Object.prototype.hasOwnProperty.call(FAILURE_TEXT, reason) ? FAILURE_TEXT[reason] : null;
    return text ? orEnglish(tr).text(text) : '';
}

// The message for a failed paste or copy: the limits keep their own text, an empty or unreachable
// clipboard says so, and every other failure of the clipboard helper reads the same.
export function clipboardFailureText(reason, tr) {
    if (SILENT_REASONS.includes(typeof reason === 'string' ? reason : '')) return '';
    const limit = stashFailureText(reason, tr);
    if (limit) return limit;
    const text = Object.prototype.hasOwnProperty.call(CLIPBOARD_FAILURE_TEXT, reason) ? CLIPBOARD_FAILURE_TEXT[reason] : CLIPBOARD_FAILURE_TEXT['helper-failed'];
    return orEnglish(tr).text(text);
}
