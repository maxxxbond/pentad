// Compressed memory (zram swap) as tools/pentad_zram.py reports it, for Settings → System → Memory.
// Qt-free.

import { formatBytes, installedMemory } from './settings-system.mjs';

const GIB = 1024 * 1024 * 1024;
// The sizes Pentad offers, as a share of RAM; the helper writes the matching zram-size expression.
export const SIZES = Object.freeze([
  { id: 'quarter', fraction: 0.25 },
  { id: 'half', fraction: 0.5 },
  { id: 'full', fraction: 1 },
]);
export const DEFAULT_SIZE = 'half';
const SOURCES = ['pentad', 'system', 'other', ''];

function count(value) {
  return Number.isFinite(value) && value > 0 ? Math.round(value) : 0;
}

// The helper's status reply as a state: unavailable (no reply), or ready with what zram does now.
export function parseStatus(reply) {
  if (!reply || reply.ok !== true) return { kind: 'unavailable', reason: reply && typeof reply.reason === 'string' ? reply.reason : 'io' };
  const size = SIZES.some(item => item.id === reply.size) ? reply.size : '';
  return {
    kind: 'ready',
    generator: reply.generator === true,
    pacman: reply.pacman === true,
    active: reply.active === true,
    source: SOURCES.indexOf(reply.source) >= 0 ? reply.source : '',
    size,
    ram: count(reply.ram),
    disksize: count(reply.disksize),
    stored: count(reply.stored),
    used: count(reply.used),
    algorithm: typeof reply.algorithm === 'string' ? reply.algorithm : '',
    diskSwap: reply.diskSwap === true,
  };
}

// True when Pentad can turn zram on or off and resize it here: not set up by another tool, and
// zram-generator is installed or pacman can install it.
export function canChange(state) {
  if (!state || state.kind !== 'ready') return false;
  if (state.active && state.source === 'other') return false;
  return state.generator || state.pacman;
}

// A size in whole gigabytes once it is big enough to read that way ("8 GB"), finer below.
export function sizeLabel(bytes, text) {
  if (bytes >= 4 * GIB) return Math.round(bytes / GIB) + ' ' + text('GB');
  return formatBytes(bytes, text);
}

// The size choices as segmented options; each names the memory it would take on this computer, as a
// share of the RAM people know they have (32 GB, not the 31.3 GB the kernel keeps).
export function sizeOptions(state, text) {
  const ram = state && state.kind === 'ready' ? installedMemory(state.ram) : 0;
  const names = { quarter: 'Quarter of RAM', half: 'Half of RAM', full: 'All of RAM' };
  return SIZES.map(item => ({ value: item.id,
    label: ram > 0 ? sizeLabel(ram * item.fraction, text) : text(names[item.id]),
    description: text(names[item.id]) }));
}

// The chosen size, or the default when zram is off and nothing was chosen.
export function sizeChoice(state) {
  if (!state || state.kind !== 'ready') return '';
  return state.size || (state.active ? '' : DEFAULT_SIZE);
}

// What zram holds now: "2.1 GB in 640 MB of memory", or "Nothing yet" while it is empty.
export function usageText(state, text) {
  if (!state || state.kind !== 'ready' || !state.active) return '';
  if (state.stored <= 0) return text('Nothing yet');
  return text('{stored} in {used} of memory', { stored: formatBytes(state.stored, text), used: formatBytes(state.used, text) });
}

// How much smaller zram makes what it holds, as "3.2×", or '' before there is enough to tell.
export function ratioText(state, text) {
  if (!state || state.kind !== 'ready' || !state.active || state.stored < 1024 * 1024 || state.used <= 0) return '';
  const ratio = state.stored / state.used;
  return text('{ratio}× smaller', { ratio: ratio.toFixed(1).replace('.', text('.', { context: 'decimal mark' })) });
}

// One line under the switch about who set zram up or what turning it on will do, '' for nothing.
export function note(state) {
  if (!state || state.kind !== 'ready') return '';
  if (state.active && state.source === 'other') return 'Set up by another tool. Change it there.';
  if (state.active && state.source === 'system') return 'Turned on by your system. Changing it here overrides that.';
  if (!state.active && !state.generator) return state.pacman ? 'Turning it on installs zram-generator.' : 'Needs zram-generator.';
  return '';
}

// Failure reasons from the helper as English source strings.
export function errorText(reason) {
  switch (reason) {
  case 'denied': return 'The password was not accepted.';
  case 'busy': return 'Not enough free memory to move what zram holds. Close some apps and try again.';
  case 'install-failed': return 'zram-generator could not be installed.';
  case 'no-generator': return 'Needs zram-generator.';
  case 'not-ours': return 'Set up by another tool. Change it there.';
  case 'timeout': return 'No answer. The password prompt may have been dismissed.';
  case 'unavailable': return 'Compressed memory cannot be changed here.';
  case 'preview': return 'Not available in preview.';
  case 'safe-mode': return 'Not available in safe mode.';
  default: return 'The change did not apply.';
  }
}

// A sample for preview mode and fixtures: 32 GB of RAM, half of it for zram, some of it in use.
export function sampleState() {
  return parseStatus({ ok: true, generator: true, pacman: true, active: true, source: 'pentad', size: 'half',
    ram: 32 * GIB, disksize: 16 * GIB, stored: 2.4 * GIB, used: 0.7 * GIB, algorithm: 'zstd', diskSwap: true });
}
