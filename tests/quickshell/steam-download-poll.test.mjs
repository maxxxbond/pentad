import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, readdirSync } from 'node:fs';
import { createSteamDownloadPoll } from '../../quickshell/logic/steam-download-poll.mjs';
import { parseDownloads, stayOnReason } from '../../quickshell/logic/game-care.mjs';
import { downloadActivity, downloadRate, parseDownloadProgress } from '../../quickshell/logic/game-hub.mjs';

const path = '/fixture/helpers';
function simulate(care, island, busy) {
  const p = createSteamDownloadPoll(), times = [], careAt = [], islandAt = [];
  p.demand(path, care, island, busy, 0);
  for (let at; (at = p.nextAt()) >= 0 && at <= 300000;) {
    assert.equal(p.tick(at, false), path);
    times.push(at);
    const delivery = p.finish(at);
    if (delivery.care) careAt.push(at);
    if (delivery.island) islandAt.push(at);
  }
  return { times, careAt, islandAt };
}

test('one reader for the island and game care, with independent projections over five minutes', () => {
  for (const [busy, count] of [[false, 11], [true, 76]]) {
    const both = simulate(true, true, busy), care = simulate(true, false, busy), island = simulate(false, true, busy);
    assert.deepEqual(both.careAt, care.times);
    assert.deepEqual(both.islandAt, island.times);
    assert.equal(both.times.length, count);      // includes immediate startup, through minute five
    assert.equal(care.times.length + island.times.length, count + 6);
    assert.deepEqual(both.careAt, [0, 60000, 120000, 180000, 240000, 300000]);
  }
  assert.deepEqual(simulate(false, false, false).times, []);
});

test('enabling the island separately and changing its cadence never resets the policy deadline', () => {
  const p = createSteamDownloadPoll();
  p.demand(path, true, false, false, 0);
  assert.equal(p.tick(0, false), path);
  assert.deepEqual(p.finish(4), { care: true, island: false });
  p.demand(path, true, true, false, 17000);
  assert.equal(p.nextAt(), 17000);
  p.tick(17000, false);
  assert.deepEqual(p.finish(17004), { care: false, island: true });
  p.demand(path, true, true, true, 17004);
  assert.equal(p.nextAt(), 21004);
  p.demand(path, true, false, false, 19000);
  assert.equal(p.nextAt(), 60000); // navigation to/from the hub cannot prolong a sleep hold
});

test('a slow island read cannot decide sleep; a fresh read follows without moving the next deadline', () => {
  const p = createSteamDownloadPoll();
  p.demand(path, true, true, true, 0);
  p.tick(0, false); p.finish(1);
  assert.equal(p.tick(56000, false), path);
  assert.equal(p.tick(60000, true), '');
  assert.deepEqual(p.finish(61000), { care: false, island: true });
  assert.equal(p.nextAt(), 61000);
  assert.equal(p.tick(61000, false), path);
  assert.deepEqual(p.finish(61001), { care: true, island: false });
  p.demand(path, true, false, false, 61002);
  assert.equal(p.nextAt(), 120000); // the slow helper did not shift game care's periodic sampling
});

test('a disabled and re-enabled consumer does not receive a result from the prior subscription', () => {
  const p = createSteamDownloadPoll();
  p.demand(path, true, true, true, 0);
  p.tick(0, false); p.finish(1);
  p.tick(64000, false);
  p.demand(path, true, false, false, 64001);
  p.demand(path, true, true, true, 64002);
  assert.equal(p.tick(64002, true), '');
  assert.deepEqual(p.finish(64004), { care: true, island: false }); // only island was disabled
  assert.equal(p.nextAt(), 64004);
  assert.equal(p.tick(64004, false), path);
  assert.deepEqual(p.finish(64005), { care: false, island: true });
});

test('suspending the source, discarding old exits and changing helper root cannot leak a sample', () => {
  const p = createSteamDownloadPoll();
  p.demand(path, true, true, false, 0);
  p.tick(0, false);
  p.demand('', true, true, false, 1); // preview, safe mode or unavailable helper
  assert.equal(p.nextAt(), -1);
  assert.equal(p.tick(30000, true), '');
  assert.deepEqual(p.finish(30001), { care: false, island: false });
  p.demand(path, true, false, false, 40000);
  p.tick(40000, false);
  p.demand('/new/helpers', true, true, false, 40001);
  assert.equal(p.tick(40001, true), '');
  assert.deepEqual(p.finish(40002), { care: false, island: false });
  assert.equal(p.tick(40002, false), '/new/helpers');
  assert.deepEqual(p.finish(40003), { care: true, island: true });
});

test('missed timers have no catch-up burst, and a process that never started does not wedge retries', () => {
  const p = createSteamDownloadPoll();
  p.demand(path, false, true, true, 0);
  assert.equal(p.tick(0, false), path);
  assert.equal(p.tick(20001, false), path);
  assert.equal(p.nextAt(), 24000);
  assert.deepEqual(p.finish(20010), { care: false, island: true });
  assert.equal(p.tick(20011, false), '');
});

test('the same output gives different, compatible projections; shader work is not a sleep hold', () => {
  const read = JSON.stringify({ steam: true, downloading: [{ appid: '7', title: 'Fixture', done: 10, total: 40 }] });
  assert.deepEqual(parseDownloads(read), { steam: true, downloading: [{ appid: '7', title: 'Fixture' }] });
  const a = downloadRate(null, parseDownloadProgress(read), 1000);
  const b = downloadRate(a, parseDownloadProgress(read.replace('"done":10', '"done":30')), 5000);
  assert.equal(b.rate, 5);
  for (const [text, showsActivity] of [['', false], ['bad JSON', false], ['{"steam":true,"shaders":[{"appid":"7"}]}', true]]) {
    assert.equal(stayOnReason({ downloading: parseDownloads(text).downloading.length }), '');
    assert.equal(!!downloadActivity(parseDownloadProgress(text)), showsActivity);
  }
});

test('no other service launches the Steam download helper independently', () => {
  const services = new URL('../../quickshell/services/', import.meta.url);
  const owners = readdirSync(services).filter(f => f.endsWith('.qml') &&
    /["'][^"'\n]*pentad_game_downloads\.py["']/.test(readFileSync(new URL(f, services), 'utf8')));
  assert.deepEqual(owners, ['SteamDownloads.qml']);
});
