import assert from 'node:assert/strict';
import test from 'node:test';
import { parseModels } from '../../quickshell/logic/models.mjs';
import { cleanResponse, resolveResponse } from '../../quickshell/logic/assistant-response.mjs';
import { newConversation, addUser, addAssistant, modelMessages } from '../../quickshell/logic/assistant-conversation.mjs';
import { parseThreads, storeThread } from '../../quickshell/logic/assistant-threads.mjs';
import { prepareCall } from '../../quickshell/logic/capabilities.mjs';

const models = parseModels({
  providers: [
    { id: 'ollama', name: 'Ollama', kind: 'ollama', baseUrl: 'http://127.0.0.1:11434' },
    { id: 'claude', name: 'Claude', kind: 'anthropic', baseUrl: 'https://api.anthropic.com', credential: 'secret://pentad/claude' }
  ],
  roles: { chat: 'ollama/qwen', vision: 'ollama/vision' }
});

test('selection resolves only configured providers, does not mutate the default, and fails closed on removal', () => {
  const thread = { model: 'claude/example', think: true, thinkModel: 'claude/example', credential: 'untrusted' };
  const clean = cleanResponse(thread);
  assert.notEqual(clean.credential, thread.credential);
  const route = resolveResponse(models, 'chat', clean);
  assert.equal(route.provider.credential, 'secret://pentad/claude');
  assert.equal(route.model, 'example');
  assert.equal(route.roleOptions.think, undefined);
  assert.equal(resolveResponse(models, 'chat', {}).model, 'qwen');
  assert.equal(resolveResponse(models, 'vision', clean).model, 'vision');
  assert.equal(resolveResponse({ ...models, providers: models.providers.slice(0, 1) }, 'chat', clean).reason, 'unknown-provider');
});

test('configured local-only consent still blocks a thread cloud selection; thinking reaches only its chosen model', () => {
  const localOnly = { ...models, privacy: { localOnly: true } };
  const call = (value) => prepareCall({
    manifest: { id: 'pentad.assistant', capabilities: ['llm.chat'] }, builtin: true, name: 'llm.chat',
    input: { messages: [{ role: 'user', content: 'hello' }] }, registry: {
      models: localOnly, resolveRole: role => resolveResponse(localOnly, role, value),
      providerDisclosure: (provider, model) => ({ execution: provider.kind === 'ollama' ? 'local' : 'remote', provider: provider.name, host: '', model })
    }
  });
  assert.equal(call({ model: 'claude/example' }).reason, 'denied');
  assert.equal(call({ model: 'ollama/thinker', thinkModel: 'ollama/thinker', think: true }).payload.think, true);
  assert.equal(call({ model: 'ollama/qwen', thinkModel: 'ollama/thinker', think: true }).payload.think, false);
});

test('thread stores response choices and context really trims requests without removing system instructions', () => {
  let thread = newConversation('request-a', 1);
  for (let i=0; i<10; i++) {
    thread = addUser(thread, 'question ' + i);
    thread = addAssistant(thread, 'answer ' + i);
  }
  thread = addUser(thread, 'last question');
  thread.response = { model: 'ollama/qwen', history: 'recent', extra: 'not stored' };
  const restored = parseThreads(storeThread(undefined, thread, 2)).threads[0];
  assert.deepEqual(restored.response, { model: 'ollama/qwen', history: 'recent' });
  assert.ok(modelMessages(thread).length <= 5);
  assert.equal(modelMessages(thread)[0].role, 'system');
  assert.equal(modelMessages(thread).at(-1).content, 'last question');
  assert.ok(modelMessages({ ...thread, response: {} }).length > 5);
  assert.ok(modelMessages({ ...thread, response: {} }).length <= 25);
});
