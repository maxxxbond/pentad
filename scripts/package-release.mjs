#!/usr/bin/env node
import { spawn, spawnSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { once } from 'node:events';
import { createWriteStream } from 'node:fs';
import { cp, mkdir, mkdtemp, readFile, rename, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { Transform } from 'node:stream';
import { pipeline } from 'node:stream/promises';
import { createGzip } from 'node:zlib';

const repo = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const args = process.argv.slice(2);
if (args.length && (args.length !== 2 || args[0] !== '--output')) {
  console.error('Usage: node scripts/package-release.mjs [--output DIRECTORY]');
  process.exit(2);
}
const output = path.resolve(args.length ? args[1] : path.join(repo, 'dist/release'));
const { version } = JSON.parse(await readFile(path.join(repo, 'package.json'), 'utf8'));
const name = `pentad-${version}`;
// The tarball reproduces from the commit time; SOURCE_DATE_EPOCH overrides it.
const git = spawnSync('git', ['-C', repo, 'log', '-1', '--format=%ct'], { encoding: 'utf8' });
const epoch = process.env.SOURCE_DATE_EPOCH || (git.status === 0 && git.stdout.trim()) || String(Math.floor(Date.now() / 1000));

function run(command, commandArgs) {
  const result = spawnSync(command, commandArgs, { stdio: ['ignore', 'inherit', 'inherit'] });
  if (result.error) throw result.error;
  if (result.status !== 0) throw new Error(`${command} exited with ${result.status}`);
}

async function writeArchive(work, archive) {
  const tar = spawn('tar', ['--create', '--file', '-', '--directory', work, '--sort=name', '--owner=0', '--group=0',
    '--numeric-owner', `--mtime=@${epoch}`, '--mode=u+rwX,go+rX,go-w', '--format=posix',
    '--pax-option=exthdr.name=%d/PaxHeaders/%f,delete=atime,delete=ctime', name],
  { stdio: ['ignore', 'pipe', 'inherit'] });
  const finished = once(tar, 'close').then(([status, signal]) => {
    if (status !== 0) throw new Error(`tar exited with ${signal || status}`);
  });
  const hash = createHash('sha256');
  const checksum = new Transform({
    transform(chunk, encoding, callback) {
      hash.update(chunk);
      callback(null, chunk);
    },
  });
  const written = pipeline(tar.stdout, createGzip({ level: 9 }), checksum, createWriteStream(archive));
  try {
    await Promise.all([finished, written]);
  } catch (error) {
    if (tar.exitCode === null && tar.signalCode === null) tar.kill();
    await Promise.allSettled([finished, written]);
    throw error;
  }
  return hash.digest('hex');
}

const work = await mkdtemp(path.join(tmpdir(), 'pentad-release-'));
try {
  const root = path.join(work, name);
  // The same paths as in the repository, so packaging/install.sh works unchanged; runtime/ replaces the build.
  run(process.execPath, [path.join(repo, 'scripts/build-quickshell.mjs'), '--output', path.join(root, 'runtime')]);
  for (const file of ['README.md', 'LICENSE', 'TRADEMARK.md', 'LICENSES', 'packaging/install.sh', 'packaging/org.pentad.Calendar.desktop', 'packaging/README.md', 'scripts/pentad', 'scripts/build-native.sh',
    'native/pentad-find/Cargo.toml', 'native/pentad-find/Cargo.lock', 'native/pentad-find/src']) {
    await cp(path.join(repo, file), path.join(root, file), { recursive: true });
  }
  // Stage in the output directory so final publication is a rename on the same filesystem.
  await mkdir(output, { recursive: true });
  const staged = await mkdtemp(path.join(output, '.pentad-release-'));
  const filename = `${name}.tar.gz`;
  const target = path.join(output, filename);
  try {
    const archive = path.join(staged, filename);
    const digest = await writeArchive(work, archive);
    await writeFile(`${archive}.sha256`, `${digest}  ${filename}\n`);
    await rename(archive, target);
    await rename(`${archive}.sha256`, `${target}.sha256`);
  } finally {
    await rm(staged, { recursive: true, force: true });
  }
  console.log(`Packaged ${target}`);
} finally {
  await rm(work, { recursive: true, force: true });
}
