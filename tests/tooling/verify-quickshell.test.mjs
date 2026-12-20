import test from 'node:test';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { copyFile, mkdir, mkdtemp, readFile, readdir, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { assessScenarioReport, infrastructureBlockReason, parseArgs, rootChecks } from '../../scripts/verify-quickshell.mjs';

test('integration runner requires an explicit Quickshell binary and defaults to a private artifact path', () => {
  assert.throws(() => parseArgs([]), /--qs/);
  const options = parseArgs(['--qs', '/tmp/pinned/qs']);
  assert.equal(options.qs, '/tmp/pinned/qs');
  assert.match(options.reportDir, /artifacts[\/]migration[\/]integration-final[\/]/);
  const packageScriptArgs = parseArgs(['--', '--qs', '/tmp/pinned/qs', '--report-dir', '/tmp/report']);
  assert.equal(packageScriptArgs.reportDir, '/tmp/report');
});

test('the aggregate build uses private scratch without replacing the checkout runtime', async (t) => {
  const root = await mkdtemp(path.join(tmpdir(), 'pentad verify build '));
  t.after(() => rm(root, { recursive: true, force: true }));
  const tmp = path.join(root, 'tmp');
  const bin = path.join(root, 'bin');
  const scripts = path.join(root, 'scripts');
  const report = path.join(root, 'report');
  const runtime = path.join(root, 'dist', 'quickshell');
  for (const dir of [tmp, bin, scripts, runtime, path.join(root, 'tests/tooling'), path.join(root, 'tests/quickshell')])
    await mkdir(dir, { recursive: true });
  const sourceScripts = new URL('../../scripts/', import.meta.url);
  // Stage real runner modules present in this checkout, never a build or fixture child.
  const runnerModules = ['verify-quickshell.mjs', 'check-quickshell.mjs', 'qml-runtime-diagnostics.mjs'];
  for (const name of await readdir(sourceScripts)) {
    if (runnerModules.includes(name)) await copyFile(new URL(name, sourceScripts), path.join(scripts, name));
  }
  await writeFile(path.join(runtime, 'marker'), 'existing runtime\n');
  // Use only fake commands and a copied runner. The build stub never writes a default output.
  await writeFile(path.join(bin, 'qs'), '#!/bin/sh\n[ "$1" = --version ] || exit 99\nprintf "Quickshell 0.3.2\\n"\n', { mode: 0o700 });
  await writeFile(path.join(bin, 'python3'), '#!/bin/sh\nexit 0\n', { mode: 0o700 });
  await writeFile(path.join(scripts, 'build-quickshell.mjs'), `
import { mkdir } from 'node:fs/promises';
import path from 'node:path';
const [flag, output, ...rest] = process.argv.slice(2);
if (flag !== '--output' || !output || rest.length || path.dirname(output) !== process.env.HOME) {
  console.error('explicit scratch output required');
  process.exit(1);
}
await mkdir(output);
`);
  const run = spawnSync(process.execPath, [path.join(scripts, 'verify-quickshell.mjs'),
    '--qs', path.join(bin, 'qs'), '--report-dir', report], {
    cwd: root, env: { HOME: root, PATH: bin, TMPDIR: tmp, LANG: 'C.UTF-8' }, encoding: 'utf8', timeout: 10000,
  });
  assert.ifError(run.error);
  const build = JSON.parse(await readFile(path.join(report, 'build-quickshell.json'), 'utf8'));
  assert.equal(build.status, 'pass', await readFile(path.join(report, 'build-quickshell.log'), 'utf8'));
  assert.equal(run.status, 3, run.stderr); // Native fixtures are blocked with no Wayland socket.
  const [, , flag, output] = build.command;
  assert.equal(flag, '--output');
  assert.equal(path.dirname(path.dirname(output)), tmp);
  assert.deepEqual(await readdir(tmp), [], 'runner removed its scratch output');
  assert.deepEqual(await readdir(runtime), ['marker']);
  assert.equal(await readFile(path.join(runtime, 'marker'), 'utf8'), 'existing runtime\n');
});

test('integration runner accepts a passing report only when checks are present and true', () => {
  assert.deepEqual(assessScenarioReport({ status: 'pass', checks: [{ name: 'root', passed: true }] }), {
    status: 'pass', reason: '',
  });
  assert.equal(assessScenarioReport({ status: 'pass', checks: [] }).status, 'fail');
  assert.equal(assessScenarioReport({ status: 'pass', checks: [{ name: 'root', passed: false }] }).status, 'fail');
  assert.equal(assessScenarioReport({ status: 'pass', checks: [{ name: 'root' }] }).status, 'fail');
  assert.equal(assessScenarioReport({ status: 'pass', checks: [{ name: 'fixture', status: 'blocked' }] }).status, 'blocked');
  assert.equal(assessScenarioReport({ status: 'pass', checks: [{ name: 'outer', checks: [
    { name: 'nested assertion', status: 'failed' },
  ] }] }).status, 'fail');
});

test('combined report has explicit checks for every result and only passes on complete success', () => {
  assert.deepEqual(rootChecks([
    { name: 'one', status: 'pass' },
    { name: 'two', status: 'blocked', reason: 'display unavailable' },
  ]), [
    { name: 'one completed', passed: true, status: 'pass', detail: '' },
    { name: 'two completed', passed: false, status: 'blocked', detail: 'display unavailable' },
  ]);
});

test('runtime errors in captured output invalidate an otherwise passing native report', () => {
  const report = { status: 'pass', checks: [{ name: 'native assertion', passed: true }] };
  assert.equal(assessScenarioReport(report, 'PENTAD_TEST passed\nTypeError: stale QML callback').status, 'fail');
  assert.equal(assessScenarioReport(report, 'Cannot load controller for pentad.activity: Property value set multiple times').status, 'fail');
  assert.equal(assessScenarioReport(report,
    'Detected function "onBackendChanged" in Connections element. This is probably intended to be a signal handler but no signal of the target matches the name.').status, 'fail');
  assert.equal(assessScenarioReport(report, 'QML warning: expected fixture fallback was unavailable').status, 'pass');
  assert.equal(assessScenarioReport({ status: 'blocked', checks: [] }).status, 'blocked');
});

test('missing fixture modules and host subprocess denial are infrastructure blocks', () => {
  assert.equal(infrastructureBlockReason("QQmlApplicationEngine: module 'Quickshell.Wayland' is not installed"),
    'required module or plugin is unavailable');
  assert.equal(infrastructureBlockReason('spawnSync /usr/bin/qs EPERM'), 'host denied a fixture subprocess');
  assert.equal(infrastructureBlockReason('fixture assertion failed'), '');
});
