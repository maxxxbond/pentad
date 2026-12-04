// The Discord voice call for the Live Island.
//
// Two sources feed it. With the user's own Discord application connected, tools/pentad_discord.py
// reports the channel, its members, who is speaking and the user's own mute and deafen (events below).
// Without it, a Discord client reading the microphone (services.audio microphone users) still says a
// call is on, so the island shows the call with no setup at all.

import { english } from './i18n.mjs';

export const initialState = Object.freeze({ status: 'off', reason: '', selfId: '', channel: null, speaking: {}, mute: false, deaf: false });

// Clients that are Discord or wrap it, by the lower-cased key logic/microphone-use.mjs gives them.
const CLIENTS = ['discord', 'discordcanary', 'discordptb', 'discord-canary', 'discord-ptb', 'vesktop', 'equibop',
  'webcord', 'legcord', 'armcord', 'dissent'];

const own = (object, key) => Object.prototype.hasOwnProperty.call(object, key);

function member(value) {
  if (!value || typeof value !== 'object' || !value.id) return null;
  return { id: String(value.id), name: String(value.name || ''), mute: value.mute === true, deaf: value.deaf === true };
}

function channel(value) {
  if (!value || typeof value !== 'object' || !value.id) return null;
  const members = (Array.isArray(value.members) ? value.members : []).map(member).filter(Boolean);
  return { id: String(value.id), name: String(value.name || ''), members };
}

// Applies one line of the helper's output (already parsed) to the state; unknown events change nothing.
export function reduce(state, event) {
  const current = state || initialState;
  if (!event || typeof event !== 'object') return current;
  switch (event.event) {
    case 'status': {
      const status = String(event.status || 'off');
      const next = Object.assign({}, current, { status, reason: String(event.reason || '') });
      // Only a live session knows the call; anything else forgets it.
      return status === 'ready' ? next : Object.assign(next, { channel: null, speaking: {} });
    }
    case 'user':
      return Object.assign({}, current, { selfId: String(event.id || '') });
    case 'channel':
      return Object.assign({}, current, { channel: channel(event.channel), speaking: {} });
    case 'member': {
      const item = member(event.member);
      if (!current.channel || !item) return current;
      const members = current.channel.members.filter(entry => entry.id !== item.id);
      if (event.op !== 'remove') {
        const index = current.channel.members.findIndex(entry => entry.id === item.id);
        members.splice(index < 0 ? members.length : index, 0, item);
      }
      const speaking = Object.assign({}, current.speaking);
      if (event.op === 'remove') delete speaking[item.id];
      return Object.assign({}, current, { channel: Object.assign({}, current.channel, { members }), speaking });
    }
    case 'speaking': {
      if (!current.channel || !event.id) return current;
      const speaking = Object.assign({}, current.speaking);
      if (event.speaking === true) speaking[String(event.id)] = true;
      else delete speaking[String(event.id)];
      return Object.assign({}, current, { speaking });
    }
    case 'settings':
      return Object.assign({}, current, { mute: event.mute === true, deaf: event.deaf === true });
    default:
      return current;
  }
}

export function isDiscordClient(key) {
  return CLIENTS.includes(String(key || '').toLowerCase());
}

// What the island shows for the call, or null without one. `microphone` is services.audio's
// microphone state ({ apps: [{ key, label, muted }] }), used only while the helper has no call.
export function voiceActivity(state, microphone = null) {
  const current = state || initialState;
  if (current.status === 'ready' && current.channel) {
    const others = current.channel.members.filter(entry => entry.id !== current.selfId);
    const speakers = current.channel.members.filter(entry => own(current.speaking, entry.id) && entry.id !== current.selfId)
      .map(entry => entry.name);
    return { kind: 'voice', source: 'discord', channel: current.channel.name, count: current.channel.members.length,
      others: others.length, speakers, mute: current.mute || current.deaf, deaf: current.deaf };
  }
  const apps = microphone && Array.isArray(microphone.apps) ? microphone.apps : [];
  const app = apps.find(entry => entry && isDiscordClient(entry.key));
  if (!app) return null;
  return { kind: 'voice', source: 'call', label: String(app.label || 'Discord'), mute: app.muted === true, deaf: false,
    speakers: [], count: 0, others: 0, channel: '' };
}

// The island's left click and right click on a Discord call: the helper command to send, or ''.
export function voiceCommand(activity, button) {
  if (!activity || activity.kind !== 'voice' || activity.source !== 'discord') return '';
  if (button === 'right') return 'toggle-deaf';
  return activity.deaf ? 'toggle-deaf' : 'toggle-mute';
}

// The Settings row under the Discord toggle: what the connection is doing, in plain words, and which
// action fits. `configured` says whether a client id is entered.
export function connectionSummary(state, configured, text = english.text) {
  const current = state || initialState;
  if (!configured) return { tone: 'text', text: text('Enter the client ID of your Discord application.'), action: '' };
  switch (current.status) {
    case 'ready': return { tone: 'success', text: text('Connected to Discord.'), action: 'forget' };
    case 'needs-authorization': return { tone: 'text', text: text('Discord is open. Connect to let Pentad read your voice calls.'), action: 'authorize' };
    case 'authorizing': return { tone: 'text', text: text('Allow Pentad in the Discord window.'), action: '' };
    case 'no-discord': return { tone: 'text', text: text('Open Discord to connect.'), action: '' };
    case 'connecting': return { tone: 'text', text: text('Connecting to Discord…'), action: '' };
    case 'error': {
      const reasons = {
        'invalid-client': text('Discord does not know this client ID.'),
        denied: text('Discord did not allow the connection.'),
        token: text('Discord refused the client secret or could not be reached.'),
        keyring: text('The keyring could not save the Discord sign-in.'),
      };
      return { tone: 'error', text: reasons[current.reason] || text('Discord stopped answering.'), action: current.reason === 'denied' ? 'authorize' : 'forget' };
    }
    default: return { tone: 'text', text: text('Starting…'), action: '' };
  }
}
