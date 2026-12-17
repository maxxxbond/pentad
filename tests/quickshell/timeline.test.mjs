import assert from 'node:assert/strict';
import test from 'node:test';
import {
  KINDS, bufferMoments, clipWindow, markCommand, marksInClip, markText, notePath, noteCommand, parseMarks, playFrom, rangeAround,
  readCommand, saveWindowFor, shoutCommand, stepMark, tone,
} from '../../quickshell/logic/timeline.mjs';

const at = 1800000000000;

test('the helper output becomes valid marks, oldest first', () => {
  const marks = parseMarks(JSON.stringify([
    { t: at + 2000, kind: 'stutter', label: 'Stutter', source: 'diagnostics', detail: { cause: 'vram', text: 'Video memory was full.' } },
    { t: at, kind: 'player', label: '', source: 'player' },
    { t: 'soon', kind: 'player' },
    { t: at, kind: 'launch' },
    null,
    { t: at + 1000, kind: 'highlight', label: '3 kills\u0007', detail: ['no'] },
  ]));
  assert.deepEqual(marks.map(mark => [mark.kind, mark.label]), [['player', 'Marked'], ['highlight', '3 kills'], ['stutter', 'Stutter']]);
  assert.equal(marks[1].detail, null);
  assert.deepEqual(parseMarks('not json'), []);
  assert.deepEqual(parseMarks('{}'), []);
  assert.ok(KINDS.includes('crash'));
});

test('an original capture spans the seconds before its file was written; exports and pictures have no marks', () => {
  assert.deepEqual(clipWindow({ path: '/c/Replay_2026-12-17_01-00-00.mp4', kind: 'clip', modified: at }, 30), { from: at - 30000, to: at });
  assert.deepEqual(clipWindow({ path: '/c/Video_2026-12-17_01-00-00.mp4', kind: 'recording', modified: at }, 600.5), { from: at - 600500, to: at });
  assert.equal(clipWindow({ path: '/c/Replay_x-trimmed.mp4', kind: 'clip', modified: at }, 30), null);
  assert.equal(clipWindow({ path: '/c/Replay_x-vertical.mp4', kind: 'clip', modified: at }, 30), null);
  assert.equal(clipWindow({ path: '/c/Screenshot_x.png', kind: 'screenshot', modified: at }, 30), null);
  assert.equal(clipWindow({ path: '/c/Replay_x.mp4', kind: 'clip', modified: at }, 0), null);
  assert.equal(clipWindow(null, 30), null);
});

test('marks land at their second in the clip, with the words to show', () => {
  const marks = parseMarks(JSON.stringify([
    { t: at - 40000, kind: 'player' },
    { t: at - 25000, kind: 'player', label: 'Marked', source: 'player' },
    { t: at - 10000, kind: 'stutter', label: 'Stutter', detail: { text: 'A program started compiling.' } },
    { t: at - 5000, kind: 'note', label: 'Voice note', detail: { audio: '/n.ogg', seconds: 6.4 } },
    { t: at - 1000, kind: 'highlight', label: 'Ace' },
  ]));
  const inClip = marksInClip(marks, { from: at - 30000, to: at }, 30, (source, args) => '[' + String(source).replace('{count}', args ? args.count : '{count}') + ']');
  assert.deepEqual(inClip.map(mark => [mark.at, mark.kind, mark.tone]), [[5, 'player', 'accent'], [20, 'stutter', 'warning'], [25, 'note', 'accent'], [29, 'highlight', 'strong']]);
  assert.equal(inClip[0].text, '[Marked]');
  assert.equal(inClip[1].text, '[Stutter]  ·  A program started compiling.');
  assert.equal(inClip[2].text, '[Voice note]  ·  [6 s]');
  assert.equal(inClip[3].text, 'Ace');
  assert.deepEqual(marksInClip(marks, null, 30), []);
  assert.equal(tone('crash'), 'error');
  assert.equal(markText({ kind: 'shot', label: 'Screenshot' }), 'Screenshot');
});

test('next and previous skip the mark the playhead is on', () => {
  const marks = [{ at: 5 }, { at: 12 }, { at: 12.2 }, { at: 20 }];
  assert.equal(stepMark(marks, 0, 1).at, 5);
  assert.equal(stepMark(marks, 5, 1).at, 12);
  assert.equal(stepMark(marks, 12, 1).at, 20);
  assert.equal(stepMark(marks, 20, 1), null);
  assert.equal(stepMark(marks, 20, -1).at, 12.2);
  assert.equal(stepMark(marks, 5.2, -1), null);
  assert.equal(stepMark(null, 0, 1), null);
  assert.equal(playFrom({ at: 2 }), 0);
  assert.equal(playFrom({ at: 12 }), 9);
});

test('a clip cut around a mark keeps ten seconds before and five after', () => {
  assert.deepEqual(rangeAround(20, 30), { start: 10, end: 25 });
  assert.deepEqual(rangeAround(3, 30), { start: 0, end: 8 });
  assert.deepEqual(rangeAround(29, 30), { start: 19, end: 30 });
  assert.deepEqual(rangeAround(0.2, 0.5), { start: 0, end: 0.5 });
});

test('moments in the buffer pick the shortest save that still holds them', () => {
  const marks = [{ t: at - 5000, kind: 'player' }, { t: at - 45000, kind: 'shout' }, { t: at - 200000, kind: 'highlight' }, { t: at - 400000, kind: 'player' }, { t: at + 1000, kind: 'player' }];
  const moments = bufferMoments(marks, at, 300, at - 250000);
  assert.deepEqual(moments.map(item => [item.kind, item.ago, item.save]), [['player', 5, 30], ['shout', 45, 60], ['highlight', 200, 0]]);
  assert.deepEqual(bufferMoments(marks, at, 0, 0), []);
  assert.equal(bufferMoments(marks, at, 1200, 0, 2).length, 2);
  assert.equal(saveWindowFor(0, 30), 10);
  assert.equal(saveWindowFor(25, 30), 0);
  assert.equal(saveWindowFor(500, 1200), 600);
});

test('commands for the helper and the microphone', () => {
  assert.deepEqual(markCommand('/h/pentad_timeline.py', 'player', 'Marked', { at: 12.6, source: 'player' }),
    ['python3', '/h/pentad_timeline.py', 'mark', 'player', 'Marked', '--at', '13', '--source', 'player']);
  assert.deepEqual(markCommand('/h/t.py', 'note', '', { detail: { audio: '/n.ogg', seconds: 3 } }),
    ['python3', '/h/t.py', 'mark', 'note', 'Voice note', '--detail', '{"audio":"/n.ogg","seconds":3}']);
  assert.equal(markCommand('/h/t.py', 'launch', 'x'), null);
  assert.equal(markCommand('', 'player', 'x'), null);
  assert.deepEqual(readCommand('/h/t.py', { from: 1, to: 2 }), ['python3', '/h/t.py', 'read', '--from', '1', '--to', '2']);
  assert.equal(readCommand('/h/t.py', null), null);
  assert.deepEqual(shoutCommand('/h/t.py'), ['python3', '/h/t.py', 'shout']);
  assert.deepEqual(noteCommand('/h/t.py', '/s/n.ogg'), ['python3', '/h/t.py', 'note', '/s/n.ogg']);
  assert.equal(noteCommand('', '/s/n.ogg'), null);
  assert.equal(notePath('/s/timeline/', new Date(2026, 11, 17, 5, 1, 2)), '/s/timeline/notes/note-2026-12-17_05-01-02.ogg');
});

test('the killcam reaches back to a death that is still in the buffer', async () => {
  const { killcam } = await import('../../quickshell/logic/timeline.mjs');
  const now = 1_000_000_000;
  const death = { t: now - 8000, label: 'Died' };
  const cam = killcam(death, now, 300, now - 600_000);
  assert.equal(cam.save, 30);
  assert.equal(cam.from, 30 - 8 - 3);
  assert.equal(cam.label, 'Died');
  assert.equal(killcam(death, now, 300, now - 12_000), null, 'the buffer started too late');
  assert.equal(killcam({ t: now - 100_000 }, now, 300, 0), null, 'too old');
  assert.equal(killcam(death, now, 15, 0).save, 0, 'a short buffer saves all of it');
  assert.equal(killcam(null, now, 300, 0), null);
});
