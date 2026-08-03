import assert from 'node:assert/strict';
import test from 'node:test';

import { AgentRunManager } from '../src/agent-runs.js';
import { AgentStore } from '../src/agent-store.js';

test('restores completed Agent run snapshots from SQLite', async () => {
  const store = new AgentStore(':memory:');
  const runner = {
    async run(input: any) {
      await input.onEvent({ type: 'plan_created', at: new Date().toISOString(), data: { goal: 'gift' } });
      return { message: 'done', memorySuggestions: [], sources: [] };
    },
  };
  const traces: any[] = [];
  const first = new AgentRunManager(runner as any, undefined, store, (event) => traces.push(event));
  const created = first.create({
    deviceId: 'device-a', sessionId: 'session-a', recipientId: 'recipient-a', content: 'help',
  });
  await first.waitForTerminal('device-a', created.runId);

  const restored = new AgentRunManager(runner as any, undefined, store);
  const view = restored.get('device-a', created.runId);
  assert.equal(view?.status, 'completed');
  assert.equal(view?.result?.message, 'done');
  assert.equal(view?.events[0]?.type, 'plan_created');
  store.close();
  assert.equal(traces[0]?.type, 'plan_created');
  assert.equal(traces[0]?.runId, created.runId);
  assert.equal(traces[0]?.sequence, 1);
});
