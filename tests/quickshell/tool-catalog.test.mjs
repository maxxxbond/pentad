import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import vm from 'node:vm';
import { catalogRows, classifyText, cleanText, compatibleTools, convertAll, convertUnit, formatJson, jsonReadout, parseAmount, mergeDraft, mergeTextInput, mimeMatches, orderedCategories, parseUriList, pinnedTools, qrModules, searchTools, toolEntries, utf8Length } from '../../quickshell/logic/tool-catalog.mjs';

const tool = (id, name, category) => ({ manifest: { id, name, tool: { category } } });

test('resting catalog reads as ordered sections while filtered results stay flat', () => {
  const entries = [tool('a', 'Zed', 'AI'), tool('b', 'Beta', 'Text'), tool('c', 'Alpha', 'Text'), tool('d', 'Pdf', 'Documents'), tool('e', 'Odd', 'Mystery')];
  assert.deepEqual(catalogRows(entries, { sectioned: true }).map(row => row.manifest.id + ':' + row.section),
    ['d:Documents', 'c:Text', 'b:Text', 'a:AI', 'e:Mystery']);
  assert.deepEqual(catalogRows(entries).map(row => row.section), ['', '', '', '', '']);
  assert.equal(catalogRows(entries)[0].entry, entries[0]);
});

test('filter chips list categories in the order of the sections, without repeats', () => {
  assert.deepEqual(orderedCategories(['AI', 'Text', 'Mystery', 'Documents', 'Text', 'Convert', 'Aardvark']),
    ['Documents', 'Convert', 'Text', 'AI', 'Aardvark', 'Mystery']);
});

test('pins favorites, then recent tools, then suggestions without repeats', () => {
  const entries = ['pentad.pdf', 'pentad.images', 'pentad.media', 'pentad.translate', 'x', 'y'].map(id => tool(id, id, 'Files'));
  assert.deepEqual(pinnedTools(entries).map(entry => entry.manifest.id), ['pentad.pdf', 'pentad.images', 'pentad.media', 'pentad.translate']);
  assert.deepEqual(pinnedTools(entries, ['y'], ['x', 'y', 'pentad.media']).map(entry => entry.manifest.id), ['y', 'x', 'pentad.media', 'pentad.pdf']);
  assert.deepEqual(pinnedTools(entries.slice(4), ['missing']).map(entry => entry.manifest.id), []);
});

test('classifies JSON, URL, color, and plain text while retaining the source value', () => {
  for (const [value, kind] of [[' {"a":1} ', 'json'], ['https://example.test/a', 'url'], ['#12abef', 'color'], ['hello', 'text']]) {
    assert.equal(classifyText(value).kind, kind);
    assert.equal(classifyText(value).value, value);
    assert.ok(classifyText(value).compatibleTypes.includes('text/plain'));
  }
});

test('keeps local file URIs separate from remote URLs and rejects unsupported schemes', () => {
  const local = parseUriList('# comment\nfile:///tmp/a%20b.txt\n');
  assert.equal(local.ok, true);
  assert.equal(local.items[0].kind, 'file');
  assert.equal(parseUriList('https://example.test').items[0].kind, 'url');
  assert.equal(parseUriList('sftp://example.test').reason, 'unsupported-uri');
});

test('matches wildcard MIME types and filters mixed payloads, item counts, and bytes', () => {
  const tool = { manifest: { id: 'x', name: 'Text', tool: { accepts: ['text/*'], multiple: true, maxItems: 2, maxBytes: 8 } } };
  assert.equal(mimeMatches(['image/*'], 'image/png'), true);
  assert.equal(compatibleTools([tool], [{ mimeType: 'text/plain', value: 'ok' }, { mimeType: 'text/uri-list', value: 'url' }]).length, 1);
  assert.equal(compatibleTools([tool], [{ mimeType: 'text/plain', value: 'ok' }, { mimeType: 'image/png', value: 'x' }]).length, 0);
  assert.equal(compatibleTools([tool], [{ mimeType: 'text/plain', value: 'too long!' }]).length, 0);
  const files = { manifest: { id: 'f', name: 'Files', tool: { accepts: ['video/*'], multiple: false, maxItems: 1, maxBytes: 64 } } };
  assert.equal(compatibleTools([files], [{ kind: 'file', mimeType: 'video/mp4', uri: 'file:///a.mp4', sizeBytes: 5e9 }]).length, 1);
  assert.equal(compatibleTools([files], [{ kind: 'file', mimeType: 'video/mp4', uri: 'file:///' + 'a'.repeat(80) }]).length, 0);
});

test('measures one selection once without scanning it for entries that reject its item count', () => {
  const textTool = (id, maxBytes, maxItems = 1) => ({
    manifest: { id, tool: { maxBytes, maxItems, accepts: ['text/*'] } },
  });
  let reads = 0;
  const item = { mimeType: 'text/plain', get value() { reads++; return 'ї😀'; } };
  assert.deepEqual(compatibleTools([textTool('reject-count', 6, 0)], item), []);
  assert.equal(reads, 0);
  const six = textTool('six', 6);
  const eight = textTool('eight', 8);
  assert.deepEqual(compatibleTools([textTool('five', 5), six, eight], item), [six, eight]);
  assert.equal(reads, 1);
});

test('requires explicit replace or append for existing drafts', () => {
  assert.deepEqual(mergeDraft('', 'next'), { ok: true, value: 'next' });
  assert.equal(mergeDraft('old', 'new').ok, false);
  assert.deepEqual(mergeDraft('old', 'new', 'append'), { ok: true, value: 'oldnew' });
  assert.deepEqual(mergeDraft('old', 'new', 'replace'), { ok: true, value: 'new' });
});

test('runs deterministic local text and unit conversions with clear invalid input errors', () => {
  assert.equal(cleanText(' a  \r\nb\t\n\n'), ' a\nb');
  assert.deepEqual(formatJson('{"x":1}'), { ok: true, value: '{\n  "x": 1\n}', mimeType: 'application/json' });
  assert.equal(formatJson('{').ok, false);
  assert.equal(convertUnit('1', 'km', 'm').value, 1000);
  assert.equal(convertUnit('0', 'C', 'F', 'temperature').value, 32);
  assert.equal(convertUnit('nope', 'km', 'm').ok, false);
  assert.equal(convertUnit(' ', 'km', 'm').ok, false);
  assert.equal(convertUnit('1e308', 'km', 'mm').ok, false);
  assert.equal(utf8Length('a😀'), 5);
});

test('text ingress validates before merging and counts the complete UTF-8 draft', () => {
  const items = [{ value: 'ї😀' }];
  assert.deepEqual(mergeTextInput('', items, '', 6), { ok: true, value: 'ї😀' });
  assert.equal(mergeTextInput('', items, '', 5).reason, 'too-large');
  assert.equal(mergeTextInput('a', items, 'append', 6).reason, 'too-large');
  assert.deepEqual(mergeTextInput('a', items, 'replace', 6), { ok: true, value: 'ї😀' });
  assert.equal(mergeTextInput('a', items, '', 20).reason, 'choose-replace-or-append');
  assert.deepEqual(mergeTextInput('a', [{ value: 'b' }, { value: 'c' }], 'append', 5, '\n'), { ok: true, value: 'a\nb\nc' });
  assert.equal(mergeTextInput('a', [{ value: 'b' }], 'append', 2, '\n').reason, 'too-large');
  for (const bad of [null, [], [null], [undefined], [{}], [{ value: 5 }]])
    assert.equal(mergeTextInput('saved', bad, 'replace', 20).reason, 'invalid-input');
  assert.equal(mergeTextInput('saved', items, 'unknown', 20).reason, 'invalid-input');
  assert.equal(mergeTextInput('', items, '', Infinity).reason, 'invalid-input');
});

test('all text-tool adapters preserve drafts on rejection and retain their append behavior', async () => {
  for (const name of ['codec', 'json', 'text-case', 'text-cleaner', 'yaml', 'translate']) {
    const qml = await readFile(new URL(`../../quickshell/widgets/${name}/View.qml`, import.meta.url), 'utf8');
    const method = /^    function acceptInput\([^\n]*\) \{.*?^    \}/ms.exec(qml)[0];
    const source = { text: 'saved' };
    const root = { message: '', services: { text: source => source } };
    const context = vm.createContext({ source, root, Tools: { mergeTextInput } });
    vm.runInContext(method, context, { timeout: 1000 });
    for (const [items, choice] of [[[], 'replace'], [[null], 'replace'], [[{ value: 'new' }], 'invalid'], [[{ value: 'new' }], '']]) {
      assert.equal(context.acceptInput(items, choice), false, name);
      assert.equal(source.text, 'saved', name);
    }
    const manifest = JSON.parse(await readFile(new URL(`../../quickshell/widgets/${name}/manifest.json`, import.meta.url)));
    const limit = manifest.tool.maxBytes;
    assert.equal(context.acceptInput([{ value: 'a'.repeat(limit) }], 'append'), false, name);
    assert.equal(source.text, 'saved', name);
    assert.ok(root.message, name);
    assert.equal(context.acceptInput([{ value: 'next' }], 'append'), true, name);
    assert.equal(source.text, name === 'translate' ? 'saved\nnext' : 'savednext', name);
    assert.equal(root.message, '', name);
    assert.equal(context.acceptInput([{ value: 'a'.repeat(limit) }], 'replace'), true, name);
    assert.equal(source.text.length, limit, name);
  }
});

test('searches catalog names/keywords and sorts favorites then recent tools', () => {
  const entries = ['a', 'b', 'c'].map(id => ({ manifest: { id, name: id.toUpperCase(), tool: { category: 'Text', keywords: [id] } } }));
  assert.deepEqual(searchTools(entries, 'b').map(entry => entry.manifest.id), ['b']);
  assert.deepEqual(searchTools(entries, '', { favorites: ['c'], recent: ['b', 'a'] }).map(entry => entry.manifest.id), ['c', 'b', 'a']);
});

test('only exposes tool modules installable in the sidebar slot', () => {
  const catalog = {
    available: { manifest: { id: 'available', name: 'Available', allowedSlots: ['sidebar-left'], tool: {} } },
    unavailable: { manifest: { id: 'unavailable', name: 'Unavailable', allowedSlots: ['system'], tool: {} } },
  };
  assert.deepEqual(toolEntries(catalog).map(entry => entry.manifest.id), ['available']);
});

test('catalog search ranks name matches ahead of favorites and matches words across fields', () => {
  const entries = [
    { manifest: { id: 'chat', name: 'Chat', tool: { category: 'AI', keywords: ['json', 'format'] } } },
    { manifest: { id: 'json', name: 'JSON formatter', tool: { category: 'Data', keywords: ['validate'] } } },
    { manifest: { id: 'exact', name: 'JSON', tool: { category: 'Data', keywords: [] } } },
  ];
  const ids = (query, options) => searchTools(entries, query, options).map(entry => entry.manifest.id);
  assert.deepEqual(ids('json', { favorites: ['chat'] }), ['exact', 'json', 'chat']);
  assert.deepEqual(ids(' DATA validate '), ['json']);
  assert.deepEqual(ids('json', { favorites: ['chat'], view: 'favorites', category: 'Data' }), []);
  assert.deepEqual(ids('', { favorites: ['chat'], recent: ['json', 'chat'], view: 'recent' }), ['json', 'chat']);
  assert.deepEqual(ids('', { category: 'Data' }), ['exact', 'json']);
});

test('unit readout shows the amount in every other unit and reads a typed unit', () => {
  assert.deepEqual(parseAmount('42 km'), { ok: true, number: 42, unit: 'km', category: 'length' });
  assert.deepEqual(parseAmount('-3.5°F'), { ok: true, number: -3.5, unit: 'F', category: 'temperature' });
  assert.deepEqual(parseAmount('12'), { ok: true, number: 12, unit: '', category: '' });
  assert.equal(parseAmount('12 parsecs').ok, false);
  assert.equal(parseAmount('nope').ok, false);
  const typed = convertAll('42 km', 'kg', 'mass');
  assert.equal(typed.category, 'length');
  assert.equal(typed.from, 'km');
  assert.deepEqual(typed.value.map(row => row.id), ['m', 'cm', 'mm', 'mi', 'ft']);
  assert.equal(typed.value.find(row => row.id === 'mi').value, '26.097590074 mi');
  const plain = convertAll('100', 'C', 'temperature');
  assert.deepEqual(plain.value.map(row => row.value), ['212 °F', '373.15 K']);
  assert.equal(convertAll('1e308', 'km', 'length').ok, false);
});

test('JSON readout names the shape and gives formatted and minified text', () => {
  assert.deepEqual(jsonReadout('{"a":1,"b":[true,null]}').value, {
    summary: 'Valid, object with 2 keys',
    formatted: '{\n  "a": 1,\n  "b": [\n    true,\n    null\n  ]\n}',
    minified: '{"a":1,"b":[true,null]}',
  });
  assert.equal(jsonReadout('[1]').value.summary, 'Valid, array of 1 item');
  assert.equal(jsonReadout('"x"').value.summary, 'Valid, string');
  assert.equal(jsonReadout('{').ok, false);
});

test('qrModules reads the code size from qrencode SVG without the quiet zone', () => {
  const svg = '<svg width="3.92cm" height="3.92cm" viewBox="0 0 37 37"><g id="Pattern" transform="translate(4,4)"></g></svg>';
  assert.equal(qrModules(svg), 29);
  assert.equal(qrModules('<svg viewBox="0 0 21 21"></svg>'), 21);
  assert.equal(qrModules('<svg viewBox="0 0 30 20"></svg>'), 0);
  assert.equal(qrModules(''), 0);
  assert.equal(qrModules(null), 0);
});

test('QR palettes preserve opaque dark-on-light colors and valid shape choices', async () => {
  const {qrStyles,qrPalette,qrShapes,qrPreviewResult}=await import('../../quickshell/logic/tool-catalog.mjs');
  for(const style of qrStyles.filter(x=>x.id!=='custom')) assert.ok(qrPalette(style.id));
  assert.deepEqual(qrShapes.map(x=>x.id), ['square','rounded','dots']);
  assert.equal(qrPalette('custom','#FFFFFF','#000000'),null);
  assert.equal(qrPalette('custom','#222222','#333333'),null);
  assert.equal(qrPalette('custom','#00000000','#FFFFFF'),null);
  assert.equal(qrPalette('custom','--help','#FFFFFF'),null);
  const matrix=Array.from({length:21},()=> '1'.repeat(21));
  const svg='<svg viewBox="0 0 29 29"><g transform="translate(4,4)" /></svg>';
  assert.deepEqual(qrPreviewResult(JSON.stringify({ok:true,matrix,svg})),{ok:true,matrix,svg,frame:'none',eye:'square',gradient:false,gradientEnd:'',eyeOuter:'',eyeCenter:''});
  for(const bad of [{ok:true,matrix:[],svg},{ok:true,matrix,svg:'<svg />'},{ok:true,matrix:[...matrix.slice(1),'x'.repeat(21)],svg}]) assert.equal(qrPreviewResult(JSON.stringify(bad)),null);
  assert.equal(qrPreviewResult('x'.repeat(1500001)),null);
});

test('QR frames retain the module count and bound standard and high resolution PNG sizes', async () => {
  const {qrFrames,qrModules,qrPngPixels,qrPreviewResult}=await import('../../quickshell/logic/tool-catalog.mjs');
  assert.deepEqual(qrFrames.map(x=>x.id),['none','outline','corners']);
  const matrix=Array.from({length:21},()=> '1'.repeat(21));
  const framed='<svg viewBox="0 0 35 35"><g transform="translate(7,7)" /></svg>';
  assert.equal(qrModules(framed),21); assert.equal(qrPngPixels(framed,8),280); assert.equal(qrPngPixels(framed,16),560);
  assert.equal(qrPngPixels(framed,10000),0);
  assert.deepEqual(qrPreviewResult(JSON.stringify({ok:true,matrix,svg:framed,frame:'corners',eye:'square',gradient:false,gradientEnd:'',eyeOuter:'',eyeCenter:''})), {ok:true,matrix,svg:framed,frame:'corners',eye:'square',gradient:false,gradientEnd:'',eyeOuter:'',eyeCenter:''});
  assert.equal(qrPreviewResult(JSON.stringify({ok:true,matrix,svg:framed,frame:'none'})),null);
  assert.equal(qrPngPixels('<svg viewBox="0 0 999 999"><g transform="translate(489,489)" /></svg>',16),0);
});

test('original theme presets have independently valid accent inks and bounded design choices', async () => {
  const {qrAppearance, qrCatalogResult, qrEyes, qrFrames, qrShapes, qrPreviewResult}=await import('../../quickshell/logic/tool-catalog.mjs');
  const item={id:'fixture',label:'Test preset',foreground:'123A59',background:'E8F7FF',gradient:'0b4b50',eyeOuter:'0B2B4D',eyeCenter:'26538A',shape:'rounded',frame:'outline',eye:'rounded'};
  const catalog=themes=>JSON.stringify({protocol:1,qrProtocol:1,qrThemes:themes});
  const qrThemes=qrCatalogResult(catalog([item]));
  assert.deepEqual(qrThemes.map(x=>x.id), ['manual','fixture']);
  assert.equal(qrThemes[1].gradient,'#0B4B50');
  for(const bad of [{id:'manual'},{id:'a b'},{shape:'unknown'},{label:'a\n'},{foreground:'FFFFFF'},{gradient:'#AABBCC'},{eyeOuter:null}])
    assert.equal(qrCatalogResult(catalog([{...item,...bad}])),null);
  assert.equal(qrCatalogResult(catalog([item,item])),null);
  assert.equal(qrCatalogResult(catalog([])),null);
  assert.equal(qrCatalogResult(' '.repeat(524289)),null);
  assert.equal(qrCatalogResult(JSON.stringify({protocol:1,qrProtocol:2,qrThemes:[item]})),null);
  assert.equal(qrCatalogResult(JSON.stringify({protocol:2,qrProtocol:1,qrThemes:[item]})),null);
  const optional=qrCatalogResult(catalog([{...item,gradient:undefined,eyeOuter:undefined,eyeCenter:undefined}]));
  assert.equal(optional[1].gradient,'');
  for(const t of qrThemes.slice(1)) {
    assert.ok(qrAppearance('custom',t.foreground,t.background,t.gradient,t.eyeOuter,t.eyeCenter));
    assert.ok(qrEyes.some(x=>x.id===t.eye)); assert.ok(qrFrames.some(x=>x.id===t.frame)); assert.ok(qrShapes.some(x=>x.id===t.shape));
  }
  for(const bad of ['#FFFFFF','#123','#00000000']) assert.equal(qrAppearance('classic','','',bad),null);
  assert.equal(qrAppearance('classic','','','','#EEEEEE'),null);
  assert.equal(qrAppearance('classic','','','','','#EEEEEE'),null);
  assert.deepEqual(qrAppearance('classic','',''),{foreground:'000000',background:'FFFFFF',gradient:'',eyeOuter:'',eyeCenter:''});
  const matrix=Array.from({length:21},()=> '1'.repeat(21));const svg='<svg viewBox="0 0 29 29"><g transform="translate(4,4)" /></svg>';
  assert.deepEqual(qrPreviewResult(JSON.stringify({ok:true,matrix,svg,frame:'none',eye:'ring',gradient:true,gradientEnd:'0B4B50',eyeOuter:'',eyeCenter:''})),{ok:true,matrix,svg,frame:'none',eye:'ring',gradient:true,gradientEnd:'0B4B50',eyeOuter:'',eyeCenter:''});
  for(const [eye,gradient] of [['bogus',true],['ring','yes']])assert.equal(qrPreviewResult(JSON.stringify({ok:true,matrix,svg,eye,gradient})),null);
});
