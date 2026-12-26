import assert from 'node:assert/strict';
import test from 'node:test';
import { existsSync } from 'node:fs';
import {
  KINDS, markIcon, markTone, stateBand, clipEnd, angleCandidates, anglePosition, clipWindow, markCommand, marksInClip, markText, notePath, noteCommand, parseMarks, playFrom, rangeAround,
  frameCommand, framePath, shoutTime, stripAgo, stripAround, stripChoice, stripClamp, stripFrames, stripMoments, stripPlace, stripTicks, stripWindow, wantsFrame,
  readCommand, saveWindowFor, saveWindowCovering, shoutCommand, stepMark, tone,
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

test('the strip ends when the hub opened, until the buffer has moved past it', () => {
  assert.deepEqual(stripWindow({ opened: at - 20000, now: at, buffer: 300 }), { end: at - 20000, start: at - 320000, kept: at - 300000 });
  assert.deepEqual(stripWindow({ opened: at - 28000, now: at, buffer: 30 }), { end: at, start: at - 30000, kept: at - 30000 });
  assert.equal(stripWindow({ opened: at, now: at, buffer: 300, filledSince: at - 60000 }).kept, at - 60000);
  assert.equal(stripWindow({ opened: at, now: at, buffer: 0 }), null);
});

test('the strip is even up to ten minutes and gives the last minutes more room beyond', () => {
  assert.equal(stripPlace(75, 300), 0.75);
  assert.equal(stripAgo(0.75, 300), 75);
  assert.equal(stripPlace(1800, 7200), 0.5);
  assert.equal(stripAgo(0.5, 7200), 1800);
  assert.equal(stripPlace(999, 300), 0);
  assert.deepEqual(stripTicks(300), [300, 240, 180, 120, 60, 0]);
  assert.deepEqual(stripTicks(30), [30, 25, 20, 15, 10, 5, 0]);
  assert.deepEqual(stripTicks(7200), [7200, 3600, 1800, 900, 300, 0]);
  assert.deepEqual(stripTicks(0), []);
});

test('the strip shows each moment still in the buffer once, the latest of a burst', () => {
  const line = { start: at - 300000, end: at, kept: at - 250000 };
  const moments = stripMoments([{ t: at - 5000, kind: 'player' }, { t: at - 45000, kind: 'highlight', label: '2 kills' },
    { t: at - 43000, kind: 'highlight', label: '3 kills' }, { t: at - 42000, kind: 'state' }, { t: at - 280000, kind: 'player' },
    { t: at + 1000, kind: 'player' }], line);
  assert.deepEqual(moments.map(item => [item.kind, item.ago]), [['highlight', 43], ['player', 5]]);
  assert.deepEqual(stripChoice(moments, line), { start: at - 15000, end: at, t: at - 5000 });
  assert.deepEqual(stripChoice(moments.slice(0, 1).map(item => ({ ...item, ago: 80 })), line), { start: at - 30000, end: at, t: 0 });
  assert.deepEqual(stripAround({ t: at - 245000 }, line), { start: at - 250000, end: at - 240000, t: at - 245000 });
  assert.deepEqual(stripClamp({ start: at, end: at }, line), { start: at - 1000, end: at });
  assert.deepEqual(stripMoments(null, line), []);
  assert.equal(stripChoice([], null), null);
});

test('frames stand over their moments without covering each other', () => {
  const sizes = { width: 1000, frame: 200, chosen: 300, gap: 10 };
  assert.deepEqual(stripFrames([0.5], sizes), [{ index: 0, width: 200, x: 400 }]);
  assert.deepEqual(stripFrames([0.5, 0.98], { ...sizes, selected: 1 }), [{ index: 0, width: 200, x: 400 }, { index: 1, width: 300, x: 700 }]);
  const close = stripFrames([0.8, 0.85, 0.99], { ...sizes, selected: 2 });
  assert.deepEqual(close.map(item => item.x), [280, 490, 700]);
  // Six do not fit: the oldest go, the chosen one stays.
  const many = stripFrames([0.1, 0.2, 0.3, 0.4, 0.5, 0.6], { ...sizes, selected: 0 });
  assert.deepEqual(many.map(item => item.index), [0, 3, 4, 5]);
  for (let index = 1; index < many.length; index++) assert.ok(many[index].x >= many[index - 1].x + many[index - 1].width + 10);
  assert.ok(many[0].x >= 0 && many[3].x + many[3].width <= 1000);
  assert.deepEqual(stripFrames([0.5], { ...sizes, width: 100 }), []);
});

test('a moment gets one small picture, named by its time', () => {
  assert.equal(framePath('/cache/moments/', at + 0.4), '/cache/moments/' + at + '.jpg');
  const command = frameCommand({ output: 'DP-1', path: framePath('/cache/moments', at), screenWidth: 2880 });
  assert.deepEqual(command.slice(3), ['pentad-moment', 'DP-1', '/cache/moments/' + at + '.jpg', '0.2500']);
  assert.equal(frameCommand({ output: 'DP-1', path: '/cache/a b.png', screenWidth: 100 }), null);
  assert.equal(frameCommand({ output: '', path: framePath('/cache', at) }), null);
  assert.deepEqual(['highlight', 'player', 'state', 'shot', 'stutter'].filter(wantsFrame), ['highlight', 'player']);
  assert.equal(shoutTime('{"t": ' + at + ', "kind": "shout", "label": "Loud moment"}'), at);
  assert.equal(shoutTime('{"ok": false}'), 0);
});

test('a save reaches back far enough for a moment with the shortest stretch', () => {
  assert.equal(saveWindowCovering(29, 300), 30);
  assert.equal(saveWindowCovering(31, 60), 0);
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

test('round and death marks make the game-state band under a clip', () => {
  const state = (at, value) => ({ at, kind: 'state', detail: { state: value } });
  const band = stateBand([state(20, 'round'), { at: 30, kind: 'highlight' }, state(50, 'dead'), state(70, 'round'), state(119.6, 'round')], 120);
  assert.deepEqual(band, [
    { from: 0, to: 20, state: 'round', round: 1 },
    { from: 20, to: 70, state: 'round', round: 2 },
    { from: 70, to: 119.6, state: 'round', round: 3 },
    { from: 50, to: 70, state: 'dead', round: 0 },
  ]);
  assert.deepEqual(stateBand([state(90, 'dead')], 120), [{ from: 90, to: 120, state: 'dead', round: 0 }]);
  assert.deepEqual(stateBand([], 60), []);
});

test("a friend's clip of the same moments is a second angle, kept in step", () => {
  const end = new Date(2026, 11, 17, 21, 40, 12).getTime();
  assert.equal(clipEnd('/c/Counter-Strike 2/Replay_2026-12-17_21-40-12.mp4', 5), end);
  assert.equal(clipEnd('/c/x.mp4', 5), 5);
  const mine = { path: '/c/Counter-Strike 2/Replay_2026-12-17_21-40-12.mp4', kind: 'clip', modified: 1, game: 'Counter-Strike 2' };
  const near = { path: '/c/Friends/Replay_2026-12-17_21-40-30.mp4', kind: 'clip', modified: 1, game: 'Friends' };
  const far = { path: '/c/Friends/Replay_2026-12-17_23-59-00.mp4', kind: 'clip', modified: 1, game: 'Friends' };
  const before = { path: '/c/Friends/Replay_2026-12-17_21-30-00.mp4', kind: 'clip', modified: 1, game: 'Friends' };
  const mineToo = { path: '/c/Counter-Strike 2/Replay_2026-12-17_21-40-20.mp4', kind: 'clip', modified: 1, game: 'Counter-Strike 2' };
  assert.deepEqual(angleCandidates(mine, 60, [mine, far, before, near, mineToo]), [near]);
  const main = { end, seconds: 60 };
  const other = { end: end + 18000, seconds: 30 };
  // The friend's clip starts 48 s into mine.
  assert.equal(anglePosition(48, main, other, 0), 0);
  assert.equal(anglePosition(55, main, other, 0), 7);
  assert.equal(anglePosition(55, main, other, 0.5), 7.5);
  assert.equal(anglePosition(10, main, other, 0), -1);
});

test('a mark wears the glyph of its kind, and a highlight the glyph of its game event', () => {
  assert.equal(markIcon({ kind: 'highlight', detail: { event: 'death' } }), 'activity/skull');
  assert.equal(markIcon({ kind: 'highlight', detail: { event: 'ace' } }), 'activity/target');
  assert.equal(markIcon({ kind: 'highlight', detail: { event: 'mvp' } }), 'activity/trophy');
  assert.equal(markIcon({ kind: 'highlight' }), 'activity/star');
  assert.equal(markIcon({ kind: 'note' }), 'media/mic');
  assert.equal(markIcon({ kind: 'player' }), 'activity/bookmark');
  assert.equal(markIcon({ kind: 'stutter' }), 'speed');
  assert.equal(markIcon(null), 'activity/star');
  assert.equal(markTone({ kind: 'highlight', detail: { event: 'death' } }), 'error');
  assert.equal(markTone({ kind: 'highlight', detail: { event: 'ace' } }), 'strong');
  const root = new URL('../../quickshell/assets/icons/material/', import.meta.url);
  for (const kind of KINDS) for (const event of ['', 'death', 'ace', 'boss', 'mvp', 'win', 'achievement', 'clutch', 'round'])
    assert.ok(existsSync(new URL(markIcon({ kind, detail: { event } }) + '-symbolic.svg', root)), kind + ' ' + event);
});
