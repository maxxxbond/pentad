// The firewall as tools/pentad_firewall.py reports it, for Settings → Network → Firewall and the cards
// a closed firewall would break (the phone on the send card). Qt-free.

// Programs people let in by name instead of by port. `service` is a firewalld service, shown only
// when this firewalld knows it; `ports` are opened as plain ports where firewalld has no service.
// Labels and help are English source strings; the view translates them.
export const APPS = Object.freeze([
  { id: 'kdeconnect', label: 'KDE Connect', help: 'Phone', service: 'kdeconnect', icon: 'material/devices/smartphone-symbolic.svg' },
  { id: 'localsend', label: 'LocalSend', help: 'Sending files', ports: ['53317/tcp', '53317/udp'], icon: 'material/notifications/send-symbolic.svg' },
  { id: 'syncthing', label: 'Syncthing', help: 'Folder sync', service: 'syncthing', icon: 'material/activity/sync-symbolic.svg' },
  { id: 'ssh', label: 'SSH', help: 'Signing in to this computer', service: 'ssh', icon: 'material/tools/key-symbolic.svg' },
  { id: 'steam-streaming', label: 'Steam Remote Play', help: 'Games on other devices', service: 'steam-streaming', icon: 'material/activity/sports-esports-symbolic.svg' },
  { id: 'steam-lan-transfer', label: 'Steam local transfer', help: 'Game files from this network', service: 'steam-lan-transfer', icon: 'material/activity/download-symbolic.svg' },
  { id: 'spotify-sync', label: 'Spotify Connect', help: 'Music from other devices', service: 'spotify-sync', icon: 'material/media/music-note-symbolic.svg' },
  { id: 'mdns', label: 'Network discovery', help: 'Printers and nearby devices', service: 'mdns', icon: 'material/network/lan-symbolic.svg' },
]);
// The two kinds of network the page offers; firewalld zones of the same names.
export const ZONES = Object.freeze(['home', 'public']);
// Rules every firewalld zone starts with that are not worth listing as the user's own.
const BUILT_IN = Object.freeze(['dhcpv6-client']);
const PORT = /^(\d{1,5})(?:-(\d{1,5}))?\/(tcp|udp)$/;

function words(value) {
  return Array.isArray(value) ? value.filter(item => typeof item === 'string' && item !== '') : [];
}

// The helper's status reply as a state: unavailable (no reply), missing (no firewalld), stopped, or
// running with the zone of the current connection and what that zone lets in.
export function parseStatus(reply) {
  if (!reply || reply.ok !== true) return { kind: 'unavailable', reason: reply && typeof reply.reason === 'string' ? reply.reason : 'io' };
  if (reply.installed !== true) return { kind: 'missing' };
  if (reply.running !== true) return { kind: 'stopped', enabled: reply.enabled === true };
  return {
    kind: 'running',
    enabled: reply.enabled === true,
    zone: typeof reply.zone === 'string' ? reply.zone : '',
    interface: typeof reply.interface === 'string' ? reply.interface : '',
    connection: typeof reply.connection === 'string' ? reply.connection : '',
    // False when reading the zone's rules would ask for a password; services and ports are then
    // unknown, not empty, so nothing is reported as blocked or allowed.
    rules: reply.rules !== false,
    services: reply.rules === false ? [] : words(reply.services),
    ports: reply.rules === false ? [] : words(reply.ports).filter(port => PORT.test(port)),
    available: words(reply.available),
  };
}

export function app(id) {
  return APPS.find(item => item.id === id) || null;
}

// Apps this firewalld can name; port-based ones always can.
export function apps(state) {
  if (!state || state.kind !== 'running') return [];
  return APPS.filter(item => !item.service || state.available.indexOf(item.service) >= 0);
}

export function allowed(entry, state) {
  if (!entry || !state || state.kind !== 'running' || state.rules === false) return false;
  if (entry.service) return state.services.indexOf(entry.service) >= 0;
  return entry.ports.every(port => state.ports.indexOf(port) >= 0);
}

export function allowedCount(state) {
  return apps(state).filter(item => allowed(item, state)).length + otherRules(state).length;
}

// True when a running firewall keeps the app out on the current network.
export function blocks(state, id) {
  const entry = app(id);
  return !!entry && !!state && state.kind === 'running' && state.rules !== false && apps(state).indexOf(entry) >= 0 && !allowed(entry, state);
}

// 'home' or 'public' when the connection sits in one of those zones, else ''.
export function zoneChoice(state) {
  return state && state.kind === 'running' && ZONES.indexOf(state.zone) >= 0 ? state.zone : '';
}

// What the zone lets in besides the listed apps: services and ports someone opened by hand.
// Each rule is { kind: 'service' | 'port', value }.
export function otherRules(state) {
  if (!state || state.kind !== 'running' || state.rules === false) return [];
  const listed = apps(state);
  const services = state.services.filter(name => BUILT_IN.indexOf(name) < 0 && !listed.some(item => item.service === name));
  const ports = state.ports.filter(port => !listed.some(item => item.ports && item.ports.indexOf(port) >= 0));
  return services.map(value => ({ kind: 'service', value })).concat(ports.map(value => ({ kind: 'port', value })));
}

// A port the user typed ("8080" or "3000-3010") with the protocol choice ('tcp', 'udp', 'both') as
// firewalld ports, or null when it is not a port.
export function parsePort(text, protocol) {
  const match = /^\s*(\d{1,5})(?:\s*-\s*(\d{1,5}))?\s*$/.exec(String(text || ''));
  if (!match) return null;
  const low = Number(match[1]);
  const high = match[2] ? Number(match[2]) : low;
  if (low < 1 || high > 65535 || high < low) return null;
  const range = high === low ? String(low) : `${low}-${high}`;
  const protocols = protocol === 'tcp' ? ['tcp'] : protocol === 'udp' ? ['udp'] : ['tcp', 'udp'];
  return protocols.map(name => `${range}/${name}`);
}

// Failure reasons from the helper as English source strings.
export function errorText(reason) {
  switch (reason) {
  case 'denied': return 'The password was not accepted.';
  case 'timeout': return 'The firewall did not answer in time.';
  case 'not-running': return 'The firewall is off.';
  case 'no-connection': return 'There is no network connection to set.';
  case 'invalid-port': return 'Enter a port from 1 to 65535, or a range like 3000-3010.';
  case 'unavailable': return 'The firewall cannot be reached.';
  case 'preview': return 'Not available in preview.';
  case 'safe-mode': return 'Not available in safe mode.';
  default: return 'The firewall did not take the change.';
  }
}

// A sample for preview mode and fixtures.
export function sampleState() {
  return parseStatus({ ok: true, installed: true, running: true, enabled: true, zone: 'home', interface: 'eth0',
    connection: 'Wired connection', services: ['dhcpv6-client', 'kdeconnect', 'ssh', 'mdns'], ports: ['53317/tcp', '53317/udp', '8080/tcp'],
    available: ['kdeconnect', 'ssh', 'mdns', 'syncthing', 'steam-streaming', 'spotify-sync'] });
}
