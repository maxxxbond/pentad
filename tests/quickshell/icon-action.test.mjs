import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { presentation, offset } from '../../quickshell/logic/icon-action.mjs';

const read = path => readFileSync(new URL('../../quickshell/' + path, import.meta.url), 'utf8');

test('icon-action presentation is independent of command variant and fails to circle', () => {
    for (const style of ['quiet', 'circle', 'grouped']) assert.equal(presentation(style), style);
    for (const value of ['primary', 'danger', '', null, undefined, 1, {}, 'toString'])
        assert.equal(presentation(value), 'circle');
});
test('optical offset cannot displace the glyph beyond its independent hit target', () => {
    for (const scale of [1, 1.25, 1.5, 2]) {
        assert.deepEqual(offset(99 * scale, -99 * scale, 32 * scale, 32 * scale, 20 * scale, 2 * scale),
            { x: 2 * scale, y: -2 * scale });
        assert.deepEqual(offset(-1 * scale, 1 * scale, 32 * scale, 32 * scale, 20 * scale, 2 * scale),
            { x: -1 * scale, y: 1 * scale });
    }
    assert.deepEqual(offset(20, -20, 21, 22, 20, 2), { x: 0.5, y: -1 });
    assert.deepEqual(offset(NaN, Infinity, 15, 15, 20, 2), { x: 0, y: 0 });
    assert.deepEqual(offset(7, 7, Infinity, -1, 20, 2), { x: 0, y: 0 });
});
test('new SDK types are registered and reuse the button state machine', () => {
    const registry = read('components/qmldir');
    for (const type of ['PentadIconAction', 'PentadIconActionGroup', 'PentadCountBadge']) {
        assert.match(registry, new RegExp('^' + type + ' 1\\.0 ' + type + '\\.qml$', 'm'));
    }
    const action = read('components/PentadIconAction.qml');
    assert.match(action, /\nPentadButton \{/);
    assert.match(action, /iconSize: Metrics.statusIcon/);
    assert.match(action, /effectivePresentation === "circle" \? Theme.tokens.surfaceRaised : "transparent"/);
    assert.match(action, /localFocusMark: true/);
    assert.doesNotMatch(action, /\b(?:MouseArea|TapHandler|Button)\s*\{/);
    assert.match(action, /action.enabled && !event.isAutoRepeat\) action.click\(\)/);
    const base = read('components/PentadButton.qml');
    assert.match(base, /property bool localFocusMark: false/);
    assert.match(base, /property point iconOpticalOffset: Qt.point\(0, 0\)/);
    assert.match(base, /enabled: requestedEnabled && !pending/);
    const group = read('components/PentadIconActionGroup.qml');
    assert.match(group, /radius: Metrics.radiusPill/);
    assert.doesNotMatch(group, /\b(?:MouseArea|TapHandler|Button)\s*\{/);
});
test('count badges preserve zero policy of legacy header and hide Stash zero', () => {
    const badge = read('components/PentadCountBadge.qml');
    assert.match(badge, /property bool hideZero: true/);
    assert.match(badge, /count >= 0 && \(!hideZero \|\| count > 0\)/);
    assert.match(badge, /font.features: \(\{ tnum: 1 \}\)/);
    assert.doesNotMatch(badge, /\b(?:MouseArea|TapHandler|Button)\s*\{/);
    const header = read('components/PentadSectionHeader.qml');
    assert.match(header, /PentadCountBadge \{[\s\S]*?count: root.count[\s\S]*?hideZero: false/);
    const stash = read('features/shelf/StashView.qml');
    assert.match(stash, /PentadCountBadge \{[\s\S]*?count: root.shelf.entries.length/);
    assert.match(stash, /objectName: 'stash-detach'[\s\S]*?presentation: "circle"/);
    assert.match(stash, /objectName: 'stash-close'[\s\S]*?presentation: "circle"/);
});
test('Tools keeps its close target and session host preserves lock and power dispatch', () => {
    const tools = read('features/sidebar/ToolPalette.qml');
    assert.match(tools, /objectName: 'sidebar-tool-palette-close'[\s\S]*?presentation: "quiet"[\s\S]*?onClicked: root.dismiss\(true\)/);
    const session = read('features/system/SessionHeader.qml');
    assert.match(session, /PentadIconActionGroup \{[\s\S]*?id: actionGroup/);
    assert.match(session, /objectName: "control-center-session-lock"[\s\S]*?enabled: root.session.canRequest\("lock"\)[\s\S]*?onPressed: root.requestAction\("lock"\)/);
    assert.match(session, /objectName: "control-center-session-menu"[\s\S]*?Accessible.role: Accessible.ButtonMenu[\s\S]*?onPressed: powerMenu.toggle\(\)/);
});
