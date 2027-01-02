// Canonical Steam identity for ranking only. Provider and desktop action IDs remain
// distinct; no title guessing, arbitrary command parsing, or history migration.
const appId = value => /^[1-9][0-9]{0,9}$/.test(value) && Number(value) <= 4294967295 ? value : '';
const desktopPattern = /^steam_app_([1-9][0-9]{0,9})\.desktop$/;
const sourcePattern = /^src-games-steam-([1-9][0-9]{0,9})$/;
const launcherPattern = /^(?:steam|\/usr\/bin\/steam)[ \t]+(?:"(steam:\/\/rungameid\/[0-9]+)"|'(steam:\/\/rungameid\/[0-9]+)'|(steam:\/\/rungameid\/[0-9]+))$/;
const steamUri = id => 'steam://rungameid/' + id;

export function desktopSteamKey(app) {
  const match = desktopPattern.exec(typeof app?.id === 'string' ? app.id : '');
  const id = match && appId(match[1]);
  if (!id || typeof app.exec !== 'string') return '';
  const command = launcherPattern.exec(app.exec.trim());
  return command && (command[1] || command[2] || command[3]) === steamUri(id) ? 'steam-' + id : '';
}

export function sourceSteamKey(item) {
  const match = sourcePattern.exec(typeof item?.id === 'string' ? item.id : '');
  const id = match && appId(match[1]);
  const first = item?.actions?.[0];
  return id && first?.kind === 'open' && first.target === steamUri(id) ? 'steam-' + id : '';
}
export function steamSourceIds(items) {
  return Array.from(new Set((Array.isArray(items) ? items : []).slice(0, 500)
    .filter(item => !!sourceSteamKey(item)).map(item => item.id))).sort();
}

// The caller reads only the built-in Games source. Plugin IDs are namespaced and cannot
// claim this identity. A matching canonical desktop ID AND direct launcher URI are required.
export function steamIdentity(catalog = [], sourceIds = []) {
  const routes = Object.create(null), byId = Object.create(null);
  function add(key, id, type) {
    if (!routes[key]) routes[key] = { app: '', source: '' };
    routes[key][type] = id;
    byId[id] = key;
  }
  for (const app of (Array.isArray(catalog) ? catalog : []).slice(0, 2000)) {
    const key = desktopSteamKey(app);
    if (key) add(key, 'app-' + app.id, 'app');
  }
  for (const id of (Array.isArray(sourceIds) ? sourceIds : []).slice(0, 500)) {
    const match = sourcePattern.exec(typeof id === 'string' ? id : '');
    if (match && appId(match[1])) add('steam-' + match[1], id, 'source');
  }
  return { routes, byId, keys: Object.keys(routes) };
}

export function pairedDesktop(identity, sourceId) {
  const route = identity?.routes[identity.byId[sourceId]];
  return route?.source === sourceId ? route.app : '';
}

export function restoreSteamApps(catalog, filtered, identity) {
  if (catalog === filtered || !identity?.keys.length) return filtered;
  const included = Object.create(null);
  for (const app of filtered) included[app.id] = true;
  let changed = false;
  for (const key of identity.keys) {
    const route = identity.routes[key];
    if (route.source && route.app && !included[route.app.slice(4)]) {
      included[route.app.slice(4)] = true; changed = true;
    }
  }
  // Preserve catalog order, not alias/game order.
  return changed ? catalog.filter(app => included[app.id]) : filtered;
}

// A bounded independent ranking signal from already-authorized weekly game-time aggregates.
// It is NEVER persisted as a launch count and is never read unless the caller opts in.
export function weeklyGameBonus(seconds) {
  return Number.isFinite(seconds) && seconds > 0
    ? Math.min(8, 2 * Math.log2(1 + Math.min(seconds, 7 * 86400) / 1800)) : 0;
}
export function projectGameHistory(history, identity, weeklySeconds = null) {
  if (!identity?.keys.length) return history;
  const entries = [], totals = Object.create(null), activity = Object.create(null);
  for (const entry of history?.recent || []) {
    let key = identity.byId[entry.id];
    // The built-in source namespace is stable even while its list is still loading.
    // Only project a remembered source ID onto a currently verified desktop route.
    // A missing/unverified desktop shortcut is never inferred in the opposite direction.
    if (!key) {
      const match = sourcePattern.exec(entry.id);
      if (match && appId(match[1]) && identity.routes['steam-' + match[1]]?.app) key = 'steam-' + match[1];
    }
    if (!key) { entries.push(entry); continue; }
    const group = totals[key] || { count: 0, used: 0 };
    totals[key] = { count: Math.min(10000, group.count + entry.count), used: Math.max(group.used, entry.used) };
  }
  for (const key of identity.keys) {
    const total = totals[key], bonus = weeklyGameBonus(weeklySeconds?.[key]);
    for (const id of [identity.routes[key].app, identity.routes[key].source]) {
      if (!id) continue;
      if (total) entries.push({ id, count: total.count, used: total.used });
      if (bonus) activity[id] = bonus;
    }
  }
  return Object.assign({}, history, { recent: entries, gameActivity: activity });
}

export function verifiedSteamResult(result) {
  if (result?.category !== 'source' || result?.source !== 'games') return false;
  return !!sourceSteamKey({ id: result.id, actions: [result.actions?.[0]?.data] });
}
