import test from 'node:test';
import assert from 'node:assert/strict';
import { gestureCommands, gestureStates, gestures, keptGestures } from '../../quickshell/logic/input-settings.mjs';

test('every gesture has a label, help and at least one bind', () => {
  for (const item of gestures) {
    assert.ok(item.label && item.help, item.id);
    assert.ok(item.binds.length > 0, item.id);
  }
});

test('switches fall back to each gesture default: the Board swipe on, the workspace swipe off', () => {
  assert.deepEqual(gestureStates(undefined), { board: true, workspaces: false });
  assert.deepEqual(gestureStates({ board: false, workspaces: true }), { board: false, workspaces: true });
  assert.deepEqual(gestureStates({ board: 'no' }), { board: true, workspaces: false }, 'a wrong type is ignored');
});

test('a saved document keeps only known boolean switches', () => {
  assert.deepEqual(keptGestures({ board: false, pinch: true, workspaces: 1 }), { board: false });
  assert.deepEqual(keptGestures(null), {});
});

test('hyprlang: one gesture keyword per bind, the Board swipes dispatch Pentad global shortcuts', () => {
  assert.deepEqual(gestureCommands({ board: true, workspaces: true }, false), [
    ['hyprctl', 'keyword', 'gesture', '3,up,dispatcher,global,pentad:gesture-board-open'],
    ['hyprctl', 'keyword', 'gesture', '3,down,dispatcher,global,pentad:gesture-board-close'],
    ['hyprctl', 'keyword', 'gesture', '3,horizontal,workspace'],
  ]);
});

test('Lua: one eval with hl.gesture calls; the Board swipe sends its travel as custom events', () => {
  const [command] = gestureCommands({ board: true, workspaces: true }, true);
  assert.equal(command[0], 'hyprctl');
  assert.equal(command[1], 'eval');
  assert.deepEqual(command[2].split('\n'), [
    'hl.gesture({ fingers = 3, direction = "vertical", action = { '
      + 'start = function() hl.dispatch(hl.dsp.event("pentad-gesture,board,start")) end, '
      + 'update = function(e) hl.dispatch(hl.dsp.event("pentad-gesture,board,update," .. e.delta.y .. "," .. e.time_ms)) end, '
      + 'finish = function(e) hl.dispatch(hl.dsp.event("pentad-gesture,board,finish," .. tostring(e.cancelled == true))) end } })',
    'hl.gesture({ fingers = 3, direction = "horizontal", action = "workspace" })',
  ]);
});

test('nothing switched on sends nothing', () => {
  assert.deepEqual(gestureCommands({ board: false, workspaces: false }, true), []);
  assert.deepEqual(gestureCommands(null, false), []);
});
