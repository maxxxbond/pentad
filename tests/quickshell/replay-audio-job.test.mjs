import test from 'node:test';
import assert from 'node:assert/strict';
import { exportJob } from '../../quickshell/logic/instant-replay.mjs';
import { createJob, rerunSpec } from '../../quickshell/logic/jobs.mjs';

const capture = { path: '/clips/Replay_1.mp4', kind: 'clip' };
const spec = (kind, mix, stamp) => exportJob(kind, capture, null, 2, 'off', '', mix, stamp);

test('selected audio survives the real job sanitizer/retry even for explicit silence', () => {
  for (const kind of ['trim', 'share', 'vertical', 'verticalWhole']) {
    for (const mix of [[], [{ index: 2, gain: 0.25 }]]) {
      const job = createJob(spec(kind, mix, '1:2:3:4'), 'job', 1000);
      assert.deepEqual(JSON.parse(job.options.audioMix), mix);
      const retry = createJob(rerunSpec(job), 'again', 2000);
      assert.deepEqual(retry.options, job.options);
      assert.equal(job.options.audioSourceId, '1:2:3:4');
    }
  }
  assert.equal('audioMix' in spec('trim', undefined).options, false);
  assert.equal('audioMix' in spec('gif', []).options, false);
  assert.equal(spec('share', [{ index: 1, gain: 0 }, { index: 1, gain: 1 }]), null);
  assert.equal(spec('trim', [{ index: 1, gain: Number.NaN }]), null);
});
