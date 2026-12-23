// Pending system updates and Arch Linux news, as tools/pentad_updates.py reports them. Qt-free.

// The first check waits until the session has settled; later ones run every three hours.
export const FIRST_CHECK_MS = 90 * 1000;
export const CHECK_MS = 3 * 60 * 60 * 1000;
export const LIST_LIMIT = 8;
// After an update with a snapshot the indicator stays on the bar this long, so "Go back" is one click
// away while a problem is most likely to show.
export const ROLLBACK_SHOWN_MS = 2 * 24 * 60 * 60 * 1000;
const sources = Object.freeze(['repo', 'aur', 'flatpak']);

function packageItem(item) {
  if (!item || typeof item !== 'object' || typeof item.name !== 'string' || item.name === '') return null;
  return {
    name: item.name,
    from: typeof item.from === 'string' ? item.from : '',
    to: typeof item.to === 'string' ? item.to : '',
    source: sources.indexOf(item.source) >= 0 ? item.source : 'repo',
  };
}

function newsItem(item) {
  if (!item || typeof item.title !== 'string' || typeof item.link !== 'string') return null;
  if (!/^https:\/\/archlinux\.org\//.test(item.link) || item.title.trim() === '') return null;
  const date = Date.parse(item.date);
  return { title: item.title.trim(), link: item.link, date: Number.isFinite(date) ? date : 0 };
}

// Whether this system can undo an update, and the snapshot to go back to (the newest one Pentad took).
function rollbackOf(reply) {
  const value = reply && typeof reply.rollback === 'object' && reply.rollback ? reply.rollback : {};
  const snapshot = value.snapshot && Number.isInteger(value.snapshot.number) && value.snapshot.number > 0
    ? { number: value.snapshot.number, date: Date.parse(value.snapshot.date) } : null;
  return {
    supported: value.supported === true,
    snapshot: value.supported === true && snapshot && Number.isFinite(snapshot.date) ? snapshot : null,
  };
}

// The helper's reply as a service state. 'unavailable' means this is not an Arch system with
// pacman-contrib, which hides the indicator for good; other failures keep the last good reading.
export function parseCheck(reply, previous, now) {
  if (!reply || reply.ok !== true) {
    const reason = reply && typeof reply.reason === 'string' ? reply.reason : 'io';
    if (reason !== 'unavailable' && previous && previous.kind === 'ready') {
      return Object.assign({}, previous, { error: reason });
    }
    return { kind: 'unavailable', reason, packages: [], news: [], checkedAt: 0, upgrader: 'pacman', error: '',
      rollback: { supported: false, snapshot: null } };
  }
  const packages = (Array.isArray(reply.packages) ? reply.packages : []).map(packageItem).filter(Boolean);
  const news = (Array.isArray(reply.news) ? reply.news : []).map(newsItem).filter(Boolean)
    .sort((a, b) => b.date - a.date);
  return {
    kind: 'ready', reason: '', packages, news,
    checkedAt: Number.isFinite(now) ? now : 0,
    upgrader: ['paru', 'yay'].indexOf(reply.upgrader) >= 0 ? reply.upgrader : 'pacman',
    error: '',
    rollback: rollbackOf(reply),
  };
}

// The snapshot "Go back" returns to, or null where there is none or the system cannot undo updates.
export function rollbackSnapshot(state) {
  return state && state.kind === 'ready' && state.rollback && state.rollback.snapshot ? state.rollback.snapshot : null;
}

// True for a snapshot taken shortly before the last check.
export function recentRollback(state) {
  const snapshot = rollbackSnapshot(state);
  return !!snapshot && state.checkedAt - snapshot.date < ROLLBACK_SHOWN_MS;
}

// What going back does, said before anything happens.
export function rollbackText(state, text, formatDate) {
  const t = typeof text === 'function' ? text : (source, args) => source.replace(/\{(\w+)\}/g, (_, key) => (args ? args[key] : ''));
  const snapshot = rollbackSnapshot(state);
  if (!snapshot) return '';
  const date = typeof formatDate === 'function' ? formatDate(snapshot.date) : new Date(snapshot.date).toISOString().slice(0, 10);
  return t('Programs and system settings go back to how they were on {date}, before that update. '
    + 'Programs installed or removed since then change back too. Your home folder and your files stay as they are. '
    + 'A terminal asks for your password; restart the computer afterwards.', { date });
}

// Whether the periodic check keeps running: always, except on a system the helper called unavailable.
export function keepsChecking(state) {
  return !state || state.kind === 'ready' || state.reason !== 'unavailable';
}

export function counts(state) {
  const result = { total: 0, repo: 0, aur: 0, flatpak: 0, news: 0 };
  if (!state || state.kind !== 'ready') return result;
  for (const item of state.packages) result[item.source] += 1;
  result.total = state.packages.length;
  result.news = state.news.length;
  return result;
}

// The bar shows the indicator only when there is something to do, or right after an update that can
// be undone.
export function hasAttention(state) {
  const value = counts(state);
  return value.total > 0 || value.news > 0 || recentRollback(state);
}

// Arch news since the last upgrade can ask for manual steps, so it outranks the package count.
export function indicatorTone(state) {
  const value = counts(state);
  if (value.news > 0) return 'warning';
  return value.total > 0 ? 'accent' : 'muted';
}

// Package lines for the popup: the first few, repo packages first, plus how many are left out.
export function visiblePackages(state, limit) {
  const max = Number.isFinite(limit) && limit > 0 ? limit : LIST_LIMIT;
  const packages = state && state.kind === 'ready' ? state.packages : [];
  // Sorted by source, keeping the helper's order inside each one (the engine's sort is not stable).
  const all = sources.reduce((list, source) => list.concat(packages.filter(item => item.source === source)), []);
  return { items: all.slice(0, max), more: Math.max(0, all.length - max) };
}

export function versionLabel(item) {
  if (!item) return '';
  if (item.from && item.to) return `${item.from} → ${item.to}`;
  return item.to || item.from || '';
}

// A sample for preview mode and fixtures.
export function sampleState(now) {
  const time = Number.isFinite(now) ? now : 0;
  return parseCheck({ ok: true, upgrader: 'paru', packages: [
    { name: 'linux', from: '6.18.4.arch1-1', to: '6.18.5.arch1-1', source: 'repo' },
    { name: 'mesa', from: '1:26.0.1-1', to: '1:26.0.2-1', source: 'repo' },
    { name: 'firefox', from: '146.0-1', to: '146.0.1-1', source: 'repo' },
    { name: 'quickshell-git', from: '0.3.0.r12-1', to: '0.3.0.r19-1', source: 'aur' },
    { name: 'org.gimp.GIMP', from: '', to: '3.2.0', source: 'flatpak' },
  ], news: [
    { title: 'Manual intervention for a sample package', link: 'https://archlinux.org/news/', date: new Date(time).toISOString() },
  ] }, null, time);
}
