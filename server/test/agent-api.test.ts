import assert from 'node:assert/strict';
import test from 'node:test';

import { buildApp } from '../src/app.js';
import { AgentStore } from '../src/agent-store.js';

const deviceId = '11111111-1111-4111-8111-111111111111';
const otherDeviceId = '22222222-2222-4222-8222-222222222222';

test('requires an anonymous device id and isolates recipient resources', async () => {
  const store = new AgentStore(':memory:');
  const app = buildApp({ agentStore: store });

  const missing = await app.inject({ method: 'POST', url: '/v1/recipients', payload: { displayName: 'Alice', profile: {} } });
  assert.equal(missing.statusCode, 400);
  assert.equal(missing.json().code, 'DEVICE_ID_REQUIRED');

  const created = await app.inject({
    method: 'POST', url: '/v1/recipients', headers: { 'x-device-id': deviceId },
    payload: { displayName: 'Alice', profile: { interests: ['coffee'] } },
  });
  assert.equal(created.statusCode, 201);
  const recipientId = created.json().id as string;
  const hidden = await app.inject({ method: 'GET', url: '/v1/recipients', headers: { 'x-device-id': otherDeviceId } });
  assert.deepEqual(hidden.json(), { recipients: [] });
  const visible = await app.inject({ method: 'GET', url: '/v1/recipients', headers: { 'x-device-id': deviceId } });
  assert.equal(visible.json().recipients[0].id, recipientId);

  await app.close();
});

test('runs a session message asynchronously without persisting imported text', async () => {
  const store = new AgentStore(':memory:');
  const runner = {
    async run(input: any) {
      await input.onEvent({ type: 'plan_created', at: new Date().toISOString(), data: { steps: [] } });
      store.appendMessage(input.deviceId, input.sessionId, { role: 'user', content: input.content });
      store.appendMessage(input.deviceId, input.sessionId, { role: 'assistant', content: 'A grounded answer' });
      return { message: 'A grounded answer', memorySuggestions: [], sources: [] };
    },
  };
  const app = buildApp({ agentStore: store, agentRunner: runner as any });
  const headers = { 'x-device-id': deviceId };
  const recipient = await app.inject({
    method: 'POST', url: '/v1/recipients', headers, payload: { displayName: 'Alice', profile: {} },
  });
  const session = await app.inject({
    method: 'POST', url: '/v1/agent-sessions', headers,
    payload: { recipientId: recipient.json().id, title: 'Advisor' },
  });
  const created = await app.inject({
    method: 'POST', url: `/v1/agent-sessions/${session.json().id}/messages`, headers,
    payload: { content: 'Help me choose', ephemeralImportedText: 'PRIVATE IMPORT' },
  });
  assert.equal(created.statusCode, 202);
  const status = await app.inject({ method: 'GET', url: created.json().statusUrl, headers });
  assert.equal(status.json().status, 'completed');
  assert.equal(status.json().result.message, 'A grounded answer');

  const detail = await app.inject({ method: 'GET', url: `/v1/agent-sessions/${session.json().id}`, headers });
  assert.doesNotMatch(detail.body, /PRIVATE IMPORT/);
  assert.match(detail.body, /A grounded answer/);
  await app.close();
});

test('writes long-term memory only through the explicit confirmation endpoint', async () => {
  const store = new AgentStore(':memory:');
  const app = buildApp({ agentStore: store });
  const headers = { 'x-device-id': deviceId };
  const recipient = await app.inject({
    method: 'POST', url: '/v1/recipients', headers, payload: { displayName: 'Alice', profile: {} },
  });
  const recipientId = recipient.json().id as string;
  const saved = await app.inject({
    method: 'POST', url: `/v1/recipients/${recipientId}/memories`, headers,
    payload: { kind: 'preference', content: 'Likes pour-over coffee', importance: 5, confidence: 0.9 },
  });
  assert.equal(saved.statusCode, 201);
  const listed = await app.inject({ method: 'GET', url: `/v1/recipients/${recipientId}/memories`, headers });
  assert.equal(listed.json().memories.length, 1);
  assert.equal(listed.json().memories[0].content, 'Likes pour-over coffee');
  await app.close();
});
