import test from 'node:test';
import assert from 'node:assert/strict';
import { keyboardLayoutState, keyboardLayoutNames, keyboardLayoutName, keyboardLayoutAfter, keyboardLayoutMenuRows } from '../../quickshell/logic/keyboard-layout.mjs';

const devices = keyboards => JSON.stringify({ mice: [], keyboards });

test('reads the active layout of the main keyboard with every layout it can switch to', () => {
    const text = devices([
        { name: 'power-button', main: false, layout: 'de,ua', variant: 'us,', active_keymap: 'German (US)', active_layout_index: 0 },
        { name: 'razer', main: true, layout: 'de,ua', variant: 'us,', active_keymap: 'Ukrainian', active_layout_index: 1 },
    ]);
    assert.deepEqual(keyboardLayoutState(text), { label: 'UA', name: 'Ukrainian', index: 1, count: 2, layouts: [
        { index: 0, code: 'de', variant: 'us', label: 'DE' },
        { index: 1, code: 'ua', variant: '', label: 'UA' },
    ] });
});

test('falls back to the first keyboard and the keymap name', () => {
    const single = keyboardLayoutState(devices([{ layout: 'us', active_keymap: 'English (US)', active_layout_index: 0 }]));
    assert.equal(single.label, 'US');
    assert.equal(single.count, 1);
    const unknown = keyboardLayoutState(devices([{ layout: '', active_keymap: 'English (US)', active_layout_index: 3 }]));
    assert.deepEqual(unknown, { label: 'EN', name: 'English (US)', index: -1, count: 0, layouts: [] });
});

test('returns null for missing or broken data', () => {
    assert.equal(keyboardLayoutState('not json'), null);
    assert.equal(keyboardLayoutState(devices([])), null);
    assert.equal(keyboardLayoutState(JSON.stringify({})), null);
    assert.equal(keyboardLayoutState(devices([{ main: true, layout: '', active_keymap: '' }])), null);
});

test('an unfinished keyboard read keeps the previous layout, but a valid empty list clears it', () => {
    const reply = (index, active_keymap) => devices([{ main: true, layout: 'us,ua,de', active_layout_index: index, active_keymap }]);
    const previous = keyboardLayoutState(reply(1, 'Ukrainian'));
    const virtual = reply(1, 'Ukrainian').replace(/\]\}$/, ',{"name":"hl-virtual-keyboard-wtype","active_layout_index":none}]}');
    assert.equal(keyboardLayoutState(virtual, previous), previous);
    assert.equal(keyboardLayoutState('{"mice":[]}', previous), previous);
    assert.equal(keyboardLayoutState(reply(null, 'none'), previous), previous);
    assert.equal(keyboardLayoutState(reply(2, 'German'), previous).label, 'DE');
    assert.equal(keyboardLayoutState(devices([]), previous), null);
});

test('names layouts and variants from the XKB registry', () => {
    const names = keyboardLayoutNames([
        '! model', '  pc105           Generic 105-key PC',
        '! layout', '  us              English (US)', '  de              German', '  ua              Ukrainian',
        '! variant', '  us              de: German (US)', '  intl            us: English (US, intl., with dead keys)',
        '! option', '  grp             Switching to another layout',
    ].join('\n'));
    assert.equal(names.de, 'German');
    assert.equal(names['de(us)'], 'German (US)');
    assert.equal(names['us(intl)'], 'English (US, intl., with dead keys)');
    assert.equal(names.pc105, undefined);
    assert.equal(names.grp, undefined);
    assert.equal(keyboardLayoutName({ code: 'de', variant: 'us', label: 'DE' }, names), 'German (US)');
    assert.equal(keyboardLayoutName({ code: 'de', variant: 'nodeadkeys', label: 'DE' }, names), 'German');
    assert.equal(keyboardLayoutName({ code: 'xx', variant: '', label: 'XX' }, names), 'XX');
    assert.equal(keyboardLayoutName({ code: 'ua', variant: '', label: 'UA' }, null), 'UA');
});

test('steps through layouts with wrap-around', () => {
    assert.equal(keyboardLayoutAfter(0, 2, 1), 1);
    assert.equal(keyboardLayoutAfter(1, 2, 1), 0);
    assert.equal(keyboardLayoutAfter(0, 3, -1), 2);
    assert.equal(keyboardLayoutAfter(1, 3, 5), 0);
    assert.equal(keyboardLayoutAfter(-1, 3, 1), 1);
    assert.equal(keyboardLayoutAfter(0, 1, 1), -1);
    assert.equal(keyboardLayoutAfter(0, 2, 0), -1);
});

test('bar disambiguates only repeated codes and does not change public base labels', () => {
    const input = (codes, variants, active = 0) => keyboardLayoutState(devices([
        { main: true, layout: codes, variant: variants, active_layout_index: active, active_keymap: 'English' },
    ])).layouts;
    const names = { us: 'English (US)', 'us(dvorak)': 'English (Dvorak)', de: 'German' };
    const rows = keyboardLayoutMenuRows(input('us,us,de', ',dvorak,'), names);
    assert.deepEqual(rows.map(row => row.barLabel), ['US', 'US·DV', 'DE']);
    assert.deepEqual(rows.map(row => row.label), ['US', 'US', 'DE']);
    assert.equal(rows[1].name, 'English (Dvorak)');
    assert.deepEqual(keyboardLayoutMenuRows(input('us', 'dvorak'), names).map(row => row.barLabel), ['US']);
    const unknown = keyboardLayoutMenuRows(input('us,us,us,us', ',foo_alpha,foo_beta,1'), names);
    assert.equal(new Set(unknown.map(row => row.barLabel)).size, 4);
    assert.match(unknown[1].name, /foo_alpha/);
    const foreign = keyboardLayoutMenuRows(input('English (US),English (Dvorak)', ','), {});
    assert.deepEqual(foreign.map(row => row.barLabel), ['ENG·US', 'ENG·DV']);
    assert.equal(foreign[1].name, 'English (Dvorak)');
});
