// The `cases` state document: what the assistant tried for a problem and whether it helped. A case
// is one symptom in the person's words; each attempt names the journal entries it changed (see
// change-journal.mjs) or the process it stopped, and the person's verdict. An attempt that did not
// help is rolled back, so the next one starts from a clean state; a solved case remembers what
// worked, and the same symptom later starts from there. Kept on this computer only.

export const verdicts = Object.freeze(['pending', 'helped', 'no-change', 'worse']);
export const statuses = Object.freeze(['open', 'solved', 'unsolved']);
export const casesDefaults = Object.freeze({ schemaVersion: 1, cases: Object.freeze([]) });
export const MAX_CASES = 50;
export const MAX_ATTEMPTS = 20;
const MAX_TEXT = 300;

const isObject = value => value !== null && typeof value === 'object' && !Array.isArray(value);
const idPattern = /^[a-z0-9-]{1,40}$/;
const clean = (value, limit) => typeof value === 'string'
  ? value.replace(/[\x00-\x1f\x7f]/g, ' ').replace(/\s+/g, ' ').trim().slice(0, limit || MAX_TEXT) : '';
const stamp = now => Number.isFinite(now) ? Math.round(now) : 0;

function nextId(prefix, taken, now) {
  let serial = 0;
  let id = `${prefix}${stamp(now).toString(36)}`;
  while (taken.has(id)) id = `${prefix}${stamp(now).toString(36)}-${(++serial).toString(36)}`;
  return id;
}

export function openCase(store, symptom, now) {
  const current = parseCases(store);
  const text = clean(symptom);
  if (!text) return { ok: false, reason: 'invalid-input', store: current };
  const id = nextId('k', new Set(current.cases.map(item => item.id)), now);
  const item = { id, opened: stamp(now), symptom: text, status: 'open', attempts: [] };
  const cases = current.cases.concat([item]).slice(-MAX_CASES);
  return { ok: true, store: { schemaVersion: 1, cases }, case: item };
}

function replaceCase(store, id, change) {
  const current = parseCases(store);
  const index = current.cases.findIndex(item => item.id === id);
  if (index < 0) return null;
  const cases = current.cases.slice();
  cases[index] = change(cases[index]);
  return { store: { schemaVersion: 1, cases }, case: cases[index] };
}

// attempt: { label, entries: [journal ids], stopped?: { name } }
export function addAttempt(store, caseId, attempt, now) {
  const info = isObject(attempt) ? attempt : {};
  const label = clean(info.label, 160);
  const entries = Array.isArray(info.entries) ? info.entries.filter(id => typeof id === 'string' && /^[a-z0-9-]{1,40}$/.test(id)).slice(0, 32) : [];
  const stopped = isObject(info.stopped) && clean(info.stopped.name, 64) ? { name: clean(info.stopped.name, 64) } : null;
  if (!label || (!entries.length && !stopped)) return { ok: false, reason: 'invalid-input', store: parseCases(store) };
  let added = null;
  const result = replaceCase(store, caseId, item => {
    if (item.status !== 'open' || item.attempts.length >= MAX_ATTEMPTS) return item;
    added = { id: nextId('a', new Set(item.attempts.map(entry => entry.id)), now), at: stamp(now), label, entries, verdict: 'pending' };
    if (stopped) added.stopped = stopped;
    return Object.assign({}, item, { attempts: item.attempts.concat([added]) });
  });
  if (!result || !added) return { ok: false, reason: result ? 'closed' : 'missing', store: parseCases(store) };
  return { ok: true, store: result.store, attempt: added };
}

// The person's verdict on an attempt. `revert` lists the journal entries to roll back: every
// verdict but "helped" undoes the attempt. "helped" solves the case.
export function setVerdict(store, caseId, attemptId, verdict, now) {
  if (!verdicts.includes(verdict) || verdict === 'pending') return { ok: false, reason: 'invalid-input', store: parseCases(store) };
  let revert = [];
  const result = replaceCase(store, caseId, item => {
    const attempts = item.attempts.map(attempt => {
      if (attempt.id !== attemptId || attempt.verdict !== 'pending') return attempt;
      if (verdict !== 'helped') revert = attempt.entries.slice();
      return Object.assign({}, attempt, { verdict, judged: stamp(now) }, verdict !== 'helped' ? { reverted: attempt.entries.length > 0 } : {});
    });
    const next = Object.assign({}, item, { attempts });
    if (verdict === 'helped') Object.assign(next, { status: 'solved', solvedBy: attemptId, closed: stamp(now) });
    return next;
  });
  if (!result) return { ok: false, reason: 'missing', store: parseCases(store) };
  return { ok: true, store: result.store, case: result.case, revert };
}

export function closeCase(store, caseId, now) {
  const result = replaceCase(store, caseId, item => item.status === 'open'
    ? Object.assign({}, item, { status: 'unsolved', closed: stamp(now) }) : item);
  return result ? { ok: true, store: result.store, case: result.case } : { ok: false, reason: 'missing', store: parseCases(store) };
}

const stopWords = new Set(['the', 'and', 'for', 'with', 'that', 'this', 'not', 'when', 'my', 'is', 'it', 'its', 'are', 'was', 'very']);
function words(text) {
  return new Set(String(text).toLocaleLowerCase().split(/[\s.,!?;:()\[\]{}"'«»„“”\/\\|+*=<>~`@#$%^&-]+/).filter(word => word.length > 2 && !stopWords.has(word)));
}

// Earlier cases that look like this symptom, best first: what helped and what did not.
export function similarCases(store, symptom, limit) {
  const wanted = words(symptom);
  if (!wanted.size) return [];
  return parseCases(store).cases
    .map(item => {
      const have = words(item.symptom);
      let shared = 0;
      for (const word of wanted) if (have.has(word)) shared++;
      return { item, score: shared / Math.max(wanted.size, have.size) };
    })
    .filter(entry => entry.score >= 0.34)
    .sort((a, b) => b.score - a.score || b.item.opened - a.item.opened)
    .slice(0, Number.isInteger(limit) && limit > 0 ? limit : 3)
    .map(entry => ({
      id: entry.item.id,
      symptom: entry.item.symptom,
      status: entry.item.status,
      helped: entry.item.attempts.filter(attempt => attempt.verdict === 'helped').map(attempt => attempt.label),
      didNotHelp: entry.item.attempts.filter(attempt => attempt.verdict === 'no-change' || attempt.verdict === 'worse').map(attempt => attempt.label),
    }));
}

export function openCaseOf(store) {
  const cases = parseCases(store).cases.filter(item => item.status === 'open');
  return cases.length ? cases[cases.length - 1] : null;
}

function validAttempt(attempt) {
  return isObject(attempt) && typeof attempt.id === 'string' && idPattern.test(attempt.id) && Number.isFinite(attempt.at)
    && typeof attempt.label === 'string' && Array.isArray(attempt.entries)
    && attempt.entries.every(id => typeof id === 'string' && idPattern.test(id)) && verdicts.includes(attempt.verdict);
}

export function parseCases(input) {
  if (!isObject(input) || input.schemaVersion !== 1 || !Array.isArray(input.cases)) return { schemaVersion: 1, cases: [] };
  const cases = input.cases.filter(item => isObject(item) && typeof item.id === 'string' && idPattern.test(item.id)
    && Number.isFinite(item.opened) && typeof item.symptom === 'string' && statuses.includes(item.status)
    && Array.isArray(item.attempts))
    .map(item => Object.assign({}, item, { symptom: clean(item.symptom), attempts: item.attempts.filter(validAttempt).slice(-MAX_ATTEMPTS) }))
    .slice(-MAX_CASES);
  return { schemaVersion: 1, cases };
}
