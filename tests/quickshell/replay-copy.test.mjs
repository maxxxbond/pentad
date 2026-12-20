import test from 'node:test';
import assert from 'node:assert/strict';
import { execFile } from 'node:child_process';
import { mkdtemp, mkdir, writeFile, readFile, symlink, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import path from 'node:path';
import vm from 'node:vm';
import * as Rules from '../../quickshell/logic/instant-replay.mjs';
import { CopyReceipt } from '../../quickshell/logic/action-feedback.mjs';

const service = await readFile(new URL('../../quickshell/services/InstantReplay.qml', import.meta.url), 'utf8');
const copy = service.match(/^    (function copyCapture\([^]*?^    })/m)[1];

// Exercise the production service admission/callback and argv. The stand-in for the QML Process
// has no Wayland or user bus; its exit comes from an actual child found only in this test's PATH.
function adapter(env) {
  const calls = [];
  const captureCopyJob = { status: 1, createObject(_parent, { argv: [cmd, ...args] }) {
    let finish;
    return {
      finished: { connect(fn) { finish = fn; } },
      set running(start) {
        assert.equal(start, true);
        calls.push(new Promise(resolve => {
          execFile(cmd, args, { env, timeout: 2000 }, err => {
            const result = { ok: !err };
            finish?.(result); resolve(result);
          });
        }));
      },
    };
  } };
  const ctx = { captureCopyJob, root: {}, Rules, Component: { Ready: 1 }, live: true };
  return { ctx, calls, copy: vm.runInNewContext('(' + copy + ')', ctx) };
}

test('capture admission is not success: image bytes and video file URI reach fake wl-copy, errors allow retry', async t => {
  const base = await mkdtemp(path.join(tmpdir(), 'pentad-replay-copy-'));
  t.after(() => rm(base, { recursive: true, force: true }));
  const bin = path.join(base, 'bin');
  await mkdir(bin); await symlink('/bin/sh', path.join(bin, 'sh'));
  const fake = path.join(bin, 'wl-copy'), log = path.join(base, 'args'), data = path.join(base, 'data');
  // No system program search path or inherited display/session. A real user's clipboard is unreachable.
  const env = { HOME: base, PATH: bin, LOG: log, DATA: data, EXIT: '0' };
  await writeFile(fake, '#!/bin/sh\nprintf "%s\\n" "$@" > "$LOG"\n[ "$2" != image/png ] || /bin/cat > "$DATA"\nexit "$EXIT"\n', { mode: 0o700 });
  const image = path.join(base, 'Shot #1.png'), video = path.join(base, 'My clip #1.mp4');
  const bytes = Buffer.from([137, 80, 78, 71, 0, 255, 10]);
  await writeFile(image, bytes); await writeFile(video, '');
  const a = adapter(env), receipt = new CopyReceipt(), states = [];
  const send = file => receipt.copy(file, a.copy, phase => states.push(phase));
  assert.equal(send(image), true);
  assert.deepEqual(states, ['pending']);
  assert.equal(send(image), false);
  await a.calls.at(-1);
  assert.equal(states.at(-1), 'success');
  assert.equal(await readFile(log, 'utf8'), '--type\nimage/png\n');
  assert.deepEqual(await readFile(data), bytes);
  env.EXIT = '7'; send(video);
  await a.calls.at(-1);
  assert.equal(states.at(-1), 'error');
  assert.equal(await readFile(log, 'utf8'), '--type\ntext/uri-list\n' + Rules.fileUri(video) + '\r\n\n');
  env.EXIT = '0';
  send(video); await a.calls.at(-1);
  assert.equal(states.at(-1), 'success');
  // Automatic copy after a save has no UI callback, and must still start the same command.
  assert.equal(a.copy(video), true); await a.calls.at(-1);
  await rm(fake);
  for (const file of [video, image]) {
    send(file); await a.calls.at(-1);
    assert.equal(states.at(-1), 'error'); // failed start for video; sh cannot exec wl-copy for image
  }
  a.ctx.live = false;
  assert.equal(a.copy(image), false);
  a.ctx.live = true;
  assert.equal(a.copy(''), false);
  assert.equal(a.calls.length, 6);
});
