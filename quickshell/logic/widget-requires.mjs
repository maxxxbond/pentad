// Programs a widget needs on the computer (manifest `requires`, see packages/widget-api/v1/README.md,
// "Programs a widget needs"). The host looks each command up on PATH and offers to install the
// missing ones from the distribution's packages; it never installs anything by itself.

const object = value => value !== null && typeof value === 'object' && !Array.isArray(value);
// A program name looked up on PATH: no directories, nothing a shell would read.
export const commandPattern = /^[A-Za-z0-9][A-Za-z0-9._+-]{0,63}$/;
// An Arch package name (pacman's own rules), never an option.
export const packagePattern = /^[a-z0-9@_+][a-z0-9@._+-]{0,127}$/;
export const maxRequirements = 16;

export function requiresErrors(requires) {
  if (!Array.isArray(requires) || !requires.length || requires.length > maxRequirements)
    return [`manifest.requires must hold 1 to ${maxRequirements} programs`];
  const errors = [];
  const commands = new Set();
  requires.forEach((item, index) => {
    const at = `manifest.requires[${index}]`;
    if (!object(item)) { errors.push(`${at} must be an object`); return; }
    for (const key of Object.keys(item)) if (!['command', 'package', 'optional', 'purpose'].includes(key)) errors.push(`${at}.${key} is not supported`);
    if (typeof item.command !== 'string' || !commandPattern.test(item.command) || commands.has(item.command)) errors.push(`${at}.command must be a unique program name`);
    commands.add(item.command);
    if (item.package !== undefined && (typeof item.package !== 'string' || !packagePattern.test(item.package))) errors.push(`${at}.package must be a package name`);
    if (item.optional !== undefined && typeof item.optional !== 'boolean') errors.push(`${at}.optional must be boolean`);
    if (item.purpose !== undefined && (typeof item.purpose !== 'string' || !item.purpose.trim() || item.purpose.length > 80)) errors.push(`${at}.purpose must be a short non-empty string`);
  });
  return errors;
}

function requirementsOf(entry) {
  const manifest = object(entry) && object(entry.manifest) ? entry.manifest : null;
  return manifest && Array.isArray(manifest.requires) && !requiresErrors(manifest.requires).length ? manifest.requires : [];
}

// Every command the catalog's widgets ask for, once, sorted: what the helper is asked to look up.
export function commandsToCheck(catalog) {
  const names = new Set();
  for (const entry of Object.values(object(catalog) ? catalog : {}))
    for (const item of requirementsOf(entry)) names.add(item.command);
  return [...names].sort();
}

// The widgets whose commands are missing, by name. `present` is the helper's { command: bool };
// a command it did not answer for counts as present, so a failed lookup shows no false alarm.
export function missingRequirements(catalog, present) {
  const found = object(present) ? present : {};
  const result = [];
  for (const [id, entry] of Object.entries(object(catalog) ? catalog : {})) {
    const missing = requirementsOf(entry).filter(item => found[item.command] === false);
    if (!missing.length) continue;
    const packages = [...new Set(missing.filter(item => item.package).map(item => item.package))];
    result.push({
      id,
      name: typeof entry.manifest.name === 'string' && entry.manifest.name ? entry.manifest.name : id,
      missing: missing.map(item => ({ command: item.command, package: item.package || '', optional: item.optional === true, purpose: item.purpose || '' })),
      packages,
      // Commands with no package to offer: the user installs them by hand.
      manual: missing.filter(item => !item.package).map(item => item.command),
      required: missing.some(item => item.optional !== true),
    });
  }
  return result.sort((a, b) => a.name.localeCompare(b.name));
}

// Words for the helper's install failures, in English; the page translates them.
export function installReasonText(reason) {
  return {
    'no-pacman': 'Pentad installs programs with pacman. Install them with your package manager.',
    'no-pkexec': 'Installing needs polkit (pkexec).',
    denied: 'The password was not entered.',
    'not-found': 'A package is not in the repositories.',
    'invalid-package': 'A package name is not valid.',
    timeout: 'Installing took too long.',
  }[reason] || 'Could not install.';
}
