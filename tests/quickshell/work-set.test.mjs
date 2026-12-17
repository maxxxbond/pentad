import test from 'node:test';
import assert from 'node:assert/strict';
import { captureWorkSet, cleanWorkSet, planWorkSet, matchWorkSet } from '../../quickshell/logic/work-set.mjs';

const firefox = { id: 'firefox.desktop', exec: 'firefox', startupClass: 'firefox' };
const editor = { id: 'org.gnome.TextEditor.desktop', exec: 'gnome-text-editor', startupClass: 'org.gnome.TextEditor' };
const apps = [firefox, editor];
const window = (n, appClass, workspaceId, extra = {}) => ({ address: '0x' + n, instanceId: 'w' + n, appClass, workspaceId, ...extra });
const entries = [{ desktopId: firefox.id, workspace: '2' }, { desktopId: editor.id, workspace: '3' }];

test('capture stores one installed desktop identity per app and ignores special, pinned and unknown windows', () => {
    const clients = [window(1, 'firefox', 2), window(2, 'firefox', 4), window(3, 'org.gnome.TextEditor', 3),
        window(4, 'org.gnome.TextEditor', -99), window(5, 'other', 8, { pinned: true }), window(6, 'unidentified', 5)];
    assert.deepEqual(captureWorkSet(clients, apps), entries);
    assert.deepEqual(captureWorkSet([], apps), []);
    assert.deepEqual(captureWorkSet([window(7, 'firefox', 1)], [firefox, {...firefox, id: 'other.desktop'}]), []);
});

test('rejects invalid workspace or desktop IDs; does not launch a duplicate even if its window is hidden', () => {
    assert.deepEqual(cleanWorkSet([...entries, { desktopId: '--command.desktop', workspace: '1' },
        { desktopId: 'x.desktop', workspace: 'special:foo' }, { desktopId: 'y.desktop', workspace: '2147483648' }]), entries);
    const plan = planWorkSet(entries, [window(1, 'firefox', 5)], apps);
    assert.deepEqual(plan.focus, { address: '0x1', instanceId: 'w1' });
    assert.deepEqual(plan.launch.map(row => row.workspace), ['3']);
    assert.equal(planWorkSet(entries, [window(1, 'firefox', 5, { hidden: true })], apps).launch.length, 1);
    assert.deepEqual(planWorkSet(entries, [], [firefox]).missing, [editor.id]);
});

test('only a new unique match moves to its saved workspace; expires or avoids ambiguous windows', () => {
    const pending = [{ app: editor, workspace: '3', until: 100 }];
    const clients = [window(1, 'firefox', 2), window(2, 'org.gnome.TextEditor', 1), window(3, 'unrelated', 5)];
    assert.deepEqual(matchWorkSet(pending, clients, apps, ['w1'], 50).moves, [
        { ref: { address: '0x2', instanceId: 'w2' }, workspace: '3' },
    ]);
    assert.deepEqual(matchWorkSet(pending, clients, apps, ['w1', 'w2'], 50).moves, []);
    assert.equal(matchWorkSet(pending, [...clients, window(4, 'org.gnome.TextEditor', 1)], apps, ['w1'], 50).keep.length, 1);
    assert.deepEqual(matchWorkSet(pending, clients, apps, ['w1'], 100).keep, []);
});
