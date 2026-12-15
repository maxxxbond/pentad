import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
import { fileUri } from '../../quickshell/logic/bar-tools.mjs';
import { localFilePaths, shelfLabel } from '../../quickshell/logic/shelf.mjs';

const path = '/tmp/Звіт #1?/сцена %23 #2?.png';
const expected = 'file:///tmp/%D0%97%D0%B2%D1%96%D1%82%20%231%3F/%D1%81%D1%86%D0%B5%D0%BD%D0%B0%20%2523%20%232%3F.png';
const qml = name => readFileSync(new URL('../../quickshell/features/screenshot/' + name + '.qml', import.meta.url), 'utf8');

test('saving a screenshot to Stash preserves the exact path and display name', () => {
    const handler = qml('ScreenshotEditor').match(/^        function onExported\(closeAfter\) \{.*?^        \}/ms)[0];
    const stashed = [];
    const root = {
        screenshot: { lastExport: { saved: true, path } },
        services: { text: key => key, shelf: { addUris: values => stashed.push(...values) } },
        stashNext: true, rememberStyle() {}
    };
    vm.runInNewContext(handler + '\nonExported(true);', { root, Files: { fileUri } });
    assert.equal(root.stashNext, false);
    assert.deepEqual(stashed, [expected]);
    assert.deepEqual(localFilePaths(stashed), { ok: true, paths: [path] });
    assert.equal(shelfLabel(stashed[0]), 'сцена %23 #2?.png');
    assert.equal(localFilePaths(['file:///tmp/other.png?query']).ok, false);
});

test('the screenshot canvas and saved-history thumbnails address the same local file', () => {
    for (const [component, binding, fields] of [
        ['ScreenshotCanvas', /source: (root\.imagePath[^\n]+)/, { root: { imagePath: path } }],
        ['ScreenshotHistory', /source: ((?:encodeURI|Files\.fileUri)\([^\n]+)/, { cell: { modelData: { path } } }]
    ]) {
        const expression = qml(component).match(binding)[1];
        assert.equal(vm.runInNewContext(expression, { ...fields, Files: { fileUri } }), expected);
        if (component === 'ScreenshotCanvas')
            assert.equal(vm.runInNewContext(expression, { root: { imagePath: '' }, Files: { fileUri } }), '');
    }
});
