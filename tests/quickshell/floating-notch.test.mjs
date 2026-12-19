import test from 'node:test';
import assert from 'node:assert/strict';
import { floatingNotchFrame } from '../../quickshell/logic/floating-notch.mjs';

const rest = { width: 488, shown: 276, rise: 34, wipe: 34, pad: 4, capsule: 36, gap: 8,
    radius: 20, sourceX: -4, sourceWidth: 496, rowX: 0, rowWidth: 488, tabX: 0, tabWidth: 190 };

test('floor and live tab are single continuous paths through the 40 px strip seam', () => {
    const f = floatingNotchFrame(rest);
    assert.deepEqual([f.width, f.height, f.outerHeight, f.innerHeight, f.innerTop], [496, 318, 318, 310, 44]);
    assert.match(f.outer, /^M 0 18 C /);
    assert.match(f.inner, /^M 0 14 C /);
    for (const path of [f.outer, f.inner]) {
        assert.equal(path.match(/M /g).length, 1);
        assert.equal(path.match(/Z/g).length, 1);
    }
    const right = floatingNotchFrame({ ...rest, tabX: 360, tabWidth: 128 });
    assert.equal(right.outer, f.outer);
    assert.notEqual(right.inner, f.inner);
});

test('head is clipped at the actual expanding source instead of its final row width', () => {
    const f = floatingNotchFrame({ ...rest, sourceX: 102.5, sourceWidth: 182.25, shown: 56 });
    assert.match(f.outer, /^M 106.5 18 C /);
    assert.match(f.inner, /^M 106.5 14 C /);
    const beyond = floatingNotchFrame({ ...rest, sourceX: 280, sourceWidth: 50, tabX: 0, tabWidth: 100 });
    assert.equal(beyond.inner, '');
    assert.notEqual(beyond.outer, '');
});

test('open and close use the same geometry, including the first few lines of the head and card', () => {
    const samples = [[0, 0], [3.25, 0], [31, 0], [34, 0], [34, .25], [34, 4], [34, 67], [34, 276]];
    const render = ([wipe, shown]) => floatingNotchFrame({ ...rest, wipe, shown });
    const frames = samples.map(render);
    assert.deepEqual([...samples].reverse().map(render), [...frames].reverse());
    frames.forEach((f, i) => {
        assert.ok(f.outer && f.inner && !f.outer.includes('NaN'));
        assert.ok(f.outerHeight >= f.height);
        if (i) assert.ok(f.height > frames[i - 1].height);
    });
    assert.equal(frames[0].height, rest.pad);
    assert.equal(frames[3].height, rest.rise + rest.pad);
});

test('fractional narrow edge sources are clamped to their own card; invalid or missing inputs draw nothing', () => {
    for (const source of [{sourceX:-35.5, sourceWidth:40}, {sourceX:480, sourceWidth:118}, {sourceX:-120, sourceWidth:2000}]) {
        const f = floatingNotchFrame({...rest, ...source});
        assert.ok(f.outer.length && !/NaN|Infinity/.test(f.outer));
    }
    for (const change of [{sourceX: NaN}, {sourceWidth:0}, {width:0}, {pad:20}, {shown:-1}])
        assert.equal(floatingNotchFrame({...rest, ...change}).outer, '');
});
