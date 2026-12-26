import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { PULL, TOOTH_COUNT, dialMinutes, dragSlack, toothFor, remainingShare, keyboardMinutes } from '../../quickshell/logic/ratchet.mjs';
import { startFocus, focusMinutes, FOCUS_CHOICES, remainingSeconds } from '../../quickshell/logic/focus-session.mjs';
import { parseDocument } from '../../quickshell/logic/config.mjs';
import { canPlayRatchet, groupTurnedOn, soundSettings } from '../../quickshell/logic/sounds.mjs';

test('each physical detent starts exactly that focus length, not only the Settings presets', () => {
  const started = Date.UTC(2026, 11, 26);
  for (let i = 1; i <= TOOTH_COUNT; ++i) {
    const mins = i * PULL.step;
    assert.equal(toothFor(25 * i, 450), i);
    assert.ok(dialMinutes(mins));
    const s = startFocus(mins, 5, started);
    assert.equal(s.focusMinutes, mins);
    assert.equal(remainingSeconds(s, started), mins * 60);
  }
  assert.deepEqual(FOCUS_CHOICES, [15,25,50,90]);
  assert.equal(focusMinutes(55), 25);
  assert.equal(parseDocument('interface', JSON.stringify({focusLength:55})).ok, false);
  for (const bad of [NaN, Infinity, -5, 0, 3, 5.9, '55', 95, 86400]) {
    assert.equal(dialMinutes(bad), false);
    assert.equal(startFocus(bad,5,started).focusMinutes,25);
  }
});

test('zero, slack, reverse, nonfinite and undersized travel cannot accidentally choose a duration', () => {
  for (const value of [-200, 0, 6, NaN, Infinity, '7', null]) assert.equal(toothFor(value,400),0);
  for (const room of [-2, 0, 4, NaN, Infinity, null]) assert.equal(toothFor(55,room),0);
  assert.equal(toothFor(7,450),1);
  assert.equal(toothFor(10000,450),18);
  assert.deepEqual([30,25,20,1,0].map(x=>toothFor(x,90)), [6,5,4,0,0]);
  assert.deepEqual([1.25,10,89,90].map(x=>keyboardMinutes(x,1)), [5,15,90,90]);
  assert.deepEqual([5,5.25,90,Infinity].map(x=>keyboardMinutes(x,-1)), [5,5,85,20]);
});

test('first tooth and every other detent remain reachable with integer-pixel pointer movement on narrow cards', () => {
  for (const travel of [81.33333333333334, 111.33333333333334, 131.33333333333334, 300, 450]) {
    const slack = dragSlack(travel);
    assert.ok(slack > 1 && slack <= PULL.slack);
    assert.equal(toothFor(1,travel),0);
    assert.equal(toothFor(slack,travel),0);
    for (let i=1;i<=TOOTH_COUNT;++i) {
      assert.equal(toothFor(Math.round(i*travel/TOOTH_COUNT),travel),i, String([travel,i]));
      assert.equal(keyboardMinutes(i*PULL.step-PULL.step,1),i*PULL.step);
    }
  }
  assert.equal(dragSlack(450),PULL.slack);
  assert.equal(dragSlack(0),PULL.slack);
  assert.equal(dragSlack(NaN),PULL.slack);
});

test('short, long, external and malformed countdowns stay finite, including the final seconds', () => {
  assert.equal(remainingShare(0,7200),0);
  assert.equal(remainingShare(7199,7200),7199/7200);
  assert.equal(remainingShare(30,75),30/5400);
  assert.equal(remainingShare(2436,3300),2436/5400);
  assert.equal(remainingShare(99999,null),1);
  for (const value of [NaN, Infinity, -1, null, 'abc'])
    assert.equal(remainingShare(value,300),0);
});

test('the mechanical click respects interface, its own switch, the live sink and mute; no programmatic preview', () => {
  const sink=(volume=.5,muted=false)=>({kind:'ready',value:{output:{volume,muted}}});
  const on=soundSettings({});
  assert.equal(canPlayRatchet(on,sink()),true);
  assert.equal(canPlayRatchet(on,sink(.5,true)),false);
  assert.equal(canPlayRatchet(on,sink(0)),false);
  for (const value of [null,{kind:'unavailable'},{kind:'ready',value:{}},sink(Infinity)]) assert.equal(canPlayRatchet(on,value),false);
  assert.equal(canPlayRatchet(soundSettings({sounds:false}),sink()),false);
  assert.equal(canPlayRatchet(soundSettings({soundRatchet:false}),sink()),false);
  assert.equal(groupTurnedOn({soundRatchet:false},{soundRatchet:true}),'');
  assert.equal(parseDocument('interface', JSON.stringify({soundRatchet:false})).value.soundRatchet,false);
  assert.equal(parseDocument('interface', JSON.stringify({soundRatchet:'no'})).ok,false);
  assert.equal(readFileSync(new URL('../../quickshell/assets/sounds/ratchet.oga',import.meta.url)).subarray(0,4).toString(),'OggS');
});
