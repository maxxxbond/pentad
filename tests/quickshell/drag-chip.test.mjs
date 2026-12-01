import test from 'node:test';
import assert from 'node:assert/strict';
import { MAX_TILT, REST_TILT, chipItems, chipSubject, chipTilt, offerItems } from '../../quickshell/logic/drag-chip.mjs';

test('dragged URIs become items with a guessed type and a decoded name', () => {
    const items = chipItems(['file:///home/user/Pictures/Caf%C3%A9%20board.png', 'https://example.test/a']);
    assert.equal(items.length, 2);
    assert.deepEqual([items[0].kind, items[0].name, items[0].mimeType], ['file', 'Café board.png', 'image/png']);
    assert.equal(items[1].kind, 'url');
    assert.deepEqual(chipItems(['not a uri']), []);
    assert.deepEqual(chipItems(undefined), []);
});

test('the chip shows the first item and counts the rest', () => {
    const subject = chipSubject(chipItems(['file:///tmp/trip.mov', 'file:///tmp/notes.txt']));
    assert.deepEqual(subject, { count: 2, name: 'trip.mov', uri: 'file:///tmp/trip.mov', mimeType: 'video/quicktime', kind: 'file' });
    assert.equal(chipSubject([]).count, 0);
    assert.equal(chipSubject(null).name, '');
});

test('a link shows its host and a text its first line, without a preview URI', () => {
    const link = chipSubject([{ kind: 'url', mimeType: 'text/uri-list', value: 'https://www.example.test/palettes?id=4' }]);
    assert.deepEqual([link.name, link.uri, link.kind], ['example.test', '', 'url']);
    const note = chipSubject([{ kind: 'text', mimeType: 'text/plain', value: '  Buy oat milk\nand bread' }]);
    assert.equal(note.name, 'Buy oat milk');
    assert.equal(chipSubject([{ kind: 'text', value: 'x'.repeat(80) }]).name.length, 48);
});

test('a hovering offer is read like the drop: files, links and text', () => {
    const event = data => ({ formats: Object.keys(data), getDataAsString: mime => data[mime] });
    assert.equal(offerItems(event({ 'text/uri-list': 'file:///tmp/a.pdf\r\nfile:///tmp/b.pdf\r\n' })).length, 2);
    assert.equal(offerItems(event({ 'text/plain': 'https://example.test' }))[0].kind, 'url');
    // Some sources hand their data over only on release: nothing to show yet.
    assert.deepEqual(offerItems(event({ 'text/uri-list': '' })), []);
    assert.deepEqual(offerItems(event({ 'image/png': 'x' })), []);
});

test('the chip leans at rest, swings with sideways speed and stops at the limit', () => {
    assert.equal(chipTilt(0), REST_TILT);
    assert.ok(chipTilt(400) > REST_TILT);
    assert.ok(chipTilt(-400) < REST_TILT);
    assert.equal(chipTilt(1e6), MAX_TILT);
    assert.equal(chipTilt(-1e6), -MAX_TILT);
    assert.equal(chipTilt(800, true), REST_TILT);
    assert.equal(chipTilt(NaN), REST_TILT);
});
