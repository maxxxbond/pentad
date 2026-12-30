import assert from 'node:assert/strict';
import test from 'node:test';
import * as Rules from '../../quickshell/logic/signal-path.mjs';

const read = (change = {}, device = {}) => Rules.parsePaths({ ok: true, paths: [{ app: 'Player', binary: 'player', role: 'Music', format: [96000, 24, 2],
  filtered: false, volume: false, ...change, device: { name: 'dac', label: 'DAC', format: [96000, 32, 2], codec: '', bluetooth: false, virtual: false, ...device } }] })[0];
const warned = path => Rules.pathSteps(path, 0, false).filter(step => step.warn).map(step => step.note);

test('matching rate with an unknown output bit depth does not imply unchanged audio', () => {
  const path = read();
  assert.deepEqual(Rules.pathSteps(path, 0, true).map(step => [step.title, step.detail]), [['Player', '96 kHz · 24 bit'], ['DAC', '96 kHz']]);
  assert.deepEqual(Rules.pathVerdict(path, 0), { text: 'What reaches the device is unknown.', warn: false });
});

test('matching rate and bit depth describe the reported formats only', () => {
  const path = read({}, { format: [96000, 24, 2] });
  assert.deepEqual(Rules.pathVerdict(path, 0), { text: 'The sample rate and bit depth match.', warn: false });
});

test('the step that lowers quality is the one with the warning', () => {
  assert.equal(warned(read({ format: [44100, 16, 2] }, { format: [48000, 32, 2] })).length, 1);
  assert.deepEqual(warned(read({}, { format: [96000, 16, 2] })), ['The device takes 16 bit, less than the player sends.']);
  const headset = read({ format: [48000, 0, 2] }, { bluetooth: true, codec: 'aac', format: [48000, 16, 2] });
  assert.deepEqual(warned(headset), ['Bluetooth compresses the sound.']);
  assert.equal(Rules.deviceText(headset), 'AAC');
  assert.equal(Rules.pathVerdict(headset, 0).warn, true);
});

test('what the person chose is named without a warning', () => {
  const path = read({ filtered: true, volume: true });
  assert.deepEqual(warned(path), []);
  assert.deepEqual(Rules.pathSteps(path, 2, true).map(step => step.title), ['Player', 'Sound filters', 'Volume', 'Mixed', 'DAC']);
  assert.equal(Rules.pathVerdict(path, 0).text, 'Filters, volume and mixing can change what you hear.');
});

test('an unknown end claims nothing', () => {
  for (const path of [read({ format: [0, 0, 0] }), read({}, { format: [0, 0, 0] }), read({}, { virtual: true })])
    assert.equal(Rules.pathVerdict(path, 0).text, 'What reaches the device is unknown.');
  assert.equal(Rules.deviceText(read({}, { virtual: true })), '');
  assert.deepEqual(Rules.parsePaths({ ok: false }), []);
  assert.deepEqual(Rules.parsePaths({ ok: true, paths: [null, {}] }), []);
});

test('the island names a format only for the player it is sure of', () => {
  const spotify = read({ app: 'spotify', binary: 'spotify' }), browser = read({ app: 'Firefox', binary: 'firefox' });
  assert.equal(Rules.pathOfPlayer([spotify, browser], 'Spotify'), spotify);
  assert.equal(Rules.pathOfPlayer([browser, browser], 'Firefox'), null);
  const wallpaper = read({ app: 'mpvpaper', binary: 'mpvpaper' });
  assert.equal(Rules.pathOfPlayer([wallpaper], 'mpv'), null);
  const music = read({ app: 'Music Player', binary: 'music-player' });
  assert.equal(Rules.pathOfPlayer([music], 'music-player'), music);
  assert.equal(Rules.pathOfPlayer([browser], 'mpd'), null);
  assert.equal(Rules.pathOfPlayer([browser], ''), null);
});

test('settings fall back alone', () => {
  assert.deepEqual(Rules.parseQuality({ follow: 'yes', before: [48000, 'x', 3], output: 'dac', returns: true }),
    { follow: false, before: [48000], output: 'dac', outputLabel: '', returns: true });
  assert.deepEqual(Rules.parseQuality(null), Rules.parseQuality({ returns: true }));
});

test('music gets the device and everything else leaves it', () => {
  const streams = [{ id: 'a', appName: 'Spotify', outputId: '2' }, { id: 'b', appName: 'Firefox', outputId: '1' }, { id: 'c', appName: 'mpd', outputId: '1' }];
  assert.deepEqual(Rules.planMusicOutput('1', streams, '1', ['1', '2']),
    { output: '2', moves: [{ id: 'a', to: '1' }, { id: 'b', to: '2' }] });
  assert.deepEqual(Rules.planMusicOutput('1', streams.slice(2), '2', ['1', '2']), { output: '', moves: [] });
  assert.equal(Rules.planMusicOutput('1', streams, '1', ['1']), null);
  assert.equal(Rules.planMusicOutput('3', streams, '1', ['1', '2']), null);
});
