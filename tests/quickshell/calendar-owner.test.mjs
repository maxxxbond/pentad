import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createHash } from 'node:crypto';

const dir = new URL('../../quickshell/features/calendar/', import.meta.url);
const pin = JSON.parse(readFileSync(new URL('calendar-ui-v1.json', dir), 'utf8'));
const digest = text => createHash('sha256').update(text).digest('hex');

test('shared Calendar views are pinned to one owner with only host imports adapted', () => {
    assert.equal(pin.schemaVersion, 1);
    assert.equal(pin.repository, 'maxxxbond/pentad-calendar');
    assert.match(pin.sourceCommit, /^[a-f0-9]{40}$/);
    assert.equal(pin.license, 'GPL-3.0-only');
    assert.deepEqual(Object.keys(pin.files).sort(), [
        'CalendarAgenda.qml', 'CalendarChoice.qml', 'CalendarDateNavigation.qml',
        'CalendarEditor.qml', 'CalendarInspector.qml', 'CalendarMonth.qml', 'CalendarWeek.qml',
    ]);
    for (const [file, expected] of Object.entries(pin.files)) {
        const shell = readFileSync(new URL(file, dir), 'utf8');
        assert.equal(digest(shell), expected.shellSha256, file);
        const original = shell.replace(/^import qs\.components$/gm, 'import "../../components"')
            .replace(/^import qs\.theme$/gm, 'import "../../theme"');
        assert.equal(digest(original), expected.sourceSha256, file);
    }
});
