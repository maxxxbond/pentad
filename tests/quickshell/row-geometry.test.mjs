import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { rowGeometry, stashTail } from '../../quickshell/logic/row-geometry.mjs';

for (const width of [180, 240, 260, 360, 432, 509]) {
    for (const tail of [16, stashTail(width, false), stashTail(width, true), 76]) {
        test(`stable row grid width ${width}, trailing family ${tail}`, () => {
            const ltr = rowGeometry(width, tail);
            const rtl = rowGeometry(width, tail, { rtl: true });
            assert.equal(ltr.leadX, 8);
            assert.equal(ltr.leadCenter, 24);
            assert.equal(ltr.textX, 48);
            assert.equal(ltr.tailX + tail, width - 8);
            assert.equal(ltr.textX + ltr.textWidth + 8, ltr.tailX);
            assert.equal(rtl.leadX, width - ltr.leadX - 32);
            assert.equal(rtl.textX, width - ltr.textX - ltr.textWidth);
            assert.equal(rtl.tailX, width - ltr.tailX - tail);
            assert.equal(rtl.textWidth, ltr.textWidth);
            for (const state of ['normal', 'hover', 'pressed', 'selected', 'selected-hover', 'focus', 'focused-selected',
                'disabled', 'connected', 'busy', 'error', 'long-title', 'pinned', 'missing', 'drag-accept', 'drag-reject']) {
                // UI state is deliberately absent from the model's inputs.
                assert.deepEqual(rowGeometry(width, tail, { state }), ltr);
                for (const scale of [1, 1.25])
                    assert.equal(ltr.textX * scale, 48 * scale);
            }
        });
    }
}
test('stash switches the whole family by width, not selection or time', () => {
    assert.equal(stashTail(259, false), 48);
    assert.equal(stashTail(260, false), 92);
    assert.equal(stashTail(600, true), 48);
});
test('extreme collapsed widths never produce negative text widths', () => {
    for (const width of [0, 4, 8, 24, 80]) {
        const slots = rowGeometry(width, 92);
        assert.ok(slots.textWidth >= 0);
        assert.ok(slots.tailWidth >= 0);
    }
});

test('Stash row grid child selectors cannot collide with any entry ID', () => {
    const source = file => readFileSync(new URL(file, import.meta.url), 'utf8');
    const row = source('../../quickshell/features/shelf/StashRow.qml');
    const view = source('../../quickshell/features/shelf/StashView.qml');
    const fixture = source('../../quickshell/tests/shelf-files.qml');
    const children = [...row.matchAll(/objectName: "(stash-content-[^"]+)"/g)].map(match => match[1]);
    assert.deepEqual(children, ['stash-content-lead', 'stash-content-text-stack', 'stash-content-tail']);
    assert.ok(view.includes("objectName: 'stash-row-' + slot.modelData.entry.id"));
    assert.ok(fixture.includes("root.find(view, 'stash-row-text')"));
    assert.ok(fixture.includes("root.find(textRow, 'stash-content-text-stack')"));
    for (const id of ['text', 'lead', 'tail', ...children])
        assert.ok(!children.includes('stash-row-' + id));
});
