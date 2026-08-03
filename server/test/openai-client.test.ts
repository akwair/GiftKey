import assert from 'node:assert/strict';
import test from 'node:test';

import { OpenAICompatibleClient, OpenAIClientError } from '../src/openai-client.js';

test('sends an OpenAI-compatible JSON chat completion request', async () => {
  let request: { url: string; init?: RequestInit } | undefined;
  const client = new OpenAICompatibleClient({
    apiKey: 'test-key',
    baseUrl: 'https://api.example.test/v1/',
    model: 'test-model',
    fetchImpl: async (url, init) => {
      request = { url: String(url), init };
      return new Response(JSON.stringify({
        choices: [{ message: { content: '{"answer":"ok"}' } }],
      }), { status: 200, headers: { 'content-type': 'application/json' } });
    },
  });

  const result = await client.generateJson('system prompt', { clue: 'value' });

  assert.deepEqual(result, { answer: 'ok' });
  assert.equal(request?.url, 'https://api.example.test/v1/chat/completions');
  assert.equal(new Headers(request?.init?.headers).get('authorization'), 'Bearer test-key');
  assert.deepEqual(JSON.parse(String(request?.init?.body)), {
    model: 'test-model',
    response_format: { type: 'json_object' },
    messages: [
      { role: 'system', content: 'system prompt' },
      { role: 'user', content: '{"clue":"value"}' },
    ],
  });
});
test('sends tools in automatic mode and returns assistant tool calls', async () => {
  const client = new OpenAICompatibleClient({
    apiKey: 'test-key', baseUrl: 'https://api.example.test/v1', model: 'test-model',
    fetchImpl: async () => new Response(JSON.stringify({ choices: [{ finish_reason: 'tool_calls', message: {
      role: 'assistant', content: null, tool_calls: [{ id: 'call_1', type: 'function',
        function: { name: 'product.search', arguments: '{"query":"tea gift"}' } }],
    } }] }), { status: 200 }),
  });
  const result = await client.chat({ messages: [{ role: 'user', content: 'find a gift' }], tools: [{
    type: 'function', function: { name: 'product.search', description: 'Search products',
      parameters: { type: 'object', properties: { query: { type: 'string' } }, required: ['query'] } },
  }] });
  assert.deepEqual(result.toolCalls, [{ id: 'call_1', name: 'product.search', arguments: '{"query":"tea gift"}' }]);
  assert.equal(result.finishReason, 'tool_calls');
});


test('retries a transient response once without leaking the API key', async () => {
  let attempts = 0;
  const waits: number[] = [];
  const client = new OpenAICompatibleClient({
    apiKey: 'secret-key',
    baseUrl: 'https://api.example.test/v1',
    model: 'test-model',
    maxRetries: 1,
    sleep: async (milliseconds) => { waits.push(milliseconds); },
    random: () => 0,
    fetchImpl: async () => {
      attempts += 1;
      if (attempts === 1) {
        return new Response('busy', { status: 503 });
      }
      return new Response(JSON.stringify({
        choices: [{ message: { content: '{"answer":"ok"}' } }],
      }), { status: 200 });
    },
  });

  assert.deepEqual(await client.generateJson('system', {}), { answer: 'ok' });
  assert.equal(attempts, 2);
  assert.deepEqual(waits, [250]);
});

test('does not retry a non-transient provider error', async () => {
  let attempts = 0;
  const client = new OpenAICompatibleClient({
    apiKey: 'secret-key',
    baseUrl: 'https://api.example.test/v1',
    model: 'test-model',
    maxRetries: 1,
    fetchImpl: async () => {
      attempts += 1;
      return new Response('invalid', { status: 400 });
    },
  });

  await assert.rejects(client.generateJson('system', {}), (error: Error) => {
    assert.equal(error instanceof OpenAIClientError, true);
    assert.match(error.message, /status 400/);
    assert.doesNotMatch(error.message, /secret-key/);
    return true;
  });
  assert.equal(attempts, 1);
});

test('rejects an empty or malformed completion', async () => {
  const client = new OpenAICompatibleClient({
    apiKey: 'test-key',
    baseUrl: 'https://api.example.test/v1',
    model: 'test-model',
    fetchImpl: async () => new Response(JSON.stringify({ choices: [] }), { status: 200 }),
  });

  await assert.rejects(client.generateJson('system', {}), /empty response/);
});
