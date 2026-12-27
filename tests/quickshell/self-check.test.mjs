import test from 'node:test';
import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import * as Check from '../../quickshell/logic/self-check.mjs';
import { ACTIONS, defaults as hotkeyDefaults, effectiveKeys, plan, withKey, withSafeKey } from '../../quickshell/logic/hotkeys.mjs';
import { defaults, parseDocument } from '../../quickshell/logic/config.mjs';

const t = (source, args) => source.replace(/\{(\w+)\}/g, (_, name) => (args || {})[name]);
const reply = extra => Check.parseReply(Object.assign({ ok: true, missing: {}, canInstall: true, keyboard: {} }, extra));
const facts = (binds, doc = hotkeyDefaults, extra = {}) => Object.assign({ binds, actions: ACTIONS, keysError: '', reply: reply(), overrides: {},
  status: plan(ACTIONS, effectiveKeys(ACTIONS, doc, {}), binds, true).status }, extra);
// The config of another shell that is gone: Print runs a program that no longer exists.
const print = { modmask: 0, key: 'Print', dispatcher: 'exec', arg: 'othershell ipc call screenshot' };
const altTab = { modmask: 8, key: 'Tab', dispatcher: 'global', arg: 'pentad:window-next' };
const live = (layout, variant = '', options = '') => ({ kb_layout: JSON.stringify({ str: layout }), kb_variant: JSON.stringify({ str: variant }), kb_options: JSON.stringify({ str: options }) });

test('every feature names real hotkeys, doctor rows and icons', () => {
  const doctor = readFileSync(new URL('../../tools/pentad_doctor.py', import.meta.url), 'utf8');
  for (const item of Check.CAPABILITIES) {
    for (const id of item.actions.concat(item.switcher || [])) assert.ok(ACTIONS.some(action => action.id === id), id);
    for (const label of item.features) assert.ok(doctor.includes(`Feature("${label}"`), label);
    for (const part of item.notify) assert.ok(item.actions.includes(part) || item.features.includes(part), part);
    assert.ok(existsSync(new URL('../../quickshell/assets/icons/' + item.icon, import.meta.url)), item.icon);
  }
});

test('a computer where everything works has nothing to say', () => {
  assert.deepEqual(Check.findIssues(facts([altTab])), []);
  assert.deepEqual(Check.decide([], []), { notify: [], seen: [] });
});

test('Print Screen held by another shortcut opens a repair without taking the key', () => {
  const issues = Check.findIssues(facts([altTab, print]));
  assert.deepEqual(issues.map(issue => [issue.id, issue.capability, issue.notify]), [['key:screenshot-monitor', 'screenshots', true]]);
  const notice = Check.notice(issues, t);
  assert.equal(notice.title, 'Screenshot shortcut in use');
  assert.equal(notice.body, 'Print is taken by “exec othershell ipc call screenshot”.');
  assert.deepEqual(notice.actions, [{id:'fix',label:'Resolve shortcut'}]);
  const blocked = withSafeKey(hotkeyDefaults, issues[0].action, issues[0].combo);
  assert.equal(Check.findIssues(facts([altTab, print], blocked))[0].id, issues[0].id);
  const repaired = withSafeKey(hotkeyDefaults, issues[0].action, 'Super+U');
  assert.deepEqual(Check.findIssues(facts([altTab, print], repaired)), []);
});

test('a Lua bind without a description is not named by its dispatcher', () => {
  const issues = Check.findIssues(facts([altTab, { modmask: 0, key: 'Print', dispatcher: 'HL.Dispatcher(exec_cmd)', arg: '12' }]));
  assert.equal(Check.detail(issues[0], t), 'Print is taken by another shortcut.');
});

test('keys that call a shell that does not run are told once, with the file', () => {
  const dead = reply({ deadShell: { name: 'Othershell', path: '~/.config/hypr/binds.lua' } });
  const issues = Check.findIssues(facts([altTab], hotkeyDefaults, { reply: dead }));
  assert.deepEqual(issues.map(issue => [issue.id, issue.capability, issue.notify]), [['shell', '', true]]);
  assert.equal(Check.title(issues[0], t), 'Some keys still call Othershell');
  assert.equal(Check.detail(issues[0], t), 'Othershell is not running, so its shortcuts in ~/.config/hypr/binds.lua do nothing.');
  assert.deepEqual(Check.notice(issues, t).actions.map(action => action.label), ['Check again', 'Show']);
  assert.ok(Check.validSeen(Check.decide(issues, []).seen));
  for (const bad of [undefined, null, 'Othershell', { name: '' , path: '/x' }, { name: 'Othershell' }])
    assert.equal(reply({ deadShell: bad }).deadShell, null);
});

test('a key the person turned off is their choice', () => {
  assert.deepEqual(Check.findIssues(facts([altTab, print], withKey(hotkeyDefaults, 'screenshot-monitor', ''))), []);
});

test('a key nobody misses at once stays in the list only', () => {
  const issues = Check.findIssues(facts([altTab, { modmask: 64, key: 'T', dispatcher: 'exec', arg: 'kitty' }]));
  assert.deepEqual(issues.map(issue => [issue.id, issue.notify]), [['key:tools', false]]);
  assert.deepEqual(Check.decide(issues, []).notify, []);
});

test('a window switcher that Hyprland does not know shows in the list', () => {
  assert.deepEqual(Check.findIssues(facts([print])).filter(issue => issue.kind === 'switcher').map(issue => issue.notify), [false]);
});

test('missing programs become one issue per feature, with the packages to install', () => {
  const missing = { Screenshots: [{ name: 'grim', packages: ['grim'] }], 'Text recognition': [{ name: 'tesseract', packages: ['tesseract', 'tesseract-data-eng'] }],
    Bluetooth: [{ name: 'bluetoothctl', packages: ['bluez-utils'] }] };
  const issues = Check.findIssues(facts([altTab], hotkeyDefaults, { reply: reply({ missing }) }));
  assert.deepEqual(issues.map(issue => [issue.id, issue.notify, issue.packages]), [
    ['programs:screenshots', true, ['grim']], ['programs:screen-text', false, ['tesseract', 'tesseract-data-eng']], ['programs:connections', false, []]]);
  assert.deepEqual(Check.allPackages(issues), ['grim', 'tesseract', 'tesseract-data-eng']);
  assert.deepEqual(Check.fixes(issues[2], t), []);
  const byHand = Check.findIssues(facts([altTab], hotkeyDefaults, { reply: reply({ missing, canInstall: false }) }));
  assert.deepEqual(Check.fixes(byHand[0], t), [], 'no Install button without pacman');
});

test('the installer never gets more packages than it takes', () => {
  assert.equal(Check.allPackages([{ packages: Array.from({ length: 30 }, (_, index) => 'p' + index) }]).length, Check.MAX_PACKAGES);
});

test('a helper that did not answer raises no alarm', () => {
  assert.equal(Check.parseReply({ ok: false, reason: 'timeout' }), null);
  assert.equal(Check.parseReply(null), null);
  assert.deepEqual(Check.findIssues(facts([altTab], hotkeyDefaults, { reply: null })), []);
  assert.deepEqual(Check.findIssues(facts([], hotkeyDefaults, { status: null })), [], 'nor do keys Pentad does not manage');
});

test('a layout that differs from Settings is told with both ways out', () => {
  const overrides = { kb_layout: 'us,ua', kb_variant: ',' };
  const same = facts([altTab], hotkeyDefaults, { reply: reply({ keyboard: live('us,ua') }), overrides });
  assert.deepEqual(Check.findIssues(same), []);
  const issues = Check.findIssues(facts([altTab], hotkeyDefaults, { reply: reply({ keyboard: live('de,ua', 'qwerty,') }), overrides }));
  assert.equal(issues[0].id, 'layout');
  const notice = Check.notice(issues, t);
  assert.equal(notice.body, 'The keyboard uses de (qwerty), ua, Settings has us, ua.');
  assert.deepEqual(notice.actions.map(action => action.id), ['fix', 'keep']);
  assert.deepEqual(issues[0].values, { kb_layout: 'de,ua', kb_variant: 'qwerty,', kb_options: '' });
});

test('a layout set only in the Hyprland config is not compared', () => {
  assert.deepEqual(Check.findIssues(facts([altTab], hotkeyDefaults, { reply: reply({ keyboard: live('de') }), overrides: { repeat_rate: 40 } })), []);
});

test('each problem is told once, and again only after it was gone', () => {
  const issues = Check.findIssues(facts([altTab, print]));
  const first = Check.decide(issues, []);
  assert.equal(first.notify.length, 1);
  assert.deepEqual(Check.decide(issues, first.seen), { notify: [], seen: ['key:screenshot-monitor'] });
  const gone = Check.decide([], first.seen);
  assert.deepEqual(gone.seen, []);
  assert.equal(Check.decide(issues, gone.seen).notify.length, 1);
});

test('a folder Pentad cannot save to is told with its cause', () => {
  const folders = { clips: { reason: 'readonly', path: '/home/user/Pictures' } };
  const asked = replayOn => Check.findIssues(facts([altTab], hotkeyDefaults, { reply: reply({ folders }), replayOn }));
  const issues = asked(true);
  assert.deepEqual(issues.map(issue => [issue.id, issue.capability, issue.notify]), [['folder:clips', 'game-clips', true]]);
  assert.deepEqual(asked(false).map(issue => issue.notify), [false], 'without instant replay nothing is lost yet');
  const notice = Check.notice(issues, t);
  assert.equal(notice.title, 'Game clips: nowhere to save');
  assert.equal(notice.body, 'Pentad cannot write to /home/user/Pictures.');
  assert.deepEqual(notice.actions.map(action => action.label), ['Check again', 'Show']);
  assert.deepEqual(Check.allPackages(issues), []);
});

test('two features that save to one broken folder read as one line', () => {
  const place = { reason: 'readonly', path: '/home/user/Pictures' };
  const issues = Check.findIssues(facts([altTab], hotkeyDefaults, { reply: reply({ folders: { screenshots: place, recordings: place, other: { reason: 'x' } } }) }));
  assert.equal(issues.length, 2);
  assert.equal(Check.notice(issues, t).body, 'Pentad cannot write to /home/user/Pictures.');
});

test('several problems make one notification that opens the list', () => {
  const issues = Check.findIssues(facts([altTab, print, { modmask: 64, key: 'V', dispatcher: 'exec', arg: 'other' }]));
  const notice = Check.notice(issues, t);
  assert.equal(notice.body.split('\n').length, 2);
  assert.deepEqual(notice.actions.map(action => action.id), ['show']);
});

test('the list shows a key only where it works', () => {
  const now = facts([altTab, print]);
  const rows = Check.rows(Check.findIssues(now), now.status);
  assert.equal(rows.find(row => row.id === 'clipboard').combo, 'Super+V');
  const shots = rows.find(row => row.id === 'screenshots');
  assert.deepEqual([shots.combo, shots.issue.id], ['', 'key:screenshot-monitor']);
});

test('the interface document keeps what was told', () => {
  const doc = Object.assign({}, defaults.interface, { setupSeen: ['key:screenshot-monitor', 'programs:screen-text'] });
  assert.deepEqual(parseDocument('interface', JSON.stringify(doc)).value.setupSeen, doc.setupSeen);
  assert.equal(parseDocument('interface', JSON.stringify({ setupSeen: ['Bad id'] })).ok, false);
  assert.equal(parseDocument('interface', JSON.stringify({ setupNotices: 'no' })).ok, false);
  assert.equal(parseDocument('interface', '{}').value.setupNotices, true, 'an older document gets the default');
});

 test('real one-word shortcut descriptions are shown, opaque Lua names stay generic', () => {
  const key={modmask:65,key:'S',dispatcher:'HL.Dispatcher(exec_cmd)',arg:'42',description:'Flameshot'};
  const issue=Check.findIssues(facts([altTab,key]))[0];
  assert.equal(issue.action,'screenshot-edit');assert.equal(issue.holder,'Flameshot');
  assert.equal(Check.notice([issue],t).body,'Super+Shift+S is taken by “Flameshot”.');
});
