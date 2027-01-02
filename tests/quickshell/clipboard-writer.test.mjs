import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
import * as Model from '../../quickshell/logic/instant-text.mjs';

const read = file => fs.readFileSync(new URL('../../quickshell/' + file, import.meta.url), 'utf8');
const method = (file, name) => read(file).match(new RegExp('^    function ' + name + '\\(.*?^    }','ms'))[0];
function context(fields, file, name) {
  const c = vm.createContext(fields);
  c.root = c;
  if (file.startsWith('shell/')) c.window = c;
  vm.runInContext(method(file, name), c);
  return c;
}
const large = '--Україна\r\n😀'.repeat(10000);

test('Jobs delegates full text to the narrow writer and only reports actual failures', () => {
  const pending = [], launch = [];
  const c = context({
    enabled: true, text: s => s, writeText: (value, done) => { pending.push([value,done]); return true; },
    Quickshell: {execDetached: argv => launch.push(Array.from(argv))}
  }, 'services/Jobs.qml', 'copyText');
  assert.equal(c.copyText(large), true);
  assert.equal(pending[0][0], large);
  assert.equal(launch.length, 0);
  pending[0][1]({ok:true});
  assert.equal(launch.length, 0);
  assert.equal(c.copyText(large), true);
  pending[1][1]({ok:false,reason:'io'});
  pending[1][1]({ok:false});
  assert.equal(launch.length, 1);
  assert.equal(launch[0].at(-1), 'Could not copy. Try again.');
  assert.ok(!launch[0].includes(large));
  c.enabled = false;
  assert.equal(c.copyText(large), false);
  assert.equal(pending.length, 2);
  assert.equal(launch.length, 1);
  c.enabled = true;
  c.writeText = () => false;
  assert.equal(c.copyText(large), false);
  assert.equal(launch.length, 2);
});

test('InstantText waits for receipt, refuses concurrent and late callbacks, recovers after failure', () => {
  const pending = [], results = [];
  const c = context({
    Model, enabled:true, pendingCopy:0, copySerial:0,
    writeText: (value,done) => { pending.push([value,done]); return true; },
    finish: r => results.push(r)
  }, 'services/InstantText.qml', 'copy');
  assert.equal(c.copy(large,'Converted text copied'),true);
  assert.equal(c.copy('another','Converted text copied'),false);
  assert.equal(results.length,0);
  assert.equal(pending[0][0],large);
  pending[0][1]({ok:false});
  assert.equal(results[0].ok,false);
  assert.equal(results[0].message,'Could not copy. Try again.');
  c.copy('retry','Converted text copied');
  pending[0][1]({ok:true});
  assert.equal(results.length,1);
  pending[1][1]({ok:true});
  assert.equal(results[1].title,'Converted text copied');
  assert.equal(results[1].detail,'retry');
  c.copy(large,'Converted text copied');
  c.enabled=false;
  c.pendingCopy=0;
  pending[2][1]({ok:true});
  assert.equal(results.length,2);
  assert.equal(c.copy(large,'Converted text copied'),false);
  c.enabled=true;c.writeText=()=>false;
  c.copy(large,'Converted text copied');
  assert.equal(results[2].ok,false);
  assert.equal(c.pendingCopy,0);
});

test('translation re-copy keeps the card open on failure and cannot close a new translation', () => {
  const pending = []; let closed = 0;
  const c = context({
    visible:true,text:large,copyPending:false,copyFailed:false,copySerial:0,
    services:{spotlight:{copyPlainText:(value,done)=>{pending.push([value,done]);return true;}}},
    close:()=>closed++
  }, 'shell/TranslationWindow.qml','copyAgain');
  c.copyAgain();c.copyAgain();
  assert.equal(pending.length,1);
  assert.equal(pending[0][0],large);
  pending[0][1]({ok:false});
  assert.equal(c.copyFailed,true);assert.equal(closed,0);
  c.copyAgain();
  c.copySerial++;c.copyPending=false; // onTranslationChanged
  pending[1][1]({ok:true});assert.equal(closed,0);
  c.copyAgain();pending[2][1]({ok:true});assert.equal(closed,1);
});

test('host injects the same clipboard writer into jobs and instant text without raw argv', () => {
  const services = read('services/Services.qml');
  for (const type of ['Jobs','InstantText']) {
    assert.match(services, new RegExp(type+' \\{\\s+writeText: function\\(text, done\\) \\{ return container.spotlight.copyPlainText'));
    assert.doesNotMatch(read('services/'+type+'.qml'), /['"]wl-copy['"]/);
  }
  assert.doesNotMatch(read('shell/TranslationWindow.qml'), /['"]wl-copy['"]/);
});
