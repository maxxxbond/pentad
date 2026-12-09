import test from 'node:test';
import assert from 'node:assert/strict';
import { gamepadDefaults, gamepadEnabled, parseGamepadLine, gamepadContext, surfaceOf, nextSurface, gamepadCommand,
  repeats, homeChord, heldAfter, GAMES_QUERY, guideOwner, rumbleEnabled, lightbarChoice, lightbarColor, lightbarCustom, familyOfName, familyIcon,
  padDetail, buttonGlyph, hintFamily, rumbleRequest, shortPadName, buttonShape } from '../../quickshell/logic/gamepad.mjs';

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
    { event: 'devices', count: 1, names: ['Pad'], denied: 1, pads: [] });
  assert.deepEqual(parseGamepadLine('{"event":"devices","names":["DualSense"],"denied":0,"pads":[{"id":"event30","name":"DualSense","family":"playstation","bus":"bluetooth","battery":15,"charging":false,"rumble":true,"lightbar":true},{"name":"X","family":"atari","battery":400},7]}').pads, [
    { id: 'event30', name: 'DualSense', family: 'playstation', bus: 'bluetooth', battery: 15, charging: false, rumble: true, lightbar: true },
    { id: '', name: 'X', family: 'other', bus: 'other', battery: null, charging: false, rumble: false, lightbar: false },
  ]);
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
  assert.equal(gamepadCommand('hub', 'menu'), 'settings');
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

test('rumble and the light bar follow their settings', () => {
  assert.equal(rumbleEnabled({}), true);
  assert.equal(rumbleEnabled({ gamepadRumble: false }), false);
  assert.equal(lightbarChoice({}), 'accent');
  assert.equal(lightbarChoice({ gamepadLightbar: 'keep' }), 'keep');
  assert.equal(lightbarChoice({ gamepadLightbar: 'rainbow' }), 'accent');
  assert.equal(lightbarColor('accent', '#0A84FF'), '#0a84ff', 'a vivid accent stays as it is');
  assert.equal(lightbarColor('accent', '#869677'), '#8fff26', 'a soft accent lights at full strength');
  assert.equal(lightbarColor('accent', '#ff0a84ff'), '#0a84ff', 'Qt writes a translucent color with its alpha first');
  assert.equal(lightbarColor('accent', '#808080'), '#ffffff', 'a grey lights white');
  assert.equal(lightbarColor('custom', '#869677', '#FF2D92'), '#ff2d92');
  assert.equal(lightbarColor('custom', '#869677', 'pink'), '#0a84ff');
  assert.equal(lightbarCustom({ gamepadLightbarColor: '#ff2d92' }), '#FF2D92');
  assert.equal(lightbarCustom({}), '#0A84FF');
  assert.equal(lightbarColor('off', '#4f8cff'), '#000000');
  assert.equal(lightbarColor('keep', '#4f8cff'), null);
});

test('a pad shows its family and how it is connected', () => {
  assert.equal(familyOfName('DualSense Wireless Controller'), 'playstation');
  assert.equal(familyOfName('Wireless Controller'), 'playstation', 'a DualShock 4 calls itself that');
  assert.equal(familyOfName('Microsoft Xbox Series S|X Controller'), 'xbox');
  assert.equal(familyOfName('Nintendo Switch Pro Controller'), 'nintendo');
  assert.equal(familyOfName('8BitDo Ultimate'), 'other');
  assert.equal(familyIcon('playstation'), 'devices/stadia-controller');
  assert.equal(familyIcon('other'), 'devices/sports-esports');
  assert.equal(padDetail({ bus: 'bluetooth', battery: 15, charging: false }), 'Bluetooth · 15%');
  assert.equal(padDetail({ bus: 'usb', battery: 80, charging: true }), 'USB · 80%, charging');
  assert.equal(padDetail({ bus: 'usb', battery: null }), 'USB');
});

test('the hints name the buttons of the pad in use', () => {
  assert.equal(buttonGlyph('xbox', 'a'), 'A');
  assert.equal(buttonGlyph('playstation', 'a'), '✕');
  assert.equal(buttonGlyph('playstation', 'b'), '○');
  assert.equal(buttonGlyph('playstation', 'rb'), 'R1');
  assert.equal(buttonGlyph('nintendo', 'a'), 'B', 'the south button of a Nintendo pad reads B');
  assert.equal(buttonGlyph('other', 'lb'), 'LB');
  assert.equal(hintFamily('playstation', [{ family: 'xbox' }]), 'playstation', 'the pad pressed last wins');
  assert.equal(hintFamily('', [{ family: 'nintendo' }]), 'nintendo');
  assert.equal(hintFamily('', []), 'xbox');
  assert.equal(parseGamepadLine('{"event":"press","button":"a","family":"playstation"}').family, 'playstation');
  assert.equal(parseGamepadLine('{"event":"press","button":"a","family":"sega"}').family, undefined);
});

test('a rumble goes to one pad, the one pressed last or the one being tested', () => {
  assert.equal(rumbleRequest('confirm', 'event30'), '{"rumble":"confirm","pad":"event30"}');
  assert.equal(rumbleRequest('tick', ''), '{"rumble":"tick"}', 'no pad known yet: every pad');
  assert.equal(rumbleRequest('boom', '../x'), '{"rumble":"confirm"}');
  assert.equal(parseGamepadLine('{"event":"press","button":"a","family":"xbox","pad":"event23"}').pad, 'event23');
  assert.equal(parseGamepadLine('{"event":"press","button":"a","pad":"/dev/x"}').pad, undefined);
});

test('a pad is named without the words every pad has', () => {
  assert.equal(shortPadName('DualSense Wireless Controller'), 'DualSense');
  assert.equal(shortPadName('Xbox Series X Controller'), 'Xbox Series X');
  assert.equal(shortPadName('Controller'), 'Controller');
  assert.equal(shortPadName('8BitDo Pro 2'), '8BitDo Pro 2');
});

test('the hints draw PlayStation buttons as shapes', () => {
  assert.equal(buttonShape('playstation', 'a'), 'pad-cross');
  assert.equal(buttonShape('playstation', 'y'), 'pad-triangle');
  assert.equal(buttonShape('playstation', 'lb'), '');
  assert.equal(buttonShape('xbox', 'a'), '');
});
