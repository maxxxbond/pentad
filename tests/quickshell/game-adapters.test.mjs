import test from 'node:test';
import assert from 'node:assert/strict';
import {
  FLOOD_LIMIT, HOUR_LIMIT, MIN_GAP_MS, adapterFits, addedLines, decideMoment, friendlyPath, gameIds, idleLimiter,
  parseRunLine, permissionLines, reasonText, runningAdapters, statLabel, statLines, statsForGame, validLink, windowPrefixes,
} from '../../quickshell/logic/game-adapters.mjs';
import { configureAdapterGames, isRecognizedGameClass } from '../../quickshell/logic/game-identification.mjs';

const cs2 = { id: 'maxxxbond.cs2', games: ['steam/730'], enabled: true, problem: '' };
const minecraft = { id: 'maxxxbond.minecraft', games: ['window/minecraft'], enabled: true, problem: '' };

test('an adapter fits the open game by its key or its window class', () => {
  assert.deepEqual(gameIds('steam-730', 'steam_app_730'), ['steam/730']);
  assert.deepEqual(gameIds('', 'steam_app_570'), ['steam/570']);
  assert.deepEqual(gameIds('heroic-gog-1207658924', 'heroic'), ['heroic/gog/1207658924']);
  assert.equal(adapterFits(cs2, 'steam-730', 'cs2'), true);
  assert.equal(adapterFits(cs2, 'steam-570', 'dota2'), false);
  assert.equal(adapterFits(minecraft, '', 'Minecraft* 1.21.4'), true);
  assert.equal(adapterFits(minecraft, '', 'firefox'), false);
});

test('one adapter runs per open game, only when enabled and intact', () => {
  const other = { id: 'someone.cs2', games: ['steam/730'], enabled: true, problem: '' };
  assert.deepEqual(runningAdapters([other, cs2, minecraft], [{ key: 'steam-730', windowClass: 'cs2' }]), ['maxxxbond.cs2']);
  assert.deepEqual(runningAdapters([Object.assign({}, cs2, { enabled: false }), other], [{ key: 'steam-730', windowClass: 'cs2' }]), ['someone.cs2']);
  assert.deepEqual(runningAdapters([Object.assign({}, cs2, { problem: 'changed' })], [{ key: 'steam-730', windowClass: 'cs2' }]), []);
  assert.deepEqual(runningAdapters([cs2, minecraft], [{ key: 'steam-730', windowClass: 'cs2' }, { key: '', windowClass: 'minecraft* 1.21' }]),
    ['maxxxbond.cs2', 'maxxxbond.minecraft']);
  assert.deepEqual(runningAdapters([cs2], []), []);
});

test('windows an adapter claims count as games', () => {
  assert.deepEqual(windowPrefixes([minecraft, cs2, Object.assign({}, minecraft, { id: 'x.y', enabled: false })]), ['minecraft']);
  assert.equal(isRecognizedGameClass('Minecraft* 1.21.4'), false);
  configureAdapterGames(['minecraft']);
  assert.equal(isRecognizedGameClass('Minecraft* 1.21.4'), true);
  configureAdapterGames([]);
  assert.equal(isRecognizedGameClass('Minecraft* 1.21.4'), false);
});

test('lines from the runner are checked before anything uses them', () => {
  const line = JSON.stringify({ event: { adapter: 'maxxxbond.cs2', rule: 'ace', kind: 'ace', label: 'Ace\u001b[31m', weight: 1, seconds: 14 } });
  assert.deepEqual(parseRunLine(line), { event: { adapter: 'maxxxbond.cs2', rule: 'ace', kind: 'ace', label: 'Ace[31m', weight: 1, seconds: 14 } });
  assert.equal(parseRunLine(JSON.stringify({ event: { kind: 'explode', weight: 1, seconds: 10 } })), null);
  assert.equal(parseRunLine(JSON.stringify({ event: { kind: 'ace', weight: 3, seconds: 10 } })), null);
  assert.equal(parseRunLine(JSON.stringify({ event: { kind: 'ace', weight: 1, seconds: 100000 } })), null);
  assert.equal(parseRunLine('not json'), null);
  assert.deepEqual(parseRunLine('{"problem":"port-busy","port":31377}'), { problem: 'port-busy', port: 31377 });
  assert.deepEqual(parseRunLine('{"status":"listening"}'), { status: 'listening' });
});

test('a moment becomes a clip above the threshold and within the limits', () => {
  const moment = (kind, weight, adapter = 'a.cs2') => ({ adapter, kind, weight, label: kind, seconds: 10 });
  let limiter = idleLimiter();
  let step = decideMoment(limiter, moment('multikill', 0.5), 0, 0.6);
  assert.deepEqual([step.save, step.reason], [false, 'below']);
  step = decideMoment(step.limiter, moment('ace', 1), 1000, 0.6);
  assert.equal(step.save, true);
  // The same moment reported by a second adapter within 10 s.
  step = decideMoment(step.limiter, moment('ace', 1, 'b.cs2'), 5000, 0.6);
  assert.deepEqual([step.save, step.reason], [false, 'same']);
  // Too soon after the last clip from the same adapter.
  step = decideMoment(step.limiter, moment('multikill', 0.8), 1000 + MIN_GAP_MS - 1, 0.6);
  assert.deepEqual([step.save, step.reason], [false, 'gap']);
  // At most HOUR_LIMIT an hour.
  limiter = idleLimiter();
  let saved = 0;
  for (let i = 0; i < HOUR_LIMIT + 5; i++) {
    step = decideMoment(limiter, moment('ace', 1), i * MIN_GAP_MS * 2, 0.6);
    limiter = step.limiter;
    if (step.save) saved++;
  }
  assert.equal(saved, HOUR_LIMIT);
});

test('an adapter that floods is paused for the session', () => {
  let limiter = idleLimiter();
  let step;
  for (let i = 0; i <= FLOOD_LIMIT; i++) {
    step = decideMoment(limiter, { adapter: 'bad.one', kind: 'custom', weight: 0, seconds: 10 }, i * 100, 0.6);
    limiter = step.limiter;
  }
  assert.equal(step.reason, 'flood');
  step = decideMoment(limiter, { adapter: 'bad.one', kind: 'ace', weight: 1, seconds: 10 }, 3600000, 0.6);
  assert.deepEqual([step.save, step.reason], [false, 'paused']);
  step = decideMoment(limiter, { adapter: 'good.one', kind: 'ace', weight: 1, seconds: 10 }, 3600000, 0.6);
  assert.equal(step.save, true);
});

test('permissions are worded for the person', () => {
  const lines = permissionLines([{ kind: 'listen-local', game: 'steam/730' }, { kind: 'game-file-add', game: 'steam/730', path: '${install}/x.cfg' },
    { kind: 'read-file', path: '${home}/.minecraft/logs/latest.log' }, { kind: 'save-clips' }]);
  assert.deepEqual(lines.map(line => line.text), ['Receives what the game sends to this computer', 'Adds a settings file to the game\'s folder',
    'Reads {path}', 'Can save clips from instant replay', 'No network, no other files and no programs']);
  assert.equal(lines[2].args.path, '~/.minecraft/logs/latest.log');
  assert.equal(friendlyPath('${data}/PrismLauncher/x.log'), '~/.local/share/PrismLauncher/x.log');
  assert.deepEqual(addedLines([{ kind: 'read-file', path: '${home}/a.log' }]).map(line => line.text), ['Reads {path}']);
  assert.equal(reasonText('consent-changed'), 'The adapter changed since you looked. Look it up again.');
  assert.equal(reasonText('nope'), 'Something went wrong.');
  assert.equal(validLink('https://github.com/maxxxbond/pentad-cs2'), true);
  assert.equal(validLink('http://github.com/x'), false);
});

test('stats from a run line are checked, named in the interface language and found for the open game', () => {
  const line = JSON.stringify({ stats: { adapter: 'maxxxbond.cs2', card: ['kills', 'aces', 'kills', 'nope'], items: [
    { id: 'kills', label: 'Kills', labels: { uk: 'Вбивства', Ukrainian: 'x' }, value: 23 },
    { id: 'aces', label: 'Aces\u001b[31m', value: 1 },
    { id: 'kd', label: 'K/D', labels: { pt: 'Razão' }, value: 1.2345 },
    { id: 'Bad id', label: 'x', value: 1 },
    { id: 'big', label: 'Big', value: 1e12 },
    { id: 'text', label: 'Text', value: 'many' },
  ] } });
  const { stats } = parseRunLine(line);
  assert.deepEqual(stats.items.map(item => item.id), ['kills', 'aces', 'kd']);
  assert.deepEqual(stats.items[0].labels, { uk: 'Вбивства' });
  assert.equal(stats.items[1].label, 'Aces[31m');
  assert.equal(stats.items[2].value, 1.2);
  assert.deepEqual(stats.card, ['kills', 'aces']);
  assert.equal(statLabel(stats.items[0], 'uk'), 'Вбивства');
  assert.equal(statLabel(stats.items[0], 'de'), 'Kills');
  assert.equal(statLabel(stats.items[2], 'pt_BR'), 'Razão');
  assert.deepEqual(statLines(stats, 'uk'), [{ label: 'Вбивства', value: '23' }, { label: 'Aces[31m', value: '1' }]);
  assert.equal(statLines(stats, 'en', true).length, 3);
  assert.deepEqual(statLines(null, 'uk'), []);
  assert.equal(parseRunLine(JSON.stringify({ stats: { items: 'x' } })), null);
  assert.equal(statsForGame([cs2, minecraft], { 'maxxxbond.cs2': stats }, 'steam-730', 'cs2'), stats);
  assert.equal(statsForGame([cs2, minecraft], { 'maxxxbond.cs2': stats }, '', 'minecraft 1.21'), null);
  assert.equal(statsForGame(null, {}, 'steam-730', ''), null);
});
