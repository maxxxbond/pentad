import test from 'node:test';
import assert from 'node:assert/strict';
import { rows } from '../../quickshell/logic/compositor-sway.mjs';

const rect = { x: 0, y: 0, width: 800, height: 600 };
const leaf = (id, suffix = '') => ({ id, type: 'con', name: 'Window ' + String(id) + suffix, app_id: 'fixture', pid: 31,
    nodes: [], floating_nodes: [], focus: [], rect });
const space = (id, nodes, focus, floating_nodes = []) => ({ id, type: 'workspace', name: String(id), num: id,
    nodes, floating_nodes, focus, rect });
const output = (id, name, nodes) => ({ id, type: 'output', name, nodes, floating_nodes: [], focus: nodes.map(n => n.id),
    current_workspace: nodes[0]?.name, rect, focused: id === 2 });
const root = nodes => ({ id: 1, type: 'root', nodes, focus: nodes.map(n => n.id), floating_nodes: [] });
const children = node => (Array.isArray(node.nodes) ? node.nodes : []).concat(Array.isArray(node.floating_nodes) ? node.floating_nodes : [])
    .filter(n => n !== null && typeof n === 'object' && !Array.isArray(n));

// Oracle for the pre-existing stable focus walk. Include scratchpad windows in
// ranks even though they are not published, and traverse all nested containers.
function referenceRanks(tree) {
    const ranks = new Map();
    let next = 0;
    (function visit(node) {
        const list = children(node);
        if ((node.type === 'con' || node.type === 'floating_con') && !list.length &&
            (typeof node.pid === 'number' || node.app_id || (node.window_properties && typeof node.window_properties === 'object' && !Array.isArray(node.window_properties))))
            ranks.set(node.id, next++);
        const order = Array.isArray(node.focus) ? node.focus : [];
        const priority = child => {
            const found = order.indexOf(child.id);
            return found < 0 ? order.length : found;
        };
        list.sort((a, b) => priority(a) - priority(b)).forEach(visit);
    })(tree);
    return ranks;
}
function assertRanks(tree) {
    const result = rows(tree), expected = referenceRanks(tree);
    for (const window of result.windows)
        assert.equal(window.focusOrder, -expected.get(window.id), window.title);
    return result;
}

test('wide Sway focus order retains published tree order and stable unlisted windows', () => {
    const windows = Array.from({ length: 160 }, (_, i) => leaf(1000 + i));
    const order = windows.slice(0, 130).reverse().map(w => w.id);
    const tree = root([output(2, 'DP-1', [space(4, windows, order)])]);
    const result = assertRanks(tree);
    assert.deepEqual(result.windows.map(w => w.id), windows.map(w => w.id));
    assert.deepEqual(result.windows.slice(0, 130).map(w => w.focusOrder), Array.from({ length: 130 }, (_, i) => -(129 - i)));
    assert.deepEqual(result.windows.slice(130).map(w => w.focusOrder), Array.from({ length: 30 }, (_, i) => -(130 + i)));
    assert.deepEqual(rows(JSON.stringify(tree)), result);
    tree.nodes[0].nodes[0].focus = [99999, windows.at(-1).id, ...windows.slice().reverse().map(w => w.id)];
    const complete = assertRanks(tree);
    assert.deepEqual(complete.windows.map(w => w.focusOrder), Array.from({ length: 160 }, (_, i) => -(159 - i)));
    assert.deepEqual(rows(JSON.stringify(tree)), complete);
});

test('wide Sway focus order handles duplicate child IDs, repeated and unknown focus entries', () => {
    const windows = Array.from({ length: 150 }, (_, i) => leaf(1000 + i));
    windows.splice(5, 0, leaf(1009, ' duplicate'));
    const order = [1009, 1009, 99999, ...windows.slice(20).map(w => w.id)];
    const tree = root([output(2, 'DP-1', [space(4, windows, order)])]);
    const result = assertRanks(tree);
    const duplicate = result.windows.filter(w => w.id === 1009);
    assert.equal(duplicate.length, 2);
    assert.ok(duplicate.every(w => w.focusOrder === -1), 'the second traversal of the duplicate ID wins as before');
    assert.deepEqual(result.windows.map(w => w.title), windows.map(w => w.name));
    assert.deepEqual(rows(JSON.stringify(tree)), result);
});

test('wide Sway focus order keeps nested floating, scratchpad and multi-output ranks', () => {
    const windows = Array.from({ length: 140 }, (_, i) => leaf(1000 + i));
    const nested = { id: 88, type: 'con', nodes: [leaf(301), leaf(302)], focus: [302, 301], floating_nodes: [] };
    const floater = { id: 89, type: 'floating_con', nodes: [leaf(303)], focus: [303], floating_nodes: [] };
    const scratch = output(5, '__i3', [space(6, [leaf(9999)], [9999])]);
    const main = output(2, 'DP-1', [space(4, [...windows, nested], [89, 88, ...windows.map(w => w.id).reverse()], [floater])]);
    const second = output(7, 'DP-2', [space(9, [leaf(400)], [400])]);
    const tree = root([scratch, main, second]), result = assertRanks(tree);
    assert.deepEqual(result.outputs.map(o => o.name), ['DP-1', 'DP-2']);
    assert.equal(result.windows.some(w => w.id === 9999), false);
    assert.equal(result.windows.find(w => w.id === 303).floating, true);
    assert.equal(result.windows.find(w => w.id === 303).focusOrder, -1, 'scratchpad precedes the floating group');
    assert.equal(result.windows.find(w => w.id === 302).focusOrder, -2);
    assert.equal(result.windows.find(w => w.id === 301).focusOrder, -3);
    assert.equal(result.windows.at(-1).id, 400);
});

test('Sway focus ordering matches the stable oracle across thresholds and malformed arrays', () => {
    let seed = 0x12345678;
    function next(max) { seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0; return seed % max; }
    for (let sample = 0; sample < 100; sample++) {
        const count = [0, 1, 25, 127, 128, 129, 250][sample % 7];
        const nodes = Array.from({ length: count }, (_, i) => leaf(1000 + i));
        const ids = nodes.map(w => w.id);
        for (let i = ids.length - 1; i > 0; i--) {
            const j = next(i + 1);
            [ids[i], ids[j]] = [ids[j], ids[i]];
        }
        // Include sparse arrays and unusual direct-object IDs; JSON IPC itself
        // cannot carry undefined or NaN. indexOf must still govern their rank.
        if (sample % 3 === 0 && count > 4) {
            nodes[0].id = undefined;
            nodes[1].id = NaN;
            nodes[2].id = null;
            ids[0] = NaN;
            ids[1] = undefined;
            delete ids[2];
            ids[3] = null;
        }
        const order = sample % 5 === 0 ? null : ids.concat([99999, ids[0], ids[0]]);
        if (sample % 2 === 0) nodes.push(null, [], 'not a node');
        assertRanks(root([output(2, 'DP-1', [space(4, nodes, order)])]));
    }
});
