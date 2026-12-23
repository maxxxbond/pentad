// A Wi-Fi network shared as a QR code, the "WIFI:" text phones print and read:
//   WIFI:T:WPA;S:Cafe guest;P:secret;H:false;;
// After a QR scan the island offers to connect to such a network (logic/tool-feedback.mjs). Pure:
// services/Network.qml finds the network in range and hands the password to NetworkManager.

const MAX_TEXT = 1024;
const KEYS = new Set(['T', 'S', 'P', 'H']);

function utf8Length(value) {
  let bytes = 0;
  for (const char of value) {
    const code = char.codePointAt(0);
    bytes += code < 0x80 ? 1 : code < 0x800 ? 2 : code < 0x10000 ? 3 : 4;
  }
  return bytes;
}

// Splits "K:value;K:value;;" into a map, honouring the backslash escapes of \ ; , : and ".
// Null for a field without a key or a key given twice; unknown keys are skipped.
function fields(body) {
  const result = new Map();
  let key = '', value = '', readingKey = true, broken = false;
  const close = () => {
    if (key || value) {
      const name = key.toUpperCase();
      if (readingKey || result.has(name)) broken = true;
      else if (KEYS.has(name)) result.set(name, value);
    }
    key = ''; value = ''; readingKey = true;
  };
  for (let index = 0; index < body.length; index++) {
    let char = body[index];
    const escaped = char === '\\' && index + 1 < body.length;
    if (escaped) char = body[++index];
    if (!escaped && readingKey && char === ':') readingKey = false;
    else if (!escaped && char === ';') close();
    else if (readingKey) key += char;
    else value += char;
  }
  // The closing ";;" is often left out by hand-made codes; the last field still counts.
  close();
  return broken ? null : result;
}

// { ssid, security: 'wpa' | 'wep' | 'open', password, hidden }, or null when `text` is not a Wi-Fi
// code that can be used as it is. WPA covers WPA, WPA2 and WPA3 personal: the code does not tell
// them apart, NetworkManager does.
export function parseWifiCode(text) {
  if (typeof text !== 'string' || text.length > MAX_TEXT) return null;
  const trimmed = text.trim();
  if (!/^WIFI:/i.test(trimmed)) return null;
  const parsed = fields(trimmed.slice(5));
  if (!parsed || !parsed.has('S')) return null;
  const ssid = parsed.get('S');
  if (!ssid || utf8Length(ssid) > 32 || /[\x00-\x1f\x7f]/.test(ssid)) return null;
  const type = String(parsed.get('T') || '').toUpperCase();
  const password = parsed.get('P') || '';
  if (/[\x00-\x1f\x7f]/.test(password)) return null;
  let security;
  if (type === 'WPA' || type === 'WPA2' || type === 'WPA3' || type === 'SAE') security = 'wpa';
  else if (type === 'WEP') security = 'wep';
  else if (type === 'NOPASS' || (type === '' && password === '')) security = 'open';
  else if (type === '' && password !== '') security = 'wpa';
  else return null;
  if (security === 'open' && password !== '') return null;
  // A WPA passphrase is 8 to 63 characters, or exactly 64 hex digits.
  if (security === 'wpa' && !(password.length >= 8 && password.length <= 63)
      && !/^[0-9a-fA-F]{64}$/.test(password)) return null;
  const hidden = /^true$/i.test(String(parsed.get('H') || ''));
  return { ssid, security, password: security === 'open' ? '' : password, hidden };
}

// NetworkManager security values (Quickshell's WifiSecurityType, see logic/network.mjs) a code's
// type can use. WEP is left out: NetworkManager's native call here takes WPA keys only.
const SECURITY_VALUES = Object.freeze({ wpa: [1, 3, 5], open: [9, 10] });

// The network in range to join for `code`, among `networks` ({ name, security, device }), as
// { network } or { problem }: 'unsupported' for a WEP code, 'not-found' when no network of that
// name and kind is in range, 'ambiguous' when two radios or two security kinds offer it.
export function wifiCodeTarget(networks, code) {
  if (!code || !code.ssid) return { problem: 'not-found' };
  if (code.security === 'wep') return { problem: 'unsupported' };
  const allowed = SECURITY_VALUES[code.security] || [];
  const matches = Array.prototype.filter.call(networks || [],
    network => network && network.name === code.ssid && allowed.includes(network.security));
  if (!matches.length) return { problem: 'not-found' };
  // A network NetworkManager already knows wins over one it does not; any radio will do.
  const known = matches.filter(network => network.known === true);
  const pool = known.length ? known : matches;
  if (new Set(pool.map(network => network.security)).size > 1) return { problem: 'ambiguous' };
  return { network: pool[0] };
}

// What the island says after the code was read. The password never goes into the line.
export function wifiCodeTitle(code, text) {
  return code ? text('Wi-Fi {name}', { name: code.ssid }) : '';
}

const problems = Object.freeze({
  'not-found': 'Network not in range',
  unsupported: 'WEP networks are not supported',
  ambiguous: 'Several networks have this name',
});

// The island's line when joining did not work: a known problem of the code, or the reason the network
// service gave (services/Network.qml commandFinished).
export function wifiConnectProblem(reason) {
  if (problems[reason]) return problems[reason];
  switch (reason) {
    case 'secrets-required': case 'authentication-timeout': return 'The password was not accepted';
    case 'wifi-off': return 'Wi-Fi is off';
    case 'network-unavailable': case 'service-missing': return 'Wi-Fi is unavailable';
    case 'busy': return 'Another connection is starting';
    case 'credentials-unsupported': case 'profile-security-mismatch': case 'ambiguous-profile': case 'profile-changed':
      return 'A saved profile for this network differs';
    default: return 'Could not connect';
  }
}
