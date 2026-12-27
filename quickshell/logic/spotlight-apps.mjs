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

// A desktop ID is an identity, not a search query. Punctuation and namespaces matter:
// org.one.Viewer and org.two.Viewer are not the same app.
const token = value => String(value || '').trim().toLowerCase();
const desktopKey = app => token(app.id).replace(/\.desktop$/, '');
const wrappers = new Set(['env', 'flatpak', 'snap', 'sh', 'bash', 'python', 'python3', 'wine', 'electron', 'java', 'gtk-launch', 'xdg-open']);

function aliases(app) {
  const full = desktopKey(app), startup = token(app.startupClass);
  const names = new Set([full]);
  if (startup) names.add(startup);
  const short = full.split('.').pop();
  if (short && short !== 'desktop') names.add(short);
  const exec = String(app.exec || ''), name = token(program(exec));
  if (name && !wrappers.has(name) && !/:\/\//.test(exec)) names.add(name);
  return names;
}

// Build once per catalog, not once per launcher row/window binding. A short class is a fallback
// only if no second desktop entry claims it. A full desktop ID always beats a shared alias.
let priorCatalog = null, priorOwners = null;
function ownersOf(catalog) {
  if (catalog === priorCatalog && priorOwners) return priorOwners;
  const owners = new Map(), exact = new Map(), declared = new Map();
  for (const app of catalog) {
    if (!app || !app.id) continue;
    const id = desktopKey(app);
    exact.set(id, id);
    const startup = token(app.startupClass);
    if (startup) declared.set(startup, !declared.has(startup) || declared.get(startup) === id ? id : null);
    for (const key of aliases(app)) {
      if (!owners.has(key)) owners.set(key, id);
      else if (owners.get(key) !== id) owners.set(key, null);
    }
  }
  for (const [key, id] of exact) owners.set(key, declared.has(key) && declared.get(key) !== id ? null : id);
  priorCatalog = catalog; priorOwners = owners;
  return owners;
}

export function appWindow(app, windows, apps = []) {
  return appWindows(app, windows, apps)[0] || null;
}

// Order previews by recency, never infer a specific window from that order.
export function appWindows(app, windows, apps = [], ambiguousOnly = false) {
  if (!app || typeof app.id !== 'string' || !Array.isArray(windows)) return [];
  const id = desktopKey(app), keys = aliases(app), owners = ownersOf(Array.isArray(apps) ? apps : []);
  const found = [];
  for (const window of windows) {
    if (!window || typeof window.address !== 'string' || !/^0x[0-9a-f]{1,16}$/i.test(window.address)) continue;
    // A native app ID or current class owned by another entry wins over its old startup class.
    const values = [window.appId, window.class, window.initialClass].map(token).filter(Boolean);
    let match = false;
    for (const key of values) {
      if (owners.has(key)) {
        match = ambiguousOnly ? owners.get(key) === null && keys.has(key) : owners.get(key) === id;
        break;
      }
      if (keys.has(key)) { match = !ambiguousOnly; break; }
    }
    if (!match) continue;
    const order = Number.isInteger(window.focusHistoryID) && window.focusHistoryID >= 0 ? window.focusHistoryID : Infinity;
    found.push({ window, order });
  }
  return found.sort((a, b) => a.order === b.order ? 0 : a.order < b.order ? -1 : 1).map(item => item.window);
}
