// Presentation helpers for system settings and idle timers.

const categoryNames = Object.freeze({
  web: 'Web browser',
  mail: 'Mail',
  files: 'Files',
  text: 'Text editor',
  pdf: 'PDF documents',
  image: 'Images',
  audio: 'Music',
  video: 'Video',
});
const reasons = Object.freeze({
  denied: 'The system did not allow the change.',
  timeout: 'No answer. The password prompt may have been dismissed.',
  'invalid-timezone': 'Unknown time zone',
  'unknown-application': 'The app does not handle this type.',
  'xdg-mime-missing': 'Needs xdg-utils',
  preview: 'Preview only',
  'safe-mode': 'Read only in safe mode',
  'idle-config-missing': 'Set up hypridle.conf first.',
  'idle-config-complex': 'Edit these hypridle rules by hand.',
  'idle-config-read-only': 'Could not access hypridle.conf.',
  conflict: 'Configuration changed. Check the values and try again.',
});

export function idleTimeoutOptions(current, text) {
  const values = [0, 60, 120, 300, 360, 600, 900, 1200, 1800, 3600, 7200];
  if (Number.isInteger(current) && current > 0 && !values.includes(current)) values.push(current);
  return values.sort((a, b) => a - b).map(value => ({ value,
    label: value === 0 ? text('Never')
      : value % 60 === 0 ? (value / 60) + ' ' + text('min')
        : value + ' ' + text('s') }));
}

export function categoryLabel(category, text) {
  const names = categoryNames[category];
  return names ? text(names) : String(category);
}

export function systemError(reason, text) {
  const names = reasons[reason];
  return names ? text(names) : text('Failed') + ' (' + (reason || 'failed') + ')';
}

// "31.3 GB" with binary units; the units and the decimal mark follow the language.
export function formatBytes(bytes, text) {
  if (!Number.isFinite(bytes) || bytes <= 0) return text('Unknown');
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  let value = bytes;
  let unit = 0;
  while (value >= 1024 && unit < units.length - 1) { value /= 1024; unit++; }
  const number = (unit === 0 || value >= 100 ? String(Math.round(value)) : value.toFixed(1)).replace(/\.0$/, '');
  const separator = text('.', { context: 'decimal mark' });
  return number.replace('.', separator) + ' ' + text(units[unit]);
}

// MemTotal is what the kernel keeps after firmware, integrated graphics and its own page tables
// take their share, so 32 GB of modules read as ~30.5 GB. Round up to the nearest size modules
// add up to (powers of two and one and a half times them) and keep the available figure beside it.
export function installedMemory(bytes) {
  if (!Number.isFinite(bytes) || bytes <= 0) return 0;
  const gib = 1024 ** 3;
  let installed = gib;
  while (installed < bytes) {
    if (installed >= 2 * gib && installed * 1.5 >= bytes) installed *= 1.5;
    else installed *= 2;
  }
  return installed;
}

export function formatMemory(bytes, text) {
  if (!Number.isFinite(bytes) || bytes <= 0) return text('Unknown');
  const installed = installedMemory(bytes);
  const total = formatBytes(installed, text);
  const available = formatBytes(bytes, text);
  return total === available ? total : text('{total} ({available} available)', { total, available });
}

// "2 d 5 h": the two largest units, minutes only under a day.
export function formatUptime(seconds, text) {
  if (!Number.isFinite(seconds) || seconds < 0) return text('Unknown');
  const days = Math.floor(seconds / 86400);
  const hours = Math.floor(seconds % 86400 / 3600);
  const minutes = Math.floor(seconds % 3600 / 60);
  if (days > 0) return days + ' ' + text('d') + (hours ? ' ' + hours + ' ' + text('h') : '');
  if (hours > 0) return hours + ' ' + text('h') + (minutes ? ' ' + minutes + ' ' + text('min') : '');
  return minutes + ' ' + text('min');
}

// Dropdown options for time zones; the current zone stays selectable even if the list lacks it.
export function timezoneOptions(zones, current) {
  const list = Array.isArray(zones) ? zones.filter(zone => typeof zone === 'string' && zone !== '') : [];
  if (typeof current === 'string' && current !== '' && list.indexOf(current) < 0) list.unshift(current);
  return list.map(zone => ({ value: zone, label: zone.replace(/_/g, ' ') }));
}

// Dropdown options for one default-app category; an unknown current choice is shown by its id.
// Candidates may arrive as a Qt list (a model role), which Array.isArray rejects; any list-like is read.
export function appOptions(entry) {
  if (!entry || !entry.candidates || typeof entry.candidates.length !== 'number') return [];
  const options = Array.from(entry.candidates).map(item => ({ value: item.id, label: item.name }));
  if (entry.current && !options.some(option => option.value === entry.current))
    options.unshift({ value: entry.current, label: entry.current.replace(/\.desktop$/, '') });
  return options;
}

// Copy the same short, plain-text report that About previews. Exclude the hostname,
// uptime and any additional fields a future system helper might supply.
export function aboutSummary(info, t) {
  if (!info) return '';
  const rows = [['Pentad', info.pentadVersion], ['System', info.os], ['Kernel', info.kernel],
    ['Processor', info.cpu], ['Memory', info.memory ? formatMemory(info.memory, t) : ''], ['Session', info.desktop]];
  return rows.filter(row => row[1]).map(row => t(row[0]) + ' · ' + String(row[1]).replace(/[\r\n]+/g, ' ')).join('\n');
}
