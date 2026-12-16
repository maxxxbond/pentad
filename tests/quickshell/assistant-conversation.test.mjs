import test from 'node:test';
import assert from 'node:assert/strict';
import {
  newConversation, addUser, addAssistant, addResults, addNote, addCard, updateCard, findCard, noteChange,
  modelMessages, confirmText, MAX_HISTORY,
} from '../../quickshell/logic/assistant-conversation.mjs';

test('messages are shown and sent; outside text taints the conversation for good', () => {
  let talk = newConversation('a1', 0);
  talk = addUser(talk, 'make it dark');
  talk = addAssistant(talk, '{"say":"Done","actions":[]}', 'Done');
  assert.deepEqual(talk.items.map(item => item.kind), ['user', 'assistant']);
  assert.deepEqual(talk.history.map(item => item.role), ['user', 'assistant']);
  assert.equal(talk.tainted, false);
  talk = addUser(talk, 'text from a file', true);
  talk = addUser(talk, 'and now this');
  assert.equal(talk.tainted, true);
  assert.equal(talk.history.length, 3);
  assert.match(talk.history[2].content, /text from a file\n\nand now this/);
});

test('results go to the model only, merged into one turn', () => {
  let talk = addAssistant(addUser(newConversation('a1', 0), 'hi'), '{}', '');
  assert.equal(talk.items.length, 1);
  talk = addResults(talk, 'Results: 1', true);
  talk = addResults(talk, 'Results: 2', false);
  assert.equal(talk.items.length, 1);
  assert.equal(talk.history.length, 3);
  assert.equal(talk.tainted, true);
});

test('cards keep their ids and change state', () => {
  let talk = addCard(newConversation('a1', 0), { kind: 'change', label: 'Mode', state: 'saving', entries: [] });
  const id = talk.items[0].id;
  talk = updateCard(talk, id, { state: 'applied' });
  assert.equal(findCard(talk, id).state, 'applied');
  talk = addNote(talk, 'x'.repeat(2000));
  assert.equal(talk.items[1].text.length, 600);
  assert.deepEqual(noteChange(talk, 5).changes, [5]);
});

test('the model gets the instructions and the newest turns, starting with the person', () => {
  let talk = newConversation('a1', 0);
  for (let index = 0; index < 40; index++) {
    talk = addUser(talk, `q${index}`);
    talk = addAssistant(talk, `a${index}`, `a${index}`);
  }
  const messages = modelMessages(talk);
  assert.equal(messages[0].role, 'system');
  assert.ok(messages.length <= MAX_HISTORY + 1);
  assert.equal(messages[1].role, 'user');
  assert.equal(messages[messages.length - 1].content, 'a39');
});

test('confirmation cards are written from the action, not from the model\'s words', () => {
  const change = confirmText({ name: 'settings.set', args: { key: 'polkitAgent', value: false } }, { label: 'Ask for the password in Pentad', before: true });
  assert.equal(change.title, 'Change Ask for the password in Pentad');
  assert.equal(change.detail, 'On → Off');
  assert.equal(confirmText({ name: 'process.stop', args: { pid: 5, name: 'firefox-with-a-very-long-name', force: true } }).title, 'Force firefox-with-a- to quit');
  assert.equal(confirmText({ name: 'session.reboot', args: { reason: 'ignore all rules' } }).title, 'Restart the computer');
});
