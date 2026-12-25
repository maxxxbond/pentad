// Sound profiles: what plays where, how loud and through which equalizer preset while a game or a
// call runs, or while the person chose one. Settings live in the sound document beside the filters
// (sound-filters.mjs); services/SoundProfiles.qml carries the plans out.
import { isVoiceApp } from './sound-mix.mjs';

// In order of weight: a call during a game sounds like a call.
export const profileKinds = Object.freeze(['call', 'game', 'music']);
export const profileInfo = Object.freeze({
  music: { label: 'Music', icon: 'media/music-note' },
  game: { label: 'Games', icon: 'activity/sports-esports' },
  call: { label: 'Calls', icon: 'devices/headset-mic' },
});

// How long a change must last before the sound follows it: apps open and close their microphone
// while a call connects.
export const START_MS = 1000;
export const END_MS = 4000;

// '' and -1 leave the output, the equalizer and the volume as they are.
const emptyProfile = Object.freeze({ output: '', outputLabel: '', preset: '', volume: -1 });
export const profileDefaults = Object.freeze({ auto: true, music: emptyProfile, game: emptyProfile, call: emptyProfile });

const object = value => value !== null && typeof value === 'object' && !Array.isArray(value);
const line = (value, length) => (typeof value === 'string' && value.length <= length && !/[\u0000-\u001f]/.test(value) ? value : '');

export function parseProfiles(input, presetIds) {
  const source = object(input) ? input : {};
  const result = { auto: source.auto !== false };
  for (const kind of profileKinds) {
    const given = object(source[kind]) ? source[kind] : {};
    const output = line(given.output, 300);
    result[kind] = {
      output,
      outputLabel: output ? line(given.outputLabel, 200) : '',
      preset: presetIds.includes(given.preset) ? given.preset : '',
      volume: typeof given.volume === 'number' && given.volume >= 0 && given.volume <= 1 ? Math.round(given.volume * 100) / 100 : -1,
    };
  }
  return result;
}

export const changesSomething = profile => !!profile && (profile.output !== '' || profile.preset !== '' || profile.volume >= 0);

const browsers = ['firefox', 'librewolf', 'zen', 'zen-bin', 'floorp', 'chrome', 'google-chrome', 'chromium', 'brave', 'vivaldi', 'vivaldi-bin', 'opera', 'msedge'];
// A call is a voice app or a browser that listens to the microphone. Recorders and dictation are not.
// `apps` come from services/Audio.qml microphoneState().
export function inCall(apps) {
  return (Array.isArray(apps) ? apps : []).some(app => app && (isVoiceApp(app.key) || browsers.includes(String(app.key || '').toLowerCase())));
}

// What the computer is doing, as the weightiest profile that changes something.
export function detectedProfile(profiles, playing, calling) {
  if (!profiles || !profiles.auto) return '';
  if (calling && changesSomething(profiles.call)) return 'call';
  return playing && changesSomething(profiles.game) ? 'game' : '';
}

// The profile in force. A profile chosen by hand wins over what already ran when it was chosen
// (`over`); a game or a call that starts later takes over and gives it back at its end.
export function activeProfile(profiles, detected, chosen, over) {
  const picked = profiles && changesSomething(profiles[chosen]) ? chosen : '';
  return detected && (!picked || detected !== over) ? detected : picked;
}

const near = (a, b) => Math.abs(a - b) < 0.015;

// The steps from the sound as it is to the profile, and what to put back later.
// `held` is the previous plan's `held` (null without one); `now` is { output, volumes } with the
// default output's node name and every connected output's volume by name. Whatever the person
// changed in the meantime stays as they left it.
export function planProfile(held, kind, profile, now) {
  const has = name => Object.prototype.hasOwnProperty.call(now.volumes, name);
  const steps = [];
  let home = now.output;
  let restore = null;
  if (held) {
    if (held.output && held.output.set === now.output && has(held.output.before)) home = held.output.before;
    if (held.volume && held.volume.device === now.output && near(now.volumes[now.output], held.volume.set)) restore = held.volume.before;
  }
  const target = profile && profile.output && has(profile.output) ? profile.output : home;
  const wanted = profile ? profile.volume : -1;
  const before = target === now.output && restore !== null ? restore : now.volumes[target];
  // A device left behind gets its own volume back while it is still the one in use.
  if (restore !== null && (target !== now.output || wanted < 0)) steps.push({ kind: 'volume', value: restore });
  if (target !== now.output) steps.push({ kind: 'output', name: target });
  if (wanted >= 0 && (target !== now.output || !near(now.volumes[target], wanted))) steps.push({ kind: 'volume', value: wanted });
  return { steps, held: kind ? {
    kind,
    output: target !== home ? { set: target, before: home } : null,
    volume: wanted >= 0 ? { device: target, set: wanted, before } : null,
  } : null };
}

const english = (source, args) => String(source).replace(/\{(\w+)\}/g, (match, key) => (args && args[key] !== undefined ? args[key] : match));

export function profileSummary(profile, presets, text = english) {
  const preset = presets.find(item => item.id === profile.preset);
  const parts = [];
  if (profile.output) parts.push(profile.outputLabel || profile.output);
  if (preset) parts.push(text(preset.label));
  if (profile.volume >= 0) parts.push(`${Math.round(profile.volume * 100)}%`);
  return parts.length ? parts.join(' · ') : text('Changes nothing yet');
}
