import test from 'node:test';
import assert from 'node:assert/strict';
import { parseCheck, counts, hasAttention, indicatorTone, visiblePackages, versionLabel, sampleState, keepsChecking }
  from '../../quickshell/logic/updates.mjs';

test('a system without checkupdates is unavailable and shows nothing', () => {
  const state = parseCheck({ ok: false, reason: 'unavailable' }, null, 5);
  assert.equal(state.kind, 'unavailable');
  assert.equal(hasAttention(state), false);
  assert.equal(parseCheck(null, null, 5).reason, 'io');
});

test('a failed check keeps the last good reading and remembers the error', () => {
  const good = sampleState(10);
  const failed = parseCheck({ ok: false, reason: 'failed' }, good, 20);
  assert.equal(failed.kind, 'ready');
  assert.equal(failed.error, 'failed');
  assert.equal(failed.packages.length, good.packages.length);
  assert.equal(parseCheck({ ok: false, reason: 'unavailable' }, good, 20).kind, 'unavailable');
});

test('packages and news are cleaned; news outside archlinux.org is dropped', () => {
  const state = parseCheck({ ok: true, upgrader: 'evil', packages: [{ name: 'a', from: '1', to: '2', source: 'aur' },
    { name: '' }, null, { name: 'b', source: 'snap' }],
  news: [{ title: 'x', link: 'https://example.com/', date: '2026-01-01' },
    { title: 'old', link: 'https://archlinux.org/news/old/', date: '2026-01-01T00:00:00Z' },
    { title: 'new', link: 'https://archlinux.org/news/new/', date: '2026-02-01T00:00:00Z' }] }, null, 7);
  assert.deepEqual(state.packages, [{ name: 'a', from: '1', to: '2', source: 'aur' }, { name: 'b', from: '', to: '', source: 'repo' }]);
  assert.deepEqual(state.news.map(item => item.title), ['new', 'old']);
  assert.equal(state.upgrader, 'pacman');
  assert.equal(state.checkedAt, 7);
});

test('counts per source, attention and tone', () => {
  const state = sampleState(0);
  assert.deepEqual(counts(state), { total: 5, repo: 3, aur: 1, flatpak: 1, news: 1 });
  assert.equal(indicatorTone(state), 'warning');
  const quiet = parseCheck({ ok: true, packages: [{ name: 'a', from: '1', to: '2' }], news: [] }, null, 0);
  assert.equal(indicatorTone(quiet), 'accent');
  const none = parseCheck({ ok: true, packages: [], news: [] }, null, 0);
  assert.equal(hasAttention(none), false);
  assert.equal(indicatorTone(none), 'muted');
});

test('the popup lists repo packages first and counts the rest', () => {
  const state = parseCheck({ ok: true, packages: [{ name: 'f', source: 'flatpak' }, { name: 'r1' }, { name: 'a', source: 'aur' }, { name: 'r2' }] }, null, 0);
  const view = visiblePackages(state, 3);
  assert.deepEqual(view.items.map(item => item.name), ['r1', 'r2', 'a']);
  assert.equal(view.more, 1);
  assert.deepEqual(visiblePackages(null), { items: [], more: 0 });
});

test('version label shows the change when both ends are known', () => {
  assert.equal(versionLabel({ from: '1', to: '2' }), '1 → 2');
  assert.equal(versionLabel({ from: '', to: '3.2' }), '3.2');
  assert.equal(versionLabel(null), '');
});

test('a failed first check is tried again; only a system without checkupdates stops the checks', () => {
  const starting = { kind: 'unavailable', reason: 'starting', packages: [], news: [], checkedAt: 0, upgrader: 'pacman', error: '' };
  assert.equal(keepsChecking(starting), true);
  for (const reason of ['failed', 'timeout', 'io'])
    assert.equal(keepsChecking(parseCheck({ ok: false, reason }, starting, 5)), true, reason);
  assert.equal(keepsChecking(parseCheck({ ok: false, reason: 'unavailable' }, starting, 5)), false);
  assert.equal(keepsChecking(parseCheck({ ok: true, packages: [] }, starting, 5)), true);
});
