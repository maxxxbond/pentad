// The control centre's network page as an instrument: the connection's name and its two speeds on top,
// private networks (Tailscale and other VPN programs) and the connection check on demand. Pure helpers
// for features/system/NetworkInstrument.qml, PrivateNetworkPage.qml, NetworkDetailsPage.qml and
// services/NetworkRate.qml, services/PrivateNetworks.qml. `t(source, args)` is the shell's translation
// function; every string here is English source text.

// Seconds of speed history drawn under each reading.
export const historyLength = 60;

// Received and sent bytes of one interface from /proc/net/dev, or null when it is not listed.
export function interfaceBytes(text, name) {
  if (!name) return null;
  for (const line of String(text || '').split('\n')) {
    const match = /^\s*([^:]+):\s*(.*)$/.exec(line);
    if (!match || match[1].trim() !== name) continue;
    const values = match[2].trim().split(/\s+/).map(Number);
    if (values.length < 16 || values.some((value) => !Number.isFinite(value) || value < 0)) return null;
    return { received: values[0], sent: values[8] };
  }
  return null;
}

// A speed split into the number and its unit, in decimal units as browsers and speed tests show them:
// { number: "24.8", unit: "MB/s" }. Below 10 one decimal, above it whole numbers, so the width settles.
export function speedReading(bytesPerSecond) {
  if (!Number.isFinite(bytesPerSecond) || bytesPerSecond < 0) return { number: '–', unit: '' };
  const units = ['B/s', 'kB/s', 'MB/s', 'GB/s'];
  let value = bytesPerSecond, unit = 0;
  while (value >= 1000 && unit < units.length - 1) { value /= 1000; unit++; }
  const number = unit === 0 ? String(Math.round(value)) : value < 10 ? value.toFixed(1) : String(Math.round(value));
  return { number, unit: units[unit] };
}

// The history with one more reading, the oldest dropped past `limit`. A missing reading is kept as
// null so the line breaks instead of drawing a false zero.
export function pushHistory(history, value, limit = historyLength) {
  const next = (Array.isArray(history) ? history : []).concat([Number.isFinite(value) ? Math.max(0, value) : null]);
  return next.length > limit ? next.slice(next.length - limit) : next;
}

// The top of a sparkline: the largest reading, never below 1 kB/s so an idle line lies flat on the floor.
export function historyPeak(history) {
  let peak = 1000;
  for (const value of Array.isArray(history) ? history : []) if (Number.isFinite(value) && value > peak) peak = value;
  return peak;
}

// Both directions share a zero-based axis. A decimal 1/2/5 ceiling keeps the
// printed scale exact while avoiding a different range for every tiny fluctuation.
export function throughputScale(download, upload) {
  const histories = [download, upload];
  if (!histories.some(history => Array.isArray(history)
      && history.some(value => Number.isFinite(value) && value >= 0))) return null;
  const peak = Math.max(historyPeak(download), historyPeak(upload));
  const step = 10 ** Math.floor(Math.log10(peak));
  const upper = ([1, 2, 5, 10].find(multiplier => multiplier * step >= peak) || 10) * step;
  return Number.isFinite(upper) ? upper : peak;
}

// The interface whose traffic the instrument measures: the connected Wi-Fi or wired device the
// network service reports, or '' when none is.
export function measuredInterface(state) {
  if (!state || state.kind !== 'ready') return '';
  const devices = (state.value && state.value.devices) || [];
  const primary = state.value.primary;
  const connected = devices.filter(device => device.connected && (device.type === 'wifi' || device.type === 'wired'));
  const candidates = primary === 'wifi' || primary === 'wired'
    ? connected.filter(device => device.type === primary) : connected;
  // No route identity is exposed by Quickshell. Don't measure whichever adapter happened to
  // enumerate first when Wi-Fi and Ethernet are both active.
  return candidates.length === 1 ? candidates[0].name || '' : '';
}

// The line under the network's name. Signal strength is not repeated here: the Wi-Fi glyph shows it.
export function connectionCaption(value, t) {
  if (!value || !value.connected) return t('Not connected');
  const kind = value.primary === 'wifi' ? 'Wi-Fi' : value.primary === 'wired' ? t('Ethernet') : t('Network');
  const reach = value.connectivity === 'portal' ? t('Sign in to the network')
    : value.connectivity === 'limited' ? t('Limited internet')
    : value.connectivity === 'none' ? t('No internet')
    : value.connectivity === 'full' ? t('Online') : '';
  return reach ? `${kind} · ${reach}` : kind;
}

// The connected network's name and its signal (0..4) from the access point list, for the instrument.
export function currentNetwork(value) {
  if (!value || !value.connected) return null;
  if (value.primary !== 'wifi' && value.primary !== 'wired') {
    return { name: '', wifi: false, bars: -1, ambiguous: true };
  }
  const point = value.primary === 'wifi' ? (value.accessPoints || []).find(item => item.connected) : null;
  return { name: (point && point.name) || value.label || '', bars: point ? point.bars : -1,
    wifi: value.primary === 'wifi' };
}

// --- private networks -----------------------------------------------------------------------------------

// What the VPN row on the network page says at its trailing edge: the private networks that are on,
// or "Off" when none is.
export function vpnSummary(privateState, nmProfiles, t) {
  const on = [];
  const status = privateState || {};
  if (status.tailscale && status.tailscale.active) on.push('Tailscale');
  for (const profile of Array.isArray(nmProfiles) ? nmProfiles : [])
    if (profile.kind !== 'tailscale' && profile.active) on.push(profile.name);
  for (const [key, label] of [['mullvad', 'Mullvad'], ['netbird', 'NetBird'], ['warp', 'WARP']])
    if (status[key] && status[key].active) on.push(label);
  if (!on.length) return t('Off');
  return on.length === 1 ? on[0] : t('{name} and {count} more', { name: on[0], count: on.length - 1 });
}

// The Tailscale card's status line.
export function tailscaleCaption(tailscale, t) {
  if (!tailscale) return '';
  if (tailscale.state === 'needs-login') return t('Signed out');
  if (tailscale.state === 'starting') return t('Starting…');
  if (tailscale.state === 'unavailable' || tailscale.state === 'unknown') return t('Service not running');
  if (!tailscale.active) return t('Off');
  return tailscale.tailnet ? `${t('Connected')} · ${tailscale.tailnet}` : t('Connected');
}

// How long ago an ISO time was, in the largest whole unit: "3 days ago". '' for an unreadable time.
export function sinceText(iso, now, t, plural) {
  const then = Date.parse(iso || '');
  if (!Number.isFinite(then)) return '';
  const minutes = Math.max(0, Math.floor((now - then) / 60000));
  if (minutes < 2) return t('just now');
  if (minutes < 60) return plural(minutes, '{count} minute ago', '{count} minutes ago');
  const hours = Math.floor(minutes / 60);
  if (hours < 24) return plural(hours, '{count} hour ago', '{count} hours ago');
  const days = Math.floor(hours / 24);
  return plural(days, '{count} day ago', '{count} days ago');
}

// The line under a Tailscale device: its address and how traffic reaches it, or when it was last seen.
export function peerDetail(peer, now, t, plural) {
  if (!peer) return '';
  if (!peer.online) {
    const since = sinceText(peer.lastSeen, now, t, plural);
    return since ? t('Last seen {when}', { when: since }) : t('Offline');
  }
  const parts = [peer.ip];
  parts.push(peer.direct ? t('direct') : peer.relay ? t('relay {code}', { code: peer.relay }) : t('relay'));
  if (peer.exitNode) parts.push(t('exit node'));
  return parts.filter(Boolean).join(' · ');
}

// The icon a device gets by its operating system.
export function peerIcon(os) {
  const name = String(os || '').toLowerCase();
  if (name === 'android' || name === 'ios') return 'devices/smartphone-symbolic.svg';
  if (name === 'windows' || name === 'macos') return 'devices/computer-symbolic.svg';
  return 'devices/desktop-windows-symbolic.svg';
}

// Exit node choices: "None" first, then every device that offers itself, online ones first.
export function exitNodeOptions(tailscale, t) {
  const peers = tailscale && Array.isArray(tailscale.peers) ? tailscale.peers : [];
  return [{ ip: '', name: t('None'), online: true, selected: !tailscale || !tailscale.exitNode }]
    .concat(peers.filter((peer) => peer.exitOption && peer.ip)
      .map((peer) => ({ ip: peer.ip, name: peer.name, online: peer.online, selected: peer.ip === tailscale.exitNode })));
}

export function exitNodeName(tailscale, t) {
  if (!tailscale || !tailscale.exitNode) return t('None');
  const peer = (tailscale.peers || []).find((item) => item.ip === tailscale.exitNode);
  return peer ? peer.name : tailscale.exitNode;
}

// The other VPN programs as rows: { key, name, detail, active, busy }. Missing programs are left out.
export function otherProviders(privateState, t) {
  const status = privateState || {};
  const rows = [];
  const state = (item) => item.state === 'needs-login' ? t('Signed out')
    : item.state === 'connecting' ? t('Connecting…')
    : item.state === 'disconnecting' ? t('Disconnecting…')
    : item.state === 'unavailable' || item.state === 'unknown' ? t('Service not running')
    : item.active ? t('Connected') : t('Off');
  if (status.mullvad) {
    const place = [status.mullvad.city, status.mullvad.country].filter(Boolean).join(', ');
    rows.push({ key: 'mullvad', name: 'Mullvad', active: status.mullvad.active,
      detail: status.mullvad.active && place ? `${state(status.mullvad)} · ${place}` : state(status.mullvad) });
  }
  if (status.netbird) {
    const peers = status.netbird.active && status.netbird.peerCount
      ? t('{online} of {count} online', { online: status.netbird.online, count: status.netbird.peerCount }) : '';
    rows.push({ key: 'netbird', name: 'NetBird', active: status.netbird.active,
      detail: peers ? `${state(status.netbird)} · ${peers}` : state(status.netbird) });
  }
  if (status.warp) rows.push({ key: 'warp', name: 'Cloudflare WARP', active: status.warp.active, detail: state(status.warp) });
  return rows;
}

// Why an action did not work, in words for the person.
export function actionError(reason, provider, t) {
  if (reason === 'needs-operator') {
    return provider === 'tailscale'
      ? t('Tailscale needs permission once: run "sudo tailscale set --operator=$USER" in a terminal.')
      : t('This program needs administrator rights for that.');
  }
  if (reason === 'login-required') return t('Sign in first in the program itself.');
  if (reason === 'unknown-node') return t('That device no longer offers itself as an exit node.');
  if (reason === 'timeout') return t('The program did not answer in time.');
  return t('Could not finish the network action') + (reason ? ` (${reason})` : '');
}

// --- check ----------------------------------------------------------------------------------------------

function milliseconds(ms, t) {
  return Number.isFinite(ms) ? t('{ms} ms', { ms: ms < 10 ? Math.round(ms * 10) / 10 : Math.round(ms) }) : '';
}

// The connection check as rows: { id, label, value, state }, state 'ok' | 'warn' | 'fail'.
export function checkRows(steps, t) {
  const rows = [];
  for (const step of Array.isArray(steps) ? steps : []) {
    if (step.id === 'link') {
      const label = step.kind === 'wifi' ? t('Wi-Fi link') : step.kind === 'ethernet' ? t('Cable') : t('Connection');
      const value = step.state === 'fail' ? t('Not connected')
        : step.kind === 'wifi' && step.signal !== null && step.signal < 35 ? t('Weak signal')
        : Number.isFinite(step.rate) ? t('{rate} Mb/s', { rate: step.rate }) : t('Connected');
      rows.push({ id: 'link', label, value, state: step.state });
    } else if (step.id === 'router') {
      rows.push({ id: 'router', label: t('Router'), state: step.state,
        value: step.state === 'ok' ? milliseconds(step.ms, t) : step.state === 'warn' ? t('No answer to ping') : t('No router') });
    } else if (step.id === 'dns') {
      rows.push({ id: 'dns', label: t('Name lookup'), state: step.state,
        value: step.state === 'ok' ? milliseconds(step.ms, t) : t('Not working') });
    } else if (step.id === 'internet') {
      rows.push({ id: 'internet', label: t('Internet'), state: step.state,
        value: step.connectivity === 'full' ? t('Online') : step.connectivity === 'portal' ? t('Sign in to the network')
          : step.connectivity === 'limited' ? t('Limited') : t('Offline') });
    } else if (step.id === 'tailscale') {
      rows.push({ id: 'tailscale', label: 'Tailscale', state: step.state,
        value: step.direct ? t('Direct to {count}', { count: step.direct })
          : step.relayed ? t('Relay only, no direct path') : t('Connected') });
    }
  }
  return rows;
}

// The addresses of the connection that carries the internet, from NetworkSettings' status reply.
export function addressRows(networkStatus, deviceName, t) {
  const devices = networkStatus && Array.isArray(networkStatus.devices) ? networkStatus.devices : [];
  const links = devices.filter(item => item.state === 'connected' && (item.kind === 'wifi' || item.kind === 'ethernet'));
  const device = deviceName ? devices.find(item => item.id === deviceName) : links.length === 1 ? links[0] : null;
  if (!device) return [];
  const strip = (value) => String(value || '').split('/')[0];
  const rows = [];
  if (device.ipv4 && device.ipv4.length) rows.push({ id: 'ipv4', label: 'IPv4', value: strip(device.ipv4[0]) });
  const global6 = (device.ipv6 || []).find((value) => !/^fe80/i.test(value));
  if (global6) rows.push({ id: 'ipv6', label: 'IPv6', value: strip(global6) });
  if (device.gateway4 || device.gateway6) rows.push({ id: 'router', label: t('Router'), value: device.gateway4 || device.gateway6 });
  if (device.dns && device.dns.length) rows.push({ id: 'dns', label: 'DNS', value: device.dns[0] });
  if (device.hwaddr) rows.push({ id: 'mac', label: t('Hardware address'), value: device.hwaddr });
  return rows;
}
