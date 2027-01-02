import test from 'node:test';
import assert from 'node:assert/strict';
import { parseClients, parseMonitors, rows } from '../../quickshell/logic/compositor-mango.mjs';

const tag = (index, is_active = false, client_count = 0) => ({ index, is_active, client_count });
const monitor = (name, tags, active = true) => ({ name, tags, active, width: 1920, height: 1080, scale: 1 });
const client = (id, monitor, tags, extra = {}) => ({ id, monitor, tags, title: 'Fixture ' + id, appid: 'fixture', pid: 31, ...extra });
const key = (name, index) => 'mango:' + name + ':' + index;
const obj = value => value !== null && typeof value === 'object' && !Array.isArray(value);

// Small reference projection based on the original scanning rules, independent
// of the implementation's indexes. Keep order, duplicate workspaces and tags.
function reference(monitors, clients) {
    const spaces = [];
    for (const m of monitors) {
        const name = String(m.name || '');
        if (!name) continue;
        const tags = Array.isArray(m.tags) ? m.tags.filter(obj) : [];
        const shown = tags.find(t => t.is_active === true);
        for (const t of tags) {
            const index = Number(t.index);
            if (!Number.isInteger(index) || index < 1 || index > 9) continue;
            const occupied = Number(t.client_count) > 0 || clients.some(c => obj(c) &&
                String(c.monitor || '') === name && Array.isArray(c.tags) && c.tags.map(Number).includes(index));
            if (t === shown || occupied) spaces.push([key(name, index), t === shown, t === shown && m.active === true]);
        }
    }
    const windows = [];
    for (const c of clients) {
        const id = Number(c.id), name = String(c.monitor || '');
        const tags = Array.isArray(c.tags) ? c.tags.map(Number).filter(t => Number.isInteger(t) && t > 0) : [];
        if (!Number.isSafeInteger(id) || id < 0 || !tags.length) continue;
        const shown = tags.find(t => spaces.some(s => s[0] === key(name, t) && s[1]));
        const location = key(name, shown || tags[0]);
        if (spaces.some(s => s[0] === location)) windows.push([id, location]);
    }
    return { spaces, windows };
}

test('Mango occupancy, active tag preference and client result metadata remain exact', () => {
    const monitors = [monitor('DP-1', [tag(1), tag('2', true), tag(3), tag(4, false, 5), tag(5), tag(9), tag(10)]),
        monitor('DP-2', [tag(1, true), tag(2), tag(3)], false)];
    const clients = [
        client(10, 'DP-1', [5, '2'], { is_focused: true, is_floating: true, is_fullscreen: true, x: -40, width: 700 }),
        client('11', 'DP-1', [10, 5]), // invalid first tag, no active tag: do not silently select 5
        client(12, 'DP-1', [10, 2], { is_minimized: true }),
        client(-3, 'DP-1', [3]), // still occupies tag 3, but no window row
        client(13, 'DP-2', ['2', 2, 1], { is_scratchpad: true }),
        client(14, 'missing', [1]),
        client(15, 'DP-1', [0, -1, 1.5, 'bad']),
        client(16, 'DP-1', [9])
    ];
    const result = rows(monitors, clients, { 10: '42', 12: 43 });
    assert.deepEqual(result.workspaces.map(w => w.key), ['mango:DP-1:2', 'mango:DP-1:3', 'mango:DP-1:4',
        'mango:DP-1:5', 'mango:DP-1:9', 'mango:DP-2:1', 'mango:DP-2:2']);
    assert.deepEqual(result.windows.map(w => [w.id, w.workspace, w.focusOrder]), [
        [10, 'mango:DP-1:2', 42], [12, 'mango:DP-1:2', 43], [13, 'mango:DP-2:1', 0], [16, 'mango:DP-1:9', 0]
    ]);
    assert.deepEqual(result.windows[0], { id: 10, title: 'Fixture 10', appId: 'fixture', pid: 31, workspace: 'mango:DP-1:2',
        x: -40, y: 0, width: 700, height: 0, floating: true, fullscreen: true, focused: true, hidden: false, focusOrder: 42 });
    assert.equal(result.windows[1].hidden, true);
    assert.equal(result.windows[2].hidden, true);
    assert.equal(result.workspaces.find(w => w.key === 'mango:DP-2:1').focused, false);
});

test('Mango duplicate monitors and tags still select the first active tag in client order', () => {
    const monitors = [monitor('D:1', [tag(2, true), tag(2), tag(3)]), monitor('D:1', [tag(3, true), tag(2)], false)];
    const clients = [client(1, 'D:1', [3, 2]), client(2, 'D:1', [2, 3]), client(3, 'D:1', [3, 3])];
    const result = rows(monitors, clients, {});
    assert.deepEqual(result.workspaces.map(w => [w.key, w.active]), [
        ['mango:D:1:2', true], ['mango:D:1:2', false], ['mango:D:1:3', false],
        ['mango:D:1:3', true], ['mango:D:1:2', false]
    ]);
    assert.deepEqual(result.windows.map(w => w.workspace), ['mango:D:1:3', 'mango:D:1:2', 'mango:D:1:3']);
});

test('Mango parsed malformed entries are filtered and occupancy is rebuilt on every snapshot', () => {
    assert.equal(parseMonitors('malformed'), null);
    assert.equal(parseClients({ clients: false }), null);
    const monitors = parseMonitors(JSON.stringify({ monitors: [null, 42, monitor('DP-1', [tag(1, true), tag(2), tag(3, false, 1)])] }));
    const first = parseClients(JSON.stringify({ clients: [null, false, [], client(4, 'DP-1', [2]), { tags: ['bad'] }] }));
    assert.equal(monitors.length, 1);
    assert.equal(first.length, 2);
    assert.deepEqual(rows(monitors, first, {}).workspaces.map(w => w.name), ['1', '2', '3']);
    assert.deepEqual(rows(monitors, [], {}).workspaces.map(w => w.name), ['1', '3']);
    monitors[0].tags[0].is_active = false;
    monitors[0].tags[2].is_active = true;
    const updated = rows(monitors, [client(4, 'DP-1', [2, 3])], {});
    assert.equal(updated.windows[0].workspace, 'mango:DP-1:3');
    assert.deepEqual(rows(null, null, null), { outputs: [], workspaces: [], windows: [] });
});

test('Mango indexed rows agree with the scanning reference across mixed snapshots', () => {
    let seed = 0x721a4c;
    function next(max) { seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0; return seed % max; }
    for (let sample = 0; sample < 150; sample++) {
        const count = 1 + next(5);
        const monitors = Array.from({ length: count }, (_, i) => {
            const tags = Array.from({ length: 10 }, (_, j) => tag(j % 2 ? String(j + 1) : j + 1, next(7) === 0, next(5) === 0 ? 2 : 0));
            if (sample % 3 === 0) tags.push(tag(3, true));
            if (sample % 4 === 0) tags.push(null, false, []);
            return monitor(i === 0 && sample % 7 === 0 ? '' : 'DP-' + (i % 3), tags, i === 0);
        });
        const clients = Array.from({ length: next(180) }, (_, i) => client(i % 11 === 0 ? -1 : i,
            'DP-' + next(5), Array.from({ length: 1 + next(4) }, () => {
                const value = next(13);
                return next(3) === 0 ? String(value) : value;
            }), { is_minimized: i % 7 === 0, is_focused: i === 1 }));
        const parsed = JSON.parse(JSON.stringify({ monitors, clients }));
        const expected = reference(parsed.monitors, parsed.clients), result = rows(parsed.monitors, parsed.clients, {});
        assert.deepEqual(result.workspaces.map(w => [w.key, w.active, w.focused]), expected.spaces);
        assert.deepEqual(result.windows.map(w => [w.id, w.workspace]), expected.windows);
    }
});
