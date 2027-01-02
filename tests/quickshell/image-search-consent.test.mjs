import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
import * as Tools from '../../quickshell/logic/bar-tools.mjs';

const repo = new URL('../../quickshell/', import.meta.url);
const desktop = readFileSync(new URL('services/Desktop.qml', repo), 'utf8');
const screenshot = readFileSync(new URL('services/Screenshot.qml', repo), 'utf8');
const method = (source, name) => {
  const match = source.match(new RegExp('^    function ' + name + '\\([^]*?\\n    }', 'm'));
  assert.ok(match, name);
  return match[0];
};

// All effect boundaries are inert. In particular never spawn the shell script, clipboard, browser or a picker.
function fresh(config = {}) {
  const calls = [], picks = [], results = [];
  const ctx = { Tools, Feedback: { captureKinds: ['image-search'], scanKinds: [] }, pendingPicks: {}, pickFiles: {},
    pendingRecording: null, preview: false, safeMode: false, barTools: config, scriptRequest: '', serial: 0,
    Qt: { callLater: cb => cb() }, trackTool() {}, closeQrResults() {}, console: { log() {} },
    screenshotController: { pick(token, options) { picks.push({ token, options }); return true; } },
    run(argv, kind) { calls.push({ kind, argv: Array.from(argv) }); },
    commandFinished(token, result) { results.push({ token, ...result }); },
  };
  ctx.root = ctx;
  vm.createContext(ctx);
  vm.runInContext(['command', 'startScript', 'startPick', 'pickDone', 'pickCancelled', 'discardPick']
    .map(name => method(desktop, name)).join('\n'), ctx, { timeout: 500 });
  return { ctx, calls, picks, results, send(ids, token = picks[0].token) {
    ctx.pickDone(token, { engines: ids, path: '/fixture/pentad-pick-00000000000000000000000000000001.png', rect: { width: 23, height: 17 } });
  } };
}

test('disclosure offers each registered recipient by actual host and distinguishes automatic upload from a landing page', () => {
  const offers = Tools.imageSearchOffers();
  assert.equal(offers.length, 9);
  for (const offer of offers) {
    const engine = Tools.searchEngine(offer.id);
    assert.deepEqual(offer, { id: engine.id, name: engine.name, host: new URL(engine.upload?.url || engine.url).host,
      sendsImage: !!engine.upload, preferred: false });
  }
});

test('ask, default and named image actions choose locally; only explicit, eligible ids start the operation', () => {
  for (const [command, config, ids] of [
    ['image-search', {}, ['google', 'bing']], ['image-search', { search: { mode: 'direct', engine: 'bing' } }, ['bing']],
    ['image-search:tineye', {}, ['tineye']],
  ]) {
    const h = fresh(config), token = h.ctx.command(command);
    assert.equal(h.picks.length, 1);
    assert.equal(h.calls.length, 0);
    const offers = Array.from(h.picks[0].options.engines);
    if (ids.length === 1) assert.deepEqual(offers.map(i => [i.id, i.preferred]), [[ids[0], true]]);
    else assert.ok(offers.every(i => !i.preferred));
    h.send(ids, 'stale-pick'); assert.equal(h.calls.length, 0);
    h.send(ids, token); h.send(ids, token);
    assert.equal(h.calls.length, 1);
    assert.equal(h.calls[0].kind, 'script:capture:' + ids.join(','));
    assert.equal(h.calls[0].argv[4], Tools.imageCaptureScript);
    assert.deepEqual(h.calls[0].argv.slice(7), ids.map(id => {
      const e = Tools.searchEngine(id);
      return e.url + '|' + (e.upload ? e.upload.url + '|' + e.upload.field : '|');
    }));
  }
});

test('cancel, empty, changed settings, duplicate, foreign and safe-mode cases cannot copy or launch', () => {
  for (const ids of [undefined, [], ['google'], ['bing','bing'], ['bing','foreign'], 'bing']) {
    const h = fresh();
    h.ctx.command('image-search:bing'); h.send(ids);
    assert.deepEqual(h.calls.map(x => x.kind), ['notice']); // only discard the helper-owned temp crop
    assert.deepEqual(h.calls[0].argv.slice(0, 2), ['rm','-f']);
    assert.equal(h.results[0].reason, 'cancelled');
  }
  for (const changed of ['disabled', 'safeMode', 'preview']) {
    const h = fresh();
    h.ctx.command('image-search:google');
    if (changed === 'disabled') h.ctx.barTools = {search: {engines: {google:false}}};
    else h.ctx[changed] = true;
    h.send(['google']);
    assert.ok(h.calls.every(x => x.kind === 'notice')); assert.equal(h.results[0].reason, 'cancelled');
  }
  const h = fresh(), token = h.ctx.command('image-search:google');
  h.ctx.pickCancelled(token); h.send(['google'], token); assert.equal(h.calls.length, 0);
  const denied = fresh({search:{engines:{google:false}}});
  denied.ctx.command('image-search:google'); assert.equal(denied.picks.length, 0); assert.equal(denied.calls.length, 0);
  const bad = fresh(); bad.ctx.command('image-search:not-a-site'); assert.equal(bad.picks.length, 0); assert.equal(bad.calls.length, 0);
});

test('a standalone open-page command uses only the fixed landing URL and has no access to selected pixels', () => {
  const h = fresh(); h.ctx.command('image-open:google');
  assert.equal(h.picks.length, 0); assert.deepEqual(h.calls, [{kind:'opened', argv:['xdg-open',Tools.searchEngine('google').url]}]);
});

test('screenshot crop worker requires a current, nonempty, deduplicated offered choice for an image search, but not for OCR', () => {
  const calls = [];
  const c = {active:true, mode:'pick', pickToken:'review', worker:null, session:'fixture', pickScale:1,
    pickEngines:Tools.imageSearchOffers({}, 'google'), startRequest:(payload,kind)=>calls.push({payload,kind})};
  vm.createContext(c); vm.runInContext(method(screenshot,'finishPick'),c,{timeout:500});
  const rect={x:2,y:4,width:80,height:20};
  for (const ids of [undefined,[],['bing'],['google','google']]) assert.equal(c.finishPick(rect,ids),false);
  assert.equal(calls.length,0); assert.equal(c.finishPick(rect,['google']),true);
  assert.equal(calls.length,1); assert.equal(calls[0].kind,'crop'); assert.deepEqual({...calls[0].payload.rect},rect);
  c.pickEngines=[]; assert.equal(c.finishPick(rect),true); assert.equal(calls.length,2);
});
