import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { test } from 'node:test';
import vm from 'node:vm';

const source = readFileSync(new URL('../../quickshell/services/NetworkLinks.qml', import.meta.url), 'utf8');
const refresh = source.match(/^    function refresh\(.*?^    }/ms)[0];

function fixture() {
  const calls = [];
  const root = vm.createContext({
    busy: false, writable: true, failedService: '',
    request(helper, payload, done) { calls.push({ helper, payload, done }); },
  });
  root.root = root;
  vm.runInContext(refresh, root);
  return { root, calls };
}

test('link actions keep their target and ignore a second click while pending', () => {
  const { root, calls } = fixture();
  root.refresh('exit', '192.0.2.1');
  root.refresh('down');
  assert.equal(calls.length, 1);
  assert.equal(calls[0].payload.target, '192.0.2.1');
  calls[0].done({ tail: { ok: true }, sync: { ok: false } });
  assert.equal(root.failedService, '');
  root.refresh('exit', '');
  assert.equal(calls[1].payload.target, '');
  calls[1].done({ tail: { ok: false } });
  assert.equal(root.failedService, 'tail');
});

test('a failed folder action stays on Syncthing until that service recovers', () => {
  const { root, calls } = fixture();
  root.refresh('pause', 'photos');
  calls[0].done({ sync: { ok: false }, tail: { ok: true } });
  assert.equal(root.failedService, 'sync');
  root.refresh();
  calls[1].done({ sync: { ok: false }, tail: { ok: true } });
  assert.equal(root.failedService, 'sync');
  root.refresh();
  calls[2].done({ sync: { ok: true }, tail: { ok: false } });
  assert.equal(root.failedService, '');
  assert.equal(root.busy, false);
});

import { tailFailure, tailMessage, knownLogin, recovery, recoveryLabel } from '../../quickshell/logic/network-links.mjs';

test('permission failure keeps the status and survives a successful read-only poll', () => {
  const { root, calls } = fixture();
  root.refresh('down');
  const running = { ok: true, state: 'Running', peers: [{ ip: '100.64.0.2' }], canGrant: true };
  calls[0].done({tail: {...running, actionError: 'needs-operator'}, sync: {ok: true}});
  assert.equal(root.status.tail.peers.length, 1);
  assert.equal(root.failures.tail, 'needs-operator');
  root.refresh();
  calls[1].done({tail: running, sync: {ok: true}});
  assert.equal(root.failures.tail, 'needs-operator');
  assert.equal(recovery(root.status.tail, root.failures.tail), 'grant-operator');
  root.refresh('grant-operator');
  calls[2].done({tail: running, sync: {ok: true}});
  assert.equal(root.failures.tail, '');
  assert.equal(root.failedService, '');
});

test('daemon recovery and authentication disclose only appropriate explicit actions', () => {
  assert.equal(recovery({ok:false,reason:'daemon-stopped',canStart:true}, ''), 'start-service');
  assert.equal(recovery({ok:false,reason:'daemon-stopped'}, ''), 'setup-guide');
  assert.equal(recovery({ok:false,reason:'not-installed'}, ''), 'install-guide');
  assert.equal(recovery({ok:true,state:'NeedsLogin',authUrl:'https://login.tailscale.com/a/abc'}, ''), 'sign-in');
  assert.equal(recovery({ok:true,state:'NeedsLogin',authUrl:'https://login.tailscale.com.evil/a/abc'}, ''), 'up');
  assert.equal(recovery({ok:true,state:'NeedsMachineAuth'}, ''), 'check');
  assert.equal(recovery({ok:true,state:'NeedsLogin'}, 'login-link-unavailable'), 'login-guide');
  assert.equal(recovery({ok:true,state:'Running'}, ''), '');
  assert.equal(recoveryLabel('grant-operator'), 'Allow management');
  assert.equal(tailMessage('needs-operator'), 'Tailscale needs permission to manage the system service.');
  assert.equal(tailFailure({reason:'daemon-stopped'}, 'authorization-denied'), 'authorization-denied');
  assert.equal(knownLogin('https://login.tailscale.com/a/x'), true);
  assert.equal(knownLogin('https://login.tailscale.com/a/x?next=evil'), false);
  assert.equal(knownLogin('https://login.tailscale.com@evil/a/x'), false);
});
