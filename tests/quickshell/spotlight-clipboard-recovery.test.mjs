import { test } from 'node:test';
import assert from 'node:assert/strict';
import { clipboardRecovery, recoveryAction } from '../../quickshell/logic/clipboard-recovery.mjs';

test('a missing dependency offers setup, not an empty search or an automatic install', () => {
  const state = clipboardRecovery({ok:false, reason:'clipboard-missing'});
  assert.equal(state, 'missing'); assert.equal(recoveryAction(state), 'setup');
});
test('only a positively absent watcher in an empty history offers recording', () => {
  for (const [watcher, watching, expected] of [[false,false,'start'], [true,false,'empty'], [null,false,'empty'], [undefined,false,'empty'], [false,true,'empty']]) {
    const state = clipboardRecovery({ok:true, text:'', reason:'clipboard-empty', watcher}, watching);
    assert.equal(state, expected); assert.equal(recoveryAction(state, watching), expected === 'start' ? 'start' : 'retry');
  }
  assert.equal(clipboardRecovery({ok:true,text:'42\tfixture'}), '');
  assert.equal(recoveryAction(''), '');
});
test('failures offer retry, and safe or preview denial offers no mutation', () => {
  for (const [reason,state] of [['clipboard-timeout','timeout'], ['clipboard-permission','permission'], ['clipboard-read-failed','failed'], ['unavailable','failed']]) {
    assert.equal(clipboardRecovery({ok:false,reason}),state);
    assert.equal(recoveryAction(state),'retry');
  }
  assert.equal(recoveryAction(clipboardRecovery({ok:false,reason:'denied'})), '');
  assert.equal(recoveryAction('start', true), 'retry');
});

import { readFileSync } from 'node:fs';
import vm from 'node:vm';
import * as Search from '../../quickshell/logic/spotlight-providers.mjs';
import * as Dispatch from '../../quickshell/logic/spotlight-dispatch.mjs';
const service = readFileSync(new URL('../../quickshell/services/Spotlight.qml', import.meta.url), 'utf8');
const serviceFns = ['applyClipboardReply','retryClipboard','recoverClipboard','stopClipboardWatch'].map(name =>
  service.match(new RegExp('^    function ' + name + '\\(.*?^    }', 'ms'))[0]).join('\n');
function serviceFixture() {
  const calls = [];
  const session = new Dispatch.LauncherSession(); session.open();
  const ctx = vm.createContext({Search, ClipboardRecovery: {clipboardRecovery, recoveryAction}, session,
    visible: true, clipboardMode: true, clipboardWatching: false, clipboardRecovery: 'start', clipboardWatchWanted: false,
    clipboard:[], clearClipboardPreviews() {},
    clipboardWatch: { running: false }, pending: false, actionPending: false,
    services: { preview: false, safeMode: false, settings: {openPage: id => calls.push(['settings',id])}},
    close: () => { session.close(); calls.push(['close']); },
    request: (payload, callback) => calls.push([payload,callback]), accept: () => calls.push(['accept']), search: () => calls.push(['search']) });
  Object.defineProperty(ctx,'clipboardRecoveryAction',{get:()=> recoveryAction(ctx.clipboardRecovery,ctx.clipboardWatching)});
  vm.runInContext(serviceFns,ctx);
  return {ctx,calls,session};
}
const empty = {ok:true,text:'',reason:'clipboard-empty',watcher:false};
test('activation is explicit and rechecks the watcher; changing search discards stale activation', () => {
  for (const [reply,stale,safe,starts] of [[empty,false,false,true], [{...empty,watcher:true},false,false,false], [empty,true,false,false],[empty,false,true,false]]) {
    const {ctx,calls,session}=serviceFixture();
    assert.equal(ctx.clipboardWatch.running,false);
    assert.equal(ctx.recoverClipboard(), true);
    assert.equal(ctx.clipboardWatch.running,false,'no startup before recheck');
    assert.equal(calls[0][0].operation,'clipboard-list');
    if(stale) session.beginQuery(); if(safe) ctx.services.safeMode=true;
    calls[0][1](reply);
    assert.equal(ctx.clipboardWatch.running,starts);
    ctx.stopClipboardWatch(); assert.equal(ctx.clipboardWatch.running,false);
  }
});
test('missing packages open existing Setup check; preview and safe mode never start', () => {
  const {ctx,calls}=serviceFixture(); ctx.clipboardRecovery='missing';
  assert.equal(ctx.recoverClipboard(),true); assert.deepEqual(calls,[['close'],['settings','setup']]);
  for (const flag of ['safeMode','preview']) {
    const {ctx,calls}=serviceFixture(); ctx.services[flag]=true;
    assert.equal(ctx.recoverClipboard(),false); assert.deepEqual(calls,[]);
  }
});

import { mkdtempSync, writeFileSync, rmSync, existsSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { spawnSync } from 'node:child_process';
import { requireSubprocess } from '../fixtures/require-subprocess.mjs';
test('watch command only forwards data explicitly tagged as ordinary clipboard content', t => {
  if (!requireSubprocess(t, '/bin/sh', ['-c', ':'])) return;
  const command = service.match(/command: \['wl-paste', '--watch', 'sh', '-c', '([^']+)'\]/)?.[1];
  assert.ok(command);
  const dir = mkdtempSync(join(tmpdir(),'pentad-clipboard-test-'));
  try {
    const dest = join(dir,'received');
    writeFileSync(join(dir,'cliphist'), '#!/bin/sh\n[ "$1" = store ] && cat > "$RECEIPT"\n', {mode:0o700});
    for (const state of ['nil','clear','sensitive','','future']) {
      const result = spawnSync('/bin/sh',['-c',command],{input:'fixture', timeout:5000, env:{...process.env,PATH:dir+':/usr/bin:/bin',CLIPBOARD_STATE:state,RECEIPT:dest}});
      assert.equal(result.status,0); assert.equal(existsSync(dest),false);
    }
    const result = spawnSync('/bin/sh',['-c',command],{input:'fixture',timeout:5000,env:{...process.env,PATH:dir+':/usr/bin:/bin',CLIPBOARD_STATE:'data',RECEIPT:dest}});
    assert.equal(result.status,0); assert.equal(readFileSync(dest,'utf8'),'fixture');
  } finally { rmSync(dir,{recursive:true,force:true}); }
});

import { resolveTheme, contrastRatio, farTokens } from '../../quickshell/logic/theme.mjs';
test('the recovery CTA uses the readable accent ink in both default appearances', () => {
  for (const appearance of ['dark','light']) {
    const tokens = resolveTheme({appearance,accent:'#869677',fontFamily:'Geist',reducedMotion:true});
    const accessible = farTokens(tokens);
    assert.ok(contrastRatio(accessible.onAccent,tokens.accent) >= 4.5);
    assert.ok(contrastRatio(tokens.textMuted,tokens.surfaceRaised) >= 4.5);
  }
});
