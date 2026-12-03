import assert from 'node:assert/strict';
import test from 'node:test';
import { readFile } from 'node:fs/promises';
import {
  chatActionFailureMessage, chatFailureMessage, chatModelSource, chatProfile, createChatService, customProvider,
  documentFailureMessage, documentWritable, finishReasonMessage, layoutWithModelSource,
} from '../../quickshell/logic/chat.mjs';
import { validateManifest, validateSettings } from '../../quickshell/logic/plugin-manifest.mjs';
import { markedText } from './i18n-helpers.mjs';

const ollamaSettings = { provider: 'ollama', baseUrl: 'http://127.0.0.1:11434', model: 'fixture' };
const flush = async () => { await Promise.resolve(); await Promise.resolve(); await new Promise(resolve => setImmediate(resolve)); };
const tr = markedText;

test('custom chat profiles permit HTTPS and loopback HTTP but reject unsafe endpoints and malformed env refs', () => {
  assert.equal(chatProfile({ provider: 'api', baseUrl: 'http://example.org', model: 'm' }), null);
  assert.equal(chatProfile({ provider: 'ollama', baseUrl: 'http://127.0.0.1:11434/', model: 'm' }).baseUrl,
    'http://127.0.0.1:11434');
  assert.equal(chatProfile({ provider: 'api', baseUrl: 'https://api.example/v1', model: 'm', apiKeyEnv: 'INVALID-NAME' }), null);
  assert.equal(chatProfile({ provider: 'api', baseUrl: 'https://api.example/v1', model: 'm', apiKeyEnv: 'lower_case' }), null);
  assert.equal(chatProfile({ provider: 'api', baseUrl: 'https://api.example/v1', model: 'm', apiKeyEnv: 'PENTAD_API_KEY' }).setup, false);
  assert.equal(chatProfile({ modelSource: 'custom', provider: 'api', baseUrl: '', model: '' }).setup, true);
});

test('the model source: stored values win, legacy placements with an endpoint stay custom', () => {
  assert.equal(chatModelSource({}), 'registry');
  assert.equal(chatModelSource(null), 'registry');
  assert.equal(chatModelSource({ provider: 'api', baseUrl: '', model: '', credentialRef: 'pentad-chat-api', apiKeyEnv: '' }), 'registry');
  assert.equal(chatModelSource({ baseUrl: '  ', model: '' }), 'registry');
  assert.equal(chatModelSource({ baseUrl: 'https://api.openai.com/v1', model: '' }), 'custom');
  assert.equal(chatModelSource({ baseUrl: '', model: 'gpt-4o' }), 'custom');
  assert.equal(chatModelSource({ modelSource: 'registry', baseUrl: 'https://api.openai.com/v1', model: 'gpt' }), 'registry');
  assert.equal(chatModelSource({ modelSource: 'custom' }), 'custom');
  assert.deepEqual(chatProfile({ modelSource: 'registry', modelRole: 'fast', baseUrl: 'http://example.org' }),
    { source: 'registry', role: 'fast', setup: false });
  assert.deepEqual(chatProfile({}), { source: 'registry', role: 'chat', setup: false });
});

test('a custom profile becomes an inline provider: api is OpenAI-compatible, only secret:// refs are credentials', () => {
  assert.deepEqual(customProvider(chatProfile({ provider: 'api', baseUrl: 'https://api.openai.com/v1', model: 'gpt-4o',
    apiKeyEnv: 'OPENAI_API_KEY', credentialRef: 'pentad-chat-api' })), {
    id: 'custom', kind: 'openai-compatible', name: 'api.openai.com', baseUrl: 'https://api.openai.com/v1', credential: '', credentialEnv: 'OPENAI_API_KEY',
  });
  assert.deepEqual(customProvider(chatProfile({ provider: 'ollama', baseUrl: 'http://localhost:11434', model: 'qwen3.5:9b',
    credentialRef: 'secret://pentad/providers/openai' })), {
    id: 'custom', kind: 'ollama', name: 'Ollama', baseUrl: 'http://localhost:11434', credential: 'secret://pentad/providers/openai', credentialEnv: '',
  });
  assert.equal(customProvider(chatProfile({})), null);
  assert.equal(customProvider(chatProfile({ modelSource: 'custom', provider: 'api', baseUrl: '', model: '' })), null);
});

test('chat manifest 1.1.0 declares llm.chat, model source fields and English labels; legacy fields show only for custom', async () => {
  const manifest = JSON.parse(await readFile(new URL('../../quickshell/widgets/chat/manifest.json', import.meta.url), 'utf8'));
  assert.equal(validateManifest(manifest, { slot: 'sidebar-left' }).ok, true);
  assert.equal(manifest.version, '1.1.0');
  assert.deepEqual(manifest.capabilities, ['llm.chat']);
  assert.deepEqual(manifest.defaults, { modelSource: 'registry', modelRole: 'chat', provider: 'api', baseUrl: '', model: '', credentialRef: 'pentad-chat-api', apiKeyEnv: '' });
  assert.equal(Object.hasOwn(manifest.defaults, 'apiKey'), false);
  for (const field of manifest.settingsFields) {
    assert.ok(field.label, field.key);
    for (const key of Object.keys(field)) assert.doesNotMatch(key, /(?:Uk|En)$/, `${field.key}.${key}`);
    for (const option of field.options || []) assert.ok(option.label, `${field.key}.${option.value}`);
  }
  const shown = Object.fromEntries(manifest.settingsFields.map(field => [field.key, field.showWhen || null]));
  for (const key of ['provider', 'baseUrl', 'model', 'credentialRef', 'apiKeyEnv'])
    assert.deepEqual(shown[key], { key: 'modelSource', equals: 'custom' }, key);
  assert.deepEqual(shown.modelRole, { key: 'modelSource', equals: 'registry' });
  // Every legacy placement still validates, migrated or not.
  assert.equal(validateSettings(manifest, { provider: 'ollama', baseUrl: 'http://127.0.0.1:11434', model: 'm', modelSource: 'custom' }).ok, true);
  assert.equal(validateSettings(manifest, { provider: 'api', baseUrl: '', model: '', credentialRef: 'pentad-chat-api', apiKeyEnv: '' }).ok, true);
  assert.equal(validateSettings(manifest, { modelSource: 'elsewhere' }).ok, false);
});

test('a custom Ollama session streams fake deltas, isolates state, and never sees a key', async () => {
  const requests = [];
  const service = createChatService({
    changed: () => {},
    stream: async (profile, messages, key, cancellation, onDelta) => {
      requests.push({ profile, messages, key, cancellation });
      onDelta({ type: 'text', text: 'Bonjour' });
      onDelta({ type: 'done', reason: 'stop' });
    },
  });
  const first = service.acquire('main', ollamaSettings);
  const other = service.acquire('main', { ...ollamaSettings, model: 'other' });
  await first.send('hello');
  assert.equal(first.read().status, 'idle');
  assert.equal(first.read().messages[1].content, 'Bonjour');
  assert.equal(other.read().messages.length, 0);
  assert.equal(requests[0].key, '');
  assert.equal(requests[0].profile.instanceId, 'main');
  assert.equal(requests[0].profile.source, 'custom');
  assert.equal(requests[0].cancellation.isCancelled(), false);
  first.release(); other.release(); service.dispose();
});

test('a registry session asks for its role and carries the instance id', async () => {
  let seen = null;
  const service = createChatService({
    changed: () => {},
    stream: async (profile, _messages, _key, _cancel, onDelta) => { seen = profile; onDelta({ type: 'done', reason: 'stop' }); },
  });
  const session = service.acquire('chat-main', { modelSource: 'registry', modelRole: 'fast' });
  assert.equal(session.read().status, 'idle');
  await session.send('hi');
  assert.deepEqual(seen, { instanceId: 'chat-main', source: 'registry', role: 'fast', setup: false });
  session.release(); service.dispose();
});

test('a custom API endpoint needs a key reference before anything is sent, and keys never enter state', async () => {
  let streamed = 0;
  let profileSeen = null;
  const service = createChatService({
    changed: () => {}, text: tr,
    stream: async (profile, _messages, key, _cancel, onDelta) => {
      streamed++; profileSeen = profile;
      assert.equal(key, '');
      onDelta({ type: 'text', text: 'ok' });
      onDelta({ type: 'done', reason: 'stop' });
    },
  });
  const base = { provider: 'api', baseUrl: 'https://api.example/v1', model: 'model' };
  const missing = service.acquire('api-missing', { ...base, credentialRef: 'pentad-chat-api' });
  assert.equal(await missing.send('hello'), false);
  assert.equal(streamed, 0);
  assert.match(missing.read().error, /pentad-chat-api/);
  assert.match(missing.read().error, /^\[Could not read the saved credential reference/);
  const session = service.acquire('api-main', { ...base, apiKeyEnv: 'PENTAD_API_KEY' });
  await session.send('hello');
  assert.equal(streamed, 1);
  assert.equal(profileSeen.apiKeyEnv, 'PENTAD_API_KEY');
  assert.equal(customProvider(profileSeen).credentialEnv, 'PENTAD_API_KEY');
  assert.equal(JSON.stringify(session.read()).includes('PENTAD_API_KEY'), false);
  missing.release(); session.release(); service.dispose();
});

test('stop invalidates a late stream delta and releases the active generation', async () => {
  let emit;
  let cancel;
  const service = createChatService({
    changed: () => {},
    stream: (_profile, _messages, _key, token, onDelta) => {
      emit = onDelta; cancel = token;
      return new Promise(resolve => token.subscribe(resolve));
    },
  });
  const session = service.acquire('cancel-main', ollamaSettings);
  const pending = session.send('wait');
  await flush();
  session.stop();
  emit({ type: 'text', text: 'late' });
  assert.equal(cancel.isCancelled(), true);
  assert.equal(session.read().messages[1].content, '');
  await pending;
  session.release(); service.dispose();
});

test('a failed stream shows its message and keeps a partial answer', async () => {
  const service = createChatService({
    changed: () => {},
    stream: async (_profile, _messages, _key, _cancel, onDelta) => {
      onDelta({ type: 'text', text: 'half' });
      throw new Error(chatFailureMessage({ ok: false, reason: 'timeout' }));
    },
  });
  const session = service.acquire('fail-main', {});
  assert.equal(await session.send('hi'), false);
  assert.equal(session.read().status, 'error');
  assert.equal(session.read().error, 'The model did not answer in time.');
  assert.equal(session.read().messages[1].status, 'partial');
  session.release(); service.dispose();
});

test('capability failures read as short messages', () => {
  assert.equal(chatFailureMessage({ reason: 'unavailable', message: 'not-configured' }), 'No chat model is set up yet.');
  assert.equal(chatFailureMessage({ reason: 'not-configured' }, tr), '[No chat model is set up yet.]');
  assert.equal(chatFailureMessage({ reason: 'unknown-provider' }), 'The chat role names a provider that is no longer in Models.');
  assert.equal(chatFailureMessage({ reason: 'denied', message: 'remote models are disabled (local only)' }), 'Remote models are turned off (local only).');
  assert.equal(chatFailureMessage({ reason: 'safe-mode', message: 'llm.chat is disabled in safe mode' }, tr), '[Chat is off in safe mode.]');
  assert.equal(chatFailureMessage({ reason: 'unavailable', message: 'The credential environment variable is not set' }),
    'The model is unavailable: The credential environment variable is not set');
  assert.equal(chatFailureMessage({ reason: 'io', message: 'HTTP 500' }), 'Could not finish the chat request: HTTP 500');
  assert.equal(chatFailureMessage({ reason: 'io' }), 'Could not finish the chat request.');
  assert.equal(chatFailureMessage(null), 'Could not finish the chat request.');
});

test('every Result reason has its own text, and worker English never follows a translated sentence', () => {
  const reasons = ['unavailable', 'device-removed', 'denied', 'timeout', 'unsupported', 'conflict', 'io', 'safe-mode', 'preview',
    'superseded', 'invalid-response', 'service-missing', 'service-stopped', 'cancelled', 'busy', 'invalid-input'];
  const raw = 'The provider refused the request (HTTP 401); check the key';
  for (const reason of reasons) {
    const translated = chatFailureMessage({ ok: false, reason, message: raw }, tr);
    const enText = chatFailureMessage({ ok: false, reason, message: raw });
    assert.match(translated, /^\[[^\]]+\]( \(HTTP \d{3}\)\.)?$/, reason);
    assert.ok(!translated.includes('refused the request'), `${reason}: no worker English after a translation`);
    assert.ok(enText.length > 0 && enText !== raw, reason);
  }
  for (const reason of ['denied', 'invalid-input', 'unsupported', 'invalid-response', 'busy', 'unavailable'])
    assert.notEqual(chatFailureMessage({ reason }), chatFailureMessage({ reason: 'io' }), `${reason} has its own sentence`);
  assert.equal(chatFailureMessage({ reason: 'denied', message: raw }, tr), '[The request was refused. Check the provider key and permissions.] (HTTP 401).');
  assert.equal(chatFailureMessage({ reason: 'denied', message: raw }), `The request was refused. Check the provider key and permissions: ${raw}`);
  assert.equal(chatFailureMessage({ reason: 'unavailable', message: 'Ollama refused the connection; is the service running?' }, tr), '[The model is unavailable.]');
  assert.equal(chatFailureMessage({ reason: 'unavailable', message: 'crash-loop' }, tr), '[The model worker does not start. Try again in half a minute.]');
  assert.equal(finishReasonMessage('length', tr), '[The answer was cut off: it reached the length limit.]');
  assert.equal(finishReasonMessage('length'), 'The answer was cut off: it reached the length limit.');
  assert.equal(finishReasonMessage('content-filter', tr), '[The provider\'s content filter stopped the answer.]');
  assert.equal(finishReasonMessage('weird', tr), '[The answer ended early (weird).]');
});

test('an answer cut off by the length limit says so in the interface language', async () => {
  const service = createChatService({
    changed: () => {},
    text: tr,
    stream: async (_profile, _messages, _key, _cancel, onDelta) => {
      onDelta({ type: 'text', text: 'half' });
      onDelta({ type: 'done', reason: 'length' });
    },
  });
  const session = service.acquire('length-main', {});
  await session.send('hi');
  assert.equal(session.read().error, '[The answer was cut off: it reached the length limit.]');
  assert.equal(session.read().messages[1].status, 'partial');
  session.release(); service.dispose();
});

test('a config document is written only after a successful read', () => {
  assert.deepEqual(documentWritable('models', { models: { kind: 'ready' } }), { ok: true });
  assert.deepEqual(documentWritable('models', { models: { kind: 'invalid', reason: 'invalid' } }), { ok: false, document: 'models', reason: 'document-invalid' });
  assert.equal(documentWritable('models', { models: { kind: 'error', reason: 'io' } }).reason, 'document-unreadable');
  assert.equal(documentWritable('layout', { layout: { kind: 'loading' } }).reason, 'document-loading');
  assert.equal(documentWritable('layout', { models: { kind: 'ready' } }).ok, false);
  assert.equal(documentWritable('models', undefined).ok, false);
  assert.equal(documentFailureMessage({ ok: false, reason: 'document-invalid', document: 'models' }, tr), '[The models file has an error. Fix models.json.]');
  assert.equal(documentFailureMessage({ ok: false, reason: 'document-invalid', document: 'models' }), 'The models file has an error. Fix models.json.');
  assert.equal(documentFailureMessage({ ok: false, reason: 'document-invalid', document: 'layout' }, tr), '[The layout file has an error. Fix layout.json.]');
  assert.match(documentFailureMessage({ ok: false, reason: 'document-unreadable', document: 'models' }, tr), /^\[Could not read the models file/);
  assert.equal(documentFailureMessage({ ok: false, reason: 'io' }), '');
});

test('setup and move failures are localized; raw detail only follows the English sentence', () => {
  assert.equal(chatActionFailureMessage('setup', { ok: false, reason: 'document-invalid', document: 'models' }, tr), '[The models file has an error. Fix models.json.]');
  assert.equal(chatActionFailureMessage('setup', { ok: false, reason: 'unreachable', message: 'refused' }, tr), '[Could not reach Ollama at 127.0.0.1:11434. Is it running?]');
  assert.equal(chatActionFailureMessage('setup', { ok: false, reason: 'conflict', message: 'Changed on disk' }, tr), '[Could not save Models.]');
  assert.equal(chatActionFailureMessage('setup', { ok: false, reason: 'conflict', message: 'Changed on disk' }), 'Could not save Models: Changed on disk');
  assert.equal(chatActionFailureMessage('move', { ok: false, reason: 'role-taken', current: 'local/m' }, tr), '[That role is already bound to local/m. Nothing was changed.]');
  assert.match(chatActionFailureMessage('move', { ok: false, reason: 'io', message: 'disk' }, tr), /^\[[^\]]+\]$/);
  assert.equal(chatActionFailureMessage('move', { ok: false, reason: 'safe-mode' }, tr), '[Chat is off in safe mode.]');
});

test('moving a placement to the registry flips only its modelSource and keeps its endpoint', () => {
  const layout = { schemaVersion: 1, widgets: [
    { instanceId: 'w', moduleId: 'pentad.weather', slot: 'sidebar-left', enabled: true, settings: { city: 'Kyiv' } },
    { instanceId: 'chat-main', moduleId: 'pentad.chat', slot: 'sidebar-left', enabled: true,
      settings: { modelSource: 'custom', provider: 'ollama', baseUrl: 'http://127.0.0.1:11434', model: 'm', _margin: 4 } },
  ] };
  const moved = layoutWithModelSource(layout, 'chat-main', 'registry');
  assert.equal(moved.ok, true);
  assert.equal(moved.changed, true);
  assert.deepEqual(moved.value.widgets[1].settings,
    { modelSource: 'registry', provider: 'ollama', baseUrl: 'http://127.0.0.1:11434', model: 'm', _margin: 4 });
  assert.equal(moved.value.widgets[0], layout.widgets[0]);
  assert.equal(layout.widgets[1].settings.modelSource, 'custom', 'the input is not mutated');
  assert.equal(layoutWithModelSource(moved.value, 'chat-main', 'registry').changed, false);
  assert.equal(layoutWithModelSource(layout, 'w', 'registry').reason, 'missing');
  assert.equal(layoutWithModelSource(null, 'chat-main', 'registry').ok, false);
});
