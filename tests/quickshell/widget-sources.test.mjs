import test from 'node:test';
import assert from 'node:assert/strict';
import { candidatesFrom, layoutsFrom, parseLink, reasonText, shortCommit, validLink } from '../../quickshell/logic/widget-sources.mjs';

const manifest = { id: 'example.greeting', name: 'Greeting', version: '1.0.0', apiVersion: 1, entry: 'View.qml', allowedSlots: ['sidebar-left'] };

test('links are https only, and a page link names the branch and folder', () => {
  assert.equal(validLink('https://github.com/a/b'), true);
  assert.equal(validLink('git@github.com:a/b.git'), false);
  assert.equal(validLink('http://example.org/a'), false);
  assert.deepEqual(parseLink('https://github.com/a/widgets/tree/main/clock'), { url: 'https://github.com/a/widgets', ref: 'main', path: 'clock' });
  assert.deepEqual(parseLink('https://gitlab.com/a/w/-/tree/dev'), { url: 'https://gitlab.com/a/w', ref: 'dev', path: '' });
  assert.deepEqual(parseLink(' https://example.org/w.git/ '), { url: 'https://example.org/w.git', ref: '', path: '' });
});

test('candidates are checked with the registry rules before installing', () => {
  const reply = { ok: true, token: 'clone-abc123', widgets: [
    { path: 'greeting', manifest },
    { path: 'broken', manifest: { id: 'x', entry: '../escape.qml' } },
    { path: 'clock', manifest: Object.assign({}, manifest, { id: 'pentad.clock', name: 'Clock' }) },
  ] };
  const catalog = { 'pentad.clock': { builtin: true }, 'example.greeting': { builtin: false } };
  const found = candidatesFrom(reply, catalog);
  assert.deepEqual(found.map(item => [item.id, item.problem, item.installed]), [
    ['example.greeting', '', true], ['x', 'invalid-manifest', false], ['pentad.clock', 'builtin', false]]);
  assert.ok(found[1].errors.length > 0);
  assert.deepEqual(candidatesFrom(reply, catalog, 'clock').map(item => item.id), ['pentad.clock']);
  assert.deepEqual(candidatesFrom({ ok: false }, catalog), []);
});

test('shared layouts in a lookup are checked before the page offers them', () => {
  const reply = { ok: true, widgets: [], layouts: [
    { path: '', layout: { format: 'pentad-layout', version: 1, name: 'Desk', zones: { right: [{ moduleId: 'pentad.clock' }] } } },
    { path: 'old', layout: { format: 'pentad-layout', version: 9, name: 'Future' } },
    { path: 7, layout: {} },
  ] };
  const found = layoutsFrom(reply);
  assert.deepEqual(found.map(item => [item.path, item.name, item.ok]), [['', 'Desk', true], ['old', 'Future', false]]);
  assert.deepEqual(found[0].layout.zones.right, [{ moduleId: 'pentad.clock' }]);
  assert.equal(found[1].layout, null);
  assert.ok(found[1].errors.length > 0);
  assert.deepEqual(layoutsFrom({ ok: true, widgets: [] }), [], 'an older helper sends no layouts');
});

test('reasons have words and commits are shortened', () => {
  assert.match(reasonText('exists-local'), /by hand/);
  assert.equal(reasonText('anything'), 'Something went wrong.');
  assert.equal(shortCommit('0123456789abcdef'), '0123456');
});

test('folder page links use the actual branch and decoded repository path, not browser decorations', () => {
  for (const [page, url] of [
    ['https://github.com/a/w/tree/main/Desk%20clock/?plain=1#readme', 'https://github.com/a/w'],
    ['https://gitlab.com/group/sub/w/-/tree/main/Desk%20clock?ref_type=heads', 'https://gitlab.com/group/sub/w'],
    ['https://codeberg.org/a/w/src/branch/main/Desk%20clock', 'https://codeberg.org/a/w'],
  ]) assert.deepEqual(parseLink(page), { url, ref: 'main', path: 'Desk clock' });
  assert.deepEqual(parseLink('https://github.com/a/w/tree/release%2F1/clock'), { url: 'https://github.com/a/w', ref: 'release/1', path: 'clock' });
  assert.deepEqual(parseLink('https://example.org/widgets.git?view=shared'), { url: 'https://example.org/widgets.git?view=shared', ref: '', path: '' });
  assert.equal(validLink(parseLink('https://github.com/a/w/tree/main/Desk%2').url), false);
});

test('a folder link never offers a different widget with the same folder name', () => {
  const widgets = ['', 'clock', 'extra/clock'].map(path => ({ path, manifest }));
  const paths = path => candidatesFrom({ ok: true, widgets }, {}, path).map(item => item.path);
  assert.deepEqual(paths('clock'), ['clock']);
  assert.deepEqual(paths('extra/clock'), ['extra/clock']);
  widgets.splice(1, 1);
  assert.deepEqual(paths('clock'), []);
  widgets.push({ manifest }, { path: null, manifest });
  assert.deepEqual(paths('extra/clock'), ['extra/clock']);
  assert.deepEqual(paths(''), ['', 'extra/clock']);
  const [fresh] = candidatesFrom({ ok: true, widgets: [{ path: '', manifest: { ...manifest, id: 'constructor' } }] }, {});
  assert.equal(fresh.installed, false);
});

test('changing a link or expiring a lookup retires its selection until a fresh lookup', async () => {
  const { readFileSync } = await import('node:fs');
  const { default: vm } = await import('node:vm');
  const source = readFileSync(new URL('../../quickshell/features/settings/SettingsWidgetSources.qml', import.meta.url), 'utf8');
  const methods = [...source.matchAll(/^    function \w+\([^\n]*\) \{.*?^    \}/gms)].map(match => match[0]);
  const linkField = { text: 'https://github.com/a/w' };
  const attempts = [];
  const root = {
    busy: false, locked: false, catalog: {}, candidates: [], token: '', notice: '', problem: '',
    plugins: {
      inspectSource(url, _ref, done) { done({ ok: true, token: 'lookup', widgets: [{ path: '', manifest }] }); },
      installSource(token, path, replace, done) { attempts.push({ token, path, replace }); done({ ok: false, reason: 'expired' }); },
    },
  };
  const ctx = vm.createContext({ root, linkField, Sources: { candidatesFrom, layoutsFrom, parseLink, validLink } });
  vm.runInContext(methods.join('\n'), ctx, { timeout: 1000 });
  Object.assign(root, ctx);
  root.lookUp();
  const selected = root.candidates[0];
  assert.equal(root.token, 'lookup');
  linkField.text = 'incomplete';
  root.lookUp();
  assert.equal(root.candidates.length, 0);
  assert.equal(root.token, '');
  root.install(selected);
  assert.equal(attempts.length, 0);
  linkField.text = 'https://github.com/a/w';
  root.lookUp();
  root.install(root.candidates[0]);
  assert.equal(root.problem, 'expired');
  assert.equal(root.token, '');
  assert.equal(root.candidates.length, 0);
  root.install(selected);
  assert.equal(attempts.length, 1);
  root.lookUp();
  assert.equal(root.candidates.length, 1);
  assert.match(source, /onTextEdited: root\.clearLookup\(\)/);
  root.clearLookup();
  assert.equal(root.candidates.length, 0);
});
