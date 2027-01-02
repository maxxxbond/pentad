// Private, declarative shortcuts. No process, file, network, or plugin side effects.
import { aliasTarget, safeAliasCommand } from './spotlight-personalization.mjs';
import { desktopSteamKey, sourceSteamKey } from './spotlight-game-identity.mjs';
import { parseUriList } from './tool-catalog.mjs';
import { fileUri } from './local-file-uri.mjs';

const MAX_ACTIONS = 40;
const forbidden = /[\u0000-\u001f\u007f-\u009f\u061c\u200b-\u200f\u202a-\u202e\u2060-\u206f\ufeff]/;
export const shortcutId = id => typeof id === 'string' && /^shortcut-[a-z0-9][a-z0-9-]{0,63}$/.test(id);

// Reuse the host's HTTP(S) URI syntax; disallow credentials, invisible controls,
// backslashes (browser-dependent authority parsing), and multiple URI-list rows.
export function savedUrl(value) {
  if (typeof value !== 'string' || value.length > 2048 || value.trim() !== value
      || forbidden.test(value) || /[\s\\]/.test(value)) return '';
  const parsed = parseUriList(value);
  return parsed.ok && parsed.items.length === 1 && parsed.items[0].kind === 'url'
    && parsed.items[0].value === value ? value : '';
}
// An explicitly picked local location is a reveal-only reference, not an open/run URI.
// Normalize percent encoding once, rejecting ambiguous authority/path forms and controls.
export function localReference(value) {
  if (typeof value !== 'string' || value.length > 4096 || forbidden.test(value)
      || /[\s\\?#]/.test(value) || /%2f/i.test(value)) return null;
  const match = /^file:\/\/(?:localhost)?(\/[^/].*)$/.exec(value);
  if (!match) return null;
  let path;
  try { path = decodeURIComponent(match[1]).replace(/\/+$/, ''); } catch (_) { return null; }
  if (!path || forbidden.test(path) || /\\/.test(path)
      || path.slice(1).split('/').some(part=>!part || part==='.' || part==='..')) return null;
  try {
    const uri = fileUri(path);
    return uri.length <= 4096 ? { uri, path, label:path.slice(path.lastIndexOf('/')+1) } : null;
  } catch (_) { return null; }
}
export const isLocationKind = kind => kind === 'reveal-file' || kind === 'reveal-folder';

export function normalizeSavedAction(item) {
  if (!shortcutId(item?.id) || typeof item.label !== 'string' || forbidden.test(item.label)
      || !item.label.trim() || item.label.length > 80 || typeof item.home !== 'boolean') return null;
  let target = aliasTarget(item.target);
  if (target?.kind === 'shortcut') target = null; // No recursion or chains.
  if (!target && item.target?.kind === 'url') {
    const url = savedUrl(item.target.url);
    if (url) target = { kind: 'url', url };
  }
  if (!target && isLocationKind(item.target?.kind)) {
    const picked = localReference(item.target.uri);
    if (picked) target = {kind:item.target.kind,uri:picked.uri};
  }
  return target ? { id: item.id, label: item.label.trim(), home: item.home, target } : null;
}
export function parseSavedActions(input) {
  if (!Array.isArray(input) || input.length > MAX_ACTIONS) throw new Error('savedActions must be a bounded list');
  const ids = new Set();
  return input.map(item => {
    const action = normalizeSavedAction(item);
    if (!action || ids.has(action.id)) throw new Error('Invalid or duplicate saved action');
    ids.add(action.id);
    return action;
  });
}

// Build the available records only when the launcher/config/target catalog changes.
// The editor can also use this pure resolver against its current catalog.
export function compileSavedActions(input, apps = [], games = [], commands = []) {
  let records;
  try { records = parseSavedActions(input); } catch (_) { return { rows: [], byId: new Map() }; }
  const byApp = new Map(), byGame = new Map(), byCommand = new Map();
  const wantedApps = new Set(), wantedGames = new Set(), wantedCommands = new Set();
  for (const {target} of records) {
    if (target.kind === 'app') wantedApps.add(target.id);
    else if (target.kind === 'game') wantedGames.add(target.id);
    else if (target.kind === 'command') wantedCommands.add(target.id);
  }
  if (wantedApps.size || wantedGames.size) for (const app of apps.slice(0, 2000)) {
    const id = 'app-' + app.id;
    const key = wantedGames.size ? desktopSteamKey(app) : '';
    if (wantedApps.has(id) || wantedGames.has(key)) {
      const route = { kind: 'app', data: app, label: app.name };
      if (wantedApps.has(id)) byApp.set(id, route);
      if (wantedGames.has(key)) byGame.set(key, route);
    }
  }
  if (wantedGames.size) for (const game of games.slice(0, 500)) {
    const key = sourceSteamKey(game);
    if (wantedGames.has(key) && !byGame.has(key)) byGame.set(key, { kind:'game', data: game, label: game.title });
  }
  if (wantedCommands.size) for (const command of commands) if (wantedCommands.has(command.id) && safeAliasCommand(command))
    byCommand.set(command.id, { kind:'command', data: command, label:command.title });
  const rows = [], byId = new Map();
  for (const item of records) {
    const target = item.target;
    const route = target.kind === 'app' ? byApp.get(target.id)
      : target.kind === 'game' ? byGame.get(target.id)
      : target.kind === 'command' ? byCommand.get(target.id)
      : isLocationKind(target.kind) ? {kind:target.kind,data:target.uri,label:decodeURIComponent(target.uri.slice(target.uri.lastIndexOf('/')+1))}
      : {kind:'url', data:target.url, label:target.url.split(/[?#]/)[0]};
    // App/game/command targets must resolve. Local references are only syntactically checked
    // here: do not touch the disk while searching; revalidate type on explicit reveal.
    if (!route) continue;
    const row = { item, route, signature: JSON.stringify(item) };
    rows.push(row); byId.set(item.id, row);
  }
  return { rows, byId };
}
export function savedAliasTargets(index) {
  return index.rows.map(row => ({ kind:'shortcut', id:row.item.id, label:row.item.label }));
}

export function createSavedActionsProvider(index, aliases, fuzzyScore, heading) {
  function result(row, score, matchedAlias) {
    const {item, route, signature} = row;
    return {
      id:item.id, category:'source', source:'saved-actions', group:heading, title:item.label,
      subtitle:route.label, icon:'asset:material/tools/' + (route.kind === 'url' ? 'link-symbolic.svg' : isLocationKind(route.kind) ? 'folder-open-symbolic.svg' : 'star-symbolic.svg'),
      score, homeShortcut:item.home, matchedAlias, savedAction:signature,
      // Never include a runnable command or target in the public result action.
      actions:[{id:'saved-action', label:isLocationKind(route.kind) ? 'Show in folder' : 'Open', shortcut:'Enter', data:{id:item.id}}],
      preview:{type:'source',content:route.label,metadata:{}},
    };
  }
  return {
    id:'saved-actions', category:'app', matches:q=>!!q.trim(),
    browse(signal) { return Promise.resolve(signal?.aborted ? [] : index.rows.filter(row=>row.item.home).map(row=>result(row,0))); },
    search(query, signal) {
      if (signal?.aborted) return Promise.resolve([]);
      const rows = [];
      for (const row of index.rows) {
        const alias = aliases.get(row.item.id);
        const score = Math.max(fuzzyScore(query,row.item.label)*1.5, alias?.score || 0);
        if (score > 15) rows.push(result(row,score,alias?.alias));
      }
      return Promise.resolve(rows);
    },
  };
}

export function isSavedActionResult(result) {
  return result?.category === 'source' && result.source === 'saved-actions' && shortcutId(result.id);
}
// Match exactly what the selected row showed, including the target, not only its stable ID.
export function currentSavedAction(result, input, apps, games, commands) {
  if (!isSavedActionResult(result)) return null;
  const row = compileSavedActions(input,apps,games,commands).byId.get(result.id);
  return row && row.signature === result.savedAction ? row : null;
}
export function editSavedActionDocument(document, edit, apps, games, commands) {
  const values = (document.savedActions || []).slice();
  if (edit.original) {
    const i = values.findIndex(item=>JSON.stringify(normalizeSavedAction(item))===edit.original);
    if (i < 0) return {ok:false,reason:'stale'};
    if (!edit.remove && edit.action?.id !== values[i].id) return {ok:false,reason:'invalid'};
    values.splice(i,1);
  } else if (edit.remove) return {ok:false,reason:'stale'};
  if (!edit.remove) {
    const normalized = normalizeSavedAction(edit.action);
    if (!normalized || values.some(item=>item.id===normalized.id)) return {ok:false,reason:'invalid'};
    if (values.length >= MAX_ACTIONS) return {ok:false,reason:'limit'};
    if (!compileSavedActions([normalized],apps,games,commands).rows.length) return {ok:false,reason:'unavailable'};
    values.push(normalized);
  }
  return {ok:true,document:Object.assign({},document,{savedActions:values})};
}
