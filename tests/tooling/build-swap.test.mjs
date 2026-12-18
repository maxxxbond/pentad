import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { mkdir, mkdtemp, readFile, readdir, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import path from 'node:path';
import test from 'node:test';
import { fileURLToPath } from 'node:url';

const build = fileURLToPath(new URL('../../scripts/build-quickshell.mjs', import.meta.url));

// Inject failure only into the final publication rename, after a complete real build in scratch.
// Keeping a separate copy on a failed restore is as important as restoring the happy failure case.
for (const failRestore of [false, true]) {
  test(`failed build swap ${failRestore ? 'retains the last runtime for manual recovery' : 'restores the last runtime'}`, async t => {
    const scratch = await mkdtemp(path.join(tmpdir(), 'pentad-swap-test-'));
    t.after(() => rm(scratch, { recursive: true, force: true }));
    const output = path.join(scratch, 'runtime');
    const probe = path.join(scratch, 'inject-rename.mjs');
    await mkdir(output);
    await writeFile(path.join(output, 'marker'), 'known-good');
    await writeFile(probe, `
import fs from 'node:fs/promises';
import { syncBuiltinESMExports } from 'node:module';
const rename = fs.rename;
fs.rename = async (source, dest) => {
  if (dest === ${JSON.stringify(output)} && (${failRestore} || !source.endsWith('-old'))) {
    throw Object.assign(new Error('simulated rename failure'), { code: 'EIO' });
  }
  return rename(source, dest);
};
syncBuiltinESMExports();
`);
    const run = spawnSync(process.execPath, ['--import', probe, build, '--output', output],
      { encoding: 'utf8', timeout: 30_000 });
    assert.equal(run.status, 1, run.stderr);
    const entries = (await readdir(scratch)).filter(name => name !== path.basename(probe));
    assert.equal(entries.length, 1, JSON.stringify(entries));
    const kept = path.join(scratch, entries[0]);
    if (failRestore) {
      assert.ok(kept.endsWith('-old'));
      assert.ok(run.stderr.includes(kept), run.stderr);
    } else {
      assert.equal(kept, output);
    }
    assert.equal(await readFile(path.join(kept, 'marker'), 'utf8'), 'known-good');
  });
}
