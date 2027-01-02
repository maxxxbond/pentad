// Local, bounded personalization for launch candidates. No launch or persistent state here.
import { desktopSteamKey, sourceSteamKey } from './spotlight-game-identity.mjs';
import { validToolCommand } from './spotlight-tool-commands.mjs';
const MAX_ALIASES = 200;
const RESERVED = new Set(['cb', 'game', 'ssh', 'code', 'tmux', 'notes', 'shot', 'snip', 'ask']);
const aliasText = value => typeof value === 'string' ? value.normalize('NFKC').trim().toLowerCase() : '';
export function normalizedAlias(value) {
  const clean = aliasText(value);
  // QV4 does not implement Unicode property escapes consistently. Permit a single
  // visible Unicode token; reject ASCII syntax and common invisible/spoofing controls.
  if (!clean || clean.length > 32 || RESERVED.has(clean)
      || /^[0-9_-]+$/.test(clean) || /^[ _-]/.test(clean)
      || /[\s\u0000-\u001f\u007f-\u009f\u00ad\u034f\u061c\u115f\u1160\u17b4\u17b5\u180b-\u180f\u200b-\u200f\u202a-\u202e\u2060-\u206f\u3164\ufe00-\ufe0f\ufeff\uffa0]/.test(clean)) return '';
  for (const char of clean) {
    const code = char.codePointAt(0);
    if ((code < 128 && !/[a-z0-9_-]/.test(char))
        || (code >= 0xd800 && code <= 0xdfff)
        || (code >= 0xe0000 && code <= 0xe0fff)
        || (code >= 0xfdd0 && code <= 0xfdef) || (code & 0xffff) >= 0xfffe) return '';
  }
  return clean;
}
export function parseAppAliases(value) {
  if (!Array.isArray(value) || value.length > MAX_ALIASES) throw new Error('appAliases must be a bounded list');
  const seen = new Set();
  return value.map(item => {
    const alias = normalizedAlias(item?.alias);
    const id = item?.id;
    if (!alias || typeof id !== 'string' || !/^app-[^\u0000-\u001f\u007f]{1,507}$/.test(id))
      throw new Error('Invalid application alias');
    if (seen.has(alias)) throw new Error('Duplicate application alias');
    seen.add(alias);
    return { alias, id };
  });
}
// Tagged targets are references to existing host identities, never argv or a URI.
export function aliasTarget(value) {
  const id = value?.id;
  if (typeof id !== 'string' || id.length >= 512) return null;
  if (value.kind === 'app' && /^app-[^\u0000-\u001f\u007f]{1,507}$/.test(id)) return { kind: 'app', id };
  if (value.kind === 'shortcut' && /^shortcut-[a-z0-9][a-z0-9-]{0,63}$/.test(id)) return { kind: 'shortcut', id };
  if (value.kind === 'game' && /^steam-[1-9][0-9]{0,9}$/.test(id) && Number(id.slice(6)) <= 4294967295) return { kind: 'game', id };
  if (value.kind === 'command' && /^cmd-[a-zA-Z0-9._-]{1,128}$/.test(id) && id !== 'cmd-run' && id !== 'cmd-run-terminal') return { kind: 'command', id };
  return null;
}
export function parseLaunchAliases(value) {
  if (!Array.isArray(value) || value.length > MAX_ALIASES) throw new Error('launchAliases must be a bounded list');
  const seen = new Set();
  return value.map(item => {
    const alias = normalizedAlias(item?.alias), target = aliasTarget(item?.target);
    if (!alias || !target) throw new Error('Invalid launch alias');
    if (seen.has(alias)) throw new Error('Duplicate launch alias');
    seen.add(alias);
    return { alias, target };
  });
}
export function targetKey(target) { return target ? target.kind + ':' + target.id : ''; }
export function safeAliasCommand(command) {
  return !!aliasTarget({ kind: 'command', id: command?.id })
    && (['settings', 'mode', 'bar'].includes(command?.run?.kind) || validToolCommand(command));
}

// Compile only local config and reserved source keywords. Legacy appAliases remain readable.
export function compileAliasIndex(aliases, reservedKeywords = [], launchAliases = []) {
  const reserved = new Set(reservedKeywords.map(aliasText));
  const owners = new Map(), conflicts = new Set();
  function insert(item, target) {
    const alias = normalizedAlias(item?.alias);
    if (!alias || reserved.has(alias) || !target) return;
    if (!owners.has(alias)) owners.set(alias, target);
    else if (targetKey(owners.get(alias)) !== targetKey(target)) {
      owners.set(alias, null); conflicts.add(alias);
    }
  }
  for (const item of Array.isArray(aliases) ? aliases.slice(0, MAX_ALIASES) : [])
    insert(item, aliasTarget({ kind: 'app', id: item?.id }));
  const remaining = MAX_ALIASES - Math.min(MAX_ALIASES, Array.isArray(aliases) ? aliases.length : 0);
  for (const item of Array.isArray(launchAliases) ? launchAliases.slice(0, remaining) : [])
    insert(item, aliasTarget(item?.target));
  return { reserved, conflicts, owners: Array.from(owners).filter(entry => !!entry[1]) };
}

export function matchAliasIndex(query, index, identity = null, commands = []) {
  const clean = normalizedAlias(query);
  const matches = new Map();
  if (!clean || !index || index.reserved.has(clean)) return matches;
  for (const [alias, target] of index.owners) {
    if (!alias.startsWith(clean)) continue;
    let id = '';
    if (target.kind === 'app') id = target.id;
    else if (target.kind === 'game') {
      const route = identity?.routes[target.id];
      id = route?.app || route?.source || '';
    } else if (target.kind === 'shortcut') id = target.id;
    else if (commands.some(command => command.id === target.id && safeAliasCommand(command))) id = target.id;
    if (!id) continue;
    const candidate = { alias, exact: alias === clean, score: alias === clean ? 200 : 120 + 10 * clean.length / alias.length };
    if (!matches.has(id) || candidate.score > matches.get(id).score) matches.set(id, candidate);
  }
  return matches;
}

export function aliasMatches(query, aliases, reservedKeywords = []) {
  return normalizedAlias(query) ? matchAliasIndex(query, compileAliasIndex(aliases, reservedKeywords)) : new Map();
}

// Settings may list only currently validated local targets. No source is run by the editor.
export function aliasEditorTargets(catalog, gameItems, commands, shortcuts = []) {
  const targets = [], byGame = Object.create(null);
  for (const app of Array.isArray(catalog) ? catalog.slice(0, 2000) : []) {
    if (!app || typeof app.id !== 'string') continue;
    const id = 'app-' + app.id;
    if (!aliasTarget({kind:'app',id}) || typeof app.name !== 'string') continue;
    targets.push({kind:'app',id,label:app.name});
    const key = desktopSteamKey(app);
    if (key) byGame[key] = app.name;
  }
  for (const item of Array.isArray(gameItems) ? gameItems.slice(0, 500) : []) {
    const key = sourceSteamKey(item);
    if (key && !byGame[key]) byGame[key] = item.title;
  }
  for (const key of Object.keys(byGame)) targets.push({kind:'game',id:key,label:byGame[key]});
  for (const command of Array.isArray(commands) ? commands : [])
    if (safeAliasCommand(command)) targets.push({kind:'command',id:command.id,label:command.title});
  targets.push(...shortcuts);
  return targets.sort((a,b)=>a.label.localeCompare(b.label) || targetKey(a).localeCompare(targetKey(b)));
}

export function aliasEditorRows(document = {}, targets = [], reservedKeywords = []) {
  const allowed = new Set(targets.map(targetKey));
  const reserved = new Set(reservedKeywords.map(aliasText));
  const rows = [];
  for (const item of document.appAliases || []) rows.push({ format:'legacy', alias:item.alias, target:{kind:'app',id:item.id}, signature:JSON.stringify(item) });
  for (const item of document.launchAliases || []) rows.push({ format:'typed', alias:item.alias, target:item.target, signature:JSON.stringify(item) });
  const counts = Object.create(null);
  for (const row of rows) counts[row.alias] = (counts[row.alias] || 0) + 1;
  return rows.map(row=>Object.assign(row,{problem:reserved.has(row.alias) || counts[row.alias] > 1 ? 'conflict'
    : !allowed.has(targetKey(row.target)) ? 'unavailable' : ''}));
}

// Make a single validated document edit; a stale selected row is never overwritten.
export function editAliasDocument(document, edit, targets, reservedKeywords = []) {
  const legacy = (document.appAliases || []).slice(), typed = (document.launchAliases || []).slice();
  if (edit.original) {
    const list = edit.original.format === 'legacy' ? legacy : typed;
    const index = list.findIndex(item => JSON.stringify(item) === edit.original.signature);
    if (index < 0) return {ok:false,reason:'stale'};
    list.splice(index,1);
  }
  if (!edit.remove) {
    const alias = normalizedAlias(edit.alias), target = aliasTarget(edit.target);
    if (!alias || !target) return {ok:false,reason:'invalid'};
    if (reservedKeywords.map(aliasText).includes(alias) || legacy.some(item=>item.alias===alias) || typed.some(item=>item.alias===alias))
      return {ok:false,reason:'conflict'};
    if (!targets.some(item=>targetKey(item)===targetKey(target))) return {ok:false,reason:'unavailable'};
    if (legacy.length + typed.length >= MAX_ALIASES) return {ok:false,reason:'limit'};
    typed.push({alias,target});
  } else if (!edit.original) return {ok:false,reason:'stale'};
  // Preserve unknown and unrelated fields. Only the explicitly edited legacy record migrates.
  return {ok:true,document:Object.assign({},document,{appAliases:legacy,launchAliases:typed})};
}
