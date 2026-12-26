// The recommended apps, in the welcome tour and in Settings → Default apps: a command shell, a terminal, a browser, a file manager and a media
// player, each picked from a short list. tools/pentad_apps.py reports which are installed and which
// is the default now, and installs and sets the picks once the person confirms. A row left on
// "Keep as it is" changes nothing, so the step can be skipped. Every row has one app Pentad
// recommends, with the reason. Qt-free.

export const categories = Object.freeze([
  { id: 'shell', label: 'Command shell', recommended: 'fish',
    why: 'Suggests commands as you type and needs no setup.' },
  { id: 'terminal', label: 'Terminal', recommended: 'kitty',
    why: 'Fast, drawn by the graphics card, and shows images.' },
  { id: 'web', label: 'Web browser', recommended: 'firefox',
    why: 'Blocks trackers by itself, and full ad blockers work in it.' },
  { id: 'files', label: 'File manager', recommended: 'nautilus',
    why: 'Simple, with search, tabs and archives built in.' },
  { id: 'media', label: 'Media player', recommended: 'haruna',
    why: 'Plays nearly every format with mpv inside, and keeps the playlist beside the video.' },
]);

const isObject = value => value !== null && typeof value === 'object' && !Array.isArray(value);
const own = (value, key) => Object.prototype.hasOwnProperty.call(value, key);

// The helper's survey, cleaned: categories in the order above, each with its choices. Anything the
// helper did not send stays out.
export function survey(reply) {
  if (!isObject(reply) || reply.ok !== true || !Array.isArray(reply.categories)) return { ok: false, canInstall: false, rows: [] };
  const rows = [];
  for (const category of categories) {
    const entry = reply.categories.find(item => isObject(item) && item.category === category.id);
    if (!entry || !Array.isArray(entry.choices)) continue;
    const choices = entry.choices.filter(choice => isObject(choice) && typeof choice.id === 'string' && typeof choice.name === 'string')
      .map(choice => ({ id: choice.id, name: choice.name, installed: choice.installed === true }));
    rows.push({ category: category.id, label: category.label, recommended: category.recommended, why: category.why, current: typeof entry.current === 'string' ? entry.current : '', choices });
  }
  return { ok: true, canInstall: reply.canInstall === true, rows };
}

// The options of one row's box: "Keep as it is" first, then the choices. A choice that is not
// installed is offered only where Pentad can install it.
export function rowOptions(row, canInstall, text) {
  const t = typeof text === 'function' ? text : source => source;
  const options = [{ value: '', label: t('Keep as it is') }];
  for (const choice of row && Array.isArray(row.choices) ? row.choices : []) {
    if (!choice.installed && !canInstall) continue;
    const args = { name: choice.name };
    const recommended = choice.id === row.recommended;
    options.push({ value: choice.id, installed: choice.installed,
      label: choice.id === row.current ? t('{name} (now)', args)
        : choice.installed ? (recommended ? t('{name}, recommended', args) : choice.name)
          : recommended ? t('{name}, recommended, installs', args) : t('{name}, installs', args) });
  }
  return options;
}

// The recommended app of one row, or null where it can be neither used nor installed.
export function recommendedChoice(row, canInstall) {
  const choice = row && Array.isArray(row.choices) ? row.choices.find(item => item.id === row.recommended) : null;
  return choice && (choice.installed || canInstall) ? choice : null;
}

// Every recommended app that is not the default yet, as picks; {} when all of them are.
export function recommendedPicks(state) {
  const picks = {};
  for (const row of state && state.ok ? state.rows : []) {
    const choice = recommendedChoice(row, state.canInstall);
    if (choice && choice.id !== row.current) picks[row.category] = choice.id;
  }
  return picks;
}

// What pressing the step's button would do: only the rows whose pick differs from the current
// default count. install lists the names Pentad would install, defaults the names that would become
// defaults, shell the new login shell's name; password says whether the password is asked.
export function plan(state, picks) {
  const result = { picks: {}, install: [], defaults: [], shell: '', password: false, empty: true };
  if (!state || !state.ok || !isObject(picks)) return result;
  for (const row of state.rows) {
    if (!own(picks, row.category) || picks[row.category] === '' || picks[row.category] === row.current) continue;
    const choice = row.choices.find(item => item.id === picks[row.category]);
    if (!choice || (!choice.installed && !state.canInstall)) continue;
    result.picks[row.category] = choice.id;
    if (!choice.installed) result.install.push(choice.name);
    if (row.category === 'shell') result.shell = choice.name;
    else result.defaults.push(choice.name);
  }
  result.empty = Object.keys(result.picks).length === 0;
  result.password = result.install.length > 0 || result.shell !== '';
  return result;
}

function list(names, text) {
  if (names.length <= 1) return names.join('');
  return text('{items} and {last}', { items: names.slice(0, -1).join(', '), last: names[names.length - 1] });
}

// The confirmation shown before anything happens, in plain sentences.
export function confirmation(steps, text) {
  const t = typeof text === 'function' ? text : (source, args) => source.replace(/\{(\w+)\}/g, (_, key) => (args && own(args, key) ? args[key] : ''));
  if (!steps || steps.empty) return '';
  const lines = [];
  if (steps.install.length) lines.push(t('Pentad installs {apps}.', { apps: list(steps.install, t) }));
  if (steps.defaults.length) lines.push(t('Pentad makes {apps} the default.', { apps: list(steps.defaults, t) }));
  if (steps.shell) lines.push(t('{shell} becomes your command shell from the next login.', { shell: steps.shell }));
  lines.push(steps.password ? t('Your password is asked once.') : t('No password is needed.'));
  return lines.join(' ');
}

const failures = Object.freeze({
  denied: 'Nothing was installed: the password prompt was closed.',
  timeout: 'The install took too long and was stopped.',
  'no-pacman': 'Installing needs pacman. Pick apps that are already installed.',
  'no-pkexec': 'Installing needs polkit (pkexec).',
  'shell-not-allowed': 'The shell is not listed in /etc/shells, so it was not set.',
  'install-failed': 'The install failed. Check the network and try again.',
  preview: 'Preview only',
  'safe-mode': 'Read only in safe mode',
});

// The line after the step ran.
export function outcome(reply, text) {
  const t = typeof text === 'function' ? text : source => source;
  if (!isObject(reply)) return '';
  if (reply.ok !== true) return t(failures[reply.reason] || 'Something went wrong. Nothing was changed.');
  const missing = Array.isArray(reply.notFound) ? reply.notFound.length : 0;
  return missing > 0 ? t('Done, but some apps could not be made the default. Set them in Settings → Default apps.') : t('Done. Your apps are ready.');
}
