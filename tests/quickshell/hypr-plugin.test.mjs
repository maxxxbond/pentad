import test from 'node:test';
import assert from 'node:assert/strict';
import { canRetry, fromReply, idle, isError, statusText, working, dependencyPlanFromReply, dependencyText, emptyDependencyPlan } from '../../quickshell/logic/hypr-plugin.mjs';

test('a successful reply maps to on or off', () => {
  assert.deepEqual(fromReply({ ok: true, state: 'on' }), { phase: 'on', reason: '', detail: '' });
  assert.equal(fromReply({ ok: true, state: 'off' }).phase, 'off');
});

test('a failed or broken reply keeps its reason and detail', () => {
  assert.deepEqual(fromReply({ ok: false, reason: 'no-cmake', detail: '' }), { phase: 'failed', reason: 'no-cmake', detail: '' });
  assert.deepEqual(fromReply(null), { phase: 'failed', reason: 'io', detail: '' });
  assert.equal(fromReply({ ok: false, reason: 'build-failed', detail: 'error: x' }).detail, 'error: x');
});

test('every phase has a line, unknown reasons fall back', () => {
  assert.equal(statusText(idle()), '');
  assert.match(statusText(working()), /Building/);
  assert.match(statusText({ phase: 'on' }), /Running/);
  assert.match(statusText({ phase: 'failed', reason: 'crashed' }), /stopped soon after/);
  assert.match(statusText({ phase: 'failed', reason: 'weird' }), /went wrong/);
});

test('retry is offered for fixable failures and crashes only', () => {
  assert.equal(canRetry({ phase: 'failed', reason: 'crashed' }), true);
  assert.equal(canRetry({ phase: 'failed', reason: 'no-hyprland' }), false);
  assert.equal(canRetry({ phase: 'on' }), false);
  assert.equal(isError({ phase: 'failed', reason: 'no-cmake' }), true);
});

test('the dependency plan exposes only the fixed verified install set', () => {
  const valid = { packages: ['cmake', 'pkgconf'], canInstall: true, reason: 'missing-tools' };
  assert.deepEqual(dependencyPlanFromReply({ dependencyPlan: valid }), valid);
  for (const packages of [[], ['hyprland'], ['gcc', 'gcc'], ['make', '--config']]) {
    assert.equal(dependencyPlanFromReply({ dependencyPlan: { ...valid, packages } }).canInstall, false);
  }
  assert.deepEqual(dependencyPlanFromReply(null), emptyDependencyPlan());
  assert.equal(dependencyPlanFromReply({ dependencyPlan: { ...valid, reason: 'headers-mismatch' } }).canInstall, false);
  assert.match(dependencyText({ reason: 'headers-mismatch' }), /manually/);
});

test('install denial, failure, and timeout do not claim readiness', () => {
  for (const reason of ['install-denied', 'install-failed', 'install-timeout']) {
    const status = fromReply({ ok: false, reason });
    assert.equal(status.phase, 'failed');
    assert.equal(canRetry(status), true);
    assert.notEqual(statusText(status), statusText({ phase: 'failed', reason: 'unknown' }));
  }
});

// Exercise the exact QML service function with an injected asynchronous request. This is a
// state/intent test independent of Quickshell's native process and the real host package manager.
import { readFileSync } from 'node:fs';
import { runInNewContext } from 'node:vm';
import * as Rules from '../../quickshell/logic/hypr-plugin.mjs';

const qml = readFileSync(new URL('../../quickshell/services/DragMotion.qml', import.meta.url), 'utf8');
const resolverSource = qml.slice(qml.indexOf('    function resolveDependencies()'),
  qml.indexOf('\n    onWantedChanged:'));
const installPlan = { packages: ['cmake'], canInstall: true, reason: 'missing-tools' };
const readyPlan = { packages: [], canInstall: false, reason: 'ready' };

function resolutionService(overrides = {}) {
  const calls = [];
  let reply;
  const root = {
    active: true,
    pluginName: "drag-ring",
    wanted: true,
    busy: false,
    resolving: false,
    dependencyPlan: installPlan,
    status: fromReply({ ok: false, reason: 'no-cmake' }),
    apply(force) { calls.push(['apply', force, this.wanted]); },
    request(payload, _timeout, done) { calls.push([payload.operation, Object.keys(payload).sort().join(','), payload.plugin]); reply = done; },
    ...overrides,
  };
  root.resolveDependencies = runInNewContext('(' + resolverSource + ')', { root, Rules });
  return { root, calls, complete: (result) => reply(result) };
}

test('dependency install is explicit, deduplicated and retries without crash-guard override', () => {
  const { root, calls, complete } = resolutionService();
  assert.equal(calls.length, 0);
  root.resolveDependencies();
  assert.equal(root.busy, true);
  assert.equal(root.resolving, true);
  root.resolveDependencies();
  assert.deepEqual(calls, [['resolve-dependencies', 'operation,plugin', 'drag-ring']]);
  complete({ ok: true, dependencyPlan: readyPlan });
  assert.equal(root.resolving, false);
  assert.equal(root.busy, false);
  assert.deepEqual(calls, [['resolve-dependencies', 'operation,plugin', 'drag-ring'], ['apply', false, true]]);
});

test('disabled or inactive state cannot cause auto-enable on a late installation reply', () => {
  let service = resolutionService();
  service.root.resolveDependencies();
  service.root.wanted = false;
  service.complete({ ok: true, dependencyPlan: readyPlan });
  assert.deepEqual(service.calls.at(-1), ['apply', false, false]);
  service = resolutionService();
  service.root.resolveDependencies();
  service.root.active = false;
  service.complete({ ok: true, dependencyPlan: readyPlan });
  assert.equal(service.calls.length, 1);
  assert.equal(service.root.status.phase, 'off');
});

test('installation failure never auto-enables; malformed timeout preserves the explicit repair', () => {
  for (const reason of ['install-denied', 'install-failed', 'timeout']) {
    const { root, calls, complete } = resolutionService();
    root.resolveDependencies();
    complete({ ok: false, reason });
    assert.equal(calls.length, 1);
    assert.equal(root.status.reason, reason);
    assert.equal(root.dependencyPlan.canInstall, true);
  }
  for (const overrides of [{ active: false }, { wanted: false }, { busy: true },
    { dependencyPlan: { packages: ['cmake'], canInstall: false, reason: 'no-pacman' } }]) {
    const { root, calls } = resolutionService(overrides);
    root.resolveDependencies();
    assert.equal(calls.length, 0);
  }
});
