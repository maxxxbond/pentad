import {appWindows} from './spotlight-apps.mjs';

// Activation uses a current compositor instance, never a remembered workspace number or window
// address alone. The compositor performs any necessary output/workspace change in one operation.
export function liveWindows(state) {
  if (state?.kind !== 'ready') return null;
  const snapshot = state.value, outputs = snapshot?.desktop?.outputs;
  if (!Array.isArray(outputs) || !outputs.length || !Array.isArray(snapshot.clients)) return null;
  const spaces = snapshot.desktop.workspaces || [], mru = snapshot.mru || [];
  const connected = new Set(outputs.map(output => output.name));
  return snapshot.clients.filter(client => client?.instanceId && client.address && client.mapped !== false)
    .map(client => {
      const ws = spaces.find(space => space.id === client.workspaceId);
      const output = client.monitorId || ws?.monitor || '';
      return { address: client.address, instanceId: client.instanceId, title: client.title,
        appId: client.appId, class: client.appClass, initialClass: client.initialClass,
        workspace: client.workspaceId, output, available: !!output && connected.has(output) && !client.hidden,
        focusHistoryID: mru.indexOf(client.instanceId) };
    });
}

export function currentInstance(ref, windows) {
  if (!ref || !ref.instanceId || !Array.isArray(windows)) return null;
  return windows.find(w => w.available && w.address === ref.address && w.instanceId === ref.instanceId) || null;
}

// The app owns the mapping to a particular conversation/document when it advertised a default.
// A desktop entry is an app ID, not a window ID. Never resolve a tie by title, a substring or MRU.
export function notificationTarget(record, windows, entry, catalog = []) {
  if (!record) return null;
  if (record.wireId != null && (record.actions || []).some(action => action.key === 'default'))
    return { kind: 'default' };
  if (!Array.isArray(windows)) return null;
  const key = value => String(value || '').trim().toLowerCase();
  const id = key(record.desktopEntry);
  const known = id && entry && (catalog.find(app => app.id === entry.id + '.desktop')
    || { id: entry.id + '.desktop', startupClass: entry.startupClass || '' });
  const name = id || key(record.app);
  const matches = known ? appWindows(known, windows, catalog) : windows.filter(w => name
    && [w.appId, w.class, w.initialClass].some(v => name === key(v)));
  if (known && !matches.length && appWindows(known, windows, catalog, true).length) return null;
  if (matches.length) return matches.length === 1 && matches[0].available
    ? { kind: 'focus', ref: { address: matches[0].address, instanceId: matches[0].instanceId } } : null;
  return id && entry ? { kind: 'launch', id: String(entry.id) } : null;
}

// DesktopEntries.byId alone can return a fallback on some versions. Verify the object's real ID;
// try the full value first: org.telegram.desktop can itself be the ID rather than a filename.
export function exactDesktopEntry(id, lookup) {
  if (typeof id !== 'string' || !id || /[\/\\\x00-\x1f]/.test(id) || id.length > 512) return null;
  const ids = id.endsWith('.desktop') ? [id, id.slice(0, -8)] : [id];
  for (const key of ids) {
    const entry = lookup(key);
    if (entry && entry.id === key && !entry.noDisplay) return entry;
  }
  return null;
}
