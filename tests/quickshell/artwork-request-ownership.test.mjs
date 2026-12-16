import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
import * as ArtworkLogic from '../../quickshell/logic/artwork.mjs';

const source = readFileSync(new URL('../../quickshell/services/Artwork.qml', import.meta.url), 'utf8');
const handlers = [...source.matchAll(/^    function \w+\([^\n]*\) \{.*?^    \}/gms)]
    .map(match => match[0]).join('\n');

const coverA = 'https://example.invalid/a.png';
const coverB = 'https://example.invalid/b.png';
const local = 'file:///fixture/cover.png';
const embedded = 'data:image/png;base64,Y292ZXI=';
const prepared = { ok: true, path: '/fixture/cover.part' };
const published = { ok: true, path: '/fixture/cover.img', url: 'file:///fixture/cover.img' };

function fixture() {
    const jobs = [], transfers = [];
    const makeProcess = properties => ({ ...properties, payload: properties.payload,
        running: false, terminated: false, destroyed: false,
        signal(code) { assert.equal(code, 9); this.terminated = true; },
        destroy() { this.destroyed = true; },
        finished: { connect(fn) { this.emit = fn; } }
    });
    const env = vm.createContext({ serial: 100, states: {}, requests: {}, cache: {},
        preview: false, safeMode: false, ArtworkLogic });
    env.root = env;
    env.helperComponent = { createObject(_, properties) {
        const job = makeProcess(properties);
        jobs.push(job);
        return job;
    } };
    env.downloadComponent = { createObject(_, properties) {
        const transfer = makeProcess(properties);
        transfers.push(transfer);
        return transfer;
    } };
    vm.runInContext(handlers, env, { timeout: 1_000 });
    const operation = name => jobs.filter(job => job.payload.operation === name);
    const removed = () => operation('artwork-remove').map(job => job.payload.requestId);
    const ask = (urls, key = 'track') => env.request('album', urls, key);
    const state = () => env.stateFor('album');
    return { env, jobs, transfers, operation, removed, ask, state };
}

test('prepare/copy/decode failures do not remove an ID already reserved elsewhere', () => {
    for (const url of [coverA, local, embedded]) {
        const f = fixture();
        f.ask([url, coverB]);
        f.jobs[0].finished.emit({ ok: false, reason: 'io' });
        assert.deepEqual(f.removed(), []);
        assert.equal(f.jobs.length, 2);
        assert.equal(f.jobs[1].payload.operation, 'artwork-prepare');
        assert.notEqual(f.jobs[0].payload.requestId, f.jobs[1].payload.requestId);
        assert.equal(f.state().candidateIndex, 0, 'the loading state remains until there is a result');
        f.jobs[1].finished.emit(prepared);
        f.transfers[0].finished.emit(0, 0, 200);
        f.operation('artwork-commit')[0].finished.emit(published);
        assert.equal(f.state().source, published.url);
    }
});

test('cancelling a pending reservation ignores failure and cleans a late success once', () => {
    for (const reply of [{ ok: false, reason: 'io' }, { ok: true }, prepared]) {
        const f = fixture();
        f.ask([coverA], 'old');
        const first = f.jobs[0];
        f.ask([coverB], 'new');
        assert.deepEqual(f.removed(), []);
        assert.equal(first.destroyed, false);
        const second = f.operation('artwork-prepare')[1];
        second.finished.emit(prepared);
        f.transfers[0].finished.emit(0, 0, 200);
        f.operation('artwork-commit')[0].finished.emit(published);
        first.finished.emit(reply);
        assert.deepEqual(f.removed(), reply.path ? [first.payload.requestId] : []);
        assert.equal(f.state().source, published.url);
    }
});

test('cancelling a confirmed download cleans once even when curl reports afterwards', () => {
    const f = fixture();
    f.ask([coverA]);
    f.jobs[0].finished.emit(prepared);
    const transfer = f.transfers[0];
    f.env.cancel('album');
    assert.equal(transfer.terminated, true);
    assert.equal(transfer.destroyed, true);
    transfer.finished.emit(0, 0, 200);
    assert.deepEqual(f.removed(), [f.jobs[0].payload.requestId]);
    assert.equal(f.operation('artwork-commit').length, 0);
});

test('cancelling during publication waits for its reply, then cleans the stale ID once', () => {
    for (const reply of [published, { ok: false, reason: 'io' }]) {
        const f = fixture();
        f.ask([local], 'old');
        f.jobs[0].finished.emit(prepared);
        const commit = f.operation('artwork-commit')[0];
        f.ask([coverB], 'new');
        assert.deepEqual(f.removed(), []);
        commit.finished.emit(reply);
        assert.deepEqual(f.removed(), [commit.payload.requestId]);
        assert.equal(f.state().kind, 'loading');
        assert.equal(f.state().candidateIndex, 0);
    }
});

test('current download and publication failures clean the acknowledged reservation before fallback', () => {
    for (const failDownload of [true, false]) {
        const f = fixture();
        f.ask([coverA, coverB]);
        f.jobs[0].finished.emit(prepared);
        f.transfers[0].finished.emit(failDownload ? 1 : 0, 0, failDownload ? 403 : 200);
        if (!failDownload) f.operation('artwork-commit')[0].finished.emit({ ok: false, reason: 'io' });
        assert.deepEqual(f.removed(), [f.jobs[0].payload.requestId]);
        assert.equal(f.operation('artwork-prepare').length, 2);
    }
});

test('rejecting an old decoded cover does not remove the newer cache entry for the same URL', () => {
    const f = fixture();
    f.env.states = { album: { kind: 'ready', source: 'file:///fixture/old.img', requestUrl: coverA } };
    f.env.cache = { [coverA]: { requestId: 9300, url: published.url } };
    f.env.reject('album', 'file:///fixture/old.img');
    assert.deepEqual(f.removed(), []);
    assert.equal(f.env.cache[coverA].url, published.url);
});
