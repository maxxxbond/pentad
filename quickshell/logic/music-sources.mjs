// Where music comes from when nothing plays: the idle player offers these sources and resumes the
// song that played last (services/Media.qml lastPlayed). Every source is either one of the presets
// below or one the user added in Settings → Sound → Player with a name and an app or a link.
//
// interface.musicSources = { shown: [id, ...] in the card's order, custom: [{ id, name, target }] }.
// Without it, the older switches interface.idleSpotify / idleYouTubeMusic decide.

// `apps` are desktop entry ids tried in turn (native, then Flatpak), `url` the web player that opens
// when none is installed, `players` the MPRIS names the service's player uses, so the song that
// played last finds its source again. `mark` names a file in assets/icons/music-sources (brand marks,
// Simple Icons, CC0) or, for the local player, a Material icon.
export const PRESETS = Object.freeze([
  Object.freeze({ id: 'local', name: 'Music', mark: 'material/media/music-note', apps: [], url: '', players: [] }),
  Object.freeze({ id: 'spotify', name: 'Spotify', mark: 'music-sources/spotify', apps: ['spotify', 'com.spotify.Client'],
    url: 'https://open.spotify.com', players: ['spotify'] }),
  Object.freeze({ id: 'youtube-music', name: 'YouTube Music', mark: 'music-sources/youtubemusic',
    apps: ['youtube-music', 'com.github.th_ch.youtube_music'], url: 'https://music.youtube.com', players: ['youtube-music', 'YoutubeMusic'] }),
  Object.freeze({ id: 'deezer', name: 'Deezer', mark: 'music-sources/deezer', apps: ['deezer', 'dev.aunetx.deezer'],
    url: 'https://www.deezer.com', players: ['deezer'] }),
  Object.freeze({ id: 'tidal', name: 'Tidal', mark: 'music-sources/tidal', apps: ['tidal-hifi', 'com.mastermindzh.tidal-hifi'],
    url: 'https://listen.tidal.com', players: ['tidal-hifi', 'tidal'] }),
  Object.freeze({ id: 'soundcloud', name: 'SoundCloud', mark: 'music-sources/soundcloud', apps: [],
    url: 'https://soundcloud.com', players: [] }),
  Object.freeze({ id: 'apple-music', name: 'Apple Music', mark: 'music-sources/applemusic', apps: ['cider', 'sh.cider.Cider'],
    url: 'https://music.apple.com', players: ['cider'] }),
  Object.freeze({ id: 'bandcamp', name: 'Bandcamp', mark: 'music-sources/bandcamp', apps: [],
    url: 'https://bandcamp.com', players: [] }),
]);
export const CUSTOM_MAX = 12;
const NAME_MAX = 40;
const TARGET_MAX = 512;
const CUSTOM_MARK = 'material/media/queue-music';

const presetById = id => PRESETS.find(preset => preset.id === id) || null;
const isWebLink = target => /^https?:\/\/\S+$/i.test(target);
// A desktop entry id: letters, digits, dots, dashes and underscores, as gtk-launch takes it.
const isAppId = target => /^[A-Za-z0-9][A-Za-z0-9._-]*$/.test(target) && target.length <= 255;

export function validTarget(target) {
  const value = typeof target === 'string' ? target.trim() : '';
  return value.length > 0 && value.length <= TARGET_MAX && (isWebLink(value) || isAppId(value.replace(/\.desktop$/, '')));
}

export function validMusicSources(value) {
  if (!value || typeof value !== 'object' || Array.isArray(value)) return false;
  const custom = value.custom === undefined ? [] : value.custom;
  if (!Array.isArray(custom) || custom.length > CUSTOM_MAX) return false;
  const ids = new Set();
  for (const item of custom) {
    if (!item || typeof item !== 'object') return false;
    if (typeof item.id !== 'string' || !/^custom-[a-z0-9-]{1,40}$/.test(item.id) || ids.has(item.id)) return false;
    if (typeof item.name !== 'string' || !item.name.trim() || item.name.length > NAME_MAX) return false;
    if (!validTarget(item.target)) return false;
    ids.add(item.id);
  }
  if (!Array.isArray(value.shown)) return false;
  const seen = new Set();
  for (const id of value.shown) {
    if (typeof id !== 'string' || seen.has(id) || (!presetById(id) && !ids.has(id))) return false;
    seen.add(id);
  }
  return true;
}

// The stored choice, or the one the older switches stand for.
export function sourceSettings(interfaceDocument) {
  const doc = interfaceDocument && typeof interfaceDocument === 'object' ? interfaceDocument : {};
  if (validMusicSources(doc.musicSources))
    return { shown: doc.musicSources.shown.slice(), custom: (doc.musicSources.custom || []).map(item => Object.assign({}, item)) };
  const shown = ['local'];
  if (doc.idleSpotify !== false) shown.push('spotify');
  if (doc.idleYouTubeMusic !== false) shown.push('youtube-music');
  return { shown, custom: [] };
}

function customSource(item) {
  const target = item.target.trim();
  const web = isWebLink(target);
  return { id: item.id, name: item.name.trim(), mark: CUSTOM_MARK, apps: web ? [] : [target.replace(/\.desktop$/, '')],
    url: web ? target : '', players: [], custom: true };
}

// Every source Settings can list: the presets, then the user's own, each with `shown`.
export function allSources(interfaceDocument) {
  const settings = sourceSettings(interfaceDocument);
  return PRESETS.map(preset => Object.assign({}, preset, { shown: settings.shown.includes(preset.id) }))
    .concat(settings.custom.map(item => Object.assign(customSource(item), { shown: settings.shown.includes(item.id) })));
}

// What the idle player offers, in the user's order.
export function shownSources(interfaceDocument) {
  const all = allSources(interfaceDocument);
  return sourceSettings(interfaceDocument).shown.map(id => all.find(source => source.id === id)).filter(Boolean);
}

const quote = value => `'${String(value).replace(/'/g, `'\\''`)}'`;
// The command that opens a source: the local player is the app set for music files, else the Music
// folder; a service is its installed app, else its web player.
export function launchArgv(source) {
  if (!source) return [];
  if (source.id === 'local')
    return ['sh', '-c', 'app=$(xdg-mime query default audio/mpeg 2>/dev/null); if [ -n "$app" ]; then exec gtk-launch "${app%.desktop}"; fi; exec xdg-open "${XDG_MUSIC_DIR:-$HOME/Music}"'];
  const apps = (source.apps || []).filter(isAppId);
  if (!apps.length) return source.url ? ['xdg-open', source.url] : [];
  const tries = apps.map(app => `gtk-launch ${quote(app)} 2>/dev/null`);
  return ['sh', '-c', tries.join(' || ') + (source.url ? ` || exec xdg-open ${quote(source.url)}` : '')];
}

// The settings after a change, ready to store as interface.musicSources.
export function withShown(settings, id, shown) {
  const list = settings.shown.filter(item => item !== id);
  if (shown) list.push(id);
  return { shown: list, custom: settings.custom };
}
export function withCustom(settings, name, target, now = Date.now()) {
  const cleanName = String(name || '').trim().slice(0, NAME_MAX);
  const cleanTarget = String(target || '').trim();
  if (!cleanName || !validTarget(cleanTarget) || settings.custom.length >= CUSTOM_MAX) return null;
  let id = `custom-${Math.abs(Math.floor(now)).toString(36)}`;
  while (settings.custom.some(item => item.id === id)) id += '-1';
  return { shown: settings.shown.concat([id]), custom: settings.custom.concat([{ id, name: cleanName, target: cleanTarget }]) };
}
export function withoutCustom(settings, id) {
  return { shown: settings.shown.filter(item => item !== id), custom: settings.custom.filter(item => item.id !== id) };
}

// The player name without its instance suffix (firefox.instance_1_23 → firefox).
const baseName = name => String(name || '').replace(/\.instance[_0-9]*$/i, '').toLowerCase();

// A browser announces every tab that makes a sound, a chat's ping included, under the tab's title.
const BROWSERS = /^(firefox|librewolf|zen|floorp|waterfox|chromium|chrome|google-chrome|brave|vivaldi|opera|edge|microsoft-edge|epiphany|plasma-browser-integration)/;
export const SONG_MIN_SECONDS = 30;
// Whether what played could be a song worth offering again: not a sound shorter than half a minute,
// and from a browser only what names its artist, as music and video sites do.
export function worthKeeping(record) {
  if (!record || !record.title) return false;
  if (record.lengthSeconds >= 0 && record.lengthSeconds < SONG_MIN_SECONDS) return false;
  return !!record.artist || !BROWSERS.test(baseName(record.name));
}

// The song that played last, as Media.qml keeps it: enough to show it and to start it again.
export function lastPlayedFrom(player, now = Date.now()) {
  if (!player || !player.title) return null;
  const record = {
    title: String(player.title), artist: String(player.artist || ''), album: String(player.album || ''),
    artUrl: String(player.artUrl || ''), url: String(player.url || ''), name: String(player.name || ''),
    identity: String(player.identity || ''), paused: player.playback === 'paused',
    positionSeconds: Number.isFinite(player.positionMicros) ? Math.max(0, Math.floor(player.positionMicros / 1e6)) : -1,
    lengthSeconds: Number.isFinite(player.lengthMicros) ? Math.max(0, Math.floor(player.lengthMicros / 1e6)) : -1,
    at: Math.floor(now),
  };
  return worthKeeping(record) ? record : null;
}
export function parseLastPlayed(text) {
  try {
    const value = JSON.parse(String(text || ''));
    if (!value || typeof value !== 'object' || typeof value.title !== 'string' || !value.title) return null;
    const str = key => typeof value[key] === 'string' ? value[key].slice(0, 2048) : '';
    const num = key => Number.isFinite(value[key]) ? Math.floor(value[key]) : -1;
    const record = { title: str('title'), artist: str('artist'), album: str('album'), artUrl: str('artUrl'), url: str('url'),
      name: str('name'), identity: str('identity'), paused: value.paused === true, positionSeconds: num('positionSeconds'),
      lengthSeconds: num('lengthSeconds'), at: num('at') };
    // A record kept before this rule may be a tab's ping.
    return worthKeeping(record) ? record : null;
  } catch (error) { return null; }
}
// Worth writing down again: another song or player, or a pause at another place.
export function lastPlayedKey(record) {
  return record ? JSON.stringify([record.name, record.title, record.artist, record.album,
    record.paused ? record.positionSeconds : -1]) : '';
}

// Which source the last song came from: a preset whose player name matches, else none.
export function sourceOfPlayer(name) {
  const base = baseName(name);
  if (!base) return null;
  return PRESETS.find(preset => preset.players.some(player => player.toLowerCase() === base)) || null;
}

// How the last song starts again: through its source's app (Media.qml then presses play once the
// player shows up), else by opening its own file or link. null when there is no way back.
export function resumePlan(record) {
  if (!record) return null;
  const source = sourceOfPlayer(record.name);
  if (source && source.apps.length) return { kind: 'app', source, player: baseName(record.name), argv: launchArgv(source) };
  if (/^(file|https?):\/\//i.test(record.url)) return { kind: 'open', source, player: '', argv: ['xdg-open', record.url] };
  return null;
}

// The card's line under the title: the artist, and where the song stopped when it was paused there (a
// player that closed while playing left no reliable place).
export function lastPlayedDetail(record, text = source => source) {
  if (!record) return '';
  const parts = [];
  if (record.artist) parts.push(record.artist);
  if (record.paused && record.positionSeconds > 0) {
    const m = Math.floor(record.positionSeconds / 60), s = record.positionSeconds % 60;
    const time = `${m}:${String(s).padStart(2, '0')}`;
    parts.push(String(text('stopped at {time}', { time })).replace('{time}', time));
  }
  return parts.join(' · ');
}
