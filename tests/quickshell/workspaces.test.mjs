import assert from 'node:assert/strict';
import test from 'node:test';
import {
    focusedOutput,
    focusedScreen,
    isPlayChoice,
    workspaceChoiceAtSlot,
    workspaceChoicesForOutput,
    workspaceDescription,
    workspaceLabel,
    workspaceNumberLabel,
    workspacesForOutput,
    representativeWorkspaceApps,
    matchWorkspaceDesktopEntry,
    matchWorkspaceDesktopEntries,
} from '../../quickshell/logic/workspaces.mjs';

const state = {
    outputs: [
        { id: '0', name: 'DP-1', activeWorkspaceId: '1' },
        { id: '1', name: 'HDMI-A-1', activeWorkspaceId: '2' },
    ],
    workspaces: [
        { id: '1', name: '1', monitor: 'DP-1', special: false, active: true },
        { id: '2', name: '2', monitor: 'HDMI-A-1', special: false, active: true },
        { id: 'special:scratch', name: 'special:scratch', monitor: 'DP-1', special: true, active: false },
        { id: 'special:music', name: 'special:music', monitor: 'DP-1', special: true, active: false },
        { id: '8', name: '8', monitor: 'DP-1', special: false, active: false },
    ],
};

test('workspace choices keep occupied IDs local, share globally free 1–5, and preserve specials', () => {
    const first = workspaceChoicesForOutput(state, '0');
    const second = workspaceChoicesForOutput(state, 'HDMI-A-1');
    assert.deepEqual(first.map((item) => item.id), ['1', '3', '4', '5', '8', 'special:music', 'special:scratch']);
    assert.deepEqual(second.map((item) => item.id), ['2', '3', '4', '5']);
    // layout.workspaceCount changes how many empty numbered workspaces are offered; occupied ones stay.
    assert.deepEqual(workspaceChoicesForOutput(state, 'HDMI-A-1', 3).map((item) => item.id), ['2', '3']);
    assert.deepEqual(workspaceChoicesForOutput(state, 'HDMI-A-1', 7).map((item) => item.id), ['2', '3', '4', '5', '6', '7']);
    assert.deepEqual(workspaceChoicesForOutput(state, '0', 1).map((item) => item.id), ['1', '8', 'special:music', 'special:scratch']);
    assert.equal(first.find((item) => item.id === '1').occupied, true);
    assert.equal(first.find((item) => item.id === '3').occupied, false);
    assert.deepEqual(workspacesForOutput(state, 'DP-1').map((item) => item.id), ['1', '8', 'special:music', 'special:scratch']);
    assert.equal(workspaceChoiceAtSlot(state, 'DP-1', 2).monitor, 'HDMI-A-1');
    assert.equal(workspaceChoiceAtSlot(state, 'DP-1', 9).id, '9');
    assert.equal(workspaceChoiceAtSlot(state, 'missing', 1), undefined);
});

test('labels hide special ordinals and expose their name', () => {
    const special = state.workspaces[2];
    assert.equal(workspaceLabel(special), 'scratch');
    assert.equal(workspaceNumberLabel(special), '');
    assert.equal(workspaceLabel({ id: '9000', name: '9000', game: true, displayName: 'Game X' }), 'Game X');
    assert.equal(workspaceDescription(special), 'scratch');
    assert.equal(workspaceDescription(state.workspaces[0]), '1');
    assert.equal(workspaceDescription({ id: 4, name: 'Code' }), '4 · Code');
});

test('a Play space joins the bar row only while it is on screen, and never by its number', () => {
    const away = {
        outputs: [{ id: '0', name: 'DP-1', activeWorkspaceId: '1' }],
        workspaces: [
            { id: '1', name: '1', monitor: 'DP-1', special: false, active: true },
            { id: '9000', name: '9000', monitor: 'DP-1', special: false, active: false },
        ],
    };
    assert.deepEqual(workspaceChoicesForOutput(away, '0', 1).map((item) => item.id), ['1']);
    const playing = { ...away, outputs: [{ id: '0', name: 'DP-1', activeWorkspaceId: '9000' }],
        workspaces: [{ ...away.workspaces[0], active: false }, { ...away.workspaces[1], active: true }] };
    const choices = workspaceChoicesForOutput(playing, '0', 1);
    assert.deepEqual(choices.map((item) => item.id), ['1', '9000']);
    assert.equal(choices[1].play, true);
    assert.equal(choices[0].play, false);
    assert.equal(workspaceNumberLabel(choices[1]), '');
    assert.equal(workspaceLabel(choices[1]), 'Game');
    assert.equal(isPlayChoice({ id: '8999', name: '8999' }), false);
    assert.equal(isPlayChoice({ id: 'special:9000', name: 'special:9000', special: true }), false);
});

test('workspace choices preserve real empty-workspace state', () => {
    const withEmpty = {
        outputs: state.outputs,
        workspaces: [{ ...state.workspaces[0], occupied: false }],
    };
    assert.equal(workspaceChoicesForOutput(withEmpty, 'DP-1')[0].occupied, false);
});

test('selects the largest non-pinned app per workspace on the requested output', () => {
    const withApps = {
        outputs: state.outputs,
        workspaces: [
            { ...state.workspaces[0], apps: [
                { appId: 'small.desktop', appClass: 'Small', width: 500, height: 400 },
                { appId: 'pinned.desktop', appClass: 'Pinned', pinned: true, width: 2000, height: 1000 },
                { appId: 'large.desktop', appClass: 'Large', width: 1200, height: 800 },
            ] },
            { ...state.workspaces[1], apps: [{ appId: 'other.desktop', appClass: 'Other' }] },
        ],
    };
    assert.deepEqual(representativeWorkspaceApps(withApps, 'DP-1'), [
        { workspaceId: '1', appId: 'large.desktop', appClass: 'Large' },
    ]);
});

test('matches native desktop entries by app ID, class and name initials in priority order', () => {
    const entries = [
        { id: 'Browser.desktop', startupClass: 'Browser', name: 'Web Browser', icon: 'web', command: ['/usr/bin/browser'] },
        { id: 'org.example.Editor.desktop', startupClass: 'Editor', name: 'Text Editor', icon: 'editor', command: ['/usr/bin/editor'] },
        { id: 'hidden.desktop', name: 'Hidden App', noDisplay: true },
    ];
    assert.equal(matchWorkspaceDesktopEntry({ appId: 'org.example.editor', appClass: 'Browser' }, entries).icon, 'editor');
    assert.equal(matchWorkspaceDesktopEntry({ appId: '', appClass: 'Browser' }, entries).icon, 'web');
    assert.equal(matchWorkspaceDesktopEntry({ appId: '', appClass: 'Firefox' }, [
        { id: 'org.mozilla.firefox.desktop', startupClass: 'Firefox', name: 'Firefox Web Browser', icon: 'firefox' },
    ]).icon, 'firefox');
    assert.equal(matchWorkspaceDesktopEntry({ appId: '', appClass: 'TB' }, [
        { id: 'unrelated.desktop', name: 'Text Browser', icon: 'tb' },
    ]).icon, 'tb');
    assert.equal(matchWorkspaceDesktopEntry({ appId: 'hidden', appClass: '' }, entries), null);
});

test('window class with several desktop entries keeps every candidate, best first', () => {
    const wine = { id: 'wine-Programs-Affinity', name: 'Affinity', icon: '14A8_Affinity.0', startupClass: 'affinity.exe' };
    const own = { id: 'affinity.exe', name: 'Affinity Suite', icon: '/icons/Affinity.svg', startupClass: 'affinity.exe' };
    const app = { appId: 'affinity.exe', appClass: 'affinity.exe' };
    assert.deepEqual(matchWorkspaceDesktopEntries(app, [wine, own]).map((entry) => entry.id),
        ['affinity.exe', 'wine-Programs-Affinity']);
    assert.deepEqual(matchWorkspaceDesktopEntries(app, [wine]).map((entry) => entry.id), ['wine-Programs-Affinity']);
    assert.equal(matchWorkspaceDesktopEntry(app, []), null);
});

test('the focused output is read from a ready desktop only', () => {
    const outputs = [{ id: '0', name: 'DP-1' }, { id: '1', name: 'HDMI-A-1' }];
    assert.equal(focusedOutput({ kind: 'ready', value: { outputs, focusedOutputId: '1' } }), outputs[1]);
    assert.equal(focusedOutput({ kind: 'ready', value: { outputs, focusedOutputId: '7' } }), null);
    assert.equal(focusedOutput({ kind: 'ready', value: { outputs: [], focusedOutputId: '' } }), null);
    assert.equal(focusedOutput({ kind: 'loading' }), null);
    assert.equal(focusedOutput(null), null);
});

test('focused surfaces select the first screen matching the output name, never an unrelated fallback', () => {
    const display = { name: 'HDMI-A-1', width: 1920 };
    const duplicate = { name: display.name, width: 1080 };
    const other = { name: 'DP-1' };
    const ready = { kind: 'ready', value: { ...state, focusedOutputId: '1' } };
    assert.equal(focusedScreen(ready, [other, display, duplicate]), display);
    assert.equal(focusedScreen(ready, [other, duplicate, display]), duplicate);
    assert.equal(focusedScreen(ready, [other]), null, 'the focused output disappeared from the screen list');
    assert.equal(focusedScreen(ready, []), null);
    assert.equal(focusedScreen({ kind: 'loading' }, [other]), null);
    assert.equal(focusedScreen(undefined, [other]), null);
    assert.equal(focusedScreen({ kind: 'ready', value: { ...state, focusedOutputId: 'missing' } }, [other]), null);
});

test('the bar names the focused window, or the desktop when the visible workspace is empty', async () => {
    const { activeTitleState } = await import('../../quickshell/logic/workspaces.mjs');
    const base = {
        focusedOutputId: '0', activeTitle: 'notes.md', activeClass: 'kitty',
        outputs: [
            { id: '0', name: 'DP-1', activeWorkspaceId: '1' },
            { id: '1', name: 'HDMI-A-1', activeWorkspaceId: '2' },
        ],
        workspaces: [
            { id: '1', name: '1', monitor: 'DP-1', occupied: true },
            { id: '2', name: '2', monitor: 'HDMI-A-1', occupied: false },
        ],
    };
    assert.deepEqual(activeTitleState(base, 'DP-1'), { kind: 'window', title: 'notes.md', appClass: 'kitty' });
    assert.equal(activeTitleState(base, 'HDMI-A-1'), null, 'an unfocused output shows nothing');
    const empty = { ...base, workspaces: [{ id: '1', name: '1', monitor: 'DP-1', occupied: false }] };
    assert.deepEqual(activeTitleState(empty, '0'), { kind: 'desktop' }, 'a stale title loses to an empty workspace');
    const notCreated = { ...base, outputs: [{ id: '0', name: 'DP-1', activeWorkspaceId: '6' }] };
    assert.deepEqual(activeTitleState(notCreated, '0'), { kind: 'desktop' });
    const unknownOccupancy = { ...base, workspaces: [{ id: '1', name: '1', monitor: 'DP-1' }] };
    assert.equal(activeTitleState(unknownOccupancy, '0').kind, 'window');
    assert.equal(activeTitleState({ ...base, activeTitle: '' }, '0'), null);
    assert.equal(activeTitleState(null, '0'), null);
});
