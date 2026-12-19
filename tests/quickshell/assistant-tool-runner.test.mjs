import test from 'node:test';
import assert from 'node:assert/strict';
import { findTool, localToolJob, planLocalAction, searchAvailableTools, selectedToolUris } from '../../quickshell/logic/assistant-tool-runner.mjs';
import { parseReply, systemPrompt } from '../../quickshell/logic/assistant-tools.mjs';
import { modelMessages, newConversation } from '../../quickshell/logic/assistant-conversation.mjs';

function entry(id, label, accepts, execution = 'local', slots = ['sidebar-left']) {
  return { manifest: { id, name: label, allowedSlots: slots, tool: { category: 'Tools', execution, keywords: [label],
    accepts, produces: [], maxItems: 100, maxBytes: 524288, multiple: true } } };
}
const images = entry('pentad.images', 'Image converter', ['image/*']);
const pdf = entry('pentad.pdf', 'PDF tools', ['application/pdf']);
const media = entry('pentad.media', 'Media', ['audio/*', 'video/*']);
const web = entry('pentad.translate', 'Translate', ['text/plain'], 'online');
const extension = entry('example.files', 'Local extension', ['image/*']);
const otherSlot = entry('example.board', 'Board only', [], 'local', ['board']);
const catalog = { images, pdf, media, web, extension, otherSlot };

test('all catalog tools are discoverable and only vetted built-in local actions are exposed for execution', () => {
  assert.deepEqual(searchAvailableTools(catalog, '').map(x => x.id).sort(), ['example.files','pentad.images','pentad.media','pentad.pdf','pentad.translate']);
  assert.equal(findTool(catalog, 'example.files').manifest.name, 'Local extension');
  assert.equal(findTool(catalog, 'example.board'), null);
  const known = searchAvailableTools(catalog, '', 'pentad.images')[0];
  assert.ok(known.actions.find(x => x.id === 'image.convert').options[0].allowed.includes('webp'));
  assert.ok(searchAvailableTools(catalog, '', 'pentad.media')[0].actions.length > 0);
  assert.ok(!searchAvailableTools(catalog, '', 'pentad.pdf')[0].actions.some(x => x.id === 'pdf.unlock'));
  assert.deepEqual(searchAvailableTools(catalog, '', 'pentad.translate')[0].actions, []);
  assert.deepEqual(searchAvailableTools(catalog, '', 'example.files')[0].actions, []);
});

test('broker takes only model-supplied action and options; file selection is an independent local act', () => {
  const clean = parseReply(JSON.stringify({ actions: [{ tool: 'tools.run', args: {
    id: 'pentad.images', action: 'image.convert', options: {format:'JPEG'}, uris: ['file:///private.txt'] } }] }));
  assert.deepEqual(clean.actions[0], { name:'tools.run', args:{id:'pentad.images',action:'image.convert',options:{format:'JPEG'}}, tier:'confirm' });
  assert.match(systemPrompt({}), /Pentad has built-in tools/);
  const messages = modelMessages(newConversation('demo', 0), { localFileCount: 2, uris: ['file:///private.txt'] });
  assert.match(messages[0].content, /attached 2 local files/);
  assert.ok(!messages[0].content.includes('/private.txt'));
  for (const [tool, op, args] of [
    ['pentad.images','image.convert',{format:'exe'}],
    ['pentad.images','image.convert',{format:'png', path:'/any'}],
    ['pentad.pdf','pdf.unlock',{password:'xyz'}],
    ['pentad.translate','image.convert',{}],
    ['example.files','image.convert',{}],
    ['pentad.pdf','pdf.extract',{pages:'--not-pages'}],
    ['__proto__','image.convert',{}],
  ]) assert.equal(planLocalAction(catalog,tool,op,args),null);
  for (const uris of [['https://example.test/a.png'],['file://remote/share/a.png'],['file:///a\nfile:///b'],['relative']])
    assert.deepEqual(selectedToolUris(uris),[]);
});

test('file jobs are built using native file metadata, registered limits and exact chosen URIs', () => {
  const one = 'file:///tmp/first%20photo.png', two = 'file:///tmp/other.png';
  const plan = planLocalAction(catalog, 'pentad.images', 'image.convert', { format:'jpeg' });
  assert.deepEqual(plan.options, { format:'jpg' });
  const image = uri => ({ kind:'file', uri, name:'photo.png', mimeType:'image/png',sizeBytes:30 });
  const job = localToolJob(plan, [image(one)], [one]);
  assert.equal(job.actionId, 'image.convert');
  assert.deepEqual(job.options, { format:'jpg' });
  assert.deepEqual(job.inputs.map(item => item.uri), [one]);
  assert.equal(localToolJob(plan, [image(two)], [one]), null);
  assert.equal(localToolJob(plan, [Object.assign(image(one), {mimeType:'application/pdf'})], [one]), null);
  const pdfPlan = planLocalAction(catalog, 'pentad.pdf', 'pdf.merge', {});
  assert.equal(localToolJob(pdfPlan, [{ kind:'file',uri:one,mimeType:'application/pdf' }], [one]), null);
});
