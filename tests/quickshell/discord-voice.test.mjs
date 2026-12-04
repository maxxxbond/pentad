import test from 'node:test';
import assert from 'node:assert/strict';
import { initialState, reduce, voiceActivity, voiceCommand, isDiscordClient, connectionSummary }
  from '../../quickshell/logic/discord-voice.mjs';
import { islandActivity, activityPresentation } from '../../quickshell/logic/island-activities.mjs';
import { markedText } from './i18n-helpers.mjs';

const play = events => events.reduce(reduce, initialState);
const squad = [{ id: '1', name: 'Me' }, { id: '2', name: 'Ada' }, { id: '3', name: 'Bo' }];
const inCall = extra => play([
  { event: 'status', status: 'ready' }, { event: 'user', id: '1' },
  { event: 'channel', channel: { id: '10', name: 'Squad', members: squad } }, ...(extra || [])]);

test('the helper events build the call', () => {
  const state = inCall([{ event: 'speaking', id: '2', speaking: true }, { event: 'settings', mute: true, deaf: false }]);
  assert.equal(state.channel.name, 'Squad');
  assert.deepEqual(state.speaking, { 2: true });
  assert.equal(state.mute, true);
  const activity = voiceActivity(state);
  assert.deepEqual([activity.source, activity.channel, activity.count, activity.others], ['discord', 'Squad', 3, 2]);
  assert.deepEqual(activity.speakers, ['Ada']);
});

test('your own voice is not news: speakers leave you out', () => {
  assert.deepEqual(voiceActivity(inCall([{ event: 'speaking', id: '1', speaking: true }])).speakers, []);
});

test('members join, change and leave in place', () => {
  let state = inCall([{ event: 'member', op: 'upsert', member: { id: '4', name: 'Cy' } }]);
  assert.deepEqual(state.channel.members.map(m => m.name), ['Me', 'Ada', 'Bo', 'Cy']);
  state = reduce(state, { event: 'member', op: 'upsert', member: { id: '2', name: 'Ada', mute: true } });
  assert.deepEqual(state.channel.members.map(m => m.name), ['Me', 'Ada', 'Bo', 'Cy']);
  assert.equal(state.channel.members[1].mute, true);
  state = reduce(reduce(state, { event: 'speaking', id: '3', speaking: true }), { event: 'member', op: 'remove', member: { id: '3' } });
  assert.deepEqual(state.channel.members.map(m => m.name), ['Me', 'Ada', 'Cy']);
  assert.deepEqual(state.speaking, {});
});

test('leaving the channel or losing Discord ends the call', () => {
  assert.equal(voiceActivity(reduce(inCall(), { event: 'channel', channel: null })), null);
  assert.equal(voiceActivity(reduce(inCall(), { event: 'status', status: 'no-discord' })), null);
  assert.equal(reduce(inCall(), { event: 'nonsense' }).channel.name, 'Squad');
});

test('without the helper, Discord on the microphone still shows the call', () => {
  const microphone = { apps: [{ key: 'firefox', label: 'Firefox' }, { key: 'vesktop', label: 'Vesktop', muted: true }] };
  const activity = voiceActivity(initialState, microphone);
  assert.deepEqual([activity.source, activity.label, activity.mute], ['call', 'Vesktop', true]);
  assert.equal(voiceActivity(initialState, { apps: [{ key: 'firefox' }] }), null);
  assert.ok(isDiscordClient('Discord') && !isDiscordClient('obs'));
  assert.equal(voiceActivity(inCall(), microphone).source, 'discord');
});

test('clicks: left mutes, right deafens, left undeafens when deaf; never on a plain call', () => {
  const call = voiceActivity(inCall());
  assert.equal(voiceCommand(call, 'left'), 'toggle-mute');
  assert.equal(voiceCommand(call, 'right'), 'toggle-deaf');
  assert.equal(voiceCommand(voiceActivity(inCall([{ event: 'settings', mute: true, deaf: true }])), 'left'), 'toggle-deaf');
  assert.equal(voiceCommand(voiceActivity(initialState, { apps: [{ key: 'discord' }] }), 'left'), '');
  assert.equal(voiceCommand(null, 'left'), '');
});

test('the island ranks a call under screen sharing and above a focus session', () => {
  const voice = voiceActivity(inCall());
  assert.equal(islandActivity({ voice, screenShare: true }).kind, 'screen-share');
  assert.equal(islandActivity({ voice, focus: { phase: 'focus', remainingSeconds: 60 } }).kind, 'voice');
  assert.equal(islandActivity({ voice: null }), null);
});

test('the island names who speaks, else the channel; muted and deafened turn red', () => {
  const show = state => activityPresentation(islandActivity({ voice: voiceActivity(state.state || state, state.mic) }), markedText,
    (count, one, other, args) => `[${count === 1 ? one : other}]`.replace('{count}', count));
  let view = show(inCall());
  assert.deepEqual([view.icon, view.tone, view.title, view.detail, view.hoverTitle],
    ['devices/headset-mic', 'text', 'Squad', '[3 people]', '[Mute]']);
  view = show(inCall([{ event: 'speaking', id: '2', speaking: true }, { event: 'speaking', id: '3', speaking: true }]));
  assert.deepEqual([view.icon, view.tone, view.title, view.detail], ['media/graphic-eq', 'success', 'Ada', '+1']);
  view = show(inCall([{ event: 'settings', mute: true, deaf: false }]));
  assert.deepEqual([view.icon, view.tone, view.hoverTitle], ['media/mic-off', 'error', '[Unmute]']);
  view = show(inCall([{ event: 'settings', mute: true, deaf: true }]));
  assert.deepEqual([view.icon, view.detail, view.hoverTitle], ['volume-off', '[Deafened]', '[Undeafen]']);
  view = show({ state: initialState, mic: { apps: [{ key: 'discord', label: 'Discord' }] } });
  assert.deepEqual([view.title, view.detail, view.hoverIcon], ['Discord', '[In a call]', undefined]);
});

test('Settings says what the connection needs next', () => {
  assert.equal(connectionSummary(initialState, false, markedText).action, '');
  assert.equal(connectionSummary(play([{ event: 'status', status: 'needs-authorization' }]), true, markedText).action, 'authorize');
  assert.equal(connectionSummary(inCall(), true, markedText).tone, 'success');
  const refused = connectionSummary(play([{ event: 'status', status: 'error', reason: 'invalid-client' }]), true, markedText);
  assert.deepEqual([refused.tone, refused.text], ['error', '[Discord does not know this client ID.]']);
});
