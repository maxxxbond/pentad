import test from 'node:test';
import assert from 'node:assert/strict';
import * as Sources from '../../quickshell/logic/music-sources.mjs';
import { parseDocument } from '../../quickshell/logic/config.mjs';
import { existsSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

const icons = new URL('../../quickshell/assets/icons/', import.meta.url);

test('every preset mark is a file in the icon set', () => {
  for (const preset of Sources.PRESETS)
    assert.ok(existsSync(fileURLToPath(new URL(`${preset.mark}-symbolic.svg`, icons))), preset.mark);
});

test('without a stored choice the older switches decide', () => {
  assert.deepEqual(Sources.sourceSettings({}).shown, ['local', 'spotify', 'youtube-music']);
  assert.deepEqual(Sources.sourceSettings({ idleSpotify: false }).shown, ['local', 'youtube-music']);
  assert.deepEqual(Sources.sourceSettings({ idleYouTubeMusic: false, idleSpotify: false }).shown, ['local']);
  assert.deepEqual(Sources.sourceSettings(null).shown, ['local', 'spotify', 'youtube-music']);
});

test('a stored choice keeps its order and its own sources', () => {
  const doc = { idleSpotify: true, musicSources: { shown: ['custom-a', 'deezer'], custom: [{ id: 'custom-a', name: 'Radio', target: 'https://radio.example/' }] } };
  assert.deepEqual(Sources.shownSources(doc).map(source => source.id), ['custom-a', 'deezer']);
  const all = Sources.allSources(doc);
  assert.equal(all.length, Sources.PRESETS.length + 1);
  assert.equal(all.find(source => source.id === 'spotify').shown, false);
  assert.equal(all.at(-1).custom, true);
  assert.equal(all.at(-1).url, 'https://radio.example/');
});

test('validMusicSources refuses broken lists', () => {
  const ok = { shown: ['local'], custom: [] };
  assert.equal(Sources.validMusicSources(ok), true);
  assert.equal(Sources.validMusicSources({ shown: ['local'] }), true);
  assert.equal(Sources.validMusicSources({ shown: ['nope'] }), false);
  assert.equal(Sources.validMusicSources({ shown: ['local', 'local'] }), false);
  assert.equal(Sources.validMusicSources({ custom: [] }), false);
  assert.equal(Sources.validMusicSources([]), false);
  assert.equal(Sources.validMusicSources({ shown: [], custom: [{ id: 'custom-a', name: 'X', target: 'rm -rf ~' }] }), false);
  assert.equal(Sources.validMusicSources({ shown: [], custom: [{ id: 'evil', name: 'X', target: 'deezer' }] }), false);
  assert.equal(Sources.validMusicSources({ shown: [], custom: [{ id: 'custom-a', name: ' ', target: 'deezer' }] }), false);
  const many = Array.from({ length: Sources.CUSTOM_MAX + 1 }, (_, i) => ({ id: `custom-${i}`, name: 'X', target: 'deezer' }));
  assert.equal(Sources.validMusicSources({ shown: [], custom: many }), false);
});

test('validTarget takes a web link or an app id, nothing else', () => {
  for (const good of ['https://www.deezer.com', 'http://x.y/z', 'deezer', 'dev.aunetx.deezer', 'spotify.desktop'])
    assert.equal(Sources.validTarget(good), true, good);
  for (const bad of ['', '   ', 'javascript:alert(1)', 'file:///etc/passwd', 'a b', "x'; rm -rf ~", '$(id)', '-flag'])
    assert.equal(Sources.validTarget(bad), false, bad);
});

test('launchArgv tries the apps, then the web player, with every word quoted', () => {
  const spotify = Sources.PRESETS.find(preset => preset.id === 'spotify');
  assert.deepEqual(Sources.launchArgv(spotify), ['sh', '-c',
    "gtk-launch 'spotify' 2>/dev/null || gtk-launch 'com.spotify.Client' 2>/dev/null || exec xdg-open 'https://open.spotify.com'"]);
  const soundcloud = Sources.PRESETS.find(preset => preset.id === 'soundcloud');
  assert.deepEqual(Sources.launchArgv(soundcloud), ['xdg-open', 'https://soundcloud.com']);
  assert.equal(Sources.launchArgv(Sources.PRESETS[0])[0], 'sh');
  assert.deepEqual(Sources.launchArgv(null), []);
  const link = { id: 'custom-a', apps: [], url: "https://x.example/it's" };
  assert.deepEqual(Sources.launchArgv(link), ['xdg-open', "https://x.example/it's"]);
  const quoted = Sources.launchArgv({ id: 'custom-b', apps: ['app'], url: "https://x.example/it's" });
  assert.equal(quoted[2], "gtk-launch 'app' 2>/dev/null || exec xdg-open 'https://x.example/it'\\''s'");
});

test('adding, showing and removing a source', () => {
  const start = Sources.sourceSettings({});
  assert.equal(Sources.withCustom(start, '', 'deezer'), null);
  assert.equal(Sources.withCustom(start, 'Bad', 'not a target'), null);
  const added = Sources.withCustom(start, '  Radio  ', 'https://radio.example/', 36);
  assert.deepEqual(added.custom, [{ id: 'custom-10', name: 'Radio', target: 'https://radio.example/' }]);
  assert.deepEqual(added.shown, ['local', 'spotify', 'youtube-music', 'custom-10']);
  assert.ok(Sources.validMusicSources(added));
  const again = Sources.withCustom(added, 'Radio 2', 'deezer', 36);
  assert.equal(again.custom[1].id, 'custom-10-1');
  const hidden = Sources.withShown(again, 'spotify', false);
  assert.deepEqual(hidden.shown, ['local', 'youtube-music', 'custom-10', 'custom-10-1']);
  assert.deepEqual(Sources.withShown(hidden, 'spotify', true).shown.at(-1), 'spotify');
  const removed = Sources.withoutCustom(again, 'custom-10');
  assert.deepEqual(removed.custom.map(item => item.id), ['custom-10-1']);
  assert.ok(!removed.shown.includes('custom-10'));
});

test('the last song is kept, read back and keyed', () => {
  const player = { title: 'Song', artist: 'Band', album: 'LP', artUrl: 'https://i/a.jpg', url: '', name: 'spotify',
    identity: 'Spotify', playback: 'paused', positionMicros: 83_400_000, lengthMicros: 200_000_000 };
  const record = Sources.lastPlayedFrom(player, 1000);
  assert.equal(record.positionSeconds, 83);
  assert.equal(record.paused, true);
  assert.equal(Sources.lastPlayedFrom({ title: '' }), null);
  assert.deepEqual(Sources.parseLastPlayed(JSON.stringify(record)), record);
  assert.equal(Sources.parseLastPlayed('{'), null);
  assert.equal(Sources.parseLastPlayed('{"title":3}'), null);
  // A playing song's moving place does not count; a pause somewhere else does.
  const playing = Object.assign({}, record, { paused: false });
  assert.equal(Sources.lastPlayedKey(playing), Sources.lastPlayedKey(Object.assign({}, playing, { positionSeconds: 99 })));
  assert.notEqual(Sources.lastPlayedKey(record), Sources.lastPlayedKey(Object.assign({}, record, { positionSeconds: 99 })));
  assert.equal(Sources.lastPlayedDetail(record), 'Band · stopped at 1:23');
  assert.equal(Sources.lastPlayedDetail(playing), 'Band');
  assert.equal(Sources.lastPlayedDetail(record, (source, args) => source === 'stopped at {time}' ? `paused ${args.time}` : source), 'Band · paused 1:23');
});

test('a tab that only made a sound is not the last song', () => {
  const ping = { title: 'Chat', artist: '', name: 'firefox.instance_1_7', playback: 'playing' };
  assert.equal(Sources.lastPlayedFrom(ping), null);
  assert.equal(Sources.parseLastPlayed(JSON.stringify({ title: 'Chat', name: 'firefox.instance_1_7' })), null);
  assert.equal(Sources.lastPlayedFrom(Object.assign({}, ping, { artist: 'Band' })).artist, 'Band');
  assert.equal(Sources.lastPlayedFrom({ title: 'Song', artist: '', name: 'mpv' }).title, 'Song');
  assert.equal(Sources.lastPlayedFrom({ title: 'Ding', artist: 'App', name: 'spotify', lengthMicros: 4e6 }), null);
});

test('the last song finds its way back', () => {
  const spotify = Sources.resumePlan({ name: 'spotify', url: '' });
  assert.equal(spotify.kind, 'app');
  assert.equal(spotify.source.id, 'spotify');
  assert.equal(spotify.player, 'spotify');
  assert.equal(Sources.sourceOfPlayer('tidal-hifi.instance_2_14').id, 'tidal');
  assert.deepEqual(Sources.resumePlan({ name: 'firefox.instance_1_7', url: 'https://music.youtube.com/watch?v=x' }),
    { kind: 'open', source: null, player: '', argv: ['xdg-open', 'https://music.youtube.com/watch?v=x'] });
  assert.equal(Sources.resumePlan({ name: 'mpv', url: 'javascript:x' }), null);
  assert.equal(Sources.resumePlan(null), null);
});

test('config keeps a valid musicSources and refuses a broken one', () => {
  const good = { musicSources: { shown: ['deezer'], custom: [] } };
  const parsed = parseDocument('interface', JSON.stringify(good));
  assert.equal(parsed.ok, true);
  assert.deepEqual(parsed.value.musicSources, good.musicSources);
  assert.equal(parseDocument('interface', JSON.stringify({ musicSources: { shown: ['nope'] } })).ok, false);
});
