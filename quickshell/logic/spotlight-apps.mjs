// Desktop files that only differ by file name (copies such as code.desktop and vscode.desktop with
// the same Name and Exec) collapse into one entry; field codes like %F do not count.
const launchKey = app => app.name.trim().toLowerCase() + '\n'
  + app.exec.replace(/%[a-zA-Z%]/g, ' ').trim().replace(/\s+/g, ' ');
const program = exec => (exec.trim().split(/\s+/)[0] || '').split('/').pop();

// Of duplicates, keep the one in the launch history, then the one named after its program, then the shortest id.
function preferredCopy(current, candidate, preferred) {
  const rank = app => [preferred.has('app-' + app.id) ? 0 : 1,
    app.id === program(app.exec) + '.desktop' ? 0 : 1, app.id.length];
  const a = rank(current), b = rank(candidate);
  for (let i = 0; i < a.length; i++) if (a[i] !== b[i]) return b[i] < a[i] ? candidate : current;
  return candidate.id < current.id ? candidate : current;
}

export function indexApplications(entries, preferredIds = []) {
  const apps = [];
  const preferred = new Set(Array.isArray(preferredIds) ? preferredIds : []);
  const seen = new Set();
  for (let i = 0; entries && i < Math.min(entries.length, 2000); i++) {
    const entry = entries[i];
    if (!entry || entry.noDisplay || typeof entry.id !== 'string' || !entry.id
        || typeof entry.name !== 'string' || !entry.name.trim() || seen.has(entry.id)) continue;
    seen.add(entry.id);
    const keywords = [];
    for (let k = 0; entry.keywords && k < Math.min(entry.keywords.length, 100); k++) {
      if (typeof entry.keywords[k] === 'string') keywords.push(entry.keywords[k]);
    }
    if (entry.genericName) keywords.push(String(entry.genericName));
    const categories = [];
    for (let k = 0; entry.categories && k < Math.min(entry.categories.length, 32); k++) {
      if (typeof entry.categories[k] === 'string') categories.push(entry.categories[k]);
    }
    // Quickshell 0.3 reports the command as an argument list; execString is empty there.
    const command = Array.isArray(entry.command) || (entry.command && typeof entry.command.length === 'number')
      ? Array.from(entry.command).map(String).join(' ') : '';
    apps.push({ id: entry.id + '.desktop', name: entry.name, comment: String(entry.comment || ''),
      iconName: String(entry.icon || ''), exec: String(entry.execString || command), keywords, categories,
      startupClass: String(entry.startupClass || '') });
  }
  const unique = new Map();
  for (const app of apps) {
    const key = app.exec.trim() ? launchKey(app) : 'id\n' + app.id;
    unique.set(key, unique.has(key) ? preferredCopy(unique.get(key), app, preferred) : app);
  }
  return Array.from(unique.values()).sort((a, b) => a.name.localeCompare(b.name) || a.id.localeCompare(b.id));
}

// Icons to try, in order, for a launcher entry. Steam writes `steam_icon_<appid>` into game shortcuts
// but only some icon themes ship those, so a game then uses the icon Steam cached for it (a path from
// `steamIcons`, appid to file), then the Steam icon, before the generic one.
export function iconCandidates(name, steamIcons = {}) {
  const icon = String(name || '').trim();
  const names = [icon];
  const game = /^steam_icon_(\d+)$/.exec(icon);
  if (game) {
    const cached = Object.prototype.hasOwnProperty.call(steamIcons || {}, game[1]) ? steamIcons[game[1]] : '';
    if (typeof cached === 'string' && cached.startsWith('/')) names.push(cached);
    names.push('steam');
  }
  names.push('application-x-executable');
  return names.filter(Boolean);
}

// Window classes and desktop ids compare without case, a ".desktop" suffix or punctuation.
const classToken = value => String(value || '').toLowerCase().replace(/\.desktop$/, '').replace(/[^a-z0-9]+/g, '');
const lastPart = value => String(value || '').replace(/\.desktop$/, '').split('.').pop();

// The open window that belongs to a launcher entry, most recently focused first, or null.
// A window matches by its class (or the class it started with) against the desktop id, the last
// part of a reverse-DNS id (org.mozilla.firefox and "firefox"), StartupWMClass, and the program
// name. The program only counts when no other entry runs it and it gets no URL: Steam games all run
// `steam steam://…` and browser web apps run the browser, and those must still launch.
export function appWindow(app, windows, apps = []) {
  return appWindows(app, windows, apps)[0] || null;
}

// Every open window of an app, most recently focused first.
export function appWindows(app, windows, apps = []) {
  if (!app || typeof app.id !== 'string' || !Array.isArray(windows)) return [];
  const keys = new Set([classToken(app.id), classToken(app.startupClass)]);
  if (app.id.replace(/\.desktop$/, '').includes('.')) keys.add(classToken(lastPart(app.id)));
  const exec = String(app.exec || '');
  const name = program(exec);
  if (name && !/:\/\//.test(exec)) {
    let shared = 0;
    for (let i = 0; Array.isArray(apps) && i < apps.length && shared < 2; i++) if (program(String(apps[i]?.exec || '')) === name) shared++;
    if (shared <= 1) keys.add(classToken(name));
  }
  keys.delete('');
  const found = [];
  for (const window of windows) {
    if (!window || typeof window.address !== 'string' || !/^0x[0-9a-f]+$/i.test(window.address)) continue;
    const classes = [window.class, window.initialClass].filter(Boolean);
    if (!classes.some(value => keys.has(classToken(value)) || (String(value).includes('.') && keys.has(classToken(lastPart(value))))))
      continue;
    const order = Number.isInteger(window.focusHistoryID) && window.focusHistoryID >= 0 ? window.focusHistoryID : Infinity;
    found.push({ window, order });
  }
  // A stable sort keeps listing order among windows Hyprland gives no focus history.
  return found.sort((a, b) => (a.order === b.order ? 0 : a.order < b.order ? -1 : 1)).map(item => item.window);
}
