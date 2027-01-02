import test from 'node:test';
import assert from 'node:assert/strict';
import {
    buildSections, clipboardFailureText, copyTarget, dayTitle, entryType, entrySubtitle, formatSize, matchesQuery,
    newestFirst, previewKind, previewSource, rowTime, stashFailureText, stashStripDropStyle, stashStripCueGeometry, typeBadge, typeCounts,
} from '../../quickshell/logic/stash-view.mjs';
import { english } from '../../quickshell/logic/i18n.mjs';
import { composite, contrastRatio, resolveTheme } from '../../quickshell/logic/theme.mjs';
import { readFileSync } from 'node:fs';
import { catalogTranslator, marked } from './i18n-helpers.mjs';

const NOW = new Date(2026, 9, 23, 15, 0);

function at(day, hour, minute, month = 9, year = 2026) {
    return new Date(year, month, day, hour, minute).toISOString();
}

function file(id, name, addedAt, extra = {}) {
    return Object.assign({ id, uri: 'file:///home/u/Documents/' + encodeURIComponent(name), label: name, addedAt, pinned: false }, extra);
}

const PHOTO_INFO = { available: true, mimeType: 'image/png', size: 1000 };

test('copyTarget keeps all selected files and requires a choice for mixed content', () => {
    const a = file('a', 'One.txt', '');
    const b = file('b', 'Résumé #2.txt', '');
    const c = { id: 'c', kind: 'image', localUri: 'file:///home/u/Photo.png' };
    const note = { id: 'note', kind: 'text', text: 'Read this later' };
    assert.equal(copyTarget([], 'a'), null);
    assert.deepEqual(copyTarget([note], 'a'), { kind: 'entry', id: 'note' });
    assert.deepEqual(copyTarget([a, b, c], 'b'), { kind: 'files', ids: ['a', 'b', 'c'] });
    assert.deepEqual(copyTarget([a, note, c], 'note'), { kind: 'mixed', id: 'note', ids: ['a', 'c'] });
});

function fixture() {
    const entries = [
        file('pin', 'pinned.pdf', at(20, 9, 0), { pinned: true }),
        file('pdf', 'report.pdf', at(23, 9, 0)),
        file('p1', 'a.png', at(23, 10, 0)),
        file('p2', 'b.png', at(23, 12, 0)),
        { id: 'yd', kind: 'text', uri: '', text: 'groceries', label: 'groceries', addedAt: at(22, 18, 30), pinned: false },
        { id: 'mon', kind: 'link', uri: 'https://github.com/quickshell-mirror/quickshell', label: 'quickshell', addedAt: at(19, 8, 15), pinned: false },
        file('old', 'legacy.zip', ''),
    ];
    const metadata = {};
    for (const entry of entries)
        metadata[entry.uri] = entry.id === 'p1' || entry.id === 'p2'
            ? PHOTO_INFO : { available: true, mimeType: 'application/octet-stream', size: 10 };
    return { entries, metadata };
}

test('buildSections orders pinned, days newest first, then earlier', () => {
    const { entries, metadata } = fixture();
    const sections = buildSections(entries, metadata, { query: '', filter: 'all', now: NOW, tr: english });
    assert.deepEqual(sections.map(section => section.id), ['pinned', 'today', 'yesterday', '2026-10-19', 'earlier']);
    assert.deepEqual(sections.map(section => section.title), ['Pinned', 'Today', 'Yesterday', 'Monday', 'Earlier']);
    const today = sections[1];
    assert.deepEqual(today.photos.map(entry => entry.id), ['p2', 'p1']);
    assert.deepEqual(today.rows.map(entry => entry.id), ['pdf']);
    assert.deepEqual(sections[0].rows.map(entry => entry.id), ['pin']);
    assert.deepEqual(sections[0].photos, []);
});

test('pinned photos are rows and pinned stays newest first', () => {
    const { entries, metadata } = fixture();
    entries[2].pinned = true;
    entries[3].pinned = true;
    const pinned = buildSections(entries, metadata, { query: '', filter: 'all', now: NOW, tr: english })[0];
    assert.equal(pinned.title, 'Pinned');
    assert.deepEqual(pinned.photos, []);
    assert.deepEqual(pinned.rows.map(entry => entry.id), ['p2', 'p1', 'pin']);
});

test('filter and query narrow the sections', () => {
    const { entries, metadata } = fixture();
    const photos = buildSections(entries, metadata, { query: '', filter: 'photo', now: NOW, tr: english });
    assert.deepEqual(photos.map(section => section.id), ['today']);
    assert.equal(photos[0].rows.length, 0);
    assert.equal(photos[0].photos.length, 2);
    const links = buildSections(entries, metadata, { query: 'quickshell', filter: 'link', now: NOW, tr: english });
    assert.equal(links.length, 1);
    assert.deepEqual(links[0].rows.map(entry => entry.id), ['mon']);
    assert.deepEqual(buildSections(entries, metadata, { query: 'nothing-here', filter: 'all', now: NOW, tr: english }), []);
});

test('sections use local calendar days, not 24 hour distance', () => {
    const late = new Date(2026, 9, 22, 23, 59).toISOString();
    const early = new Date(2026, 9, 23, 0, 1).toISOString();
    const entries = [file('a', 'a.txt', late), file('b', 'b.txt', early)];
    const sections = buildSections(entries, {}, { query: '', filter: 'all', now: new Date(2026, 9, 23, 0, 30), tr: english });
    assert.deepEqual(sections.map(section => section.id), ['today', 'yesterday']);
});

test('dayTitle names days', () => {
    assert.equal(dayTitle('pinned', NOW, english), 'Pinned');
    assert.equal(dayTitle('yesterday', NOW, english), 'Yesterday');
    assert.equal(dayTitle('earlier', NOW, english), 'Earlier');
    assert.equal(dayTitle('2026-10-19', NOW, english), 'Monday');
    assert.equal(dayTitle('2026-10-17', NOW, english), 'Saturday');
    assert.equal(dayTitle('2026-10-12', NOW, english), 'October 12');
    assert.equal(dayTitle('2025-12-31', NOW, english), 'December 31, 2025');
});

test('rowTime shows clock times in days and dates in pinned', () => {
    assert.equal(rowTime({ addedAt: at(23, 9, 5) }, 'today', english, NOW), '09:05');
    assert.equal(rowTime({ addedAt: at(19, 18, 40) }, '2026-10-19', english, NOW), '18:40');
    assert.equal(rowTime({ addedAt: at(23, 14, 2) }, 'pinned', english, NOW), '14:02');
    assert.equal(rowTime({ addedAt: at(12, 9, 0) }, 'pinned', english, NOW), 'Oct 12');
    assert.equal(rowTime({ addedAt: at(12, 9, 0, 9, 2025) }, 'pinned', english, NOW), 'Oct 12, 2025');
    assert.equal(rowTime({ addedAt: '' }, 'earlier', english, NOW), '');
    assert.equal(rowTime({ addedAt: '' }, 'pinned', english, NOW), '');
});

test('rowTime in the flat recent list shows the clock today and the date before', () => {
    assert.equal(rowTime({ addedAt: at(23, 9, 5) }, 'recent', english, NOW), '09:05');
    assert.equal(rowTime({ addedAt: at(22, 18, 40) }, 'recent', english, NOW), 'Oct 22');
    assert.equal(rowTime({ addedAt: '' }, 'recent', english, NOW), '');
});

test('formatSize uses base 1024 with localized units', () => {
    assert.equal(formatSize(2516582, english), '2.4 MB');
    assert.equal(formatSize(188416, english), '184 KB');
    assert.equal(formatSize(812, english), '812 B');
    assert.equal(formatSize(0, english), '0 B');
    assert.equal(formatSize(1048575, english), '1.0 MB');
    assert.equal(formatSize(-1, english), '');
    assert.equal(formatSize(undefined, english), '');
});

test('entryType maps kinds, mime types and extensions', () => {
    assert.equal(entryType({ kind: 'image', uri: 'https://x.test/a' }), 'photo');
    assert.equal(entryType({ kind: 'link', uri: 'https://x.test/' }), 'link');
    assert.equal(entryType({ kind: 'spotify', uri: 'https://open.spotify.com/track/x' }), 'link');
    assert.equal(entryType({ kind: 'text', text: 'hi' }), 'text');
    assert.equal(entryType(file('a', 'a.JPG', ''), undefined), 'photo');
    assert.equal(entryType(file('a', 'a.heic', ''), undefined), 'photo');
    assert.equal(entryType(file('a', 'a.pdf', ''), undefined), 'file');
    assert.equal(entryType(file('a', 'noext', ''), { mimeType: 'image/webp' }), 'photo');
    assert.equal(entryType(file('a', 'x.png', ''), { mimeType: 'application/pdf' }), 'file');
    assert.equal(entryType(file('a', 'Folder', ''), { mimeType: 'inode/directory', folder: true }), 'file');
});

test('previewSource shows thumbnails for photos and other files, never for folders or missing files', () => {
    const photo = file('p', 'a.png', '');
    const pdf = file('d', 'a.pdf', '');
    const folder = file('f', 'Folder', '');
    assert.equal(previewSource(photo, { available: true, mimeType: 'image/png', thumbnail: '' }), photo.uri);
    assert.equal(previewSource(photo, { available: true, mimeType: 'image/png', thumbnail: 'file:///t.png' }), 'file:///t.png');
    assert.equal(previewSource(photo, undefined), '');
    assert.equal(previewSource(photo, { available: false, thumbnail: 'file:///t.png' }), '');
    assert.equal(previewSource(pdf, { available: true, mimeType: 'application/pdf', thumbnail: '' }), '');
    assert.equal(previewSource(pdf, { available: true, mimeType: 'application/pdf', thumbnail: 'file:///p.png' }), 'file:///p.png');
    assert.equal(previewSource(folder, { available: true, folder: true, thumbnail: 'file:///f.png' }), '');
    assert.equal(previewSource({ kind: 'text', text: 'hi' }, { available: true, thumbnail: 'file:///x.png' }), '');
    assert.equal(previewSource({ kind: 'link', uri: 'https://x.test/' }, undefined), '');
});

test('previewKind marks videos and aligns pages', () => {
    assert.equal(previewKind(file('v', 'a.mkv', ''), { mimeType: 'video/x-matroska' }), 'video');
    assert.equal(previewKind(file('p', 'a.jpg', ''), { mimeType: 'image/jpeg' }), 'photo');
    assert.equal(previewKind(file('d', 'a.pdf', ''), { mimeType: 'application/pdf' }), 'page');
});

test('typeCounts totals match the entry count', () => {
    const { entries, metadata } = fixture();
    const counts = typeCounts(entries, metadata);
    assert.deepEqual(counts, { all: 7, file: 3, photo: 2, link: 1, text: 1 });
    assert.equal(counts.file + counts.photo + counts.link + counts.text, entries.length);
});

test('matchesQuery searches label, text, path and url', () => {
    const doc = file('a', 'Договір.pdf', '');
    assert.equal(matchesQuery(doc, undefined, ''), true);
    assert.equal(matchesQuery(doc, undefined, 'договір'), true);
    assert.equal(matchesQuery(doc, undefined, 'documents'), true);
    assert.equal(matchesQuery(doc, undefined, 'ДОГОВІР'), true);
    assert.equal(matchesQuery(doc, undefined, 'missing'), false);
    const note = { id: 'n', kind: 'text', uri: '', text: 'Buy Milk\nand eggs', label: 'Buy Milk', addedAt: '', pinned: false };
    assert.equal(matchesQuery(note, undefined, 'eggs'), true);
    const link = { id: 'l', kind: 'link', uri: 'https://www.example.org/guide/start?x=1', label: 'Guide', addedAt: '', pinned: false };
    assert.equal(matchesQuery(link, undefined, 'example.org'), true);
    assert.equal(matchesQuery(link, undefined, '/guide'), true);
    assert.equal(matchesQuery(link, undefined, 'https'), false);
    assert.equal(matchesQuery(link, undefined, 'x=1'), false);
});

test('entrySubtitle describes files, photos, links and notes', () => {
    const pdf = file('a', 'Договір.pdf', '');
    assert.equal(pdf.uri, 'file:///home/u/Documents/%D0%94%D0%BE%D0%B3%D0%BE%D0%B2%D1%96%D1%80.pdf');
    const info = { size: 2516582, mimeType: 'application/pdf', available: true };
    assert.equal(entrySubtitle(pdf, info, { tr: english, home: '/home/u' }), 'PDF · 2.4 MB · ~/Documents');
    assert.equal(entrySubtitle(pdf, info, { tr: english, home: '/home/other' }), 'PDF · 2.4 MB · /home/u/Documents');
    assert.equal(entrySubtitle(pdf, undefined, { tr: english, home: '/home/u' }), 'PDF · ~/Documents');
    assert.equal(entrySubtitle(pdf, { available: false }, { tr: english, home: '/home/u' }), 'Original not found');
    const dir = { id: 'd', uri: 'file:///home/u/Projects/', label: 'Projects', addedAt: '', pinned: false };
    assert.equal(entrySubtitle(dir, { folder: true, available: true }, { tr: english, home: '/home/u' }), 'Folder · ~');
    const png = file('p', 'a.png', '');
    assert.equal(entrySubtitle(png, { mimeType: 'image/png', available: true }, { tr: english, home: '/home/u' }), 'Photo');
    const web = { id: 'w', kind: 'image', uri: 'https://x.test/p', imageUrl: 'https://x.test/p.jpg', previewUrl: 'https://x.test/p.jpg', label: 'p', addedAt: '', pinned: false };
    assert.equal(entrySubtitle(web, undefined, { tr: english, home: '' }), 'Web photo · not downloaded');
    const saved = Object.assign({}, web, { localUri: 'file:///home/u/pic.jpg' });
    assert.equal(entrySubtitle(saved, { mimeType: 'image/jpeg', size: 812, available: true }, { tr: english, home: '/home/u' }), 'Photo · 812 B');
    const link = { id: 'l', kind: 'link', uri: 'https://www.example.org:8080/guide', label: 'g', addedAt: '', pinned: false };
    assert.equal(entrySubtitle(link, undefined, { tr: english, home: '' }), 'example.org');
});

test('note subtitles count lines', () => {
    const note = lines => ({ id: 'n', kind: 'text', uri: '', text: Array.from({ length: lines }, (_, index) => 'l' + index).join('\n'), label: 'l0', addedAt: '', pinned: false });
    const sub = (lines, tr) => entrySubtitle(note(lines), undefined, { tr, home: '' });
    assert.equal(sub(1, english), 'Note');
    assert.equal(sub(3, english), 'Note · 3 lines');
});

test('typeBadge gives a short label and a tone', () => {
    assert.deepEqual(typeBadge(file('a', 'x.pdf', ''), undefined), { text: 'PDF', tone: 'document' });
    assert.deepEqual(typeBadge(file('a', 'x.zip', ''), undefined), { text: 'ZIP', tone: 'archive' });
    assert.deepEqual(typeBadge(file('a', 'x.doc', ''), undefined), { text: 'DOC', tone: 'office' });
    assert.deepEqual(typeBadge(file('a', 'x.mp3', ''), undefined), { text: 'MP3', tone: 'media' });
    assert.deepEqual(typeBadge(file('a', 'x.weirdext', ''), undefined), { text: 'WEIR', tone: 'neutral' });
    assert.deepEqual(typeBadge(file('a', 'LICENSE', ''), undefined), { text: '', tone: 'neutral' });
    assert.deepEqual(typeBadge({ kind: 'link', uri: 'https://x.test/' }, undefined), { text: '', tone: 'link' });
    assert.deepEqual(typeBadge({ kind: 'spotify', uri: 'https://open.spotify.com/track/x' }, undefined), { text: '', tone: 'link' });
    assert.deepEqual(typeBadge({ kind: 'text', text: 'x' }, undefined), { text: '', tone: 'note' });
});

test('newestFirst puts later entries first on equal times and undated ones last', () => {
    const same = at(23, 12, 0);
    const entries = [
        { id: 'old', addedAt: at(20, 9, 0) },
        { id: 'legacy', addedAt: '' },
        { id: 'a', addedAt: same },
        { id: 'b', addedAt: same },
        { id: 'newest', addedAt: at(23, 14, 0) },
    ];
    assert.deepEqual(newestFirst(entries).map(entry => entry.id), ['newest', 'b', 'a', 'old', 'legacy']);
    assert.deepEqual(entries.map(entry => entry.id), ['old', 'legacy', 'a', 'b', 'newest'], 'input is not reordered');
});

test('stashFailureText names the store, entry and pin limits', () => {
    assert.equal(stashFailureText('too-large', english), 'Stash is full. Remove something to add more.');
    assert.equal(stashFailureText('limit', english), '300 items reached. Pin what matters or remove some.');
    assert.equal(stashFailureText('pin-limit', english), 'You can pin up to 50 items.');
    assert.equal(stashFailureText('item-too-large', english), 'This is too large for Stash.');
    assert.equal(stashFailureText('preview', english), '');
    assert.equal(stashFailureText('', english), '');
});

test('clipboardFailureText explains a failed paste or copy', () => {
    assert.equal(clipboardFailureText('empty', english), 'The clipboard is empty.');
    assert.equal(clipboardFailureText('clipboard-unavailable', english), "Could not reach the clipboard. Install wl-clipboard.");
    assert.equal(clipboardFailureText('helper-failed', english), 'Could not finish the clipboard action.');
    // Any other failure of a clipboard action reads the same; the store limits keep their own message.
    assert.equal(clipboardFailureText('invalid', english), 'Could not finish the clipboard action.');
    assert.equal(clipboardFailureText('item-too-large', english), 'This is too large for Stash.');
    assert.equal(clipboardFailureText('limit', english), '300 items reached. Pin what matters or remove some.');
    // Preview and read-only are not failures the user can act on.
    assert.equal(clipboardFailureText('preview', english), '');
    assert.equal(clipboardFailureText('read-only', english), '');
    assert.equal(clipboardFailureText('', english), '');
});

// A test catalog with three plural forms, a comma decimal mark and the day before the month.
const testCatalog = catalogTranslator({
    'Note': 'Nt',
    '{count} line': { one: '{count} ln', few: '{count} lns', many: '{count} lnz' },
    'decimal mark|.': ',',
    'MB': 'MiB',
    'date|October': 'Oct-x',
    'short date|Oct': 'oc',
    '{month} {day}': '{day} {month}',
    '{month} {day}, {year}': '{day} {month} {year}',
}, { plural: 'east-slavic' });

test('subtitles, sizes and dates follow the catalog of the chosen language', () => {
    const note = lines => ({ id: 'n', kind: 'text', uri: '', text: Array.from({ length: lines }, (_, index) => 'l' + index).join('\n'), label: 'l0', addedAt: '', pinned: false });
    const sub = lines => entrySubtitle(note(lines), undefined, { tr: testCatalog, home: '' });
    assert.equal(sub(1), 'Nt');
    assert.equal(sub(3), 'Nt · 3 lns');
    assert.equal(sub(5), 'Nt · 5 lnz');
    assert.equal(sub(11), 'Nt · 11 lnz');
    assert.equal(sub(21), 'Nt · 21 ln');
    assert.equal(sub(22), 'Nt · 22 lns');
    assert.equal(formatSize(2516582, testCatalog), '2,4 MiB');
    // A unit the catalog leaves out stays English.
    assert.equal(formatSize(188416, testCatalog), '184 KB');
    assert.equal(dayTitle('2026-10-12', NOW, testCatalog), '12 Oct-x');
    assert.equal(dayTitle('2025-10-12', NOW, testCatalog), '12 Oct-x 2025');
    assert.equal(rowTime({ addedAt: at(12, 9, 0) }, 'pinned', testCatalog, NOW), '12 oc');
});

test('every Stash text goes through the translation function', () => {
    assert.equal(dayTitle('pinned', NOW, marked), '[Pinned]');
    assert.equal(dayTitle('2026-10-19', NOW, marked), '[Monday]');
    assert.equal(stashFailureText('limit', marked), '[300 items reached. Pin what matters or remove some.]');
    assert.equal(clipboardFailureText('empty', marked), '[The clipboard is empty.]');
    assert.equal(entrySubtitle(file('a', 'x.pdf', ''), { available: false }, { tr: marked, home: '' }), '[Original not found]');
});


test('Stash accepted fill is opaque, theme-derived and AA across both palette families', () => {
    for (const appearance of ['dark', 'light']) {
        for (const palette of ['own', 'wallpaper']) {
            for (const accent of ['#869677', '#FF0000', '#0000FF', '#FFFFFF', '#000000', '#00FF00', '#B36AF2', '#EDAE10']) {
                const tokens = resolveTheme({ appearance, accent, palette, fontFamily: 'Geist', reducedMotion: true });
                const { fill, ink } = stashStripDropStyle(tokens);
                assert.match(fill, /^#[0-9A-Fa-f]{6}$/);
                assert.equal(ink, tokens.text);
                assert.ok(contrastRatio(ink, fill) >= 4.5, `${appearance} ${accent}`);
                if (accent === '#869677' && palette === 'own')
                    assert.equal(fill, composite(tokens.accent, 0.29, tokens.surfaceOverlay));
            }
        }
    }
});

test('Stash cue centers the actual tray ink and label ink at both unchanged strip heights', () => {
    const near = (a, b) => assert.ok(Math.abs(a - b) < 1e-8, `${a} ≠ ${b}`);
    for (const height of [28, 44]) for (const width of [358, 244, 181.5]) for (const labelWidth of [108.67, 151, 0]) {
        for (const mirrored of [false, true]) {
            const g = stashStripCueGeometry(width, height, 18, labelWidth, 8, mirrored);
            const trayInk = 18 * 19.8 / 24;
            const left = g.iconX + (18 - trayInk) / 2;
            const right = left + trayInk;
            const bounds = labelWidth ? [Math.min(left, g.labelInkX), Math.max(right, g.labelInkX + labelWidth)] : [left, right];
            near((bounds[0] + bounds[1]) / 2, width / 2);
            near(g.iconY + 18 * 11.8 / 24, height / 2);
            near(g.centerY, height / 2);
            if (labelWidth) near(mirrored ? left - (g.labelInkX + labelWidth) : g.labelInkX - right, 8);
        }
    }
});

test('inline Stash uses the visual state only; no ghost overpaint, or action/geometry change', () => {
    const quick = readFileSync(new URL('../../quickshell/features/shelf/StashQuick.qml', import.meta.url), 'utf8');
    const curtain = readFileSync(new URL('../../quickshell/features/sidebar/StashCurtain.qml', import.meta.url), 'utf8');
    assert.match(quick, /stripDropVisible: strip && writable && dropHeld/);
    assert.match(quick, /stripDropActive: stripDropVisible && dropHere/);
    assert.match(quick, /stripSize: openInline && !entries.length \? Metrics.controlSmall : Metrics.controlLarge/);
    assert.match(quick, /DropArea \{\s*id: dropArea\s*anchors.fill: parent/);
    assert.match(quick, /drag.accepted = root.writable && !root.exportInProgress && DropLogic.supportsShelfOffer\(drag.formats\)/);
    assert.match(quick, /drop.accept\(Qt.CopyAction\)/);
    assert.match(quick, /visible: root.strip && !root.stripDropVisible/);
    assert.doesNotMatch(quick, /opacity: root.dropHeld \? 0.35/);
    assert.match(quick, /Accessible.name: title\s*Accessible.ignored: !visible/);
    assert.match(curtain, /fill: root.extent === 0 && quick.stripDropActive/);
    assert.match(curtain, /enabled: !Theme.tokens.reducedMotion\s*ColorAnimation \{ duration: Motion.state/);
    assert.match(curtain, /height: quick.height \+ Metrics.space2\s*extent: root.radius\s*visible: root.extent > 0 && quick.stripDropActive/);
});
