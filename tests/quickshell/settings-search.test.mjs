import { test } from 'node:test';
import assert from 'node:assert/strict';
import { matches, search } from '../../quickshell/logic/settings-search.mjs';
import { catalogTranslator } from './i18n-helpers.mjs';

const pages = [
    {
        id: 'appearance', group: 'personalization', icon: 'palette',
        label: 'Appearance', keywords: ['theme', 'colors'],
        sections: [
            {
                id: 'theme', label: 'Theme',
                items: [
                    { key: 'theme.mode', kind: 'select', control: 'segmented', document: 'theme', path: 'mode',
                        label: 'Dark mode', keywords: ['light', 'night'] },
                    { key: 'theme.softness', kind: 'text', control: 'text', document: 'theme', path: 'softness',
                        label: 'Soft accent' }
                ]
            }
        ]
    },
    {
        id: 'bar', group: 'shell', icon: 'bar', label: 'Bar', keywords: [],
        sections: [
            {
                id: 'tray', label: 'Tray',
                items: [
                    { key: 'trayIcons', kind: 'select', control: 'segmented', document: 'layout', path: 'trayIcons',
                        label: 'Tray icons', keywords: ['systray', 'status'] },
                    { key: 'showSeconds', kind: 'boolean', control: 'toggle', document: 'layout', path: 'showSeconds',
                        label: 'Seconds' }
                ]
            }
        ]
    }
];

// A translation with its own words: labels, a translated keyword and extra catalog keywords.
const translated = catalogTranslator({
    'Tray icons': 'Zicons du plateau',
    'Soft accent': 'Accent d’ombre',
    night: 'nuitzz',
}, { keywords: { 'item:showSeconds': 'horloge, chrono', 'page:appearance': 'apparence' } });

test('matches is case-insensitive and requires every word', () => {
    assert.equal(matches('dark mod', 'Dark mode'), true);
    assert.equal(matches('DARK', 'dark mode'), true);
    assert.equal(matches('tray zzz', 'Tray icons'), false);
    assert.equal(matches('tray icons', 'Icons of the tray'), true);
});

test('matches ignores the apostrophes ’ ʼ and the ASCII quote', () => {
    assert.equal(matches('don’t', 'Don’t disturb'), true);
    assert.equal(matches('dont', 'Donʼt disturb'), true);
    assert.equal(matches("don't", 'Dont disturb'), true);
    assert.equal(matches('don’t', 'Dont disturb'), true);
});

test('matches with no words in query is true and no match fails', () => {
    assert.equal(matches('', 'anything'), true);
    assert.equal(matches('xyzzy', 'Dark mode'), false);
});

test('search returns [] for empty or whitespace query', () => {
    assert.deepEqual(search(pages, ''), []);
    assert.deepEqual(search(pages, '   ', translated), []);
});

test('search finds item keywords', () => {
    assert.deepEqual(search(pages, 'tray'), [
        { pageId: 'bar', sectionId: 'tray', key: 'trayIcons', label: 'Tray icons' }
    ]);
});

test('search matches the translation and the English text, and returns the English label', () => {
    const hit = [{ pageId: 'bar', sectionId: 'tray', key: 'trayIcons', label: 'Tray icons' }];
    assert.deepEqual(search(pages, 'zicons', translated), hit);
    assert.deepEqual(search(pages, 'tray icons', translated), hit);
    assert.deepEqual(search(pages, 'zicons'), [], 'without the catalog only English matches');
    assert.deepEqual(search(pages, 'ombre', translated).map((r) => r.key), ['theme.softness']);
    assert.deepEqual(search(pages, 'nuitzz', translated).map((r) => r.key), ['theme.mode'], 'translated keywords match');
});

test('search matches the extra keywords a catalog gives pages and items', () => {
    assert.deepEqual(search(pages, 'chrono', translated).map((r) => r.key), ['showSeconds']);
    assert.deepEqual(search(pages, 'apparence', translated).map((r) => r.key), ['theme.mode', 'theme.softness']);
    assert.deepEqual(search(pages, 'chrono'), []);
});

test('search matches page label and keywords and keeps page then item order', () => {
    const results = search(pages, 'colors');
    assert.deepEqual(results.map((r) => r.key), ['theme.mode', 'theme.softness']);
    assert.deepEqual(search(pages, 'mode').map((r) => r.key), ['theme.mode']);
});

test('search handles no-match without throwing', () => {
    assert.deepEqual(search(pages, 'nothing-like-this'), []);
});

test('search with multiple words requires all words across the item haystack', () => {
    assert.deepEqual(search(pages, 'dark night').map((r) => r.key), ['theme.mode']);
    assert.deepEqual(search(pages, 'dark tray'), []);
});

test('search reports the tab of items that live in a tab', () => {
  const pages = [{ id: 'bar', label: 'Bar', tabs: [{ id: 'layout' }, { id: 'tools' }], sections: [
    { id: 'toggles', tab: 'tools', items: [{ key: 'ocr', label: 'OCR' }] },
    { id: 'size', tab: 'layout', items: [{ key: 'height', label: 'Height' }] }] }];
  assert.deepEqual(search(pages, 'ocr'), [{ pageId: 'bar', sectionId: 'toggles', key: 'ocr', label: 'OCR', tabId: 'tools' }]);
});

test('the panel search puts settings named after the words before those found by their page', async () => {
    const { bestHits } = await import('../../quickshell/logic/settings-search.mjs');
    const pages = [
        { id: 'bar', label: 'Bar', keywords: ['clock'], sections: [{ id: 'main', items: [
            { key: 'title', label: 'Active window title' },
            { key: 'battery', label: 'Battery percentage' },
            { key: 'seconds', label: 'Seconds in clock' },
        ] }] },
    ];
    assert.deepEqual(bestHits(pages, 'clock', null, 2).map(hit => hit.key), ['seconds', 'title']);
    assert.deepEqual(bestHits(pages, 'battery').map(hit => hit.key), ['battery']);
    assert.deepEqual(bestHits(pages, '  '), []);
});
