import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { pages as settingsPages } from '../../quickshell/logic/settings-catalog.mjs';
import { translator } from '../../quickshell/logic/i18n.mjs';
import { matches, search, bestHits, compileSearch, searchCompiled, bestHitsCompiled, resultLabel } from '../../quickshell/logic/settings-search.mjs';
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
    assert.deepEqual(search(pages, '’', translated), []);
});

test('search finds item keywords', () => {
    assert.deepEqual(search(pages, 'tray').map(hit => hit.key), ['trayIcons', 'showSeconds']);
    assert.deepEqual(search(pages, 'systray'), [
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

test('the panel search puts settings named after the words before those found by their page', () => {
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

test('rank puts exact, label, own keywords, section or tab and page results in stable order', () => {
    const fixture = [{ id: 'one', label: 'One', keywords: ['find'], tabs: [{ id: 'special', label: 'Find' }],
        sections: [
            { id: 'page-only', items: [{ key: 'page-result', label: 'Example' }] },
            { id: 'section', label: 'Find', items: [{ key: 'section-result', label: 'Example' }] },
            { id: 'tab', tab: 'special', items: [{ key: 'tab-result', label: 'Example' }] },
            { id: 'own', items: [
                { key: 'keyword-result', label: 'Example', keywords: ['find'] },
                { key: 'label-result', label: 'Find example' },
                { key: 'exact-result', label: 'Find' },
                { key: 'second-exact-result', label: 'Find' },
            ] },
        ] }];
    const expected = ['exact-result', 'second-exact-result', 'label-result', 'keyword-result',
        'section-result', 'tab-result', 'page-result'];
    const index = compileSearch(fixture);
    assert.deepEqual(search(fixture, 'ＦＩＮＤ').map(hit => hit.key), expected);
    assert.deepEqual(searchCompiled(index, 'find').map(hit => hit.key), expected);
    for (const limit of [1, 2, 4, Infinity])
        assert.deepEqual(bestHitsCompiled(index, 'find', limit).map(hit => hit.key), expected.slice(0, limit));
    assert.deepEqual(searchCompiled(index, 'find example').map(hit => hit.key),
        ['label-result', 'keyword-result', 'section-result', 'tab-result', 'page-result']);
});

test('the shipped catalog ranks the expected settings first in English and Ukrainian', () => {
    const uk = translator(JSON.parse(readFileSync(new URL('../../quickshell/catalogs/uk.json', import.meta.url), 'utf8')));
    const index = compileSearch(settingsPages, uk);
    for (const [label, enQuery, key, tabId] of [
        ['Clipboard', 'clipboard', 'clipboardEnter', undefined],
        ['Equalizer', 'equalizer', 'outputFiltersPanel', 'output'],
        ['DeepL key file', 'DeepL key', 'translateKeyFile', 'tools'],
        ['Firewall', 'firewall', 'firewallPanel', 'security'],
        ['VPN', 'vpn', 'vpnPanel', 'security'],
        ['Microphone', 'microphone', 'soundInputPanel', 'devices'],
        ['Choose input device', 'input device', 'chooseInputDevice', 'microphone'],
        ['Touchpad', 'touchpad', 'inputTouchpad', 'devices'],
        ['Open screenshot settings', 'screenshot settings', 'openScreenshotSettings', undefined],
    ]) {
        for (const query of [enQuery, uk.text(label)]) {
            const [hit] = bestHitsCompiled(index, query, 1);
            assert.equal(hit?.key, key, query);
            assert.equal(hit?.tabId, tabId, query);
        }
    }
    for (const query of ['clipboard', uk.text('Clipboard')])
        assert.ok(searchCompiled(index, query).some(hit => hit.key === 'pasteShortcut'));
    assert.ok(searchCompiled(index, 'input device').some(hit => hit.key === 'soundInputPanel'));
});

test('the bar tool visibility labels are searchable and keep their original hit keys', () => {
    const tr = catalogTranslator({
        'Show {name} on bar': 'Place {name} in the panel',
        'Translate text': 'Language tool',
    });
    const index = compileSearch(settingsPages, tr);
    for (const query of ['Show Translate text on bar', 'Place Language tool in the panel']) {
        const [hit] = bestHitsCompiled(index, query, 1);
        assert.equal(hit?.key, 'show-translate');
        assert.equal(resultLabel(hit, tr.text), 'Place Language tool in the panel');
    }
});


test('compiled search preserves translations, catalog order and exact ranked prefixes', () => {
    const index = compileSearch(pages, translated);
    for (const q of ['', ' ', '’', 'ＡＣＣＥＮＴ', 'theme', 'zicons', 'nuitzz', 'apparence', 'chrono', 'dark night', 'no match']) {
        assert.deepEqual(searchCompiled(index, q), search(pages, q, translated));
        for (const limit of [0, 1, 2, 4, -1, 2.5, Infinity, NaN])
            assert.deepEqual(bestHitsCompiled(index, q, limit), bestHits(pages, q, translated, limit));
    }
    const hits = searchCompiled(index, 'appearance');
    hits[0].key = 'unrelated';
    assert.deepEqual(searchCompiled(index, 'appearance'), search(pages, 'appearance', translated));
});

test('compiled rank uses each result label and tab when a key is repeated', () => {
    const fixture = [{ id: 'one', label: 'Page', keywords: ['match'], sections: [{ id: 's1', tab: 'a', items: [
        { key: 'same', label: 'First' }, { key: 'none' }, { key: 'x', label: '{name}', labelArgs: { name: 'Match' } }
    ] }] }, { id: 'two', label: 'Page', sections: [{ id: 's2', tab: 'b', items: [{ key: 'same', label: 'Match' }] }] }];
    const t = { text: (label, args) => label === undefined ? 'match' : translated.text(label, args),
        plural: translated.plural, keywords: () => [] };
    const index = compileSearch(fixture, t);
    assert.deepEqual(searchCompiled(index, 'match'), search(fixture, 'match', t));
    assert.deepEqual(bestHitsCompiled(index, 'match', 3), bestHits(fixture, 'match', t, 3));
    assert.deepEqual(searchCompiled(index, 'match').map(hit => [hit.key, hit.tabId]),
        [['x', 'a'], ['same', 'b'], ['same', 'a'], ['none', 'a']]);
});

test('rebuilding an index with a changed catalog updates labels and catalog keywords', () => {
    const first = compileSearch(pages, translated);
    const updated = catalogTranslator({ 'Tray icons': 'Different label' }, { keywords: { 'item:showSeconds': 'newword' } });
    const second = compileSearch(pages, updated);
    assert.equal(searchCompiled(first, 'zicons').length, 1);
    assert.equal(searchCompiled(second, 'zicons').length, 0);
    assert.deepEqual(searchCompiled(second, 'newword'), search(pages, 'newword', updated));
    assert.equal(searchCompiled(first, 'newword').length, 0);
});

test('page names and actual actions precede incidental matches on Bar', () => {
    for (const [query, page] of [['power', 'power'], ['backup', 'backup'], ['focus', 'notifications'],
        ['Do not disturb', 'notifications'], ['DeepL', 'bar']]) {
        assert.equal(search(settingsPages, query)[0].pageId, page, query);
    }
    assert.equal(search(settingsPages, 'DeepL')[0].key, 'translateKeyFile');
});
