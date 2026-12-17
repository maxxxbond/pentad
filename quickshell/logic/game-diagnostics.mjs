// Game diagnostics (services/GameDiagnostics.qml): why a game crashed or stuttered.
//
// While a game is open tools/pentad_game_diag.py notes what loads the computer; when the game closes
// it reports a crash with its likely cause and every stutter with what was busy then. This module
// builds the helper's commands, checks its report (everything in it is untrusted text from a game's
// log or a process name) and turns it into what the island and the summary after a game show.
//
// Pure functions only.

const isObject = value => value !== null && typeof value === 'object' && !Array.isArray(value);
const whole = value => Math.max(0, Math.floor(Number(value) || 0));
const line = (value, length) => typeof value === 'string' ? value.replace(/[\u0000-\u001f\u007f]+/g, ' ').trim().slice(0, length) : '';

// Why a game stopped, and why frames were slow: the helper's cause names with their English text.
// A cause with `named` carries the program, library or event it is about.
export const CAUSES = Object.freeze({
  vram: { text: 'The graphics card ran out of video memory' },
  'gpu-lost': { text: 'The graphics driver stopped answering' },
  memory: { text: 'The computer ran out of memory' },
  'disk-full': { text: 'The disk is full' },
  'open-files': { text: 'The game hit the limit of open files' },
  missing: { text: 'A library the game needs is missing', named: 'Missing library: {name}' },
  anticheat: { text: 'The anti-cheat refused to run' },
  'graphics-start': { text: 'The game could not start its graphics' },
  access: { text: 'The game crashed on its own' },
  fatal: { text: 'The game stopped with a fatal error' },
  shaders: { text: 'Steam was processing shaders in the background' },
  process: { text: 'Another program took the processor', named: '{name} took the processor' },
  disk: { text: 'The disk was busy', named: '{name} kept the disk busy' },
  heat: { text: 'The hardware got too hot and slowed down' },
  cpu: { text: 'The processor was at its limit' },
  loading: { text: 'The game was loading or compiling shaders' },
  errors: { text: 'The game started printing errors' },
  event: { text: 'It started right after something else', named: 'Right after: {name}' },
  unknown: { text: 'Nothing that was measured explains it' },
});

const english = (source, args) => String(source).replace(/\{(\w+)\}/g, (match, key) => args && args[key] !== undefined ? String(args[key]) : match);

// One sentence for a cause, through the caller's `text` (services.text).
export function causeText(cause, name = '', text = english) {
  const entry = CAUSES[cause] || CAUSES.unknown;
  return name && entry.named ? text(entry.named, { name }) : text(entry.text);
}

// ---- the helper's commands -----------------------------------------------------------------------

const seconds = milliseconds => String(Math.floor(Number(milliseconds) / 1000));
const validKey = key => typeof key === 'string' && /^[A-Za-z0-9._:-]{1,220}$/.test(key) ? key : '';

// The sampler for one open game, or null without a helper or a process to watch.
export function watchCommand(helpersDir, pid, sinceMs, key = '') {
  if (!helpersDir || !(Number(pid) > 1) || !(Number(sinceMs) > 0)) return null;
  const command = ['python3', `${helpersDir}/pentad_game_diag.py`, 'watch', '--pid', String(Math.floor(pid)), '--since', seconds(sinceMs)];
  return validKey(key) ? command.concat(['--key', key]) : command;
}

export function reportCommand(helpersDir, sinceMs, endedMs, key = '', title = '') {
  if (!helpersDir || !(Number(sinceMs) > 0)) return null;
  const command = ['python3', `${helpersDir}/pentad_game_diag.py`, 'report', '--since', seconds(sinceMs)];
  if (Number(endedMs) > Number(sinceMs)) command.push('--ended', seconds(endedMs));
  if (validKey(key)) command.push('--key', key);
  if (title) command.push('--title', line(String(title), 160));
  return command;
}

// Something the shell did that may explain a stutter, as the line the sampler reads on stdin.
export const EVENTS = Object.freeze({
  'clip-saved': 'Pentad saved a clip',
  'screenshot': 'Pentad took a screenshot',
  'focus-lost': 'You switched away from the game',
  'focus-back': 'You came back to the game',
  'download-started': 'Steam started downloading',
});
export function eventLine(event) {
  return EVENTS[event] ? JSON.stringify({ event, label: EVENTS[event] }) + '\n' : '';
}

// ---- the report ----------------------------------------------------------------------------------

const causeOf = value => typeof value === 'string' && CAUSES[value] ? value : 'unknown';
const pathOf = value => typeof value === 'string' && value.startsWith('/') && value.length < 4096 ? value : '';

// What `pentad_game_diag.py report` printed, checked: null when it is not a report.
export function parseReport(output) {
  let data;
  try {
    data = JSON.parse(String(output || '').trim());
  } catch (error) {
    return null;
  }
  if (!isObject(data) || data.ok !== true || !(data.since > 0)) return null;
  const report = { since: whole(data.since), ended: whole(data.ended), played: whole(data.played), key: validKey(data.key),
    title: line(data.title, 160), reportPath: pathOf(data.reportPath), crash: null, lag: null };
  if (isObject(data.crash)) {
    const tail = (Array.isArray(data.crash.tail) ? data.crash.tail : []).map(item => line(item, 400)).filter(Boolean).slice(-40);
    report.crash = { cause: causeOf(data.crash.cause), name: line(data.crash.detail, 120), evidence: line(data.crash.evidence, 400),
      early: data.crash.early === true, tail, log: pathOf(data.crash.log) };
  }
  if (isObject(data.lag) && data.lag.count > 0) {
    const causes = (Array.isArray(data.lag.causes) ? data.lag.causes : []).filter(isObject).slice(0, 4)
      .map(item => ({ cause: causeOf(item.cause), name: line(item.name, 60), count: whole(item.count) })).filter(item => item.count > 0);
    report.lag = { count: whole(data.lag.count), worstMs: whole(data.lag.worstMs), usualMs: Math.max(0, Number(data.lag.usualMs) || 0),
      seconds: Math.max(0, Number(data.lag.seconds) || 0), causes, measured: data.lag.measured !== false };
  }
  return report;
}

// Fewer stutters than this in a session are named in the summary only; from here on the island
// keeps a card until it is looked at.
export const LAG_WORTH = 5;

const mainCause = lag => lag.causes.length ? lag.causes[0] : { cause: 'unknown', name: '', count: lag.count };

// What the summary after a game says about stutters: { stutters, lagCause, lagName }, or {}.
export function summaryFacts(report) {
  if (!report || !report.lag) return {};
  const main = mainCause(report.lag);
  return { stutters: report.lag.count, lagCause: main.cause, lagName: main.name };
}

// The cards a report leaves on the island: a crash, and stutters when there were enough of them.
// `title` is the game's name where the report has none.
export function reportCards(report, title = '') {
  if (!report) return [];
  const game = report.title || line(String(title || ''), 160);
  const base = { id: String(report.since), title: game, reportPath: report.reportPath };
  const cards = [];
  if (report.crash)
    cards.push(Object.assign({ kind: 'game-crash', cause: report.crash.cause, name: report.crash.name, evidence: report.crash.evidence,
      early: report.crash.early, log: report.crash.log }, base));
  if (report.lag && report.lag.count >= LAG_WORTH) {
    const main = mainCause(report.lag);
    cards.push(Object.assign({ kind: 'game-lag', count: report.lag.count, worstMs: report.lag.worstMs, cause: main.cause, name: main.name,
      share: report.lag.count > 0 ? main.count / report.lag.count : 0 }, base));
  }
  return cards;
}

// The kept cards with new ones added. The island has one place per kind, so a newer crash replaces
// an older one, and the same for stutters.
export function withCards(cards, added) {
  const fresh = Array.isArray(added) ? added : [];
  const kept = (Array.isArray(cards) ? cards : []).filter(card => !fresh.some(item => item.kind === card.kind));
  return fresh.concat(kept);
}

export function withoutCard(cards, kind, id) {
  return (Array.isArray(cards) ? cards : []).filter(card => !(card.kind === kind && card.id === id));
}

// A launch that ended without a game window ever being tracked: worth a report when it ended badly
// or within the first minutes. `tracked` lists the sessions the shell watched as { since, ended } (ms).
export function untrackedRun(run, tracked = []) {
  if (!isObject(run) || !(run.started > 0) || !(run.ended > run.started)) return null;
  const from = run.started * 1000, to = run.ended * 1000;
  const seen = (Array.isArray(tracked) ? tracked : []).some(session => session && session.since <= to + 5000 && (session.ended || Infinity) >= from - 5000);
  if (seen) return null;
  const bad = (Number.isInteger(run.code) && run.code !== 0) || run.signal > 0;
  if (!bad) return null;
  return { since: from, ended: to, key: validKey(run.key) };
}

export function parseRun(text) {
  try {
    const data = JSON.parse(String(text || ''));
    return isObject(data) ? data : null;
  } catch (error) {
    return null;
  }
}
