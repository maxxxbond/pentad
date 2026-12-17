import assert from 'node:assert/strict';
import test from 'node:test';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
import { createDefaultProviders, packageSearchUrl } from '../../quickshell/logic/spotlight-providers.mjs';
import { LauncherSession } from '../../quickshell/logic/spotlight-dispatch.mjs';

const service = readFileSync(new URL('../../quickshell/services/Spotlight.qml', import.meta.url), 'utf8');

test('only plain package queries without a matching app offer an optional browser search', () => {
  const local = [{ category: 'file', title: 'private', preview: { path: '/private/data' } }];
  assert.equal(packageSearchUrl('  pdf editor  ', local), 'https://archlinux.org/packages/?q=pdf%20editor');
  assert.equal(packageSearchUrl('c++', []), 'https://archlinux.org/packages/?q=c%2B%2B');
  for (const category of ['app', 'window']) assert.equal(packageSearchUrl('firefox', [{ category }]), '');
  assert.equal(packageSearchUrl('firefox', [], { webSearch: false }), '');
  for (const query of ['cb password', ':fire', '> command', '= 2 + 3', '? web', '?test', '/etc/test', 'https://example.com', 'user@example.com', 'a;b', 'a&b', 'a\nb', 'a', 'a'.repeat(81)])
    assert.equal(packageSearchUrl(query, []), '');
});

test('finding a package requires explicit, fresh activation and never installs or remembers', () => {
  const session = new LauncherSession();
  session.open();
  const calls = [];
  const ctx = vm.createContext({ session, page: 'results', packageUrl: packageSearchUrl('pdf editor', []),
    request(payload, reply) { calls.push({ payload, reply }); },
    tr: key => key, actionPending: false, error: '', status: '', closed: 0,
    close() { ctx.closed++; }
  });
  vm.runInContext(service.match(/^    function findPackage\(.*?^    \}/ms)[0], ctx);
  assert.equal(ctx.findPackage('https://example.com/stale'), false);
  assert.equal(calls.length, 0);
  assert.equal(ctx.findPackage(ctx.packageUrl), true);
  assert.deepEqual(JSON.parse(JSON.stringify(calls[0].payload)),
    { operation: 'spawn', argv: ['xdg-open', 'https://archlinux.org/packages/?q=pdf%20editor'] });
  session.beginQuery();
  calls[0].reply({ ok: true });
  assert.equal(ctx.actionPending, false);
  assert.equal(ctx.closed, 0);
  ctx.findPackage(ctx.packageUrl);
  calls[1].reply({ ok: false });
  assert.ok(ctx.error);
  ctx.findPackage(ctx.packageUrl);
  calls[2].reply({ ok: true });
  assert.equal(ctx.closed, 1);
});

test('the localized primary web result keeps its original destination', async () => {
  const sources = createDefaultProviders({ webTitle: text => 'Шукати «' + text + '» в інтернеті' });
  const [web] = await sources.find(row => row.category === 'web').search('krita');
  assert.equal(web.title, 'Шукати «krita» в інтернеті');
  assert.equal(web.actions[0].data.url, 'https://duckduckgo.com/?q=krita');
});
