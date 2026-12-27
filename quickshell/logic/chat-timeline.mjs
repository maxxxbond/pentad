// Projection only: filters and disclosure never rewrite conversation, job or settings history.
// The settings controller and assistant are the only producers of session and parent identities.
import { dayStart, dayLabel, changeFacts, matchesFilter, JOURNAL_FILTERS } from './activity-feed.mjs';
import { journalActions, pendingCard } from './assistant-threads.mjs';
import { shown } from './assistant-conversation.mjs';

const fallbackText = (source, args) => String(source).replace(/\{(\w+)\}/g, (found,key) => args?.[key] === undefined ? found : String(args[key]));

// Match the same text that the real receipt/approval renders, not raw action arguments,
// detached tool results, prompts or model history.
export function actionLabel(card, text = fallbackText) {
  return card.kind === 'change' || card.kind === 'held' ? text(card.label || '')
    : card.state === 'waiting' ? card.title || '' : card.label || '';
}
export function actionDetail(card, text = fallbackText) {
  if (card.kind === 'held') return shown(card.before, text) + ' → ' + shown(card.after, text);
  if (card.state === 'waiting') return card.detail || '';
  if (card.state === 'applied') return shown(card.after, text);
  const keys = { dispatched:'Request sent', saving:'Saving…', running:'Working…',
    undone:'Undone', declined:'Skipped', expired:'Expired',
    failed:card.kind === 'change' ? 'Not saved' : 'Did not work' };
  return keys[card.state] ? text(keys[card.state]) : '';
}
function actionCategory(card, raw) {
  if (card.kind === 'change' || card.kind === 'held') return 'settings';
  const name = raw?.action?.name || card.action?.name;
  if (name === 'settings.set') return 'settings';
  if (['tools.open','tools.run'].includes(name)) return 'tools';
  return 'chat';
}
function actionStatus(card, filter) {
  if (filter === 'needs') return card.kind === 'held' || ['waiting','running','saving'].includes(card.state);
  if (filter === 'errors') return ['failed','expired'].includes(card.state);
  if (filter === 'results') return card.kind === 'change' && card.state === 'applied';
  return true;
}

export const categories = ['all', 'chat', 'settings', 'tools'];
const validId = id => typeof id === 'string' && /^[a-z0-9-]{1,40}$/.test(id);
const live = r => r.kind === 'job' ? ['running', 'queued'].includes(r.job.state)
  : r.kind === 'thread' && (r.filteredActions ? !!r.matchedPending || !!r.workingMatch : ['needs', 'working'].includes(r.thread.status));
const stableNewest = (a, b) => b.at - a.at || (a.key < b.key ? -1 : a.key > b.key ? 1 : 0);

function ancestor(thread, byId) {
  let here = thread;
  const seen = new Set([thread.thread.id]);
  while (validId(here.thread.parentId) && byId.has(here.thread.parentId)) {
    if (seen.has(here.thread.parentId)) return thread; // corrupt/cyclic link; no invented parent
    here = byId.get(here.thread.parentId);
    seen.add(here.thread.id);
    if (live(here)) return here; // a branch requiring attention owns a visible root
  }
  return here;
}

// Preorder, with terminal/junction information for *each real parent*, not a flat list of
// apparent siblings. When a grandchild matches a filter, its path remains visible for context.
function branchTree(root, descendants, matches) {
  const members = new Map(descendants.map(r => [r.thread.id, r]));
  const retained = new Set();
  for (const match of matches.keys()) {
    let node = members.get(match);
    while (node && !retained.has(node.thread.id)) {
      retained.add(node.thread.id);
      node = members.get(node.thread.parentId);
    }
  }
  const children = new Map();
  for (const row of descendants) {
    if (!retained.has(row.thread.id)) continue;
    const id = row.thread.parentId;
    if (!children.has(id)) children.set(id, []);
    children.get(id).push(row);
  }
  const out = [];
  function visit(parent, guides) {
    const group = (children.get(parent.thread.id) || []).sort(stableNewest);
    group.forEach((row,index) => {
      const last = index === group.length - 1;
      out.push(Object.assign({},row,matches.get(row.thread.id) || { matchingLabels:[] },{guides,last,parentTitle:parent.thread.title}));
      visit(row, guides.concat(!last));
    });
  }
  visit(root,[]);
  return out;
}

export function timelineRows(rows, opts = {}) {
  const list = (Array.isArray(rows) ? rows : []).filter(r => r && r.kind !== 'day');
  const threads = new Map(list.filter(r => r.kind === 'thread').map(r => [r.thread.id, r]));
  const sessions = new Map(), branches = new Map(), roots = [];
  for (const row of list) {
    if (row.kind === 'change' && row.entry?.source === 'settings' && !row.entry.conversation && validId(row.entry.session)) {
      const sessionId = row.entry.session;
      if (!sessions.has(sessionId)) sessions.set(sessionId, { kind:'session', key:'session:' + sessionId, sessionId, at:row.at, members:[] });
      const group = sessions.get(sessionId);
      group.at = Math.max(group.at, row.at);
      group.members.push(row);
      continue;
    }
    if (row.kind === 'thread' && !live(row)) {
      const parent = ancestor(row, threads);
      if (parent !== row) {
        if (!branches.has(parent.key)) branches.set(parent.key, []);
        branches.get(parent.key).push(row);
        continue;
      }
    }
    roots.push(row);
  }
  for (const group of sessions.values()) {
    // At equal timestamps, the journal retains the write order. Never sort these by an ID.
    group.members.sort((a,b) => b.at - a.at);
    const labels = new Set(group.members.map(r => r.entry.sessionLabel || ''));
    group.title = labels.size === 1 && group.members[0].entry.sessionLabel || 'Settings';
    roots.push(group);
  }
  const normalized = value => String(value || '').toLocaleLowerCase();
  const term = normalized(opts.query).trim();
  const text = typeof opts.text === 'function' ? opts.text : fallbackText;
  const contains = value => !term || normalized(value).includes(term);
  const category = categories.includes(opts.category) ? opts.category : 'all';
  const filter = JOURNAL_FILTERS.includes(opts.filter) ? opts.filter : 'all';
  const scoped = category === 'settings' || category === 'tools';
  const filtered = scoped || filter !== 'all' || !!term;
  const visible = [];

  function threadMatch(row) {
    if (!filtered) return {}; // All/Chats without extra constraints already own every thread.
    const thread = row.thread;
    const items = (opts.conversations?.[thread.id]?.items || []).filter(Boolean);
    const raw = new Map(items.map(item => [item.id,item]));
    const actions = thread.journalActions || (thread.journalAction ? [thread.journalAction] : journalActions(items));
    const pending = items.filter(item => item.kind === 'confirm' && item.state === 'waiting' || item.kind === 'change' && item.state === 'held')
      .map(item => pendingCard({items:[item]})).filter(Boolean);
    if (!pending.length && thread.pending) pending.push(thread.pending);
    const matching = actions.concat(pending.map(p => Object.assign({},p,{state:'waiting'}))).filter(card => {
      if (scoped && actionCategory(card,raw.get(card.cardId)) !== category) return false;
      if (!actionStatus(card,filter)) return false;
      return !term || [actionLabel(card,text), actionDetail(card,text), card.note].some(contains);
    });
    const textMatch = !scoped && (!term || [thread.title,thread.summary].some(contains)
      || items.some(i => i && (i.kind === 'user' || i.kind === 'assistant' || i.kind === 'note') && contains(i.text)));
    // A reply in flight is a legitimate conversation status, distinct from a pending action.
    // A thread's aggregate state cannot make an unrelated settings/tool action match.
    const working = !!opts.busy?.[thread.id] || thread.status === 'working'
      && !actions.some(card => ['saving','running'].includes(card.state));
    const conversationMatch = textMatch && (filter === 'all' || filter === 'needs' && working);
    if (!matching.length && !conversationMatch) return null;
    return {
      matchedActions: matching.filter(card => card.state !== 'waiting'),
      matchedPending: matching.find(card => card.state === 'waiting') || null,
      matchingLabels: matching.map(card => actionLabel(card,text)).filter(Boolean),
      workingMatch: working && conversationMatch || matching.some(card => ['saving','running'].includes(card.state)),
      revealMatch: filtered && matching.length > 0
    };
  }
  function matchesChange(row) {
    if (category !== 'all' && category !== 'settings') return false;
    if (filter !== 'all' && !(filter === 'results' && !row.undone)) return false;
    return !term || [row.label,row.detail,row.place,...changeFacts(row.entry,text).reduce((a,f)=>a.concat(f.label,f.before,f.after),[])].some(contains);
  }
  function matchesOther(row) {
    if (row.kind === 'session') {
      return (category === 'all' || category === 'settings')
        && row.members.some(member => matchesChange(contains(text(row.title)) ? Object.assign({},member,{label:text(row.title)}) : member));
    }
    if (row.kind === 'change') return matchesChange(row);
    if (row.kind === 'job') return (category === 'all' || category === 'tools') && matchesFilter(row,filter)
      && (!term || [row.job.label,text(row.job.label || ''),...(row.job.outputs || []).map(o=>o.name),
        ...(row.job.inputs || []).map(o=>o.name)].some(contains));
    return false;
  }
  for (const root of roots) {
    if (root.kind !== 'thread') {
      if (matchesOther(root)) visible.push(root);
      continue;
    }
    const children = (branches.get(root.key) || []).slice().sort(stableNewest);
    const direct = threadMatch(root);
    const childMatches = new Map();
    for (const child of children) {
      const match = threadMatch(child);
      if (match) childMatches.set(child.thread.id,filtered ? match : {});
    }
    if (!direct && !childMatches.size) continue;
    const matchingDates = (direct ? [root] : []).concat(children.filter(child=>childMatches.has(child.thread.id)));
    const dates = filtered ? matchingDates.map(r=>r.thread.at || r.at) : [root.at].concat(children.map(r=>r.at));
    const row = Object.assign({},root,filtered ? direct || {
      matchedActions:[],matchedPending:null,workingMatch:false,matchingLabels:[]
    } : {},{ branches:branchTree(root,children,childMatches),
      at: Math.max(...dates),
      filteredActions: filtered, revealMatch: filtered && (!!direct?.revealMatch || childMatches.size > 0) });
    visible.push(row);
  }
  visible.sort((a,b) => Number(live(b)) - Number(live(a)) || stableNewest(a,b));
  const result = [];
  let previous = '';
  for (const row of visible) {
    const active = live(row);
    const day = dayStart(row.at);
    const key = active ? 'day:now' : 'day:' + day;
    if (key !== previous) {
      result.push({kind:'day',key,at:day,label:active ? text('Now') : dayLabel(row.at, opts.now || Date.now(), text, opts.tr)});
      previous = key;
    }
    result.push(row);
  }
  return result;
}


// Count visible top-level cards, not unrelated hidden actions or duplicate descendants.
export function timelineCounts(rows, opts = {}) {
  const result = {};
  for (const filter of JOURNAL_FILTERS)
    result[filter] = timelineRows(rows,Object.assign({},opts,{filter})).filter(row=>row.kind!=='day').length;
  return result;
}
