// The island's sound mix: the playing applications sorted into a few roles (the game, voice chat,
// music), one level per role, and the output device each role plays on. Streams come from
// services/Audio.qml playbackStreams(); games from services/GameMode.qml audioGames.

export const mixRoles = Object.freeze(['game', 'voice', 'music']);

// Voice chat and music players, matched on a stream's application name and process binary. Lower
// case words; a word matches at a word boundary, so "discord" also covers "discord-canary".
const voiceApps = ['discord', 'vesktop', 'webcord', 'legcord', 'armcord', 'dorion', 'teamspeak', 'ts3client',
  'mumble', 'zoom', 'skype', 'jitsi', 'element', 'nheko', 'signal', 'telegram', 'whatsapp', 'revolt', 'guilded'];
const musicApps = ['spotify', 'spot', 'tidal', 'deezer', 'cider', 'youtube music', 'youtube-music', 'feishin',
  'sonixd', 'supersonic', 'amberol', 'rhythmbox', 'lollypop', 'elisa', 'strawberry', 'clementine', 'audacious',
  'deadbeef', 'cmus', 'mpd', 'quodlibet', 'g4music', 'gapless', 'tauon', 'euphonica', 'harmonoid', 'kew',
  'ncspot', 'spotify_player', 'termusic', 'musikcube', 'plexamp', 'nuclear', 'mousai', 'shortwave'];

const words = list => new RegExp(`(^|[^a-z0-9])(${list.map(item => item.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')).join('|')})([^a-z0-9]|$)`);
const voicePattern = words(voiceApps);
const musicPattern = words(musicApps);

const lower = value => String(value || '').trim().toLowerCase();
// "Game.exe" and "game" name the same program.
const program = value => lower(value).replace(/\.exe$/, '');
// Whether a program's name is one of a voice chat.
export const isVoiceApp = name => voicePattern.test(program(name));

// The role of one playing stream: 'game', 'voice', 'music' or '' (anything else, such as a browser
// or a notification sound). `games` lists the games game mode knows ({ key, title, pid }).
export function streamRole(stream, games = []) {
  if (!stream || typeof stream !== 'object') return '';
  const role = lower(stream.mediaRole);
  const pid = Number(stream.processId);
  const binary = program(stream.binary);
  const app = program(stream.appName);
  const list = Array.isArray(games) ? games : [];
  if (list.some(game => game && ((Number.isInteger(pid) && pid > 0 && Number(game.pid) === pid)
    || (binary && program(game.key) === binary) || (app && (program(game.key) === app || lower(game.title) === app)))))
    return 'game';
  if (role === 'game') return 'game';
  if (role === 'communication' || role === 'phone') return 'voice';
  const names = `${app} ${binary}`;
  if (voicePattern.test(names)) return 'voice';
  if (role === 'music') return 'music';
  if (musicPattern.test(names)) return 'music';
  return '';
}

const level = stream => Math.max(0, Math.min(1, Number(stream.pendingVolume ? stream.requestedVolume : stream.volume) || 0));

// One row per role that has a stream, in mixRoles order:
// { role, ids, apps (distinct application names), volume (the loudest stream), muted (all muted),
//   outputId (the device every stream plays on, '' when they differ or are not linked yet),
//   mixed (the streams play on different devices), pending }.
export function mixGroups(streams, games = []) {
  const list = Array.isArray(streams) ? streams : [];
  const groups = [];
  for (const role of mixRoles) {
    const members = list.filter(stream => stream && streamRole(stream, games) === role);
    if (!members.length) continue;
    const apps = [];
    for (const stream of members) {
      const name = String(stream.appName || stream.label || '').trim();
      if (name && !apps.includes(name)) apps.push(name);
    }
    const outputs = [...new Set(members.map(stream => String(stream.outputId || '')).filter(Boolean))];
    groups.push({
      role,
      ids: members.map(stream => String(stream.id)),
      apps,
      volume: Math.max(...members.map(level)),
      muted: members.every(stream => !!stream.muted),
      outputId: outputs.length === 1 ? outputs[0] : '',
      mixed: outputs.length > 1,
      pending: members.some(stream => !!stream.pendingVolume || !!stream.pendingMute || !!stream.pendingOutput)
    });
  }
  return groups;
}

// The streams whose mute must flip so the whole role ends up muted (when any stream still plays) or
// playing (when every stream is muted).
export function muteTargets(group, streams) {
  if (!group || !Array.isArray(group.ids)) return [];
  const members = (Array.isArray(streams) ? streams : []).filter(stream => stream && group.ids.includes(String(stream.id)));
  const mute = !members.every(stream => !!stream.muted);
  return members.filter(stream => !!stream.muted !== mute).map(stream => String(stream.id));
}

// The output device after `outputId` in `outputs` (services/Audio.qml devices), wrapping around;
// the first device when `outputId` is not among them. '' without devices.
export function nextOutput(outputs, outputId, step = 1) {
  const list = Array.isArray(outputs) ? outputs.filter(output => output && output.id) : [];
  if (!list.length) return '';
  const index = list.findIndex(output => String(output.id) === String(outputId));
  if (index < 0) return String(list[0].id);
  const next = ((index + Math.trunc(step || 1)) % list.length + list.length) % list.length;
  return String(list[next].id);
}

const nodeIdPattern = /^[0-9]{1,10}$/;

// The pw-metadata command that sends one stream to a device. WirePlumber moves the stream when the
// default metadata names a target for it, and remembers the choice for that application. Sending a
// stream to the default device clears the target instead, so it follows the default again. Returns
// null for an id or name that cannot be one.
export function routeCommand(streamNodeId, deviceName, toDefault = false) {
  const id = String(streamNodeId || '');
  if (!nodeIdPattern.test(id)) return null;
  if (toDefault) return ['pw-metadata', '-n', 'default', '-d', id, 'target.object'];
  const name = String(deviceName || '');
  if (!name || name.length > 512 || /[\u0000-\u001f]/.test(name)) return null;
  return ['pw-metadata', '-n', 'default', id, 'target.object', name];
}

const roleIcons = Object.freeze({
  game: 'activity/sports-esports',
  voice: 'devices/headset-mic',
  music: 'media/music-note',
});

const english = source => String(source);

// What a row shows: a Material icon under assets/icons/material/, the role's name and the
// applications in it.
export function groupPresentation(group, text = english) {
  if (!group) return null;
  const titles = { game: text('Game'), voice: text('Voice chat'), music: text('Music') };
  return { icon: roleIcons[group.role] || 'volume-up', title: titles[group.role] || text('Sound'),
    detail: group.apps.join(', ') };
}
