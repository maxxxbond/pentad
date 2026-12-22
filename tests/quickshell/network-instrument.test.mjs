import test from 'node:test';
import assert from 'node:assert/strict';
import {
  interfaceBytes, speedReading, pushHistory, historyPeak, throughputScale, measuredInterface, connectionCaption, currentNetwork,
  vpnSummary, tailscaleCaption, sinceText, peerDetail, peerIcon, exitNodeOptions, exitNodeName, otherProviders,
  actionError, checkRows, addressRows, historyLength,
} from '../../quickshell/logic/network-instrument.mjs';

const t = (source, args) => String(source).replace(/\{(\w+)\}/g, (match, key) => (args && args[key] !== undefined ? args[key] : match));
const plural = (count, one, other, args) => t(count === 1 ? one : other, Object.assign({ count }, args || {}));

const NET_DEV = `Inter-|   Receive                                                |  Transmit
 face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed
    lo: 9000 10 0 0 0 0 0 0 9000 10 0 0 0 0 0 0
 wlan0: 123456 100 0 0 0 0 0 0 7890 50 0 0 0 0 0 0
tailscale0: 500 5 0 0 0 0 0 0 600 6 0 0 0 0 0 0
`;

test('reads one interface from /proc/net/dev', () => {
  assert.deepEqual(interfaceBytes(NET_DEV, 'wlan0'), { received: 123456, sent: 7890 });
  assert.deepEqual(interfaceBytes(NET_DEV, 'tailscale0'), { received: 500, sent: 600 });
  assert.equal(interfaceBytes(NET_DEV, 'eth0'), null);
  assert.equal(interfaceBytes(NET_DEV, ''), null);
  assert.equal(interfaceBytes(' wlan0: 1 2 3\n', 'wlan0'), null);
});

test('splits a speed into a steady number and its unit', () => {
  assert.deepEqual(speedReading(24_800_000), { number: '25', unit: 'MB/s' });
  assert.deepEqual(speedReading(1_234_000), { number: '1.2', unit: 'MB/s' });
  assert.deepEqual(speedReading(640), { number: '640', unit: 'B/s' });
  assert.deepEqual(speedReading(0), { number: '0', unit: 'B/s' });
  assert.deepEqual(speedReading(3_400), { number: '3.4', unit: 'kB/s' });
  assert.deepEqual(speedReading(null), { number: '–', unit: '' });
  assert.deepEqual(speedReading(-1), { number: '–', unit: '' });
});

test('keeps a bounded history with gaps for missing readings', () => {
  let history = [];
  for (let i = 0; i < historyLength + 5; ++i) history = pushHistory(history, i);
  assert.equal(history.length, historyLength);
  assert.equal(history[0], 5);
  assert.deepEqual(pushHistory([1], undefined), [1, null]);
  assert.deepEqual(pushHistory(null, -4), [0]);
  assert.equal(historyPeak([null, 20, 5_000]), 5_000);
  assert.equal(historyPeak([]), 1000);
});

test('download and upload use the same zero-based scale, regardless of which bursts', () => {
  const slow = [0, 100, null, 10_000];
  const fast = [0, 10_000, null, 1_000_000];
  assert.equal(throughputScale(fast, slow), 1_000_000);
  assert.equal(throughputScale(slow, fast), 1_000_000);
  assert.equal(throughputScale([1_001], [1_000]), 2_000);
  assert.equal(throughputScale([2_001, Infinity], [1]), 5_000);
  assert.equal(throughputScale([0], []), 1_000);
  assert.equal(throughputScale([null, '1800', -1], [undefined, NaN]), null);
});

test('measures the connected Wi-Fi or wired device', () => {
  const state = (primary, devices) => ({ kind: 'ready', value: { primary, devices } });
  assert.equal(measuredInterface(state('wifi', [{ name: 'enp9s0', type: 'wired', connected: true },
    { name: 'wlan0', type: 'wifi', connected: true }])), 'wlan0');
  assert.equal(measuredInterface(state('wired', [{ name: 'enp9s0', type: 'wired', connected: true }])), 'enp9s0');
  assert.equal(measuredInterface(state('none', [{ name: 'wlan0', type: 'wifi', connected: false }])), '');
  assert.equal(measuredInterface({ kind: 'unavailable' }), '');
});

test('names the connection without repeating the signal strength', () => {
  assert.equal(connectionCaption({ connected: true, primary: 'wifi', connectivity: 'full' }, t), 'Wi-Fi · Online');
  assert.equal(connectionCaption({ connected: true, primary: 'wired', connectivity: 'portal' }, t), 'Ethernet · Sign in to the network');
  assert.equal(connectionCaption({ connected: true, primary: 'wifi', connectivity: 'unknown' }, t), 'Wi-Fi');
  assert.equal(connectionCaption({ connected: false }, t), 'Not connected');
  assert.doesNotMatch(connectionCaption({ connected: true, primary: 'wifi', connectivity: 'full' }, t), /signal/i);
  assert.deepEqual(currentNetwork({ connected: true, primary: 'wifi', label: 'wlan0',
    accessPoints: [{ name: 'Cafe', connected: false, bars: 2 }, { name: 'Home 5G', connected: true, bars: 4 }] }),
  { name: 'Home 5G', bars: 4, wifi: true });
  assert.deepEqual(currentNetwork({ connected: true, primary: 'wired', label: 'Wired connection 1', accessPoints: [] }),
    { name: 'Wired connection 1', bars: -1, wifi: false });
  assert.equal(currentNetwork({ connected: false }), null);
});

const TAILSCALE = {
  state: 'running', active: true, tailnet: 'example.github', name: 'studio', ip: '100.92.14.7', exitNode: '100.88.0.2',
  peers: [
    { name: 'home-nas', ip: '100.88.0.2', online: true, direct: true, relay: '', exitNode: true, exitOption: true, os: 'linux' },
    { name: 'pixel-9', ip: '100.71.3.40', online: true, direct: false, relay: 'fra', exitNode: false, exitOption: false, os: 'android' },
    { name: 'old-laptop', ip: '100.64.0.9', online: false, lastSeen: '2026-12-14T10:00:00Z', exitOption: true, os: 'windows' },
  ],
};

test('summarises the private networks that are on', () => {
  assert.equal(vpnSummary({ tailscale: TAILSCALE }, [], t), 'Tailscale');
  assert.equal(vpnSummary({ tailscale: TAILSCALE, mullvad: { active: true } },
    [{ kind: 'nm', name: 'Office', active: true }, { kind: 'tailscale', name: 'Tailscale', active: true }], t), 'Tailscale and 2 more');
  assert.equal(vpnSummary({ tailscale: { active: false } }, [{ name: 'Office', active: false }], t), 'Off');
  assert.equal(vpnSummary(null, null, t), 'Off');
});

test('describes Tailscale and its devices', () => {
  const now = Date.parse('2026-12-17T10:00:00Z');
  assert.equal(tailscaleCaption(TAILSCALE, t), 'Connected · example.github');
  assert.equal(tailscaleCaption({ state: 'needs-login' }, t), 'Signed out');
  assert.equal(tailscaleCaption({ state: 'stopped', active: false }, t), 'Off');
  assert.equal(peerDetail(TAILSCALE.peers[0], now, t, plural), '100.88.0.2 · direct · exit node');
  assert.equal(peerDetail(TAILSCALE.peers[1], now, t, plural), '100.71.3.40 · relay fra');
  assert.equal(peerDetail(TAILSCALE.peers[2], now, t, plural), 'Last seen 3 days ago');
  assert.equal(peerDetail({ online: false, lastSeen: '' }, now, t, plural), 'Offline');
  assert.equal(sinceText('2026-12-17T09:59:30Z', now, t, plural), 'just now');
  assert.equal(sinceText('2026-12-17T09:00:00Z', now, t, plural), '1 hour ago');
  assert.equal(peerIcon('android'), 'devices/smartphone-symbolic.svg');
  assert.equal(peerIcon('linux'), 'devices/desktop-windows-symbolic.svg');
});

test('lists exit nodes with None first', () => {
  const options = exitNodeOptions(TAILSCALE, t);
  assert.deepEqual(options.map((item) => [item.name, item.selected]), [['None', false], ['home-nas', true], ['old-laptop', false]]);
  assert.equal(exitNodeName(TAILSCALE, t), 'home-nas');
  assert.equal(exitNodeName(Object.assign({}, TAILSCALE, { exitNode: '' }), t), 'None');
  assert.deepEqual(exitNodeOptions(null, t).map((item) => item.selected), [true]);
});

test('shows other VPN programs only when installed', () => {
  assert.deepEqual(otherProviders({ tailscale: TAILSCALE, mullvad: null, netbird: null, warp: null }, t), []);
  assert.deepEqual(otherProviders({
    mullvad: { state: 'connected', active: true, city: 'Gothenburg', country: 'Sweden' },
    netbird: { state: 'connected', active: true, online: 2, peerCount: 5 },
    warp: { state: 'disconnected', active: false },
  }, t).map((row) => [row.key, row.detail]), [
    ['mullvad', 'Connected · Gothenburg, Sweden'],
    ['netbird', 'Connected · 2 of 5 online'],
    ['warp', 'Off'],
  ]);
});

test('explains failed actions', () => {
  assert.match(actionError('needs-operator', 'tailscale', t), /--operator=\$USER/);
  assert.equal(actionError('login-required', 'mullvad', t), 'Sign in first in the program itself.');
  assert.equal(actionError('failed', 'warp', t), 'Could not finish the network action (failed)');
});

test('turns the check into rows', () => {
  const rows = checkRows([
    { id: 'link', kind: 'wifi', state: 'ok', rate: 866, signal: 82 },
    { id: 'router', state: 'ok', ms: 3.14 },
    { id: 'dns', state: 'ok', ms: 14 },
    { id: 'internet', state: 'ok', connectivity: 'full' },
    { id: 'tailscale', state: 'warn', direct: 0, relayed: 2 },
  ], t);
  assert.deepEqual(rows.map((row) => [row.label, row.value, row.state]), [
    ['Wi-Fi link', '866 Mb/s', 'ok'], ['Router', '3.1 ms', 'ok'], ['Name lookup', '14 ms', 'ok'],
    ['Internet', 'Online', 'ok'], ['Tailscale', 'Relay only, no direct path', 'warn'],
  ]);
  assert.deepEqual(checkRows([{ id: 'router', state: 'warn', ms: null }], t)[0].value, 'No answer to ping');
  assert.deepEqual(checkRows([{ id: 'link', kind: '', state: 'fail' }], t)[0].value, 'Not connected');
  assert.deepEqual(checkRows(null, t), []);
});

test('lists the addresses of the connection that carries the internet', () => {
  const status = { devices: [
    { id: 'enp9s0', kind: 'ethernet', state: 'disconnected', ipv4: [] },
    { id: 'wlan0', kind: 'wifi', state: 'connected', ipv4: ['192.168.1.24/24'], ipv6: ['fe80::1/64', 'fd12:3a::24/64'],
      gateway4: '192.168.1.1', dns: ['1.1.1.1', '9.9.9.9'], hwaddr: 'AA:BB:CC:DD:EE:FF' },
  ] };
  assert.deepEqual(addressRows(status, 'wlan0', t).map((row) => [row.label, row.value]), [
    ['IPv4', '192.168.1.24'], ['IPv6', 'fd12:3a::24'], ['Router', '192.168.1.1'], ['DNS', '1.1.1.1'],
    ['Hardware address', 'AA:BB:CC:DD:EE:FF'],
  ]);
  assert.equal(addressRows(status, '', t)[0].value, '192.168.1.24');
  assert.deepEqual(addressRows(null, 'wlan0', t), []);
});

test('simultaneous Wi-Fi and Ethernet never borrow one another’s name, rates or addresses', () => {
  const links = [{ id: 'en0', name: 'en0', kind: 'ethernet', type: 'wired', state: 'connected', connected: true,
    ipv4: ['192.0.2.1/24'] }, { id: 'wl0', name: 'wl0', kind: 'wifi', type: 'wifi', state: 'connected', connected: true,
    ipv4: ['198.51.100.1/24'] }];
  const mixed = { connected: true, primary: 'unknown', devices: links, accessPoints: [{ name: 'Cafe', connected: true, bars: 3 }] };
  assert.equal(measuredInterface({ kind: 'ready', value: mixed }), '');
  assert.equal(currentNetwork(mixed).ambiguous, true);
  assert.deepEqual(currentNetwork({ ...mixed, primary: 'wired', label: 'Cable' }), { name: 'Cable', bars: -1, wifi: false });
  assert.deepEqual(addressRows({ devices: links }, '', t), []);
  assert.deepEqual(addressRows({ devices: links }, 'gone', t), []);
  assert.equal(addressRows({ devices: links }, 'wl0', t)[0].value, '198.51.100.1');
});
