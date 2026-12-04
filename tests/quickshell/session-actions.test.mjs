import test from 'node:test';
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { chmodSync, mkdtempSync, readFileSync, rmSync, writeFileSync, existsSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { actionCommand, cleanIdentity, createSessionController, lockCommand, parseAccount,
  parseCapability, validSessionId } from '../../quickshell/logic/session-actions.mjs';

function fixture() {
  const values = { writable: true, capabilities: { lock: 'yes', logout: 'yes', reboot: 'yes', poweroff: 'challenge' }, sessionId: '3' };
  const calls = [], completions = [], results = [];
  const controller = createSessionController({
    writable: () => values.writable,
    capabilities: () => values.capabilities,
    sessionId: () => values.sessionId,
    execute: (argv, done) => { calls.push(argv); completions.push(done); },
    finished: (action, ok) => results.push({ action, ok }),
  });
  return { controller, values, calls, completions, results };
}

test('identity and capabilities are parsed from bounded native reads', () => {
  assert.equal(parseAccount('user:x:1000:1000:User,Office:/home/user:/bin/zsh', 'user'), 'User');
  assert.equal(parseAccount('user:x:1000:1000::/home/user:/bin/zsh', 'user'), 'user');
  assert.equal(parseAccount('root:x:0:0:Root:/root:/bin/sh', 'max'), 'max');
  assert.equal(cleanIdentity('  pc\n\x00  '), 'pc');
  assert.equal(parseCapability('s "challenge"\n'), 'challenge');
  assert.equal(parseCapability('s "yes" extra'), 'unavailable');
});

test('only explicit actions and a valid current session can form command argv', () => {
  assert.equal(validSessionId('../other'), false);
  assert.equal(actionCommand('logout', ''), null);
  assert.equal(actionCommand('anything', '3'), null);
  assert.deepEqual(actionCommand('lock', '3', '/usr/share/pentad/quickshell').slice(-3), ['pentad-lock', '3', '/usr/share/pentad/quickshell']);
  // Lock works without a logind session id: the caller's own session, or Pentad's lock screen.
  assert.deepEqual(actionCommand('lock', '').slice(-3), ['pentad-lock', '', '']);
  assert.deepEqual(lockCommand('a b', 'relative/root').slice(-2), ['', '']);
  assert.deepEqual(actionCommand('logout', '3').slice(-3), ['TerminateSession', 's', '3']);
  assert.deepEqual(actionCommand('reboot', '3').slice(-3), ['Reboot', 'b', 'true']);
  assert.deepEqual(actionCommand('poweroff', '3').slice(-3), ['PowerOff', 'b', 'true']);
});

test('logout/reboot/poweroff never dispatch before confirmation and cancellation clears them', () => {
  for (const action of ['logout', 'reboot', 'poweroff']) {
    const f = fixture();
    assert.equal(f.controller.request(action), true);
    assert.equal(f.controller.read().confirmation, action);
    assert.equal(f.calls.length, 0);
    f.controller.cancel();
    assert.equal(f.controller.confirm(), false);
    assert.equal(f.calls.length, 0);
  }
});

test('lock requests run immediately; pending actions and duplicate confirmations dispatch once', () => {
  const f = fixture();
  assert.equal(f.controller.request('lock'), true);
  assert.equal(f.controller.request('reboot'), false);
  f.completions[0](true);
  f.completions[0](true);
  assert.equal(f.results.length, 1);
  f.controller.request('reboot');
  assert.equal(f.controller.confirm(), true);
  assert.equal(f.controller.confirm(), false);
  assert.equal(f.calls.length, 2);
});

test('permission and capability changes are checked again at confirmation', () => {
  for (const change of ['permission', 'capability', 'session']) {
    const f = fixture();
    f.controller.request('logout');
    if (change === 'permission') f.values.writable = false;
    if (change === 'capability') f.values.capabilities.logout = 'no';
    if (change === 'session') f.values.sessionId = '';
    assert.equal(f.controller.confirm(), false);
    assert.equal(f.calls.length, 0);
    assert.equal(f.controller.read().confirmation, '');
    assert.notEqual(f.controller.read().error, '');
  }
});

test('preview/safe mode deny both requests and confirm; failures clear pending without claiming success', () => {
  const f = fixture();
  f.values.writable = false;
  assert.equal(f.controller.request('poweroff'), false);
  assert.equal(f.controller.confirm(), false);
  assert.equal(f.calls.length, 0);
  f.values.writable = true;
  f.controller.request('poweroff');
  f.controller.confirm();
  f.completions[0](false, 'timeout');
  assert.equal(f.controller.read().pending, '');
  assert.equal(f.controller.read().error, 'timeout');
  assert.deepEqual(f.results, [{ action: 'poweroff', ok: false }]);
});

test('disposing the service ignores a stale command completion', () => {
  const f = fixture();
  f.controller.request('lock');
  f.controller.dispose();
  f.completions[0](true);
  assert.equal(f.results.length, 0);
});

// Runs the lock command with stand-ins for pgrep, loginctl, setsid and pentad that log their argv.
function runLock(hypridle, sessionId, withRoot) {
  const dir = mkdtempSync(join(tmpdir(), 'pentad-lock-'));
  try {
    const log = join(dir, 'log');
    const tool = (name, body) => {
      writeFileSync(join(dir, name), '#!/bin/sh\n' + body + '\n');
      chmodSync(join(dir, name), 0o755);
    };
    tool('pgrep', hypridle ? 'exit 0' : 'exit 1');
    tool('loginctl', `echo "loginctl $*" >> '${log}'`);
    tool('setsid', `shift; "$@"`);
    tool('pentad', `echo "pentad $*" >> '${log}'`);
    const root = join(dir, 'quickshell');
    if (withRoot) { execFileSync('mkdir', [root]); writeFileSync(join(root, 'lock.qml'), ''); }
    const argv = lockCommand(sessionId, withRoot ? root : '');
    execFileSync(argv[0], argv.slice(1), { env: { PATH: dir + ':/usr/bin:/bin' } });
    const out = existsSync(log) ? readFileSync(log, 'utf8').trim() : '';
    return out.split(dir).join('$DIR');
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
}

test('lock goes through logind when hypridle answers it', () => {
  assert.equal(runLock(true, '3', true), 'loginctl lock-session 3');
  assert.equal(runLock(true, '', true), 'loginctl lock-session');
});

test('lock starts the Pentad lock screen itself when no hypridle runs (Super+L did nothing)', () => {
  assert.equal(runLock(false, '3', true), 'pentad lock --path $DIR/quickshell');
  assert.equal(runLock(false, '', false), 'pentad lock');
});

test('lock runs without a logind session id', () => {
  const values = { writable: true, capabilities: { lock: 'yes' }, sessionId: '' };
  const calls = [];
  const controller = createSessionController({
    writable: () => values.writable, capabilities: () => values.capabilities, sessionId: () => values.sessionId,
    root: () => '/opt/pentad/quickshell', execute: (argv) => calls.push(argv),
  });
  assert.equal(controller.request('lock'), true);
  assert.deepEqual(calls[0].slice(-2), ['', '/opt/pentad/quickshell']);
});
