// The inspector returns FFmpeg's absolute stream index and the audio-only ordinal used by Qt.
// Never infer a source from its position: a legacy track can already contain a mix.
export function readTracks(value) {
  if (!Array.isArray(value)) return null;
  const seen = new Set(), ordinals = new Set(), result = [];
  for (const track of value) {
    if (!track || !Number.isInteger(track.index) || track.index < 0 || seen.has(track.index)
        || !Number.isInteger(track.ordinal) || track.ordinal < 0 || ordinals.has(track.ordinal)) return null;
    seen.add(track.index); ordinals.add(track.ordinal);
    result.push({index: track.index, ordinal: track.ordinal, isDefault: track.default === true, role: ['mic', 'system', 'game'].includes(track.role) ? track.role : ''});
  }
  return result.sort((a, b) => a.ordinal - b.ordinal);
}
export function trackName(track, t) {
  return track.role === 'mic' ? t('Microphone') : track.role === 'game' ? t('Game audio') :
    track.role === 'system' ? t('System audio') : t('Audio track {number}', {number: track.ordinal + 1});
}
export function trackNote(tracks) {
  if (!tracks.length) return 'This file has no audio tracks.';
  if (tracks.length === 1 && !tracks[0].role) return 'One audio track. Its sources cannot be edited separately.';
  if (tracks.length > 1 && tracks.some(track => !track.role))
    return tracks.some(track => !!track.role) ? 'Unidentified tracks start muted.' : 'Track sources are unknown. Only the default track starts on.';
  if (tracks.every(track => track.role === 'game' || track.role === 'system')) return 'No separate microphone track in this file.';
  return '';
}
// Only documented sources are enabled together. Do not mix secondary/foreign-language streams
// or commentary into an export merely because the file contains a second audio track.
export function initialLevels(tracks) {
  const hasRoles = tracks.some(track => !!track.role);
  const primary = tracks.find(track => track.isDefault) || tracks[0];
  const levels = {};
  for (const track of tracks) levels[track.index] = hasRoles ? Number(!!track.role) : Number(track === primary);
  return levels;
}
export function gainOf(levels, index) {
  const gain = levels[index];
  return typeof gain === 'number' && Number.isFinite(gain) ? Math.min(1, Math.max(0, gain)) : 1;
}
export function selection(tracks, levels) {
  return tracks.map(track => ({index: track.index, gain: gainOf(levels, track.index)}));
}
// No transcoding/temporary file for silence or for a single audible track.
export function route(tracks, levels) {
  const audible = tracks.filter(track => gainOf(levels, track.index) > 0);
  if (!audible.length) return {mode:'silent', ordinal:-1, gain:0};
  if (audible.length === 1) return {mode:'direct', ordinal:audible[0].ordinal, gain:gainOf(levels, audible[0].index)};
  return {mode:'mix', ordinal:0, gain:1};
}
