import assert from 'node:assert/strict';
import test from 'node:test';

import { AgentRuntime } from '../src/agent-runtime.js';
import { AgentStore } from '../src/agent-store.js';
import { ToolRegistry, createMemoryProposalTool } from '../src/agent-tools.js';
import type { ChatRequest, ChatResult } from '../src/openai-client.js';

test('plans, executes automatic tool calls, and returns memory proposals without persisting them', async () => {
  const store = new AgentStore(':memory:');
  const recipient = store.createRecipient('device-a', { displayName: 'Alice', profile: { interests: ['coffee'] } });
  const session = store.createSession('device-a', recipient.id, 'Advisor');
  const registry = new ToolRegistry();
  registry.register(createMemoryProposalTool());
  const requests: ChatRequest[] = [];
  const model = {
    generateJson: async () => ({ goal: 'Choose a gift', steps: [{ id: 's1', title: 'Understand preferences' }] }),
    chat: async (request: ChatRequest): Promise<ChatResult> => {
      requests.push(request);
      if (requests.length === 1) {
        return {
          message: { role: 'assistant', content: null, tool_calls: [{
            id: 'call-1', type: 'function', function: {
              name: 'memory.propose', arguments: '{"kind":"preference","content":"??????","importance":5,"confidence":0.9}',
            },
          }] },
          content: null,
          toolCalls: [{ id: 'call-1', name: 'memory.propose', arguments: '{"kind":"preference","content":"??????","importance":5,"confidence":0.9}' }],
          finishReason: 'tool_calls',
        };
      }
      return {
        message: { role: 'assistant', content: '{"message":"??????????","memorySuggestions":[],"sources":["https://shop.example/item"]}' },
        content: '{"message":"??????????","memorySuggestions":[],"sources":["https://shop.example/item"]}',
        toolCalls: [],
        finishReason: 'stop',
      };
    },
  };
  const events: string[] = [];
  const runtime = new AgentRuntime({ model, registry, store });

  const answer = await runtime.run({
    deviceId: 'device-a', sessionId: session.id, recipientId: recipient.id,
    content: '?????', ephemeralImportedText: 'private imported transcript',
    onEvent: (event) => { events.push(event.type); },
  });

  assert.equal(answer.message, '??????????');
  assert.equal(answer.memorySuggestions[0]?.content, '??????');
  assert.deepEqual(answer.sources, [{ title: 'shop.example', url: 'https://shop.example/item' }]);
  assert.equal(store.listMemories('device-a', recipient.id).length, 0);
  assert.deepEqual(store.listMessages('device-a', session.id).map((message) => message.content), [
    '?????', '??????????',
  ]);
  assert.match(JSON.stringify(requests), /private imported transcript/);
  assert.doesNotMatch(JSON.stringify(store.listMessages('device-a', session.id)), /private imported transcript/);
  assert.deepEqual(events, [
    'run_started',
    'context_ready',
    'plan_created',
    'model_turn_started',
    'model_turn_completed',
    'tool_started',
    'tool_completed',
    'model_turn_started',
    'model_turn_completed',
    'run_completed',
  ]);
  store.close();
});

test('adds real product search links to final sources even when the model omits them', async () => {
  const store = new AgentStore(':memory:');
  const recipient = store.createRecipient('device-b', { displayName: 'Bob', profile: {} });
  const session = store.createSession('device-b', recipient.id, 'Advisor');
  const registry = new ToolRegistry();
  const { z } = await import('zod');
  registry.register({
    name: 'product.search', description: 'Search products',
    parameters: { type: 'object', properties: { query: { type: 'string' } }, required: ['query'] },
    schema: z.object({ query: z.string() }),
    execute: async () => ({ results: [{
      title: 'Coffee gift box', source: 'shop.example', url: 'https://shop.example/coffee-box',
      snippet: 'A gift box', score: 0.9, priceStatus: 'unavailable', observedAt: new Date().toISOString(),
    }] }),
  });
  let turn = 0;
  const model = {
    generateJson: async () => ({ goal: 'Find a product', steps: [{ id: 'search', title: 'Search' }] }),
    chat: async (): Promise<ChatResult> => {
      turn += 1;
      if (turn === 1) return {
        message: { role: 'assistant', content: null, tool_calls: [{
          id: 'call-search', type: 'function', function: { name: 'product.search', arguments: '{"query":"coffee gift"}' },
        }] },
        content: null,
        toolCalls: [{ id: 'call-search', name: 'product.search', arguments: '{"query":"coffee gift"}' }],
        finishReason: 'tool_calls',
      };
      return {
        message: { role: 'assistant', content: '{"message":"Try this gift box","sources":[]}' },
        content: '{"message":"Try this gift box","sources":[]}', toolCalls: [], finishReason: 'stop',
      };
    },
  };
  const answer = await new AgentRuntime({ model, registry, store }).run({
    deviceId: 'device-b', sessionId: session.id, recipientId: recipient.id, content: 'Find a gift',
  });
  assert.deepEqual(answer.sources, [{ title: 'Coffee gift box', url: 'https://shop.example/coffee-box' }]);
  store.close();
});

test('finalizes with collected evidence when the tool-call budget is exhausted', async () => {
  const store = new AgentStore(':memory:');
  const recipient = store.createRecipient('device-c', { displayName: 'Carol', profile: {} });
  const session = store.createSession('device-c', recipient.id, 'Advisor');
  const registry = new ToolRegistry();
  const { z } = await import('zod');
  registry.register({
    name: 'product.search', description: 'Search products',
    parameters: { type: 'object', properties: { query: { type: 'string' } }, required: ['query'] },
    schema: z.object({ query: z.string() }),
    execute: async () => ({ results: [{
      title: 'Concrete product', source: 'shop.example', url: 'https://shop.example/product',
      snippet: 'Grounded result', score: 0.9, priceStatus: 'unavailable', observedAt: new Date().toISOString(),
    }] }),
  });
  const requests: ChatRequest[] = [];
  const model = {
    generateJson: async () => ({ goal: 'Find a product', steps: [{ id: 'search', title: 'Search' }] }),
    chat: async (request: ChatRequest): Promise<ChatResult> => {
      requests.push(request);
      if (request.tools?.length) {
        const id = `call-${requests.length}`;
        return {
          message: { role: 'assistant', content: null, tool_calls: [{
            id, type: 'function', function: { name: 'product.search', arguments: '{"query":"gift"}' },
          }] },
          content: null,
          toolCalls: [{ id, name: 'product.search', arguments: '{"query":"gift"}' }],
          finishReason: 'tool_calls',
        };
      }
      return {
        message: { role: 'assistant', content: '{"message":"Final grounded answer","sources":[]}' },
        content: '{"message":"Final grounded answer","sources":[]}',
        toolCalls: [],
        finishReason: 'stop',
      };
    },
  };
  const events: string[] = [];
  const answer = await new AgentRuntime({
    model, registry, store, maxToolCalls: 2,
  }).run({
    deviceId: 'device-c', sessionId: session.id, recipientId: recipient.id, content: 'Find a gift',
    onEvent: (event) => { events.push(event.type); },
  });

  assert.equal(answer.message, 'Final grounded answer');
  assert.deepEqual(answer.sources, [{ title: 'Concrete product', url: 'https://shop.example/product' }]);
  assert.equal(requests.at(-1)?.tools, undefined);
  assert.equal(events.at(-1), 'run_completed');
  store.close();
});
