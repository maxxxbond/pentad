import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {regulatorLayout} from '../../quickshell/logic/regulator-geometry.mjs';
const read = name => readFileSync(new URL('../../quickshell/'+name, import.meta.url), 'utf8');
test('Control Center grid opts in only genuine horizontal audio and brightness level consumers', () => {
    const grid=read('features/system/QuickSettingsGrid.qml');
    const pattern=/boundedRegulatorPreview: cell\.placement\.template === "range-horizontal"/g;
    assert.equal([...grid.matchAll(pattern)].length,2);
    assert.match(grid,/id: brightnessItem[\s\S]*?boundedRegulatorPreview: cell\.placement\.template === "range-horizontal"/);
    assert.match(grid,/id: audioItem[\s\S]*?boundedRegulatorPreview: cell\.placement\.template === "range-horizontal"/);
    for (const file of ['features/system/QuickSettingsDetails.qml','features/settings/SettingsDevicePanel.qml'])
        assert.doesNotMatch(read(file), /boundedRegulatorPreview:/);
    assert.match(read('components/PentadScrubber.qml'), /property bool boundedRegulator: false/);
    assert.match(read('features/system/AudioControls.qml'), /property bool boundedRegulatorPreview: false/);
    assert.match(read('features/system/BrightnessControls.qml'), /property bool boundedRegulatorPreview: false/);
});
test('horizontal grid may fall back on narrow cells without changing SDK or vertical', () => {
    for (const trailing of [0,48]) {
        const enough=regulatorLayout({width:368,height:48,leading:48,trailing,valueInkWidth:34.113});
        const narrow=regulatorLayout({width:enough.minWidth-1,height:48,leading:48,trailing,valueInkWidth:34.113});
        assert.equal(enough.usable,true); assert.equal(narrow.usable,false);
        assert.equal(narrow.leading.width,48); assert.equal(narrow.trailing.width,trailing);
    }
    assert.match(read('components/PentadScrubber.qml'), /boundedRegulator && regulatorLayout.usable/);
});
