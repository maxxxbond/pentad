import test from 'node:test';
import assert from 'node:assert/strict';
import { rowsFor, displayCatalog, sameOffer, contextFor, confirmGamepadChoice, compileActionFilter, filterActionRows, actionFilterSelection, actionFilterLimit } from '../../quickshell/logic/spotlight-contributions.mjs';
import { searchFileEntries, searchIndexedApps } from '../../quickshell/logic/spotlight-providers.mjs';

const revision = 'a'.repeat(64);
const app = searchIndexedApps('notes', [{ id: 'org.example.Notes.desktop', name: 'Notes', exec: 'must-not-leak', comment: 'private' }])[0];
const file = searchFileEntries('plan', [{ path: '/home/example/plan.txt', name: 'plan.txt', folder: '/home/example' }])[0];
const action = (ownerId = 'example.helper', props = {}) => ({ ownerId, actionId: 'describe', title: 'Inspect',
  icon: 'info', revision, fields: [], ...props });
function fixture(list, over = {}) {
  const calls = [];
  const registry = { actionsFor(...args) { calls.push(args); return list; }, invokeAction() { assert.fail('listing must not invoke'); } };
  return { calls, opts: { active: true, profileEnabled: true, profileRevision: 'route-1', token: { session: 2, revision: 7 },
    text: s => s, registry, ...over } };
}

test('the route picker is one native contribution; owner order and shortcuts cannot be hijacked', () => {
  const { calls, opts } = fixture([action('widget.z'), action('example.a', { shortcut: 'Enter', priority: -100, glyph: 'file:///bad' })]);
  const rows = rowsFor(app, opts);
  assert.deepEqual(calls, [['spotlight.result', 'app']]);
  assert.deepEqual(rows.map(x => x.id), ['launch-profiles','extension:example.a/describe','extension:widget.z/describe']);
  assert.deepEqual(rows.map(x => x.shortcut), ['Ctrl+Shift+Enter','','']);
  assert.equal(rows[1].glyph, 'extension-symbolic.svg');
  assert.equal(rowsFor(app, { ...opts, registry: null }).length, 1);
  assert.deepEqual(rowsFor(app, { ...opts, profileEnabled: false }).map(x => x.id), rows.slice(1).map(x => x.id));
  assert.deepEqual(rowsFor(app, { ...opts, active: false }), []);
  assert.equal(calls.length, 2);
});

test('one invocation may export only the declared selected value or the kind, never the full result', () => {
  for (const [result, kind, key, value] of [[app,'app','desktopId',app.actions[0].data.desktopId],[file,'file','path',file.preview.path]]) {
    const { opts, calls } = fixture([action('widget.empty'), action('example.details', { fields: [key] })]);
    const rows = rowsFor(result, opts).filter(x => x.ownerId);
    assert.deepEqual(calls, [['spotlight.result', kind]]);
    assert.deepEqual(contextFor(rows[0], result), { kind, [key]: value });
    assert.deepEqual(contextFor(rows[1], result), { kind });
    assert.equal(contextFor(rows[0], kind === 'file' ? app : file), null);
  }
  assert.equal(contextFor({ fields: [], id:'launch-profiles' }, app), null);
});

test('unsupported categories, forged paths and desktop targets cannot discover or invoke extensions', () => {
  const { opts, calls } = fixture([action()]);
  for (const result of [null, { ...file, category:'clipboard' }, { ...app, category:'source' },
    { ...app, id:'app-other.desktop' }, { ...app, actions:[{id:'exec',data:{desktopId:'org.example.Notes.desktop'}}] },
    { ...file, preview:{...file.preview, path:'/etc/other'} }, { ...file, preview:{...file.preview, kind:'folder'} },
    { ...file, actions:[{id:'open-file',data:{path:'//remote'}}] }]) {
    assert.deepEqual(rowsFor(result, opts), []);
    assert.equal(contextFor({ ownerId:'example.helper',fields:[] }, result), null);
  }
  assert.deepEqual(calls, []);
});

test('bad metadata or ambiguous owner actions cannot be rendered or silently picked', () => {
  const { opts } = fixture([action('duplicate'), action('duplicate'), action('bad name'), action('example.bad', { title:'fake\u202elabel' }),
    action('example.bad', { fields:['path'] }), action('example.bad', { fields:['desktopId','exec'] }),
    action('example.bad', { revision:'wrong' }), action('example.good', { icon:'https://remote/x' })]);
  const rows = rowsFor(app, opts);
  assert.deepEqual(rows.map(x => x.id), ['launch-profiles','extension:example.good/describe']);
  assert.equal(rows[1].glyph, 'extension-symbolic.svg');
});

test('offers are bound to owner, manifest, surface result, permitted fields and session revision', () => {
  const { opts } = fixture([action()]);
  const old = rowsFor(app, opts)[1];
  assert.ok(sameOffer(old, rowsFor(app, opts)[1]));
  for (const change of [{ revision:'b'.repeat(64) }, { stamp:'different row' }, { ownerId:'another' },
    { fields:['desktopId'] }, { id:'launch-profiles' }, { glyph:'tools/tag-symbolic.svg' }, { label:'new' }])
    assert.equal(sameOffer(old, { ...old, ...change }), false);
  assert.equal(sameOffer(old, rowsFor(app, { ...opts, token:{session:3,revision:7} })[1]), false);
  assert.equal(sameOffer(old, rowsFor(app, { ...opts, token:{session:2,revision:8} })[1]), false);
  assert.equal(sameOffer(rowsFor(app, opts)[0], rowsFor(app, { ...opts, profileRevision:'new' })[0]), false);
});

test('controller confirm honours the active action/picker and does not launch a fallback app', () => {
  const calls = [];
  const host = { visible:true, page:'actions', actionIndex:0, actions:[{id:'extension:example/note'}], launchRows:[{id:'vpn'}],
    chooseMenuAction: row=>calls.push(row.id), chooseLaunchProfile: id=>calls.push(id), launchProfileSettings: ()=>calls.push('settings'),
    activate: ()=>calls.push('ordinary') };
  confirmGamepadChoice(host);
  host.page='launch-profiles';host.launchProfilesLoading=true;confirmGamepadChoice(host);
  host.launchProfilesLoading=false;confirmGamepadChoice(host);
  host.actionIndex=1;confirmGamepadChoice(host);
  host.page='results';confirmGamepadChoice(host);
  host.pending=true;confirmGamepadChoice(host);
  assert.deepEqual(calls,['extension:example/note','vpn','settings','ordinary']);
});

test('display catalogs contain only metadata and stamp each current result independently', () => {
  const longPath = '/' + 'x'.repeat(4100);
  const longFile = {category:'file', id:'file-' + longPath,
    preview:{type:'file',path:longPath}, actions:[{id:'open-file',data:{path:longPath}}]};
  const { opts, calls } = fixture([action('example.dup'), action('example.dup',{fields:['path']}),
    action('example.context',{fields:['path']}), action('example.category',{ownerName:'<invalid>'}),
    action('example.invalid',{revision:'bad'}), action('example.unsafe',{fields:['query']})]);
  const catalog = displayCatalog(opts.registry, 'file');
  const categoryOnly = displayCatalog(opts.registry, 'file',true);
  assert.deepEqual(calls, [['spotlight.result','file'],['spotlight.result','file']]);
  assert.ok(catalog.every(row => !('stamp' in row) && !('path' in row)));
  const cached = {...opts,catalogFor:(_kind,omit)=>omit?categoryOnly:catalog};
  for (const result of [file,longFile]) {
    const direct = rowsFor(result, opts);
    const display = rowsFor(result, cached);
    assert.deepEqual(display,direct);
    assert.ok(display.every(row=>row.stamp.includes(result.id)));
  }
  assert.deepEqual(rowsFor(longFile,cached).map(row=>row.id),['extension:example.category/describe','extension:example.dup/describe']);
  assert.deepEqual(rowsFor(file,cached).map(row=>row.id),['extension:example.category/describe','extension:example.context/describe']);
  assert.equal(calls.length,4);
  const display=rowsFor(file,cached);
  display[1].fields.push('query');
  assert.deepEqual(rowsFor(file,cached)[1].fields,['path']);
  assert.equal(sameOffer(rowsFor(file,cached)[0], rowsFor(file,{...cached,registryEpoch:8})[0]),false);
  assert.deepEqual(rowsFor(file,{...cached,active:false}),[]);
});

test('a stale display catalog never stands in for a fresh listing', () => {
  const {opts} = fixture([action('example.old')]);
  const catalog=displayCatalog(opts.registry,'app');
  const current=fixture([action('example.new')]).opts.registry;
  const stale=rowsFor(app,{...opts,catalogFor:()=>catalog,registry:current})[1];
  assert.equal(stale.id,'extension:example.old/describe');
  assert.equal(rowsFor(app,{...opts,registry:current}).some(row=>sameOffer(row,stale)),false);
});

test('action filter matches only visible labels, owner IDs and shortcuts without reordering or dispatch', () => {
  const rows=[
    {id:'primary', label:'Open',shortcut:'Enter'},
    {id:'extension:example.photos/annotate',label:'Annotate photo',ownerId:'example.photos',ownerName:'Hidden',shortcut:'',fields:['path'],stamp:'private path'},
    {id:'extension:example.photos/export',label:'Export photo',ownerId:'example.photos',shortcut:''},
    {id:'extension:example.other/export',label:'Export photo',ownerId:'example.other',shortcut:''},
    {id:'pin',label:'Pin',shortcut:'Ctrl+Shift+P'},
    {id:'accent',label:'Ｆｕｌｌｗｉｄｔｈ Café',shortcut:''}
  ];
  const index=compileActionFilter(rows);
  assert.deepEqual(filterActionRows(index,'photo example.photos'),rows.slice(1,3));
  assert.deepEqual(filterActionRows(index,'export photo'),rows.slice(2,4));
  assert.deepEqual(filterActionRows(index,'ctrl+shift+p'),[rows[4]]);
  assert.deepEqual(filterActionRows(index,'fullwidth café'),[rows[5]]);
  assert.deepEqual(filterActionRows(index,'private'),[]);
  assert.deepEqual(filterActionRows(index,'hidden'),[]);
  assert.deepEqual(filterActionRows(index,'  '),rows);
  assert.equal(filterActionRows(index,' '.repeat(actionFilterLimit)+'private').length,rows.length);
  assert.equal(actionFilterSelection(filterActionRows(index,'photo'),rows[2].id),1);
  assert.equal(actionFilterSelection(filterActionRows(index,'photo'),rows[0].id),0);
  assert.equal(actionFilterSelection([],rows[0].id),-1);
  assert.equal(filterActionRows(index,'annotate')[0],rows[1]);
});

test('path disclosures retain the exact 4096-byte budget, including Unicode and percent escapes', () => {
  const {opts} = fixture([action('example.category'), action('example.file', {fields:['path']}), action('example.file2', {fields:['path']})]);
  for (const [path,allowed] of [
    ['/normal/a b%#.txt', true], ['/'+'日'.repeat(800)+'a'.repeat(500), true],
    ['/'+'a'.repeat(4095), true], ['/'+'a'.repeat(4096), false],
    ['/'+'é'.repeat(1000)+'a'.repeat(2095), true],
    ['/'+'é'.repeat(1000)+'a'.repeat(2096), false],
    ['/'+'😀'.repeat(300)+'a'.repeat(2895), true],
    ['/'+'😀'.repeat(300)+'a'.repeat(2896), false],
  ]) {
    const file = {category:'file', id:'file-'+path, preview:{type:'file',path}, actions:[{id:'open-file',data:{path}}]};
    const rows = rowsFor(file,opts);
    assert.deepEqual(rows.map(row=>row.ownerId), allowed ? ['example.category','example.file','example.file2'] : ['example.category']);
    assert.equal(rows[0].fields.length,0);
  }
  for(const path of ['/bad\ud800','/bad\udc00','/bad\u0000','//remote','/../bad']) {
    const file={category:'file',id:'file-'+path,preview:{type:'file',path},actions:[{id:'open-file',data:{path}}]};
    assert.deepEqual(rowsFor(file,opts),[]);
  }
});
