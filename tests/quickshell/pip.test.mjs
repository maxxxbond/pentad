import test from 'node:test';
import assert from 'node:assert/strict';
import { MARGIN, MAX_PIPS, closePip, findPip, keepDrawing, movePip, openPip, pipAddress, reconcilePips, reshapePip,
  resizePip } from '../../quickshell/logic/pip.mjs';
import { menuEntries } from '../../quickshell/logic/app-menu.mjs';
import { ACTIONS, allActions } from '../../quickshell/logic/hotkeys.mjs';

const area = { x: 0, y: 40, width: 1920, height: 1040 };
const video = { address: '0xa1', output: 'DP-1', width: 1600, height: 900 };
const overlap = (a, b) => a.x < b.x + b.width && b.x < a.x + a.width && a.y < b.y + b.height && b.y < a.y + a.height;

test('addresses take both spellings and nothing else', () => {
  assert.equal(pipAddress('A1'), '0xa1');
  assert.equal(pipAddress('0xA1'), '0xa1');
  for (const bad of ['', null, '0x1; exec', 'address:0x1']) assert.equal(pipAddress(bad), '');
});

test('a picture opens in the bottom right corner with the shape of its window', () => {
  const [pip] = openPip([], video, area);
  assert.equal(pip.x + pip.width, 1920 - MARGIN);
  assert.equal(pip.y + pip.height, 1080 - MARGIN);
  assert.ok(Math.abs(pip.width / pip.height - 16 / 9) < 0.02);
});

test('one picture per window, the next ones beside it, the oldest gives way', () => {
  let pips = openPip([], video, area);
  assert.equal(openPip(pips, video, area), pips);
  for (let n = 2; n <= MAX_PIPS; n++) pips = openPip(pips, { ...video, address: '0xa' + n, width: 700, height: 900 }, area);
  assert.equal(pips.length, MAX_PIPS);
  pips.forEach((a, i) => pips.slice(i + 1).forEach(b => assert.ok(!overlap(a, b))));
  const more = openPip(pips, { ...video, address: '0xff' }, area);
  assert.equal(more.length, MAX_PIPS);
  assert.equal(findPip(more, '0xa1'), null);
});

test('a moved picture stays whole on the output and is pulled to a near edge', () => {
  const pips = openPip([], video, area);
  const free = movePip(pips, '0xa1', 500, 400, area)[0];
  assert.deepEqual([free.x, free.y], [500, 400]);
  const near = movePip(pips, '0xa1', MARGIN + 20, 50, area)[0];
  assert.deepEqual([near.x, near.y], [MARGIN, 40 + MARGIN]);
  const out = movePip(pips, '0xa1', 9000, -9000, area)[0];
  assert.deepEqual([out.x + out.width, out.y], [1920 - MARGIN, 40 + MARGIN]);
  assert.equal(movePip(pips, '0xa1', NaN, 0, area), pips);
});

test('resizing keeps the shape, the held point and the limits', () => {
  const pips = movePip(openPip([], video, area), '0xa1', 600, 400, area);
  const bigger = resizePip(pips, '0xa1', 600, 0, 0, area)[0];
  assert.deepEqual([bigger.x, bigger.y, bigger.width, bigger.height], [600, 400, 600, 338]);
  const huge = resizePip(pips, '0xa1', 1e6, 0.5, 0.5, area)[0];
  assert.ok(huge.width <= 1920 * 0.6 && huge.height <= 1040 * 0.6 + 1);
  assert.equal(resizePip(pips, '0xa1', 1, 0.5, 0.5, area)[0].width, 160);
});

test('a window that changes its shape keeps its corner', () => {
  const pips = openPip([], video, area);
  const tall = reshapePip(pips, '0xa1', 900, 1600, area)[0];
  assert.ok(tall.height > tall.width);
  assert.deepEqual([tall.x + tall.width, tall.y + tall.height], [1920 - MARGIN, 1080 - MARGIN]);
  assert.equal(reshapePip(pips, '0xa1', 3200, 1800, area), pips);
});

test('closed windows lose their picture and a lost output hands it on', () => {
  const pips = openPip(openPip([], video, area), { ...video, address: '0xb2' }, area);
  assert.equal(reconcilePips(pips, ['a1', 'b2'], { 'DP-1': area }), pips);
  assert.deepEqual(reconcilePips(pips, ['0xb2'], { 'DP-1': area }).map(p => p.address), ['0xb2']);
  const small = { x: 0, y: 40, width: 1280, height: 680 };
  const moved = reconcilePips(pips, ['0xa1', '0xb2'], { 'eDP-1': small });
  moved.forEach(p => assert.ok(p.output === 'eDP-1' && p.x + p.width <= 1280 && p.y + p.height <= 720));
  assert.equal(closePip(pips, '0xcc'), pips);
  assert.equal(closePip(pips, 'a1').length, 1);
});

test('the window keeps drawing while its picture is open', () => {
  assert.equal(keepDrawing('0xa1', true)[1], 'setprop address:0xa1 render_unfocused 1');
  assert.equal(keepDrawing('a1', false)[0], 'hl.dsp.window.set_prop({ prop = "render_unfocused", value = "unset", window = "address:0xa1" })');
  assert.equal(keepDrawing('nope; exec', true), null);
});

test('the app menu and the shortcut appear only where windows can be captured', () => {
  const window = { address: '0xa1', floating: false };
  const row = facts => menuEntries({ window, ...facts }).find(entry => entry.id === 'pip');
  assert.equal(row({}), undefined);
  assert.deepEqual(row({ canPip: true }).action, { kind: 'pip', on: true });
  assert.equal(row({ canPip: true, pip: true }).text, 'Close picture in picture');
  assert.ok(ACTIONS.some(item => item.id === 'pip'));
  assert.ok(!allActions([], {}).some(item => item.id === 'pip'));
  assert.ok(allActions([], { pip: true }).some(item => item.id === 'pip'));
});
