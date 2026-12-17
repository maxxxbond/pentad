import assert from 'node:assert/strict';
import test from 'node:test';
import {
  CAUSES, EVENTS, LAG_WORTH, causeText, eventLine, parseReport, parseRun, reportCards, reportCommand, summaryFacts, untrackedRun, watchCommand,
  withCards, withoutCard,
} from '../../quickshell/logic/game-diagnostics.mjs';
import { activityPresentation, gameSummaryEvent, islandActivities } from '../../quickshell/logic/island-activities.mjs';
import { centerProcesses, opensScene, sceneView } from '../../quickshell/logic/center-panel.mjs';
import { hubSettings, validateHub } from '../../quickshell/logic/game-hub.mjs';

const pseudo = (source, args) => '[' + String(source).replace(/\{(\w+)\}/g, (match, key) => args && args[key] !== undefined ? String(args[key]) : match) + ']';
const plural = (count, one, other) => (count === 1 ? one : other).replace('{count}', count);
const english = (source, args) => String(source).replace(/\{(\w+)\}/g, (match, key) => args && args[key] !== undefined ? String(args[key]) : match);

const crashed = JSON.stringify({ ok: true, since: 1800000000, ended: 1800000600, played: 600, key: 'steam-730', title: 'Counter-Strike 2',
  reportPath: '/state/pentad/diagnostics/reports/1800000000.txt',
  crash: { cause: 'gpu-lost', detail: '', evidence: 'err: DxvkSubmissionQueue: Command submission failed: VK_ERROR_DEVICE_LOST', early: false,
    tail: ['info: one', 'err: two\u0007'], log: '/state/pentad/diagnostics/logs/1.log', signal: 0, code: 1 },
  lag: { count: 12, worstMs: 180, usualMs: 4.2, seconds: 3.4, measured: true,
    causes: [{ cause: 'process', name: 'chrome', count: 9 }, { cause: 'vram', count: 3 }, { cause: 'made-up', count: 0 }] } });

test('the setting is on unless switched off, and old documents stay valid', () => {
  assert.equal(hubSettings({}).diagnostics, true);
  assert.equal(hubSettings({ gameDiagnostics: false }).diagnostics, false);
  const document = { gameCallsThrough: true, gameSummary: true, gameFrameStats: true, gameDownloads: true, replayPrivacy: true, gameHighlights: 'big' };
  assert.doesNotThrow(() => validateHub(document));
  assert.throws(() => validateHub({ ...document, gameDiagnostics: 'yes' }), /diagnostics/);
});

test('commands carry only checked values', () => {
  assert.deepEqual(watchCommand('/h', 4242, 1800000000500, 'steam-730'),
    ['python3', '/h/pentad_game_diag.py', 'watch', '--pid', '4242', '--since', '1800000000', '--key', 'steam-730']);
  assert.equal(watchCommand('/h', 0, 1800000000500), null, 'no process yet, nothing to watch');
  assert.equal(watchCommand('', 4242, 1800000000500), null);
  assert.deepEqual(watchCommand('/h', 4242, 1800000000500, 'bad key; rm').slice(-2), ['--since', '1800000000']);
  assert.deepEqual(reportCommand('/h', 1800000000500, 1800000600900, 'steam-730', 'Counter-Strike 2'),
    ['python3', '/h/pentad_game_diag.py', 'report', '--since', '1800000000', '--ended', '1800000600', '--key', 'steam-730', '--title', 'Counter-Strike 2']);
  assert.equal(reportCommand('/h', 0, 5), null);
});

test('an event the shell knows becomes one line for the sampler, anything else nothing', () => {
  assert.deepEqual(JSON.parse(eventLine('clip-saved')), { event: 'clip-saved', label: EVENTS['clip-saved'] });
  assert.ok(eventLine('clip-saved').endsWith('\n'));
  assert.equal(eventLine('anything'), '');
});

test('a report is checked before anything is shown', () => {
  const report = parseReport(crashed);
  assert.equal(report.crash.cause, 'gpu-lost');
  assert.deepEqual(report.crash.tail, ['info: one', 'err: two']);
  assert.equal(report.lag.count, 12);
  assert.deepEqual(report.lag.causes, [{ cause: 'process', name: 'chrome', count: 9 }, { cause: 'vram', name: '', count: 3 }]);
  assert.equal(parseReport('{"ok": false, "error": "x"}'), null);
  assert.equal(parseReport('not json'), null);
  const odd = parseReport(JSON.stringify({ ok: true, since: 5, crash: { cause: 'new-cause', log: 'relative/path' }, reportPath: 'x' }));
  assert.equal(odd.crash.cause, 'unknown');
  assert.equal(odd.crash.log, '');
  assert.equal(odd.reportPath, '');
});

test('every cause has a sentence, and a named one names it', () => {
  for (const cause of Object.keys(CAUSES)) assert.ok(causeText(cause).length > 8, cause);
  assert.equal(causeText('process', 'chrome'), 'chrome took the processor');
  assert.equal(causeText('process'), 'Another program took the processor');
  assert.equal(causeText('missing', 'steam_api64.dll', pseudo), '[Missing library: steam_api64.dll]');
  assert.equal(causeText('vram', 'ignored'), 'The graphics card ran out of video memory');
  assert.equal(causeText('whatever'), CAUSES.unknown.text);
});

test('a crash always leaves a card; stutters only when there were enough', () => {
  const report = parseReport(crashed);
  const cards = reportCards(report);
  assert.deepEqual(cards.map(card => card.kind), ['game-crash', 'game-lag']);
  assert.equal(cards[0].title, 'Counter-Strike 2');
  assert.equal(cards[1].name, 'chrome');
  assert.equal(cards[1].share, 0.75);
  const few = parseReport(JSON.stringify({ ok: true, since: 9, lag: { count: LAG_WORTH - 1, worstMs: 90, causes: [] } }));
  assert.deepEqual(reportCards(few, 'Hades'), []);
  assert.deepEqual(summaryFacts(few), { stutters: LAG_WORTH - 1, lagCause: 'unknown', lagName: '' });
  assert.deepEqual(summaryFacts(parseReport(JSON.stringify({ ok: true, since: 9 }))), {});
  assert.deepEqual(reportCards(null), []);
});

test('a newer card of a kind replaces the older one, and a card can be dismissed', () => {
  const first = reportCards(parseReport(crashed));
  const second = [{ kind: 'game-crash', id: '2', title: 'Hades' }];
  const kept = withCards(first, second);
  assert.deepEqual(kept.map(card => `${card.kind}:${card.id}`), ['game-crash:2', 'game-lag:1800000000']);
  assert.deepEqual(withoutCard(kept, 'game-crash', '2').map(card => card.kind), ['game-lag']);
  assert.deepEqual(withoutCard(kept, 'game-crash', '3').length, 2);
});

test('a launch that ended badly without a window is worth a report', () => {
  const run = parseRun(JSON.stringify({ started: 1000, ended: 1008, code: 53, signal: 0, key: 'steam-730' }));
  assert.deepEqual(untrackedRun(run, []), { since: 1000000, ended: 1008000, key: 'steam-730' });
  assert.equal(untrackedRun(run, [{ since: 1003000, ended: 1007000 }]), null, 'its window was watched');
  assert.equal(untrackedRun(run, [{ since: 1003000, ended: 0 }]), null, 'its window is still open');
  assert.equal(untrackedRun({ ...run, code: 0 }, []), null, 'it quit by itself');
  assert.deepEqual(untrackedRun({ ...run, code: null, signal: 11 }, [{ since: 5, ended: 900 }]).since, 1000000);
  assert.equal(untrackedRun({ started: 1000 }, []), null);
  assert.equal(parseRun('nope'), null);
});

test('the island shows the cards and the notch gives them their buttons', () => {
  const cards = reportCards(parseReport(crashed));
  const list = islandActivities({ now: 1, reports: cards });
  assert.deepEqual(list.map(item => item.kind), ['game-crash', 'game-lag']);
  assert.deepEqual(centerProcesses(list).map(item => item.kind), ['game-crash', 'game-lag']);
  assert.ok(opensScene(list[0]));

  const crash = activityPresentation(list[0], english, plural);
  assert.equal(crash.title, 'Counter-Strike 2 crashed');
  assert.equal(crash.detail, 'The graphics driver stopped answering');
  assert.equal(crash.tone, 'error');
  assert.equal(activityPresentation({ ...list[0], early: true, title: '' }, english, plural).title, 'The game did not start');

  const lag = activityPresentation(list[1], english, plural);
  assert.equal(lag.title, '12 stutters · Counter-Strike 2');
  assert.equal(lag.detail, 'chrome took the processor');

  const scene = sceneView(list[0], { report: true }, english);
  assert.equal(scene.detail, 'The graphics driver stopped answering');
  assert.match(scene.note, /VK_ERROR_DEVICE_LOST/);
  assert.deepEqual(scene.actions.map(action => action.id), ['copy-game-report', 'open-game-report', 'dismiss-game-report']);
  assert.equal(scene.actions[0].tone, 'primary');
  assert.deepEqual(sceneView({ ...list[0], reportPath: '' }, { report: true }, english).actions.map(action => action.id), ['dismiss-game-report']);
  assert.deepEqual(sceneView(list[0], {}, english).actions, []);

  const why = sceneView(list[1], { report: true }, english);
  assert.equal(why.note, '75% of the stutters · Worst frame 180 ms');
  assert.equal(why.actions[0].id, 'open-game-report');
});

test('the summary after a game names the stutters and their cause', () => {
  const summary = { kind: 'game-summary', title: 'Hades', played: 3600, captures: 0, fps: 144, ...summaryFacts(parseReport(crashed)) };
  const event = gameSummaryEvent(summary);
  assert.equal(event.stutters, 12);
  assert.equal(event.lagCause, 'process');
  const view = activityPresentation(event, english, plural);
  assert.match(view.detail, /12 stutters/);
  assert.equal(gameSummaryEvent({ kind: 'game-summary', title: 'Hades', played: 3600 }).stutters, undefined);
});
