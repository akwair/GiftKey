import assert from 'node:assert/strict';
import test from 'node:test';

import { AgentStore } from '../src/agent-store.js';

test('isolates recipients and sessions by anonymous device id', () => {
  const store = new AgentStore(':memory:');
  const recipient = store.createRecipient('device-a', {
    displayName: 'Alice',
    profile: { relationship: 'friend', interests: ['coffee'] },
  });
  const session = store.createSession('device-a', recipient.id, 'Birthday ideas');
  store.appendMessage('device-a', session.id, { role: 'user', content: 'She likes hand brew coffee' });

  assert.equal(store.listRecipients('device-a').length, 1);
  assert.equal(store.listRecipients('device-b').length, 0);
  assert.equal(store.getSession('device-b', session.id), undefined);
  assert.deepEqual(store.listMessages('device-a', session.id).map((message) => message.content), ['She likes hand brew coffee']);
  store.close();
});

test('searches only confirmed memories for the selected recipient', () => {
  const store = new AgentStore(':memory:');
  const alice = store.createRecipient('device-a', { displayName: 'Alice', profile: {} });
  const bob = store.createRecipient('device-a', { displayName: 'Bob', profile: {} });
  store.remember('device-a', alice.id, {
    kind: 'preference',
    content: '???????????',
    importance: 5,
    confidence: 0.9,
  });
  store.remember('device-a', bob.id, {
    kind: 'preference',
    content: '??????',
    importance: 4,
    confidence: 0.8,
  });

  assert.deepEqual(store.searchMemories('device-a', alice.id, '????').map((memory) => memory.content), [
    '???????????',
  ]);
  assert.equal(store.searchMemories('device-b', alice.id, '????').length, 0);
  store.close();
});

test('never persists ephemeral imported text as a session message', () => {
  const store = new AgentStore(':memory:');
  const recipient = store.createRecipient('device-a', { displayName: 'Alice', profile: {} });
  const session = store.createSession('device-a', recipient.id, 'Private context');
  store.appendMessage('device-a', session.id, { role: 'user', content: 'Help me choose' });

  const serialized = JSON.stringify(store.listMessages('device-a', session.id));
  assert.doesNotMatch(serialized, /private imported transcript/);
  assert.match(serialized, /Help me choose/);
  store.close();
});
