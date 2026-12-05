import test from 'node:test';
import assert from 'node:assert/strict';
import { gamepadDefaults, gamepadEnabled, parseGamepadLine, gamepadContext, surfaceOf, nextSurface, gamepadCommand,
  repeats, homeChord, heldAfter, GAMES_QUERY, guideOwner } from '../../quickshell/logic/gamepad.mjs';

test('the gamepad drives the shell unless switched off', () => {
  assert.equal(gamepadDefaults.gamepadShell, true);
  assert.equal(gamepadEnabled({}), true);
  assert.equal(gamepadEnabled(null), true);
  assert.equal(gamepadEnabled({ gamepadShell: false }), false);
  assert.equal(gamepadEnabled({ gamepadShell: 'no' }), true, 'a broken value keeps the default');
});

test('reads the helper lines and refuses anything else', () => {
  assert.deepEqual(parseGamepadLine('{"event":"press","button":"a","locked":false}'),
    { event: 'press', button: 'a', locked: false, steam: false });
  assert.deepEqual(parseGamepadLine('{"event":"press","button":"guide","locked":true,"steam":true}'),
    { event: 'press', button: 'guide', locked: true, steam: true });
  assert.deepEqual(parseGamepadLine('{"event":"release","button":"up"}'),
    { event: 'release', button: 'up', locked: false, steam: false });
  assert.deepEqual(parseGamepadLine('{"event":"devices","count":9,"names":["Pad",3],"denied":1}'),
    { event: 'devices', count: 1, names: ['Pad'], denied: 1 });
  for (const line of ['', 'nope', '[]', '{"event":"press","button":"start"}', '{"event":"tap","button":"a"}'])
    assert.equal(parseGamepadLine(line), null, line);
});

test('a game or another fullscreen window keeps the gamepad unless a Pentad surface is open', () => {
  assert.equal(gamepadContext({}), 'idle');
  assert.equal(gamepadContext({ playing: true }), 'game');
  assert.equal(gamepadContext({ fullscreen: true }), 'game', 'a film or an emulator in fullscreen counts too');
  assert.equal(gamepadContext({ fullscreen: true, spotlight: { visible: true, query: GAMES_QUERY } }), 'games');
  assert.equal(gamepadContext({ spotlight: { visible: true, query: 'game' } }), 'games');
  assert.equal(gamepadContext({ spotlight: { visible: true, query: 'fire' } }), 'search');
  assert.equal(gamepadContext({ navigation: { mode: 'overview' }, island: true }), 'windows');
  assert.equal(gamepadContext({ navigation: { mode: 'all' } }), 'idle', 'Alt+Tab belongs to the keyboard');
  assert.equal(gamepadContext({ island: true, playing: true }), 'island');
});

test('a game gets every button and the shell none', () => {
  for (const button of ['a', 'b', 'guide', 'lb', 'up', 'menu']) assert.equal(gamepadCommand('game', button), '', button);
});

test('outside a surface only Home answers, and the guide button can be left to Steam', () => {
  assert.equal(gamepadCommand('idle', 'guide'), 'home');
  assert.equal(gamepadCommand('idle', 'guide', { guide: 'steam' }), '');
  assert.equal(guideOwner({}), 'pentad');
  assert.equal(guideOwner({ gamepadGuide: 'steam' }), 'steam');
  assert.equal(guideOwner({ gamepadGuide: 'x' }), 'pentad');
  for (const button of ['a', 'b', 'lb', 'rb', 'up', 'view', 'menu']) assert.equal(gamepadCommand('idle', button), '', button);
});

test('inside surfaces A opens, B goes back and the bumpers change surface', () => {
  for (const context of ['games', 'search', 'windows', 'island']) {
    assert.equal(gamepadCommand(context, 'a'), 'accept');
    assert.equal(gamepadCommand(context, 'b'), 'back');
    assert.equal(gamepadCommand(context, 'lb'), 'surface-previous');
    assert.equal(gamepadCommand(context, 'rb'), 'surface-next');
    assert.equal(gamepadCommand(context, 'guide'), 'home');
  }
  assert.equal(gamepadCommand('games', 'down'), 'down');
  assert.equal(gamepadCommand('games', 'left'), '', 'the list is one column');
  assert.equal(gamepadCommand('games', 'menu'), 'actions');
  assert.equal(gamepadCommand('windows', 'left'), 'previous');
  assert.equal(gamepadCommand('windows', 'up'), 'previous');
  assert.equal(gamepadCommand('windows', 'right'), 'next');
  assert.equal(gamepadCommand('windows', 'down'), 'next');
  assert.equal(gamepadCommand('island', 'right'), 'next');
  assert.equal(gamepadCommand('island', 'up'), '');
  assert.equal(gamepadCommand('windows', 'menu'), '');
});

test('the game hub takes the pad over a game too: bumpers change tab, X is its second action', () => {
  assert.equal(gamepadContext({ hub: true, playing: true, spotlight: { visible: true } }), 'hub');
  assert.equal(gamepadCommand('hub', 'lb'), 'tab-previous');
  assert.equal(gamepadCommand('hub', 'rb'), 'tab-next');
  assert.equal(gamepadCommand('hub', 'x'), 'secondary');
  assert.equal(gamepadCommand('hub', 'left'), 'left');
  assert.equal(gamepadCommand('hub', 'guide'), 'home');
  assert.equal(gamepadCommand('hub', 'menu'), '');
  assert.equal(gamepadCommand('game', 'x'), '');
});

test('the surfaces sit in one row that wraps', () => {
  assert.equal(surfaceOf('search'), 'games');
  assert.equal(surfaceOf('island'), 'island');
  assert.equal(surfaceOf('idle'), '');
  assert.equal(nextSurface('games', 1), 'island');
  assert.equal(nextSurface('games', -1), 'windows');
  assert.equal(nextSurface('island', 1), 'windows');
  assert.equal(nextSurface('windows', -1), 'island');
  assert.equal(nextSurface('', 1), 'island', 'from nowhere the row starts at Games');
});

test('moves repeat while held, other commands do not', () => {
  for (const command of ['up', 'down', 'left', 'right', 'previous', 'next']) assert.equal(repeats(command), true, command);
  for (const command of ['accept', 'back', 'home', 'surface-next', '']) assert.equal(repeats(command), false, command);
});

test('View and Menu held together make Home', () => {
  let held = [];
  held = heldAfter(held, { event: 'press', button: 'view' });
  assert.equal(homeChord(held), false);
  held = heldAfter(held, { event: 'press', button: 'menu' });
  assert.deepEqual(held, ['view', 'menu']);
  assert.equal(homeChord(held), true);
  held = heldAfter(held, { event: 'press', button: 'menu' });
  assert.deepEqual(held, ['view', 'menu'], 'a repeated press is held once');
  held = heldAfter(held, { event: 'release', button: 'view' });
  assert.deepEqual(held, ['menu']);
  assert.deepEqual(heldAfter(['nope', 'a'], { event: 'press', button: 'zz' }), ['a']);
});

test('Settings names the pads it reads and says when one cannot be read', async () => {
  const { gamepadStatus } = await import('../../quickshell/logic/gamepad.mjs');
  assert.deepEqual(gamepadStatus({}), { text: 'No gamepad connected', args: {}, error: false });
  assert.deepEqual(gamepadStatus({ connected: ['Pad A', 'Pad B'] }), { text: '{names}', args: { names: 'Pad A, Pad B' }, error: false });
  assert.equal(gamepadStatus({ connected: ['Pad A'], denied: 1 }).error, true);
});
