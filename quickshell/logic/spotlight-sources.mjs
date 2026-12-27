// Spotlight results beyond the built-in kinds: open windows, Pentad commands (the ">" mode) and
// result sources, lists of items that widgets and the built-in sources (SSH hosts, editor projects,
// terminal sessions, notes) hand to Spotlight. Everything a source sends is untrusted: it is
// validated here before it can become a result or an action.
import { otherLayoutQueries } from './keyboard-layout.mjs';
import { detectIntent } from './spotlight-intent.mjs';
import { isGameTool } from './game-identification.mjs';
import { fuzzyScore, searchIndexedApps, layoutMatch, localMatchOrder } from './spotlight-providers.mjs';

const MAX_QUERY = 256;
const MAX_SOURCE_ITEMS = 500;
const MAX_WINDOWS = 200;
export const COMMAND_PREFIX = '>';
// Schemes a source may open; anything else (javascript:, data:, …) is refused.
const OPEN_SCHEMES = /^(?:https?|mailto|file|obsidian|vscode|vscodium|cursor|zed|steam|heroic|lutris|spotify|tg|discord):/i;

// English text with {name} placeholders, for callers that pass no translation function.
const english = (source, args) => String(source).replace(/\{(\w+)\}/g, (match, key) => args && key in args ? String(args[key]) : match);
const cleanText = (value, limit) => typeof value === 'string'
  ? value.replace(/[\u0000-\u001f\u007f]/g, ' ').trim().slice(0, limit) : '';
const action = (id, label, shortcut, data) => ({ id, label, shortcut, data });

// The text after the ">" prefix, or null when the query is not a command query.
export function commandQuery(query) {
  const trimmed = typeof query === 'string' ? query.trim().slice(0, MAX_QUERY) : '';
  return trimmed.startsWith(COMMAND_PREFIX) ? trimmed.slice(COMMAND_PREFIX.length).trim() : null;
}

function validArgv(value) {
  if (!Array.isArray(value) || !value.length || value.length > 64) return null;
  const argv = [];
  for (const part of value) {
    if (typeof part !== 'string' || part.length > 4096 || part.includes('\0')) return null;
    argv.push(part);
  }
  return argv[0] ? argv : null;
}

// One action of a source item: { label, run: [argv] } runs a program, { label, terminal: [argv] }
// runs it in the user's terminal, { label, open: url-or-path } opens it, { label, copy: text } copies.
export function parseSourceAction(input) {
  if (!input || typeof input !== 'object' || Array.isArray(input)) return null;
  const label = cleanText(input.label, 80);
  if (!label) return null;
  for (const kind of ['run', 'terminal']) {
    if (input[kind] === undefined) continue;
    const argv = validArgv(input[kind]);
    return argv ? { label, kind, argv } : null;
  }
  if (typeof input.open === 'string') {
    const target = input.open.trim();
    if (target.length > 4096 || !(target.startsWith('/') || OPEN_SCHEMES.test(target))) return null;
    return { label, kind: 'open', target };
  }
  if (typeof input.copy === 'string' && input.copy.length <= 65536) return { label, kind: 'copy', text: input.copy };
  return null;
}

// A picture file on this machine (an absolute path to PNG, JPEG or WebP), or ''.
const PICTURE = /\.(?:png|jpe?g|webp)$/i;
function localPicture(value) {
  const path = cleanText(value, 1024);
  return path.startsWith('/') && !path.includes('/../') ? path : '';
}
// Item icons that are pictures (game art, avatars) keep their colours; icon names and SVG files are
// drawn as symbols in the text colour.
export function pictureIcon(icon) {
  return typeof icon === 'string' && icon.startsWith('/') && PICTURE.test(icon);
}

// Validates the items a source printed. Items without a title or a usable first action are dropped;
// ids are made unique within the source.
export function parseSourceItems(input, sourceId) {
  const list = Array.isArray(input) ? input : input && Array.isArray(input.items) ? input.items : [];
  const items = [], seen = new Set();
  for (const raw of list.slice(0, MAX_SOURCE_ITEMS * 2)) {
    if (!raw || typeof raw !== 'object' || Array.isArray(raw)) continue;
    const title = cleanText(raw.title, 256);
    const actions = (Array.isArray(raw.actions) ? raw.actions : []).slice(0, 8).map(parseSourceAction).filter(Boolean);
    if (!title || !actions.length) continue;
    const key = cleanText(raw.id, 200) || title;
    if (seen.has(key)) continue;
    seen.add(key);
    items.push({
      id: `src-${sourceId}-${key}`, title, subtitle: cleanText(raw.subtitle, 512),
      icon: cleanText(raw.icon, 512), image: localPicture(raw.image),
      keywords: (Array.isArray(raw.keywords) ? raw.keywords : []).slice(0, 16).map(word => cleanText(word, 64)).filter(Boolean),
      actions,
    });
    if (items.length >= MAX_SOURCE_ITEMS) break;
  }
  return items;
}

// A source declaration from a widget manifest or the built-in list, made safe to use.
export function parseSourceDeclaration(input, owner = '') {
  if (!input || typeof input !== 'object' || Array.isArray(input)) return null;
  const id = typeof input.id === 'string' && /^[a-z0-9][a-z0-9._-]{0,63}$/.test(input.id) ? input.id : '';
  const title = cleanText(input.title, 64);
  const list = validArgv(input.list);
  if (!id || !title || !list) return null;
  const keyword = typeof input.keyword === 'string' && /^[a-z0-9]{1,16}$/.test(input.keyword) ? input.keyword : '';
  const ttl = Number.isInteger(input.cacheSeconds) ? Math.max(0, Math.min(86400, input.cacheSeconds)) : 60;
  // A query source is asked again for every text typed after its keyword, so it needs one and
  // cannot also be a command source.
  const live = input.query === true;
  if (live && (!keyword || input.commands === true)) return null;
  return { id: owner ? `${owner}.${id}` : id, title, keyword, list, cacheSeconds: ttl, query: live,
    commands: input.commands === true, global: live ? false : input.global !== false, icon: cleanText(input.icon, 512) };
}

// The text typed after a source's keyword ("pkg fire" gives "fire"), or null when the query does
// not address the source. A query source is run with this text as its last argument.
export function sourceQueryText(query, source) {
  const raw = typeof query === 'string' ? query.trim().slice(0, MAX_QUERY) : '';
  if (!source || !source.keyword || commandQuery(raw) !== null) return null;
  if (raw === source.keyword) return '';
  return raw.startsWith(source.keyword + ' ') ? raw.slice(source.keyword.length).trim() : null;
}

// Only an ordinary local search can have a second reading. Source keywords belong
// to their providers, even if a keyboard mapping also spells an installed app.
export function layoutSearchQueries(query, keyboard, sources = []) {
  const intent = detectIntent(query);
  if (intent.mode !== 'all' || intent.isMathExpression || sources.some(source => sourceQueryText(query, source) !== null)) return [];
  return otherLayoutQueries(query, keyboard);
}

function itemScore(query, item) {
  const title = fuzzyScore(query, item.title);
  const subtitle = item.subtitle ? fuzzyScore(query, item.subtitle) * 0.6 : 0;
  const keywords = item.keywords.reduce((best, word) => Math.max(best, fuzzyScore(query, word) * 0.9), 0);
  return Math.max(title, subtitle, keywords);
}

function sourceResult(source, item, score) {
  return {
    id: item.id, category: 'source', source: source.id, group: source.title, title: item.title,
    subtitle: item.subtitle, icon: item.icon || source.icon, score,
    actions: item.actions.map((entry, index) => action(`source-${index}`, entry.label, index === 0 ? 'Enter' : '', entry)),
    preview: { type: 'source', content: item.content || item.subtitle || item.title, image: item.image || '', metadata: { Source: source.title } },
  };
}

// Results of one source for a query. A source with a keyword ("ssh") lists everything after
// "ssh " on its own; without it, its items join the general search once two characters are typed.
// Command sources answer only after the ">" prefix. A query source did the matching itself: its
// items are shown in the order it printed them, and only while they answer the text now typed
// (`answered` is the text the items were printed for).
export function searchSource(query, source, items, answered = '') {
  const raw = typeof query === 'string' ? query.trim().slice(0, MAX_QUERY) : '';
  if (!source || !Array.isArray(items)) return [];
  if (source.query) {
    const typed = sourceQueryText(raw, source);
    if (!typed || typed !== answered) return [];
    return items.slice(0, 100).map((item, index) => sourceResult(source, item, 110 - index * 0.01));
  }
  const command = commandQuery(raw);
  let text;
  let own = false;
  if (source.commands) {
    if (command === null) return [];
    text = command;
  } else {
    if (command !== null) return [];
    if (source.keyword && (raw === source.keyword || raw.startsWith(source.keyword + ' '))) {
      text = raw.slice(source.keyword.length).trim();
      own = true;
    } else if (source.global && raw.length >= 2) text = raw;
    else return [];
  }
  const results = [];
  for (const item of items) {
    if (!text) { if (own || source.commands) results.push(sourceResult(source, item, 60 - results.length * 0.01)); continue; }
    const score = itemScore(text, item);
    // Sources rank below applications (which score up to 150) unless asked for by keyword.
    if (score > 15) results.push(sourceResult(source, item, own ? score + 50 : score * 0.7));
  }
  return results.sort((a, b) => b.score - a.score).slice(0, own || source.commands ? 100 : 8);
}

// Launchers write desktop shortcuts for their games ("steam steam://rungameid/730"), and a game
// source lists the same game with its art. Applications whose command opens a link that a source
// item opens first are left out, so each game shows once.
export function withoutSourceDuplicates(apps, itemLists) {
  const links = [];
  for (const items of Array.isArray(itemLists) ? itemLists : []) {
    for (const item of Array.isArray(items) ? items : []) {
      const first = item?.actions?.[0];
      // Links only: a file path or file: link names a document, which an app may open too.
      if (first?.kind === 'open' && !first.target.startsWith('/') && !/^file:/i.test(first.target)) links.push(first.target);
    }
  }
  if (!links.length || !Array.isArray(apps)) return apps;
  return apps.filter(app => {
    const exec = String(app?.exec || '').replace(/["']/g, ' ');
    for (const link of links) {
      const at = exec.indexOf(link);
      // The link must end where the argument ends: rungameid/73 is not rungameid/730.
      if (at >= 0 && /^\s?$/.test(exec.charAt(at + link.length))) return false;
    }
    return true;
  });
}

// The games mode ("game", "game astro"): only games answer, not every app, command or window
// whose name or keywords happen to say "game". The text after the keyword, or null outside it.
export const GAMES_KEYWORD = 'game';
export function gamesQueryText(query) {
  const raw = typeof query === 'string' ? query.trim().toLocaleLowerCase() : '';
  if (raw === GAMES_KEYWORD) return '';
  return raw.startsWith(GAMES_KEYWORD + ' ') ? raw.slice(GAMES_KEYWORD.length).trim() : null;
}

const normalTitle = title => String(title || '').toLocaleLowerCase().replace(/[\s\-_:.,;'"’!?™®©()[\]]+/g, '');

// The desktop entries that are games: the Game category, not a launcher or a settings panel, and
// not a game a game source already lists (by the link it opens or by its title).
export function gameApps(apps, gameItems = []) {
  if (!Array.isArray(apps)) return [];
  const items = Array.isArray(gameItems) ? gameItems : [];
  const titles = new Set(items.map(item => normalTitle(item?.title)).filter(Boolean));
  const own = withoutSourceDuplicates(apps, [items]);
  return own.filter(app => {
    const categories = Array.isArray(app?.categories) ? app.categories : [];
    if (!categories.some(category => String(category).toLocaleLowerCase() === 'game')) return false;
    if (categories.some(category => String(category).toLocaleLowerCase() === 'settings')) return false;
    if (isGameTool(app.id)) return false;
    return !titles.has(normalTitle(app.name));
  });
}

// Game apps in the games mode, ranked with the games source's own items (60 at rest, the match
// score plus 50 once a name is typed) and shown under the same heading.
export function createGameAppsProvider(apps, heading = 'Games') {
  const list = Array.isArray(apps) ? apps : [];
  return {
    id: 'game-apps', category: 'app',
    matches: query => gamesQueryText(query) !== null,
    search(query, signal) {
      const text = gamesQueryText(query);
      if (signal?.aborted || text === null) return Promise.resolve([]);
      return Promise.resolve(searchIndexedApps(text, list).map((result, index) =>
        Object.assign(result, { group: heading, score: text ? result.score + 50 : 60 - index * 0.01 })));
    },
  };
}

export function createSourceProvider(source, items, answered = '') {
  return {
    // A command source answers in the ">" mode, which only asks providers of the command category.
    id: `source-${source.id}`, category: source.commands ? 'command' : 'source',
    matches: query => typeof query === 'string' && query.trim().length > 0,
    search(query, signal) { return Promise.resolve(signal?.aborted ? [] : searchSource(query, source, items, answered)); },
  };
}

// Open windows from Hyprland. `apps` is the application catalog, used to find each window's icon.
export function windowIcon(windowClass, apps = []) {
  const name = String(windowClass || '').trim();
  if (!name) return 'application-x-executable';
  const lower = name.toLowerCase();
  const short = lower.split('.').pop();
  const app = (Array.isArray(apps) ? apps : []).find(entry => {
    const id = String(entry?.id || '').replace(/\.desktop$/, '').toLowerCase();
    return id === lower || id.split('.').pop() === short;
  });
  return app?.iconName || name;
}

export function searchWindows(query, windows, apps = [], layoutQueries = []) {
  const clean = typeof query === 'string' ? query.trim().slice(0, MAX_QUERY) : '';
  if (!clean || commandQuery(clean) !== null || !Array.isArray(windows)) return [];
  const results = [];
  for (const window of windows.slice(0, MAX_WINDOWS)) {
    if (!window || typeof window.address !== 'string' || !/^0x[0-9a-f]+$/i.test(window.address)) continue;
    const title = cleanText(window.title, 256), windowClass = cleanText(window.class, 128);
    const score = Math.max(fuzzyScore(clean, title), fuzzyScore(clean, windowClass) * 0.9);
    const match = score <= 15 && layoutQueries.length ? layoutMatch(layoutQueries, title, windowClass) : null;
    if (score <= 15 && !match) continue;
    const workspace = cleanText(String(window.workspace ?? ''), 32);
    results.push({ address: window.address, instanceId: window.instanceId, title, windowClass, workspace,
      score: (match ? match.score : score) * 0.9, layoutQuery: match?.layoutQuery });
  }
  // An icon lookup can walk the entire app list. Resolve only the retained windows,
  // even when a short alternate spelling matches hundreds of browser tabs.
  return results.sort(localMatchOrder).slice(0, 10).map(({ address, instanceId, title, windowClass, workspace, score, layoutQuery }) => ({
    id: `window-${address}`, category: 'window', title: title || windowClass, subtitle: windowClass,
    icon: windowIcon(windowClass, apps), score, workspace, layoutQuery,
    actions: [action('focus-window', 'Switch to window', 'Enter', instanceId ? { address, instanceId } : { address })],
    preview: { type: 'window', content: title, metadata: { Application: windowClass, Workspace: workspace } },
  }));
}

// A deliberate app click with multiple windows needs a choice, not a guessed workspace.
export function windowChoiceResults(matches, appResult, workspaceLabel) {
  return matches.map(w => ({
    id: 'window-' + w.instanceId, category: 'window', title: w.title || appResult.title,
    subtitle: [w.output, workspaceLabel(w.workspace)].filter(Boolean).join(' · '),
    icon: appResult.icon, score: 0, workspace: w.workspace,
    actions: [action('focus-window', 'Switch to window', 'Enter', { address: w.address, instanceId: w.instanceId })],
    preview: { type: 'window', content: w.title, metadata: { Application: appResult.title, Workspace: w.workspace } },
  }));
}

export function createWindowsProvider(windows, apps, layoutQueries = []) {
  return {
    id: 'windows', category: 'window',
    matches: query => typeof query === 'string' && query.trim().length > 0 && commandQuery(query) === null,
    search(query, signal) { return Promise.resolve(signal?.aborted ? [] : searchWindows(query, windows, apps, layoutQueries)); },
  };
}

// Pentad's own commands for the ">" mode. Each command carries `run`, which the shell executes:
// { kind: 'settings', page }, { kind: 'session', action }, { kind: 'bar', action } or
// { kind: 'shell', argv, terminal }. `text` translates English text (services.text); titles are
// matched in the interface language, keywords stay English.
export function shellCommands({ pages = [], tools = [], modes = [], text = english } = {}) {
  const t = typeof text === 'function' ? text : english;
  const commands = [];
  const add = (id, title, icon, run, keywords = []) => commands.push({ id: `cmd-${id}`, title, icon, run, keywords });
  add('settings', t('Open Settings'), 'asset:material/tools/extension-symbolic.svg', { kind: 'settings', page: '' }, ['preferences']);
  for (const page of Array.isArray(pages) ? pages : []) {
    if (!page || typeof page.id !== 'string' || typeof page.label !== 'string') continue;
    add(`settings-${page.id}`, t('{page} settings', { page: t(page.label) }), page.icon ? `asset:${page.icon}` : '',
      { kind: 'settings', page: page.id }, Array.isArray(page.keywords) ? page.keywords.slice(0, 16) : []);
  }
  for (const tool of Array.isArray(tools) ? tools : []) {
    if (!tool || typeof tool.id !== 'string' || typeof tool.label !== 'string') continue;
    const verb = tool.kind === 'toggle' ? t('Toggle {tool}', { tool: t(tool.label).toLowerCase() }) : t(tool.label);
    add(`bar-${tool.id}`, verb, tool.icon ? `asset:material/${tool.icon}` : '', { kind: 'bar', action: barAction(tool.id) });
  }
  for (const mode of modes) add('mode-' + mode.id, t('{name} mode', { name: mode.name }),
    'asset:' + mode.icon, { kind: 'mode', id: mode.id }, ['mode', mode.name]);
  add('mode-off', t('Turn off mode'), 'asset:material/activity/target-symbolic.svg', { kind: 'mode', id: '' });
  add('lock', t('Lock screen'), 'asset:material/lock-symbolic.svg', { kind: 'session', action: 'lock' });
  add('logout', t('Log out'), 'asset:material/logout-symbolic.svg', { kind: 'session', action: 'logout' });
  add('reboot', t('Restart'), 'asset:material/restart-symbolic.svg', { kind: 'session', action: 'reboot' }, ['reboot']);
  add('poweroff', t('Shut down'), 'asset:material/power-symbolic.svg', { kind: 'session', action: 'poweroff' }, ['power off']);
  return commands;
}

// Bar tool ids to the action names the bar dispatches.
export function barAction(id) {
  return ({ imageSearch: 'image-search', qrScan: 'qr-scan', audioOutput: 'audio-output' })[id] || id;
}

function commandResult(command, score) {
  return {
    id: command.id, category: 'command', title: command.title, subtitle: command.subtitle || '',
    icon: command.icon, score, run: command.run,
    actions: [action('run-command', 'Run', 'Enter', command.run)],
    preview: { type: 'command', content: command.title, metadata: {} },
  };
}

// Commands matching the text after ">". Text that matches nothing well can still be run as a
// program: "Run" starts it in the background, "Run in terminal" opens it in the terminal.
export function searchCommands(query, commands, translate = english) {
  const t = typeof translate === 'function' ? translate : english;
  const typed = commandQuery(query);
  if (typed === null || !Array.isArray(commands)) return [];
  const results = [];
  for (const command of commands) {
    const score = typed ? Math.max(fuzzyScore(typed, command.title),
      ...(command.keywords || []).map(word => fuzzyScore(typed, word) * 0.8)) : 50;
    if (score > 15) results.push(commandResult(command, score));
  }
  results.sort((a, b) => b.score - a.score || a.title.localeCompare(b.title));
  if (typed && typed.length <= 1024) {
    const argv = ['sh', '-c', typed];
    results.push(commandResult({ id: 'cmd-run', title: t('Run {command}', { command: typed }), subtitle: t('Shell command'),
      icon: 'asset:material/tools/input-symbolic.svg', run: { kind: 'shell', argv, terminal: false } }, 12));
    results.push(commandResult({ id: 'cmd-run-terminal', title: t('Run {command} in terminal', { command: typed }), subtitle: t('Shell command'),
      icon: 'asset:material/tools/input-symbolic.svg', run: { kind: 'shell', argv, terminal: true } }, 11));
  }
  return results;
}

export function createCommandsProvider(commands, translate = english) {
  return {
    id: 'commands', category: 'command',
    matches: query => commandQuery(query) !== null,
    search(query, signal) { return Promise.resolve(signal?.aborted ? [] : searchCommands(query, commands, translate)); },
  };
}
