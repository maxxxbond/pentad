import { formatPlayerName } from './artwork.mjs';

const clean = value => String(value || '').replace(/[\x00-\x1f\x7f]+/g, ' ').trim();
const fold = value => value.toLowerCase();

// Positions and track metadata change often. A source label depends only on the source's identity.
export function sourceLabels(players) {
  const entries = (Array.isArray(players) ? players : []).map(player => {
    const id = String(player.id || '');
    const name = clean(player.name);
    const identity = clean(player.identity);
    const family = formatPlayerName(name) || identity || id;
    // Opaque MPRIS instance or process suffixes do not describe the browser profile.
    const reported = identity && fold(identity) !== fold(family) ? identity : /\s/.test(name) ? name : '';
    return { id, family, reported, label: family };
  });
  const groups = new Map();
  for (const entry of entries) {
    const key = fold(entry.family);
    if (!groups.has(key)) groups.set(key, []);
    groups.get(key).push(entry);
  }
  for (const group of groups.values()) {
    if (group.length < 2) continue;
    // Only the fallback order is sorted. Keep the provider's source order for cycling and listing.
    const byId = group.slice().sort((a, b) => a.id < b.id ? -1 : a.id > b.id ? 1 : 0);
    const candidates = byId.map(entry => {
      const signature = fold(entry.reported);
      return signature ? (signature.startsWith(fold(entry.family)) ? entry.reported : `${entry.family} · ${entry.reported}`) : '';
    });
    const known = new Set(candidates.filter(label => label && candidates.filter(peer => fold(peer) === fold(label)).length === 1).map(fold));
    const reserved = new Set(known);
    for (const [index, entry] of byId.entries()) {
      const candidate = candidates[index];
      if (known.has(fold(candidate))) {
        entry.label = candidate;
        continue;
      }
      let suffix = index + 1;
      do { entry.label = `${entry.family} · ${suffix++}`; } while (reserved.has(fold(entry.label)));
      reserved.add(fold(entry.label));
    }
  }
  return entries.map(({id, label}) => ({id, label}));
}
